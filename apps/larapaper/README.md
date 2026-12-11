# larapaper

[LaraPaper](https://github.com/usetrmnl/larapaper) (formerly `byos_laravel`) is a self-hosted TRMNL server written in Laravel. It runs alongside [`apps/terminus`](../terminus/README.md); neither replaces the other.

- **URL**: https://larapaper.bensonphillips.dev (Let's Encrypt via DNS-01, LAN only)
- **Image**: `ghcr.io/usetrmnl/larapaper` (pinned, bumped by Renovate). Read the release notes before merging a bump: upstream flags breaking changes and security releases there.
- **Pod**: one container. s6-overlay runs nginx + php-fpm (port 8080), the Laravel queue worker, and the scheduler. `AUTORUN_ENABLED=true` runs `migrate` and `storage:link` at boot. A `db-setup` init container only makes sure the SQLite file exists.
- **Database**: SQLite at `/var/www/html/database/storage/database.sqlite` on PVC `larapaper-database` (1Gi). Sessions, cache, and the job queue use the same database.
- **Storage**: PVC `larapaper-generated` (2Gi) holds the rendered device images.
- **Rendering**: headless Chromium (Puppeteer) + ImageMagick in the container, hence the 2Gi memory limit.

---

## Before the first sync: Doppler

Add one key to the Doppler config the `doppler-token` service token points at:

| Doppler key | Value | Why |
|-------------|-------|-----|
| `LARAPAPER_APP_KEY` | output of `echo "base64:$(openssl rand -base64 32)"` (keep the `base64:` prefix) | Laravel encryption key (sessions, cookies, encrypted columns). Must stay stable: changing it logs everyone out and breaks anything already encrypted. |

Nothing else is secret. Do not commit the value anywhere.

---

## Deploy and verify

### 1. Watch it come up

```bash
kubectl -n larapaper get pods -w
kubectl -n larapaper logs deploy/larapaper -c db-setup      # the sqlite file listing
kubectl -n larapaper logs deploy/larapaper | head -80       # AUTORUN: migrations, storage:link, then nginx/php-fpm/queue/scheduler
kubectl -n larapaper get certificate,externalsecret,pvc
```

- `ExternalSecret larapaper` must be `SecretSynced`.
- `Certificate letsencrypt` must be `Ready=True` (DNS-01 takes 1–3 min).
- Check that the queue worker and the scheduler are running:

```bash
kubectl -n larapaper exec deploy/larapaper -- ps aux | grep -E "queue:work|schedule:work" | grep -v grep
```

### 2. Certificate and HTTPS

```bash
openssl s_client -connect larapaper.bensonphillips.dev:443 -servername larapaper.bensonphillips.dev </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer
curl -sS -o /dev/null -w '%{http_code}\n' https://larapaper.bensonphillips.dev/healthcheck   # 200
curl -sS https://larapaper.bensonphillips.dev/login | grep -o 'https://larapaper[^"]*' | head -3   # asset links must be https://, never http://
```

If asset links come out as `http://` (mixed content, unstyled page), `FORCE_HTTPS` / `TRUSTED_PROXIES` isn't taking effect. Check the ConfigMap is mounted (`kubectl -n larapaper exec deploy/larapaper -- env | grep -E 'FORCE_HTTPS|TRUSTED_PROXIES|APP_URL'`).

### 3. First login

Do this immediately. **Registration is always open for the first account**, which becomes the owner. Open https://larapaper.bensonphillips.dev, register, and keep the credentials in Doppler if you like (`LARAPAPER_ADMIN_LOGIN` / `LARAPAPER_ADMIN_PASSWORD`; the cluster does not use them). Further sign-ups stay closed (`MULTIUSER_REGISTRATION_ENABLED` is unset). Do not set the old `REGISTRATION_ENABLED`; upstream removed it in 0.46.0.

### 4. Smoke test `/api/setup` from the LAN

Turn on **Permit Auto-Join** in the header first. It switches itself off after 15 minutes and only works while exactly one user exists. Then:

```bash
curl -sS -i https://larapaper.bensonphillips.dev/api/setup \
  -H 'ID: 02:47:4C:59:50:02' \
  -H 'Model: glyph_v1' \
  -H 'FW-Version: 0.1.0' \
  -H 'User-Agent: Glyph/smoke' \
  -H 'Content-Type: application/json'
```

Expected: `200` with an `api_key` and an `image_url` whose host is `https://larapaper.bensonphillips.dev`. That host proves `APP_URL` and the proxy settings are right. Then delete the fake device on the Devices page.

### 5. Per device

- **Auto-join**: turn on Permit Auto-Join, then point the device at `https://larapaper.bensonphillips.dev` (TRMNL firmware 1.4.6+: "Custom Server"; the Glyph: its server URL setting). The device shows up on the Devices page.
- **Manual**: Devices → Add New Device with the MAC and API key.
- **Glyph (400×300, 1-bit)**: **[unverified]** whether LaraPaper allows custom device models/resolutions the way Terminus does (`glyph_v1`). Check Devices → the Glyph → model list after the first `/api/setup`, and record the answer here.

---

## Backup / restore

The whole state is one SQLite file plus the generated images:

```bash
kubectl -n larapaper cp deploy/larapaper:/var/www/html/database/storage/database.sqlite ./larapaper-$(date +%F).sqlite
```

To restore, scale to 0, copy the file into the PVC (for example with a throwaway pod mounting `larapaper-database`), then scale back to 1. Longhorn snapshots of `larapaper-database` also work.

---

## Notes

- `APP_TIMEZONE=UTC` follows upstream's recommendation (Terminus runs `America/Chicago`).
- `TRUSTED_PROXIES=*` is fine because the Service is ClusterIP and only the ingress (Traefik) reaches it.
- The image's own `TRUSTED_PROXY=cloudflare` default is the serversideup nginx real-IP setting, not Laravel's. It is left alone; access logs will show ingress pod IPs.
- The optional `byos-transform-runner` sidecar (non-JS transforms; needs `seccomp`/`apparmor` unconfined) is not deployed.
- `docker/prod/docker-compose.yml` upstream is the reference this deployment mirrors.
