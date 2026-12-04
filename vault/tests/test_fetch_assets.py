import hashlib
import importlib.machinery
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

VAULT = Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("vault_fetch_assets", str(VAULT / "fetch-assets"))
spec = importlib.util.spec_from_loader(loader.name, loader)
fetch = importlib.util.module_from_spec(spec)
loader.exec_module(fetch)


class Reply(io.BytesIO):
    def __init__(self, content, status=200, headers=None):
        super().__init__(content)
        self.status = status
        self.headers = headers or {}


class FetchTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "vault"
        self.name = "models/example/weights.gguf"
        self.data = b"model fixture"
        self.asset = dict(repo="public/example", revision="1" * 40, source="weights.gguf",
                          size=len(self.data), sha256=hashlib.sha256(self.data).hexdigest())
        self.target = self.root / self.name

    def transfer(self, opener=None, download=True):
        return fetch.process_asset(self.root, self.name, self.asset, download, opener)

    def test_dry_run_leaves_an_empty_filesystem_and_performs_no_requests(self):
        opener = Mock(side_effect=AssertionError("network contacted"))
        self.assertEqual(self.transfer(opener, False), "planned")
        self.assertFalse(self.root.exists())
        opener.assert_not_called()

    def test_local_derivative_has_no_download_url(self):
        del self.asset["source"]
        self.assertEqual(self.transfer(Mock(side_effect=AssertionError("network contacted"))), "provide locally")
        self.assertFalse(self.target.exists())

    def test_interrupted_transfer_resumes_with_a_validated_range(self):
        requests = []

        def open_fixture(request):
            requests.append(request)
            if len(requests) == 1:
                return Reply(self.data[:4])
            return Reply(self.data[4:], 206, {"Content-Range": f"bytes 4-{len(self.data)-1}/{len(self.data)}"})

        with self.assertRaises(ValueError):
            self.transfer(open_fixture)
        self.assertFalse(self.target.exists())
        self.assertEqual(self.transfer(open_fixture), "downloaded")
        self.assertEqual(requests[1].get_header("Range"), "bytes=4-")
        self.assertEqual(self.target.read_bytes(), self.data)
        self.assertEqual(self.transfer(Mock(side_effect=AssertionError("network contacted"))), "verified")

    def test_range_ignored_restarts_and_bad_range_preserves_progress(self):
        with self.assertRaises(ValueError):
            self.transfer(lambda req: Reply(self.data[:4]))
        with self.assertRaises(ValueError):
            self.transfer(lambda req: Reply(self.data[4:], 206, {"Content-Range": "bytes 3-11/12"}))
        self.assertEqual(self.transfer(lambda req: Reply(self.data)), "downloaded")
        self.assertEqual(self.target.read_bytes(), self.data)

    def test_corruption_and_overlong_stream_never_install(self):
        for payload in (b"x" * len(self.data), self.data + b"excess"):
            with self.assertRaises(ValueError):
                self.transfer(lambda req: Reply(payload))
            self.assertFalse(self.target.exists())
        self.assertEqual(self.transfer(lambda req: Reply(self.data)), "downloaded")

    def test_existing_conflict_preserved_even_when_length_matches(self):
        self.target.parent.mkdir(parents=True)
        original = b"x" * len(self.data)
        self.target.write_bytes(original)
        with self.assertRaises(ValueError):
            self.transfer(Mock(side_effect=AssertionError("network contacted")))
        self.assertEqual(self.target.read_bytes(), original)

    def test_paths_remain_inside_root(self):
        self.root.mkdir()
        outside = Path(self.temp.name) / "other"
        outside.mkdir()
        (self.root / "models").symlink_to(outside, target_is_directory=True)
        with self.assertRaises((ValueError, OSError)):
            self.transfer(lambda req: Reply(self.data))
        self.assertFalse(list(outside.iterdir()))
        self.name = "../escape"
        with self.assertRaises(ValueError):
            self.transfer()
        self.assertFalse((Path(self.temp.name) / "escape").exists())

    def test_partial_symlink_and_hardlink_fail_without_modifying_other_file(self):
        self.target.parent.mkdir(parents=True)
        outside = Path(self.temp.name) / "unrelated"
        outside.write_bytes(b"kept")
        partial = self.target.with_name(f".{self.target.name}.{self.asset['sha256'][:16]}.partial")
        for make_link in (partial.symlink_to, partial.hardlink_to):
            make_link(outside)
            with self.assertRaises((OSError, ValueError)):
                self.transfer(Mock(side_effect=AssertionError("network contacted")))
            self.assertEqual(outside.read_bytes(), b"kept")
            partial.unlink()

    def test_redirect_refuses_other_hosts_and_plain_http(self):
        handler = fetch.PublicRedirects()
        for target in ("https://outside.example/weights", "http://huggingface.co/weights"):
            with self.assertRaises(ValueError):
                handler.redirect_request(None, None, 302, "", {}, target)

    def test_destination_appearing_during_transfer_is_preserved(self):
        def open_fixture(request):
            self.target.write_bytes(b"another writer")
            return Reply(self.data)

        with self.assertRaises((ValueError, FileExistsError)):
            self.transfer(open_fixture)
        self.assertEqual(self.target.read_bytes(), b"another writer")


if __name__ == "__main__":
    unittest.main()
