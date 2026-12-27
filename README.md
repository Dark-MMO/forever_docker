# Forever

A ready-to-run private server for the **World of Warcraft Forever** client, with an account sign-up website and a
launcher for Windows and Linux (and macOS on request).

It runs [ForeverCore](https://github.com/Karrz1/ForeverCore) (the `forever` branch of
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
with Battle.net). ForeverCore accepts **1.60.1.71542** (added 18 December 2026); its repository lists what it
accepts today. Other builds will not connect.

**No Blizzard assets**: this repository contains no game client, game data, artwork or logo (only screenshots of the
game running on this server). The launcher and the website use neutral visuals drawn in CSS. The game data the
server needs is extracted from your own client.

## Run the server on TrueNAS

Everything is in [`docker-compose.truenas.yml`](docker-compose.truenas.yml). The step-by-step guide, with the whole
file ready to copy and troubleshooting, is [docs/TRUENAS.md](docs/TRUENAS.md). On the first start it creates the certificates,
extracts the game data from your client, creates the databases and starts the servers and the website.

**You need**: TrueNAS SCALE 24.10 or newer with Apps set up, 4 GB of free RAM (8 GB is more comfortable), about 20 GB
of free disk, and a World of Warcraft Forever client. The server is compiled on GitHub, not on the NAS.

### 1. Publish the server image (once)

1. Open the **Actions** tab of this repository (it must be **public**) and enable the workflows.
2. Run **Build and push Docker images > Run workflow**. The first build takes a while.
3. Open the `forever-server` package (Packages) and set its visibility to **Public**.

If you forked the repository, replace `dark-mmo` (lowercase) and `Dark-MMO` in `docker-compose.truenas.yml` with your
GitHub name.

### 2. Copy the game client to the NAS

Create a dataset for the server, for example `tank/Forever`, and copy your whole **World of Warcraft** folder into
`/mnt/tank/Forever/client` (over SMB, for example). `.build.info` and `Data` must be directly inside `client`.
The other folders are created for you.

### 3. Install the app

1. Edit the **SETTINGS** block at the top of `docker-compose.truenas.yml`: time zone, LAN IP, public address, three
   passwords (letters and digits) and your pool name in the folder paths.
2. In TrueNAS, open **Apps > Discover Apps**, then the menu next to *Custom App* > **Install via YAML**. Name it
   `forever`, paste the file and save.

### 4. Wait for the first start

Extracting the game data and importing the database take a while. Follow the logs from the app's page:

| Container | What you should see |
|---|---|
| `setup` | `setup done`, then it stops (normal) |
| `extractor` | three extraction steps and `[extract] done`, then it stops (normal) |
| `worldserver` | waits for the game data, imports the database, then `World initialized` |
| `bnetserver` | waits for the realm, then listens |

Do not restart or redeploy the app during the first database import: an interrupted import leaves a half-filled
`world` database. If that happens, stop the app, empty the `database` folder and start again (this erases accounts
and characters, so only do it on a new server).

### 5. Create an account

Open `http://<NAS IP>:8088`, or use the worldserver console from the TrueNAS shell:

```sh
sudo docker attach "$(sudo docker ps -qf name=worldserver)"   # leave with Ctrl+P, Ctrl+Q
bnetaccount create mail@example.com Password
```

The website is plain HTTP. Do not forward port 8088 to the internet; put it behind an HTTPS reverse proxy instead.

### 6. Connect a player

The game client always logs in to the name `trinity.actual.battle.net`, so each player's PC needs three things:

1. A hosts file line: `<server IP> trinity.actual.battle.net` (players on your LAN use the NAS LAN IP).
2. Trust in your certificate. Copy `certs/public/forever_root_ca.crt` from the NAS (the website offers it too) and,
   on Windows, run in an administrator prompt: `certutil -addstore -f Root forever_root_ca.crt`.
