#!/usr/bin/env bash
# Deploy a Cloud Run preview without assigning production traffic.
# Cloud Run's --update-env-vars normally splits on commas. CORS_ORIGINS is
# comma-separated, so use a non-comma delimiter for the entire argument.
set -euo pipefail

required=(GCP_PROJECT GCP_REGION GCP_SERVICE DEPLOY_ENV APP_VERSION
  GIT_COMMIT_SHA BUILD_TIME_ISO FRONTEND_URL BACKEND_URL
  SISU_WRAPPER_BASE_URL CORS_ORIGINS GOOGLE_OAUTH_ENABLED ADMIN_USERNAME)
for name in "${required[@]}"; do
  if [[ -z "${!name:-}" ]]; then
    printf 'Missing required deployment input: %s\n' "$name" >&2
    exit 1
  fi
done

case "$DEPLOY_ENV" in
  test|production) ;;
  *) echo "Unsupported backend environment: $DEPLOY_ENV" >&2; exit 1 ;;
esac

# A literal pipe in any value would break our gcloud delimiter convention.
# Fail rather than deploying an incorrectly parsed environment.
values=("$DEPLOY_ENV" "$APP_VERSION" "$GIT_COMMIT_SHA" "$BUILD_TIME_ISO"
  "$FRONTEND_URL" "$BACKEND_URL" "$SISU_WRAPPER_BASE_URL"
  "$CORS_ORIGINS" "$GOOGLE_OAUTH_ENABLED" "$ADMIN_USERNAME")
if [[ "$DEPLOY_ENV" == test ]]; then
  : "${GOOGLE_CLIENT_ID:?Missing GOOGLE_CLIENT_ID}"
  values+=("$GOOGLE_CLIENT_ID")
fi
for value in "${values[@]}"; do
  if [[ "$value" == *'|'* || "$value" == *$'\n'* ]]; then
    echo 'Deployment value contains unsupported delimiter or newline' >&2
    exit 1
  fi
done

# Use one --update-env-vars flag; passing it twice can overwrite earlier keys.
env_pairs=(
  "ENVIRONMENT=$DEPLOY_ENV"
  'SERVICE_NAME=sisukas-backend'
  "APP_VERSION=$APP_VERSION"
  "GIT_COMMIT_SHA=$GIT_COMMIT_SHA"
  "BUILD_TIME_ISO=$BUILD_TIME_ISO"
  "FRONTEND_URL=$FRONTEND_URL"
  "BACKEND_URL=$BACKEND_URL"
  "BETTER_AUTH_URL=$FRONTEND_URL"
  "SISU_WRAPPER_BASE_URL=$SISU_WRAPPER_BASE_URL"
  "CORS_ORIGINS=$CORS_ORIGINS"
  "GOOGLE_OAUTH_ENABLED=$GOOGLE_OAUTH_ENABLED"
  "ADMIN_USERNAME=$ADMIN_USERNAME"
  'SISUKAS_DB_TLS_CA_FILE=/etc/sisukas/certs/supabase-root.crt'
)

if [[ "$DEPLOY_ENV" == test ]]; then
  env_pairs+=("GOOGLE_CLIENT_ID=$GOOGLE_CLIENT_ID")
  secret_pairs=(
    'DATABASE_URL=sisukas-test-database-url:1'
    'BETTER_AUTH_SECRET=sisukas-test-better-auth-secret:1'
    'RESEND_API_KEY=sisukas-test-resend-api-key:1'
    'GOOGLE_CLIENT_SECRET=sisukas-test-google-client-secret:1'
    'ADMIN_PASSWORD=sisukas-test-admin-password:1'
  )
else
  secret_pairs=(
    'DATABASE_URL=sisukas-prod-database-url:2'
    'BETTER_AUTH_SECRET=sisukas-prod-better-auth-secret:2'
    'RESEND_API_KEY=sisukas-prod-resend-api-key:1'
    'ADMIN_PASSWORD=sisukas-prod-admin-password:2'
  )
fi
secret_pairs+=('/etc/sisukas/certs/supabase-root.crt=sisukas-supabase-root-ca:1')

printf -v env_joined '%s|' "${env_pairs[@]}"
printf -v secret_joined '%s|' "${secret_pairs[@]}"
env_arg="^|^${env_joined%|}"
secret_arg="^|^${secret_joined%|}"

args=(
  run deploy "$GCP_SERVICE"
  --source ./backend/
  --region "$GCP_REGION"
  --project "$GCP_PROJECT"
  --no-traffic
  --tag ci-preview
  --update-env-vars "$env_arg"
  --update-secrets "$secret_arg"
  --update-labels "managed-by=github-actions,commit-sha=${GIT_COMMIT_SHA,,}"
  --format json
  --quiet
)
if [[ "$DEPLOY_ENV" == production ]]; then
  # Preserve the existing transition from plain env vars to Secret Manager.
  args+=(--min-instances=1 --remove-env-vars=DATABASE_URL,BETTER_AUTH_SECRET,ADMIN_PASSWORD)
fi

gcloud "${args[@]}"
