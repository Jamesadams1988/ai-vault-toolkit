---
name: ai-vault-qwen36-35b
description: "Use the AI Vault Qwen3.6 35B A3B · Abliterated model for local chat, coding, or measured context and concurrency with local VRAM checks."
---

# Qwen3.6 35B A3B · Abliterated

Mixture-of-experts text model. The reference 1,010,000-token profile used YaRN and CPU expert offload. Include time for prompt processing when reproducing that result.

## Local profile

The reference preset is `qwen36-35b-1x32768-q4_0-g99-context-moe14` and its recorded incremental GPU budget was 14,622 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles qwen36-35b
profile=qwen36-35b-1x32768-q4_0-g99-context-moe14
ai-vault check qwen36-35b --profile "$profile" &&
  ai-vault start qwen36-35b llama --profile "$profile" --instance skill-qwen36-35b
```

## Chat and coding

Use the endpoint reported by `ai-vault status`. Read the served model ID from `/v1/models`. For example, with `BASE` set to the ready instance's loopback URL and `jq` available:

```sh
model_id=$(curl -fsS "$BASE/v1/models" | jq -er '.data[0].id')
jq -nc --arg model "$model_id" '{model:$model,messages:[{role:"user",content:"Reply with VAULT_OK."}],max_tokens:16}' |
  curl -fsS "$BASE/v1/chat/completions" -H 'Content-Type: application/json' --data-binary @-
```

For coding, point a compatible local coding client at the same server and use a disposable workspace to verify a file edit and a tool-result round trip. These profiles serve text GGUF weights. Count input and output together when budgeting context per session. Qualify full-context retrieval and simultaneous coding sessions independently.

Stop the instance you started with `ai-vault stop --instance skill-qwen36-35b`.

## Reference weights

- `Huihui-Qwen3.6-35B-A3B-abliterated-ggml-model-Q4_K.gguf`. [huihui-ai/Huihui-Qwen3.6-35B-A3B-abliterated-MTP-GGUF at 1fbb5305060b](https://huggingface.co/huihui-ai/Huihui-Qwen3.6-35B-A3B-abliterated-MTP-GGUF/tree/1fbb5305060b5365c84879612a619d0d2c0b137a)
