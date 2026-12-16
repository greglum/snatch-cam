#!/usr/bin/env bash
# Builds the website and puts it on https://snatch.camera/ (Cloudflare; needs `npx wrangler login` once).
# scripts/release.sh runs this. Run it yourself after changing site/, docs/ or CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/build-site.py "$@"
npx --yes wrangler@4 deploy
