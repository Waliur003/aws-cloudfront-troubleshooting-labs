# Lab 12 — Amazon CloudFront Origin Failover Troubleshooting

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront origin failover failure caused by incorrect failover criteria and an Amazon S3 origin authorization problem.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, APIs, application content, and downloadable files through globally distributed edge locations.

For high availability, CloudFront supports **origin groups**.

An origin group contains two origins:

- **Primary origin:** The preferred origin for retrieving content.
- **Secondary origin:** The backup origin used when the primary encounters an eligible failure.

CloudFront can automatically attempt the secondary origin when the primary returns a configured error response or experiences a supported connection or timeout failure.

However, simply configuring two origins does not guarantee successful failover.

The distribution must reference the origin group, the failover criteria must match the failure, and the secondary origin must be healthy and authorized to serve the requested content.

Common causes of CloudFront origin failover problems include:

- Incorrect origin group configuration.
- Incorrect primary and secondary origin order.
- Default cache behavior targeting a single origin instead of an origin group.
- Missing failover status codes.
- Unsupported HTTP methods.
- Primary S3 bucket policy misconfiguration.
- Secondary S3 bucket policy misconfiguration.
- Origin Access Control failures.
- Missing objects in the secondary origin.
- Incorrect S3 origin endpoints.
- Origin connection timeouts.
- Origin response timeouts.
- Cached content or error responses masking origin behavior.
- Incorrect custom error response configuration.
- Incomplete backup synchronization.
- Incorrect assumptions about permanent failover.

This lab uses **two private Amazon S3 origins** protected by CloudFront Origin Access Control (OAC).

The CloudFront distribution is configured with an origin group and initially supports failover on these HTTP errors:

```text
500, 502, 503, 504
```

After verifying that CloudFront successfully serves the primary origin, we deliberately remove the primary S3 bucket policy.

The primary origin begins returning:

```http
HTTP/2 403 Forbidden
```

However, CloudFront does not fail over because HTTP 403 is not included in the origin group's failover criteria.

We investigate the origin group, cache behavior, bucket policies, OAC, S3 objects, and HTTP responses.

The temporary mitigation adds HTTP 403 to the origin group's failover criteria.

CloudFront then successfully retrieves content from the secondary origin and returns HTTP 200.

Next, we restore the primary S3 bucket policy and verify that CloudFront returns to the primary origin.

Finally, we remove the temporary HTTP 403 failover condition, verify the production-style recovery configuration, collect incident evidence, and delete all temporary resources.

**Important:** This lab simulates a primary-origin authorization failure. It does not simulate a real AWS Regional outage or provide multi-Region disaster recovery.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-012 |
| Incident Title | CloudFront Origin Failover Troubleshooting |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch, CloudTrail |
| Category | High Availability |
| Subcategory | CDN Origin Failover |
| Severity | SEV-2 — Application Availability Failure |
| Difficulty | Intermediate–Advanced |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| AWS Region | us-east-1 |
| Origin Architecture | Primary and Secondary S3 Origins |
| Origin Group | CloudFront Origin Group |
| Origin Authentication | CloudFront OAC |
| Signing Protocol | SigV4 |
| Cache Policy | Managed-CachingDisabled |
| Primary Origin | Private Amazon S3 |
| Secondary Origin | Private Amazon S3 |
| Original Failover Codes | 500, 502, 503, 504 |
| Fault Response | HTTP 403 |
| Temporary Failover Codes | 403, 500, 502, 503, 504 |
| Root Cause | Missing Primary S3 Permission and Nonmatching Failover Criteria |
| Temporary Mitigation | Enable 403 Failover |
| Permanent Remediation | Restore Primary Bucket Policy |
| Final Failover Configuration | Original 5xx Criteria |
| Expected Recovery | HTTP 200 from Primary Origin |
| Incident Type | Controlled Fault Injection |
| Cleanup | CloudFront, OAC, Primary S3, Secondary S3 |

### Incident Classification

**Primary failure:** CloudFront cannot retrieve the requested object from the primary S3 origin.

**Failover failure:** The primary returns HTTP 403, but the origin group does not include 403 in its failover criteria.

**Business impact:** Customers receive HTTP 403 instead of website content.

**Recovery objective:** Restore legitimate service without weakening the application's origin security.

---

## 02. Executive Incident Summary

A company hosts its production website behind Amazon CloudFront.

The distribution has two private S3 origins.

The primary origin serves normal production content.

The secondary origin contains a backup copy and is intended to provide availability during eligible primary-origin failures.

The company configures origin failover for:

```text
500, 502, 503, 504
```

Following an accidental S3 bucket policy change, CloudFront loses permission to retrieve objects from the primary origin.

The primary responds:

```text
HTTP 403 AccessDenied
```

Despite having a working secondary origin, CloudFront returns HTTP 403 to customers.

### Incident Timeline

| Stage | Event | Expected Result |
|---|---|---|
| T0 | Both origins healthy | Primary HTTP 200 |
| T1 | Primary bucket policy removed | Primary access denied |
| T2 | Customer requests content | CloudFront HTTP 403 |
| T3 | Origin group investigated | 403 missing from failover criteria |
| T4 | Add 403 to failover conditions | Secondary HTTP 200 |
| T5 | Restore primary bucket policy | Primary HTTP 200 |
| T6 | Restore original 5xx criteria | Security-conscious configuration |
| T7 | Final validation | Primary healthy |
| T8 | Cleanup | Lab resources deleted |

### Business Impact

- Customers cannot access the website.
- Website availability is reduced.
- The backup origin is not used.
- HTTP 403 errors increase.
- Customer support cases may increase.
- Business operations may be interrupted.
- The configured high-availability design fails to meet its intended recovery objective.

### Engineering Responsibility

The Cloud Engineer must determine:

1. Whether the primary origin is actually failing.
2. Which status code the primary returns.
3. Whether the distribution references the origin group.
4. Whether the failure code is eligible for failover.
5. Whether the secondary origin is accessible.
6. Whether the secondary origin contains the required content.
7. How to restore the primary securely.
8. How to verify successful failover and recovery.

---

## 03. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront origin failover.
- Understand primary and secondary origins.
- Understand CloudFront origin groups.
- Understand origin group member ordering.
- Configure failover status codes.
- Identify HTTP 403 origin authorization failures.
- Distinguish origin failure from failover configuration failure.
- Understand GET, HEAD, and OPTIONS failover behavior.
- Understand why POST and PUT do not use standard origin failover.
- Create two private S3 buckets.
- Configure S3 Block Public Access.
- Create distinguishable primary and secondary content.
- Configure CloudFront OAC.
- Create a CloudFront distribution using AWS CLI.
- Configure an origin group through JSON.
- Configure distribution-specific bucket policies.
- Verify a primary-origin baseline.
- Inject a primary S3 permission fault.
- Investigate CloudFront HTTP 403.
- Inspect `OriginGroups`.
- Inspect `FailoverCriteria`.
- Inspect `TargetOriginId`.
- Analyze S3 bucket permissions.
- Verify secondary-origin availability.
- Modify distribution configuration using ETags.
- Enable controlled HTTP 403 failover.
- Verify secondary-origin responses.
- Restore the primary S3 bucket policy.
- Understand CloudFront return-to-primary behavior.
- Restore appropriate production failover criteria.
- Collect CloudWatch metrics.
- Perform Five Whys root cause analysis.
- Apply high-availability security best practices.
- Understand disaster recovery limitations.
- Clean up temporary AWS infrastructure.
- Prepare for Cloud Engineering interviews.

---

## 04. Production Architecture

The environment contains one CloudFront distribution with an origin group consisting of two private S3 buckets.

```mermaid
flowchart TD
    A[Customer HTTPS Request] --> B[Amazon CloudFront]
    B --> C[Default Cache Behavior]
    C --> D[CloudFront Origin Group]

    D --> E[Primary S3 Origin]
    E --> F{Primary Response}

    F -->|HTTP 200| G[Primary Content]
    F -->|Configured Failure| H[Secondary S3 Origin]
    F -->|Unconfigured Error| I[Return Error]

    H --> J{Secondary Response}
    J -->|HTTP 200| K[Backup Content]
    J -->|Failure| L[Return Secondary Error]

    G --> M[Customer]
    K --> M
```

### Components

| Component | Purpose |
|---|---|
| CloudFront distribution | Global HTTPS delivery |
| Default cache behavior | Routes requests to origin group |
| Origin group | Controls primary and secondary selection |
| Primary S3 bucket | Production content |
| Secondary S3 bucket | Backup content |
| OAC | Authenticates CloudFront requests |
| S3 bucket policies | Authorize distribution access |
| CloudWatch | Provides distribution metrics |

