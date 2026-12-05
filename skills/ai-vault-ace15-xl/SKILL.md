---
name: ai-vault-ace15-xl
description: "Use the AI Vault ACE-Step 1.5 XL Base · Music model for local music or sound generation with local VRAM checks."
---

# ACE-Step 1.5 XL Base · Music

Music generation with separate diffusion model, text encoders and VAE. Measured six seconds, 50 Euler steps, batch one.

## Local profile

The reference preset is `ace15-xl-generation` and its recorded incremental GPU budget was 15,318 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles ace15-xl
profile=ace15-xl-generation
ai-vault check ace15-xl --profile "$profile" &&
  ai-vault start ace15-xl comfy --profile "$profile" --instance skill-ace15-xl
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow ace15-xl > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Edit the tags and lyrics and keep the two encoder files in the matching loader slots. Verify a decodable audio stream, duration and audible output.

Stop the instance you started with `ai-vault stop --instance skill-ace15-xl`.

## Reference weights

- `acestep_v1.5_xl_base_bf16.safetensors`, `qwen_0.6b_ace15.safetensors`, `qwen_4b_ace15.safetensors`, `ace_1.5_vae.safetensors`. [Comfy-Org/ACE-Step-1.5 at 371bb1680f8c](https://huggingface.co/Comfy-Org/ACE-Step-1.5/tree/371bb1680f8c88d8c1083f6ffb6330d3d55bff76)
