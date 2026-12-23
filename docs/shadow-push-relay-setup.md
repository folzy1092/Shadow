# Свой сервер уведомлений для Shadow (push relay): полная инструкция

Shadow 2.8.0+ получает уведомления о сообщениях через твой собственный сервер.
Telegram не может слать push напрямую в Shadow (у него нет APNs-ключа для нашей
подписи), поэтому Shadow регистрирует в Telegram **web push** с адресом твоего
сервера. Telegram шлёт туда **зашифрованное** уведомление, сервер пересылает его
в Apple (APNs) твоим ключом, а расширение уведомлений на iPhone расшифровывает
его и показывает. Сервер прочитать уведомления не может и ничего не хранит.

```
Telegram ──HTTPS POST (зашифровано)──▶ https://<домен>/push/…  (nginx/Caddy)
                                          └─▶ 127.0.0.1:8787 relay.py ──▶ APNs ──▶ iPhone
```

Код сервера: [`tools/shadow-push-relay/`](../tools/shadow-push-relay/) в этом
репозитории (`relay.py`, `requirements.txt`, `shadow-push-relay.service`,
`README.md`).

Документ из двух частей:

- **Часть 1 — для тебя (человека).** То, что может сделать только владелец
  Apple-аккаунта и телефона. Агенту это не поручить.
- **Часть 2 — для агента с доступом к серверу.** Отдай ему ссылку на этот файл и
  значения из шага 1.6.

---

## Часть 1. Что делаешь ты

### 1.1. Поставь Shadow 2.8.0 или новее

Настройка сервера есть только с 2.8.0. Чтобы уведомления показывали текст
сообщения, а не заглушку, нужна 2.9.0+ и шаг 1.2а.

### 1.2. Посмотри, чем подписан твой Shadow

Shadow → **Разное** → **Диагностика push**. Внизу отчёт, выпиши оттуда:

| Строка отчёта | Что это | Пример |
|---|---|---|
| `CFBundleIdentifier` | bundle ID — пойдёт в `SHADOW_APNS_TOPIC` | `ph.telegra.Telegra` |
| `Team Identifier` | Team ID команды, которая подписала приложение | `68P6XULRJG` |
| `aps-environment` | `development` или `production` | `production` |
| `Shared container accessible` | должно быть `true` | `true` |
| `NotificationService detected` | должно быть не «Нет» | `ph.telegra.Telegra.NotificationService` |

**Проверка, сработает ли вообще (самое важное):**

- APNs-ключ можно создать только в **своём** платном Apple Developer аккаунте
  ($99/год), и push дойдут только до копии, подписанной **этой же командой**
  (тот же Team ID). Если Shadow подписан чужим сертификатом (общий сертификат
  ESign/магазина подписей и т. п.), ключа к этой команде у тебя нет, и
  уведомления через свой сервер работать **не будут**. Тогда сначала переподпиши
  Shadow своим сертификатом (.p12 + .mobileprovision своей команды, например
  через «Автообновление» в Shadow) и повтори шаг 1.2.
- `aps-environment: Отсутствует` — в профиле нет push. В Apple Developer →
  Identifiers → твой App ID → включи **Push Notifications**, перевыпусти
  provisioning profile, переподпиши Shadow.
- `Shared container accessible: false` или `NotificationService detected: Нет` —
  уведомления будут приходить, но вместо текста сообщения будет заглушка
  «Shadow / Новое сообщение»: расширению нечем расшифровать. Нужна сборка с
  расширением NotificationService и подпись, при которой у приложения и
  расширения есть общая App Group. Как поставить такую сборку — шаг 1.2а.

### 1.2а. Поставь сборку с NotificationService (Shadow 2.9.0+)

С 2.9.1 **Shadow.ipa** содержит NotificationService. Старый адрес
**Shadow-push.ipa** отдаёт тот же файл для обновлятора 2.9.0. У самой
сборки 38472 расширение было только в Shadow-push.ipa.
Для переподписи нужны два профиля одной команды и общий сертификат.
Здесь `<bundle>` обозначает CFBundleIdentifier из шага 1.2.

