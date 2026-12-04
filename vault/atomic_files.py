"""Publish files atomically with a temporary path unique to each writer."""

from contextlib import contextmanager
import json
import os
from pathlib import Path
import tempfile


@contextmanager
def replacement_path(destination):
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    descriptor, name = tempfile.mkstemp(
        prefix=destination.name + ".", suffix=".tmp", dir=destination.parent
    )
    os.close(descriptor)
    temporary = Path(name)
    try:
        yield temporary
        temporary.replace(destination)
    finally:
        temporary.unlink(missing_ok=True)


def write_text(destination, text):
    with replacement_path(destination) as temporary:
        temporary.write_text(text)


def write_json(destination, data):
    write_text(destination, json.dumps(data, indent=2))
