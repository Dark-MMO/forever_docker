# Deploying on Dokploy

[Dokploy](https://dokploy.com) runs the whole `docker-compose.yml` (certificates, game data extraction, MySQL,
worldserver, bnetserver, website) from your Git repository and handles the website's domain and HTTPS through its own
Traefik. The server image is the one built by GitHub Actions (see the README: publish it once and make the
`forever-server` package public), so nothing is compiled on the Dokploy server.

## Server requirements

- **Disk**: ~20 GB free (the image, the database and the extracted game data), plus room for the client if you copy it.
- **RAM**: 4 GB to play.
- **Firewall / router**: forward **TCP 1119, 8081 and 8085** to the server. Never open 3306 (MySQL) or 7878 (SOAP).

## 1. Create the application

1. *Create Service* → **Compose**.
2. Provider: your Git repository (fork of this one), branch `main`, path `docker-compose.yml`.
3. Write down the *App Name* Dokploy shows (e.g. `forever-abc123`), used below.

## 2. Environment variables (*Environment* tab)

```env
MYSQL_ROOT_PASSWORD=<random>
DB_PASSWORD=<random>
SOAP_PASSWORD=<random>
PUBLIC_ADDRESS=<public IP or DNS name of the server>
REALM_NAME=Forever
FOREVER_IMAGE=ghcr.io/<your lowercase github name>/forever-server:latest
WOW_DIR=../files/client
DATA_DIR=../files/data
CERTS_DIR=../files/certs
DOWNLOADS_DIR=../files/downloads
```

Generate passwords with `openssl rand -hex 16`. See `.env.example` for the other settings (launcher download links,
sign-up rate limit...). Leave `CLIENT_BUILD` unset: ForeverCore supports the current client builds itself.

## 3. Give the server the game data

Dokploy keeps persistent files in `/etc/dokploy/compose/<App Name>/files/`. Pick one way:

- **Extract on the server (simplest)**: copy your **World of Warcraft** folder (with `.build.info` and `Data`
  directly inside) to `/etc/dokploy/compose/<App Name>/files/client/`, for example with `rsync -a --info=progress2
  "World of Warcraft/" root@SERVER:/etc/dokploy/compose/<App Name>/files/client/`. The first deploy extracts it.
- **Extract on your PC**: run the extractor locally (README, plain Docker Compose), then
  `./scripts/upload-dokploy.sh root@your-server` copies `data/` and your certificates to the application. When
  `data/` is already there the extraction is skipped.

The certificates are created automatically on the first deploy. The public one, which players and the launcher need,
is then `/etc/dokploy/compose/<App Name>/files/certs/public/forever_root_ca.crt`. **Never copy anything ending in
`.key`** off the server.

## 4. Website domain (*Domains* tab)

Service **web**, port **8000**, your domain, HTTPS with Let's Encrypt.

## 5. Deploy

Click **Deploy**. The first time:

1. the `setup` container creates the certificates and the `extractor` extracts the game data (a while);
2. on its first start the worldserver imports the database (a few minutes): **do not redeploy meanwhile**,
   an interrupted import leaves a half-filled `world` database;
3. SOAP is on from this first start; the website creates its SOAP admin account as soon as the databases exist and
   shows "Online" once the worldserver accepts connections, after which sign-ups work;
4. the bnetserver starts as soon as the realm exists.

## Administration

- **Server console**: Dokploy terminal on the `worldserver` container, or over SSH
  `docker attach <App Name>-worldserver-1` (leave with `Ctrl+P`, `Ctrl+Q`).
- **Backup of accounts and characters**:
  ```sh
  docker exec <App Name>-mysql-1 sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --databases auth characters' > backup.sql
  ```
- **Update**: *Redeploy* pulls the newest image (`pull_policy: always`); the worldserver applies new SQL files on start.
  To update without clicking, add the Watchtower profile: `COMPOSE_PROFILES=autoupdate` in the environment.
