---
name: ai-vault-inkling2-mini-uncensored
description: "Use the AI Vault Inkling 2 Mini model for managed local text and Hermes coding, or inspect archived text and vision runtime evidence."
---

# Inkling 2 Mini · Uncensored

Archived AD-Q4_K text and vision model with matching F16 projector. Managed text uses the separately pinned IQ2_M NInfer artifact.

## Local profile

The reference preset is `inkling2-mini-iq2-native-1x262144-dspark3` and its recorded incremental GPU budget was 16,148 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles inkling2-mini-uncensored
profile=inkling2-mini-iq2-native-1x262144-dspark3
ai-vault check inkling2-mini-uncensored --profile "$profile" &&
  ai-vault start inkling2-mini-uncensored llama-inkling --profile "$profile" --instance skill-inkling2-mini-uncensored
```

## Managed text and vision

The IQ2_M NInfer text preset uses DSpark and RK4V4 KV for one 262,144-token session, including a 17.2 GB host cache allowance. Its reference run retrieved an exact marker after 258,597 input tokens and produced a tool return in a separate test. A combined short-check qualification failed. Repeat each required behavior against the local build.

For a Hermes client, check the endpoint's actual context against the client's requirement and run a coding fixture with a tool round trip. Match the selected runtime and weight format. The archived AD-Q4_K GGUF model supports vision with its matching F16 projector and a compatible implementation. It uses different assets from the NInfer text preset.

Stop the instance you started with `ai-vault stop --instance skill-inkling2-mini-uncensored`.

## Reference weights

- `Inkling-2-Mini-Uncensored-AD-Q4_K.gguf`, `mmproj-Inkling-2-Mini-Uncensored-F16.gguf`. [AtomicChat/Inkling-2-Mini-Uncensored-GGUF at 8da1bfa3bfd1](https://huggingface.co/AtomicChat/Inkling-2-Mini-Uncensored-GGUF/tree/8da1bfa3bfd1a7c5f2533f4b758f2400047d980c)
