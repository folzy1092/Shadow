"""Relay tests: a real aesgcm web push (http_ece) through the relay to a fake APNs."""

import asyncio
import base64
import json
import os
import sys

import http_ece
import pytest
from aiohttp.test_utils import TestClient, TestServer
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import relay  # noqa: E402

DEVICE_TOKEN = "ab" * 32
KEY_ID = "0123456789abcdef"
TOPIC = "app.tisland.shadow"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(value: str) -> bytes:
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


def raw_public_key(private_key: ec.EllipticCurvePrivateKey) -> bytes:
    return private_key.public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
    )


class FakeApns:
    def __init__(self, result=relay.ApnsResult(200)):
        self.result = result
        self.calls = []

    async def send(self, environment, device_token, headers, payload):
        self.calls.append((environment, device_token, headers, payload))
        if isinstance(self.result, Exception):
            raise self.result
        return self.result


def encrypt_push(plaintext: bytes, receiver: ec.EllipticCurvePrivateKey, auth: bytes) -> tuple:
    sender = ec.generate_private_key(ec.SECP256R1())
    salt = os.urandom(16)
    body = http_ece.encrypt(
        plaintext, salt=salt, private_key=sender, dh=raw_public_key(receiver),
        auth_secret=auth, version="aesgcm",
    )
    headers = {
        "Content-Encoding": "aesgcm",
        "Encryption": f"salt={b64url(salt)}",
        "Crypto-Key": f"dh={b64url(raw_public_key(sender))};p256ecdsa=AAAA",
        "TTL": "2419200",
        "Urgency": "high",
    }
    return body, headers


def run(coroutine):
    return asyncio.run(coroutine)


async def post(app, path, body, headers):
    async with TestClient(TestServer(app)) as client:
        response = await client.post(path, data=body, headers=headers)
        return response.status


def make(config=None, sender=None):
    sender = sender or FakeApns()
    return relay.make_app(config or relay.RelayConfig(topic=TOPIC), sender), sender


PATH = f"/push/sandbox/{DEVICE_TOKEN}/{KEY_ID}"


def test_forwards_encrypted_push_that_the_receiver_can_decrypt():
    receiver = ec.generate_private_key(ec.SECP256R1())
    auth = os.urandom(16)
    plaintext = json.dumps({"p": "abc_-"}).encode()
    body, headers = encrypt_push(plaintext, receiver, auth)
    app, apns = make()

    status = run(post(app, PATH, body, headers))

    assert status == 201
    environment, token, apns_headers, payload = apns.calls[0]
    assert (environment, token) == ("sandbox", DEVICE_TOKEN)
    assert apns_headers["apns-push-type"] == "alert"
    assert apns_headers["apns-topic"] == TOPIC
    assert apns_headers["apns-priority"] == "10"
    assert int(apns_headers["apns-expiration"]) > 0
    message = json.loads(payload)
    assert message["aps"]["mutable-content"] == 1
    assert message["k"] == KEY_ID
    forwarded = base64.b64decode(message["wp"])
    assert forwarded == body
    decrypted = http_ece.decrypt(
        forwarded, salt=b64url_decode(message["salt"]), private_key=receiver,
        dh=b64url_decode(message["dh"]), auth_secret=auth, version="aesgcm",
    )
    assert decrypted == plaintext


def test_largest_telegram_sized_push_fits_apns_limit():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"x" * 2600, receiver, os.urandom(16))
    app, apns = make()

    assert run(post(app, PATH, body, headers)) == 201
    assert len(apns.calls[0][3]) <= relay.APNS_MAX_PAYLOAD


def test_push_too_large_for_apns_is_refused():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"x" * 3200, receiver, os.urandom(16))
    app, apns = make()

    assert run(post(app, PATH, body, headers)) == 413
    assert apns.calls == []


def test_unregistered_device_answers_gone():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    app, _ = make(sender=FakeApns(relay.ApnsResult(400, "BadDeviceToken")))

    assert run(post(app, PATH, body, headers)) == 410


def test_apns_failure_answers_unavailable():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    app, _ = make(sender=FakeApns(ConnectionError()))

    assert run(post(app, PATH, body, headers)) == 503


@pytest.mark.parametrize("path", [
    f"/push/staging/{DEVICE_TOKEN}/{KEY_ID}",
    f"/push/sandbox/xyz/{KEY_ID}",
    f"/push/sandbox/{DEVICE_TOKEN}/123",
])
def test_malformed_paths_are_not_found(path):
    app, apns = make()
    assert run(post(app, path, b"x", {"Content-Encoding": "aesgcm"})) == 404
    assert apns.calls == []


def test_other_content_encodings_are_refused():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    headers["Content-Encoding"] = "aes128gcm"
    app, _ = make()

    assert run(post(app, PATH, body, headers)) == 415


def test_missing_salt_is_refused():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    del headers["Encryption"]
    app, _ = make()

    assert run(post(app, PATH, body, headers)) == 400


def test_address_outside_allowed_networks_is_forbidden():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    config = relay.RelayConfig(topic=TOPIC, allowed_networks=relay.parse_networks("149.154.160.0/20"))
    app, apns = make(config=config)

    assert run(post(app, PATH, body, headers)) == 403
    assert apns.calls == []


def test_forwarded_address_is_used_when_trusted():
    receiver = ec.generate_private_key(ec.SECP256R1())
    body, headers = encrypt_push(b"{}", receiver, os.urandom(16))
    headers["X-Forwarded-For"] = "149.154.162.195, 10.0.0.1"
    config = relay.RelayConfig(
        topic=TOPIC, allowed_networks=relay.parse_networks("149.154.160.0/20"), trust_forwarded=True
    )
    app, _ = make(config=config)

    assert run(post(app, PATH, body, headers)) == 201


def test_low_urgency_and_zero_ttl():
    headers, _ = relay.build_apns_request(
        relay.RelayConfig(topic=TOPIC), KEY_ID, b"x", "s", "d", 0, "low", 1000.0
    )
    assert headers["apns-priority"] == "5"
    assert headers["apns-expiration"] == "0"


def test_compact_media_policy_does_not_change_encrypted_payload():
    body = b"encrypted bytes"
    for enabled in (True, False):
        _, payload = relay.build_apns_request(
            relay.RelayConfig(topic=TOPIC, compact_media=enabled), KEY_ID, body, "s", "d", None, "high", 1000.0
        )
        message = json.loads(payload)
        assert base64.b64decode(message["wp"]) == body
        assert message["aps"]["mutable-content"] == 1
        if enabled:
            assert "shadow_compact_media" not in message
        else:
            assert message["shadow_compact_media"] == 0
