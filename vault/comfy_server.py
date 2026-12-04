"""Comfy entry point: configure allocator before torch; avoid unsupported cuDNN SDPA."""

import importlib
import os
from pathlib import Path
import runpy
import sys

comfy_root = Path(os.environ["AI_VAULT_COMFY_DIR"])
sys.path.insert(0, str(comfy_root))
os.chdir(comfy_root)
options = importlib.import_module("comfy.options")
options.enable_args_parsing()
# ComfyUI configures the allocator before torch is imported.
importlib.import_module("cuda_malloc")
torch = importlib.import_module("torch")

torch.backends.cuda.enable_cudnn_sdp(False)
ops = importlib.import_module("comfy.ops")
SDPBackend = importlib.import_module("torch.nn.attention").SDPBackend

if hasattr(ops, "SDPA_BACKEND_PRIORITY"):
    ops.SDPA_BACKEND_PRIORITY = [
        x for x in ops.SDPA_BACKEND_PRIORITY if x != SDPBackend.CUDNN_ATTENTION
    ]
runpy.run_path(str(comfy_root / "main.py"), run_name="__main__")
