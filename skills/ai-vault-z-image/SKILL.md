---
name: ai-vault-z-image
description: "Use the AI Vault Z-Image Turbo · Abliterated encoder model for local image generation with local VRAM checks."
---

# Z-Image Turbo · Abliterated encoder

Text-to-image PNG with the local abliterated conditioning encoder. Measured 512×512, 8 res_multistep steps, batch one.

## Local profile

The reference preset is `z-image-generation` and its recorded incremental GPU budget was 12,163 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles z-image
profile=z-image-generation
ai-vault check z-image --profile "$profile" &&
  ai-vault start z-image comfy --profile "$profile" --instance skill-z-image
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow z-image > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Edit the text prompt, seed and output prefix. Check the final PNG dimensions and review its content.

Stop the instance you started with `ai-vault stop --instance skill-z-image`.

## Reference weights

- `ae.safetensors`, `z_image_turbo_bf16.safetensors`. [Comfy-Org/z_image_turbo at 6fc90a3b1b65](https://huggingface.co/Comfy-Org/z_image_turbo/tree/6fc90a3b1b653e935a0d175e260736de25b84df5)
- `model.safetensors`. [BennyDaBall/Qwen3-4b-Z-Image-Turbo-AbliteratedV1 at f3b6fc678771](https://huggingface.co/BennyDaBall/Qwen3-4b-Z-Image-Turbo-AbliteratedV1/tree/f3b6fc678771ca5a983c9dd4d5946f666c14c467)
