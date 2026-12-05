---
name: ai-vault-minimax-h3-q4
description: "Use the AI Vault MiniMax H3 · Video + native audio model for local video generation with local VRAM checks."
---

# MiniMax H3 · Video + native audio

Video generation with native stereo audio. Measured FL2VA 512×288, 124 frames at 24 fps, 20 Euler steps. Ref2VA separately generated a 576×320 clip from two picture references, trimmed to 10 seconds.

## Local profile

The reference preset is `minimax-h3-q4-generation` and its recorded incremental GPU budget was 16,464 MiB. Use the budget measured on the current machine for admission. See the [shared runbook](../ai-vault-runbook/SKILL.md) for setup, instance reuse and the 4.3 GB reserve.

```sh
ai-vault profiles minimax-h3-q4
profile=minimax-h3-q4-generation
ai-vault check minimax-h3-q4 --profile "$profile" &&
  ai-vault start minimax-h3-q4 comfy --profile "$profile" --instance skill-minimax-h3-q4
```

## Generate and verify

Export the reference graph with `ai-vault workflow minimax-h3-q4 > prompt.json` in a new directory. Install its matching ComfyUI H3 nodes and follow the [queue procedure](../ai-vault-runbook/SKILL.md#comfyui). For a first frame, connect `LoadImage` to `first_frame` on `MiniMaxH3ImageToVideo`. The optional `last_frame` controls the ending.

For two independent references, load `minimax_h3_ref2va_pruned-Q4_K.gguf` and use `MiniMaxH3ReferenceToVideo`. Connect the text encoder to `clip`, video VAE to `vae`, and the two images to `ref_images.ref_image_0` and `ref_images.ref_image_1`. Refer to them as `<Picture 1>` and `<Picture 2>`. Preserve both video and audio decode connections. One reference run used 243 frames at 24 fps and 20 Euler steps. Trim to 240 frames for a 10-second deliverable. Verify both streams with `ffprobe` and decode the complete clip.

Stop the instance you started with `ai-vault stop --instance skill-minimax-h3-q4`.

## Reference weights

- `minimax_h3_fl2va_pruned-Q4_K.gguf`, `qwen3vl_32b_minimax_h3-Q2_K_M.gguf`, `minimax_h3_audio_vae_fp32.safetensors`, `minimax_h3_video_vae_fp16.safetensors`, `minimax_h3_ref2va_pruned-Q4_K.gguf`. [unsloth/MiniMax-H3-GGUF at babc040eff00](https://huggingface.co/unsloth/MiniMax-H3-GGUF/tree/babc040eff0084465460ead58fdb8ec44296f8dd)
