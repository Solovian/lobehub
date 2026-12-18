#!/usr/bin/env bash
# Первичная настройка: создаёт selfhost/.env со случайными секретами.
# Использование:  ./install.sh chat.example.ru
set -euo pipefail
cd "$(dirname "$0")"

# ./install.sh chat.example.ru   — домен, HTTPS через свой Caddy
# ./install.sh --ip 1.2.3.4       — без домена, по http://IP:3210, порты 80/443 не трогаются
MODE=domain
if [ "${1:-}" = "--ip" ]; then MODE=ip; shift; fi
DOMAIN="${1:-}"
if [ -z "$DOMAIN" ]; then
  read -rp "Домен сайта (например chat.example.ru): " DOMAIN
fi
DOMAIN="${DOMAIN#https://}"; DOMAIN="${DOMAIN#http://}"; DOMAIN="${DOMAIN%/}"
if [ "$MODE" = ip ]; then
  PUBLIC_APP_URL="http://${DOMAIN}:3210"; PUBLIC_S3_URL="http://${DOMAIN}:9000"; PUBLIC_GATEWAY_URL="http://${DOMAIN}:8787"
  COMPOSE_LINE="COMPOSE_FILE=docker-compose.yml:docker-compose.ip.yml"
else
  PUBLIC_APP_URL="https://${DOMAIN}"; PUBLIC_S3_URL="https://s3.${DOMAIN}"; PUBLIC_GATEWAY_URL="https://gw.${DOMAIN}"
  COMPOSE_LINE="# COMPOSE_FILE="
fi

if [ -f .env ]; then
  echo ".env уже существует. Удалите его, если хотите создать заново (секреты сменятся, старая база перестанет открываться)."
  exit 1
fi

command -v docker >/dev/null || { echo "Docker не установлен: https://docs.docker.com/engine/install/"; exit 1; }
command -v openssl >/dev/null || { echo "Нужен openssl (apt install openssl)"; exit 1; }

JWKS_SCRIPT='const c=require("crypto");const {privateKey,publicKey}=c.generateKeyPairSync("rsa",{modulusLength:2048});const meta={alg:"RS256",kid:c.randomBytes(8).toString("hex"),use:"sig"};console.log(JSON.stringify({keys:[{...privateKey.export({format:"jwk"}),...meta}]}));console.log(JSON.stringify({keys:[{...publicKey.export({format:"jwk"}),...meta}]}))'
echo "Генерирую ключи..."
if command -v node >/dev/null; then
  KEYS="$(node -e "$JWKS_SCRIPT")"
else
  KEYS="$(docker run --rm node:24-alpine node -e "$JWKS_SCRIPT")"
fi
JWKS_KEY="${KEYS%%$'\n'*}"
JWKS_PUBLIC_KEY="${KEYS#*$'\n'}"

umask 077
cat > .env <<ENV
# ===== Основное =====
DOMAIN=${DOMAIN}
PUBLIC_APP_URL=${PUBLIC_APP_URL}
PUBLIC_S3_URL=${PUBLIC_S3_URL}
PUBLIC_GATEWAY_URL=${PUBLIC_GATEWAY_URL}
${COMPOSE_LINE}
# Образ приложения. По умолчанию — собранный из вашего форка GitHub Actions.
LOBE_IMAGE=ghcr.io/solovian/lobehub:latest

# ===== Секреты (не публикуйте этот файл) =====
KEY_VAULTS_SECRET=$(openssl rand -base64 32)
AUTH_SECRET=$(openssl rand -base64 32)
GATEWAY_SERVICE_TOKEN=$(openssl rand -hex 32)
JWKS_KEY=${JWKS_KEY}
JWKS_PUBLIC_KEY=${JWKS_PUBLIC_KEY}

# ===== База данных =====
LOBE_DB_NAME=lobechat
POSTGRES_PASSWORD=$(openssl rand -hex 16)

# ===== Файловое хранилище RustFS =====
RUSTFS_ACCESS_KEY=admin
RUSTFS_SECRET_KEY=$(openssl rand -hex 16)
RUSTFS_LOBE_BUCKET=lobe

# ===== Доступ =====
# После регистрации своего аккаунта оставьте здесь только свою почту,
# чтобы посторонние не могли зарегистрироваться:
# AUTH_ALLOWED_EMAILS=you@example.com

# ===== Ключи AI-провайдеров (можно задать и в интерфейсе) =====
# OPENAI_API_KEY=
# ANTHROPIC_API_KEY=
# OPENROUTER_API_KEY=
ENV

echo
echo "Готово: создан selfhost/.env для ${PUBLIC_APP_URL}"
if [ "$MODE" = domain ]; then
  echo "Проверьте DNS: ${DOMAIN}, s3.${DOMAIN}, gw.${DOMAIN} -> IP этого сервера."
fi
echo "Запуск:  docker compose up -d"