### Healthy Request Workflow

1. Customer requests `/status.json`.
2. CloudFront receives the HTTPS request.
3. The default cache behavior selects the origin group.
4. CloudFront attempts the primary origin.
5. OAC signs the S3 origin request.
6. S3 checks the primary bucket policy.
7. The primary object is returned.
8. CloudFront returns HTTP 200.

### Failover Workflow

1. CloudFront requests content from the primary.
2. The primary returns an eligible failure.
3. CloudFront checks the configured failover criteria.
4. If the failure matches, CloudFront requests the secondary.
5. The secondary origin returns the object.
6. CloudFront returns HTTP 200 to the customer.

---

## 05. Understanding CloudFront Origin Groups

An origin group contains a primary origin and a secondary origin.

The member order determines which origin is attempted first.

### Primary Origin

The preferred destination for content requests.

### Secondary Origin

The backup destination used when eligible primary-origin failures occur.

### Origin Group ID

The identifier that a cache behavior uses to reference the group.

Example:

```text
CF012-FAILOVER-EXAMPLE
```

### Origin Group Structure

```json
{
  "OriginGroups": {
    "Quantity": 1,
    "Items": [
      {
        "Id": "CF012-FAILOVER-EXAMPLE",
        "FailoverCriteria": {
          "StatusCodes": {
            "Quantity": 4,
            "Items": [500, 502, 503, 504]
          }
        },
        "Members": {
          "Quantity": 2,
          "Items": [
            {
              "OriginId": "S3-PRIMARY"
            },
            {
              "OriginId": "S3-SECONDARY"
            }
          ]
        }
      }
    ]
  }
}
```

### Important Configuration

The default cache behavior must target the origin group:

```json
{
  "TargetOriginId": "CF012-FAILOVER-EXAMPLE"
}
```

If the behavior targets the primary origin directly, the group is not used for that behavior.

### Origin Selection

CloudFront normally attempts the primary for eligible new origin requests.

A previous successful failover does not permanently switch the distribution to the secondary.

---

## 06. Understanding CloudFront Failover Criteria

CloudFront supports the following HTTP error codes as configurable origin-group failover criteria:

```text
400
403
404
416
429
500
502
503
504
```

### Common Status Codes

| Status | Meaning | Example |
|---|---|---|
| 400 | Bad Request | Invalid request |
| 403 | Forbidden | Origin denies access |
| 404 | Not Found | Object unavailable |
| 416 | Range Not Satisfiable | Invalid byte range |
| 429 | Too Many Requests | Origin throttling |
| 500 | Internal Server Error | Origin application error |
| 502 | Bad Gateway | Upstream or origin integration failure |
| 503 | Service Unavailable | Origin unavailable |
| 504 | Gateway Timeout | Origin timeout |

### Lab Configuration

Initially:

```text
500, 502, 503, 504
```

After fault injection, the primary returns:

```text
403
```

Because 403 is not configured, CloudFront does not attempt the backup.

### Temporary Mitigation

```text
403, 500, 502, 503, 504
```

This allows the lab to demonstrate secondary-origin failover for the injected fault.

### Security Warning

HTTP 403 can represent an intentional authorization denial.

Automatically failing over on 403 could potentially bypass a security restriction if the backup origin is configured differently.

Therefore, enabling 403 failover requires careful production security review.

---

## 07. Supported HTTP Methods and Failover Limitations

CloudFront origin failover supports:

- GET.
- HEAD.
- OPTIONS, when OPTIONS is included in the cached HTTP methods.

CloudFront does not perform standard origin-group failover for methods such as:

- POST.
- PUT.
- PATCH.
- DELETE.

### Example

A customer downloads a static file:

```http
GET /status.json HTTP/1.1
```

The request can use origin failover.

However, an application sends:

```http
POST /orders HTTP/1.1
```

Standard CloudFront origin-group failover does not provide automatic failover for that POST request.

### Cache Considerations

CloudFront may serve an object from its cache without contacting the primary origin.

Therefore, a cached HTTP 200 response does not necessarily prove that the primary origin is healthy.

For this lab, we use:

```text
Managed-CachingDisabled
```

The managed policy has zero caching TTLs.

However, CloudFront handles error caching separately.

S3-origin errors may still be cached for a minimum of one second.

---

## 08. Prerequisites, IAM Permissions, and Safety

### Required Environment

- Authorized AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- jq.
- curl.
- Python 3.
- Git.

### Required AWS Permissions

| AWS Service | Operations |
|---|---|
| STS | GetCallerIdentity |
| S3 | CreateBucket |
| S3 | PutPublicAccessBlock |
| S3 | GetPublicAccessBlock |
| S3 | PutObject, GetObject |
| S3 | HeadObject, HeadBucket |
| S3 | GetBucketPolicy, PutBucketPolicy |
| S3 | DeleteBucketPolicy |
| S3 | ListBucket, DeleteObject, DeleteBucket |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | ListDistributions |
| CloudFront | CreateOriginAccessControl |
| CloudFront | GetOriginAccessControl |
| CloudFront | DeleteOriginAccessControl |
| CloudWatch | GetMetricStatistics |

Use appropriately restricted sandbox permissions rather than unnecessarily broad production access.

### Safety Requirements

- Use dedicated lab resources.
- Do not modify production S3 bucket policies.
- Use only synthetic files.
- Do not make either bucket public.
- Keep OAC enabled.
- Save the primary bucket policy before deleting it.
- Verify the secondary origin before testing failover.
- Do not enable 403 failover across unrelated production workloads.
- Preserve evidence privately.
- Delete all temporary resources afterward.

### Architecture Limitation

Both buckets are created in `us-east-1`.

This lab demonstrates origin failover mechanics, not cross-Region disaster recovery.

---

## 09. Repository Structure

### Repository

```text
aws-cloudfront-troubleshooting-labs/
```

### Lab Folder

```text
12-cloudfront-origin-failover/
```

### Directory Structure

```text
12-cloudfront-origin-failover/
│
├── README.md
├── .gitignore
├── lab12-tools.sh
│
├── site/
│   ├── primary/
│   │   └── status.json
│   │
│   └── secondary/
│       └── status.json
│
├── configs/                         # Local only
│   ├── oac.json
│   ├── distribution.json
│   ├── primary-bucket-policy.json
│   ├── secondary-bucket-policy.json
│   ├── failover-403-enabled.json
│   ├── failover-final.json
│   └── distribution-disabled.json
│
├── evidence/                        # Local only
│   ├── oac-created.json
│   ├── distribution-created.json
│   ├── distribution-baseline.json
│   ├── healthy-headers.txt
│   ├── healthy-body.json
│   ├── incident-start.txt
│   ├── primary-policy-before-fault.json
│   ├── fault-headers.txt
│   ├── fault-body.txt
│   ├── distribution-investigation.json
│   ├── primary-object-investigation.json
│   ├── secondary-object-investigation.json
│   ├── oac-investigation.json
│   ├── secondary-policy-investigation.json
│   ├── failover-fix-update.json
│   ├── failover-headers.txt
│   ├── failover-body.json
│   ├── primary-policy-restored.json
│   ├── primary-recovery-body.json
│   ├── final-distribution.json
│   ├── final-response.json
│   ├── cloudfront-requests.json
│   ├── cloudfront-4xx.json
│   ├── cloudfront-5xx.json
│   └── incident-summary.json
│
└── lab12-resources.env              # Local only
```

Generated configurations, identifiers, and investigation evidence remain outside Git tracking.

---

## 10. Prepare WSL2 Ubuntu and Environment Variables

### Step 1 — Install Utilities

```bash
sudo apt update

sudo apt install -y \
  curl \
  jq \
  python3 \
  git \
  ca-certificates
```

### Step 2 — Verify Tools

```bash
aws --version
curl --version
jq --version
python3 --version
```

### Step 3 — Verify AWS Authentication

```bash
aws sts get-caller-identity
```

### Step 4 — Configure Region

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
```

### Step 5 — Retrieve AWS Account ID

```bash
export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)
```

### Step 6 — Generate Unique Lab Identifiers

```bash
export INCIDENT_ID="INC-CF-012"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export PRIMARY_BUCKET="cf012-primary-${ACCOUNT_ID}-${LAB_SUFFIX}"

export SECONDARY_BUCKET="cf012-secondary-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf012-oac-${LAB_SUFFIX}"

export PRIMARY_ORIGIN_ID="S3-PRIMARY-${LAB_SUFFIX}"

