# Deployment Guide - Hostinger VPS (Docker Compose)

> This guide now includes **Hostinger-specific details** and a **real troubleshooting section** for the exact errors you encountered.

This guide explains, step by step, how to deploy your full stack app (`engins-manager` + `engins-manager-front`) to a Hostinger VPS using Docker Compose.

## Architecture used

- `frontend` (Angular + Nginx): public entrypoint on port `80`
- `backend` (Spring Boot): internal container port `8080`
- `db` (PostgreSQL): internal container port `5432`
- Persistent Docker volumes:
  - `postgres_data` for PostgreSQL data
  - `uploads_data` for uploaded files (`/uploads/...`)

The browser only talks to `frontend`. Nginx proxies `/api/*` and `/uploads/*` to `backend`.

## 0) Before you start

Prepare the following information:

- VPS public IP
- SSH user/password or SSH key
- Your domain name (optional but recommended)
- Your Git repository URL
- Secure database password to put in `.env`

### Preflight checklist (important)

Run these checks before first `docker compose up`:

```bash
# 1) You are in repository root
pwd

# 2) You can see docker compose file
ls -la docker-compose.yml

# 3) Backend and frontend folders exist with exact names
ls -la engins-manager/Dockerfile
ls -la engins-manager-front/Dockerfile

# 4) Env file exists
ls -la .env
```

If one of these files is missing, `docker compose build` will fail.

## 1) Create and prepare your Hostinger VPS

In Hostinger hPanel:

1. Create a VPS instance (Ubuntu 22.04 LTS recommended).
2. Note the VPS public IP.
3. Ensure the VPS is running.
4. Enable SSH access.

Connect by SSH from your machine:

```bash
ssh root@YOUR_VPS_IP
```

If Hostinger gave you a non-root user, use that user instead.

## 2) Basic server hardening (recommended)

### 2.1 Update OS packages

```bash
apt update && apt upgrade -y
```

### 2.2 Create a deploy user (if you logged in as root)

```bash
adduser deploy
usermod -aG sudo deploy
```

(Optional) Add your SSH public key:

```bash
mkdir -p /home/deploy/.ssh
nano /home/deploy/.ssh/authorized_keys
chown -R deploy:deploy /home/deploy/.ssh
chmod 700 /home/deploy/.ssh
chmod 600 /home/deploy/.ssh/authorized_keys
```

Then reconnect:

```bash
ssh deploy@YOUR_VPS_IP
```

### 2.3 Configure firewall (UFW)

```bash
sudo apt install -y ufw
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw status
```

## 3) Install Docker Engine + Docker Compose plugin

Run these commands on the VPS:

```bash
sudo apt update
sudo apt install -y ca-certificates curl gnupg
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
sudo chmod a+r /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

Add your current user to docker group:

```bash
sudo usermod -aG docker $USER
newgrp docker
```

Verify installation:

```bash
docker --version
docker compose version
```

## 4) Point your domain to Hostinger VPS (optional, recommended)

In your DNS provider (Hostinger DNS Zone Editor or external DNS):

- Create `A` record:
  - Host: `@`
  - Value: `YOUR_VPS_IP`
- Optional: create `A` for `www` to same IP.

Verify propagation:

```bash
dig +short yourdomain.com
dig +short www.yourdomain.com
```

If DNS is not ready yet, you can deploy and test using `http://YOUR_VPS_IP`.

## 5) Pull your project on the VPS

```bash
git clone YOUR_REPOSITORY_URL engins-manager
cd engins-manager
```

Your VPS should now contain:

- `docker-compose.yml`
- `.env.example`
- `engins-manager/Dockerfile`
- `engins-manager-front/Dockerfile`
- `engins-manager-front/nginx.conf`

### Verify project tree immediately

```bash
pwd
ls -la
find . -maxdepth 2 -type f \( -name "Dockerfile" -o -name "docker-compose.yml" -o -name ".env.example" \)
```

This avoids path mistakes like `./engins-backend` or `./engins-front` when your real folders are `./engins-manager` and `./engins-manager-front`.

## 6) Configure runtime environment

Create `.env` from template:

```bash
cp .env.example .env
nano .env
```

Example production values:

```dotenv
POSTGRES_DB=engins_manager
POSTGRES_USER=engins_user
POSTGRES_PASSWORD=REPLACE_WITH_A_LONG_RANDOM_PASSWORD
DB_SCHEMA=public
SPRING_JPA_HIBERNATE_DDL_AUTO=update
```

Notes:

