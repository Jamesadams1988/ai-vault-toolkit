---
name: ai-vault-stable-audio
description: "Use the AI Vault Stable Audio Open · Sound effects model for local music or sound generation with local VRAM checks."
---

# Stable Audio Open · Sound effects

Prompt-to-audio for sound effects and ambience with a separate T5 encoder. Measured four seconds, 30 steps, batch one. Match latent duration and conditioning duration.

## Local profile

The reference preset is `stable-audio-generation` and its recorded incremental GPU budget was 2,642 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles stable-audio
profile=stable-audio-generation
ai-vault check stable-audio --profile "$profile" &&
  ai-vault start stable-audio comfy --profile "$profile" --instance skill-stable-audio
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow stable-audio > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Edit the prompt and keep conditioning duration aligned with latent duration. Confirm the requested time interval and listen for clipped endings.

Stop the instance you started with `ai-vault stop --instance skill-stable-audio`.

## Reference weights

- `stable-audio-open-1.0.safetensors`. [Comfy-Org/stable-audio-open-1.0 at 3eb100708b42](https://huggingface.co/Comfy-Org/stable-audio-open-1.0/tree/3eb100708b423cf59fc5bf2a152f5cc1e7718062)
- `config.json`, `generation_config.json`, `model.safetensors`, `spiece.model`, `tokenizer.json`. [google-t5/t5-base at a9723ea7f1b3](https://huggingface.co/google-t5/t5-base/tree/a9723ea7f1b39c1eae772870f3b547bf6ef7e6c1)
