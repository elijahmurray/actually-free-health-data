#!/usr/bin/env python3
"""Tiny App Store Connect API client.

  ASC_KEY_ID=... ASC_ISSUER_ID=... uv run --with pyjwt --with cryptography scripts/asc.py GET /v1/apps
  ... scripts/asc.py POST /v1/inAppPurchases '{"data": ...}'
  ... scripts/asc.py UPLOAD <path> (used by the screenshot uploader)

The key is read from ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8 (or ASC_KEY_PATH).
"""
import json, os, sys, time, urllib.request, urllib.error
from pathlib import Path
import jwt

KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
KEY_PATH = os.environ.get("ASC_KEY_PATH", str(Path.home() / f".appstoreconnect/private_keys/AuthKey_{KEY_ID}.p8"))


def token():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      Path(KEY_PATH).read_text(), algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def call(method, path, body=None):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token())
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"raw": raw.decode(errors="replace")}


if __name__ == "__main__":
    method, path = sys.argv[1], sys.argv[2]
    body = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    status, out = call(method, path, body)
    print(status)
    print(json.dumps(out, indent=1))
    sys.exit(0 if status < 400 else 1)