- Use a strong password for `POSTGRES_PASSWORD`.
- If `.env.example` contains a real password, **replace it** before deploy.
- `DB_SCHEMA=public` is correct in most cases.
- `SPRING_JPA_HIBERNATE_DDL_AUTO=update` is convenient initially; for stricter production workflows, move to migrations later.

## 7) Build and start the stack

First build (or after Dockerfile changes):

```bash
docker compose build --no-cache backend frontend
docker compose up -d
```

Standard update deploy:

```bash
docker compose up -d --build
```

Check containers:

```bash
docker compose ps
```

Check logs:

```bash
docker compose logs db --tail=200
docker compose logs backend --tail=200
docker compose logs frontend --tail=200
```

If all services are healthy/running, app is reachable at:

- `http://YOUR_VPS_IP`
- `http://yourdomain.com` (if DNS already propagated)

## 8) Validate app behavior after deployment

### 8.1 Check frontend response

```bash
curl -I http://YOUR_VPS_IP
```

Expected: HTTP `200`.

### 8.2 Check backend API through frontend proxy

```bash
curl -I http://YOUR_VPS_IP/api/v1/login
```

Expected: API route is reachable (response code may be `200`, `400`, `401`, or `405` depending method/endpoint behavior; important point is that proxy path resolves).

### 8.3 Check uploaded files route

```bash
curl -I http://YOUR_VPS_IP/uploads/
```

You should get an HTTP response from backend route handling/proxying.

### 8.4 Health diagnostics from inside containers

```bash
docker compose exec frontend sh -lc "nginx -t && ls -la /usr/share/nginx/html | head"
docker compose exec backend sh -lc "java -version"
docker compose exec db sh -lc "pg_isready -U $POSTGRES_USER -d $POSTGRES_DB"
```

This quickly confirms Nginx config, static files, backend runtime, and PostgreSQL readiness.

## 9) Day-2 operations (update/restart/rollback basics)

### Update to latest code

Before HTTPS/Caddy is enabled:

```bash
cd ~/engins-manager
git pull
docker compose up -d --build
```

After HTTPS/Caddy is enabled:

```bash
cd ~/engins-manager
git pull
docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d --build
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
```

### Restart services

Before HTTPS/Caddy is enabled:

```bash
docker compose restart
```

After HTTPS/Caddy is enabled:

```bash
docker compose -f docker-compose.yml -f docker-compose.caddy.yml restart
sudo systemctl restart caddy
```

### Stop services

Before HTTPS/Caddy is enabled:

```bash
docker compose down
```

After HTTPS/Caddy is enabled:

```bash
docker compose -f docker-compose.yml -f docker-compose.caddy.yml down
```

### Full reset (danger: deletes DB + uploads)

Before HTTPS/Caddy is enabled:

```bash
docker compose down -v
```

After HTTPS/Caddy is enabled:

```bash
docker compose -f docker-compose.yml -f docker-compose.caddy.yml down -v
```

## 10) Data persistence and backups

Your data is in Docker volumes:

- DB volume: `engins-manager_postgres_data`
- Uploads volume: `engins-manager_uploads_data`

List volumes:

```bash
docker volume ls
```

### PostgreSQL backup example

```bash
docker compose exec -T db pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" > backup.sql
```

### PostgreSQL restore example

```bash
cat backup.sql | docker compose exec -T db psql -U "$POSTGRES_USER" "$POSTGRES_DB"
```

Store backups outside the VPS when possible.

## 11) Enable HTTPS with Caddy (recommended on Hostinger VPS)

For production on Hostinger VPS, the cleanest setup for this project is:

- your app keeps running in Docker
- the frontend container is exposed only on `127.0.0.1:8081`
- **Caddy** runs on the VPS host and listens on public ports `80` and `443`
- Caddy automatically obtains and renews **Let's Encrypt** certificates

This repository now includes the files you need:

- `docker-compose.caddy.yml` → Docker override for reverse proxy mode
- `deploy/caddy/Caddyfile` → ready-to-copy Caddy configuration template
- `deploy/caddy/setup-hostinger-caddy.sh` → one-command setup helper for Hostinger VPS

For your current domain, the committed `Caddyfile` is already prepared for:

- `growthserved.com`
- `www.growthserved.com`

### 11.1 Prerequisites

Before enabling HTTPS, make sure all of this is true:

1. Your domain points to the VPS public IP
2. Ports `80` and `443` are open in Hostinger firewall and UFW
3. Your app already works on the VPS in HTTP
4. No other service is using ports `80` or `443`

Check DNS:

