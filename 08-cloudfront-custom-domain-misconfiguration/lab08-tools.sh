#!/usr/bin/env bash

save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX BUCKET_NAME OAC_NAME \
      ORIGIN_ID CACHE_POLICY_ID TEST_HOST \
      OAC_ID DIST_ID CF_DOMAIN DIST_ARN \
      HEALTHY_STATUS FAILED_STATUS RECOVERED_STATUS
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab08-resources.env
}
