"""Plan or resume downloads of a model's pinned public assets into the local Vault."""

import contextlib
import fcntl
import hashlib
import os
import re
import stat
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

BLOCK = 1024 * 1024
DIRECTORY = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
READ_ONLY = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK


def components(name):
    if not isinstance(name, str):
        raise ValueError("Invalid catalog path")
    parts = name.split("/")
    if any(not part or part in (".", "..") or len(part.encode()) > 255
           or not all(c.isalnum() or c in "._+- ()[]" for c in part) for part in parts):
        raise ValueError("Invalid catalog path")
    return parts


def validate(asset):
    if type(asset["size"]) is not int or asset["size"] < 0:
        raise ValueError("Invalid pinned byte count")
    if not re.fullmatch(r"[0-9a-f]{64}", asset["sha256"]):
        raise ValueError("Missing pinned SHA-256")
    if "source" not in asset:
        return None
    parts = components(asset["repo"])
    if len(parts) != 2 or not all(re.fullmatch(r"[A-Za-z0-9_.-]+", p) for p in parts) or not re.fullmatch(r"[0-9a-f]{40}", asset["revision"]):
        raise ValueError("Missing pinned repository revision")
    source = "/".join(components(asset["source"]))
    return f"https://huggingface.co/{asset['repo']}/resolve/{asset['revision']}/{quote(source)}"


class PublicRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        url = urlsplit(newurl)
        host = url.hostname or ""
        if (url.scheme != "https" or url.username is not None or url.password is not None or
                url.port not in (None, 443) or
                not any(host == domain or host.endswith("." + domain)
                        for domain in ("huggingface.co", "hf.co"))):
            raise ValueError("Redirect outside the public model host or CDN")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def public_open(request):
    try:
        return build_opener(PublicRedirects()).open(request, timeout=60)
    except HTTPError as error:
        # The URL may contain a temporary CDN signature. Keep it out of output.
        error.close()
        raise ValueError(f"Public upstream returned HTTP {error.code}") from None
    except (URLError, TimeoutError):
        raise ValueError("Could not reach the public upstream. Retry to resume.") from None


@contextlib.contextmanager
def parent_directory(root, parts, create):
    if create:
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        current = os.open(root, DIRECTORY)
    except FileNotFoundError:
        yield None
        return
    try:
        for part in parts:
            if create:
                try:
                    os.mkdir(part, mode=0o700, dir_fd=current)
                except FileExistsError:
                    pass
            try:
                child = os.open(part, DIRECTORY, dir_fd=current)
            except FileNotFoundError:
                yield None
                return
            os.close(current)
            current = child
        yield current
    finally:
        os.close(current)


def matches(handle, asset):
    before = os.fstat(handle.fileno())
    if not stat.S_ISREG(before.st_mode) or before.st_size != asset["size"]:
        return False
    handle.seek(0)
    digest = hashlib.sha256()
    remaining = asset["size"]
    while remaining:
        block = handle.read(min(BLOCK, remaining))
        if not block:
            return False
        digest.update(block)
        remaining -= len(block)
    after = os.fstat(handle.fileno())
    return (before.st_size, before.st_mtime_ns, before.st_ctime_ns) == (
        after.st_size, after.st_mtime_ns, after.st_ctime_ns) and digest.hexdigest() == asset["sha256"]


def existing(parent, filename, asset, record=None):
    try:
        fd = os.open(filename, READ_ONLY, dir_fd=parent)
    except FileNotFoundError:
        return False
    with os.fdopen(fd, "rb") as handle:
        certified = os.fstat(fd)
        if not matches(handle, asset):
            raise ValueError("An existing file differs from the pinned asset. Original preserved.")
        if record:
            record(certified)
        return True


