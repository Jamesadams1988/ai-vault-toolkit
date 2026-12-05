---
name: ai-vault-ace15-turbo
description: "Use the AI Vault ACE-Step 1.5 Turbo · Music model for local music or sound generation with local VRAM checks."
---

# ACE-Step 1.5 Turbo · Music

Music generation from tags and lyrics, including instrumental output. Measured six seconds of 48 kHz stereo, 8 Euler steps. Use [Instrumental] for the demonstrated preset.

## Local profile

The reference preset is `ace15-turbo-generation` and its recorded incremental GPU budget was 5,330 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles ace15-turbo
profile=ace15-turbo-generation
ai-vault check ace15-turbo --profile "$profile" &&
  ai-vault start ace15-turbo comfy --profile "$profile" --instance skill-ace15-turbo
```

## Generate and verify

Export the reference ComfyUI API graph with `ai-vault workflow ace15-turbo > prompt.json` in a new working directory. Follow the [ComfyUI queue procedure](../ai-vault-runbook/SKILL.md#comfyui). Edit tags and lyrics in the text encoder. Use `[Instrumental]` for an instrumental smoke test. Confirm a decodable stereo stream, sample rate and duration.

Stop the instance you started with `ai-vault stop --instance skill-ace15-turbo`.

## Reference weights

- `ace_step_1.5_turbo_aio.safetensors`. [Comfy-Org/ACE-Step-1.5 at 371bb1680f8c](https://huggingface.co/Comfy-Org/ACE-Step-1.5/tree/371bb1680f8c88d8c1083f6ffb6330d3d55bff76)
