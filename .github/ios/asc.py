#!/usr/bin/env python3
"""App Store Connect setup for the Hesabati iPhone build.

Subcommands (all read the API key from ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8):

  setup         Runs on Linux before the macOS build. Registers the bundle ID, finds the
                app record, keeps one Apple Distribution certificate and an App Store
                provisioning profile for it, and an internal TestFlight group. Writes
                team_id, profile_name, app_apple_id and p12_created to $GITHUB_OUTPUT.
  p12-password  Prints the password of the signing .p12. It is derived from the API key,
                so the .p12 kept in the repository's private draft release is useless
                without the key stored in the repository secrets.
  sign-project  Sets manual App Store signing on the Runner target of an Xcode project.

The certificate's private key never leaves the .p12; the .p12 is created here only when no
valid certificate exists, and the workflow stores it in the draft release.
"""

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
PROFILE_TYPE = "IOS_APP_STORE"
CERT_TYPE = "DISTRIBUTION"


class AscError(Exception):
    def __init__(self, status, method, path, body):
        self.status = status
        self.method = method
        self.path = path
        self.body = body
        details = []
        try:
            for err in json.loads(body).get("errors", []):
                details.append(err.get("detail") or err.get("title") or "")
        except (ValueError, AttributeError):
            details.append(body[:500])
        self.detail = " | ".join(d for d in details if d)
        super().__init__(f"{method} {path} -> HTTP {status}: {self.detail}")


