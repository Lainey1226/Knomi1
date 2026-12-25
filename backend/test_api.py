import unittest
import httpx
from fastapi.testclient import TestClient
from main import app, MED

CHAT = {"messages": [{"role": "user", "content": "Hello"}]}


class APITests(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self.original = app.state.client if hasattr(app.state, "client") else None
        app.state.client = httpx.AsyncClient(transport=httpx.MockTransport(self.model))
        self.offline = False

    def tearDown(self):
        import asyncio
        asyncio.run(app.state.client.aclose())
        app.state.client = self.original
        self.client.close()

    def model(self, request):
        if self.offline or request.url.port == 17865:
            raise httpx.ConnectError("offline")
        if request.method == "GET":
            return httpx.Response(200, json={"data": [{"id": "qwen"}]})
        return httpx.Response(200, text="data: [DONE]\n\n", headers={"content-type":"text/event-stream"})

    def test_fallback(self):
        r = self.client.post("/v1/chat/completions", json=CHAT)
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.headers["x-knomi-model"], "qwen3.5-4b")
        self.assertIn("[DONE]", r.text)

    def test_requested_model_does_not_switch(self):
        r = self.client.post("/v1/chat/completions", json={**CHAT, "model": MED})
        self.assertEqual(r.status_code, 503)

    def test_offline(self):
        self.offline = True
        self.assertEqual(self.client.get("/health").status_code, 200)
        self.assertEqual(self.client.get("/v1/models").status_code, 503)

    def test_invalid_input_not_echoed(self):
        r = self.client.post("/v1/chat/completions", json={**CHAT, "secret": "private-example"})
        self.assertEqual(r.status_code, 422)
        self.assertNotIn("private-example", r.text)
