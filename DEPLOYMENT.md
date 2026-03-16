# Deployment Guide - Hostinger VPS (Docker Compose)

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
- `DB_SCHEMA=public` is correct in most cases.
- `SPRING_JPA_HIBERNATE_DDL_AUTO=update` is convenient initially; for stricter production workflows, move to migrations later.

## 7) Build and start the stack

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

## 9) Day-2 operations (update/restart/rollback basics)

### Update to latest code

```bash
cd ~/engins-manager
git pull
docker compose up -d --build
```

### Restart services

```bash
docker compose restart
```

### Stop services

```bash
docker compose down
```

### Full reset (danger: deletes DB + uploads)

```bash
docker compose down -v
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

## 11) Enable HTTPS (strongly recommended)

For production, add TLS termination in front of this stack:

- Nginx Proxy Manager
- Traefik
- Caddy

Minimum recommendation:

- Redirect HTTP to HTTPS
- Enable automatic certificate renewal (Let's Encrypt)
- Keep only `80/443` open publicly

## 12) Hostinger-specific troubleshooting checklist

### Container does not start

```bash
docker compose ps
docker compose logs SERVICE_NAME --tail=300
```

### Port 80 unreachable

- Check Hostinger VPS firewall/security rules.
- Check UFW status on server:

```bash
sudo ufw status
```

### Domain not resolving

- Recheck `A` record IP.
- Wait for DNS propagation.
- Test with `dig`.

### Database auth errors

- Verify `.env` values.
- Recreate only if needed:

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

## Quick command summary

```bash
# first deploy
cp .env.example .env
nano .env
docker compose up -d --build
docker compose ps

# logs
docker compose logs backend --tail=200
docker compose logs frontend --tail=200

# update deploy
git pull
docker compose up -d --build
```
