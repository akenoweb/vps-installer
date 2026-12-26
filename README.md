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

Профили: `base`, `web`, `backend`, `observe`, `full`.

## Как запустить на новой VPS

После публикации репозитория достаточно одной команды в терминале сервера. `install.sh` сам скачает код и запустит установку.

```bash
bash <(curl -fsSL <RAW_INSTALL_URL>)
```

Если на пустой ОС ещё нет `curl`:

```bash
apt-get update && apt-get install -y curl ca-certificates
bash <(curl -fsSL <RAW_INSTALL_URL>)
```

Для GitHub ссылка на скрипт выглядит так:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/<USER>/<REPO>/main/install.sh)
```

Перед этим в `install.sh` нужно прописать clone URL репозитория в `DEFAULT_REPO_URL`. Тогда серверу не нужно ничего клонировать вручную.

Сразу с флагами:

```bash
bash <(curl -fsSL <RAW_INSTALL_URL>) --yes
bash <(curl -fsSL <RAW_INSTALL_URL>) --with caddy,go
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
sudo bash setup.sh --with caddy,go
sudo bash setup.sh --profile backend
sudo bash setup.sh --all
sudo bash setup.sh --list
```

Полезные флаги: `--dry-run`, `--skip-base`, `--user deploy`.

После установки переподключитесь, чтобы применились zsh и группа `docker`. Пароли Redis, ClickHouse и Grafana лежат в `/root/.vps-bootstrap/credentials`. Мониторинг слушает только `127.0.0.1`:

```bash
ssh -L 3000:127.0.0.1:3000 root@SERVER
```

Grafana: `http://127.0.0.1:3000`, логин `admin`.

## Как расширять

1. Добавьте `modules/<name>.sh` с функцией `module_<name>`.
2. Подключите файл в `setup.sh`.
3. Допишите набор в `OPTIONAL_GROUPS` и ветку в `run_selected`.
4. При необходимости добавьте профиль в `apply_profile`.

Поддерживаются Ubuntu 22.04/24.04 и Debian 12/13. Если облачный firewall режет входящие, откройте 80/443 ещё и в панели провайдера.