export SECONDARY_ORIGIN_ID="S3-SECONDARY-${LAB_SUFFIX}"

export ORIGIN_GROUP_ID="CF012-FAILOVER-${LAB_SUFFIX}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
```

### Step 7 — Verify Variables

```bash
echo "Incident: $INCIDENT_ID"
echo "Primary Bucket: $PRIMARY_BUCKET"
echo "Secondary Bucket: $SECONDARY_BUCKET"
echo "Origin Group: $ORIGIN_GROUP_ID"
```

### Step 8 — Create Lab Directory

```bash
cd ~/aws-cloudfront-troubleshooting-labs

mkdir -p 12-cloudfront-origin-failover

cd 12-cloudfront-origin-failover

mkdir -p \
  site/primary \
  site/secondary \
  configs \
  evidence
```

### Step 9 — Create `.gitignore`

```bash
cat > .gitignore <<'EOF'
# Generated AWS configurations
configs/

# Investigation evidence
evidence/

# Local AWS resource identifiers
lab12-resources.env

# Sensitive files
.env
.env.*
.aws/
*.pem
*.key

# Temporary files
*.log
*.tmp
EOF
```

### Step 10 — Create Environment Helper

```bash
cat > lab12-tools.sh <<'BASH'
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
BASH
```

### Step 11 — Save Variables

```bash
source ./lab12-tools.sh

save_lab_env

chmod 600 lab12-resources.env
```

### Restore Variables in Another Terminal

```bash
cd ~/aws-cloudfront-troubleshooting-labs/12-cloudfront-origin-failover

source ./lab12-resources.env
source ./lab12-tools.sh

export AWS_PAGER=""
```

---

## 11. Create Two Private Amazon S3 Buckets

### Step 1 — Create Primary Bucket

```bash
aws s3api create-bucket \
  --bucket "$PRIMARY_BUCKET" \
  --region "$AWS_REGION"
```

### Step 2 — Create Secondary Bucket

```bash
aws s3api create-bucket \
  --bucket "$SECONDARY_BUCKET" \
  --region "$AWS_REGION"
```

### Step 3 — Enable S3 Block Public Access

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  aws s3api put-public-access-block \
    --bucket "$BUCKET" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
done
```

### Step 4 — Verify Both Buckets

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  echo "Bucket: $BUCKET"

  aws s3api get-public-access-block \
    --bucket "$BUCKET" \
    --query PublicAccessBlockConfiguration \
    --output json
done
```

Expected:

```json
{
  "BlockPublicAcls": true,
  "IgnorePublicAcls": true,
  "BlockPublicPolicy": true,
  "RestrictPublicBuckets": true
}
```

Both buckets must have all four settings enabled.

### Step 5 — Verify Bucket Existence

```bash
aws s3api head-bucket \
  --bucket "$PRIMARY_BUCKET"

aws s3api head-bucket \
  --bucket "$SECONDARY_BUCKET"
```

---

## 12. Create Primary and Secondary Content

Both origins must contain the requested resource.

Their content will use different origin identifiers so we can prove which origin CloudFront selected.

### Step 1 — Create Primary Content

```bash
cat > site/primary/status.json <<'EOF'
{
  "application": "CloudFront Lab 12",
  "origin": "PRIMARY_ORIGIN",
  "role": "primary",
  "version": "1.0",
  "status": "healthy",
  "message": "Served from primary S3 origin"
}
EOF
```

### Step 2 — Create Secondary Content

```bash
cat > site/secondary/status.json <<'EOF'
{
  "application": "CloudFront Lab 12",
  "origin": "SECONDARY_ORIGIN",
  "role": "backup",
  "version": "1.0",
  "status": "standby",
  "message": "Served from secondary S3 origin after failover"
}
EOF
```

### Step 3 — Upload Primary Object

```bash
aws s3 cp site/primary/status.json \
  "s3://${PRIMARY_BUCKET}/status.json" \
  --content-type "application/json" \
  --cache-control "no-store"
```

### Step 4 — Upload Secondary Object

```bash
aws s3 cp site/secondary/status.json \
  "s3://${SECONDARY_BUCKET}/status.json" \
  --content-type "application/json" \
  --cache-control "no-store"
```

### Step 5 — Verify Objects

```bash
aws s3api head-object \
  --bucket "$PRIMARY_BUCKET" \
  --key status.json
```

```bash
aws s3api head-object \
  --bucket "$SECONDARY_BUCKET" \
  --key status.json
```

### Step 6 — Compare Contents

```bash
jq '{origin, role, status}' \
  site/primary/status.json
```

```bash
jq '{origin, role, status}' \
  site/secondary/status.json
```

### Expected Content

| Field | Primary | Secondary |
|---|---|---|
| origin | PRIMARY_ORIGIN | SECONDARY_ORIGIN |
| role | primary | backup |
| status | healthy | standby |
| version | 1.0 | 1.0 |

The secondary object's `standby` marker does not indicate a failed service. It identifies backup content for the controlled test.

---

## 13. Create CloudFront Origin Access Control

We will use one OAC for both supported S3 origins.

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 12 CloudFront Origin Failover",
    SigningProtocol: "sigv4",
    SigningBehavior: "always",
    OriginAccessControlOriginType: "s3"
  }' > configs/oac.json
```

### Step 2 — Create OAC

```bash
aws cloudfront create-origin-access-control \
  --origin-access-control-config file://configs/oac.json \
  > evidence/oac-created.json
```

### Step 3 — Extract OAC ID

```bash
export OAC_ID=$(jq -r \
  '.OriginAccessControl.Id' \
  evidence/oac-created.json)
```

### Step 4 — Save Identifier

```bash
save_lab_env
```

### Step 5 — Verify OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-baseline.json
```

### Step 6 — Inspect Signing Configuration

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-baseline.json
```

Expected:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

### Security Explanation

OAC authenticates CloudFront requests to S3.

Both buckets will use policies that authorize only the intended CloudFront distribution to retrieve their objects.

---

## 14. Create the CloudFront Distribution and Origin Group

The distribution will contain two origins and one origin group.

Initially, HTTP 403 will **not** trigger failover.

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf012-${LAB_SUFFIX}" \
  --arg primaryBucket "$PRIMARY_BUCKET" \
  --arg secondaryBucket "$SECONDARY_BUCKET" \
  --arg primaryOrigin "$PRIMARY_ORIGIN_ID" \
  --arg secondaryOrigin "$SECONDARY_ORIGIN_ID" \
  --arg group "$ORIGIN_GROUP_ID" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 12 CloudFront Origin Failover",
    Enabled: true,

    Origins: {
      Quantity: 2,
      Items: [
        {
          Id: $primaryOrigin,
          DomainName: ($primaryBucket + ".s3.us-east-1.amazonaws.com"),
          S3OriginConfig: {
            OriginAccessIdentity: ""
          },
          OriginAccessControlId: $oac
        },
        {
          Id: $secondaryOrigin,
          DomainName: ($secondaryBucket + ".s3.us-east-1.amazonaws.com"),
          S3OriginConfig: {
            OriginAccessIdentity: ""
          },
          OriginAccessControlId: $oac
        }
      ]
    },

    OriginGroups: {
      Quantity: 1,
      Items: [{
        Id: $group,
        FailoverCriteria: {
          StatusCodes: {
            Quantity: 4,
            Items: [500, 502, 503, 504]
          }
        },
        Members: {
          Quantity: 2,
          Items: [
            {OriginId: $primaryOrigin},
            {OriginId: $secondaryOrigin}
          ]
        }
      }]
    },

    DefaultCacheBehavior: {
      TargetOriginId: $group,
      ViewerProtocolPolicy: "redirect-to-https",
      CachePolicyId: $cache,

      AllowedMethods: {
        Quantity: 2,
        Items: ["GET", "HEAD"],
        CachedMethods: {
          Quantity: 2,
          Items: ["GET", "HEAD"]
        }
      },

      Compress: true
    },

    CustomErrorResponses: {
      Quantity: 1,
      Items: [{
        ErrorCode: 403,
        ErrorCachingMinTTL: 0
      }]
    },

    ViewerCertificate: {
      CloudFrontDefaultCertificate: true
    },

    PriceClass: "PriceClass_100",
    HttpVersion: "http2",
    IsIPV6Enabled: true
  }' > configs/distribution.json
```

### Step 2 — Validate JSON

```bash
jq empty configs/distribution.json
```

### Step 3 — Inspect Origin Group

```bash
jq '.OriginGroups.Items[0]' \
  configs/distribution.json
