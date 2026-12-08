#!/bin/bash
# Ses tanıma modelini (~630 MB) derleme sırasında indirir; uygulamanın içine gömülür.
set -euo pipefail
MODEL=openai_whisper-large-v3-v20240930_626MB
python3 -m venv /tmp/hfenv
/tmp/hfenv/bin/pip install -q huggingface_hub
/tmp/hfenv/bin/hf download argmaxinc/whisperkit-coreml --include "$MODEL/*" --local-dir /tmp/wk
/tmp/hfenv/bin/hf download openai/whisper-large-v3 tokenizer.json tokenizer_config.json --local-dir /tmp/tok
rm -rf WhisperModel
cp -R "/tmp/wk/$MODEL" WhisperModel
cp /tmp/tok/tokenizer.json /tmp/tok/tokenizer_config.json WhisperModel/
du -sh WhisperModel
