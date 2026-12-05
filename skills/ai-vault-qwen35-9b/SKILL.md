---
name: ai-vault-qwen35-9b
description: "Use the AI Vault Qwen3.5 9B · Abliterated model for local chat, coding, or measured context and concurrency with local VRAM checks."
---

# Qwen3.5 9B · Abliterated

The 9B text model has separate single-session and parallel serving profiles. A reference single-session test exercised a 262K context.

## Local profile

The reference preset is `qwen35-9b-1x32768-q8_0-g99-context` and its recorded incremental GPU budget was 6,884 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles qwen35-9b
profile=qwen35-9b-1x32768-q8_0-g99-context
ai-vault check qwen35-9b --profile "$profile" &&
  ai-vault start qwen35-9b llama --profile "$profile" --instance skill-qwen35-9b
```

## Chat and coding

Use the endpoint reported by `ai-vault status`. Read the served model ID from `/v1/models`. For example, with `BASE` set to the ready instance's loopback URL and `jq` available:

```sh
model_id=$(curl -fsS "$BASE/v1/models" | jq -er '.data[0].id')
jq -nc --arg model "$model_id" '{model:$model,messages:[{role:"user",content:"Reply with VAULT_OK."}],max_tokens:16}' |
  curl -fsS "$BASE/v1/chat/completions" -H 'Content-Type: application/json' --data-binary @-
```

For coding, point a compatible local coding client at the same server and use a disposable workspace to verify a file edit and a tool-result round trip. These profiles serve text GGUF weights. Count input and output together when budgeting context per session. Qualify full-context retrieval and simultaneous coding sessions independently.

Stop the instance you started with `ai-vault stop --instance skill-qwen35-9b`.

## Reference weights

- `Huihui-Qwen3.5-9B-abliterated.Q5_K_M.gguf`. [mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF at 419ca34f424a](https://huggingface.co/mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF/tree/419ca34f424adbd9276c09e0271cb6b718e8da1d)
