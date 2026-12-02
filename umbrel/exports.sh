# Sourced by umbrelOS before the app starts; derived values are stable across
# restarts and updates, so the database keeps its roles and secrets.
export POSTGRES_PASSWORD="$(derive_entropy "${app_entropy_identifier}-postgres-password")"
export SPM_API_DB_PASSWORD="$(derive_entropy "${app_entropy_identifier}-api-db-password")"
export SPM_WORKER_DB_PASSWORD="$(derive_entropy "${app_entropy_identifier}-worker-db-password")"
export SPM_CONTROL_DB_PASSWORD="$(derive_entropy "${app_entropy_identifier}-control-db-password")"
export SPM_SAAS_JWS_KID="local-$(derive_entropy "${app_entropy_identifier}-jws-kid" | head -c8)"
export SPM_SAAS_JWS_SECRET="$(derive_entropy "${app_entropy_identifier}-jws-secret")"
export SPM_EVIDENCE_JWS_SECRET="$(derive_entropy "${app_entropy_identifier}-evidence-jws-secret")"
export SPM_CONTROL_SYNC_SECRET="$(derive_entropy "${app_entropy_identifier}-control-sync-secret")"
export SPM_GATEWAY_DATA_PLANE_SECRET="$(derive_entropy "${app_entropy_identifier}-gateway-data-plane-secret")"