1. **Identifiers → App Groups → +**: группа `group.<bundle>` (например
   `group.app.tisland.shadow`). Если такая уже есть — пропусти.
2. **Identifiers → App IDs**: у App ID приложения `<bundle>` включи
   **App Groups** и отметь эту группу. Перевыпусти профиль приложения и
   выбери его в «Автообновлении» заново (строка «Профиль (.mobileprovision)»).
3. **Identifiers → App IDs → +**: новый App ID `<bundle>.NotificationService`
   (explicit, не wildcard), включи **App Groups** и отметь ту же группу.
   Push Notifications расширению не нужен.
4. **Profiles → +**: профиль того же типа, что у приложения (Development или
   Ad Hoc), на App ID `<bundle>.NotificationService`, с **тем же сертификатом**,
   что в .p12, и с твоим iPhone. Скачай `.mobileprovision`.
5. Shadow → **Разное** → **Автообновление** → **Профиль NotificationService** —
   выбери этот файл. Shadow сразу проверит: App ID, команду, срок и группу
   `group.<bundle>`; неподходящий профиль не сохранится, а под строкой будет
   написано, что не так. Потом «Проверить сертификат».
6. На экране «Обновление» нажми **Обновить**. Для приложения и расширения
   применяются разные профили. В новой версии без второго профиля обновление
   копии с расширением остановится. Если расширения не было, можно явно
   выбрать обновление без него. Тогда relay сможет показать только заглушку.
7. Повтори шаг 1.2: `NotificationService detected` должен показать
   `<bundle>.NotificationService`, `Shared container accessible` — `true`.

При смене команды или App ID нужна отдельная установка. Сначала сохрани
настройки и оставь старый клиент на устройстве до проверки новой копии.
[Переход и проверка](shadow-one-ipa.md).

### 1.2б. Аватарки отправителей и компактные уведомления (2.9.2+)

- В «Диагностика push» строка `Communication Notifications` показывает реальную
  подписанную возможность приложения. Для аватарок iOS нужен entitlement
  `com.apple.developer.usernotifications.communication`. Включи Communication
  Notifications у своего App ID, если Apple Developer позволяет, перевыпусти
  профиль и переподпиши. Не добавляй entitlement вручную, если его нет в профиле.
- Разреши показ имени и превью в Telegram и iOS. Если аватарка не сохранена
  локально, расширение может показать инициалы; маленькую иконку Shadow рисует iOS.
- В 2.9.2+ голосовые и кружки форматируются компактно, стикеры подписываются
  на языке приложения. Сервер не расшифровывает сообщения.
- После обновления relay можно задать `SHADOW_RELAY_COMPACT_MEDIA=0` в env и
  перезапустить сервис, чтобы вернуть прежний вид. `1` (по умолчанию) включает
  компактный вид. Старый relay без этого поля тоже работает.

### 1.3. Создай APNs-ключ (.p8)

1. <https://developer.apple.com/account/resources/authkeys/list> → **«+»**.
2. Имя любое, отметь **Apple Push Notifications service (APNs)** → Configure:
   - Environment: **Sandbox & Production** (если спросит);
   - Key restriction: **Team Scoped (All Topics)** (если спросит).
3. Continue → Register → **Download**. Файл `AuthKey_XXXXXXXXXX.p8` скачивается
   **один раз**, сохрани его.
4. Выпиши **Key ID** (10 символов, он же в имени файла) и **Team ID** (вверху
   справа на сайте, под именем аккаунта). Team ID должен совпасть с
   `Team Identifier` из шага 1.2.

Не отправляй `.p8` в чат ни одному ИИ, не коммить в репозиторий, не пересылай в
мессенджерах. Это ключ, которым можно слать push от имени твоей команды.

### 1.4. Домен

