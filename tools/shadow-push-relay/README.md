# Shadow push relay

Telegram has no APNs key for Shadow's bundle, so it cannot push to Shadow
directly. Shadow registers a **web push** subscription instead
(`account.registerDevice`, token type 10) whose endpoint is this relay:

```
POST https://<your domain>/push/<sandbox|production>/<APNs device token>/<notification key id>
```

Telegram encrypts every push (`aesgcm` web push) to a key that only the phone
can derive, from the account's notification secret. The relay **cannot read
pushes**: it forwards the encrypted body, `salt` and sender key `dh` unchanged in
an APNs alert push with `mutable-content`, and Shadow's notification service
extension decrypts it. The relay keeps no state.

If the extension cannot decrypt a push, iOS shows the fallback text
(`Shadow` / `Новое сообщение`).

## What you need

- An APNs key (`.p8`) from Apple Developer → Certificates, IDs & Profiles →
  Keys, with "Apple Push Notifications service (APNs)" ticked. Note its
  **Key ID**. The file downloads once. Keep it on the server only: never commit
  it or send it anywhere.
- The **Team ID** of the team that signs Shadow.
- A domain with HTTPS in front of the relay (nginx, Caddy, Cloudflare…). The
  relay itself speaks plain HTTP on localhost.
- Python 3.9+.

## Install (Debian/Ubuntu)

```sh
sudo useradd --system --home /opt/shadow-push-relay shadow-push
sudo mkdir -p /opt/shadow-push-relay /etc/shadow-push-relay
sudo cp relay.py requirements.txt /opt/shadow-push-relay/
sudo python3 -m venv /opt/shadow-push-relay/venv
sudo /opt/shadow-push-relay/venv/bin/pip install -r /opt/shadow-push-relay/requirements.txt

sudo cp AuthKey_XXXXXXXXXX.p8 /etc/shadow-push-relay/apns.p8
sudo chown shadow-push /etc/shadow-push-relay/apns.p8
sudo chmod 600 /etc/shadow-push-relay/apns.p8
```

`/etc/shadow-push-relay.env`:

```sh
SHADOW_APNS_KEY_FILE=/etc/shadow-push-relay/apns.p8
SHADOW_APNS_KEY_ID=XXXXXXXXXX
# Team ID and bundle id of the installed Shadow: Shadow → Разное → Диагностика push
SHADOW_APNS_TEAM_ID=XXXXXXXXXX
SHADOW_APNS_TOPIC=<CFBundleIdentifier>
# Behind a reverse proxy on the same machine:
SHADOW_RELAY_TRUST_FORWARDED=1
```

```sh
sudo cp shadow-push-relay.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now shadow-push-relay
curl http://127.0.0.1:8787/health   # ok
```

nginx (inside the HTTPS `server` block):

```nginx
location /push/ {
    proxy_pass http://127.0.0.1:8787;
    proxy_set_header X-Forwarded-For $remote_addr;
    client_max_body_size 8k;
}
```

Caddy:

```
push.example.com {
    reverse_proxy /push/* 127.0.0.1:8787
}
```

Then in Shadow: Shadow → Разное → Диагностика push → the server address field,
enter `https://push.example.com`, «Сохранить адрес сервера».

Step-by-step setup (what the owner does, what a server agent does):
[`docs/shadow-push-relay-setup.md`](../../docs/shadow-push-relay-setup.md).

## Settings

| Variable | Default | |
|---|---|---|
| `SHADOW_APNS_KEY_FILE` | required | path to the `.p8` |
| `SHADOW_APNS_KEY_ID` | required | the key's Key ID |
| `SHADOW_APNS_TEAM_ID` | required | team that signs Shadow |
| `SHADOW_APNS_TOPIC` | required | Shadow's bundle id |
| `SHADOW_RELAY_HOST` / `_PORT` | `127.0.0.1` / `8787` | listen address |
| `SHADOW_RELAY_ALLOWED_NETWORKS` | Telegram's `149.154.160.0/20,91.108.0.0/16` | empty = accept anyone |
| `SHADOW_RELAY_TRUST_FORWARDED` | `0` | `1` reads the client address from `X-Forwarded-For` (only behind your own proxy) |
| `SHADOW_RELAY_FALLBACK_TITLE` / `_BODY` | `Shadow` / `Новое сообщение` | shown if the phone cannot decrypt |
| `SHADOW_RELAY_COMPACT_MEDIA` | `1` | `0` restores the legacy formatting for voice/video messages and stickers on compatible Shadow clients; restart relay after changing |

## Answers to Telegram

- `201`: delivered to APNs.
- `410`: APNs no longer knows the device (`Unregistered`, `BadDeviceToken`);
  Telegram drops the subscription.
- `503`: APNs failed or is unreachable.
- `400/404/413/415`: malformed request, wrong path, push too large for APNs
  (4 KB), not `aesgcm`.
- `403`: sender outside the allowed networks.

## Limits

- Pushes reach only installs signed by the team that owns the key.
- Calls (VoIP/PushKit) are not relayed.
- Development-signed builds use APNs `sandbox`; Shadow puts the right
  environment in the endpoint itself.

## Tests

```sh
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt http_ece pytest
.venv/bin/python -m pytest tests
```
