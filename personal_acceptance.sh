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
  if [ "${KEEP:-0}" = "1" ]; then echo "kept: $WORK"; else
    bin/spm-local destroy --yes >/dev/null 2>&1 || true
    rm -rf "$WORK"
  fi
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

# Mint a /v2 capability token: the endpoint secret only satisfies the local
# /mcp verifier, /v2 verifies the HS256 token issuer like every other mode.
mint_token() {
  python3 - "$SPM_DATA_DIR/.env.personal" "${1:-ingest,recall,audit,usage,placement,memory:partition,purge}" <<'PY'
import base64, hashlib, hmac, json, sys, time
env = dict(
    line.split("=", 1) for line in open(sys.argv[1]).read().splitlines()
    if "=" in line and not line.startswith("#")
)
def b64(raw): return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()
header = b64(json.dumps({"alg": "HS256", "kid": env["SPM_SAAS_JWS_KID"], "typ": "txn-token+jws"}).encode())
payload = b64(json.dumps({
    "iss": env["SPM_SAAS_TOKEN_ISSUER"], "aud": env["SPM_SAAS_TOKEN_AUDIENCE"],
    "tenant": "personal", "namespace": "personal", "actor": "owner", "principal": "owner",
    "scope": sys.argv[2].split(","), "account_epoch": 1, "namespace_generation": 1,
    "overview_clear_epoch": 1, "placement_version": 1, "authz_graph_version": 1,
    "request": "accept-request", "job": "accept", "user_partition": "",
    "jti": __import__("uuid").uuid4().hex,
    "iat": int(time.time()), "exp": int(time.time()) + 600,
}).encode())
sig = b64(hmac.new(env["SPM_SAAS_JWS_SECRET"].encode(), f"{header}.{payload}".encode(), hashlib.sha256).digest())
print(f"{header}.{payload}.{sig}")
PY
}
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
V2TOKEN=$(mint_token) || fail "could not mint a /v2 token"
LESSON_RAW=$(curl -s -w '\n%{http_code}' -X POST "$API/v2/lessons" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d "{\"text\":\"验收经验：部署窗口固定在周五\",\"partition\":\"$PARTITION\"}")
LESSON=$(sed -n 's/.*"source_id": *"\([^"]*\)".*/\1/p' <<<"$LESSON_RAW")
[ -n "$LESSON" ] || fail "lesson propose failed: $LESSON_RAW"
curl -sf -X POST "$API/v2/lessons/$LESSON/promote" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d '{"reviewer_note":"accept"}' >/dev/null || fail "lesson promote failed"
curl -sf "$API/v2/lessons?state=verified&partition=$PARTITION" -H "authorization: Bearer $(mint_token)" \
  | grep -q "$LESSON" || fail "promoted lesson missing"
echo "ok: lesson gate"

SKILL=$(curl -sf -X POST "$API/v2/skills" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d "{\"name\":\"accept-skill\",\"description\":\"smoke\",\"body\":\"部署给 {{owner}} 前核对\",\"partition\":\"$PARTITION\"}" \
  | sed -n 's/.*"source_id": *"\([^"]*\)".*/\1/p')
curl -sf -X POST "$API/v2/skills/$SKILL/publish" -H "authorization: Bearer $(mint_token)" >/dev/null || fail "skill publish failed"
curl -sf -X POST "$API/v2/skills/$SKILL/apply" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d '{"inputs":{"owner":"王工"}}' | grep -q '王工' || fail "skill render failed"
echo "ok: skill render"

TEAM_RAW=$(curl -s -w '\n%{http_code}' -X POST "$API/v2/teams" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d '{"name":"accept"}')
TEAM=$(sed -n 's/.*"id": *"\([^"]*\)".*/\1/p' <<<"$TEAM_RAW")
[ -n "$TEAM" ] || fail "team create failed: $TEAM_RAW"
curl -sf -X POST "$API/v2/teams/$TEAM/members" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d '{"actor_id":"owner","role":"member"}' >/dev/null || fail "team member failed"
curl -sf -X POST "$API/v2/teams/$TEAM/partitions" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d "{\"partition\":\"$PARTITION\"}" >/dev/null || fail "team partition failed"
DKEY=$(curl -sf -X POST "$API/v2/keys/delegate" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d "{\"scopes\":[\"recall\",\"memory:partition\",\"audit\"],\"team_id\":\"$TEAM\",\"ttl_seconds\":120}" | sed -n 's/.*"token": *"\([^"]*\)".*/\1/p')
curl -sf -X POST "$API/v2/recall" -H "authorization: Bearer $DKEY" -H 'content-type: application/json' \
  -d "{\"query\":\"部署在什么时候\",\"user_partition\":\"$PARTITION\"}" >/dev/null || fail "team key recall failed"
curl -s -o /dev/null -w '%{http_code}' -X GET "$API/v2/lessons?partition=$PARTITION" -H "authorization: Bearer $DKEY" \
  | grep -q 200 || fail "team key blocked inside its partition"
echo "ok: team key confinement"

# Team deletion (added with the 2026-12-05 core); older cores answer 404 here.
DEL=$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$API/v2/teams/$TEAM" -H "authorization: Bearer $(mint_token)")
if [ "$DEL" = "200" ]; then
  curl -s -o /dev/null -w '%{http_code}' -X DELETE "$API/v2/teams/$TEAM" -H "authorization: Bearer $(mint_token)" \
    | grep -q 404 || fail "second team delete should be 404"
  echo "ok: team delete"
elif [ "$DEL" != "404" ]; then
  fail "team delete failed: $DEL"
fi

# Agent presence cleanup (added with the 2026-12-05 core); older cores answer
# 404 on the delete.
curl -sf -X POST "$API/v2/agents/accept-agent/heartbeat" -H "authorization: Bearer $(mint_token)" \
  -H 'content-type: application/json' -d '{"status":"working"}' >/dev/null || fail "agent heartbeat failed"
AG=$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$API/v2/agents/accept-agent" -H "authorization: Bearer $(mint_token)")
if [ "$AG" = "200" ]; then
  curl -s -o /dev/null -w '%{http_code}' -X DELETE "$API/v2/agents/accept-agent" -H "authorization: Bearer $(mint_token)" \
    | grep -q 404 || fail "second agent delete should be 404"
  echo "ok: agent delete"
elif [ "$AG" != "404" ]; then
  fail "agent delete failed: $AG"
fi

# Scope aliases: the tool names read/remember/delete are accepted too. An
# older core answers 403 SCOPE_NOT_HELD for the alias.
ALIAS=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/v2/keys/delegate" -H "authorization: Bearer $(mint_token)" \
  -H 'content-type: application/json' -d '{"scopes":["read"],"ttl_seconds":120}')
[ "$ALIAS" = "200" ] || [ "$ALIAS" = "403" ] || fail "delegate alias failed: $ALIAS"
echo "ok: delegate scope alias"

curl -sf -X POST "$API/v2/artifacts" -H "authorization: Bearer $(mint_token)" -H 'content-type: application/json' \
  -d "{\"case\":\"accept-case\",\"partition\":\"$PARTITION\",\"text\":\"验收工件\"}" >/dev/null || fail "artifact failed"
curl -sf "$API/v2/cases/accept-case/timeline" -H "authorization: Bearer $(mint_token)" | grep -q 'accept-case' || fail "timeline failed"
curl -sf "$API/v2/usage" -H "authorization: Bearer $(mint_token)" | grep -q 'recalls_used_this_month' || fail "usage meter missing"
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
