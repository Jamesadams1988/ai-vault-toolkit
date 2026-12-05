---
name: ai-vault-northcua-nano
description: "Use the AI Vault NorthCUA Nano 9B · Computer use model for isolated local browser control with local VRAM checks."
---

# NorthCUA Nano 9B · Computer use

Local Q4_K_M plus F16 projector for isolated browser control with screenshot inputs and structured actions.

## Local profile

The reference preset is `northcua-nano-1x16384-f16-g99-context` and its recorded incremental GPU budget was 7,232 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles northcua-nano
profile=northcua-nano-1x16384-f16-g99-context
ai-vault check northcua-nano --profile "$profile" &&
  ai-vault start northcua-nano northcua --profile "$profile" --instance skill-northcua-nano
```

## Isolated browser fixture

Configure the installed NorthCUA harness to use its own Playwright browser context and the model server's loopback endpoint. Use a local form fixture with a text field, submit button and server-generated receipt. Snapshot the form, fill the field by reference, submit it, and check the receipt and a screenshot. Require the submitted marker to match this run. Use a fresh session for each trial.

The reference Q4_K_M model and F16 projector were locally converted from the upstream checkpoint. A 16K context accommodated a 10,496-token acceptance prompt. Native desktop control requires separate validation.

Stop the instance you started with `ai-vault stop --instance skill-northcua-nano`.

## Reference weights

Upstream checkpoint at revision `317dd35f5652`. Local derivative filenames were `NorthCUA-Nano-Q4_K_M.gguf`, `mmproj-NorthCUA-Nano-f16.gguf`. [Upstream model](https://huggingface.co/china-beipo/NorthCUA-Nano/tree/317dd35f56527900d1c0fb4f344107f181598b07)