Нужен домен или поддомен, который смотрит на сервер, например
`push.example.com`: у регистратора/в DNS добавь **A-запись** `push` → IP сервера
(и AAAA, если у сервера есть IPv6). Если сидишь за Cloudflare — поставь у этой
записи **серую тучку (DNS only)**, без проксирования.

Нет домена — можно без него: агент возьмёт адрес вида
`<IP-с-дефисами>.sslip.io` (например `203-0-113-7.sslip.io`), сертификат для
него выдаётся автоматически. Скажи агенту, что домена нет.

### 1.5. Положи ключ на сервер сам

Со своего Mac (подставь пользователя, адрес сервера и имя файла):

```bash
scp ~/Downloads/AuthKey_XXXXXXXXXX.p8 user@SERVER:/tmp/apns.p8
```

Агент сам переложит его в нужное место с нужными правами и удалит из `/tmp`.

### 1.6. Передай агенту

Скопируй агенту такое сообщение:

```
Настрой push relay для Shadow по инструкции:
https://github.com/folzy1092/Shadow/blob/master/docs/shadow-push-relay-setup.md
(часть 2). Значения:
- APNs Key ID: XXXXXXXXXX
- Team ID: XXXXXXXXXX
- Bundle ID (topic): <CFBundleIdentifier из диагностики>
- aps-environment: <development|production>
- Домен: push.example.com   (или: домена нет, используй sslip.io)
- Ключ .p8 лежит на сервере: /tmp/apns.p8
```

Key ID, Team ID и bundle ID — не секреты, их можно писать в чат. Секрет только
сам файл `.p8`.

### 1.7. Когда агент закончит — включи в Shadow

1. Shadow → **Разное** → **Диагностика push** → верхнее поле (подсказка
   `https://push.example.com`) → впиши адрес, который дал агент (без `/push` в
   конце) → **«Сохранить адрес сервера»**.
2. Под полем должно появиться «Web push: …» с успешной регистрацией,
   а в отчёте строка `Web push (свой сервер): …` — тоже успешная. Если там
   ошибка — нажми **«Повторить регистрацию push»** и проверь код ответа. Не передавай токены и ключи.
3. Сверни Shadow, попроси кого-нибудь написать тебе (или напиши себе с другого
   аккаунта). Должно прийти уведомление с текстом сообщения. Агент в это время
   смотрит лог (шаг 2.9).

Чего не будет: звонки (VoIP) через relay не идут.

---

## Часть 2. Инструкция для агента на сервере

Ты настраиваешь stateless HTTP-сервис, который принимает web push от Telegram и
пересылает в APNs. Исходники — каталог `tools/shadow-push-relay/` публичного
репозитория `https://github.com/folzy1092/Shadow` (ветка `master`). Читай
`tools/shadow-push-relay/README.md` и `relay.py` как справку; ниже — точный
порядок действий.

Входные данные от пользователя: `KEY_ID`, `TEAM_ID`, `TOPIC` (bundle ID),
`APS_ENV` (`development`/`production`), `DOMAIN` (или «домена нет»), путь к
ключу (обычно `/tmp/apns.p8`). Если чего-то нет — спроси, не выдумывай.

### Правила

- **Никогда не выводи содержимое `.p8`** (никаких `cat`, `head`, логов с ним), не
  копируй его никуда, кроме `/etc/shadow-push-relay/apns.p8`, не коммить.
- Relay слушает только `127.0.0.1:8787`. Порт 8787 наружу не открывать.
- Не ослабляй фильтр отправителей (`SHADOW_RELAY_ALLOWED_NETWORKS`) без причины
  из логов (см. 2.10).
- Не трогай чужие сайты в существующем конфиге nginx/Caddy: добавляй отдельный
  `server`/сайт для `DOMAIN`.
- Команды ниже для Debian/Ubuntu с systemd, от root (или через `sudo`). На
  другой системе — те же шаги своим пакетным менеджером.

