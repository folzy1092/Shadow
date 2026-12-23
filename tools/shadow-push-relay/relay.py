#!/usr/bin/env python3
"""Shadow push relay: Telegram web push -> Apple Push Notification service.

Telegram has no APNs key for Shadow's bundle, so Shadow registers a *web push*
subscription (`account.registerDevice`, token_type 10) whose endpoint is this
relay:

    POST /push/<sandbox|production>/<apns device token hex>/<notification key id hex>

The body is an `aesgcm` web push (salt in `Encryption`, sender key in
`Crypto-Key`). The relay cannot read it: the receiving key is derived on the
phone from the account's notification secret. It forwards the encrypted body,
salt and sender key unchanged in an APNs `alert` push with `mutable-content`,
and Shadow's notification service extension decrypts it.

The relay keeps no state. Configuration is read from the environment, see
README.md.
"""

from __future__ import annotations

import base64
import ipaddress
import json
import logging
import os
import re
import time
from dataclasses import dataclass
from typing import Optional, Protocol

from aiohttp import web

LOG = logging.getLogger("shadow-push-relay")

APNS_HOSTS = {
    "sandbox": "https://api.sandbox.push.apple.com",
    "production": "https://api.push.apple.com",
}
APNS_MAX_PAYLOAD = 4096
JWT_LIFETIME_SECONDS = 50 * 60
MAX_TTL_SECONDS = 28 * 24 * 60 * 60
DEFAULT_TELEGRAM_NETWORKS = "149.154.160.0/20,91.108.0.0/16"

DEVICE_TOKEN_RE = re.compile(r"^[0-9a-f]{64,200}$")
KEY_ID_RE = re.compile(r"^[0-9a-f]{16}$")
B64URL_RE = re.compile(r"^[A-Za-z0-9_-]+={0,2}$")


@dataclass(frozen=True)
class ApnsResult:
    status: int
    reason: str = ""


class ApnsSender(Protocol):
    async def send(self, environment: str, device_token: str, headers: dict, payload: bytes) -> ApnsResult: ...


class HttpApnsSender:
    """Sends over HTTP/2 with a token-based (.p8) provider JWT."""

    def __init__(self, key_pem: str, key_id: str, team_id: str):
        import httpx
        import jwt

        self._jwt = jwt
        self._key_pem = key_pem
        self._key_id = key_id
        self._team_id = team_id
        self._token: Optional[str] = None
        self._token_issued_at = 0.0
        self._client = httpx.AsyncClient(http2=True, timeout=15.0)

    def _provider_token(self) -> str:
        now = time.time()
        if self._token is None or now - self._token_issued_at > JWT_LIFETIME_SECONDS:
            self._token = self._jwt.encode(
                {"iss": self._team_id, "iat": int(now)},
                self._key_pem,
                algorithm="ES256",
                headers={"kid": self._key_id},
            )
            self._token_issued_at = now
        return self._token

    async def send(self, environment: str, device_token: str, headers: dict, payload: bytes) -> ApnsResult:
        url = f"{APNS_HOSTS[environment]}/3/device/{device_token}"
        request_headers = dict(headers)
        request_headers["authorization"] = f"bearer {self._provider_token()}"
        response = await self._client.post(url, content=payload, headers=request_headers)
        reason = ""
        if response.status_code != 200:
            try:
                reason = response.json().get("reason", "")
            except ValueError:
                reason = response.text[:100]
            if reason in ("ExpiredProviderToken", "InvalidProviderToken"):
                self._token = None
        return ApnsResult(response.status_code, reason)

    async def close(self) -> None:
        await self._client.aclose()


@dataclass(frozen=True)
class RelayConfig:
    topic: str
    fallback_title: str = "Shadow"
    fallback_body: str = "Новое сообщение"
    allowed_networks: tuple = ()
    trust_forwarded: bool = False
    compact_media: bool = True


def parse_header_params(value: str) -> dict:
    """Parses `a=b; c=d, e=f` (Encryption / Crypto-Key headers)."""
    params = {}
    for part in re.split(r"[;,]", value or ""):
        name, sep, item = part.strip().partition("=")
        if sep and name:
            params.setdefault(name.strip().lower(), item.strip().strip('"'))
    return params


def client_address(request: web.Request, config: RelayConfig) -> Optional[str]:
    if config.trust_forwarded:
        forwarded = request.headers.get("X-Forwarded-For", "")
        if forwarded:
            return forwarded.split(",")[0].strip()
        real_ip = request.headers.get("X-Real-IP")
        if real_ip:
            return real_ip.strip()
    return request.remote


def is_allowed_address(address: Optional[str], config: RelayConfig) -> bool:
    if not config.allowed_networks:
        return True
    try:
        parsed = ipaddress.ip_address(address or "")
    except ValueError:
        return False
    return any(parsed in network for network in config.allowed_networks)


def build_apns_request(config: RelayConfig, key_id: str, body: bytes, salt: str, dh: str,
                       ttl: Optional[int], urgency: str, now: float) -> tuple:
    payload = {
        "aps": {
            "alert": {"title": config.fallback_title, "body": config.fallback_body},
            "mutable-content": 1,
            "sound": "default",
        },
        "wp": base64.b64encode(body).decode("ascii"),
        "salt": salt,
        "dh": dh,
        "k": key_id,
    }
    if not config.compact_media:
        payload["shadow_compact_media"] = 0
    encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    headers = {
        "apns-push-type": "alert",
        "apns-topic": config.topic,
        "apns-priority": "10" if urgency in ("high", "") else "5",
    }
    if ttl is not None:
        headers["apns-expiration"] = "0" if ttl == 0 else str(int(now) + min(ttl, MAX_TTL_SECONDS))
    return headers, encoded


