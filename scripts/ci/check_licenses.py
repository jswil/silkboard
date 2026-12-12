"""Fail if any shipped dependency is only available under a copyleft license.

Dual licenses with a permissive option, such as "(BSD-3-Clause OR GPL-2.0)",
are allowed. Reads `pnpm licenses list --prod --json` from stdin.
"""
import json
import re
import sys

BLOCKED = re.compile(r"\b(A?GPL|SSPL|EUPL)", re.I)

data = json.load(sys.stdin)
bad = []
for lic, pkgs in data.items():
    options = [o.strip(" ()") for o in re.split(r"\bOR\b", lic)]
    if all(BLOCKED.search(o) for o in options):
        bad += ["{} ({})".format(p["name"], lic) for p in pkgs]

if bad:
    print("Copyleft licenses found:\n  " + "\n  ".join(bad))
    sys.exit(1)
print("License check passed ({} license types).".format(len(data)))
