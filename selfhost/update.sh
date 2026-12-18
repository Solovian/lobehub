#!/usr/bin/env bash
# Обновить сайт до последней сборки из форка.
#   ./update.sh          — скачать свежий образ из ghcr.io
#   ./update.sh --build  — собрать образ прямо на сервере (нужно 8+ ГБ RAM)
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = "--build" ]; then
  git -C .. pull --ff-only
  docker compose build lobe
else
  docker compose pull lobe
fi
docker compose up -d
docker image prune -f