```bash
dig +short yourdomain.com
dig +short www.yourdomain.com
```

Check firewall:

```bash
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw status
```

Check ports currently in use:

```bash
sudo lsof -i :80
sudo lsof -i :443
sudo ss -tulpn | grep -E ':80|:443'
```

### 11.2 Switch Docker to reverse-proxy mode

When Caddy is installed on the VPS host, Docker must no longer bind the frontend publicly on `0.0.0.0:80`.

Instead, use the provided override file so the frontend is available only locally on the VPS:

```bash
cd ~/engins-manager
docker compose -f docker-compose.yml -f docker-compose.caddy.yml down
docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d --build
docker compose -f docker-compose.yml -f docker-compose.caddy.yml ps
curl -I http://127.0.0.1:8081
```

Expected result:

- the frontend responds on `http://127.0.0.1:8081`
- nothing in Docker is binding public port `80`

### 11.3 Install Caddy on Ubuntu / Hostinger VPS

Run:

```bash
sudo apt update
sudo apt install -y debian-keyring debian-archive-keyring apt-transport-https curl
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list > /dev/null
sudo apt update
sudo apt install -y caddy
```

Verify installation:

```bash
caddy version
sudo systemctl status caddy --no-pager
```

### 11.4 Install the Caddy configuration

This repository contains a template file:

- `deploy/caddy/Caddyfile`

Copy it into place:

```bash
cd ~/engins-manager
sudo cp deploy/caddy/Caddyfile /etc/caddy/Caddyfile
sudo nano /etc/caddy/Caddyfile
```

Replace these placeholders:

- `yourdomain.com`
- `www.yourdomain.com`

The final config should look like this:

```caddy
yourdomain.com, www.yourdomain.com {
    encode gzip zstd
    reverse_proxy 127.0.0.1:8081
}
```

What this does:

- Caddy accepts public HTTP and HTTPS traffic
- Caddy proxies requests to the local frontend container on `127.0.0.1:8081`
- Caddy automatically manages certificates for your domain

### 11.5 Validate and start Caddy

Validate the config first:

```bash
sudo caddy validate --config /etc/caddy/Caddyfile
```

If validation succeeds, restart or reload Caddy:

```bash
sudo systemctl enable caddy
sudo systemctl restart caddy
sudo systemctl status caddy --no-pager
```

If Caddy fails to start, inspect logs:

```bash
sudo journalctl -u caddy -n 100 --no-pager
```

### 11.5.1 Optional: run the full setup script

If you want a faster setup on the VPS, this repo includes a helper script that:

- redeploys Docker in Caddy mode
- checks `http://127.0.0.1:8081`
- installs Caddy if missing
- copies the repo `Caddyfile` into `/etc/caddy/Caddyfile`
- validates and restarts Caddy
- runs final HTTP/HTTPS checks for `growthserved.com`

Run it like this:

```bash
cd ~/engins-manager
chmod +x deploy/caddy/setup-hostinger-caddy.sh
./deploy/caddy/setup-hostinger-caddy.sh
```

Use this script only after:

- Docker is installed
- your domain DNS already points to the VPS
- ports `80` and `443` are open

### 11.6 First HTTPS checks

Once Caddy is running and DNS is correct, test:

```bash
curl -I http://yourdomain.com
curl -I https://yourdomain.com
curl -I https://www.yourdomain.com
```

Expected results:

- `http://yourdomain.com` redirects to HTTPS
- `https://yourdomain.com` returns a valid response from your app
- the certificate is trusted in the browser

### 11.7 How traffic flows after HTTPS is enabled

After setup, traffic goes through these layers:

- browser → `https://yourdomain.com`
- Caddy on VPS host → `http://127.0.0.1:8081`
- frontend Nginx container → `/api/*` and `/uploads/*` to backend container
- backend container → PostgreSQL container

This means:

- only Caddy is public
- Docker frontend stays local to the VPS
- backend and database remain private

### 11.8 Caddy troubleshooting

#### A) Caddy cannot bind port 80 or 443

Check what is using those ports:

```bash
sudo lsof -i :80
sudo lsof -i :443
sudo ss -tulpn | grep -E ':80|:443'
```

If Docker frontend is still published publicly, restart using the Caddy override:

```bash
cd ~/engins-manager
docker compose -f docker-compose.yml -f docker-compose.caddy.yml down
docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d --build
```

#### B) Caddy config is invalid

```bash
sudo caddy validate --config /etc/caddy/Caddyfile
```

Then inspect logs if needed:

