#!/usr/bin/env bash
# Deploy either public API using the same environment serialization as the backend.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/cloud_run_env.sh"

: "${GCP_SERVICE:?}" "${GCP_PROJECT:?}" "${GCP_REGION:?}" "${DEPLOY_ENV:?}"
: "${SOURCE_DIR:?}" "${SERVICE_NAME:?}" "${CORS_ORIGINS:?}" "${GIT_COMMIT_SHA:?}" "${BUILD_TIME_ISO:?}"

env_pairs=(
  "ENVIRONMENT=$DEPLOY_ENV"
  "SERVICE_NAME=$SERVICE_NAME"
  "GIT_COMMIT_SHA=$GIT_COMMIT_SHA"
  "BUILD_TIME_ISO=$BUILD_TIME_ISO"
  "CORS_ORIGINS=$CORS_ORIGINS"
)
if [[ "$SERVICE_NAME" == sisukas-filters-api ]]; then
  : "${GCS_BUCKET_NAME:?}"
  env_pairs+=("GCS_BUCKET_NAME=$GCS_BUCKET_NAME")
elif [[ "$SERVICE_NAME" == sisu-wrapper-api ]]; then
  : "${AALTO_COURSE_API_KEY:?}"
  env_pairs+=("AALTO_COURSE_API_KEY=$AALTO_COURSE_API_KEY")
else
  echo "Unsupported API: $SERVICE_NAME" >&2
  exit 1
fi

gcloud run deploy "$GCP_SERVICE" \
  --source "$SOURCE_DIR" \
  --project "$GCP_PROJECT" \
  --region "$GCP_REGION" \
  --allow-unauthenticated \
  --update-env-vars "$(cloud_run_env_arg "${env_pairs[@]}")" \
  --quiet

url="$(gcloud run services describe "$GCP_SERVICE" \
  --project "$GCP_PROJECT" --region "$GCP_REGION" \
  --format='value(status.url)')"
[[ "$url" == https://* ]] || { echo 'Missing Cloud Run service URL' >&2; exit 1; }
sleep 10
curl -fS "$url/health"
printf 'Deployed %s: %s\n' "$GCP_SERVICE" "$url"
