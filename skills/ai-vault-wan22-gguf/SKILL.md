---
name: ai-vault-wan22-gguf
description: "Use the AI Vault Wan2.2 14B GGUF + uncensored LoRAs model for local video generation with local VRAM checks."
---

# Wan2.2 14B GGUF + uncensored LoRAs

Image-to-video with quantized high/low diffusion stages and acceleration LoRAs. Measured 320×192, 17 frames at 8 fps, four split Euler steps.

## Local profile

The reference preset is `wan22-gguf-generation` and its recorded incremental GPU budget was 10,560 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles wan22-gguf
profile=wan22-gguf-generation
ai-vault check wan22-gguf --profile "$profile" &&
  ai-vault start wan22-gguf comfy --profile "$profile" --instance skill-wan22-gguf
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow wan22-gguf > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Upload your source image, update the LoadImage filename, and keep the high/low diffusion stages paired with their matching LoRAs. Decode the MP4 and check motion across the stage transition.

Stop the instance you started with `ai-vault stop --instance skill-wan22-gguf`.

## Reference weights

- `wan2.2_i2v_high_noise_14B_Q4_K_M.gguf`, `wan2.2_i2v_low_noise_14B_Q4_K_M.gguf`. [bullerwins/Wan2.2-I2V-A14B-GGUF at c95ab6c210a6](https://huggingface.co/bullerwins/Wan2.2-I2V-A14B-GGUF/tree/c95ab6c210a60ff915aa3f7cb0fa07300b0b2f36)
- `Wan2.2_LightX2V_high_n54vv.safetensors`, `Wan2.2_LightX2V_low_n54vv.safetensors`. [rzgar/Wan2.2_LightX2V_4Step_Uncensored at adc4ca922469](https://huggingface.co/rzgar/Wan2.2_LightX2V_4Step_Uncensored/tree/adc4ca92246994f55628e2aceef736f0a90443a8)
- `umt5_xxl_fp8_e4m3fn_scaled.safetensors`, `wan_2.1_vae.safetensors`. [Comfy-Org/Wan_2.2_ComfyUI_Repackaged at ee6f4a40737a](https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/tree/ee6f4a40737a995bf5818954cfce6d59443b0f04)
