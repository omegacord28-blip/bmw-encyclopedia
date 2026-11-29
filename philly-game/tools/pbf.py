#!/usr/bin/env python3
"""Minimal OpenStreetMap PBF reader (Python 3 standard library only).

    python tools/pbf.py area.osm.pbf            # header + element counts

Used by merge_osm.py. Reads the .osm.pbf container (zlib blocks), the string
tables, nodes, dense nodes, ways and relations, and yields plain dicts:

    {"type": "node", "id", "lat", "lon", "tags"}
    {"type": "way", "id", "refs": [node ids], "tags"}
    {"type": "relation", "id", "members": [(type, ref, role)], "tags"}

Data (c) OpenStreetMap contributors, ODbL.
"""
import struct
import sys
import zlib


def _varint(buf, pos):
    result = shift = 0
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if b < 0x80:
            return result, pos
        shift += 7


def _zigzag(n):
    return (n >> 1) ^ -(n & 1)


def _fields(buf):
    """Protobuf message -> {field number: [values]} (varint ints, bytes for length-delimited)."""
    out = {}
    pos, end = 0, len(buf)
    while pos < end:
        key, pos = _varint(buf, pos)
        field, wire = key >> 3, key & 7
        if wire == 0:
            val, pos = _varint(buf, pos)
        elif wire == 2:
            n, pos = _varint(buf, pos)
            val = buf[pos:pos + n]
            pos += n
        elif wire == 1:
            val = buf[pos:pos + 8]
            pos += 8
        elif wire == 5:
            val = buf[pos:pos + 4]
            pos += 4
        else:
            raise ValueError("unsupported protobuf wire type %d" % wire)
        out.setdefault(field, []).append(val)
    return out


def _packed(buf):
    vals, pos, end = [], 0, len(buf)
    while pos < end:
        v, pos = _varint(buf, pos)
        vals.append(v)
    return vals


def _packed_delta(buf):
    vals, acc = [], 0
    for v in _packed(buf):
        acc += _zigzag(v)
        vals.append(acc)
    return vals


def _packed_field(fields, num):
    """A repeated scalar field that may arrive packed (one blob) or unpacked."""
    vals = fields.get(num, [])
    if len(vals) == 1 and isinstance(vals[0], (bytes, bytearray, memoryview)):
        return _packed(vals[0])
    return list(vals)


def blobs(path):
    """Yield (type, raw bytes) for every fileblock of the file."""
    with open(path, "rb") as f:
        while True:
            head = f.read(4)
            if not head:
                return
            (n,) = struct.unpack(">I", head)
            header = _fields(f.read(n))
            kind = header[1][0].decode()
            blob = _fields(f.read(header[3][0]))
            if 1 in blob:
                data = bytes(blob[1][0])
            elif 3 in blob:
                data = zlib.decompress(blob[3][0])
            else:
                raise ValueError("unsupported blob compression (only raw and zlib)")
            yield kind, data


def header_bbox(path):
    """(south, west, north, east) from the file header, or None."""
    for kind, data in blobs(path):
        if kind == "OSMHeader":
            box = _fields(data).get(1)
            if box:
                b = _fields(box[0])
                g = lambda i: _zigzag(b[i][0]) * 1e-9
                return g(4), g(1), g(3), g(2)   # bottom, left, top, right
            return None
    return None


def _tags(strings, keys, vals):
    return {strings[k]: strings[v] for k, v in zip(keys, vals)}


def elements(path):
    for kind, data in blobs(path):
        if kind != "OSMData":
            continue
        block = _fields(data)
        strings = [bytes(s).decode("utf-8", "replace") for s in _fields(block[1][0]).get(1, [])] if 1 in block else [""]
        gran = block.get(17, [100])[0]
        lat_off = _zigzag(block[19][0]) if 19 in block else 0
        lon_off = _zigzag(block[20][0]) if 20 in block else 0
        for group_raw in block.get(2, []):
            group = _fields(group_raw)
            for raw in group.get(2, []):                       # dense nodes
                d = _fields(raw)
                ids = _packed_delta(d.get(1, [b""])[0])
                lats = _packed_delta(d.get(8, [b""])[0])
                lons = _packed_delta(d.get(9, [b""])[0])
                kv = _packed(d[10][0]) if 10 in d else []
                ki = 0
                for i, nid in enumerate(ids):
                    tags = {}
                    while ki < len(kv) and kv[ki] != 0:
                        tags[strings[kv[ki]]] = strings[kv[ki + 1]]
                        ki += 2
                    ki += 1
                    yield {"type": "node", "id": nid, "tags": tags,
                           "lat": 1e-9 * (lat_off + gran * lats[i]),
                           "lon": 1e-9 * (lon_off + gran * lons[i])}
            for raw in group.get(1, []):                       # plain nodes
                n = _fields(raw)
                yield {"type": "node", "id": _zigzag(n[1][0]),
                       "tags": _tags(strings, _packed_field(n, 2), _packed_field(n, 3)),
                       "lat": 1e-9 * (lat_off + gran * _zigzag(n[8][0])),
                       "lon": 1e-9 * (lon_off + gran * _zigzag(n[9][0]))}
            for raw in group.get(3, []):                       # ways
                w = _fields(raw)
                refs = _packed_delta(w[8][0]) if 8 in w else []
                yield {"type": "way", "id": w[1][0], "refs": refs,
                       "tags": _tags(strings, _packed_field(w, 2), _packed_field(w, 3))}
            for raw in group.get(4, []):                       # relations
                r = _fields(raw)
                roles = _packed_field(r, 8)
                mems = _packed_delta(r[9][0]) if 9 in r else []
                types = _packed_field(r, 10)
                yield {"type": "relation", "id": r[1][0],
                       "tags": _tags(strings, _packed_field(r, 2), _packed_field(r, 3)),
                       "members": [(("node", "way", "relation")[t], m, strings[ro])
                                   for t, m, ro in zip(types, mems, roles)]}


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    path = sys.argv[1]
    print("bbox (s,w,n,e):", header_bbox(path))
    counts = {"node": 0, "way": 0, "relation": 0}
    tagged = 0
    for el in elements(path):
        counts[el["type"]] += 1
        tagged += 1 if el["tags"] else 0
    print(counts, "tagged:", tagged)


if __name__ == "__main__":
    main()
