# Forever

A ready-to-run private server for the **World of Warcraft Forever** beta, with an account sign-up website and a
launcher for Windows, Linux and macOS.

I made it to play the free beta with my friends. It runs
[ForeverCore](https://github.com/Karrz1/ForeverCore) (the `forever` branch of
[Karrz1/TrinityCore](https://github.com/Karrz1/TrinityCore/tree/forever)), packaged with Docker. GitHub Actions
builds the server image whenever ForeverCore has new commits, so the server can update itself (see
[Prebuilt images and automatic updates](#prebuilt-images-and-automatic-updates)).

![In game](docs/screenshots/game.jpg)

| Launcher | Website |
|---|---|
| ![Launcher](docs/screenshots/launcher.png) | ![Website](docs/screenshots/website.png) |
| ![Launcher login](docs/screenshots/launcher-login.png) | ![Character selection](docs/screenshots/game-characters.jpg) |

## How it works

1. **The server** runs in Docker: MySQL, `worldserver`, `bnetserver` (Battle.net login over TLS) and the website.
2. **Players create their account on the website** (open sign-up, rate limited per IP). The website asks the
   worldserver to create it, exactly like the `bnetaccount create` console command.
3. **Players download the launcher** from the website, which offers the right file for their system. On first use
   the launcher prepares the PC: it adds the server to the hosts file and trusts the server's certificate.
4. **They log in once in the launcher and click Play**. The launcher remembers them for 30 days, logs them into
   the game automatically and puts the server's key in the game client (in memory, the game files are not changed).

The launcher and the website are in English, French, Spanish and Portuguese (Latin America), following the system
or browser language.

**Requirements on the player side**: a World of Warcraft Forever client build that ForeverCore supports (installed
with Battle.net). ForeverCore's README lists the current build, **1.60.1.70938** at the time of writing, and the
older builds it still accepts. Other builds will not connect.

**No Blizzard assets**: this repository contains no game client, game data, artwork or logo (only screenshots of the
game running on this server). The launcher and the website use neutral visuals drawn in CSS. The game data the
server needs is extracted from your own client.

## Run the server

You need a Linux server with **Docker** and Docker Compose, 8 GB of RAM to build (4 GB to run), about 20 GB of disk,
and the game client (to extract its data). If you would rather not compile on your server, use the prebuilt images
described below.

```sh
git clone <this repository> forever && cd forever
cp .env.example .env               # passwords, PUBLIC_ADDRESS (public IP or DNS name), WOW_DIR
./scripts/gen-certs.sh             # your own CA + server certificate (never share certs/ca/forever_root_ca.key)
docker compose build               # compiles ForeverCore, takes a while
docker compose run --rm extractor  # extracts the game data from your client into ./data (needs the build first)
docker compose up -d
docker compose logs -f worldserver # the first start imports the database (a few minutes)
```

### Prebuilt images and automatic updates

Compiling ForeverCore on the server is slow, and it does not notice new commits. This repository can instead build
the server image on GitHub and publish it to the GitHub Container Registry, using
[mserajnik/docker-deploy-workflows](https://github.com/mserajnik/docker-deploy-workflows):

- `.github/deploy.yaml` follows `Karrz1/TrinityCore@forever` and publishes `ghcr.io/<you>/forever-server`
  (tags `latest`, `forever` and `forever-<commit>`, for `amd64` and `arm64`).
- `.github/workflows/build-docker-images.yaml` checks for new ForeverCore commits every 6 hours and builds only when
  there are some. Mondays (UTC) are a forced rebuild, which also picks up base image updates. Pushes to `main` that
  touch the Dockerfile, `docker/` or the workflow files run it too, and **Actions > Build and push Docker images >
  Run workflow** starts it by hand (tick *force-rebuild* after changing only the Dockerfile, because the up-to-date
  check compares source commits only).
- The images contain no game data. Extract it once from your own client (below); updates never touch it.

**To use it**

1. Fork this repository **as a public repository** (the workflows build on `arm64` runners too), open its **Actions**
   tab and enable the workflows. Run *Build and push Docker images* once. The first build takes a while.
2. After the first run, open the `forever-server` package on GitHub (Packages) and set its visibility to **Public**,
   so your server can pull it without logging in.
3. Extract the game data once, on the machine that will run the server. `extract.sh` defaults to the `wowf` product;
   `WOW_DIR` is the folder that holds `.build.info`:
   ```sh
   docker run --rm --user "$(id -u):$(id -g)" -e EXTRACT_MMAPS=0 \
     -v "/path/to/World of Warcraft:/wow:ro" -v "$PWD/data:/opt/trinitycore/data" \
     --entrypoint /usr/local/bin/extract.sh ghcr.io/<you>/forever-server:latest
   ```
   Extract again only when the client build or ForeverCore's extractors change (its release notes say so).
4. Run the server from the image instead of building it:
   - **TrueNAS**: [`docker-compose.truenas.yml`](docker-compose.truenas.yml) (Custom App > Install via YAML) has no
     `env_file` and no build step for the server. Replace every `CHANGE_ME`, the IP addresses, and the
     `/mnt/your-volume/Forever/...` paths, and check that the image name uses your lowercase GitHub name.
     It also starts [Watchtower](https://github.com/nicholas-fedor/watchtower) (`nickfedor/watchtower`, the maintained
     fork), which pulls a new image daily at 05:30 and restarts `worldserver` and `bnetserver`.
   - **Plain Docker Compose**: set `image: ghcr.io/<you>/forever-server:latest` on the `worldserver` and `bnetserver`
     services instead of `build:`, and run `docker compose pull && docker compose up -d` to update.

On start, the new `worldserver` applies the new SQL files of the source commit to your databases. **Back up** the
databases before relying on automatic updates: an update restarts the realm (players are disconnected) and a bad
upstream commit would reach your server. To control this, remove the `watchtower` service and the `labels` lines and
redeploy by hand, or pin the source in `.github/deploy.yaml` to a branch you trust.

The website image is not built by the workflow: its Dockerfile expects `web/` as the build context, while the
workflows always build from the repository root. The TrueNAS file builds it on the NAS straight from this repository
(`build.context: https://github.com/<you>/forever_docker.git#main:web`).

### Ports

Forward these ports to the server on your router / firewall (**TCP only**, no UDP needed):

| Port | Service | What for |
|---|---|---|
| 1119 | bnetserver | Battle.net login (TLS) |
| 8081 | bnetserver | login REST API (launcher login, game login ticket) |
| 8085 | worldserver | the game itself, once in the realm |
| 80, 443 | Traefik / Dokploy | the website (HTTP for Let's Encrypt, HTTPS), only if you publish it |

Never expose MySQL (3306) or SOAP (7878): they stay on the internal Docker network.

### The website

It listens on `127.0.0.1:8088`. To publish it on a domain with HTTPS:

- **Traefik**: set `SITE_DOMAIN` in `.env` (and the Traefik network/entrypoint/resolver names if yours differ), then
  ```sh
  docker compose -f docker-compose.yml -f docker-compose.traefik.yml up -d
  ```
- **Dokploy** (what I use, it is simpler): Dokploy builds and runs the compose file from your repository and handles
  the domain with its own Traefik. Step by step: [docs/DOKPLOY.md](docs/DOKPLOY.md).

### Accounts from the console

```sh
docker compose attach worldserver   # leave with Ctrl+P, Ctrl+Q
bnetaccount create mail@example.com Password
```

## Publish the launcher for your server

The launcher is a [Tauri](https://tauri.app) app in `app/` (Rust + HTML/CSS/JS). It holds your server's address
and certificate, so each server publishes its own build. GitHub does it for you, no code to edit:

1. **Fork** this repository on GitHub, then open the **Actions** tab of your fork and enable the workflows
   (GitHub turns them off on forks).
2. In your fork, **Settings > Secrets and variables > Actions > Variables**, add these repository variables:

   | Variable | Value |
   |---|---|
   | `FOREVER_CA_CERT` | the whole text of `certs/ca/forever_root_ca.crt` (the public certificate, **never** the `.key`) |
   | `FOREVER_SERVER_ADDRESS` | public IP or DNS name of your server (`PUBLIC_ADDRESS` in `.env`) |
   | `FOREVER_WEBSITE` | optional, `https://...` of your website (sign-up link and news in the launcher) |
   | `FOREVER_SERVER_NAME` | optional, realm name shown in the launcher (default `Forever`) |

3. **Actions > Launcher > Run workflow**, type a version (e.g. `1.0.0`) and run. About 15 minutes later the
   release **v1.0.0** holds the Windows installer, the Linux AppImage and the macOS dmg. (Pushing a `v*` tag works
   too; without a version, the builds are only kept on the run page.)
4. Point your website at it: `LAUNCHER_REPO=<you>/<fork>` in `.env` (plus `GITHUB_TOKEN` if the fork is private).
   The website then offers each visitor the right file. Other options in `.env.example`.

Players can still change the server in Settings > Server (advanced).

**Building by hand**: set the same variables in your shell (or copy the certificate to
`app/src-tauri/resources/forever_root_ca.crt`), then `cd app && npx @tauri-apps/cli@2 build`
(Linux needs `libwebkit2gtk-4.1-dev`).

The macOS launcher works differently because of Apple's protections: [docs/MACOS.md](docs/MACOS.md). It is not
signed by Apple, so players run `xattr -cr "/Applications/Forever Launcher.app"` once.

## Good to know

- **Patches**: `docker/patches/` takes `*.patch` files that the build applies on top of ForeverCore. It is empty now:
  the three fixes this project carried (surname handling and party invites, the 1.60 contact list request, 360 action
  bar slots) are in ForeverCore. A patch that is already in the source is skipped; one that conflicts stops the build
  with `FAILED (conflicts with source)`. See [its README](docker/patches/README.md).
- **Config overrides**: `Key = Value` lines in `overrides/worldserver.conf` or `overrides/bnetserver.conf`.
- **Update (building on your server)**: `docker compose build --no-cache && docker compose up -d`; new SQL updates
  are applied on start. With the prebuilt images, see above.
- **Database**: the image holds ForeverCore's base database (`TDB_URL` in the Dockerfile) and the updater applies
  everything newer from the source commit. To use a newer database release, change `TDB_URL` and force a rebuild.
- **Using an AI assistant**: [AGENTS.md](AGENTS.md) explains the project and the steps to it.
- **Client build**: leave `CLIENT_BUILD` in `.env` empty, ForeverCore supports the current builds. Set it only to
  accept a build newer than ForeverCore knows (experimental). It also decides which build the website shows.
- **The launcher in `app/`** still looks for the old client layout (`wow_classic_beta`, the `_classic_beta_`
  folder, `WowB.exe`). It has not been updated for the current client, so check that it finds your game folder
  before you publish it to players.

## License

GNU GPL v2.0 or later, like TrinityCore. See [LICENSE](LICENSE).

Not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft is a trademark of Blizzard
Entertainment, Inc. You need your own access to the game.
