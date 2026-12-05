---
name: ai-vault-qwen35-4b
description: "Use the AI Vault Qwen3.5 4B · Abliterated model for local chat, coding, or measured context and concurrency with local VRAM checks."
---

# Qwen3.5 4B · Abliterated

Use this 4B text model for lightweight coding and parallel requests. The reference 32K single-session profile had the fastest short-context decode among the original Qwen profiles.

## Local profile

The reference preset is `qwen35-4b-1x32768-q8_0-g99-context` and its recorded incremental GPU budget was 4,294 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles qwen35-4b
profile=qwen35-4b-1x32768-q8_0-g99-context
ai-vault check qwen35-4b --profile "$profile" &&
  ai-vault start qwen35-4b llama --profile "$profile" --instance skill-qwen35-4b
```

## Chat and coding

Use the endpoint reported by `ai-vault status`. Read the served model ID from `/v1/models`. For example, with `BASE` set to the ready instance's loopback URL and `jq` available:

```sh
model_id=$(curl -fsS "$BASE/v1/models" | jq -er '.data[0].id')
jq -nc --arg model "$model_id" '{model:$model,messages:[{role:"user",content:"Reply with VAULT_OK."}],max_tokens:16}' |
  curl -fsS "$BASE/v1/chat/completions" -H 'Content-Type: application/json' --data-binary @-
```

For coding, point a compatible local coding client at the same server and use a disposable workspace to verify a file edit and a tool-result round trip. These profiles serve text GGUF weights. Count input and output together when budgeting context per session. Qualify full-context retrieval and simultaneous coding sessions independently.

Stop the instance you started with `ai-vault stop --instance skill-qwen35-4b`.

## Reference weights

- `Huihui-Qwen3.5-4B-abliterated.Q5_K_M.gguf`. [mradermacher/Huihui-Qwen3.5-4B-abliterated-GGUF at 9d3aebb998fc](https://huggingface.co/mradermacher/Huihui-Qwen3.5-4B-abliterated-GGUF/tree/9d3aebb998fcf084086a3d1c60c31035fcfbf8e1)