```

### Step 4 — Verify Failover Codes

```bash
jq '.OriginGroups.Items[0].FailoverCriteria.StatusCodes' \
  configs/distribution.json
```

Expected:

```json
{
  "Quantity": 4,
  "Items": [500, 502, 503, 504]
}
```

### Step 5 — Verify Origin Member Order

```bash
jq '.OriginGroups.Items[0].Members.Items' \
  configs/distribution.json
```

Expected:

```text
Primary origin first
Secondary origin second
```

### Step 6 — Verify Default Behavior Targets the Group

```bash
jq -r \
  '.DefaultCacheBehavior.TargetOriginId' \
  configs/distribution.json
```

Expected: Your `$ORIGIN_GROUP_ID`.

### Step 7 — Create Distribution

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > evidence/distribution-created.json
```

### Step 8 — Extract Distribution Identifiers

```bash
export DIST_ID=$(jq -r \
  '.Distribution.Id' \
  evidence/distribution-created.json)

export CF_DOMAIN=$(jq -r \
  '.Distribution.DomainName' \
  evidence/distribution-created.json)

export DIST_ARN=$(jq -r \
  '.Distribution.ARN' \
  evidence/distribution-created.json)
```

### Step 9 — Save Variables

```bash
save_lab_env
```

### Step 10 — Verify

```bash
echo "Distribution: $DIST_ID"
echo "CloudFront Domain: $CF_DOMAIN"
echo "Distribution ARN: $DIST_ARN"
echo "Origin Group: $ORIGIN_GROUP_ID"
```

---

## 15. Configure Primary and Secondary S3 Bucket Policies

Each bucket must authorize the CloudFront service principal for this specific distribution.

### Step 1 — Generate Primary Policy

```bash
jq -n \
  --arg bucket "$PRIMARY_BUCKET" \
  --arg arn "$DIST_ARN" '{
    Version: "2012-10-17",

    Statement: [{
      Sid: "AllowCloudFrontReadObjects",
      Effect: "Allow",

      Principal: {
        Service: "cloudfront.amazonaws.com"
      },

      Action: "s3:GetObject",

      Resource: (
        "arn:aws:s3:::" + $bucket + "/*"
      ),

      Condition: {
        StringEquals: {
          "AWS:SourceArn": $arn
        }
      }
    }]
  }' > configs/primary-bucket-policy.json
```

### Step 2 — Generate Secondary Policy

```bash
jq -n \
  --arg bucket "$SECONDARY_BUCKET" \
  --arg arn "$DIST_ARN" '{
    Version: "2012-10-17",

    Statement: [{
      Sid: "AllowCloudFrontReadObjects",
      Effect: "Allow",

      Principal: {
        Service: "cloudfront.amazonaws.com"
      },

      Action: "s3:GetObject",

      Resource: (
        "arn:aws:s3:::" + $bucket + "/*"
      ),

      Condition: {
        StringEquals: {
          "AWS:SourceArn": $arn
        }
      }
    }]
  }' > configs/secondary-bucket-policy.json
```

### Step 3 — Apply Primary Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$PRIMARY_BUCKET" \
  --policy file://configs/primary-bucket-policy.json
```

### Step 4 — Apply Secondary Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$SECONDARY_BUCKET" \
  --policy file://configs/secondary-bucket-policy.json
```

### Step 5 — Verify Both Policies

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  echo "Bucket: $BUCKET"

  aws s3api get-bucket-policy \
    --bucket "$BUCKET" \
    --query Policy \
    --output text |
  jq -r '.Statement[].Condition.StringEquals."AWS:SourceArn"'
done
```

Both policies should reference the same `$DIST_ARN`.

### Security Matrix

| Control | Primary | Secondary |
|---|---|---|
| S3 private bucket | Yes | Yes |
| Block Public Access | Enabled | Enabled |
| OAC | Enabled | Enabled |
| s3:GetObject | Authorized for CloudFront | Authorized for CloudFront |
| AWS:SourceArn restriction | Enabled | Enabled |

---

## 16. Establish the Healthy Primary-Origin Baseline

### Step 1 — Wait for CloudFront Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 2 — Verify Distribution

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Enabled:DistributionConfig.Enabled,Domain:DomainName}' \
  --output table
```

Expected:

```text
Status: Deployed
Enabled: True
```

### Step 3 — Save Baseline Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

### Step 4 — Request Primary Content

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/status.json"
```

Expected:

```text
HTTP 200
```

### Step 5 — Inspect Response

```bash
jq . evidence/healthy-body.json
```

Expected:

```json
{
  "application": "CloudFront Lab 12",
  "origin": "PRIMARY_ORIGIN",
  "role": "primary",
  "version": "1.0",
  "status": "healthy",
  "message": "Served from primary S3 origin"
}
```

### Step 6 — Assert Primary Origin

```bash
jq -e \
  '.origin == "PRIMARY_ORIGIN" and .role == "primary"' \
  evidence/healthy-body.json
```

Expected:

```text
true
```

### Step 7 — Save Baseline Status

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/status.json")
```

### Step 8 — Verify Anonymous S3 Access Is Denied

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  curl -sS \
    -o /dev/null \
    -w "${BUCKET}: HTTP %{http_code}\n" \
    "https://${BUCKET}.s3.${AWS_REGION}.amazonaws.com/status.json"
done
```

Expected:

```text
HTTP 403
```

For both buckets.

### Healthy Baseline Matrix

| Component | Expected |
|---|---|
| CloudFront | Deployed |
| Origin group | Configured |
| Primary S3 origin | Healthy |
| Secondary S3 origin | Healthy |
| OAC | Enabled |
| Primary response | 200 |
| Response origin | PRIMARY_ORIGIN |
| Anonymous S3 access | Denied |

**Do not continue until the primary origin returns HTTP 200 with the expected content.**

---

## 17. Fault Injection — Break Primary S3 Authorization

We will deliberately remove the primary bucket policy.

This simulates an accidental change to S3 origin access permissions.

### Step 1 — Back Up Primary Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$PRIMARY_BUCKET" \
  --query Policy \
  --output text |
jq . > evidence/primary-policy-before-fault.json
```

### Step 2 — Record Incident Start Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-start.txt
```

### Step 3 — Delete Primary Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$PRIMARY_BUCKET"
```

### Step 4 — Verify Policy Is Missing

```bash
aws s3api get-bucket-policy \
  --bucket "$PRIMARY_BUCKET"
```

Expected:

```text
NoSuchBucketPolicy
```

### Step 5 — Verify Primary Object Still Exists

```bash
aws s3api head-object \
  --bucket "$PRIMARY_BUCKET" \
  --key status.json
```

Expected: Success if your AWS identity has the required permissions.

### Step 6 — Verify Secondary Policy Still Exists

```bash
aws s3api get-bucket-policy \
  --bucket "$SECONDARY_BUCKET" \
  --query Policy \
  --output text |
jq -r '.Statement[].Effect'
```

Expected:

```text
Allow
```

### Fault Explanation

The primary object exists.

However, CloudFront's service principal no longer has the necessary S3 bucket policy permission to retrieve it.

The secondary bucket remains healthy.

---

## 18. Reproduce the HTTP 403 Incident

### Step 1 — Request the Application

```bash
curl -sS \
  -D evidence/fault-headers.txt \
  -o evidence/fault-body.txt \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/status.json"
```

Expected:

```text
HTTP 403
```

### Step 2 — Inspect the Error Response

```bash
cat evidence/fault-body.txt
```

The response may contain an S3 `AccessDenied` error.

### Step 3 — Inspect HTTP Headers

```bash
grep -Ei \
  'HTTP/|server:|x-cache:|x-amz-cf-id:|content-type:' \
  evidence/fault-headers.txt
```

### Step 4 — Record Failure

```bash
export FAILED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/status.json")
```

### Step 5 — Verify HTTP 403

```bash
test "$FAILED_STATUS" = "403" \
  && echo "PRIMARY ORIGIN FAILURE REPRODUCED"
```

### Why Failover Did Not Occur

Configured origin-group criteria:

```text
500, 502, 503, 504
```

Actual primary-origin response:

```text
403
```

Because 403 is not configured, CloudFront returns the error instead of attempting the secondary origin.

### Fault Matrix

| Component | Finding |
|---|---|
| CloudFront | Deployed |
| Primary object | Exists |
| Primary bucket policy | Missing |
| Secondary bucket policy | Correct |
| OAC | Enabled |
| Primary response | 403 |
| Configured failover codes | 500, 502, 503, 504 |
| Actual failover | Not triggered |
| Viewer response | 403 |

---

## 19. Investigation — Inspect CloudFront Origin Group

