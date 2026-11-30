"""Resumable, size-verified downloads (standard library only)."""
import os
import re
import urllib.request

UA = {"User-Agent": "philly-twin/1.0 (offline map converter)"}


def remote_size(url, timeout=60):
    req = urllib.request.Request(url, method="HEAD", headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        n = r.headers.get("Content-Length")
        return int(n) if n else None


def download(url, path, size=None, timeout=120, chunk=1 << 20, log=print):
    """Downloads `url` to `path`, resuming a partial file with an HTTP Range request; verifies the size
    when it is known.  Returns the file size."""
    if size is None:
        try:
            size = remote_size(url)
        except Exception:                           # noqa: BLE001 - size is only a check
            size = None
    have = os.path.getsize(path) if os.path.exists(path) else 0
    if size is not None and have == size:
        return have
    headers = dict(UA)
    if have and size is not None and have < size:
        headers["Range"] = "bytes=%d-" % have
    else:
        have = 0
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=timeout) as r, \
            open(path, "ab" if have else "wb") as f:
        total = have
        while True:
            buf = r.read(chunk)
            if not buf:
                break
            f.write(buf)
            total += len(buf)
    got = os.path.getsize(path)
    if size is not None and got != size:
        raise IOError("%s: %d bytes, expected %d" % (path, got, size))
    log("  %s: %.1f MB" % (os.path.basename(path), got / 1e6))
    return got


def s3_listing(bucket_url, prefix):
    """{key: size} for an S3 bucket prefix (public bucket, ListObjects v1 pages)."""
    out, marker = {}, ""
    while True:
        xml = urllib.request.urlopen(urllib.request.Request(
            "%s?prefix=%s&max-keys=1000&marker=%s" % (bucket_url, prefix, marker), headers=UA), timeout=60).read().decode()
        for key, size in re.findall(r"<Key>([^<]+)</Key>.*?<Size>(\d+)</Size>", xml):
            out[key] = int(size)
            marker = key
        if "<IsTruncated>true" not in xml:
            return out
