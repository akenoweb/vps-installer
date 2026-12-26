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

Репозиторий должен быть доступен серверу по git: публичный HTTPS или SSH с ключом на этой машине.

На пустой VPS, от root, подставьте свою git-ссылку:

```bash
apt-get update && apt-get install -y git ca-certificates
git clone <GIT_URL> /opt/vps-bootstrap
bash /opt/vps-bootstrap/install.sh
```

Одной строкой, если git уже стоит:

```bash
bash -c 'apt-get update && apt-get install -y git ca-certificates && git clone <GIT_URL> /opt/vps-bootstrap && bash /opt/vps-bootstrap/install.sh'
```

`install.sh` при повторном запуске делает `git pull` и снова вызывает `setup.sh`. Флаги настройки можно передать сразу:

```bash
bash /opt/vps-bootstrap/install.sh --yes
bash /opt/vps-bootstrap/install.sh --with caddy,go
bash /opt/vps-bootstrap/install.sh --repo <GIT_URL> --profile backend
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