### Investigation 1 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

### Investigation 2 — Inspect Origin Groups

```bash
jq '.DistributionConfig.OriginGroups.Items' \
  evidence/distribution-investigation.json
```

### Investigation 3 — Inspect Failover Criteria

```bash
jq '.DistributionConfig.OriginGroups.Items[0].FailoverCriteria.StatusCodes' \
  evidence/distribution-investigation.json
```

Expected:

```json
{
  "Quantity": 4,
  "Items": [500, 502, 503, 504]
}
```

### Investigation 4 — Inspect Group Members

```bash
jq '.DistributionConfig.OriginGroups.Items[0].Members.Items' \
  evidence/distribution-investigation.json
```

Expected order:

```text
1. PRIMARY_ORIGIN
2. SECONDARY_ORIGIN
```

### Investigation 5 — Inspect Default Cache Behavior

```bash
jq -r \
  '.DistributionConfig.DefaultCacheBehavior.TargetOriginId' \
  evidence/distribution-investigation.json
```

Expected: `$ORIGIN_GROUP_ID`.

### Investigation 6 — Check Whether 403 Is Configured

```bash
jq -e '
  .DistributionConfig.OriginGroups.Items[0]
  .FailoverCriteria.StatusCodes.Items
  | index(403) != null
' evidence/distribution-investigation.json
```

Expected:

```text
false
```

### Investigation Conclusion

The origin group exists, and the default behavior targets it.

However, the group does not include the status code returned by the primary origin.

---

## 20. Investigation — Verify Primary and Secondary Origin Health

### Investigation 1 — Check Primary Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$PRIMARY_BUCKET"
```

Expected:

```text
NoSuchBucketPolicy
```

### Investigation 2 — Verify Primary Object

```bash
aws s3api head-object \
  --bucket "$PRIMARY_BUCKET" \
  --key status.json \
  > evidence/primary-object-investigation.json
```

### Investigation 3 — Verify Secondary Object

```bash
aws s3api head-object \
  --bucket "$SECONDARY_BUCKET" \
  --key status.json \
  > evidence/secondary-object-investigation.json
```

### Investigation 4 — Verify OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-investigation.json
```

Inspect:

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  SigningProtocol,
  SigningBehavior
}' evidence/oac-investigation.json
```

Expected:

```text
sigv4
always
```

### Investigation 5 — Inspect Secondary Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$SECONDARY_BUCKET" \
  --query Policy \
  --output text |
jq . > evidence/secondary-policy-investigation.json
```

### Investigation 6 — Verify Distribution ARN

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/secondary-policy-investigation.json
```

Expected: Your `$DIST_ARN`.

### Investigation Matrix

| Component | Finding | Status |
|---|---|---|
| Primary object | Exists | Healthy |
| Primary bucket policy | Missing | Failed |
| Secondary object | Exists | Healthy |
| Secondary bucket policy | Correct | Healthy |
| OAC | Enabled | Healthy |
| Origin group | Present | Healthy |
| Primary member ordering | Correct | Healthy |
| Failover codes | Missing 403 | Inadequate for injected fault |

### Final Investigation Conclusion

There are two distinct problems:

1. The primary S3 origin has lost CloudFront access authorization.
2. CloudFront is not configured to treat the resulting 403 as a failover condition.

---

## 21. Root Cause Analysis — Five Whys

### Why 1 — Why Did Customers Receive HTTP 403?

The primary S3 origin denied the CloudFront request.

### Why 2 — Why Did the Primary Origin Deny Access?

The S3 bucket policy authorizing CloudFront had been deleted.

### Why 3 — Why Did CloudFront Not Use the Backup Origin?

HTTP 403 was not included in the origin group's failover criteria.

### Why 4 — Why Didn't the Existing High-Availability Configuration Recover the Request?

The configured origin group handled selected server errors but did not handle the simulated permission failure.

### Why 5 — How Can This Type of Incident Be Prevented?

Use controlled infrastructure changes, validate origin permissions, test eligible failover conditions, monitor the actual origins, and periodically test recovery.

### Five Whys Summary

| Why | Finding |
|---|---|
| 1 | Viewer receives HTTP 403 |
| 2 | Primary S3 denies CloudFront |
| 3 | Bucket policy was removed |
| 4 | Failover criteria exclude 403 |
| 5 | Missing permission validation and failure testing |

### Root Cause Statement

The CloudFront distribution became unavailable because the primary S3 bucket lost the policy granting CloudFront permission to read objects.

The configured origin group did not fail over because HTTP 403 was not included in its failover criteria.

### Contributing Factors

- Accidental deletion of primary S3 bucket policy.
- Failover criteria not aligned with the simulated failure.
- Limited origin-level monitoring.
- Insufficient failure-injection testing.
- Assumption that configuring a backup guarantees automatic recovery.

### Root Cause Matrix

| Field | Finding |
|---|---|
| Primary failure | Missing S3 authorization |
| Primary status | 403 |
| Failover misconfiguration | 403 excluded |
| Backup health | Healthy |
| OAC | Healthy |
| Customer status | 403 |
| Immediate mitigation | Add 403 failover |
| Permanent remediation | Restore bucket policy |
| Preventive controls | Monitoring, testing, change validation |

---

## 22. Temporary Remediation — Enable 403 Failover

For this controlled lab, we will temporarily add HTTP 403 to the origin group's failover conditions.

This allows CloudFront to attempt the secondary origin when the primary returns 403.

### Step 1 — Retrieve Latest Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-failover-fix.json
```

### Step 2 — Extract Distribution ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-failover-fix.json)
```

### Step 3 — Generate Corrected Failover Criteria

```bash
jq '
  .DistributionConfig
  | .OriginGroups.Items[0].FailoverCriteria.StatusCodes = {
      Quantity: 5,
      Items: [403, 500, 502, 503, 504]
    }
' evidence/before-failover-fix.json \
  > configs/failover-403-enabled.json
```

### Step 4 — Validate JSON

```bash
jq empty configs/failover-403-enabled.json
```

### Step 5 — Inspect Updated Criteria

```bash
jq '.OriginGroups.Items[0].FailoverCriteria.StatusCodes' \
  configs/failover-403-enabled.json
```

Expected:

```json
{
  "Quantity": 5,
  "Items": [403, 500, 502, 503, 504]
}
```

### Step 6 — Apply Distribution Update

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/failover-403-enabled.json \
  > evidence/failover-fix-update.json
```

### Step 7 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 8 — Verify Active Criteria

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.OriginGroups.Items[0].FailoverCriteria.StatusCodes.Items' \
  --output json
```

Expected:

```json
[
  403,
  500,
  502,
  503,
  504
]
```

### Important

CloudFront distribution changes require the latest ETag.

An outdated ETag may cause an update conflict.

Also, this 403 failover change is a temporary availability demonstration.

Do not automatically adopt it as a permanent production security policy.

---

## 23. Verify Failover to the Secondary Origin

The primary bucket policy is still missing.

However, the origin group now recognizes HTTP 403 as a failover condition.

### Step 1 — Request CloudFront Content

```bash
curl -sS \
  -D evidence/failover-headers.txt \
  -o evidence/failover-body.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/status.json"
```

Expected:

```text
HTTP 200
```

### Step 2 — Inspect Content

```bash
jq . evidence/failover-body.json
```

Expected:

```json
{
  "application": "CloudFront Lab 12",
  "origin": "SECONDARY_ORIGIN",
  "role": "backup",
  "version": "1.0",
  "status": "standby",
  "message": "Served from secondary S3 origin after failover"
}
```

### Step 3 — Prove Backup Origin Selection

```bash
jq -e \
  '.origin == "SECONDARY_ORIGIN" and .role == "backup"' \
  evidence/failover-body.json
```

Expected:

```text
true
```

### Step 4 — Record Failover HTTP Status

```bash
export FAILOVER_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/status.json")
```

### Step 5 — Verify Recovery Through Backup

```bash
test "$FAILOVER_STATUS" = "200" \
  && echo "SECONDARY ORIGIN FAILOVER VERIFIED"
```

### Troubleshooting Cached Errors

If CloudFront continues returning the previous 403 immediately after deployment, verify the deployed failover configuration.

CloudFront can cache S3-origin error responses for a minimum of one second, even when the error caching minimum is configured as zero.

Recheck the response after that cache duration.

```bash
sleep 2

curl -sS \
  -o evidence/failover-retry.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/status.json"
```

Inspect:

```bash
jq -r '.origin' \
  evidence/failover-retry.json