### 2.1. Разведка

```bash
cat /etc/os-release | head -3
python3 --version            # нужен 3.9+
ss -ltnp | grep -E ':(80|443|8787)\b' || true
systemctl is-active nginx caddy 2>/dev/null || true
curl -sS -o /dev/null -w '%{http_code}\n' https://api.push.apple.com/   # любой код (обычно 404/405) = APNs достижим; таймаут = нет
```

Если на 80/443 уже есть nginx или Caddy — используй его (2.6). Если ничего нет —
поставь Caddy (проще всего, сам получает сертификат). Если APNs недостижим с
сервера — остановись и сообщи пользователю: на этом сервере relay работать не
сможет.

### 2.2. Код relay

```bash
apt-get update && apt-get install -y python3-venv git curl
useradd --system --home /opt/shadow-push-relay --shell /usr/sbin/nologin shadow-push 2>/dev/null || true
mkdir -p /opt/shadow-push-relay /etc/shadow-push-relay

SRC=$(mktemp -d)
git clone --depth 1 --filter=blob:none --sparse https://github.com/folzy1092/Shadow.git "$SRC"
git -C "$SRC" sparse-checkout set tools/shadow-push-relay
cp "$SRC"/tools/shadow-push-relay/{relay.py,requirements.txt,shadow-push-relay.service} /opt/shadow-push-relay/
git -C "$SRC" rev-parse --short HEAD     # запомни версию для отчёта
rm -rf "$SRC"

python3 -m venv /opt/shadow-push-relay/venv
/opt/shadow-push-relay/venv/bin/pip install --upgrade pip
/opt/shadow-push-relay/venv/bin/pip install -r /opt/shadow-push-relay/requirements.txt
```

Если `git clone` недоступен, скачай три файла через
`https://raw.githubusercontent.com/folzy1092/Shadow/master/tools/shadow-push-relay/<файл>`.

### 2.3. Ключ

```bash
install -o shadow-push -g shadow-push -m 600 /tmp/apns.p8 /etc/shadow-push-relay/apns.p8
shred -u /tmp/apns.p8 2>/dev/null || rm -f /tmp/apns.p8
head -c 27 /etc/shadow-push-relay/apns.p8; echo   # должно быть ровно: -----BEGIN PRIVATE KEY-----
```

Последняя команда печатает только заголовок PEM, не ключ. Если заголовок
другой — файл не тот, остановись и скажи пользователю.

### 2.4. Конфиг

```bash
cat > /etc/shadow-push-relay.env <<'EOF'
SHADOW_APNS_KEY_FILE=/etc/shadow-push-relay/apns.p8
SHADOW_APNS_KEY_ID=KEY_ID
SHADOW_APNS_TEAM_ID=TEAM_ID
SHADOW_APNS_TOPIC=TOPIC
SHADOW_RELAY_HOST=127.0.0.1
SHADOW_RELAY_PORT=8787
# relay стоит за своим прокси на этой же машине: адрес клиента берётся из X-Forwarded-For
SHADOW_RELAY_TRUST_FORWARDED=1
EOF
chmod 600 /etc/shadow-push-relay.env
```

Замени `KEY_ID`, `TEAM_ID`, `TOPIC` на значения пользователя (без кавычек).
`SHADOW_RELAY_ALLOWED_NETWORKS` не задавай: по умолчанию пускаются только сети
Telegram `149.154.160.0/20,91.108.0.0/16`.

### 2.5. Проверка ключа в APNs (до запуска сервиса)

Шлёт тестовый push на заведомо несуществующий токен: Apple сначала проверяет
ключ, потом токен, так что ответ показывает, правильные ли Key ID / Team ID /
ключ / topic.

