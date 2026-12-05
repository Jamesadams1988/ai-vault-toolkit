---
name: ai-vault-qwen35-122b
description: "Use the AI Vault Qwen3.5 122B A10B · Abliterated model for local chat, coding, or measured context and concurrency with local VRAM checks."
---

# Qwen3.5 122B A10B · Abliterated

Large mixture-of-experts text model with substantial host-memory use. A reference test completed at 262,144 tokens. A longer run ended during prompt processing.

## Local profile

The reference preset is `qwen35-122b-1x32768-q4_0-g99-context-moe40` and its recorded incremental GPU budget was 13,571 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles qwen35-122b
profile=qwen35-122b-1x32768-q4_0-g99-context-moe40
ai-vault check qwen35-122b --profile "$profile" &&
  ai-vault start qwen35-122b llama --profile "$profile" --instance skill-qwen35-122b
```

## Chat and coding

Use the endpoint reported by `ai-vault status`. Read the served model ID from `/v1/models`. For example, with `BASE` set to the ready instance's loopback URL and `jq` available:

```sh
model_id=$(curl -fsS "$BASE/v1/models" | jq -er '.data[0].id')
jq -nc --arg model "$model_id" '{model:$model,messages:[{role:"user",content:"Reply with VAULT_OK."}],max_tokens:16}' |
  curl -fsS "$BASE/v1/chat/completions" -H 'Content-Type: application/json' --data-binary @-
```

For coding, point a compatible local coding client at the same server and use a disposable workspace to verify a file edit and a tool-result round trip. These profiles serve text GGUF weights. Count input and output together when budgeting context per session. Qualify full-context retrieval and simultaneous coding sessions independently.

Stop the instance you started with `ai-vault stop --instance skill-qwen35-122b`.

## Reference weights

- `Qwen3.5-122B-A10B-abliterated.Q3_K_M.gguf`. [mradermacher/Qwen3.5-122B-A10B-abliterated-GGUF at 4209245d9dfd](https://huggingface.co/mradermacher/Qwen3.5-122B-A10B-abliterated-GGUF/tree/4209245d9dfdcb4e998b4ae008edcd7699f6f296)
