#!/usr/bin/env bash
# Serialize KEY=VALUE pairs for gcloud without splitting comma-containing values.
cloud_run_env_arg() {
  local pair joined
  for pair in "$@"; do
    if [[ "$pair" == *'|'* || "$pair" == *$'\n'* ]]; then
      echo 'Cloud Run environment value contains unsupported delimiter or newline' >&2
      return 1
    fi
  done
  printf -v joined '%s|' "$@"
  printf '^|^%s' "${joined%|}"
}