def receive(handle, source, size, opener):
    offset = handle.seek(0, os.SEEK_END)
    if offset >= size:
        return
    headers = {"Accept-Encoding": "identity"}
    if offset:
        headers["Range"] = f"bytes={offset}-"
    with opener(Request(source, headers=headers)) as response:
        if response.status == 206:
            expected = f"bytes {offset}-{size-1}/{size}"
            if response.headers.get("Content-Range") != expected:
                raise ValueError("Incorrect resume range. Partial file preserved.")
        elif response.status == 200:
            # Some servers ignore Range and send the whole asset.
            offset = 0
        else:
            raise ValueError("Unexpected HTTP response")
        remaining = size - offset
        length = response.headers.get("Content-Length")
        if length is not None and length != str(remaining):
            raise ValueError("HTTP length differs from the pinned byte count")
        if offset == 0:
            handle.seek(0)
            handle.truncate()
        while remaining:
            block = response.read(min(BLOCK, remaining))
            if not block:
                raise ValueError("Transfer interrupted. Retry to resume.")
            if len(block) > remaining:
                raise ValueError("Response exceeded the pinned byte count")
            handle.write(block)
            remaining -= len(block)
        if response.read(1):
            handle.truncate(offset)
            raise ValueError("Response exceeded the pinned byte count")


def partial_name(filename, digest):
    usual = f".{filename}.{digest[:16]}.partial"
    if len(usual.encode()) <= 255:
        return usual
    return "." + hashlib.sha256(filename.encode()).hexdigest() + "." + digest[:16] + ".partial"


def remaining_bytes(root, name, asset):
    """Count bytes still to be allocated. Integrity is checked by process_asset."""
    *dirs, filename = components(name)
    with parent_directory(root, dirs, create=False) as directory:
        if directory is None:
            return asset["size"]
        partial = partial_name(filename, asset["sha256"])
        for target in (filename, partial):
            try:
                item = os.stat(target, dir_fd=directory, follow_symlinks=False)
            except FileNotFoundError:
                continue
            if not stat.S_ISREG(item.st_mode):
                continue
            if target == filename:
                return 0 if item.st_size == asset["size"] else asset["size"]
            if item.st_nlink == 1 and item.st_uid == os.geteuid() and item.st_size <= asset["size"]:
                return asset["size"] - item.st_size
        return asset["size"]


def process_asset(root, name, asset, download=False, opener=None, record=None):
    *dirs, filename = components(name)
    source = validate(asset)
    missing = "planned" if source else "provide locally"
    with parent_directory(root, dirs, create=download and source is not None) as directory:
        if directory is None:
            return missing
        if existing(directory, filename, asset, record):
            return "verified"
        if not download or not source:
            return missing
        # A stable directory-level lock survives partial removal and serializes retries.
        # Linux directory fds can be flocked without creating a lock file.
        fcntl.flock(directory, fcntl.LOCK_EX)
        if existing(directory, filename, asset, record):
            return "verified"
        partial = partial_name(filename, asset["sha256"])
        fd = os.open(partial, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK,
                     mode=0o600, dir_fd=directory)
        with os.fdopen(fd, "r+b", buffering=0) as handle:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != os.geteuid():
                raise ValueError("Refusing an unsafe partial file")
            if info.st_size > asset["size"]:
                raise ValueError("Partial file exceeds the pinned byte count. Inspect it before retrying.")
            space = os.fstatvfs(directory)
            if asset["size"] - info.st_size > space.f_bavail * space.f_frsize:
                raise ValueError("Insufficient storage for the remaining bytes")
            receive(handle, source, asset["size"], opener or public_open)
            os.fsync(fd)
            if not matches(handle, asset):
                # Only the downloader's partial is removed. The published target is never overwritten.
                os.unlink(partial, dir_fd=directory)
                raise ValueError("SHA-256 mismatch. Discarded the corrupt partial. Retry to start fresh.")
            published = False
            try:
                os.link(partial, filename, src_dir_fd=directory, dst_dir_fd=directory,
                        follow_symlinks=False)
                published = True
            except FileExistsError:
                if not existing(directory, filename, asset, record):
                    raise
            os.unlink(partial, dir_fd=directory)
            os.fsync(directory)
            if published and record:
                record(os.fstat(fd))
        return "downloaded"
