# Deploy on TrueNAS SCALE

For TrueNAS SCALE 24.10 or newer. The compose file below matches
[`docker-compose.truenas.yml`](../docker-compose.truenas.yml), with placeholder passwords.

## Before you install

1. **Server image**: in this repository's **Actions** tab, run **Build and push Docker images**, then set the
   `forever-server` package to **Public**.
2. **Game client**: copy your **World of Warcraft** folder to `/mnt/<pool>/Forever/client`, with `.build.info` and
   `Data` directly inside. If `extractedMaps` already holds the extracted data, extraction is skipped.

## Install

1. Copy the compose file below and edit the **SETTINGS** block: time zone, IP addresses, pool name (replace `tank`)
   and three passwords of your own (letters and digits only). The install stops while they start with `CHANGE_ME`.
2. Go to **Apps > Discover Apps**, open the menu next to *Custom App* and choose **Install via YAML**.
3. Name it `forevercore`, paste the file and save.
4. Wait until the `worldserver` log shows `World initialized`. Do not redeploy during the first database import.
5. Create an account at `http://<NAS IP>:8088`.

To connect players, see [Connect a player](../README.md#6-connect-a-player).

Do not commit your real passwords to the repository, and do not forward ports 3306 or 8088 on your router.

## Compose file

```yaml
# ForeverCore on TrueNAS SCALE 24.10 or newer: Apps > Discover Apps > (menu) > Install via YAML.
#
# 1. Publish the server image once with GitHub Actions (see README).
# 2. Copy your "World of Warcraft" folder to the NAS.
# 3. Edit the SETTINGS block below, paste this whole file into TrueNAS and install.
#
# The app then creates the certificates, extracts the game data, imports the database and starts.

# ============================ SETTINGS (edit only this block) ============================
x-settings:
  # Server image. For player bots use: ghcr.io/dark-mmo/forever-server-bots:latest
  server_image: &image ghcr.io/dark-mmo/forever-server:latest
  # Only used by the bots image: "1" = bots on, "0" = off; how many world bots may be online
  bots_enabled: &bots_on "1"
  max_world_bots: &bots_max "100"

  timezone: &tz "America/New_York"
  # LAN IP of your TrueNAS box
  lan_ip: &lan_ip "192.168.1.50"
  # What players connect to: the same LAN IP, or your public IP / DNS name for internet play
  public_address: &public_address "192.168.1.50"
  lan_netmask: &netmask "255.255.255.0"
  realm_name: &realm "Forever"
  # The client build your players run (only shown on the website)
  game_version: &game_version "1.60.1.71542"

  # Passwords: letters and digits only. Set them before the first install.
  mysql_root_password: &root_pw "CHANGE_ME_ROOT"
  database_password: &db_pw "CHANGE_ME_DB"
  soap_password: &soap_pw "CHANGE_ME_SOAP"

  # Folders on the NAS (replace "tank" with your pool name)
  wow_client: &wow_path /mnt/tank/Forever/client      # holds .build.info and Data
  database: &db_path /mnt/tank/Forever/database
  game_data: &data_path /mnt/tank/Forever/extractedMaps
  certificates: &certs_path /mnt/tank/Forever/certs
  public_cert: &public_path /mnt/tank/Forever/certs/public
  config_overrides: &overrides_path /mnt/tank/Forever/overrides
  launcher_downloads: &downloads_path /mnt/tank/Forever/downloads
# =========================================================================================

x-db-env: &db-env
  TZ: *tz
  DB_HOST: mysql
  DB_PORT: "3306"
  DB_USER: trinity
  DB_PASSWORD: *db_pw

x-auto-update: &auto-update
  com.centurylinklabs.watchtower.enable: "true"

services:
  # Runs once per start: checks the settings and creates the certificates if they are missing.
  setup:
    image: *image
    pull_policy: always
    restart: "no"
    network_mode: none
    environment:
      ROOT_PW: *root_pw
      DB_PW: *db_pw
      SOAP_PW: *soap_pw
    entrypoint: ["/bin/bash", "-c"]
    command:
      - |
        set -eu
        for p in "$$ROOT_PW" "$$DB_PW" "$$SOAP_PW"; do
          case "$$p" in CHANGE_ME*|"") echo "ERROR: set the three passwords in the SETTINGS block"; exit 1;; esac
          case "$$p" in *[!A-Za-z0-9]*) echo "ERROR: passwords may hold letters and digits only"; exit 1;; esac
        done

        D=/certs; CA=$$D/ca; HOST=trinity.actual.battle.net
        mkdir -p "$$CA" "$$D/public"
        umask 077
        if [ ! -s "$$D/forever.cert.pem" ] || [ ! -s "$$D/forever.key.pem" ]; then
          if [ ! -s "$$CA/forever_root_ca.key" ]; then
            openssl req -x509 -newkey rsa:4096 -sha256 -nodes -days 3650 \
              -keyout "$$CA/forever_root_ca.key" -out "$$CA/forever_root_ca.crt" \
              -subj "/CN=Forever Private Root CA" \
              -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
              -addext "keyUsage=critical,keyCertSign,cRLSign" \
              -addext "nameConstraints=critical,permitted;DNS:actual.battle.net"
          fi
          openssl req -newkey rsa:2048 -sha256 -nodes -keyout "$$D/forever.key.pem" \
            -out /tmp/server.csr -subj "/CN=$$HOST"
          printf '%s\n' "basicConstraints=critical,CA:FALSE" \
            "keyUsage=critical,digitalSignature,keyEncipherment" "extendedKeyUsage=serverAuth" \
            "subjectAltName=DNS:$$HOST,DNS:*.actual.battle.net" > /tmp/server.ext
          openssl x509 -req -in /tmp/server.csr -CA "$$CA/forever_root_ca.crt" \
            -CAkey "$$CA/forever_root_ca.key" -CAcreateserial -days 825 -sha256 \
            -extfile /tmp/server.ext -out "$$CA/server.crt"
          cat "$$CA/server.crt" "$$CA/forever_root_ca.crt" > "$$D/forever.cert.pem"
          echo "certificates created"
        fi
        cp "$$CA/forever_root_ca.crt" "$$D/public/forever_root_ca.crt"
        chmod 755 "$$D" "$$D/public"
        chmod 644 "$$D/public/forever_root_ca.crt"
        echo "setup done"
    volumes:
      - { type: bind, source: *certs_path, target: /certs, bind: { create_host_path: true } }

  # Extracts the game data from your client the first time, then exits immediately on later starts.
  extractor:
    image: *image
    pull_policy: always
    restart: "no"
    network_mode: none
    environment:
      EXTRACT_MMAPS: "0"     # "1" also builds mmaps (slow); then set MMAP_PATHFINDING "1" below
    entrypoint: ["/bin/bash", "-c"]
    command:
      - |
        set -eu
        D=/opt/trinitycore/data
        if [ ! -e "$$D/.extracting" ] && [ -d "$$D/dbc" ] && [ -d "$$D/maps" ] \
           && [ -f "$$D/vmaps/GameObjectModels.dtree" ]; then
          echo "game data already present"
        else
          touch "$$D/.extracting"
          /usr/local/bin/extract.sh
          rm "$$D/.extracting"
        fi
    volumes:
      - { type: bind, source: *wow_path, target: /wow, read_only: true }
      - { type: bind, source: *data_path, target: /opt/trinitycore/data, bind: { create_host_path: true } }

  # Creates the shared bot database. Exits at once when the image has no bots.
  bots-db:
    image: *image
    pull_policy: always
    restart: "no"
    networks: [forever]
    depends_on:
      mysql:
        condition: service_healthy
    environment:
      DB_USER: trinity
      MYSQL_ROOT_PASSWORD: *root_pw
    entrypoint: ["/bin/bash", "-c"]
    command:
      - |
        if [ -x /usr/local/bin/bots-db.sh ]; then exec /usr/local/bin/bots-db.sh; fi
        echo "this image has no player bots: nothing to do"

  mysql:
    image: mysql:8.0
    networks: [forever]
    restart: unless-stopped
    ports:
      - "3306:3306"
    environment:
      TZ: *tz
      MYSQL_ROOT_PASSWORD: *root_pw
      DB_USER: trinity
      DB_PASSWORD: *db_pw
    command:
      - --max-allowed-packet=1G
      - --skip-log-bin
      - --innodb-buffer-pool-size=512M
      - --character-set-server=utf8mb4
      - --collation-server=utf8mb4_unicode_ci
    volumes:
      - { type: bind, source: *db_path, target: /var/lib/mysql, bind: { create_host_path: true } }
    configs:
      - source: mysql-init
        target: /docker-entrypoint-initdb.d/10-forever.sh
        mode: 0555
    healthcheck:
      test: ["CMD-SHELL", "mysqladmin ping -h 127.0.0.1 -uroot -p\"$$MYSQL_ROOT_PASSWORD\" --silent"]
      interval: 10s
      timeout: 5s
      retries: 30
      start_period: 120s

  worldserver:
    image: *image
    pull_policy: always
    networks: [forever]
    restart: unless-stopped
    labels: *auto-update
    depends_on:
      mysql:
        condition: service_healthy
      setup:
        condition: service_completed_successfully
      extractor:
        condition: service_started
      bots-db:
        condition: service_completed_successfully
    environment:
      <<: *db-env
      MMAP_PATHFINDING: "0"
      PACKET_LOG: "0"
      SOAP_ENABLED: "1"
      PLAYERBOTS_ENABLE: *bots_on
      PLAYERBOTS_MAX: *bots_max
    # Waits for the extractor, so that installing the app does not block while it works.
    entrypoint: ["/bin/bash", "-c"]
    command:
      - |
        trap 'exit 0' TERM
        D=/opt/trinitycore/data
        until [ ! -e "$$D/.extracting" ] && [ -f "$$D/vmaps/GameObjectModels.dtree" ]; do
          echo "waiting for the game data (see the extractor log)"
          sleep 30 & wait $$!
        done
        exec /usr/local/bin/entrypoint.sh worldserver
    stdin_open: true
    tty: true
    stop_grace_period: 2m
    ports:
      - "8085:8085"
    volumes:
      - { type: bind, source: *data_path, target: /opt/trinitycore/data, read_only: true, bind: { create_host_path: true } }
      - { type: bind, source: *overrides_path, target: /opt/trinitycore/overrides, read_only: true, bind: { create_host_path: true } }
      - logs:/opt/trinitycore/logs

  bnetserver:
    image: *image
    pull_policy: always
    command: ["bnetserver"]
    networks: [forever]
    restart: unless-stopped
    labels: *auto-update
    depends_on:
      mysql:
        condition: service_healthy
      setup:
        condition: service_completed_successfully
    environment:
      <<: *db-env
      PUBLIC_ADDRESS: *public_address
      REALM_LOCAL_ADDRESS: *lan_ip
      REALM_LOCAL_SUBNET_MASK: *netmask
      REALM_NAME: *realm
    # bnetserver only needs this name to resolve in order to start; players use their own hosts entry.
    extra_hosts:
      - "trinity.actual.battle.net:127.0.0.1"
    ports:
      - "1119:1119"
      - "8081:8081"
    volumes:
      - { type: bind, source: *certs_path, target: /opt/trinitycore/certs, read_only: true, bind: { create_host_path: true } }
      - { type: bind, source: *overrides_path, target: /opt/trinitycore/overrides, read_only: true, bind: { create_host_path: true } }
      - logs:/opt/trinitycore/logs

  # Account sign-up website, built on the NAS from this repository.
  web:
    build:
      context: https://github.com/Dark-MMO/forever_docker.git#main:web
    image: forever-web:local
    networks: [forever]
    restart: unless-stopped
    depends_on:
      mysql:
        condition: service_healthy
      setup:
        condition: service_completed_successfully
    environment:
      <<: *db-env
      SOAP_URL: http://worldserver:7878/
      SOAP_USER: FOREVERWEB
      SOAP_PASSWORD: *soap_pw
      SERVER_NAME: *realm
      GAME_VERSION: *game_version
      PUBLIC_ADDRESS: *public_address
      CA_CERT: /certs/forever_root_ca.crt
      SIGNUPS_PER_IP_PER_HOUR: "3"
    ports:
      - "8088:8000"
    volumes:
      # the public certificate only, never the private keys
      - { type: bind, source: *public_path, target: /certs, read_only: true, bind: { create_host_path: true } }
      - { type: bind, source: *downloads_path, target: /downloads, read_only: true, bind: { create_host_path: true } }

  # Pulls a newly published server image daily at 05:30 and restarts worldserver + bnetserver.
  watchtower:
    image: nickfedor/watchtower:latest
    restart: unless-stopped
    environment:
      TZ: *tz
      WATCHTOWER_LABEL_ENABLE: "true"
      WATCHTOWER_SCHEDULE: "0 30 5 * * *"
      WATCHTOWER_TIMEOUT: 120s
      WATCHTOWER_CLEANUP: "true"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock

configs:
  # Creates the database user and the four empty databases on the very first start.
  mysql-init:
    content: |
      #!/bin/sh
      set -e
      mysql --protocol=socket -uroot -p"$$MYSQL_ROOT_PASSWORD" <<SQL
      CREATE USER IF NOT EXISTS '$${DB_USER}'@'%' IDENTIFIED BY '$${DB_PASSWORD}';
      CREATE DATABASE IF NOT EXISTS auth       DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      CREATE DATABASE IF NOT EXISTS characters DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      CREATE DATABASE IF NOT EXISTS world      DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      CREATE DATABASE IF NOT EXISTS hotfixes   DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      GRANT ALL PRIVILEGES ON auth.*       TO '$${DB_USER}'@'%';
      GRANT ALL PRIVILEGES ON characters.* TO '$${DB_USER}'@'%';
      GRANT ALL PRIVILEGES ON world.*      TO '$${DB_USER}'@'%';
      GRANT ALL PRIVILEGES ON hotfixes.*   TO '$${DB_USER}'@'%';
      FLUSH PRIVILEGES;
      SQL

networks:
  forever:

volumes:
  logs:
```

## Player bots

Set `server_image` to the bots image. See [Player bots](../README.md#player-bots-optional).

## Troubleshooting

Logs: the app's page in TrueNAS, or `sudo tail -n 60 /var/log/app_lifecycle.log` for a failed install.

| Problem | Fix |
|---|---|
| `set the three passwords` | Replace all three `CHANGE_ME` values. |
| `denied` or `manifest unknown` | Build the server image and make the package public. |
| `port is already allocated` | Stop the other app, or change the number left of the colon. |
| `App forevercore does not exist` | The failed install was removed. Install it again with **Install via YAML**. |
| `Access denied for user` | The database keeps the passwords from its first start, see below. |
| Website shows *Internal Server Error* | Run `sudo docker logs --tail 60 "$(sudo docker ps -aqf name=web)"` and read the last line. |

A failed **first** install can leave a half-built database. Only on a new server with no accounts or characters, stop
the app, empty it and start again:

```sh
sudo find /mnt/tank/Forever/database -mindepth 1 -delete
```

## Change the database passwords later

Editing the settings alone does not change an existing database. With the app running, open MySQL and enter your
current root password:

```sh
sudo docker exec -it "$(sudo docker ps -qf name=mysql)" mysql -uroot -p
```

```sql
ALTER USER 'trinity'@'%' IDENTIFIED BY 'NewDbPassword';
ALTER USER 'root'@'%' IDENTIFIED BY 'NewRootPassword';
ALTER USER 'root'@'localhost' IDENTIFIED BY 'NewRootPassword';
```

Then put the same passwords in the SETTINGS block and save the app. The SOAP password only needs the settings change.
