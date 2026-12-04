"""Pinned H3 loaders isolated from the existing Wan GGUF node names."""

import importlib
import importlib.util
import re
import warnings
import os
import sys
from pathlib import Path

import gguf
import torch

source = Path(os.environ["AI_VAULT_H3_GGUF"]).expanduser().resolve()
name = "ai_vault_h3_gguf_backend"
spec = importlib.util.spec_from_file_location(
    name, source / "__init__.py", submodule_search_locations=[str(source)]
)
backend = importlib.util.module_from_spec(spec)
sys.modules[name] = backend
spec.loader.exec_module(backend)
# Unsloth's H3 encoder is a native ComfyUI-key GGUF without llama.cpp metadata.
# Keep the native tensor names instead of applying llama.cpp Qwen key mappings.
loader = importlib.import_module(name + ".loader")
ops = importlib.import_module(name + ".ops")


class H3NativeCLIPLoader(backend.NODE_CLASS_MAPPINGS["CLIPLoaderGGUF"]):
    def load_data(self, paths):
        if (
            len(paths) != 1
            or Path(paths[0]).name != "qwen3vl_32b_minimax_h3-Q2_K_M.gguf"
        ):
            return super().load_data(paths)
        reader = gguf.GGUFReader(paths[0])
        tensors = {t.name: t for t in reader.tensors}
        embed = tensors.get("model.embed_tokens.weight")
        layers = {
            int(m[1]) for k in tensors if (m := re.match(r"model.layers.(\d+)\.", k))
        }
        if (
            embed is None
            or tuple(reversed(embed.shape)) != (151936, 5120)
            or layers != set(range(50))
        ):
            raise ValueError("Unexpected native H3 text encoder layout")
        state = {}
        for key, t in tensors.items():
            shape = loader.get_orig_shape(reader, key) or torch.Size(
                tuple(int(v) for v in reversed(t.shape))
            )
            if key == "visual.patch_embed.proj.weight":
                if tuple(shape) != (3456, 2, 16, 16):
                    raise ValueError("Unexpected H3 vision projection layout")
                shape = torch.Size((1152, 3, 2, 16, 16))
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
                value = torch.from_numpy(t.data)
            if t.tensor_type in (
                gguf.GGMLQuantizationType.F32,
                gguf.GGMLQuantizationType.F16,
            ):
                value = value.reshape(shape)
            value = ops.GGMLTensor(value, tensor_type=t.tensor_type, tensor_shape=shape)
            if t.tensor_type == gguf.GGMLQuantizationType.BF16:
                value = loader.dequantize_tensor(
                    value, dtype=torch.float32 if len(shape) <= 1 else torch.bfloat16
                )
            state[key] = value
        return [state]


NODE_CLASS_MAPPINGS = {
    "AIVaultH3UnetLoaderGGUF": backend.NODE_CLASS_MAPPINGS["UnetLoaderGGUF"],
    "AIVaultH3CLIPLoaderGGUF": H3NativeCLIPLoader,
}
NODE_DISPLAY_NAME_MAPPINGS = {
    "AIVaultH3UnetLoaderGGUF": "AI Vault H3 · GGUF Model",
    "AIVaultH3CLIPLoaderGGUF": "AI Vault H3 · GGUF Text Encoder",
}
