# Publish the website with Nginx Proxy Manager

[Nginx Proxy Manager](https://nginxproxymanager.com) (NPM) gives the sign-up website a domain name and an HTTPS
certificate from Let's Encrypt. **Only the website goes through NPM.** The game itself does not: forward
**TCP 1119, 8081 and 8085** on your router straight to the server, and never 3306 (MySQL) or 7878 (SOAP).

You need a domain name whose DNS record points to your public IP, and ports 80 and 443 forwarded to NPM.

## A. NPM runs on the same Docker host (shared network)

1. Find the network NPM runs in:
   ```sh
   docker inspect <npm container name> --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}}{{"\n"}}{{end}}'
   ```
   For the usual NPM compose file this is `<folder>_default`, for example `npm_default`.
2. In `.env`, set `NPM_NETWORK=<that network>`, then start the server with the NPM file:
   ```sh
   docker compose -f docker-compose.yml -f docker-compose.npm.yml up -d
   ```
   (or put `COMPOSE_FILE=docker-compose.yml:docker-compose.npm.yml` in `.env` and keep using `docker compose up -d`).
   The `web` container is now reachable from NPM under the name `forever-web`.
3. In NPM: **Hosts > Proxy Hosts > Add Proxy Host**
   - **Domain Names**: your domain (for example `play.example.com`)
   - **Scheme** `http`, **Forward Hostname / IP** `forever-web`, **Forward Port** `8000`
   - Turn on **Block Common Exploits**
   - **SSL** tab: *Request a new SSL Certificate*, turn on **Force SSL** and **HTTP/2 Support**, accept the Let's Encrypt terms, save.

## B. NPM runs somewhere else (another machine, or a TrueNAS app)

1. In `.env`, set `WEB_BIND=0.0.0.0` so the website also listens on the LAN, and start the server normally
   (`docker compose up -d`). On TrueNAS, `docker-compose.truenas.yml` already publishes port 8088 on the LAN.
2. In NPM, add the same Proxy Host as above, but **Forward Hostname / IP** `<IP of the server>` and **Forward Port**
   `8088`.
3. Do **not** forward port 8088 on your router: only NPM should reach it.

## After that

- Set `FOREVER_WEBSITE` (your `https://` address) in the launcher variables, see the README.
- The website limits sign-ups per visitor address (`SIGNUPS_PER_IP_PER_HOUR`). NPM sends the visitor's address in
  `X-Forwarded-For`, which the website reads. If you put Cloudflare's proxy (orange cloud) in front of NPM, every
  visitor shares Cloudflare's addresses, so the limit then applies to those instead.
- **502 Bad Gateway**: the `web` container is not running or NPM cannot reach it. Check
  `docker compose ps` and that NPM and `web` share a network (A) or that the IP and port are right (B).
- **Sign-up says the server is unavailable**: the worldserver is still starting. `docker compose ps` shows it as
  `healthy` once SOAP answers; the very first start imports the database and takes a while.
