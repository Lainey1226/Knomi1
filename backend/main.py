"""Knomi local prototype. Only fictional data on a trusted development Mac."""
from contextlib import asynccontextmanager
from typing import Literal

import httpx
from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, StreamingResponse
from pydantic import BaseModel, ConfigDict, Field
from starlette.background import BackgroundTask
from starlette.middleware.trustedhost import TrustedHostMiddleware

MED = "knomi-medgemma-2-e4b"
MODELS = {MED: 17865, "qwen3.5-4b": 17864}


@asynccontextmanager
async def lifespan(app: FastAPI):
    async with httpx.AsyncClient(trust_env=False, timeout=httpx.Timeout(90, connect=2)) as client:
        app.state.client = client
        yield


app = FastAPI(title="Knomi local API", version="0.1.0", lifespan=lifespan)
app.add_middleware(TrustedHostMiddleware, allowed_hosts=["localhost", "127.0.0.1", "testserver"])


class Message(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    role: Literal["system", "user", "assistant"]
    content: str = Field(min_length=1, max_length=6000)


class Chat(BaseModel):
    model_config = ConfigDict(extra="forbid")
    messages: list[Message] = Field(min_length=1, max_length=12)
    model: Literal["knomi-medgemma-2-e4b", "qwen3.5-4b"] | None = None
    stream: Literal[True] = True
    temperature: float = Field(default=0.35, ge=0, le=1)
    max_tokens: int = Field(default=256, ge=1, le=512)
    chat_template_kwargs: dict[Literal["enable_thinking"], Literal[False]] | None = None


@app.exception_handler(RequestValidationError)
async def invalid_request(request: Request, error: RequestValidationError):
    return JSONResponse({"detail": "Invalid chat request"}, status_code=422)


@app.get("/health")
async def health():
    return {"status": "ok"}


async def discover(client, requested=None):
    for name, port in MODELS.items():
        if requested and requested != name:
            continue
        base = f"http://127.0.0.1:{port}"
        try:
            response = await client.get(base + "/v1/models", timeout=3)
            if response.status_code == 503:
                break
            response.raise_for_status()
            entries = response.json()["data"]
            if entries and (name != MED or any(item["id"] == MED for item in entries)):
                return name, base
        except (httpx.HTTPError, ValueError, KeyError, TypeError):
            continue
    raise HTTPException(503, "Local model unavailable or loading")


@app.get("/v1/models")
async def models(request: Request):
    name, _ = await discover(request.app.state.client)
    return {"data": [{"id": name}]}


@app.post("/v1/chat/completions", response_class=StreamingResponse)
async def chat(body: Chat, request: Request):
    if body.messages[-1].role != "user" or sum(len(m.content) for m in body.messages) > 12000:
        raise HTTPException(422, "Expected a short conversation ending with a user message")
    client = request.app.state.client
    name, base = await discover(client, body.model)
    payload = body.model_dump(exclude={"model", "chat_template_kwargs"})
    if name == MED:
        payload.update(model=name, chat_template_kwargs={"enable_thinking": False})
    upstream = client.build_request("POST", base + "/v1/chat/completions", json=payload)
    try:
        response = await client.send(upstream, stream=True)
    except httpx.TimeoutException:
        raise HTTPException(504, "Model timed out") from None
    except httpx.HTTPError:
        raise HTTPException(502, "Model connection failed") from None
    if response.status_code != 200 or not response.headers.get("content-type", "").startswith("text/event-stream"):
        await response.aclose()
        raise HTTPException(503 if response.status_code == 503 else 502, "Model stream unavailable")
    return StreamingResponse(response.aiter_bytes(), media_type="text/event-stream",
                             headers={"Cache-Control": "no-store", "X-Knomi-Model": name},
                             background=BackgroundTask(response.aclose))