```bash
cat > /tmp/apns_check.py <<'EOF'
import asyncio, os, sys
sys.path.insert(0, "/opt/shadow-push-relay")
import relay

async def main():
    with open(os.environ["SHADOW_APNS_KEY_FILE"]) as f:
        sender = relay.HttpApnsSender(f.read(), os.environ["SHADOW_APNS_KEY_ID"], os.environ["SHADOW_APNS_TEAM_ID"])
    headers = {"apns-push-type": "alert", "apns-topic": os.environ["SHADOW_APNS_TOPIC"], "apns-priority": "10"}
    for env in ("sandbox", "production"):
        result = await sender.send(env, "0" * 64, headers, b'{"aps":{"alert":"check"}}')
        print(env, result.status, result.reason)
    await sender.close()

asyncio.run(main())
EOF
( set -a; . /etc/shadow-push-relay.env; set +a; /opt/shadow-push-relay/venv/bin/python /tmp/apns_check.py )
rm -f /tmp/apns_check.py
```

Как читать (важна строка того окружения, что в `APS_ENV`: `development` →
`sandbox`, `production` → `production`):

| Ответ | Значит |
|---|---|
| `400 BadDeviceToken` | **Всё верно.** Ключ, Key ID и Team ID приняты. |
| `403 InvalidProviderToken` | Не тот Key ID или Team ID, или ключ не от этой команды. Сверь с пользователем. |
| `400 TopicDisallowed` / `DeviceTokenNotForTopic` | Ключ ограничен другими bundle ID или неверный `TOPIC`. |
| `403` только в одном окружении | Ключ создан только для одного окружения. Не страшно, если это не окружение из `APS_ENV`; иначе пользователю нужен новый ключ «Sandbox & Production». |
| Исключение/таймаут | Нет связи с `api.push.apple.com:443` или `api.sandbox.push.apple.com:443`. |

Не переходи дальше, пока нужное окружение не даёт `400 BadDeviceToken`.

### 2.6. Сервис

```bash
cp /opt/shadow-push-relay/shadow-push-relay.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now shadow-push-relay
sleep 2
systemctl --no-pager status shadow-push-relay | head -5
curl -sS http://127.0.0.1:8787/health; echo        # ok
```

Если не стартует: `journalctl -u shadow-push-relay -n 50 --no-pager`
(`missing environment variable …` — опечатка в env-файле).

### 2.7. HTTPS-прокси

Домен должен уже указывать на сервер: `getent hosts DOMAIN` или
`dig +short DOMAIN` = IP сервера. Без домена используй `DOMAIN=<IP с дефисами>.sslip.io`
(например `203-0-113-7.sslip.io`), он резолвится сам. Открой 80 и 443, если
есть файрвол: `ufw allow 80/tcp && ufw allow 443/tcp` (только если ufw активен).

**Вариант А — Caddy** (если на 80/443 ничего нет или уже стоит Caddy):

```bash
apt-get install -y caddy      # если нет в репозиториях — по https://caddyserver.com/docs/install
```

Добавь в `/etc/caddy/Caddyfile` (не затирая другие сайты):

```
DOMAIN {
    handle /push/* {
        reverse_proxy 127.0.0.1:8787
    }
    handle {
        respond 404
    }
}
```

```bash
caddy validate --config /etc/caddy/Caddyfile && systemctl reload caddy
```

Caddy сам получит сертификат и сам выставит `X-Forwarded-For` с реальным IP
клиента (чужой заголовок от клиента он не пропускает).

