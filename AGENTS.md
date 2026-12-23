# Instructions for AI coding assistants

This repository runs a private server for the **World of Warcraft Forever** beta, based on
[ForeverCore](https://github.com/Karrz1/ForeverCore) (the `forever` branch of `Karrz1/TrinityCore`). The supported
client builds are the ones ForeverCore lists (1.60.1.70938 is current). Read
`README.md` first; this file adds what an assistant needs to help someone set it up.

## Layout

| Path | What it is |
|---|---|
| `Dockerfile`, `docker/` | Builds ForeverCore at the commit given by `TC_REVISION`, applies `docker/patches/*.patch` (currently none), writes the configs at start (`docker/entrypoint.sh`). |
| `.github/deploy.yaml`, `.github/workflows/build-docker-images.yaml` | GitHub Actions build of `ghcr.io/<owner>/forever-server` whenever ForeverCore has new commits (mserajnik/docker-deploy-workflows). |
| `docker-compose.truenas.yml` | TrueNAS Custom App: prebuilt image, one SETTINGS block, automatic certificates and data extraction, Watchtower. |
| `docker-compose.yml` | Same flow as the TrueNAS file for plain Docker: `setup` (certificates), `extractor` (game data), mysql, worldserver (SOAP on from the first start), bnetserver, web, optional Watchtower (profile `autoupdate`). Overrides: `docker-compose.build.yml` (compile locally), `docker-compose.traefik.yml`, `docker-compose.npm.yml` (Nginx Proxy Manager). |
| `web/` | Website (FastAPI + Jinja): account sign-up through worldserver SOAP, status, launcher downloads, 4 languages (`web/app/i18n.py`). |
| `app/` | Launcher (Tauri 2: Rust in `app/src-tauri/src`, UI in `app/ui`), 4 languages (`i18n.rs`, `ui/i18n.js`). |
| `scripts/` | `gen-certs.sh` (CA + server certificate), `upload-dokploy.sh`, `pkt-dump.py` (packet log reader). |
| `docs/` | `TRUENAS.md`, `DOKPLOY.md`, `NGINX-PROXY-MANAGER.md` (deployment), `MACOS.md` (how the macOS launcher works). |

## Helping someone run their server

1. Linux server with Docker. `cp .env.example .env`: set the three passwords (they must not start with `change-me`),
   `PUBLIC_ADDRESS` (public IP or DNS name), `FOREVER_IMAGE` (their lowercase GitHub name) and `WOW_DIR` (the
   "World of Warcraft" folder of a supported client, default `./client`). Leave `CLIENT_BUILD` empty.
2. `docker compose up -d`. The first start creates the certificates, extracts the game data and imports the database
   by itself. Do not restart during the database import.
3. Ports: TCP 1119, 8081, 8085 forwarded to the server; 80/443 for the website through Nginx Proxy Manager
   (`docs/NGINX-PROXY-MANAGER.md`), Traefik or Dokploy. Only the website goes through the proxy.
4. Dokploy: follow `docs/DOKPLOY.md` (persistent files go to `/etc/dokploy/compose/<app>/files/`).
5. SOAP must stay enabled (it is by default): the website creates accounts through it.

## Publishing their launcher (GitHub Actions)

Explain the steps of "Publish the launcher for your server" in `README.md`: fork (and enable Actions in it), repository **variables**
`FOREVER_CA_CERT` (text of `certs/public/forever_root_ca.crt`) and `FOREVER_SERVER_ADDRESS` (optional
`FOREVER_WEBSITE`, `FOREVER_SERVER_NAME`), then Actions > Launcher > Run workflow with a version (Windows + Linux; tick macOS for the dmg). With the GitHub CLI:

```sh
gh variable set FOREVER_CA_CERT < certs/public/forever_root_ca.crt
gh variable set FOREVER_SERVER_ADDRESS --body "play.example.com"
gh variable set FOREVER_WEBSITE --body "https://play.example.com"
gh workflow run launcher.yml -f version=1.0.0
```

Then `LAUNCHER_REPO=<owner>/<repo>` in the server's `.env` so the website offers the downloads.

## Rules

- **Never** commit, upload or paste `certs/ca/forever_root_ca.key`, `certs/forever.key.pem`, `.env` or passwords.
  `forever_root_ca.crt` is public and is what the launcher needs.
- Do not add Blizzard files: no game client, game data, artwork, logos or download links to the client.
- The client must be a build ForeverCore supports; do not suggest ways to get the beta without access.
- GHCR image names must be lowercase (`ghcr.io/dark-mmo/...`, not `Dark-MMO`).
- Do not redeploy or restart the worldserver during its first database import (an interrupted import leaves a
  half-filled `world` database).
- If the build prints `FAILED (conflicts with source): <patch>`, ForeverCore probably contains that fix already:
  check its source and delete the patch rather than forcing it.
- Extracted game data in `data/` (or `extractedMaps` on TrueNAS) is not part of the image and survives updates.
  Extract again only when the client build or the extractors change.
- The launcher looks for `_forever_\Wow.exe` (product `wowf`) and falls back to the old `_classic_beta_\WowB.exe`; keep both in `config.rs`, the patcher process names and the texts.
- Keep the 4 languages in sync when changing texts (FR, EN, ES, PT); `cargo test --lib` checks the Rust messages.

## Checks

```sh
docker compose config -q                                    # compose files
cd app/src-tauri && FOREVER_CA_CERT="$(cat ../../certs/public/forever_root_ca.crt)" cargo test --lib
```
