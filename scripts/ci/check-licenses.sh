#!/usr/bin/env bash
# Fails if any shipped (production) dependency is under a copyleft license
# that would force us to publish our source. Dual licenses with a permissive
# option, such as "(BSD-3-Clause OR GPL-2.0)", are allowed.
set -euo pipefail
pnpm licenses list --prod --json | python3 -c '
import json, re, sys
data = json.load(sys.stdin)
blocked = re.compile(r"\b(A?GPL|SSPL|EUPL)", re.I)
bad = []
for lic, pkgs in data.items():
    options = [o.strip(" ()") for o in re.split(r"\bOR\b", lic)]
    if all(blocked.search(o) for o in options):
        bad += [f"{p[\"name\"]} ({lic})" for p in pkgs]
if bad:
    print("Copyleft licenses found:\n  " + "\n  ".join(bad)); sys.exit(1)
print(f"License check passed ({len(data)} license types).")
'