**Вариант Б — nginx** (если уже стоит nginx). Отдельный файл
`/etc/nginx/sites-available/shadow-push` (или `conf.d/shadow-push.conf`):

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name DOMAIN;

    location /push/ {
        proxy_pass http://127.0.0.1:8787;
        proxy_set_header X-Forwarded-For $remote_addr;
        client_max_body_size 8k;
    }
    location / { return 404; }
}
```

Именно `$remote_addr`, **не** `$proxy_add_x_forwarded_for`: relay верит первому
адресу в заголовке, и с `$proxy_add_…` отправитель мог бы подставить чужой IP.

```bash
ln -sf /etc/nginx/sites-available/shadow-push /etc/nginx/sites-enabled/shadow-push   # для sites-* схемы
nginx -t && systemctl reload nginx
apt-get install -y certbot python3-certbot-nginx
certbot --nginx -d DOMAIN --redirect --non-interactive --agree-tos --register-unsafely-without-email
nginx -t && systemctl reload nginx
```

Если перед сервером Cloudflare с оранжевой тучкой — попроси пользователя
выключить проксирование для этой записи (иначе все запросы придут с IP
Cloudflare и получат 403).

### 2.8. Проверка снаружи

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://DOMAIN/push/x          # 404 или 405 — прокси и сертификат работают
curl -sS -o /dev/null -w '%{http_code}\n' -X POST \
  https://DOMAIN/push/production/$(printf '0%.0s' $(seq 64))/0000000000000000   # 403 — фильтр сетей работает (запрос не из сети Telegram)
```

Ожидается: первая команда `404`/`405` (не ошибка TLS, не `502`), вторая `403`.
`502` — relay не запущен или прокси смотрит не туда. Ошибка сертификата —
проблема с выпуском (DNS не указывает на сервер, закрыт порт 80).

### 2.9. Сдача пользователю и живая проверка

Сообщи пользователю адрес **`https://DOMAIN`** (без `/push`) и попроси выполнить
шаг 1.7. Пока он проверяет:

```bash
journalctl -u shadow-push-relay -f
# и, если nginx:  tail -f /var/log/nginx/access.log | grep ' /push/'
```

Успех выглядит так: `delivered production 1a2b3c4d… 312 bytes` (или
`sandbox`). После этого у пользователя должно прийти уведомление с текстом.

### 2.10. Если что-то не так

| Симптом | Что делать |
|---|---|
| В логах relay ничего, в access.log nginx `403` от IP не из `149.154.160.0/20` / `91.108.0.0/16` | Telegram шлёт с другой сети. Убедись по whois, что IP принадлежит Telegram (AS62041, AS59930, AS62014, AS44907, AS211157), и добавь сеть: `SHADOW_RELAY_ALLOWED_NETWORKS=149.154.160.0/20,91.108.0.0/16,<сеть>` в env, `systemctl restart shadow-push-relay`. |
| Совсем нет запросов на `/push/` | Регистрация не прошла: пусть пользователь посмотрит строку `Web push (свой сервер)` в «Диагностике push» и нажмёт «Повторить регистрацию push». Проверь, что адрес в Shadow ровно `https://DOMAIN`. |
| `APNs 403 InvalidProviderToken` | Не те Key ID / Team ID (вернись к 2.5). |
| `APNs 400 DeviceTokenNotForTopic` → relay отвечает `410` | `TOPIC` не равен bundle ID установленного Shadow, или Shadow подписан другой командой. Сверь `CFBundleIdentifier` и `Team Identifier` из диагностики. |
| `APNs 400 BadDeviceToken` на реальном токене | Несовпадение окружения: токен sandbox, а адрес production или наоборот. Shadow сам выбирает окружение по профилю подписи; пусть пользователь проверит `aps-environment` и перерегистрирует («Повторить регистрацию push»). |
| `APNs request failed: ConnectError/…` → `503` | Нет связи сервера с APNs. |
| Уведомление приходит, но текст «Shadow / Новое сообщение» | Проверь последнее событие NSE, подписи, общую группу, ограничения превью и вход в нужный аккаунт. |
| `413` | Слишком большой push для APNs (лимит 4 КБ). Единичные случаи нормальны. |

### 2.11. Отчёт пользователю

Коротко: адрес для Shadow (`https://DOMAIN`), версия relay (коммит из 2.2),
результат 2.5 по нужному окружению, результат 2.8, как смотреть логи
(`journalctl -u shadow-push-relay -f`), как обновить relay (повторить 2.2 и
`systemctl restart shadow-push-relay`). Содержимое ключа в отчёт не включать.
