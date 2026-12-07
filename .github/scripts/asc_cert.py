#!/usr/bin/env python3
"""Create or revoke a temporary Apple Distribution certificate through the App Store Connect API.

Used by .github/workflows/testflight.yml so each CI run signs with a certificate whose private key
lives only on that throwaway machine, and revokes it afterwards (apps already uploaded stay valid).

  asc_cert.py create <csr.pem> <out.cer> <out_id.txt>
  asc_cert.py revoke <id>

Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH from the environment. Never prints key material.
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt  # PyJWT

API = "https://api.appstoreconnect.apple.com/v1"


def token() -> str:
    with open(os.environ["ASC_KEY_PATH"], "rb") as fh:
        key = fh.read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method: str, path: str, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token())
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        detail = err.read().decode(errors="replace")
        sys.exit(f"App Store Connect API {method} {path} failed: HTTP {err.code}: {detail}")


def create(csr_path: str, cer_out: str, id_out: str) -> None:
    pem = open(csr_path).read()
    body_b64 = "".join(line for line in pem.splitlines() if "-----" not in line)
    res = call("POST", "/certificates", {
        "data": {"type": "certificates",
                 "attributes": {"certificateType": "DISTRIBUTION", "csrContent": body_b64}}
    })
    data = res["data"]
    with open(cer_out, "wb") as fh:
        fh.write(base64.b64decode(data["attributes"]["certificateContent"]))
    with open(id_out, "w") as fh:
        fh.write(data["id"])
    print("Temporary distribution certificate created.")


def revoke(cert_id: str) -> None:
    call("DELETE", f"/certificates/{cert_id}")
    print("Temporary distribution certificate revoked.")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "create" and len(sys.argv) == 5:
        create(*sys.argv[2:])
    elif len(sys.argv) == 3 and sys.argv[1] == "revoke":
        revoke(sys.argv[2])
    else:
        sys.exit(__doc__)
