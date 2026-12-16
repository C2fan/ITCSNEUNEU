#!/usr/bin/env python3
# Kleine Helfer für die App-Store-Connect-API (läuft nur in GitHub Actions).
#   asc.py geraet      → stellt sicher, dass im Konto ein Gerät eingetragen ist (Xcode braucht das zum Signieren)
#   asc.py app <id>    → prüft, ob es in App Store Connect schon eine App mit dieser Bundle-ID gibt (Exit 0 = ja, 2 = nein)
import json, os, random, sys, time, urllib.request, urllib.error
import jwt  # pip install pyjwt cryptography

KID, ISS, KEY = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], open(os.environ["ASC_KEY_PATH"]).read()


def token():
    return jwt.encode({"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
                      KEY, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})


def api(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        print("App-Store-Connect-Fehler", e.code, e.read().decode()[:800]); sys.exit(1)


if sys.argv[1] == "geraet":
    d = api("GET", "/v1/devices?filter[platform]=IOS&filter[status]=ENABLED&limit=1")
    if d.get("data"):
        print("Gerät vorhanden:", d["data"][0]["attributes"].get("name"))
    else:   # Platzhalter (verbraucht 1 von 100 Geräteplätzen) – sonst kann Xcode ohne Mac nicht signieren
        udid = "00008110-" + "".join(random.choice("0123456789ABCDEF") for _ in range(16))
        api("POST", "/v1/devices", {"data": {"type": "devices", "attributes": {"name": "ITCS-Build (Platzhalter)", "platform": "IOS", "udid": udid}}})
        print("Platzhalter-Gerät eingetragen:", udid)
elif sys.argv[1] == "app":
    d = api("GET", "/v1/apps?filter[bundleId]=" + sys.argv[2] + "&limit=1")
    sys.exit(0 if d.get("data") else 2)
