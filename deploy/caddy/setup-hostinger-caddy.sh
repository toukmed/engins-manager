#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
COMPOSE_FILES=(-f "$REPO_DIR/docker-compose.yml" -f "$REPO_DIR/docker-compose.caddy.yml")
DOMAIN="growthserved.com"
WWW_DOMAIN="www.growthserved.com"
CADDYFILE_SOURCE="$REPO_DIR/deploy/caddy/Caddyfile"
CADDYFILE_TARGET="/etc/caddy/Caddyfile"

require_command() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Erreur: commande requise introuvable: $1" >&2
    exit 1
  }
}

require_file() {
  [[ -f "$1" ]] || {
    echo "Erreur: fichier requis introuvable: $1" >&2
    exit 1
  }
}

install_caddy_if_missing() {
  if command -v caddy >/dev/null 2>&1; then
    echo "Caddy est déjà installé."
    return
  fi

  echo "Installation de Caddy..."
  require_command curl
  require_command gpg
  require_command apt-get

  sudo apt-get update
  sudo apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y caddy
}

main() {
  require_command docker
  require_command sudo
  require_file "$REPO_DIR/docker-compose.yml"
  require_file "$REPO_DIR/docker-compose.caddy.yml"
  require_file "$CADDYFILE_SOURCE"

  echo "[1/5] Déploiement Docker en mode reverse proxy local..."
  docker compose "${COMPOSE_FILES[@]}" down
  docker compose "${COMPOSE_FILES[@]}" up -d --build

  echo "[2/5] Vérification de la disponibilité locale du frontend..."
  sleep 3
  curl -fsSI http://127.0.0.1:8081 | head -n 1 || {
    echo "Le frontend ne répond pas sur http://127.0.0.1:8081" >&2
    docker compose "${COMPOSE_FILES[@]}" ps >&2 || true
    exit 1
  }

  echo "[3/5] Installation / mise à jour de Caddy..."
  install_caddy_if_missing

  echo "[4/5] Installation de la configuration Caddy..."
  sudo cp "$CADDYFILE_SOURCE" "$CADDYFILE_TARGET"
  sudo caddy validate --config "$CADDYFILE_TARGET"
  sudo systemctl enable caddy
  sudo systemctl restart caddy

  echo "[5/5] Vérifications finales..."
  sudo systemctl status caddy --no-pager
  echo
  echo "Test HTTP -> HTTPS:"
  curl -I "http://$DOMAIN" | head -n 5 || true
  echo
  echo "Test HTTPS:"
  curl -I "https://$DOMAIN" | head -n 10 || true
  echo
  echo "Test HTTPS www:"
  curl -I "https://$WWW_DOMAIN" | head -n 10 || true
  echo
  echo "Déploiement terminé."
}

main "$@"

