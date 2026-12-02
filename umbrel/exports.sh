#!/usr/bin/env bash
# Derive per-install secrets once, then reuse them across restarts.
set -eu
DATA="${APP_DATA_DIR:-./data}"
mkdir -p "$DATA"
if [ ! -f "$DATA/secrets.env" ]; then
  {
    echo "POSTGRES_PASSWORD=$(openssl rand -hex 24)"
    echo "SPM_SAAS_JWS_KID=local-$(openssl rand -hex 4)"
    echo "SPM_SAAS_JWS_SECRET=$(openssl rand -hex 24)"
    echo "SPM_EVIDENCE_JWS_SECRET=$(openssl rand -hex 24)"
    echo "SPM_CONTROL_SYNC_SECRET=$(openssl rand -hex 24)"
    echo "SPM_GATEWAY_DATA_PLANE_SECRET=$(openssl rand -hex 24)"
  } > "$DATA/secrets.env"
  chmod 600 "$DATA/secrets.env"
fi
set -a
. "$DATA/secrets.env"
set +a
export APP_DATA_DIR
