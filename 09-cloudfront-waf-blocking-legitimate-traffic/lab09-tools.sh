#!/usr/bin/env bash

save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX BUCKET_NAME OAC_NAME \
      ORIGIN_ID WAF_NAME RULE_NAME WAF_METRIC \
      RULE_METRIC CACHE_POLICY_ID TEST_HEADER \
      LEGITIMATE_VALUE BLOCKED_VALUE \
      OAC_ID DIST_ID CF_DOMAIN DIST_ARN \
      WAF_ID WAF_ARN
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab09-resources.env
}