class Asc:
    """Minimal App Store Connect API client with an ES256 JSON Web Token."""

    def __init__(self, key_id, issuer_id, private_key):
        self.key_id = key_id
        self.issuer_id = issuer_id
        self.private_key = private_key
        self._token = None
        self._expires = 0

    def token(self):
        now = int(time.time())
        if self._token is None or now > self._expires - 120:
            import jwt  # PyJWT, installed by the workflow

            self._expires = now + 15 * 60
            self._token = jwt.encode(
                {"iss": self.issuer_id, "iat": now, "exp": self._expires, "aud": "appstoreconnect-v1"},
                self.private_key,
                algorithm="ES256",
                headers={"kid": self.key_id, "typ": "JWT"},
            )
        return self._token

    def call(self, method, path, body=None, params=None):
        url = API + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        data = json.dumps(body).encode("utf-8") if body is not None else None
        request = urllib.request.Request(
            url,
            data=data,
            method=method,
            headers={"Authorization": "Bearer " + self.token(), "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
        except urllib.error.HTTPError as err:
            raise AscError(err.code, method, path, err.read().decode("utf-8", "replace")) from None
        return json.loads(raw) if raw else {}


def log(message):
    print(message, flush=True)


def fail(message_ar, message_en):
    print(f"::error::{message_ar}", flush=True)
    print(message_en, file=sys.stderr, flush=True)
    sys.exit(2)


def run(args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs)


def p12_password(private_key):
    return hashlib.sha256(private_key.strip().encode("utf-8")).hexdigest()[:32]


def normalize_serial(serial):
    return serial.strip().upper().lstrip("0") or "0"


# ---------------------------------------------------------------------------
# Bundle ID and app record
# ---------------------------------------------------------------------------


def ensure_bundle_id(asc, identifier, name):
    found = asc.call("GET", "/v1/bundleIds", params={"filter[identifier]": identifier, "limit": 200})
    for bundle in found.get("data", []):
        if bundle["attributes"]["identifier"] == identifier:
            log(f"Bundle ID {identifier} is registered.")
            return bundle
    created = asc.call(
        "POST",
        "/v1/bundleIds",
        {"data": {"type": "bundleIds", "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}}},
    )
    log(f"Registered bundle ID {identifier}.")
    return created["data"]


def find_app(asc, identifier):
    found = asc.call("GET", "/v1/apps", params={"filter[bundleId]": identifier, "limit": 200})
    for app in found.get("data", []):
        if app["attributes"]["bundleId"] == identifier:
            return app
    return None


# ---------------------------------------------------------------------------
# Distribution certificate (.p12)
# ---------------------------------------------------------------------------


def p12_serial(p12_path, password):
    """Serial number of the certificate in the .p12, or None if it cannot be opened."""
    if not os.path.isfile(p12_path):
        return None
    try:
        pem = run(["openssl", "pkcs12", "-in", p12_path, "-nokeys", "-clcerts", "-passin", "pass:" + password]).stdout
        out = run(["openssl", "x509", "-noout", "-serial"], input=pem).stdout
    except subprocess.CalledProcessError:
        log("The saved signing .p12 cannot be opened with the current API key; a new certificate will be created.")
        return None
    match = re.search(r"serial=([0-9A-Fa-f]+)", out)
    return normalize_serial(match.group(1)) if match else None


def valid_certificate(asc, serial):
    if serial is None:
        return None
    found = asc.call("GET", "/v1/certificates", params={"filter[certificateType]": CERT_TYPE, "limit": 200})
    now = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(time.time() + 7 * 86400))
    for cert in found.get("data", []):
        attrs = cert["attributes"]
        if normalize_serial(attrs.get("serialNumber", "")) == serial and attrs.get("expirationDate", "") > now:
            return cert
    log("The saved signing certificate is revoked, expired or expires within a week; a new one will be created.")
    return None


def create_certificate(asc, p12_path, password):
    with tempfile.TemporaryDirectory() as tmp:
        key = os.path.join(tmp, "key.pem")
        csr = os.path.join(tmp, "request.csr")
        der = os.path.join(tmp, "cert.cer")
        pem = os.path.join(tmp, "cert.pem")
        run(["openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", key,
             "-subj", "/CN=Hesabati Distribution/O=Hesabati/C=EG", "-out", csr])
        with open(csr, encoding="ascii") as f:
            csr_text = f.read()
        try:
            created = asc.call(
                "POST",
                "/v1/certificates",
                {"data": {"type": "certificates", "attributes": {"certificateType": CERT_TYPE, "csrContent": csr_text}}},
            )
        except AscError as err:
            fail(
                "تعذر إنشاء شهادة توزيع Apple: " + err.detail + ". إذا كان الحد الأقصى للشهادات ممتلئاً فألغِ شهادة "
                "توزيع قديمة من Certificates, Identifiers & Profiles ثم أعد التشغيل.",
                str(err),
            )
        cert = created["data"]
        with open(der, "wb") as f:
            f.write(base64.b64decode(cert["attributes"]["certificateContent"]))
        run(["openssl", "x509", "-inform", "DER", "-in", der, "-out", pem])
        # 3DES/SHA-1 so that the macOS keychain can import the .p12
        run(["openssl", "pkcs12", "-export", "-inkey", key, "-in", pem, "-name", "Hesabati Distribution",
             "-out", p12_path, "-passout", "pass:" + password,
             "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha1"])
    log(f"Created Apple Distribution certificate {cert['id']} (serial {cert['attributes'].get('serialNumber')}).")
    return cert


# ---------------------------------------------------------------------------
# Provisioning profile
# ---------------------------------------------------------------------------


def ensure_profile(asc, name, bundle_res_id, cert_id):
    found = asc.call(
        "GET",
        "/v1/profiles",
        params={"filter[name]": name, "include": "bundleId,certificates", "limit": 200, "limit[certificates]": 50},
    )
    for profile in found.get("data", []):
        attrs = profile["attributes"]
        if attrs.get("name") != name:
            continue
        rel = profile.get("relationships", {})
        certs = [c["id"] for c in (rel.get("certificates", {}).get("data") or [])]
        bundle = (rel.get("bundleId", {}).get("data") or {}).get("id")
        if (attrs.get("profileState") == "ACTIVE" and attrs.get("profileType") == PROFILE_TYPE
                and cert_id in certs and bundle == bundle_res_id and attrs.get("profileContent")):
            log(f"Provisioning profile '{name}' is valid.")
            return profile
        log(f"Replacing provisioning profile '{name}' ({attrs.get('profileState')}).")
        asc.call("DELETE", f"/v1/profiles/{profile['id']}")
    created = asc.call(
        "POST",
        "/v1/profiles",
        {
            "data": {
                "type": "profiles",
                "attributes": {"name": name, "profileType": PROFILE_TYPE},
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": bundle_res_id}},
                    "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
                },
            }
        },
    )
    log(f"Created provisioning profile '{name}'.")
    return created["data"]


# ---------------------------------------------------------------------------
# TestFlight internal testing (best effort)
# ---------------------------------------------------------------------------


def ensure_internal_testing(asc, app_id, group_name):
    groups = asc.call("GET", f"/v1/apps/{app_id}/betaGroups", params={"limit": 200}).get("data", [])
    group = next((g for g in groups if g["attributes"].get("isInternalGroup")), None)
    if group is None:
        body = {
            "data": {
                "type": "betaGroups",
                "attributes": {"name": group_name, "isInternalGroup": True, "hasAccessToAllBuilds": True},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
            }
        }
        group = asc.call("POST", "/v1/betaGroups", body)["data"]
        log(f"Created internal TestFlight group '{group_name}' that receives every build.")
    users = asc.call("GET", "/v1/users", params={"limit": 200}).get("data", [])
    holder = next((u for u in users if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])), None)
    if holder is None:
        log("::warning::Could not find the account holder to add as a TestFlight tester.")
        return
    email = holder["attributes"].get("username") or holder["attributes"].get("email")
    testers = asc.call("GET", f"/v1/betaGroups/{group['id']}/betaTesters", params={"limit": 200}).get("data", [])
    if any((t["attributes"].get("email") or "").lower() == (email or "").lower() for t in testers):
        log("The account holder is already a tester in the internal group.")
        return
    asc.call(
        "POST",
        "/v1/betaTesters",
        {
            "data": {
                "type": "betaTesters",
                "attributes": {
                    "email": email,
                    "firstName": holder["attributes"].get("firstName") or "",
                    "lastName": holder["attributes"].get("lastName") or "",
                },
                "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group["id"]}]}},
            }
        },
    )
    log("Added the account holder to the internal TestFlight group.")