```bash
sudo journalctl -u caddy -n 100 --no-pager
```

#### C) Certificate was not issued

Check:

```bash
dig +short yourdomain.com
sudo ufw status
sudo journalctl -u caddy -n 200 --no-pager
```

Common causes:

- DNS is not yet propagated
- port `80` or `443` is blocked
- another service is already using those ports
- the domain in `Caddyfile` does not match the real domain

#### D) Home page works but API calls fail

Inspect the two proxy layers:

```bash
docker compose logs frontend --tail=200
docker compose logs backend --tail=200
sudo journalctl -u caddy -n 100 --no-pager
```

### 11.9 Recommended production checks after HTTPS

```bash
docker compose -f docker-compose.yml -f docker-compose.caddy.yml ps
docker compose logs frontend --tail=100
docker compose logs backend --tail=100
sudo systemctl status caddy --no-pager
curl -I https://yourdomain.com
curl -I https://yourdomain.com/api/v1/login
```

Expected results:

- frontend container is `Up`
- backend container is `Up`
- Caddy service is `active (running)`
- homepage works in HTTPS
- API routes are reachable through the proxy chain

### 11.10 Optional hardening after HTTPS works

Once HTTPS works correctly, you can:

- keep only `80` and `443` publicly open
- never expose backend port publicly
- keep frontend bound to `127.0.0.1:8081` only
- add regular backups
- later add extra security headers in Caddy if needed

## 12) Hostinger-specific troubleshooting checklist

### A) Build error: `failed to read dockerfile: open Dockerfile: no such file or directory`

Cause (common): wrong `build.context` in `docker-compose.yml`.

Correct paths for this project:

- backend context: `./engins-manager`
- frontend context: `./engins-manager-front`

Quick fix flow:

```bash
cd ~/engins-manager
grep -n "context:" docker-compose.yml
ls -la engins-manager/Dockerfile engins-manager-front/Dockerfile
docker compose build --no-cache backend frontend
```

If folders are not present, pull the latest code:

```bash
git pull
```

### B) Runtime error: `HTTP/1.1 500 Internal Server Error` on `/`

Most likely frontend Nginx serves no `index.html` (wrong Angular dist copy path).

For Angular with `@angular/build:application`, static files are under:

- `dist/engins-manager-front/browser`

The frontend Dockerfile should copy `.../browser` to `/usr/share/nginx/html`.

Debug commands:

```bash
docker compose logs frontend --tail=300
docker compose exec frontend sh -lc "ls -la /usr/share/nginx/html | head"
docker compose exec frontend sh -lc "cat /etc/nginx/conf.d/default.conf"
```

Then rebuild frontend:

```bash
docker compose build --no-cache frontend
docker compose up -d frontend
```

### C) Port 80 unreachable from internet

- Check Hostinger VPS firewall/security rules in hPanel.
- Check UFW status on server:

```bash
sudo ufw status
```

Make sure ports `80` and `443` are allowed.

### D) Domain not resolving

- Recheck `A` record IP.
- Wait for DNS propagation.
- Test with:

```bash
dig +short yourdomain.com
```

### E) Database auth errors

- Verify `.env` values.
- Restart stack:

```bash
docker compose down
docker compose up -d
```

If you changed DB credentials after first bootstrap, you may need to recreate DB volume (data loss risk).

## 13) Security best practices checklist

- [ ] Strong `POSTGRES_PASSWORD`
- [ ] Regular `apt upgrade`
- [ ] Firewall enabled (`ufw`)
- [ ] SSH key auth (disable password auth when ready)
- [ ] HTTPS enabled
- [ ] Periodic database backups
- [ ] Keep Docker images updated

## 14) Hostinger production runbook (recommended)

Use this exact sequence after each code change once you are in Caddy mode:

```bash
cd ~/engins-manager
git pull
docker compose -f docker-compose.yml -f docker-compose.caddy.yml build backend frontend
docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
docker compose -f docker-compose.yml -f docker-compose.caddy.yml ps
docker compose logs --tail=100 frontend backend
curl -I https://growthserved.com
```

Or use the helper script:

```bash
cd ~/engins-manager
git pull
./deploy/caddy/setup-hostinger-caddy.sh
```

If anything fails, inspect the failing service logs first, then rebuild only that service.

## 15) Optional but useful: auto-start after reboot

Containers already use `restart: unless-stopped`. To ensure Docker starts at boot:

```bash
sudo systemctl enable docker
sudo systemctl status docker --no-pager
```

After a VPS reboot, verify:

```bash
docker compose ps
```
