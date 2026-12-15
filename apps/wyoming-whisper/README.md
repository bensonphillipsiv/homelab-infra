# wyoming-whisper

[wyoming-faster-whisper](https://github.com/OHF-Voice/wyoming-faster-whisper) is a speech-to-text server speaking the Wyoming protocol over plain TCP. Two clients use it on the LAN: Home Assistant (Assist's speech-to-text) and the Glyph (its "Wyoming" speech-to-text backend).

- **Address**: `192.168.1.116:10300` (MetalLB LoadBalancer, raw TCP, LAN only). No ingress, no TLS, no authentication: Wyoming has none.
- **Image**: `rhasspy/wyoming-whisper` (pinned, bumped by Renovate), CPU, runs as the image's default user (root)
- **Model**: `base-int8` (`rhasspy/faster-whisper-base-int8` on Hugging Face), language `en`
- **Pod**: one replica, `Recreate`, not pinned to a node: the scheduler chooses (`b0`, the control plane, while `b1` is cordoned; the owner moves it to `b1` by hand)
- **Storage**: PVC `wyoming-whisper-data` (5Gi, default storage class) at `/data`: the model downloads there on first start and is loaded from there afterwards

---

## Deploy and verify

### 1. Watch it come up

```bash
kubectl -n wyoming-whisper get pods,pvc,svc
kubectl -n wyoming-whisper logs deploy/wyoming-whisper -f
```

- The PVC must be `Bound` and the Service's `EXTERNAL-IP` `192.168.1.116`.
- On first start the model downloads from Hugging Face before the server listens. The startup probe allows 10 minutes for that.
- The log is quiet at the default level: `INFO:__main__:Ready` once the model is loaded and the server listens. The server logs the download only at debug level (add `--debug` to `args` to see it). **[unverified]** whether Hugging Face's own progress output shows in the pod log.
- The pod turns `1/1` once port 10300 accepts connections, which is when the model is loaded.

### 2. From the LAN

```bash
nc -z -v 192.168.1.116 10300
```

The image's own health check (a Wyoming `describe` → `info` round trip; prints nothing and exits 0 when healthy):

```bash
kubectl -n wyoming-whisper exec deploy/wyoming-whisper -- \
  /usr/src/.venv/bin/python3 -m wyoming_faster_whisper.health_check
```

The same round trip by hand. A Wyoming event is one JSON header line ending in `\n`, followed by `data_length` bytes of JSON data:

```bash
printf '{"type":"describe"}\n' | nc -w 3 192.168.1.116 10300
```

Expected: a header line with `"type": "info"` and a `data_length`, then the info JSON, naming the program `faster-whisper` and the model `base-int8`. **[unverified]** the exact output: not run against the live server.

---

## Home Assistant

Home Assistant runs on the host network (`apps/home-assistant/`), so it cannot resolve cluster DNS names: use the IP.

1. **Settings** > **Devices & services** > **Add integration** > **Wyoming Protocol**. Host `192.168.1.116`, port `10300`.
2. **Settings** > **Voice assistants** > the assistant > **Speech-to-text**: faster-whisper, language English.

**[unverified]** the labels of the "Add integration" button and of the host and port fields, and that the speech-to-text entity is named "faster-whisper" (the program name the server reports): Home Assistant's docs give only the integration's name and the voice-assistant labels.

---

## The Glyph

WebPortal page, **Speech to text** card: **Speech to text** = Wyoming, **Server** `192.168.1.116` (port 10300 is the default), **Language** `en`.

---

## Change the model

Edit `--model` in `deployment.yaml` and merge. The pod restarts (Recreate), downloads the new model into `/data` and listens once it is loaded. Keep `--model` set: without it, this version serves English with a different engine (sherpa, Fluid Speech Pro) instead of Whisper.

| `--model` | Notes |
|-----------|-------|
| `tiny-int8` | Fastest, least accurate |
| `base-int8` | The starting point |
| `small-int8` | More accurate, slower |
| `distil-small.en` | English only; more accurate than `base`, slower. Fine without a prompt; this deployment sets none. |
| `medium-int8` | Slow on this cluster's CPUs |

`tiny`, `base`, `small` and `medium` with `-int8` resolve to `rhasspy/faster-whisper-<size>-int8`. Other names go to faster-whisper's own list (`tiny.en` … `distil-small.en`, `turbo`) or name a Hugging Face CTranslate2 repo. The relative speeds are general guidance, not measured on this cluster. Old models stay in `/data`. Delete them by hand if the 5Gi fills.

---

## Notes

- **Resources are a first guess**: requests 500m CPU / 512Mi, memory limit 3Gi, no CPU limit. The limits assume the pod runs on `b1` (the owner moves it there by hand; the manifest does not pin it). On `b0`, the only control-plane node, this limit and `whisperlivekit`'s 4Gi together are more than the node can spare. A pod OOM-killed at its limit (`kubectl -n wyoming-whisper describe pod` shows `OOMKilled`) is the sign the limit is too low. With no CPU quota the server uses one inference thread per physical core it can see. Revisit after a sitting with `kubectl -n wyoming-whisper top pod` (metrics-server).
- **Probes**: startup and readiness use a TCP connect on 10300: the port only opens once the model is loaded, so a connect is enough to know it is. Liveness runs the image's health check (the Describe → Info round trip) every 30s (timeout 20s, 3 failures), the same tolerances as the image's `HEALTHCHECK`.
- The entrypoint (`docker_run.sh`) supplies `--uri tcp://0.0.0.0:10300`, `--data-dir /data` and `--device cpu`. Container `args` are appended after them.
