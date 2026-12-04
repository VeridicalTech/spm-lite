#!/usr/bin/env bash
# Personal edition acceptance: ingest -> recall -> restart -> recall ->
# export/import -> purge, against a throwaway data directory and partition.
#
#   ./personal_acceptance.sh
#
# Needs the published images (or SPM_IMAGE overrides). Tears the stack and the
# throwaway data down at the end unless KEEP=1.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/spm-accept.XXXXXX")"
export SPM_DATA_DIR="$WORK/data"
export SPM_LOCAL_STATE="/data/accept.json"
PARTITION="repo-accept-$$"
spm() { bin/spm-local "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

cleanup() {
  if [ "${KEEP:-0}" != "1" ]; then bin/spm-local destroy --yes >/dev/null 2>&1 || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

spm init --partition "$PARTITION" >/dev/null
# Release gate: a fresh customer has no GHCR login.
DOCKER_CONFIG="$(mktemp -d)" docker compose -f compose.yml --env-file "$SPM_DATA_DIR/.env.personal" pull >/dev/null \
  || fail "images are not anonymously pullable"
spm up >/dev/null
for _ in $(seq 1 60); do
  curl -sf -m 3 http://127.0.0.1:${SPM_PORT:-8790}/readyz >/dev/null && break
  sleep 3
done
curl -sf -m 3 http://127.0.0.1:${SPM_PORT:-8790}/readyz >/dev/null || fail "api never became ready"

TOKEN=$(spm endpoint | sed -n 's/^SPM_API_KEY=//p')
curl -sf -X POST "http://127.0.0.1:${SPM_PORT:-8790}/mcp" \
  -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -H 'accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"accept","version":"1"}}}' \
  >/dev/null || fail "local /mcp did not initialize"
curl -sf -o /dev/null -w '' "http://127.0.0.1:${SPM_PORT:-8790}/mcp" 2>/dev/null \
  && fail "/mcp answered without a bearer"
echo "ok: mcp endpoint"

spm remember "验收：部署只在周五下午进行。" --topic release \
  --idempotency-key "accept-$PARTITION" >/dev/null
for _ in $(seq 1 30); do
  OUT=$(spm recall "部署在什么时候" 2>/dev/null || true)
  grep -q '"passed"' <<<"$OUT" && break
  sleep 4
done
grep -q '"passed"' <<<"$OUT" || fail "positive recall never passed"
SID=$(grep -m1 '"source_id"' <<<"$OUT" | sed 's/.*: "//;s/".*//')

spm recall "咖啡豆产地在哪里" 2>/dev/null \
  | grep -q '"passed"' && fail "negative query passed"
echo "ok: recall positive/negative"

# New surfaces: lesson gate, skill render, team key confinement, timeline, usage.
API="http://127.0.0.1:${SPM_PORT:-8790}"
LESSON=$(curl -sf -X POST "$API/v2/lessons" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d "{\"text\":\"验收经验：部署窗口固定在周五\",\"partition\":\"$PARTITION\"}" | sed -n 's/.*"source_id": *"\([^"]*\)".*/\1/p')
[ -n "$LESSON" ] || fail "lesson propose failed"
curl -sf -X POST "$API/v2/lessons/$LESSON/promote" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"reviewer_note":"accept"}' >/dev/null || fail "lesson promote failed"
curl -sf "$API/v2/lessons?state=verified&partition=$PARTITION" -H "authorization: Bearer $TOKEN" \
  | grep -q "$LESSON" || fail "promoted lesson missing"
echo "ok: lesson gate"

SKILL=$(curl -sf -X POST "$API/v2/skills" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d "{\"name\":\"accept-skill\",\"description\":\"smoke\",\"body\":\"部署给 {{owner}} 前核对\",\"partition\":\"$PARTITION\"}" \
  | sed -n 's/.*"source_id": *"\([^"]*\)".*/\1/p')
curl -sf -X POST "$API/v2/skills/$SKILL/publish" -H "authorization: Bearer $TOKEN" >/dev/null || fail "skill publish failed"
curl -sf -X POST "$API/v2/skills/$SKILL/apply" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"inputs":{"owner":"王工"}}' | grep -q '王工' || fail "skill render failed"
echo "ok: skill render"

TEAM=$(curl -sf -X POST "$API/v2/teams" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d '{"name":"accept"}' | sed -n 's/.*"id": *"\([^"]*\)".*/\1/p')
curl -sf -X POST "$API/v2/teams/$TEAM/partitions" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d "{\"partition\":\"$PARTITION\"}" >/dev/null || fail "team partition failed"
DKEY=$(curl -sf -X POST "$API/v2/keys/delegate" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d "{\"scopes\":[\"recall\",\"memory:partition\",\"audit\"],\"team_id\":\"$TEAM\",\"ttl_seconds\":120}" | sed -n 's/.*"token": *"\([^"]*\)".*/\1/p')
curl -sf -X POST "$API/v2/recall" -H "authorization: Bearer $DKEY" -H 'content-type: application/json' \
  -d "{\"query\":\"部署在什么时候\",\"user_partition\":\"$PARTITION\"}" >/dev/null || fail "team key recall failed"
curl -s -o /dev/null -w '%{http_code}' -X GET "$API/v2/lessons?partition=$PARTITION" -H "authorization: Bearer $DKEY" \
  | grep -q 200 || fail "team key blocked inside its partition"
echo "ok: team key confinement"

curl -sf -X POST "$API/v2/artifacts" -H "authorization: Bearer $TOKEN" -H 'content-type: application/json' \
  -d "{\"case\":\"accept-case\",\"partition\":\"$PARTITION\",\"text\":\"验收工件\"}" >/dev/null || fail "artifact failed"
curl -sf "$API/v2/cases/accept-case/timeline" -H "authorization: Bearer $TOKEN" | grep -q 'accept-case' || fail "timeline failed"
curl -sf "$API/v2/usage" -H "authorization: Bearer $TOKEN" | grep -q 'recalls_used_this_month' || fail "usage meter missing"
echo "ok: artifact, timeline, usage"

docker restart spm-personal-saas_api-1 >/dev/null
for _ in $(seq 1 30); do
  curl -sf -m 3 http://127.0.0.1:${SPM_PORT:-8790}/readyz >/dev/null && break
  sleep 2
done
spm recall "部署在什么时候" 2>/dev/null \
  | grep -q '"passed"' || fail "recall lost after restart"
echo "ok: restart keeps memory"

spm export /data/bundle >/dev/null
spm import /data/bundle --partition "$PARTITION-b" >/dev/null
sleep 10
spm recall "部署在什么时候" --partition "$PARTITION-b" 2>/dev/null \
  | grep -q '"passed"' || fail "imported bundle does not recall"
echo "ok: export/import"

spm forget "$SID" >/dev/null
spm recall "部署在什么时候" 2>/dev/null \
  | grep -q '"passed"' && fail "purged source still recalls"
echo "ok: purge"
echo "ACCEPTANCE PASSED"
