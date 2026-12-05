from pathlib import Path
import gradio as gr
import soundfile as sf
import time
import os
from chatterbox.tts_turbo import ChatterboxTurboTTS

ROOT = Path(os.environ["AI_VAULT_ROOT"])
weights = Path(os.environ.get("AI_VAULT_SPEECH_WEIGHTS") or ROOT / "models/chatterbox-turbo")
OUTPUT = Path(os.environ.get("AI_VAULT_OUTPUT", ROOT / "outputs"))
OUTPUT.mkdir(parents=True, exist_ok=True)
model = ChatterboxTurboTTS.from_local(
    weights, device=os.environ.get("AI_VAULT_SPEECH_DEVICE", "cuda")
)


def generate(text):
    text = text.strip()
    if not text:
        raise gr.Error("Enter the words you want spoken.")
    if len(text) > 4000:
        raise gr.Error("Use up to 4,000 characters per generation.")
    waveform = model.generate(text)
    path = OUTPUT / ("speech-" + str(time.time_ns()) + ".wav")
    sf.write(path, waveform.squeeze().cpu().numpy(), model.sr)
    return str(path)


with gr.Blocks(title="AI Vault · Chatterbox Speech", analytics_enabled=False) as demo:
    gr.Markdown(
        "# Local speech generation\nChatterbox Turbo · runs on this computer · original watermark retained"
    )
    text = gr.Textbox(
        label="Text", lines=6, placeholder="Enter the words you want spoken."
    )
    button = gr.Button("Generate speech", variant="primary")
    audio = gr.Audio(label="Generated speech", type="filepath")
    button.click(generate, text, audio, concurrency_limit=1, api_name="generate")
demo.queue(max_size=8).launch(
    server_name="127.0.0.1",
    server_port=int(os.environ.get("AI_VAULT_PORT", "7868")),
    share=False,
    inbrowser=False,
    allowed_paths=[str(OUTPUT.resolve())],
)