```

Expected:

```text
SECONDARY_ORIGIN
```

### Failover Matrix

| Component | Expected |
|---|---|
| Primary bucket policy | Missing |
| Primary HTTP response | 403 |
| 403 configured for failover | Yes |
| Secondary bucket policy | Healthy |
| Secondary content | Available |
| CloudFront viewer response | 200 |
| Response origin | SECONDARY_ORIGIN |

### Important

This demonstrates successful origin failover.

It does not mean the primary origin has recovered.

---

## 24. Permanent Remediation — Restore Primary S3 Access

The actual primary-origin problem is the missing bucket policy.

Now we will restore the policy.

### Step 1 — Inspect Saved Primary Policy

```bash
jq . configs/primary-bucket-policy.json
```

### Step 2 — Restore Primary Bucket Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$PRIMARY_BUCKET" \
  --policy file://configs/primary-bucket-policy.json
```

### Step 3 — Verify Restored Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$PRIMARY_BUCKET" \
  --query Policy \
  --output text |
jq . > evidence/primary-policy-restored.json
```

### Step 4 — Verify Distribution ARN

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/primary-policy-restored.json
```

Expected: Your `$DIST_ARN`.

### Step 5 — Request Content Again

```bash
curl -sS \
  -D evidence/primary-recovery-headers.txt \
  -o evidence/primary-recovery-body.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/status.json"
```

Expected:

```text
HTTP 200
```

### Step 6 — Inspect Origin

```bash
jq -r '.origin' \
  evidence/primary-recovery-body.json
```

Expected:

```text
PRIMARY_ORIGIN
```

### Step 7 — Verify Primary Recovery

```bash
jq -e \
  '.origin == "PRIMARY_ORIGIN" and .role == "primary"' \
  evidence/primary-recovery-body.json
```

Expected:

```text
true
```

### Why CloudFront Returns to Primary

CloudFront origin failover does not permanently move the distribution to the secondary origin.

For eligible new origin requests, CloudFront normally attempts the primary first.

Once the primary returns HTTP 200 again, CloudFront serves primary content without requiring manual traffic switching.

### Recovery Matrix

| Stage | HTTP | Response Origin |
|---|---|---|
| Healthy baseline | 200 | PRIMARY_ORIGIN |
| Primary permission failure | 403 | Error |
| Temporary failover | 200 | SECONDARY_ORIGIN |
| Primary policy restored | 200 | PRIMARY_ORIGIN |

---

## 25. Restore Production-Style Failover Criteria

We will remove the temporary 403 condition from the origin group.

The final configuration will use:

```text
500, 502, 503, 504
```

### Step 1 — Retrieve Latest Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-criteria-restore.json
```

### Step 2 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-criteria-restore.json)
```

### Step 3 — Generate Final Failover Configuration

```bash
jq '
  .DistributionConfig
  | .OriginGroups.Items[0].FailoverCriteria.StatusCodes = {
      Quantity: 4,
      Items: [500, 502, 503, 504]
    }
' evidence/before-criteria-restore.json \
  > configs/failover-final.json
```

### Step 4 — Verify JSON

```bash
jq empty configs/failover-final.json
```

### Step 5 — Apply Final Configuration

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/failover-final.json \
  > evidence/final-criteria-update.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 7 — Verify Final Status Codes

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.OriginGroups.Items[0].FailoverCriteria.StatusCodes.Items' \
  --output json
```

Expected:

```json
[
  500,
  502,
  503,
  504
]
```

### Step 8 — Verify Primary Content

```bash
curl -fsS \
  -o evidence/final-primary.json \
  "https://${CF_DOMAIN}/status.json"
```

```bash
jq -e \
  '.origin == "PRIMARY_ORIGIN"' \
  evidence/final-primary.json
```

Expected:

```text
true
```

### Security Explanation

Failover for 403 is not universally inappropriate.

However, it must be intentionally configured.

For this simulated permission error, restoring the primary authorization is the permanent solution.

We remove temporary 403 failover to avoid unintentionally masking future access-control failures.

---

## 26. Final Verification and Incident Evidence

### Verification 1 — Capture Final HTTP Status

```bash
export FINAL_STATUS=$(curl -sS \
  -o evidence/final-response.json \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/status.json")
```

### Verification 2 — Verify HTTP 200 and Primary Content

```bash
if [[ "$FINAL_STATUS" == "200" ]] && \
   jq -e '.origin == "PRIMARY_ORIGIN"' \
     evidence/final-response.json >/dev/null
then
  echo "ORIGIN FAILOVER INCIDENT RESOLVED"
else
  echo "VERIFICATION FAILED - INVESTIGATE"
fi
```

### Verification 3 — Verify Both Bucket Policies

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  echo "Checking: $BUCKET"

  aws s3api get-bucket-policy \
    --bucket "$BUCKET" \
    --query Policy \
    --output text |
  jq -r '.Statement[].Action'
done
```

Expected for each bucket:

```text
s3:GetObject
```

### Verification 4 — Verify Final Origin Group

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/final-distribution.json
```

```bash
jq '.DistributionConfig.OriginGroups.Items[0] | {
  Id,
  Members,
  FailoverCriteria
}' evidence/final-distribution.json
```

### Verification 5 — Confirm the Default Behavior Uses the Group

```bash
jq -r \
  '.DistributionConfig.DefaultCacheBehavior.TargetOriginId' \
  evidence/final-distribution.json
```

Expected: Your `$ORIGIN_GROUP_ID`.

### Verification 6 — Verify Anonymous S3 Access Remains Denied

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  curl -sS \
    -o /dev/null \
    -w "${BUCKET}: HTTP %{http_code}\n" \
    "https://${BUCKET}.s3.${AWS_REGION}.amazonaws.com/status.json"
done
```

Expected: HTTP 403 for both buckets.

### Verification 7 — Record Recovery Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-recovery.txt
```

### Verification 8 — Create Incident Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg distribution "$DIST_ID" \
  --arg group "$ORIGIN_GROUP_ID" \
  --arg primary "$PRIMARY_ORIGIN_ID" \
  --arg secondary "$SECONDARY_ORIGIN_ID" \
  --arg failed "$FAILED_STATUS" \
  --arg failover "$FAILOVER_STATUS" \
  --arg final "$FINAL_STATUS" '{
    IncidentId: $incident,
    Scenario: "CloudFront Origin Failover Troubleshooting",
    DistributionId: $distribution,
    OriginGroupId: $group,
    PrimaryOriginId: $primary,
    SecondaryOriginId: $secondary,
    PrimaryFailure: "Missing CloudFront S3 bucket permission",
    InitialFailoverFailure: "HTTP 403 excluded from failover criteria",
    FaultHTTPStatus: $failed,
    BackupHTTPStatus: $failover,
    RecoveredHTTPStatus: $final,
    TemporaryMitigation: "Enable 403 failover",
    PrimaryRemediation: "Restore primary bucket policy",
    FinalFailoverCodes: [500, 502, 503, 504],
    ExpectedFinalOrigin: "PRIMARY_ORIGIN",
    Security: "Private S3 with OAC"
  }' > evidence/incident-summary.json
```

### Verification 9 — Inspect Incident Summary

```bash
jq . evidence/incident-summary.json
```

### Final Verification Matrix

| Component | Expected |
|---|---|
| CloudFront | Deployed |
| Origin group | Correct |
| Primary bucket policy | Restored |
| Secondary bucket policy | Healthy |
| OAC | Enabled |
| Default behavior | Targets origin group |
| HTTP response | 200 |
| Origin content | PRIMARY_ORIGIN |
| Final failover codes | 500, 502, 503, 504 |
| S3 public access | Denied |

---

## 27. CloudWatch Monitoring, Metrics, and Production Observability

### Step 1 — Configure Monitoring Window

```bash
export START_TIME=$(date -u -d '60 minutes ago' \
  '+%Y-%m-%dT%H:%M:%SZ')

export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

### Step 2 — Retrieve CloudFront Request Metrics

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/CloudFront \
  --metric-name Requests \
  --dimensions \
    Name=DistributionId,Value="$DIST_ID" \
    Name=Region,Value=Global \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Sum \
  --region us-east-1 \
  > evidence/cloudfront-requests.json
```

### Step 3 — Retrieve 4xx Error Rate

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/CloudFront \
  --metric-name 4xxErrorRate \
  --dimensions \
    Name=DistributionId,Value="$DIST_ID" \
    Name=Region,Value=Global \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Average \
  --region us-east-1 \
  > evidence/cloudfront-4xx.json
