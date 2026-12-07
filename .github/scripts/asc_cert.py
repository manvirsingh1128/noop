#!/usr/bin/env python3
"""Create or revoke a temporary Apple Distribution certificate through the App Store Connect API.

Used by .github/workflows/testflight.yml so each CI run signs with a certificate whose private key
lives only on that throwaway machine, and revokes it afterwards (apps already uploaded stay valid).

  asc_cert.py create <csr.pem> <out.cer> <out_id.txt>
  asc_cert.py revoke <id>
  asc_cert.py profiles <cert_id> <out_dir> <label> <bundle_id>[:healthkit] ...
      registers missing bundle IDs, enables HealthKit where asked, creates one App Store profile
      per bundle ID (<out_dir>/<bundle_id>.mobileprovision) and lists them in <out_dir>/profiles.json
  asc_cert.py delete-profiles <profiles.json>
  asc_cert.py entitlements <profile.plist> <wanted.entitlements> <out.entitlements>
      keeps only the wanted entitlements the profile grants, plus the profile's identity keys

Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH from the environment. Never prints key material.
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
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


def call(method: str, path: str, body=None, ok_codes=()):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token())
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        if err.code in ok_codes:
            return None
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


def bundle_id(identifier: str) -> str:
    q = urllib.parse.urlencode({"filter[identifier]": identifier, "limit": "200"})
    for item in call("GET", f"/bundleIds?{q}")["data"]:
        if item["attributes"]["identifier"] == identifier:
            return item["id"]
    res = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
        "identifier": identifier, "name": "NOOP " + identifier.replace(".", " "), "platform": "IOS"}}})
    print(f"Registered bundle ID {identifier}")
    return res["data"]["id"]


def enable(bid: str, capability: str) -> None:
    call("POST", "/bundleIdCapabilities", {"data": {
        "type": "bundleIdCapabilities", "attributes": {"capabilityType": capability},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}}, ok_codes=(409,))


def profiles(cert_id: str, out_dir: str, label: str, *specs: str) -> None:
    made = []
    for spec in specs:
        identifier, _, caps = spec.partition(":")
        bid = bundle_id(identifier)
        if "healthkit" in caps.split(","):
            enable(bid, "HEALTHKIT")
        name = f"NOOP CI {identifier} {label}"
        res = call("POST", "/profiles", {"data": {"type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}},
                              "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}})
        data = res["data"]
        with open(os.path.join(out_dir, identifier + ".mobileprovision"), "wb") as fh:
            fh.write(base64.b64decode(data["attributes"]["profileContent"]))
        made.append({"bundle_id": identifier, "id": data["id"], "name": name, "uuid": data["attributes"]["uuid"]})
        print(f"Created App Store profile for {identifier}")
    with open(os.path.join(out_dir, "profiles.json"), "w") as fh:
        json.dump(made, fh)


def delete_profiles(path: str) -> None:
    for item in json.load(open(path)):
        call("DELETE", f"/profiles/{item['id']}", ok_codes=(404, 409))
    print("Temporary profiles deleted.")


IDENTITY_KEYS = ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow",
                 "beta-reports-active")


def entitlements(profile_plist: str, wanted_path: str, out_path: str) -> None:
    import plistlib
    granted = plistlib.load(open(profile_plist, "rb"))["Entitlements"]
    wanted = plistlib.load(open(wanted_path, "rb"))
    out = {k: granted[k] for k in IDENTITY_KEYS if k in granted}
    for key, value in wanted.items():
        if key in granted and isinstance(value, list) and value and isinstance(granted[key], list) \
                and "*" not in granted[key]:
            kept = [v for v in value if v in granted[key]]
            if kept:
                out[key] = kept
            else:
                print(f"  dropping {key}: values not granted by the profile")
        elif key in granted:
            out[key] = value
        else:
            print(f"  dropping {key}: not granted by the profile")
    plistlib.dump(out, open(out_path, "wb"))


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "create" and len(sys.argv) == 5:
        create(*sys.argv[2:])
    elif len(sys.argv) == 3 and sys.argv[1] == "revoke":
        revoke(sys.argv[2])
    elif len(sys.argv) >= 6 and sys.argv[1] == "profiles":
        profiles(*sys.argv[2:])
    elif len(sys.argv) == 3 and sys.argv[1] == "delete-profiles":
        delete_profiles(sys.argv[2])
    elif len(sys.argv) == 5 and sys.argv[1] == "entitlements":
        entitlements(*sys.argv[2:])
    else:
        sys.exit(__doc__)
