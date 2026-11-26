#!/bin/sh
# Build a single-file OpenAPI document suitable for RapidAPI Hub import.
#
# RapidAPI only accepts in-document $refs and uses operationId as the Hub
# endpoint display name (not summary). This script:
#   1. Bundles openapi.yaml + fragments into one file (redocly)
#   2. Sets operationId from summary for readable Hub names
#   3. Strips Admin Audit (/admin/audit) from the marketplace catalog
#   4. Sets marketplace servers / description
#
# Output: openapi.rapidapi.yml — upload this in Hub Listing → Definitions

set -eu

cd "$(dirname "$0")"

command -v redocly >/dev/null || { echo "redocly not found on PATH" >&2; exit 1; }
command -v yq >/dev/null || { echo "yq not found on PATH" >&2; exit 1; }

OUT=openapi.rapidapi.yml
TMP="$(mktemp -t millihash-openapi-bundle.XXXXXX).yaml"
trap 'rm -f "$TMP"' EXIT

echo "Bundling openapi.yaml…"
redocly bundle openapi.yaml -o "$TMP"

echo "Transforming for RapidAPI Hub…"
cp "$TMP" "$OUT"

# Readable Hub names: RapidAPI displays operationId, not summary
yq -i \
  '(.paths[][] | select(tag == "!!map" and has("operationId") and has("summary"))) |= (.operationId = .summary)' \
  "$OUT"

# Marketplace catalog excludes operator admin (Auth0 on app host)
yq -i 'del(.paths["/admin/audit"])' "$OUT"
yq -i 'del(.tags[] | select(.name == "Admin Audit"))' "$OUT"
yq -i 'del(.components.securitySchemes.Auth0Bearer)' "$OUT"
yq -i 'del(.components.schemas.AuditSearchResponse)' "$OUT"

# Single RapidAPI server
yq -i \
  '.servers = [{"url":"https://millihash.p.rapidapi.com","description":"RapidAPI authenticated ingress"}]' \
  "$OUT"

# Marketplace-facing API blurb (no admin host)
MH_RAPIDAPI_DESC="$(cat <<'EOF'
MilliHash REST API for asset registration, verification, project lineage, portfolio management, and opt-in similarity search.

Authenticated routes require `X-RapidAPI-Key`. Public verification routes (`/verify`, certificates, anchors, chain verify, `/stats`, `/sample`) require no auth and return the same responses as the free edge.
EOF
)"
export MH_RAPIDAPI_DESC
yq -i '.info.description = strenv(MH_RAPIDAPI_DESC)' "$OUT"

echo "Operations:"
yq -r '[.paths[][] | select(has("operationId")) | .operationId] | .[]' "$OUT" \
  | sort \
  | sed 's/^/  /'

echo "Done: $(pwd)/$OUT"
