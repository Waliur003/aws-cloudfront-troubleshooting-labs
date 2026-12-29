#!/usr/bin/env bash

save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX PRIMARY_BUCKET SECONDARY_BUCKET \
      OAC_NAME PRIMARY_ORIGIN_ID SECONDARY_ORIGIN_ID \
      ORIGIN_GROUP_ID CACHE_POLICY_ID \
      OAC_ID DIST_ID CF_DOMAIN DIST_ARN
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab12-resources.env
}
