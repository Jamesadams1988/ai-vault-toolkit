---
name: ai-vault-wan22-5b
description: "Use the AI Vault Wan2.2 5B · Faster video model for local video generation with local VRAM checks."
---

# Wan2.2 5B · Faster video

Image-to-video MP4. Measured 1280×704, 17 frames at 8 fps (2.125 seconds), 20 UniPC steps, batch one.

## Local profile

The reference preset is `wan22-5b-generation` and its recorded incremental GPU budget was 11,246 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles wan22-5b
profile=wan22-5b-generation
ai-vault check wan22-5b --profile "$profile" &&
  ai-vault start wan22-5b comfy --profile "$profile" --instance skill-wan22-5b
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow wan22-5b > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Upload a local source image through ComfyUI, set the LoadImage input to the uploaded name, and change the prompt and output prefix. Decode the MP4 and check its frame count.

Stop the instance you started with `ai-vault stop --instance skill-wan22-5b`.

## Reference weights

- `wan2.2_ti2v_5B_fp16.safetensors`, `umt5_xxl_fp8_e4m3fn_scaled.safetensors`, `wan2.2_vae.safetensors`. [Comfy-Org/Wan_2.2_ComfyUI_Repackaged at ee6f4a40737a](https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/tree/ee6f4a40737a995bf5818954cfce6d59443b0f04)