```

### Step 4 — Retrieve 5xx Error Rate

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/CloudFront \
  --metric-name 5xxErrorRate \
  --dimensions \
    Name=DistributionId,Value="$DIST_ID" \
    Name=Region,Value=Global \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Average \
  --region us-east-1 \
  > evidence/cloudfront-5xx.json
```

### Step 5 — Inspect Datapoints

```bash
jq '.Datapoints' evidence/cloudfront-requests.json
```

```bash
jq '.Datapoints' evidence/cloudfront-4xx.json
```

```bash
jq '.Datapoints' evidence/cloudfront-5xx.json
```

### Monitoring Limitations

A successful failover returns HTTP 200 even though the primary origin failed.

Therefore, CloudFront-wide success metrics alone may not reveal the primary-origin problem.

### Recommended Production Monitoring

| Signal | Purpose |
|---|---|
| CloudFront 4xxErrorRate | Detect viewer-facing 4xx responses |
| CloudFront 5xxErrorRate | Detect viewer-facing server errors |
| CloudFront Requests | Monitor traffic volume |
| CloudFront access logs | Investigate request-level outcomes |
| Primary-origin health checks | Detect primary failures |
| Secondary-origin health checks | Verify backup readiness |
| Origin-specific content checks | Identify which origin served the response |
| CloudTrail | Audit CloudFront and S3 configuration changes |
| Deployment smoke tests | Validate configuration after changes |
| Application monitoring | Detect incorrect or stale backup content |

### Important

CloudWatch metrics can be delayed.

Do not invent metric results when no datapoints are available.

For this lab, the JSON `origin` marker is the strongest evidence of primary versus secondary selection.

---

## 28. Cloud Security, High Availability, Disaster Recovery, and FinOps

### 28.1 Security Considerations

Origin failover should preserve security, not bypass it.

Both origins must enforce compatible authorization and data-access rules.

### Required Controls

| Control | Primary | Secondary |
|---|---|---|
| S3 private bucket | Yes | Yes |
| Block Public Access | Enabled | Enabled |
| OAC | Enabled | Enabled |
| Distribution-specific policy | Required | Required |
| HTTPS viewer access | Required | Required |
| Correct content | Required | Required |
| Monitoring | Recommended | Recommended |

### 28.2 Why 403 Failover Requires Review

HTTP 403 can represent:

- Missing S3 permission.
- Explicit access denial.
- An application authorization decision.
- An access-control policy failure.
- An incorrectly configured origin.

Failing over on 403 could result in the backup serving content that the primary intentionally denied.

For sensitive workloads, ensure both origins apply the same authorization model.

### 28.3 High Availability vs. Disaster Recovery

| Feature | Origin Failover | Disaster Recovery |
|---|---|---|
| Main objective | Maintain availability | Recover from major failures |
| Typical trigger | Primary origin failure | Regional or system outage |
| Backup location | May be same Region | Often separate Region |
| Data replication | Not automatic | Must be designed |
| Application state | Not automatically replicated | Requires dedicated strategy |
| Recovery testing | Required | Required |

### 28.4 Important Limitation

This lab creates both S3 buckets in `us-east-1`.

Therefore, it does not provide true multi-Region resilience.

For production multi-Region recovery, consider:

- Independent regional origins.
- S3 Cross-Region Replication when appropriate.
- Consistent object versioning.
- Regional dependency analysis.
- Application state replication.
- Recovery point objectives.
- Recovery time objectives.
- Automated recovery testing.

### 28.5 Production Preventive Controls

1. Use infrastructure as code for CloudFront configurations.
2. Review origin group member order.
3. Verify every cache behavior targets the intended origin group.
4. Choose failover codes based on actual application requirements.
5. Validate both S3 bucket policies.
6. Monitor origin health independently.
7. Test primary failure scenarios.
8. Test backup responses.
9. Test return-to-primary behavior.
10. Review permission and distribution changes in CloudTrail.
11. Protect backup origins using the same security controls.
12. Test recovery procedures regularly.

### 28.6 FinOps Considerations

| Resource | Potential Cost |
|---|---|
| CloudFront | Requests and data transfer |
| Primary S3 bucket | Storage and requests |
| Secondary S3 bucket | Storage and requests |
| Origin Access Control | No separate OAC charge |
| Origin group configuration | No separate configuration charge |
| CloudWatch | Monitoring charges where applicable |
| CloudFront logging | Optional logging and storage charges |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

### 28.7 Cost Implications of Failover

CloudFront may need to request content from both origins during an eligible primary failure.

This can increase origin request counts.

Using `CachingDisabled` also increases origin traffic compared with an appropriate production caching strategy.

This setting is suitable for our troubleshooting exercise but is not automatically the best choice for production static content.

---

## 29. Thorough AWS Cleanup

Delete only the resources created for Lab 12.

### Step 1 — Restore Environment

```bash
cd ~/aws-cloudfront-troubleshooting-labs/12-cloudfront-origin-failover

source ./lab12-resources.env
source ./lab12-tools.sh

export AWS_PAGER=""
```

### Step 2 — Verify Resource Identifiers

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Primary Bucket: $PRIMARY_BUCKET"
echo "Secondary Bucket: $SECONDARY_BUCKET"
```

Both bucket names should begin with `cf012-`.

### Step 3 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

### Step 4 — Extract Distribution ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### Step 5 — Generate Disabled Configuration

```bash
jq '.DistributionConfig | .Enabled = false' \
  evidence/distribution-before-cleanup.json \
  > configs/distribution-disabled.json
```

### Step 6 — Disable Distribution

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-disabled.json \
  > evidence/distribution-disabled.json
```

### Step 7 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 8 — Verify Disabled State

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.[Status,DistributionConfig.Enabled]' \
  --output text
```

Expected:

```text
Deployed    False
```

### Step 9 — Retrieve Latest ETag

```bash
export DELETE_ETAG=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query ETag \
  --output text)
```

### Step 10 — Delete CloudFront Distribution

```bash
aws cloudfront delete-distribution \
  --id "$DIST_ID" \
  --if-match "$DELETE_ETAG"
```

### Step 11 — Verify Distribution Deletion

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID'].Id"
```

Expected after the deletion is reflected:

```json
[]
```

### Step 12 — Retrieve OAC ETag

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

### Step 13 — Delete OAC

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

If AWS reports that the OAC remains in use, verify that the distribution is fully deleted before retrying.

### Step 14 — Review S3 Objects

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  echo "Bucket: $BUCKET"

  aws s3 ls "s3://${BUCKET}/" \
    --recursive
done
```

### Step 15 — Delete S3 Objects

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  aws s3 rm "s3://${BUCKET}/" \
    --recursive
done
```

### Step 16 — Delete Remaining Bucket Policies

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  if aws s3api get-bucket-policy \
      --bucket "$BUCKET" >/dev/null 2>&1
  then
    aws s3api delete-bucket-policy \
      --bucket "$BUCKET"
  fi
done
```

### Step 17 — Delete Both Buckets

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  aws s3api delete-bucket \
    --bucket "$BUCKET" \
    --region "$AWS_REGION"
done
```

### Step 18 — Verify Bucket Deletion

```bash
for BUCKET in "$PRIMARY_BUCKET" "$SECONDARY_BUCKET"
do
  echo "Checking: $BUCKET"

  aws s3api head-bucket \
    --bucket "$BUCKET"
done
```

Expected: Both buckets no longer exist or are unavailable.

This assumes S3 Versioning was not enabled.

