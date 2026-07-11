# Canarytokens-in-Ludus

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Ansible](https://img.shields.io/badge/Ansible-2.9%2B-EE0000?logo=ansible&logoColor=white)](https://www.ansible.com/)
[![Ludus](https://img.shields.io/badge/Ludus-v2-1E88E5)](https://ludus.cloud)
[![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04-E95420?logo=ubuntu&logoColor=white)](https://ubuntu.com/)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-stack-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![Canarytokens](https://img.shields.io/badge/Canarytokens-Thinkst-16A5A5)](https://github.com/thinkst/canarytokens)

Automated deployment of the **Thinkst Canarytokens** token-creation & alert
platform onto a [Ludus](https://ludus.cloud) range, using the official
[`thinkst/canarytokens-docker`](https://github.com/thinkst/canarytokens-docker)
stack driven by Ansible.

## Overview

A single Ubuntu 24.04 Docker host runs the full Canarytokens stack via
docker-compose. Ludus provisions the VM (infrastructure); Ansible installs
Docker and deploys the application (the app layer).

- **Ludus range config**: `ludus/canarytokens-range-config.yml` — the VM
- **Ansible**: `ansible/` — `docker_host` + `canarytokens_app` roles
- **Blueprint**: `ludus/BLUEPRINT.md` — snapshot the infra for reuse

**Range**: `CANARYTOKENS` (rangeNumber 23 → `10.23.10.0/24`)

**VM**: `CANARYTOKENS-canarytokens` (hostname `CANARYTOKENS-ubuntu`) at
`10.23.10.30` — Ubuntu 24.04, 4 vCPU / 8 GB.

### What gets deployed

The `canarytokens-docker` compose stack (services and published host ports):

| Service      | Image                          | Host ports                                   | Role |
|--------------|--------------------------------|----------------------------------------------|------|
| `nginx`      | `thinkst/canarytokens_nginx`   | `80`                                          | Reverse proxy — serves the web UI at `/generate` |
| `frontend`   | `thinkst/canarytokens`         | `8082`                                        | FastAPI/uvicorn token-generation frontend |
| `switchboard`| `thinkst/canarytokens`         | `53` (DNS), `25` (SMTP), `3306`, `6443`, `8083`, `51820/udp` | Alert channels / token trigger listeners |
| `redis`      | `redis:7.0.10`                 | (internal only)                               | State store |

Two **optional lab services** are added by default via a compose override (see
*Alerting*): `mailpit` (local email sink, `:8025`) and `canary-demo-page`
(hosted click-to-trigger demo, `:8090`).

### Access

- **Primary web UI**: `http://10.23.10.30/generate` (via nginx on port 80)
- **Direct frontend**: `http://10.23.10.30:8082/generate`
- **Mailpit** (captured alert email): `http://10.23.10.30:8025`
- **Demo page** (click to fire a token): `http://10.23.10.30:8090`

No authentication by default (this is a lab). See *Application notes* below for
token triggering caveats in an isolated range.

## Prerequisites

- Ludus v2 range deployed from `ludus/canarytokens-range-config.yml` (the VM
  must be up — `rangeState: SUCCESS`).
- Ansible 2.9+ on your control host, plus `sshpass` (the inventory uses password
  auth).
- Network reachability from your control host to `10.23.10.30` (SSH + web).
  **If your control host is on a different Ludus range, see
  [Cross-range networking](#cross-range-networking-ludus) — this is required.**

## Quick start

### 1. Create & deploy the Ludus range (infrastructure)

Push the range config and deploy (via the Ludus MCP or CLI). This builds the
bare Ubuntu VM only.

```bash
ludus range config set -f ludus/canarytokens-range-config.yml
ludus range deploy
```

### 2. Deploy Canarytokens (application)

```bash
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/deploy.yml
```

This runs two roles:
1. **`docker_host`** — installs Docker + compose plugin, and frees host port 53
   (see [Port 53](#port-53-systemd-resolved) below).
2. **`canarytokens_app`** — clones `canarytokens-docker` (branch `master`),
   renders `frontend.env` / `switchboard.env`, generates a WireGuard key seed,
   and runs `docker compose up`.

### 3. Validate

```bash
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/validate.yml
```

### 4. Open the UI

`http://10.23.10.30/generate`

## Cross-range networking (Ludus)

Ludus isolates ranges from each other by default (iptables `LUDUS_DEFAULTS`
chain on each range router). If your Ansible control host lives on a **different
range** (e.g. range 2 reaching range 23), traffic to `10.23.10.30` is dropped at
the CANARYTOKENS router.

To allow it, add an ACCEPT rule on the **CANARYTOKENS router** (`10.23.10.254`)
for your source range router's WAN IP. On the router as root:

```bash
# 192.0.2.X = the WAN-side IP of YOUR range's router (find via traceroute to the
# target: the last 192.0.2.x hop before the destination is the peer router).
iptables -I LUDUS_DEFAULTS -i ens18 -s 192.0.2.102 -j ACCEPT \
  -m comment --comment "accept <your-range> route"
```

Return traffic rides the source router's existing `ESTABLISHED,RELATED` accept,
so only this one inbound rule is needed for connections you initiate.

> **Note:** this rule is **ephemeral** — it is cleared if the CANARYTOKENS range
> is redeployed. It is deliberately *not* part of the blueprint (which captures
> the VM, not router firewall state). Re-add it after a redeploy if needed.

## Port 53 (systemd-resolved)

The switchboard exposes a DNS token channel on host port `53`. Ubuntu's
`systemd-resolved` stub listener occupies `127.0.0.53:53`, which blocks the
container from binding `0.0.0.0:53` ("address already in use"). The
`docker_host` role handles this automatically by setting `DNSStubListener=no`,
repointing `/etc/resolv.conf` at systemd-resolved's real upstream, and
restarting the service. No manual step required.

## Application notes

- **Token triggering in an isolated lab**: `CANARY_DOMAINS` /
  `CANARY_PUBLIC_DOMAIN` default to the lab host. The platform runs and you can
  generate tokens, but DNS/HTTP tokens only *fire* when their domain resolves to
  the switchboard — which needs real DNS delegation. For a self-contained lab
  this is expected; the UI and token generation still work.
## Alerting — three paths

Canarytokens alerts are configured **per token, at creation time** in the
`/generate` UI (or `POST /generate` API): each token takes an **email address**
and/or a **webhook URL** (either or both). There's no global default in the
open-source build — you choose per token.

The switchboard delivers the alert when a token fires. Three paths are wired and
**verified working** in this lab:

| Path | Server setup | Where the alert lands | Best for |
|------|--------------|-----------------------|----------|
| **1. Discord** (Slack/Teams/GChat) | none | your chat channel | quick, no infra |
| **2. Real email** (SMTP/Mailgun/SendGrid) | provider creds | a real inbox | production-like |
| **3. Mailpit** (local sink) | `provider: mailpit` | local web UI `:8025` | fully self-contained lab |

> **Note:** email delivery uses **one** provider at a time
> (`canarytokens_email_provider`). Path 1 (webhook/Discord) is independent and
> can be used on any token regardless of the email provider.

### Path 1 — Discord (or Slack / Google Chat / MS Teams), no server config

Canarytokens detects the provider from the webhook URL prefix and formats the
message natively (`webhook_formatting.py`). Discord URLs start with
`https://discord.com/api/webhooks/...`.

1. Discord: **Server Settings → Integrations → Webhooks → New Webhook** → pick a
   channel → **Copy Webhook URL**.
2. In the Canarytokens UI, create a token and paste that URL into the
   **"Web hook URL"** field. Save.
3. Trigger the token → alert arrives in the channel. *(Verified: switchboard log
   `channel_output_webhook: Successfully sent to https://discord.com/api/webhooks/...`.)*

> **SSRF protection:** at creation the server does a **test POST** to the webhook
> and rejects it unless it returns `2xx`. The check uses `advocate`, which
> **blocks private/RFC1918 addresses** — a webhook at an internal IP
> (`http://10.23.10.30:9000`) is refused; public endpoints like Discord work.
> This range has egress (`block_internet: false`) so it can reach `discord.com`.

### Path 2 — Real email (SMTP / Mailgun / SendGrid)

Set a provider in `group_vars/all.yml` (secrets via Vault, or pass at runtime
with `-e` so nothing lands in git) and run `deploy.yml`:

```yaml
canarytokens_email_provider: "smtp"          # "mailgun" | "sendgrid" | ...
canarytokens_alert_email_from_address: "canary@yourdomain.com"
# Gmail example — needs a Google App Password (2-Step Verification must be ON):
canarytokens_smtp_server: "smtp.gmail.com"
canarytokens_smtp_port: 587
canarytokens_smtp_username: "you@gmail.com"
canarytokens_smtp_password: "{{ vault_smtp_password }}"
```

```bash
# runtime-secret variant (keeps group_vars = none in git):
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/deploy.yml \
  -e canarytokens_email_provider=smtp \
  -e canarytokens_smtp_server=smtp.gmail.com -e canarytokens_smtp_port=587 \
  -e canarytokens_smtp_username=you@gmail.com -e canarytokens_smtp_password='<app-password>' \
  -e canarytokens_alert_email_from_address=you@gmail.com
```

Then set the **destination email** per token in the UI. `mailgun`/`sendgrid` use
API-key vars instead (see group_vars). *(Verified with Gmail: STARTTLS + app
password on :587 delivered; first message may land in Gmail **Spam/All Mail**.)*

### Path 3 — Mailpit local sink (no internet, no creds)

For a fully self-contained lab, run a local [Mailpit](https://mailpit.axllent.org/)
container that **captures** alert emails in a web UI instead of delivering them:

```bash
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/deploy.yml \
  -e canarytokens_email_provider=mailpit
```

This adds a `mailpit` container (via a rendered `docker-compose.override.yml`)
and points the switchboard at `mailpit:1025` with **no auth** (Canarytokens
skips STARTTLS/login when username/password are unset). Set any **destination
email** per token — all captured mail appears at:

**`http://<host>:8025`**  (e.g. `http://10.23.10.30:8025`)

*(Verified: token trigger → alert captured in Mailpit, `To: <token email>`,
`Subject: Canarytokens Alert`.)* Switch back with
`-e canarytokens_email_provider=smtp` (or `none`); the override is auto-removed.

### Triggering a token to test alerts

Generate e.g. a **Web bug / URL** token (fires when its URL is visited) or a
**DNS** token. The token URL/host uses `CANARY_PUBLIC_DOMAIN` (the host IP), so
from a machine with range access: `curl http://10.23.10.30/<token-url>` →
you should get an alert on the configured channel.

> **Rate-limiting:** Canarytokens de-duplicates alerts per token (~60s window).
> Rapid repeated hits log `Token <id> is not alertable at this stage` and only
> one alert is dispatched — this is expected, not an error. Verified working:
> a Discord webhook alert delivered successfully in this lab
> (`channel_output_webhook: Successfully sent to https://discord.com/api/webhooks/...`).

### SVG / image tokens (and why "opening the file" often doesn't fire)

An SVG (or web-image) Canarytoken is a **network tripwire**: it embeds a remote
tracking image (`http://<host>/static/images/<token>.gif`) and fires when that
image is **loaded over the network**. In an isolated lab there are three traps —
all worked around by the hosted demo page below:

1. **Domain doesn't resolve.** The generated SVG points at `CANARY_DOMAINS`
   (`canarytokens.ludus.domain`), which has no DNS in the lab, so the beacon
   never leaves. **Fix:** rewrite the `href` to the host **IP**
   (`http://10.23.10.30/static/images/<token>.gif`).
2. **`file://` can't load a remote image.** Double-clicking a local `.svg`
   (or `.html`) does **not** fire it — browsers block local files from fetching
   remote `http://` resources. *Verified:* rendering the local file triggered
   nothing; the **same content served over HTTP** fired immediately (the
   frontend logged the browser's `GET …/<token>.gif`). **Fix:** serve it over
   HTTP or embed it in a page/wiki/share where images load over the network.
3. **Zero-size images may not be fetched.** The default `width="0" height="0"`
   image is sometimes skipped by the renderer. **Fix:** give it a non-zero size
   for testing.

Example working SVG (`tokens/canary-demo.svg`, IP + non-zero size):

```xml
<svg viewBox="0 0 100 100" width="100" height="100" xmlns="http://www.w3.org/2000/svg">
  <image href="http://10.23.10.30/static/images/<token>.gif" x="0" y="0" width="100" height="100" />
</svg>
```

> Live token files live in `tokens/` and are **gitignored** (they contain a
> working token URL).

#### Hosted demo page (permanent click-to-trigger URL)

The deploy **auto-hosts** a demo page (enabled by default,
`canarytokens_demo_page: true`). The role creates an SVG Canarytoken, caches it
in `<deploy_dir>/demo-page/.token` (reused on re-runs; recreated on a full range
redeploy), renders an `index.html` that loads its beacon, and runs an
`nginx:alpine` container (compose-managed, auto-restart) — so visiting a URL
fires the token, no local-file traps:

> **http://10.23.10.30:8090/**  → fires the token → check Mailpit at
> **http://10.23.10.30:8025**

Controlled by these vars (`group_vars/all.yml`):

```yaml
canarytokens_demo_page: true          # set false to disable + auto-remove it
canarytokens_demo_port: 8090
canarytokens_demo_email: "svg-demo@example.com"   # where the demo alert goes
```

Because it's part of the compose stack, `teardown.yml` removes it too, and
re-running `deploy.yml` keeps the same token (idempotent). *(Verified: visiting
`:8090` fired the token → captured in Mailpit, `To: <token email>`,
`Subject: Canarytokens Alert`.)*

## Configuration

All user-facing variables live in `ansible/inventory/group_vars/all.yml`
(range identity, host IP, repo/branch, domains, ports). To retarget another
range, edit those vars and the matching host in `ansible/inventory/ludus.ini`.

## Playbooks

| Playbook | Purpose |
|----------|---------|
| `deploy.yml`   | Install Docker + deploy the Canarytokens stack |
| `validate.yml` | Check compose status + HTTP endpoints (`/generate` on :80 and :8082) |
| `teardown.yml` | `docker compose down` + remove the deploy dir |

```bash
ansible -i ansible/inventory/ludus.ini canarytokens_docker_hosts -m ping   # connectivity
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/deploy.yml
```

## Reuse via Ludus Blueprint

After a working deployment, snapshot the infra baseline for others — see
`ludus/BLUEPRINT.md`. The blueprint captures the Docker host VM; the application
is (re)deployed with this Ansible so you always get current Canarytokens images.

## Troubleshooting

- **`ansible ... -m ping` fails / SSH refused**: confirm the VM is up and, if
  cross-range, that the router ACCEPT rule above is in place. Test:
  `curl http://10.23.10.30:8082/generate`.
- **`switchboard` restarting, logs show `address already in use` on `:53`**: the
  port-53 fix didn't apply — re-run `deploy.yml` (docker_host role), or on the
  host set `DNSStubListener=no` and restart `systemd-resolved`.
- **`switchboard`/`nginx` restarting with `Temporary failure in name
  resolution` / `host not found in upstream`**: a startup race left stale
  containers. `cd /opt/canarytokens-docker && sudo docker compose up -d
  --force-recreate`.
- **Logs**: `sudo docker compose -f /opt/canarytokens-docker/docker-compose.yml logs <service>`.

## Project structure

```
canarytokens-ludus-lab/
├── ludus/
│   ├── canarytokens-range-config.yml   # Ludus VM definition
│   └── BLUEPRINT.md                    # Blueprint create/apply guide
├── ansible/
│   ├── ansible.cfg                     # (repo root: ../ansible.cfg)
│   ├── inventory/
│   │   ├── ludus.ini                   # target host (10.23.10.30)
│   │   └── group_vars/all.yml          # all user-facing variables
│   ├── playbooks/{deploy,validate,teardown}.yml
│   └── roles/
│       ├── docker_host/                # Docker install + free port 53
│       └── canarytokens_app/           # clone canarytokens-docker + compose up
└── scripts/{setup,validate,teardown}.sh
```
