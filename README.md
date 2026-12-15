# homelab infra

This repository contains the full GitOps-driven IaC setup for my homelab infrastructure.  
It is built to be **fully reproducible**, allowing everything to be easily redeployed from scratch.

---

## Primary Infra

- **Kubernetes**: [Talos Linux](https://www.talos.dev/)
- **GitOps**: [Argo CD](https://argo-cd.readthedocs.io/)
- **Secrets Management**: [Doppler](https://www.doppler.com/) + [External Secrets](https://external-secrets.io/)
- **Automated Dependency Updates**: [Renovate](https://docs.renovatebot.com/)
- **Distrbuted Volumes + Backups**: [Longhorn](https://longhorn.io/)
- **Ingress**: [Traefik](https://traefik.io/) (serving the existing `nginx`-class Ingresses via its ingress-nginx provider)
- **Database**: [CloudNativePG](https://cloudnative-pg.io/)

---

## Applications

### Custom Apps

| App | Repo | Description |
|------|---------------|-------------|
| homeGPT | [bensonphillipsiv/homeGPT](https://github.com/bensonphillipsiv/homeGPT) | Custom AI assistant |
| k8sible | [bensonphillipsiv/k8sible](https://github.com/bensonphillipsiv/k8sible) | Kubernetes Operator for GitOps-driven Ansible playbook execution |
| the-block | [bensonphillipsiv/homelab-builds](https://github.com/bensonphillipsiv/homelab-builds/tree/main/the_block) | Custom inertial remote for triggering home automations and scenes |

### OpenSource Apps

| App | Repo | Description |
|-------------|----------------------|-------------|
| Argo CD | [argoproj/argo-cd](https://github.com/argoproj/argo-cd) | GitOps continuous deployment tool for Kubernetes |
| AWX | [ansible/awx](https://github.com/ansible/awx) | Server for Ansible automation |
| cert-manager | [cert-manager/cert-manager](https://github.com/cert-manager/cert-manager) | Automates TLS certificate management in Kubernetes |
| ESPHome | [esphome/esphome](https://github.com/esphome/esphome) | Simple control of ESP32 devices |
| External Secrets | [external-secrets/external-secrets](https://github.com/external-secrets/external-secrets) | Kubernetes secret management |
| Grafana | [grafana/grafana](https://github.com/grafana/grafana) | Monitoring and observability platform |
| Home Assistant | [home-assistant/core](https://github.com/home-assistant/core) | Open-source home automation platform |
| Homepage | [gethomepage/homepage](https://github.com/gethomepage/homepage) | Personal dashboard |
| LaraPaper | [usetrmnl/larapaper](https://github.com/usetrmnl/larapaper) | Self-hosted TRMNL server (Laravel); alternative to Terminus |
| Longhorn | [longhorn/longhorn](https://github.com/longhorn/longhorn) | Distributed block storage and backups for Kubernetes |
| mediamtx | [bluenviron/mediamtx](https://github.com/bluenviron/mediamtx) | RTSP/RTMP/HTTP media streaming server |
| metrics-server | [kubernetes-sigs/metrics-server](https://github.com/kubernetes-sigs/metrics-server) | Resource metrics API for Kubernetes |
| MQTT | [mqtt/mqtt.github.io](https://github.com/mqtt/mqtt.github.io) | Lightweight, publish-subscribe messaging protocol for small IoT sensors and devices.  |
| n8n | [n8n-io/n8n](https://github.com/n8n-io/n8n) | Workflow AI automation tool |
| Node-RED | [node-red/node-red](https://github.com/node-red/node-red) | Flow-based development tool for home automation |
| Postgres | [cloudnative-pg/cloudnative-pg](https://github.com/cloudnative-pg/cloudnative-pg) | PostgreSQL 17 managed by the CloudNativePG operator |
| Traefik | [traefik/traefik](https://github.com/traefik/traefik) | Ingress controller (replaced the retired ingress-nginx) |
| Tailscale | [tailscale/tailscale](https://github.com/tailscale/tailscale) | VPN based on WireGuard |
| Terminus | [usetrmnl/terminus](https://github.com/usetrmnl/terminus) | Self-hosted TRMNL server; dashboard source for the Glyph |
| WhisperLiveKit | [QuentinFuxa/WhisperLiveKit](https://github.com/QuentinFuxa/WhisperLiveKit) | Streaming speech-to-text (Deepgram-compatible WebSocket) for the Glyph |
| Wyoming Whisper | [OHF-Voice/wyoming-faster-whisper](https://github.com/OHF-Voice/wyoming-faster-whisper) | Wyoming speech-to-text server (faster-whisper) for Home Assistant and the Glyph |

---