### Step 19 — Verify No Lab Distribution Remains

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID']"
```

Expected:

```json
[]
```

### Final Cleanup Matrix

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| Origin group | Removed with distribution |
| Origin Access Control | Deleted |
| Primary S3 bucket | Deleted |
| Secondary S3 bucket | Deleted |
| S3 objects | Deleted |
| S3 bucket policies | Removed |
| Production resources | Unchanged |
| Local incident evidence | Retained privately |
| Generated AWS configurations | Excluded from Git |

---

## 30. Interview Preparation, Lessons Learned, and Final Outcome

### Interview Questions and Answers

#### Question 1 — What is CloudFront origin failover?

CloudFront origin failover automatically attempts a secondary origin when the primary encounters an eligible failure that matches the configured origin-group behavior.

#### Question 2 — What is an origin group?

An origin group contains a primary origin and a secondary origin with rules defining when CloudFront can attempt the secondary.

#### Question 3 — Does CloudFront fail over for every HTTP error?

No.

CloudFront uses the configured and supported status codes and other eligible origin failure conditions.

#### Question 4 — Why didn't CloudFront fail over initially in this lab?

The primary returned HTTP 403, but the origin group included only 500, 502, 503, and 504.

#### Question 5 — What is TargetOriginId?

The identifier of the origin or origin group selected by a cache behavior.

#### Question 6 — Why must the cache behavior reference the origin group?

If a behavior references an individual origin, it does not use the origin group's failover configuration.

#### Question 7 — What HTTP methods support origin failover?

GET and HEAD, plus OPTIONS when properly configured in cached HTTP methods.

Standard origin-group failover does not apply to POST, PUT, PATCH, or DELETE.

#### Question 8 — Does CloudFront permanently switch to the secondary origin?

No.

For eligible new origin requests, CloudFront generally attempts the primary again.

#### Question 9 — Why can a private S3 origin return HTTP 403 when the object exists?

CloudFront may lack permission to retrieve the object due to an incorrect or missing bucket policy.

#### Question 10 — What is OAC?

Origin Access Control enables CloudFront to authenticate requests to supported origins such as private Amazon S3 buckets.

#### Question 11 — Why might enabling HTTP 403 failover create a security risk?

403 can represent an intentional access denial. A backup with different authorization rules may incorrectly serve content denied by the primary.

#### Question 12 — What happens when the secondary origin also fails?

CloudFront returns the secondary origin's error response or an applicable configured custom error response.

#### Question 13 — How is CloudFront origin failover different from Route 53 DNS failover?

CloudFront origin failover chooses between origins inside a CloudFront distribution.

Route 53 failover changes DNS routing responses based on its routing and health-check configuration.

#### Question 14 — Does an origin group automatically replicate S3 objects?

No.

Both origins must contain the required content. Replication and consistency must be designed separately.

#### Question 15 — Does this lab provide multi-Region disaster recovery?

No.

Both origins are located in `us-east-1`, so the lab demonstrates origin failover but not Regional isolation.

#### Question 16 — Why did we use CachingDisabled?

To ensure our troubleshooting tests exercised the origin rather than relying on previously cached successful responses.

#### Question 17 — Can CloudFront still cache S3 error responses when ErrorCachingMinTTL is zero?

Yes.

S3-origin errors can have a minimum error-caching duration of one second.

#### Question 18 — Why is CloudWatch monitoring alone insufficient to confirm origin health?

A successful failover can return HTTP 200 even when the primary origin is failing.

Origin-specific health checks and content validation provide additional evidence.

#### Question 19 — What is the difference between high availability and disaster recovery?

High availability focuses on minimizing downtime during failures.

Disaster recovery focuses on restoring services after larger disruptions, often involving regional isolation, data replication, and defined recovery objectives.

#### Question 20 — How Would You Explain Lab 12 in an Interview?

I deployed an Amazon CloudFront distribution containing an origin group with two private S3 origins protected by Origin Access Control.

I configured the primary origin for normal production content and the secondary origin as a backup.

Initially, CloudFront served HTTP 200 with content from the primary.

I then simulated an authorization failure by deleting the primary S3 bucket policy.

CloudFront started returning HTTP 403.

Although the backup origin was healthy, CloudFront did not fail over because 403 was not included in the origin group's configured status codes.

I investigated the CloudFront distribution, origin group membership, default cache behavior, failover criteria, bucket policies, OAC, and object availability.

I identified two problems: the primary S3 permission failure and the absence of HTTP 403 from the failover criteria.

For temporary mitigation, I added 403 to the origin-group failover conditions and verified that CloudFront served HTTP 200 with content from the secondary origin.

Then I restored the primary bucket policy and confirmed CloudFront returned to the primary.

Finally, I removed the temporary 403 failover condition, restored the original 5xx-based configuration, validated both S3 security controls, and deleted all temporary resources.

This exercise demonstrated high-availability architecture, CloudFront origin group troubleshooting, AWS CLI automation, secure S3 authorization, root cause analysis, and controlled recovery testing.

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Create Primary and Secondary S3 Origins] --> B[Configure OAC]
    B --> C[Create CloudFront Origin Group]
    C --> D[Verify Primary HTTP 200]
    D --> E[Remove Primary Bucket Policy]
    E --> F[Primary Returns HTTP 403]
    F --> G[Failover Does Not Occur]
    G --> H[Investigate Origin Group]
    H --> I[Identify Missing 403 Criteria]
    I --> J[Temporarily Add 403 Failover]
    J --> K[Verify Secondary HTTP 200]
    K --> L[Restore Primary Bucket Policy]
    L --> M[Verify Primary HTTP 200]
    M --> N[Restore Original 5xx Criteria]
    N --> O[Final Security Verification]
    O --> P[Cleanup AWS Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | High-availability CDN design |
| CloudFront | Origin groups |
| CloudFront | Primary and secondary origin configuration |
| CloudFront | Failover criteria |
| CloudFront | Cache behavior routing |
| Amazon S3 | Private origin management |
| Cloud Security | Origin access authorization |
| AWS IAM | Resource-based access policies |
| OAC | SigV4 authentication |
| AWS CLI | Infrastructure configuration |
| Linux | Bash, curl, jq |
| Incident Response | Controlled fault injection |
| Troubleshooting | HTTP 403 investigation |
| Root Cause Analysis | Five Whys |
| CloudWatch | Request and error monitoring |
| Disaster Recovery | Recovery concepts |
| FinOps | Resource cleanup |

### Lessons Learned

- An origin group requires a primary and secondary origin.
- The primary origin is normally attempted first.
- Failover occurs only for eligible failure conditions.
- A backup origin does not guarantee automatic recovery.
- Cache behaviors must reference the origin group.
- HTTP 403 can indicate a private S3 permission failure.
- Missing bucket policies can block CloudFront OAC requests.
- Failover status codes must match the intended recovery conditions.
- HTTP 403 failover requires security review.
- Successful failover can return HTTP 200 even when the primary is unhealthy.
- CloudFront does not permanently switch to secondary.
- Returning to primary generally happens automatically for eligible new origin requests.
- S3-origin error caching can affect troubleshooting.
- CachingDisabled is useful for isolated failover tests.
- Secondary origins need appropriate content and permissions.
- Origin failover does not automatically provide data replication.
- Two S3 buckets in one Region do not provide multi-Region disaster recovery.
- Monitoring should include origin-level checks, not only viewer HTTP status.
- Recovery should preserve private S3 access.
- Temporary infrastructure should be removed after the lab.

### Final Incident Resolution Matrix

| Field | Expected Resolution |
|---|---|
| Incident ID | INC-CF-012 |
| Original Symptom | HTTP 403 |
| Primary Failure | Missing S3 Bucket Policy |
| Failover Problem | 403 Not Configured |
| Primary Status During Fault | 403 |
| Secondary Status After Mitigation | 200 |
| Temporary Mitigation | Enable 403 Failover |
| Permanent Remediation | Restore Primary Bucket Policy |
| Final Status | 200 |
| Final Origin | PRIMARY_ORIGIN |
| Final Failover Codes | 500, 502, 503, 504 |
| OAC | Enabled |
| S3 Public Access | Blocked |
| Preventive Controls | Monitoring, Configuration Validation, Recovery Testing |
| Cleanup | CloudFront, OAC, and S3 Deleted |

### Final Outcome

This lab demonstrates how a CloudFront origin group can fail to provide the expected availability when the primary origin's actual failure response does not match the configured failover criteria.

Successful completion requires creating two private S3 origins, configuring an origin group, verifying healthy primary delivery, simulating a primary permission failure, investigating why secondary failover does not occur, temporarily enabling failover for the observed error, validating secondary-origin responses, restoring the primary, and returning the distribution to its original failover policy.

The troubleshooting methodology applies to high-availability content delivery, multi-origin applications, private S3 architectures, incident response, and Cloud Security Engineering operations.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [Optimize High Availability with CloudFront Origin Failover](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/high_availability_origin_failover.html)
- [CloudFront Request and Response Behavior for Origin Groups](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/RequestAndResponseBehaviorOriginGroups.html)
- [CloudFront OriginGroup API](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_OriginGroup.html)
- [CloudFront OriginGroupFailoverCriteria API](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_OriginGroupFailoverCriteria.html)
- [CloudFront Origin Group Members API](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_OriginGroupMembers.html)
- [CloudFront HTTP Error Handling](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HTTPStatusCodes.html)
- [CloudFront Error Caching Duration](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/custom-error-pages-expiration.html)
- [Restrict S3 Origin Access Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [AWS CLI — Create Distribution](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/create-distribution.html)
- [AWS CLI — Update Distribution](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/update-distribution.html)
- [AWS CLI — Get Distribution Config](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/get-distribution-config.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 12 — Amazon CloudFront Origin Failover Troubleshooting**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting