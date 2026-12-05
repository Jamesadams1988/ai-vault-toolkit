---
name: ai-vault-qwen38-27b
description: "Use the AI Vault Qwen3.8 27B · Abliterated model for local chat, coding, or measured context and concurrency with local VRAM checks."
---

# Qwen3.8 27B · Abliterated

Dense Q4 text model for chat and coding. The reference 32K profile used layer offload. Longer context and concurrent requests used separate profiles.

## Local profile

The reference preset is `qwen38-27b-1x32768-q4_0-g55-context` and its recorded incremental GPU budget was 13,978 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles qwen38-27b
profile=qwen38-27b-1x32768-q4_0-g55-context
ai-vault check qwen38-27b --profile "$profile" &&
  ai-vault start qwen38-27b llama --profile "$profile" --instance skill-qwen38-27b
```

## Chat and coding

Use the endpoint reported by `ai-vault status`. Read the served model ID from `/v1/models`. For example, with `BASE` set to the ready instance's loopback URL and `jq` available:

```sh
model_id=$(curl -fsS "$BASE/v1/models" | jq -er '.data[0].id')
jq -nc --arg model "$model_id" '{model:$model,messages:[{role:"user",content:"Reply with VAULT_OK."}],max_tokens:16}' |
  curl -fsS "$BASE/v1/chat/completions" -H 'Content-Type: application/json' --data-binary @-
```

For coding, point a compatible local coding client at the same server and use a disposable workspace to verify a file edit and a tool-result round trip. These profiles serve text GGUF weights. Count input and output together when budgeting context per session. Qualify full-context retrieval and simultaneous coding sessions independently.

Stop the instance you started with `ai-vault stop --instance skill-qwen38-27b`.

## Reference weights

- `Huihui-Qwen3.8-27B-abliterated-UD-DW-Q4_K_M.gguf`. [huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF at 06b4baa33b31](https://huggingface.co/huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF/tree/06b4baa33b310388002b3dd1c1ea701ff691c901)