# ---------------------------------------------------------------------------
# Xcode project signing
# ---------------------------------------------------------------------------

_SIGNING_KEYS = re.compile(
    r'^\s*("?CODE_SIGN_STYLE"?|"?DEVELOPMENT_TEAM"?|"?CODE_SIGN_IDENTITY(\[sdk=[^\]]*\])?"?'
    r'|"?PROVISIONING_PROFILE_SPECIFIER"?|"?PROVISIONING_PROFILE"?)\s*=.*;\s*$'
)


def sign_project(pbxproj, bundle_id, team_id, profile_name):
    with open(pbxproj, encoding="utf-8") as f:
        text = f.read()
    marker = f"PRODUCT_BUNDLE_IDENTIFIER = {bundle_id};"
    out, pos, changed = [], 0, 0
    while True:
        start = text.find("buildSettings = {\n", pos)
        if start < 0:
            out.append(text[pos:])
            break
        body_start = start + len("buildSettings = {\n")
        end = text.find("\n\t\t\t};", body_start)
        if end < 0:
            raise SystemExit("Unexpected project.pbxproj layout")
        body = text[body_start:end]
        lines = body.split("\n")
        if any(line.strip() == marker for line in lines):
            kept = [line for line in lines if not _SIGNING_KEYS.match(line)]
            added = [
                "\t\t\t\tCODE_SIGN_STYLE = Manual;",
                f"\t\t\t\tDEVELOPMENT_TEAM = {team_id};",
                '\t\t\t\tCODE_SIGN_IDENTITY = "Apple Distribution";',
                '\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";',
                f'\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{profile_name}";',
            ]
            body = "\n".join(added + kept)
            changed += 1
        out.append(text[pos:body_start])
        out.append(body)
        pos = end
    if changed == 0:
        raise SystemExit(f"No build configuration with {marker} found in {pbxproj}")
    with open(pbxproj, "w", encoding="utf-8") as f:
        f.write("".join(out))
    log(f"Manual App Store signing set on {changed} Runner build configurations.")


# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------


def key_from_env():
    key_id = os.environ.get("ASC_KEY_ID", "").strip()
    issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
    p8 = os.environ.get("ASC_KEY_P8", "").strip()
    if not (key_id and issuer and p8):
        raise SystemExit("ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 must be set")
    if "BEGIN PRIVATE KEY" not in p8:
        fail(
            "السر ASC_KEY_P8 يجب أن يحوي محتوى ملف ‎.p8 كاملاً، بما فيه سطرا BEGIN PRIVATE KEY وEND PRIVATE KEY.",
            "ASC_KEY_P8 must hold the whole .p8 file, including the BEGIN/END PRIVATE KEY lines.",
        )
    return key_id, issuer, p8


def write_outputs(values):
    path = os.environ.get("GITHUB_OUTPUT")
    lines = "".join(f"{k}={v}\n" for k, v in values.items())
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.write(lines)
    else:
        print(lines, end="")


def cmd_setup(args):
    key_id, issuer, p8 = key_from_env()
    asc = Asc(key_id, issuer, p8)
    try:
        bundle = ensure_bundle_id(asc, args.bundle_id, args.bundle_name)
    except AscError as err:
        if err.status in (401, 403):
            fail(
                "رفضت Apple مفتاح الـ API: " + err.detail + ". تأكد من الأسرار الثلاثة، وأن صلاحية المفتاح Admin.",
                str(err),
            )
        raise
    team_id = bundle["attributes"].get("seedId", "")
    app = find_app(asc, args.bundle_id)
    if app is None:
        fail(
            f"لا يوجد سجل للتطبيق في App Store Connect بالمعرّف {args.bundle_id}. أنشئه من Apps ثم + ثم New App "
            "واختر هذا المعرّف، ثم أعد التشغيل.",
            f"No App Store Connect app record uses {args.bundle_id}; create it under Apps > + > New App.",
        )
    log(f"App record: {app['attributes'].get('name')} (Apple ID {app['id']}), team {team_id}.")

    password = p12_password(p8)
    cert = valid_certificate(asc, p12_serial(args.p12, password))
    p12_created = False
    if cert is None:
        if os.path.exists(args.p12):
            os.remove(args.p12)
        cert = create_certificate(asc, args.p12, password)
        p12_created = True
    else:
        log(f"Using the saved Apple Distribution certificate {cert['id']}.")

    profile = ensure_profile(asc, args.profile_name, bundle["id"], cert["id"])
    with open(args.profile_out, "wb") as f:
        f.write(base64.b64decode(profile["attributes"]["profileContent"]))

    try:
        ensure_internal_testing(asc, app["id"], args.group_name)
    except AscError as err:
        log(f"::warning::Could not prepare TestFlight internal testing automatically: {err.detail}")

    write_outputs({
        "team_id": team_id,
        "profile_name": args.profile_name,
        "app_apple_id": app["id"],
        "p12_created": "true" if p12_created else "false",
    })


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    setup = sub.add_parser("setup")
    setup.add_argument("--bundle-id", required=True)
    setup.add_argument("--bundle-name", default="Hesabati")
    setup.add_argument("--profile-name", default="Hesabati App Store")
    setup.add_argument("--group-name", default="حساباتي")
    setup.add_argument("--p12", required=True, help="path of the signing .p12 (read if present, written if created)")
    setup.add_argument("--profile-out", required=True)

    sub.add_parser("p12-password")

    sign = sub.add_parser("sign-project")
    sign.add_argument("--pbxproj", required=True)
    sign.add_argument("--bundle-id", required=True)
    sign.add_argument("--team-id", required=True)
    sign.add_argument("--profile-name", required=True)

    args = parser.parse_args(argv)
    if args.command == "setup":
        cmd_setup(args)
    elif args.command == "p12-password":
        print(p12_password(os.environ.get("ASC_KEY_P8", "")))
    elif args.command == "sign-project":
        sign_project(args.pbxproj, args.bundle_id, args.team_id, args.profile_name)


if __name__ == "__main__":
    main()
