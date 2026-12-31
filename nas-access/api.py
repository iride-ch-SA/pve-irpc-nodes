#!/usr/bin/env python3
# api.py — helper of "nas-access api": reads the API definitions of the NAS and the answers of
# synowebapi. It opens no connection: nas-access passes it files and standard input.
"""Usage: api.py catalog|groups|list|describe|check|answer ... (see nas-access)."""
import json
import re
import sys

# Names of methods that only read, by the naming convention of DSM. Everything else is a write.
READ = re.compile(r"^(get|list|info|load|status|query|enum|count)", re.I)
# Synology DSM Login Web API Guide, common error codes.
ERRORS = {
    100: "unknown error", 101: "missing api, method or version", 102: "the API does not exist",
    103: "the method does not exist", 104: "this version does not have the method",
    105: "not permitted", 114: "missing parameters", 117: "internal error", 120: "invalid parameter",
}


def stop(text, code=1):
    print(f"nas-access: {text}", file=sys.stderr)
    sys.exit(code)


def first_json(text):
    """First JSON object that starts a line: synowebapi may print other lines before it."""
    for m in re.finditer(r"^\s*\{", text, re.M):
        try:
            return json.JSONDecoder().raw_decode(text[m.end() - 1:])[0]
        except ValueError:
            continue
    return None


def catalog():
    """Definition files, each after a line "@@ <path>", and the answer of SYNO.API.Info after
    "@@ info" -> {api: {min, max, methods: {version: [names]}}}."""
    apis = {}
    for part in re.split(r"^@@ ", sys.stdin.read(), flags=re.M)[1:]:
        name, _, body = part.partition("\n")
        try:
            data = first_json(body) if name == "info" else json.loads(body)
        except ValueError:
            continue
        if name == "info":
            data = (data or {}).get("data")
        if not isinstance(data, dict):
            continue
        for api, d in data.items():
            if not isinstance(d, dict) or not api.startswith("SYNO."):
                continue
            a = apis.setdefault(api, {"min": d.get("minVersion", 1), "max": d.get("maxVersion", 1), "methods": {}})
            methods = d.get("methods")
            for version, entries in (methods.items() if isinstance(methods, dict) else ()):
                names = a["methods"].setdefault(str(version), [])
                for e in entries:
                    names += [n for n in (e if isinstance(e, dict) else [e]) if n not in names]
    if not apis:
        stop("no API definition found on the NAS")
    json.dump(apis, sys.stdout)


def split(api):
    """(reading, writing) method names of an API, over all versions."""
    names = list(dict.fromkeys(n for v in api["methods"].values() for n in v))
    return [n for n in names if READ.match(n)], [n for n in names if not READ.match(n)]


def groups(apis):
    count = {}
    for name in apis:
        parts = name.split(".")
        g = ".".join(parts[:3] if parts[1] == "Core" else parts[:2])
        count[g] = count.get(g, 0) + 1
    print(f"{len(apis)} APIs. Names and number of APIs; details: nas-access api list <words>")
    for g in sorted(count):
        print(f"  {g} {count[g]}")


def listing(apis, words):
    found = [n for n in sorted(apis) if all(
        w.lower() in (n + " " + " ".join(sum(apis[n]["methods"].values(), []))).lower() for w in words)]
    if not found:
        stop("no API matches: " + " ".join(words))
    for n in found:
        read, write = split(apis[n])
        print(n)
        if read:
            print("  read:  " + " ".join(read))
        if write:
            print("  write: " + " ".join(write))
        if not read and not write:
            print("  methods not described on the NAS")


def known(apis, name):
    if name not in apis:
        same = [n for n in apis if n.lower() == name.lower()]
        near = same or [n for n in sorted(apis) if name.lower().split(".")[-1] in n.lower()][:8]
        stop(f"{name} is not on this NAS" + (": " + ", ".join(near) if near else ""), 2)
    return apis[name]


def describe(apis, name):
    a = known(apis, name)
    print(f"{name}, versions {a['min']}-{a['max']}")
    for v in sorted(a["methods"], key=lambda x: (len(x), x)):
        names = a["methods"][v]
        print(f"  version {v}")
        for kind, sel in (("read", [n for n in names if READ.match(n)]),
                          ("write", [n for n in names if not READ.match(n)])):
            for n in sel:
                print(f"    nas-access api {kind} {name} {n} version={v}")
    if not a["methods"]:
        print("  methods not described on the NAS")
    sub = [n for n in sorted(apis) if n.startswith(name + ".")]
    if sub:
        print("Related: " + " ".join(sub))
    print("Parameters are not described by DSM: read the current values first, they usually have the same names.")


def check(apis, kind, name, method, version):
    """Checks a call against the catalog and prints the version to use."""
    a = known(apis, name)
    if kind == "read" and not READ.match(method):
        stop(f"{method} is not a reading method: with the operator's confirmation, nas-access api write", 2)
    if kind == "write" and READ.match(method):
        stop(f"{method} is a reading method: nas-access api read", 2)
    if not a["methods"]:
        print(version or a["max"])
        return
    having = [v for v, names in a["methods"].items() if method in names]
    if not having:
        stop(f"{name} has no method {method}: nas-access api describe {name}", 2)
    if version and version not in having:
        stop(f"{name} {method}: versions {', '.join(having)}", 2)
    print(version or max(having, key=lambda v: (len(v), v)))


def answer():
    data = first_json(sys.stdin.read())
    if not isinstance(data, dict):
        stop("synowebapi gave no JSON answer")
    print(json.dumps(data, indent=1, ensure_ascii=False))
    if data.get("success") is not True:
        error = data.get("error")
        code = error.get("code") if isinstance(error, dict) else None
        stop(f"the API answered with error {code}: {ERRORS.get(code, 'meaning specific to this API')}")


def main(args):
    cmd = args[0]
    if cmd == "catalog":
        return catalog()
    if cmd == "answer":
        return answer()
    with open(args[1], encoding="utf-8") as f:
        apis = json.load(f)
    if cmd == "groups":
        return groups(apis)
    if cmd == "list":
        return listing(apis, args[2:])
    if cmd == "describe":
        return describe(apis, args[2])
    return check(apis, *args[2:6])


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
        sys.stdout.flush()
    except BrokenPipeError:
        sys.stderr.close()
        sys.exit(0)
