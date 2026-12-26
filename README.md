# VPS bootstrap

Один запускаемый скрипт для быстрой первичной настройки пустой VPS на Ubuntu или Debian. Базовый набор ставится всегда, проектные пакеты выбираются меню, флагом или профилем. Скрипт можно запускать повторно: уже сделанные шаги он проходит спокойно и доустанавливает выбранное.

## Что ставит база

- Zsh и Oh My Zsh
- Docker Engine и Docker Compose
- Git, htop, mc
- UFW: открывает 80/443, оставляет SSH, проверяет что порты разрешены и принимают локальное соединение
- journald: хранение логов 7 дней и еженедельный vacuum по таймеру

## Дополнительные наборы

| Набор | Что поднимает |
| --- | --- |
| `caddy` | Веб-сервер Caddy, стартовая заглушка на порту 80 |
| `go` | build-essential и официальный стабильный Go |
| `databases` | PostgreSQL, Redis, ClickHouse только на localhost |
| `monitoring` | Grafana, Prometheus, Mimir, Loki и Alloy: метрики хоста и journald-логи |
| `silo` | S3-хранилище Silo, совместимое с MinIO, только на localhost |

Профили: `base`, `web`, `backend`, `observe`, `full`.

Набор `silo` ставит [PGSTY Silo](https://silo.pgsty.com/): поддерживаемый форк MinIO с тем же S3 API. Официальные бинарники MinIO Community больше не публикуются, а MinIO AIStor без лицензии не отдаёт S3. Флаг `--with minio` выбирает тот же набор. API по умолчанию слушает `127.0.0.1:9000`, консоль — `127.0.0.1:9001`. Если порт уже занят, скрипт берёт следующий свободный и пишет его в лог. Логин и пароль лежат в `/root/.vps-bootstrap/credentials`. Клиент называется `mcli`, потому что пакет `mc` в базе — это Midnight Commander.

## Как запустить на новой VPS

Репозиторий: `https://github.com/akenoweb/vps-installer`

### Если репозиторий публичный

Обычная raw-ссылка открывается без ключей:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/akenoweb/vps-installer/main/install.sh)
```

Поставить базу и все наборы:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/akenoweb/vps-installer/main/install.sh) --all
```

Если на пустой ОС ещё нет `curl`:

```bash
apt-get update && apt-get install -y curl ca-certificates
bash <(curl -fsSL https://raw.githubusercontent.com/akenoweb/vps-installer/main/install.sh) --all
```

### Если репозиторий приватный

`https://raw.githubusercontent.com/...` для приватного репозитория не открывается. Серверу нужен отдельный доступ только на чтение.

Надёжный способ для VPS — deploy key:

1. На сервере создайте ключ:
   ```bash
   ssh-keygen -t ed25519 -f /root/.ssh/vps-installer -N ""
   cat /root/.ssh/vps-installer.pub
   ```
2. GitHub → репозиторий `vps-installer` → Settings → Deploy keys → Add deploy key.
3. Вставьте публичный ключ, write access не включайте.
4. На сервере:
   ```bash
   cat >> /root/.ssh/config <<'EOF'
   Host github.com
     IdentityFile /root/.ssh/vps-installer
     IdentitiesOnly yes
   EOF
   chmod 600 /root/.ssh/config /root/.ssh/vps-installer
   apt-get update && apt-get install -y git ca-certificates
   git clone git@github.com:akenoweb/vps-installer.git /opt/vps-bootstrap
   bash /opt/vps-bootstrap/install.sh
   ```

Второй способ — fine-grained token только на чтение этого репозитория. Тогда можно скачать `install.sh` через GitHub API:

```bash
export GITHUB_TOKEN=ghp_xxx
apt-get update && apt-get install -y curl ca-certificates
curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github.raw" \
  "https://api.github.com/repos/akenoweb/vps-installer/contents/install.sh?ref=main" \
  -o /tmp/install.sh
bash /tmp/install.sh
```

Токен не кладите в git и не оставляйте в истории shell, если сервером пользуются несколько человек. Для постоянной VPS удобнее deploy key.

Сразу с флагами:

```bash
bash /opt/vps-bootstrap/install.sh --yes
bash /opt/vps-bootstrap/install.sh --with caddy,go,silo
```

Если удобнее скопировать файлы вручную:

```bash
scp -r ./vps-bootstrap root@SERVER:/root/vps-bootstrap
ssh root@SERVER
cd /root/vps-bootstrap
bash setup.sh
```

Без меню:

```bash
sudo bash setup.sh --yes
sudo bash setup.sh --with caddy,go,silo
sudo bash setup.sh --profile backend
sudo bash setup.sh --all
sudo bash setup.sh --list
```

Полезные флаги: `--dry-run`, `--skip-base`, `--user deploy`.

После установки переподключитесь, чтобы применились zsh и группа `docker`. Пароли Redis, ClickHouse, Grafana и Silo лежат в `/root/.vps-bootstrap/credentials`. Мониторинг и S3 слушают только `127.0.0.1`. Если стандартный порт занят, установщик выбирает соседний свободный и печатает итоговые адреса в конце. Для туннеля подставьте порты из лога:

```bash
ssh -L 3000:127.0.0.1:3000 -L 9000:127.0.0.1:9000 -L 9001:127.0.0.1:9001 root@SERVER
```

Grafana: `http://127.0.0.1:3000`, логин `admin`. Консоль Silo: `http://127.0.0.1:9001`.

## Как расширять

1. Добавьте `modules/<name>.sh` с функцией `module_<name>`.
2. Подключите файл в `setup.sh`.
3. Допишите набор в `OPTIONAL_GROUPS` и ветку в `run_selected`.
4. При необходимости добавьте профиль в `apply_profile`.

Поддерживаются Ubuntu 22.04/24.04 и Debian 12/13. Если облачный firewall режет входящие, откройте 80/443 ещё и в панели провайдера.
