---
name: ai-vault-wan22-uncensored
description: "Use the AI Vault Wan2.2 14B · Uncensored model for local video generation with local VRAM checks."
---

# Wan2.2 14B · Uncensored

Image-to-video with fine-tuned high/low diffusion stages and acceleration LoRAs. Measured 320×192, 17 frames at 8 fps, four split Euler steps.

## Local profile

The reference preset is `wan22-uncensored-generation` and its recorded incremental GPU budget was 14,778 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles wan22-uncensored
profile=wan22-uncensored-generation
ai-vault check wan22-uncensored --profile "$profile" &&
  ai-vault start wan22-uncensored comfy --profile "$profile" --instance skill-wan22-uncensored
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow wan22-uncensored > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Set LoadImage to an uploaded source image. Keep the high and low noise stages in order with their respective model and LoRA. Decode the MP4 and check motion across the stage transition.

Stop the instance you started with `ai-vault stop --instance skill-wan22-uncensored`.

## Reference weights

- `Wan2.2_I2V_High_R1.safetensors`, `Wan2.2_I2V_Low_R1.safetensors`. [rzgar/wan2.2-i2v-A14B-Uncensored-base at 44bd071cc091](https://huggingface.co/rzgar/wan2.2-i2v-A14B-Uncensored-base/tree/44bd071cc0917cd6350d4592c291214dd8f60d19)
- `Wan2.2_LightX2V_high_n54vv.safetensors`, `Wan2.2_LightX2V_low_n54vv.safetensors`. [rzgar/Wan2.2_LightX2V_4Step_Uncensored at adc4ca922469](https://huggingface.co/rzgar/Wan2.2_LightX2V_4Step_Uncensored/tree/adc4ca92246994f55628e2aceef736f0a90443a8)
- `umt5_xxl_fp8_e4m3fn_scaled.safetensors`, `wan_2.1_vae.safetensors`. [Comfy-Org/Wan_2.2_ComfyUI_Repackaged at ee6f4a40737a](https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/tree/ee6f4a40737a995bf5818954cfce6d59443b0f04)
