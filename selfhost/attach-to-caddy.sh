#!/usr/bin/env bash
# Подключает LobeHub к уже работающему Caddy другого проекта (вместо своего Caddy).
# Использование:  ./attach-to-caddy.sh <имя-контейнера-caddy>
# Что делает: сохраняет резервную копию Caddyfile того проекта, дописывает в конец
# три сайта LobeHub, проверяет конфиг и плавно перезагружает Caddy.
# Если проверка не прошла — возвращает Caddyfile как был.
set -euo pipefail
cd "$(dirname "$0")"

CADDY="${1:-}"
[ -n "$CADDY" ] || { echo "Укажите контейнер Caddy, например: ./attach-to-caddy.sh youroute-caddy-1"; exit 1; }
[ -f .env ] || { echo "Сначала запустите ./install.sh <домен>"; exit 1; }
DOMAIN="$(grep -E '^DOMAIN=' .env | cut -d= -f2-)"

NET="$(docker inspect "$CADDY" --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}}{{"\n"}}{{end}}' | head -n1)"
[ -n "$NET" ] || { echo "Не нашёл сеть контейнера $CADDY"; exit 1; }

MOUNTS="$(docker inspect "$CADDY" --format '{{range .Mounts}}{{.Source}}|{{.Destination}}{{"\n"}}{{end}}')"
CADDYFILE="$(echo "$MOUNTS" | awk -F'|' '$2=="/etc/caddy/Caddyfile"{print $1}')"
if [ -z "$CADDYFILE" ]; then
  DIR="$(echo "$MOUNTS" | awk -F'|' '$2=="/etc/caddy"{print $1}')"
  [ -n "$DIR" ] && CADDYFILE="$DIR/Caddyfile"
fi
if [ -z "$CADDYFILE" ] || [ ! -f "$CADDYFILE" ]; then
  echo "Не нашёл Caddyfile контейнера $CADDY на диске. Подключения:"; echo "$MOUNTS"; exit 1
fi
echo "Caddy: $CADDY | сеть: $NET | Caddyfile: $CADDYFILE"

# 1. Переключаем LobeHub в режим общего Caddy
sed -i '/^#* *COMPOSE_FILE=/d;/^PROXY_NETWORK=/d' .env
printf 'COMPOSE_FILE=docker-compose.yml:docker-compose.shared-proxy.yml\nPROXY_NETWORK=%s\n' "$NET" >> .env

# 2. Дописываем сайты LobeHub в Caddyfile (если их там ещё нет)
if grep -q "# >>> lobehub" "$CADDYFILE"; then
  echo "Сайты LobeHub уже есть в Caddyfile, пропускаю."
else
  BACKUP="$CADDYFILE.bak-$(date +%Y%m%d-%H%M%S)"
  cp "$CADDYFILE" "$BACKUP"
  echo "Резервная копия: $BACKUP"
  cat >> "$CADDYFILE" <<CADDY

# >>> lobehub (добавлено lobehub/selfhost/attach-to-caddy.sh)
${DOMAIN} {
	encode zstd gzip
	reverse_proxy lobehub:3210
}
s3.${DOMAIN} {
	reverse_proxy lobe-rustfs:9000
}
gw.${DOMAIN} {
	reverse_proxy lobe-gateway:8787
}
# <<< lobehub
CADDY
  if ! docker exec "$CADDY" caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1; then
    echo "Конфиг Caddy не прошёл проверку, возвращаю как было."
    cat "$BACKUP" > "$CADDYFILE"
    docker exec "$CADDY" caddy validate --config /etc/caddy/Caddyfile || true
    exit 1
  fi
fi

# 3. Запускаем LobeHub и плавно перезагружаем Caddy (без остановки сайтов)
docker compose up -d
docker exec "$CADDY" caddy reload --config /etc/caddy/Caddyfile
echo
echo "Готово. Через пару минут откройте https://${DOMAIN}"
