# whisperlivekit

[WhisperLiveKit](https://github.com/QuentinFuxa/WhisperLiveKit) is a self-hosted streaming speech-to-text server. Here it runs on CPU as the Streaming speech-to-text backend for the Glyph, which speaks Deepgram's live-transcription WebSocket protocol; WhisperLiveKit serves a Deepgram-compatible `/v1/listen`.

- **URL**: <https://whisper.bensonphillips.dev> (Let's Encrypt via DNS-01, LAN only). No token: anyone on the LAN can use it.
- **Image**: `ghcr.io/quentinfuxa/whisperlivekit:v0.2.28-cpu-diarization-sortformer` (upstream's published CPU image, amd64 only; pinned, bumped by Renovate). Nothing is built here.
- **Model**: `--model base.en --language en`, log level INFO (upstream's default is DEBUG). On CPU it uses SimulStreaming with a Faster-Whisper encoder and a PyTorch Whisper decoder.
- **Pod**: one replica, `Recreate`, port 8000, at most 4 concurrent WebSocket sessions (`--max-concurrent-sessions 4`; upstream's default is 64). Not pinned to a node: the scheduler chooses.
- **Storage**: PVC `whisperlivekit-cache` (5Gi) at `/root/.cache`: the Faster-Whisper encoder under `huggingface/`, the Whisper decoder checkpoint under `whisper/`. Models download on the first start and are reused after.

## On the Glyph

On the **Speech to text** card choose **Streaming**, Token header **None**, and enter:

```text
wss://whisper.bensonphillips.dev/v1/listen?language=en&encoding=linear16&sample_rate=16000&channels=1&interim_results=true
```

`encoding=linear16&sample_rate=16000&channels=1` makes the session take raw 16 kHz 16-bit mono PCM (no ffmpeg). Use `language=en`, not `en-US`. `model` and unknown parameters are ignored. With no audio and no `KeepAlive` for 30 s the server closes the session.

---

## Checks after the merge

### 1. Watch it come up

```bash
kubectl -n whisperlivekit get pods,pvc,ingress,certificate
kubectl -n whisperlivekit logs deploy/whisperlivekit -f
```

- The first start downloads the image (about 1 GB compressed), then the model and a warm-up WAV from GitHub. The port opens only once the model is loaded and warmed up, so the pod stays `0/1` until then. The startup probe allows 15 minutes.
- Logs to expect, in order: `SimulStreaming will use Faster Whisper for the encoder.`, `Model warmed up successfully`, `Using SimulStreaming policy with faster-whisper backend`, then `Uvicorn running on http://0.0.0.0:8000`. A `Warmup file download failed` warning is harmless: the warm-up is skipped (and the `Model warmed up successfully` line with it) and the first session is just slower.
- `Certificate letsencrypt` must be `Ready=True` (DNS-01 takes 1–3 min).

### 2. Health and certificate

```bash
curl -sS https://whisper.bensonphillips.dev/health
# {"status":"ok","backend":"auto","ready":true}

openssl s_client -connect whisper.bensonphillips.dev:443 -servername whisper.bensonphillips.dev </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer
```

`backend` is the configured `--backend` value (`auto`, the default), not the encoder actually chosen; the startup log names that. `/health` answers only once the model is loaded: before that the port refuses connections.

The issuer must be Let's Encrypt, chaining to ISRG Root X1, as the device sees it.

### 3. WebSocket smoke test from a Mac (no device)

Streams a WAV in real time through Traefik exactly as the device does (100 ms binary frames, then `{"type":"CloseStream"}`), prints every message, and times CloseStream to the close. **Not yet run against a live server** (checked only against a local stand-in).

```bash
say -o /tmp/wlk.wav --file-format=WAVE --data-format=LEI16@16000 "The quick brown fox jumps over the lazy dog. Testing one two three."

cat > /tmp/wlk_smoke.py <<'EOF'
import asyncio, json, sys, time, wave
import websockets

URL = "wss://whisper.bensonphillips.dev/v1/listen?language=en&encoding=linear16&sample_rate=16000&channels=1&interim_results=true"
FRAME_MS = 100  # audio per binary frame

async def main(path, url):
    with wave.open(path, "rb") as w:
        if (w.getframerate(), w.getsampwidth(), w.getnchannels()) != (16000, 2, 1):
            sys.exit("need a 16 kHz, 16-bit, mono WAV")
        pcm = w.readframes(w.getnframes())
    step = 16000 * 2 * FRAME_MS // 1000
    try:
        ws = await websockets.connect(url, max_size=None)
    except websockets.InvalidHandshake as e:
        sys.exit(f"handshake refused: {e}")
    async with ws:
        async def reader():
            try:
                async for raw in ws:
                    msg = json.loads(raw)
                    kind = msg.get("type")
                    if kind == "Results":
                        text = msg["channel"]["alternatives"][0]["transcript"]
                        tag = "final  " if msg.get("is_final") else "interim"
                        print(f"{time.monotonic() - t0:6.2f}s {tag} {text!r}")
                    else:
                        print(f"{time.monotonic() - t0:6.2f}s {kind} {raw[:160]}")
            except websockets.ConnectionClosed:
                pass
        t0 = time.monotonic()
        task = asyncio.create_task(reader())
        try:
            for i in range(0, len(pcm), step):
                await ws.send(pcm[i:i + step])
                # Pace in real time, as the device's microphone does.
                await asyncio.sleep(max(0.0, t0 + (i + step) / 32000 - time.monotonic()))
            sent = time.monotonic()
            await ws.send(json.dumps({"type": "CloseStream"}))
        except websockets.ConnectionClosed:
            sent = None
        try:
            await asyncio.wait_for(task, 30)
        except asyncio.TimeoutError:
            print("no close within 30 s")
        if sent is None:
            print(f"server closed the session before CloseStream: code {ws.close_code} {ws.close_reason!r}")
            sys.exit(1)
        waited = time.monotonic() - sent
        print(f"CloseStream to close: {waited:.2f} s, code {ws.close_code} {ws.close_reason!r}")
        print("OK for the device (5 s)" if waited <= 5 else "TOO SLOW for the device's 5 s wait")

asyncio.run(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else URL))
EOF

uv run --no-project --with websockets python /tmp/wlk_smoke.py /tmp/wlk.wav
```

Expected: a `Metadata` message, `interim` Results while the audio plays, `final` Results after CloseStream, a closing `Metadata`, then close code `1000 'CloseStream complete'`.

- **CloseStream to close** must stay under 5 s: the device waits 5 s for the last results and the close. If it is longer, the CPU is not keeping up: use a smaller model (`tiny.en`) or add `--asr-coalesce-min-s 0.75` (upstream's advice when transcription falls behind on CPU) to the args.
- To prove a long session survives the proxy, record a longer WAV (`say` a paragraph, or `say -f some.txt`) of 60 s or more and check it still ends with code 1000. **[unverified]** that nothing between the device and the pod cuts a 60 s stream; the ingress raises Traefik's 60 s upstream read/write deadline to 3600 s, which should cover it.
- A `4400` close with an `Error` message means a query parameter was rejected (the message says which). A `1011` close means a stream timeout or a transcription failure (the `Error` message says which).
- A fifth session while four are open is refused at the handshake: the server closes before accepting, so the upgrade gets HTTP 403 (the script prints `handshake refused`), and the server logs `WebSocket rejected: maximum concurrent sessions reached`.

---

## Changing the model

Edit `--model` in `deployment.yaml` and merge; the pod restarts and downloads the new model into the PVC. Names upstream suggests: `tiny.en`, `tiny`, `base.en`, `base`, `small.en`, `small`, `medium.en`, `medium`, `large-v1`, `large-v2`, `large-v3`, `large`, `large-v3-turbo`. A `.en` model forces English. Each model is stored twice (the Faster-Whisper encoder and the PyTorch decoder), so `medium` and below fit in 5Gi; the large models need the PVC grown first **[rough sizes, unverified]**. A bigger model also needs a longer first start (the startup probe allows 15 minutes) and more memory.

## First guesses

- **Resources**: requests 1 CPU / 1Gi, memory limit 4Gi, no CPU limit. Not measured. The limits assume the pod runs on `b1` (the owner moves it there by hand; the manifest does not pin it). On `b0`, the only control-plane node (about 15 Gi allocatable, about half already in use), this limit and `wyoming-whisper`'s 3Gi together are more than the node can spare. A pod OOM-killed at its limit (`kubectl -n whisperlivekit describe pod` shows `OOMKilled`) is the sign the limit is too low. Check use with `kubectl -n whisperlivekit top pod` during a session.
- **Model**: `base.en` is a guess at the best accuracy that keeps up in real time on a 4-core node. The smoke test's CloseStream time is the measure.

## Notes

- No API token: the server is open to the LAN. To add one later, set `WLK_API_TOKEN` from a Doppler-backed ExternalSecret and put the token in the device's Token header.
- Renovate should keep the `-cpu-diarization-sortformer` suffix when it bumps the tag **[unverified]**. Upstream also publishes `latest-*` and `cu129` (CUDA) tags; neither belongs here.
- The image runs as root, which is why the cache lives at `/root/.cache`. Nothing in the image is stored there at build time, so the PVC hides nothing.
