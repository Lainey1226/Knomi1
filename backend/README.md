# Knomi local FastAPI service

Development only. Use fictional data on a trusted Mac. No authentication, public deployment, message persistence or Supabase credentials. The iOS app still connects directly to the model servers.

## Setup

From the repository root, start the existing local model with `./StartKnomi.command` in a separate terminal. The backend can start without a model.

```sh
cd backend
python3.13 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m unittest -v
./run.sh
```

Visit http://127.0.0.1:17866/docs for interactive API documentation. Stop with Ctrl+C.

- GET /health reports API availability.
- GET /v1/models reports the selected local model. A 503 means unavailable or still loading.
- POST /v1/chat/completions forwards text and streams server-sent events. The X-Knomi-Model response header identifies the upstream. The client supplies the system instructions and context.

```sh
curl -N http://127.0.0.1:17866/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Say hello in one short sentence."}],"stream":true}'
```

Auto selection tries knomi-medgemma-2-e4b on port 17865 first and Qwen on 17864 if unreachable. A loading model returns 503. Set model to knomi-medgemma-2-e4b or qwen3.5-4b to pin a specific server. No model weights are included.
