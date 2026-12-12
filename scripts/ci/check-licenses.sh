#!/usr/bin/env bash
# Fails if any shipped (production) dependency is under a copyleft license.
set -euo pipefail
cd "$(dirname "$0")/../.."
pnpm licenses list --prod --json | python3 -I scripts/ci/check_licenses.py
