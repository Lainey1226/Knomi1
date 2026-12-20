#!/bin/zsh
set -eu
export PATH="/opt/homebrew/bin:$PATH"
manifest="$HOME/.ollama/models/manifests/registry.ollama.ai/library/qwen3.5/4b-q4_K_M"
if [[ ! -f "$manifest" ]]; then ollama pull qwen3.5:4b-q4_K_M; fi
digest=$(python3 -c 'import json,sys;print(next(x["digest"].replace(":","-") for x in json.load(open(sys.argv[1]))["layers"] if x["mediaType"]=="application/vnd.ollama.image.model"))' "$manifest")
exec /opt/homebrew/opt/ollama/libexec/lib/ollama/llama-server --host 127.0.0.1 --port 17864 --device none --no-op-offload --no-kv-offload -ngl 0 --reasoning off -c 4096 -np 1 -m "$HOME/.ollama/models/blobs/$digest"
