# LobeHub на своём домене

Сайт собирается из этого форка, поэтому все ваши доработки попадают на сервер.

```
git push в canary ──► GitHub Actions собирает образ ──► ghcr.io/solovian/lobehub:latest
                                                              │
сервер:  ./update.sh  ◄───────────────────────────────────────┘
```

Наружу открыт только Caddy (порты 80 и 443), он сам выпускает HTTPS-сертификаты.
Внутри: приложение, Postgres (ParadeDB), Redis, RustFS (файлы), Agent Gateway, SearXNG (веб-поиск).

## 1. Что нужно

- VPS с Ubuntu 22.04+ / Debian 12, от 2 vCPU и 4 ГБ RAM (сборка идёт на GitHub, серверу память для неё не нужна).
- Домен и три DNS-записи типа **A** на IP сервера:
  - `chat.example.ru` — сам сайт
  - `s3.chat.example.ru` — файлы и картинки
  - `gw.chat.example.ru` — стрим ответов агента (WebSocket)
- Открытые порты 80 и 443.

## 2. Один раз в GitHub

1. Вкладка **Actions** форка → включить workflows (в форках они выключены по умолчанию).
2. Запустить **Build self-hosted image** (Run workflow). Первая сборка идёт около 30–60 минут.
3. **Packages → lobehub → Package settings → Change visibility → Public**, чтобы сервер мог скачивать образ без логина.
   Если хотите оставить приватным: на сервере `docker login ghcr.io -u Solovian` с токеном (scope `read:packages`).

## 3. На сервере

```bash
curl -fsSL https://get.docker.com | sh
git clone https://github.com/Solovian/lobehub.git
cd lobehub/selfhost
./install.sh chat.example.ru     # создаст .env со случайными секретами
docker compose up -d
docker compose logs -f lobe      # дождаться запуска
```

Откройте `https://chat.example.ru`, зарегистрируйтесь. Затем в `.env` раскомментируйте
`AUTH_ALLOWED_EMAILS=ваша@почта` и выполните `docker compose up -d`, чтобы закрыть регистрацию для чужих.

### Без домена, по IP (порты 80/443 не трогаются)

```bash
./install.sh --ip 1.2.3.4
docker compose up -d
```

Сайт: `http://1.2.3.4:3210`. Шифрования нет, режим временный, до появления домена.

### Если на сервере уже есть другой проект со своим Caddy на 80/443

Вместо `docker compose up -d` выполните:

```bash
./attach-to-caddy.sh <контейнер-caddy>    # например youroute-caddy-1
```

Скрипт подключит LobeHub к сети того Caddy, допишет в его Caddyfile три сайта
(с резервной копией и проверкой) и плавно перезагрузит Caddy, не останавливая другой проект.

## 4. Обновление после доработок

```bash
cd lobehub/selfhost && ./update.sh
```

Без GitHub Actions можно собрать прямо на сервере (нужно 8+ ГБ RAM): `./update.sh --build`.

## Резервная копия

Всё важное: `selfhost/.env`, папка `selfhost/data` (база) и docker-том `lobehub_rustfs-data` (файлы).

```bash
docker compose exec postgresql pg_dump -U postgres lobechat | gzip > backup-$(date +%F).sql.gz
```
