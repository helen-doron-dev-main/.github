#!/usr/bin/env python3
"""Rewrite a JSON OpenAPI spec so ZAP can import every operation.

Usage: zap-normalize-openapi.py <spec.json> <out.json> <target-url>

ZAP's OpenAPI import fails or drops operations on relative `servers` URLs,
path- or operation-level `servers`, and parameters without a `schema`, and it
joins a server path onto the target incorrectly. This folds the first server's
path into every path key, points the spec at the origin of <target-url>, and
gives schema-less parameters a schema. Swagger 2.0 specs only get host and
schemes rewritten.
"""
import json
import sys
from urllib.parse import urlparse

HTTP_METHODS = {"get", "put", "post", "delete", "options", "head", "patch", "trace"}


def add_missing_schema(params):
    for p in params or []:
        if isinstance(p, dict) and not ({"schema", "content", "$ref"} & p.keys()):
            p["schema"] = {"type": p.pop("type", "string")}


def main(src, dst, target):
    t = urlparse(target)
    if t.scheme not in ("http", "https") or not t.netloc:
        sys.exit(f"target must be an http(s) URL, got {target!r}")
    origin = f"{t.scheme}://{t.netloc}"
    try:
        with open(src) as f:
            spec = json.load(f)
    except ValueError as e:
        sys.exit(f"{src} is not a JSON OpenAPI spec: {e}")

    if str(spec.get("swagger", "")).startswith("2"):
        spec["host"] = t.netloc
        spec["schemes"] = [t.scheme]
        count = len(spec.get("paths", {}))
    else:
        servers = spec.get("servers") or [{"url": ""}]
        prefix = urlparse(servers[0].get("url", "")).path.rstrip("/")
        paths = {}
        for path, item in spec.get("paths", {}).items():
            item.pop("servers", None)
            add_missing_schema(item.get("parameters"))
            for method, op in item.items():
                if method in HTTP_METHODS and isinstance(op, dict):
                    op.pop("servers", None)
                    add_missing_schema(op.get("parameters"))
            paths[prefix + path] = item
        spec["paths"] = paths
        spec["servers"] = [{"url": origin}]
        count = len(paths)

    with open(dst, "w") as f:
        json.dump(spec, f)
    print(f"{src}: {count} paths, server {origin}")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
