#!/usr/bin/env bash

save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX DEFAULT_BUCKET APP_BUCKET \
      OAC_NAME DEFAULT_ORIGIN_ID APP_ORIGIN_ID \
      CACHE_POLICY_ID APP_PATTERN OAC_ID \
      DIST_ID CF_DOMAIN DIST_ARN
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab11-resources.env
}
