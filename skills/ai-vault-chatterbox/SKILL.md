---
name: ai-vault-chatterbox
description: "Use the AI Vault Chatterbox Turbo · Speech model for local text-to-speech with local VRAM checks."
---

# Chatterbox Turbo · Speech

Text-to-speech WAV through Gradio. The original Chatterbox watermark is retained.

## Local profile

The reference preset is `chatterbox-generation` and its recorded incremental GPU budget was 3,397 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles chatterbox
profile=chatterbox-generation
ai-vault check chatterbox --profile "$profile" &&
  ai-vault start chatterbox speech --profile "$profile" --instance skill-chatterbox
```

## Speech synthesis

Use the speech harness URL reported by `ai-vault status`. The reference Chatterbox Gradio workflow accepts up to 4,000 characters per job, processes one request at a time, and returns a WAV in the audio player. Enter text, choose **Generate speech**, and download the generated WAV. Listen for intelligibility and check the sample rate and duration with `ffprobe`. Preserve the original Chatterbox watermark.

Stop the instance you started with `ai-vault stop --instance skill-chatterbox`.

## Reference weights

- `added_tokens.json`, `conds.pt`, `merges.txt`, `s3gen.safetensors`, `s3gen_meanflow.safetensors`, `special_tokens_map.json`, `t3_turbo_v1.safetensors`, `t3_turbo_v1.yaml`, `tokenizer_config.json`, `ve.safetensors`, `vocab.json`. [ResembleAI/chatterbox-turbo at 749d1c1a46eb](https://huggingface.co/ResembleAI/chatterbox-turbo/tree/749d1c1a46eb10492095d68fbcf55691ccf137cd)
