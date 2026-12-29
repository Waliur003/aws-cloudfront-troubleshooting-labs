#!/usr/bin/env bash

save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX BUCKET_NAME OAC_NAME \
      PUBLIC_KEY_NAME KEY_GROUP_NAME ORIGIN_ID \
      CACHE_POLICY_ID OAC_ID DIST_ID CF_DOMAIN \
      DIST_ARN PUBLIC_KEY_ID KEY_GROUP_ID \
      RESOURCE_URL
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab10-resources.env
}
