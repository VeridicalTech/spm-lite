#!/usr/bin/env bash
# Personal edition acceptance: ingest -> recall -> restart -> recall ->
# export/import -> purge, against a throwaway state and partition.
#
#   scripts/personal_acceptance.sh
#
# Uses the compose file and the local .env.personal; tears the stack down at
# the end unless KEEP=1.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PY="${PY:-.venv/bin/python}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/spm-accept.XXXXXX")"
export SPM_LOCAL_STATE="$WORK/state.json"
export SPM_LOCAL_PARTITION="repo-accept-$$"
COMPOSE=(docker compose -f docker/compose.personal.yml --env-file docker/.env.personal)
fail() { echo "FAIL: $*" >&2; exit 1; }

cleanup() {
  if [ "${KEEP:-0}" != "1" ]; then "${COMPOSE[@]}" down >/dev/null 2>&1 || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

"$PY" -m integrations.personal.cli init --partition "$SPM_LOCAL_PARTITION" >/dev/null
"${COMPOSE[@]}" up -d --build >/dev/null
for _ in $(seq 1 60); do
  curl -sf -m 3 http://127.0.0.1:18000/readyz >/dev/null && break
  sleep 3
done
curl -sf -m 3 http://127.0.0.1:18000/readyz >/dev/null || fail "api never became ready"

"$PY" -m integrations.personal.cli remember "验收：部署只在周五下午进行。" --topic release \
  --idempotency-key "accept-$SPM_LOCAL_PARTITION" >/dev/null
for _ in $(seq 1 30); do
  OUT=$("$PY" -m integrations.personal.cli recall "部署在什么时候" 2>/dev/null || true)
  grep -q '"passed"' <<<"$OUT" && break
  sleep 4
done
grep -q '"passed"' <<<"$OUT" || fail "positive recall never passed"
SID=$(grep -m1 '"source_id"' <<<"$OUT" | sed 's/.*: "//;s/".*//')

"$PY" -m integrations.personal.cli recall "咖啡豆产地在哪里" 2>/dev/null \
  | grep -q '"passed"' && fail "negative query passed"
echo "ok: recall positive/negative"

docker restart spm-personal-saas_api-1 >/dev/null
for _ in $(seq 1 30); do
  curl -sf -m 3 http://127.0.0.1:18000/readyz >/dev/null && break
  sleep 2
done
"$PY" -m integrations.personal.cli recall "部署在什么时候" 2>/dev/null \
  | grep -q '"passed"' || fail "recall lost after restart"
echo "ok: restart keeps memory"

"$PY" -m integrations.personal.cli export "$WORK/bundle" >/dev/null
"$PY" -m integrations.personal.cli import "$WORK/bundle" --partition "$SPM_LOCAL_PARTITION-b" >/dev/null
sleep 10
"$PY" -m integrations.personal.cli recall "部署在什么时候" --partition "$SPM_LOCAL_PARTITION-b" 2>/dev/null \
  | grep -q '"passed"' || fail "imported bundle does not recall"
echo "ok: export/import"

"$PY" -m integrations.personal.cli forget "$SID" >/dev/null
"$PY" -m integrations.personal.cli recall "部署在什么时候" 2>/dev/null \
  | grep -q '"passed"' && fail "purged source still recalls"
echo "ok: purge"
echo "ACCEPTANCE PASSED"
