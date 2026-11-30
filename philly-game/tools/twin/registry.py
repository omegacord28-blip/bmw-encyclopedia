"""The source registry: what data the twin can use, its licence, and whether this machine can reach it."""
import json
import os
import socket
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))


def load():
    return json.load(open(os.path.join(HERE, "sources.json")))["sources"]


def probe(host, timeout=12):
    """'ok' | 'blocked' (a proxy / firewall refused the host) | 'down' | 'error: ...'."""
    try:
        req = urllib.request.Request("https://%s/" % host, method="HEAD", headers={"User-Agent": "philly-twin/1.0"})
        with urllib.request.urlopen(req, timeout=timeout):
            return "ok"
    except urllib.error.HTTPError as e:
        if e.code in (401, 403, 407) and "proxy" in str(getattr(e, "reason", "")).lower() + str(e.headers).lower():
            return "blocked"
        return "ok"                 # the host answered (404 / 405 on / is normal)
    except (urllib.error.URLError, socket.timeout, OSError) as e:
        text = str(e).lower()
        if "403" in text or "forbidden" in text or "tunnel" in text:
            return "blocked"
        return "down (%s)" % str(e)[:60]


def check_all(sources=None):
    """{host: status} for every host the sources need."""
    out = {}
    for s in sources or load():
        for h in s.get("hosts", []):
            if h not in out:
                out[h] = probe(h)
    return out