def parse_ttl(value: Optional[str]) -> Optional[int]:
    if value is None:
        return None
    try:
        ttl = int(value)
    except ValueError:
        return None
    return ttl if ttl >= 0 else None


CONFIG_KEY = web.AppKey("config", RelayConfig)
SENDER_KEY = web.AppKey("sender", object)


async def handle_push(request: web.Request) -> web.Response:
    config: RelayConfig = request.app[CONFIG_KEY]
    sender: ApnsSender = request.app[SENDER_KEY]

    if not is_allowed_address(client_address(request, config), config):
        return web.Response(status=403)

    environment = request.match_info["env"]
    device_token = request.match_info["token"].lower()
    key_id = request.match_info["key_id"].lower()
    if environment not in APNS_HOSTS or not DEVICE_TOKEN_RE.match(device_token) or not KEY_ID_RE.match(key_id):
        return web.Response(status=404)

    if request.headers.get("Content-Encoding", "").strip().lower() != "aesgcm":
        return web.Response(status=415, text="aesgcm only")
    salt = parse_header_params(request.headers.get("Encryption", "")).get("salt", "")
    dh = parse_header_params(request.headers.get("Crypto-Key", "")).get("dh", "")
    if not B64URL_RE.match(salt) or not B64URL_RE.match(dh):
        return web.Response(status=400, text="salt and dh required")

    if request.content_length is not None and request.content_length > APNS_MAX_PAYLOAD:
        return web.Response(status=413)
    body = await request.read()
    if not body:
        return web.Response(status=400, text="empty body")

    urgency = request.headers.get("Urgency", "").strip().lower()
    headers, payload = build_apns_request(
        config, key_id, body, salt, dh, parse_ttl(request.headers.get("TTL")), urgency, time.time()
    )
    if len(payload) > APNS_MAX_PAYLOAD:
        LOG.warning("push too large for APNs: body %d bytes", len(body))
        return web.Response(status=413)

    try:
        result = await sender.send(environment, device_token, headers, payload)
    except Exception as error:  # network failure towards APNs
        LOG.warning("APNs request failed: %s", type(error).__name__)
        return web.Response(status=503)

    token_hint = device_token[:8]
    if result.status == 200:
        LOG.info("delivered %s %s… %d bytes", environment, token_hint, len(body))
        return web.Response(status=201)
    LOG.warning("APNs %d %s for %s %s…", result.status, result.reason, environment, token_hint)
    if result.status == 410 or result.reason in ("BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"):
        # Telegram drops a subscription answered with 404/410.
        return web.Response(status=410)
    return web.Response(status=503)


async def handle_health(request: web.Request) -> web.Response:
    return web.Response(text="ok")


def make_app(config: RelayConfig, sender: ApnsSender) -> web.Application:
    app = web.Application(client_max_size=APNS_MAX_PAYLOAD)
    app[CONFIG_KEY] = config
    app[SENDER_KEY] = sender
    app.router.add_post("/push/{env}/{token}/{key_id}", handle_push)
    app.router.add_get("/health", handle_health)
    return app


def parse_networks(value: str) -> tuple:
    return tuple(ipaddress.ip_network(item.strip()) for item in value.split(",") if item.strip())


def config_from_environment() -> tuple:
    def required(name: str) -> str:
        value = os.environ.get(name, "").strip()
        if not value:
            raise SystemExit(f"missing environment variable {name}")
        return value

    networks = os.environ.get("SHADOW_RELAY_ALLOWED_NETWORKS", DEFAULT_TELEGRAM_NETWORKS)
    config = RelayConfig(
        topic=required("SHADOW_APNS_TOPIC"),
        fallback_title=os.environ.get("SHADOW_RELAY_FALLBACK_TITLE", "Shadow"),
        fallback_body=os.environ.get("SHADOW_RELAY_FALLBACK_BODY", "Новое сообщение"),
        allowed_networks=parse_networks(networks),
        trust_forwarded=os.environ.get("SHADOW_RELAY_TRUST_FORWARDED", "0") == "1",
        compact_media=os.environ.get("SHADOW_RELAY_COMPACT_MEDIA", "1") != "0",
    )
    with open(required("SHADOW_APNS_KEY_FILE"), "r", encoding="ascii") as key_file:
        key_pem = key_file.read()
    sender = HttpApnsSender(key_pem, required("SHADOW_APNS_KEY_ID"), required("SHADOW_APNS_TEAM_ID"))
    host = os.environ.get("SHADOW_RELAY_HOST", "127.0.0.1")
    port = int(os.environ.get("SHADOW_RELAY_PORT", "8787"))
    return config, sender, host, port


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    config, sender, host, port = config_from_environment()
    app = make_app(config, sender)

    async def close_sender(_app: web.Application) -> None:
        await sender.close()

    app.on_cleanup.append(close_sender)
    web.run_app(app, host=host, port=port, access_log=None)


if __name__ == "__main__":
    main()