3. A launcher that starts the game against your server: the one this repository builds for you (see
   [Publish the launcher for your server](#publish-the-launcher-for-your-server)), or ForeverCore's
   [WoWForeverLauncher.exe](https://github.com/Karrz1/Karrz-playerbots-wow-forever/releases/latest/download/WoWForeverLauncher.exe)
   (pick *join* and enter the server's address).

### Prebuilt images and automatic updates

GitHub Actions looks for new ForeverCore commits once a day (06:17 UTC) and builds
`ghcr.io/<you>/forever-server` when there are some, with a forced rebuild on Mondays (UTC). Watchtower, part of the
app, pulls the new image daily at 05:30 and restarts `worldserver` and `bnetserver`. New SQL files are applied on
start. GitHub switches off scheduled workflows in a public repository after 60 days without activity, so check the
Actions tab if updates stop.

**Back up** the databases, as an update can change them. From the TrueNAS shell:

```sh
sudo sh -c 'docker exec "$(docker ps -qf name=mysql)" sh -c \
  "mysqldump -uroot -p\"\$MYSQL_ROOT_PASSWORD\" --single-transaction --databases auth characters" \
  > /mnt/tank/Forever/backup.sql'
```

To update by hand instead, remove the `watchtower` service from the YAML.

### Maintenance

- **New client build**: copy the updated client to `client`, empty `extractedMaps` (including hidden files) and
  restart the app to extract again. Change `game_version` in the settings.
- **Server options**: add `Key = Value` lines to `overrides/worldserver.conf` and restart. ForeverCore's
  [optional switches](https://github.com/Karrz1/ForeverCore/blob/forever/doc/OptionalServerOptions.md) go there.
  This image turns the in-game shop on; `Classic.Shop.Enabled = 0` restores ForeverCore's default.
- **Certificate renewal**: the server certificate lasts 825 days. Delete `certs/forever.cert.pem` and restart the
  app. The root CA stays the same, so players have nothing to do.
- **Keep private**: everything in `certs/ca/` ending in `.key`, and `certs/forever.key.pem`.
- **Player bots** are on ForeverCore's `forever-bots` branch and are not part of this image.

## Player bots (optional)

A second image adds the [ForeverBots](https://github.com/Karrz1/Karrz-playerbots-wow-forever) player bots, built from
the `forever-bots` branch of ForeverCore.

1. **Back up** your databases: bots add tables to `characters` and change some world data.
2. Run **Actions > Build player bots image > Run workflow**, then make the `forever-server-bots` package **Public**.
   After that it builds by itself when `forever-bots` changes.
3. TrueNAS: set `server_image` to `ghcr.io/dark-mmo/forever-server-bots:latest` and redeploy. Plain Docker Compose:
   set `FOREVER_IMAGE` in `.env` to the same name.

The `bots-db` service creates the shared `playerbot` database on the first start. Allow about 3 GB of RAM for the
server plus 4 MB per bot. The default is 100 world bots (`max_world_bots`, or `PLAYERBOTS_MAX`). Other bot settings go
in `overrides/playerbot.conf` as `Key = Value` lines.

The `.bot` commands and the `/fb` window need a GM account (`account set gmlevel <account> 3 -1` in the worldserver
console) and the add-on: copy `ForeverBots` and `ForeverBotsLang` from `src/modules/PlayerbotV2/Addon` on the
`forever-bots` branch into `_forever_\Interface\AddOns`.

## Server releases

Each new ForeverCore build gets a GitHub release: `server-<commit>` for the normal server and `bots-<commit>` for the
bots server. GitHub checks once a day, so each server gets at most one scheduled release a day. The launcher's release stays marked as *Latest*.

## Run the server with plain Docker Compose

Any Linux server with Docker and Docker Compose. Like the TrueNAS file, it uses the image built by GitHub Actions
(see [Prebuilt images and automatic updates](#prebuilt-images-and-automatic-updates): publish it once and make the
package public), so the server is not compiled on your machine.

```sh
git clone https://github.com/Dark-MMO/forever_docker.git && cd forever_docker
cp .env.example .env     # passwords, PUBLIC_ADDRESS (public IP or DNS name), FOREVER_IMAGE (your lowercase GitHub name)
cp -r "/path/to/World of Warcraft" client     # or set WOW_DIR in .env to the folder that holds .build.info and Data
docker compose up -d
docker compose logs -f worldserver            # wait for "World initialized"
```

The first start creates the certificates (`certs/`), extracts the game data from your client (`data/`), creates and
imports the databases, and starts the servers and the website. Later starts skip what is already there. Passwords that
still begin with `change-me` stop the start, on purpose. Do not restart the stack during the first database import.

- **Updates**: `docker compose up -d` pulls the newest image. For automatic updates, start the stack with
  `docker compose --profile autoupdate up -d` (or `COMPOSE_PROFILES=autoupdate` in `.env`): Watchtower then pulls a
  new image daily at 05:30 and restarts the realm.
- **Compile it yourself instead** (8 GB of RAM, 30+ minutes):
  `docker compose -f docker-compose.yml -f docker-compose.build.yml build`, then the same with `up -d`.
- **After a client update**: empty `data/` (hidden files too) and run `docker compose up -d` again to extract again.
- **Sign-ups work from the first start**: the worldserver enables SOAP by default and the website creates its SOAP
  admin account as soon as the databases exist. `docker compose ps` shows `worldserver` as `healthy` once SOAP answers.

### Ports

Forward these ports to the server on your router / firewall (**TCP only**, no UDP needed):

| Port | Service | What for |
|---|---|---|
| 1119 | bnetserver | Battle.net login (TLS) |
| 8081 | bnetserver | login REST API (launcher login, game login ticket) |
| 8085 | worldserver | the game itself, once in the realm |
| 80, 443 | Nginx Proxy Manager / Traefik / Dokploy | the website (HTTP for Let's Encrypt, HTTPS), only if you publish it |

Never forward MySQL (3306) or SOAP (7878) on your router. With plain Docker Compose both stay on the internal Docker
network. The TrueNAS file also publishes 3306 on your LAN for database tools; remove those two `ports` lines under
`mysql` if you do not need that.

### The website

With plain Docker Compose it listens on `127.0.0.1:8088`, plain HTTP. To publish it on a domain with HTTPS, put one
of these in front of it. Only the website goes through a reverse proxy; the game ports above are forwarded directly.

- **Nginx Proxy Manager**: [docs/NGINX-PROXY-MANAGER.md](docs/NGINX-PROXY-MANAGER.md). Set `NPM_NETWORK` in `.env`, then
  ```sh
  docker compose -f docker-compose.yml -f docker-compose.npm.yml up -d
  ```
  and add a Proxy Host to `forever-web`, port `8000`. NPM on another machine or as a TrueNAS app works too (the guide
  explains it).
- **Traefik**: set `SITE_DOMAIN` in `.env` (and the Traefik network/entrypoint/resolver names if yours differ), then
  ```sh
  docker compose -f docker-compose.yml -f docker-compose.traefik.yml up -d
  ```
- **Dokploy**: it runs the compose file from your repository and handles the domain with its own Traefik. Step by
  step: [docs/DOKPLOY.md](docs/DOKPLOY.md).

### Accounts from the console

```sh
docker compose attach worldserver   # plain Docker Compose; leave with Ctrl+P, Ctrl+Q
bnetaccount create mail@example.com Password
```

## Publish the launcher for your server

The launcher is a [Tauri](https://tauri.app) app in `app/` (Rust + HTML/CSS/JS). It holds your server's address
and certificate, so each server publishes its own build. GitHub builds it for you, no code to edit. It looks for
`_forever_\Wow.exe` (Battle.net product `wowf`).

1. **Fork** this repository on GitHub, then open the **Actions** tab of your fork and enable the workflows
   (GitHub turns them off on forks).
2. In your fork, **Settings > Secrets and variables > Actions > Variables > New repository variable**, add:

   | Variable | Value |
   |---|---|
   | `FOREVER_CA_CERT` | the whole text of `certs/public/forever_root_ca.crt` from your server (the public certificate, **never** a `.key`) |
   | `FOREVER_SERVER_ADDRESS` | public IP or DNS name of your server (`PUBLIC_ADDRESS` in `.env`) |
   | `FOREVER_WEBSITE` | optional, `https://...` of your website (sign-up link and news in the launcher) |
   | `FOREVER_SERVER_NAME` | optional, realm name shown in the launcher (default `Forever`) |

   Show the certificate with `cat certs/public/forever_root_ca.crt` (plain Docker Compose) or open that file in the
   `certs/public` folder you set up on TrueNAS, and paste everything, including the `BEGIN` and `END` lines.
3. **Actions > Launcher > Run workflow**, type a version (for example `1.0.0`) and run. About 15 minutes later the
   release **v1.0.0** holds the **Windows installer** (`.exe`, plus a portable `forever-launcher.exe`) and the
   **Linux AppImage**. Tick *macOS* in the same form to build the dmg too. Pushing a `v*` tag publishes a Windows +
   Linux release as well; without a version the builds are only kept on the run page.
4. Point your website at it: `LAUNCHER_REPO=<you>/<fork>` in `.env` (plus `GITHUB_TOKEN` if the fork is private).
   The website then offers each visitor the right file. Other options in `.env.example`.

Players can still change the server in Settings > Server (advanced). **Linux players** need Wine or Proton to run the
game itself; the launcher picks the runner and prefix in its settings.

**Test it once yourself before you share it**: install the Windows build on a PC with the current Forever client, log
in and press Play. The launch step relies on how the client reads its login ticket from the Battle.net registry
(`Launch Options\WoWF` and `\WoW`, both are written) and on the encryption key it finds in the running game. If the game
starts but shows its own login screen, or does not connect, check the launcher's log and open an issue.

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
- **Update**: with the prebuilt image `docker compose up -d` (it pulls); when compiling yourself, add
  `-f docker-compose.build.yml` and `build --no-cache` first. New SQL updates are applied on start.
- **Database**: the image holds ForeverCore's base database (`TDB_URL` in the Dockerfile) and the updater applies
  everything newer from the source commit. To use a newer database release, change `TDB_URL` and force a rebuild.
- **Using an AI assistant**: [AGENTS.md](AGENTS.md) explains the project and the steps to it.
- **Client build**: with plain Docker Compose, leave `CLIENT_BUILD` in `.env` empty, ForeverCore supports the current builds. Set it only to
  accept a build newer than ForeverCore knows (experimental). It also decides which build the website shows.

## License

GNU GPL v2.0 or later, like TrinityCore. See [LICENSE](LICENSE).

Not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft is a trademark of Blizzard
Entertainment, Inc. You need your own access to the game.
