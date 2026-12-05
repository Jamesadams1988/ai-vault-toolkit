"""Exercise discovery, adoption, receipt invalidation and offline state with a real GGUF layout."""

import struct
import sys
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import library
import local_gguf
import recipes
import storage


def small_gguf(architecture="llama", split=1):
    def string(value):
        data = value.encode()
        return struct.pack("<Q", len(data)) + data

    def field(name, typ, value):
        return string(name) + struct.pack("<I", typ) + value

    fields = [
        field("general.architecture", 8, string(architecture)),
        field("general.type", 8, string("model")),
        field(architecture + ".context_length", 4, struct.pack("<I", 8192)),
        field("split.count", 4, struct.pack("<I", split)),
        field("tokenizer.chat_template", 8, string("{{ messages }}")),
        field(
            "tokenizer.ggml.tokens",
            9,
            struct.pack("<IQ", 8, 2) + string("one") + string("two"),
        ),
    ]
    header = b"GGUF" + struct.pack("<IQQ", 3, 1, len(fields)) + b"".join(fields)
    tensor = string("tensor") + struct.pack("<IQIQ", 1, 16, 0, 0)
    data = header + tensor
    return data + bytes(-len(data) % 32) + bytes(64)


class LocalGGUFTests(unittest.TestCase):
    def test_adopt_once_without_copying_and_invalidate_changed_weights(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / "controller"
            archive = Path(temp) / "library"
            archive.mkdir()
            weights = archive / "small-model.gguf"
            weights.write_bytes(small_gguf())
            with (
                patch.object(library, "ROOT", root),
                patch.object(library, "STATE", root / "state"),
            ):
                storage.update(
                    Namespace(
                        operation="add-library",
                        path=str(archive),
                        local_measurements=False,
                    )
                )
                row = storage.external_models()[0]
                self.assertTrue(row["can_enable"])
                storage.update(Namespace(operation="enable", model=row["id"]))
                model = library.model_by_id(row["id"])
                asset = library.assets()[model["model"]]
                self.assertEqual(library.asset_path(model["model"]), weights)
                self.assertTrue(library.locally_verified(model["model"], asset))
                self.assertFalse((root / "models").exists())
                self.assertEqual(storage.external_models(), [])
                self.assertEqual(
                    library.profile_for(model["id"])["evidence"], "template"
                )
                self.assertEqual(model["native_context"], 8192)
                with patch.object(recipes, "start_configured") as start:
                    with self.assertRaisesRegex(ValueError, "Auto optimize"):
                        recipes.run(row["id"], "llama")
                    start.assert_not_called()
                self.assertEqual(local_gguf.enable(row["id"])["model"], row["id"])
                weights.write_bytes(small_gguf()[:-1] + b"!")
                self.assertFalse(library.verified(model["model"], asset))
                with self.assertRaisesRegex(ValueError, "mismatch"):
                    local_gguf.enable(row["id"])
                archive.rename(archive.with_name("disconnected"))
                self.assertEqual(
                    storage.model_location(model, 0, False)["library_state"], "offline"
                )

    def test_split_media_and_truncated_payload_cannot_be_enabled(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            for data in (small_gguf(split=2), small_gguf("clip"), small_gguf()[:-64]):
                path = folder / "weights.gguf"
                path.write_bytes(data)
                with self.subTest(length=len(data)), self.assertRaises(ValueError):
                    local_gguf.inspect_file(path, folder)
