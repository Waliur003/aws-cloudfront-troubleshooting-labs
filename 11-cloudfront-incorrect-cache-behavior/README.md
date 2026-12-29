# Lab 11 — Amazon CloudFront Incorrect Cache Behavior

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront application failure caused by incorrectly configured cache behaviors.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, APIs, application assets, and other content through globally distributed edge locations.

A CloudFront distribution can have multiple origins and multiple cache behaviors.

Cache behaviors determine how CloudFront handles requests based on properties such as:

- Request path.
- Target origin.
- Cache policy.
- Origin request policy.
- Viewer protocol policy.
- Allowed HTTP methods.
- Signed URL requirements.
- Edge function associations.
- Other request-handling and security settings.

An incorrectly configured cache behavior can cause CloudFront to route requests to the wrong origin.

Unlike an ordinary HTTP 403 or 502 error, CloudFront may still return:

```http
HTTP/2 200 OK
```

However, the response body may contain incorrect application data.

This is particularly dangerous because HTTP availability monitoring may report that the application is healthy.

Common causes of incorrect CloudFront cache behavior include:

- Incorrect `TargetOriginId`.
- Incorrect `PathPattern`.
- Incorrect cache behavior ordering.
- Overly broad wildcard path patterns.
- Missing ordered cache behaviors.
- Requests falling back to the default cache behavior.
- Incorrect cache policy.
- Incorrect origin request policy.
- Missing forwarded query strings.
- Missing required cookies or headers.
- Incorrect allowed HTTP methods.
- Incorrect viewer protocol policy.
- Incorrect signed URL configuration.
- Incorrect origin associations.
- Cached responses masking configuration changes.

This lab focuses on two production-oriented failures:

**Fault 1 — Incorrect TargetOriginId**

The `/app/*` cache behavior matches correctly but forwards requests to the wrong S3 origin.

**Fault 2 — Incorrect PathPattern**

The cache behavior targets the correct origin but uses an incorrect path pattern. Consequently, CloudFront falls back to its default cache behavior.

The lab creates two private Amazon S3 buckets:

1. Default website origin.
2. Application configuration origin.

Both origins contain an object named `app/config.json`, but their contents are intentionally different.

The correct origin returns:

```json
{
  "origin": "APP_ORIGIN",
  "feature_enabled": true
}
```

The incorrect origin returns:

```json
{
  "origin": "DEFAULT_ORIGIN",
  "feature_enabled": false
}
```

By placing distinguishable content at the same path in both origins, we can identify incorrect CloudFront routing even when the HTTP response is successful.

The lab uses CloudFront Origin Access Control (OAC) to authenticate requests to both private S3 origins.

We establish a healthy baseline, inject each fault, collect evidence, investigate the root cause, apply remediation, verify recovery, examine security implications, and safely delete the temporary AWS resources.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-011 |
| Incident Title | CloudFront Incorrect Cache Behavior |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch, CloudTrail |
| Category | Content Delivery |
| Subcategory | Cache Behavior and Origin Routing |
| Severity | SEV-2 — Incorrect Application Content |
| Difficulty | Intermediate–Advanced |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| AWS Region | us-east-1 |
| Origin Architecture | Two Private S3 Origins |
| Origin Authentication | CloudFront OAC |
| Signing Protocol | SigV4 |
| Default Origin | DEFAULT_ORIGIN |
| Application Origin | APP_ORIGIN |
| Intended Path Pattern | `/app/*` |
| Cache Policy | Managed-CachingDisabled |
| Expected HTTP Status | 200 |
| Fault 1 | Incorrect TargetOriginId |
| Fault 2 | Incorrect PathPattern |
| Primary Symptom | HTTP 200 with Incorrect Content |
| Root Cause | Misconfigured Cache Behavior Routing |
| Remediation | Restore TargetOriginId and PathPattern |
| Expected Recovery | HTTP 200 with Correct Origin Content |
| Incident Type | Controlled Fault Injection |
| Cleanup | Delete CloudFront, OAC, and Two S3 Buckets |

### Incident Classification

**Primary failure:** Application requests are routed to the wrong origin.

**Application impact:** Customers receive incorrect application configuration.

**HTTP-level impact:** Requests may continue returning HTTP 200.

**Security concern:** Incorrect behavior routing can bypass origin-specific controls or expose unintended content.

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront cache behaviors.
- Understand default cache behavior.
- Understand ordered cache behaviors.
- Understand CloudFront path pattern matching.
- Understand cache behavior evaluation order.
- Understand TargetOriginId.
- Understand origin routing.
- Understand multiple origins in one distribution.
- Create two private Amazon S3 buckets.
- Configure one OAC for two S3 origins.
- Configure distribution-specific S3 bucket policies.
- Create a CloudFront distribution using AWS CLI.
- Configure an ordered `/app/*` cache behavior.
- Configure a default cache behavior.
- Verify healthy multi-origin routing.
- Reproduce an incorrect target origin.
- Reproduce an incorrect path pattern.
- Investigate HTTP 200 responses containing wrong data.
- Analyze CloudFront distribution JSON.
- Compare CloudFront responses with S3 origin objects.
- Understand default behavior fallback.
- Understand the difference between cache policy and cache behavior.
- Inspect the managed CachingDisabled policy.
- Update CloudFront distributions using ETags.
- Restore correct origin routing.
- Verify application content, not only HTTP status.
- Understand cache behavior security implications.
- Analyze CloudWatch monitoring limitations.
- Perform Five Whys root cause analysis.
- Apply cloud security best practices.
- Remove temporary AWS infrastructure.
- Prepare for Cloud Engineering and Cloud Security interviews.

---

## 03. Production Incident Scenario

A company delivers its customer-facing website through Amazon CloudFront.

The website consists of two components.

The default origin serves general website content.

The application origin serves configuration files required by the frontend application.

### Application Architecture

```text
CloudFront Distribution
│
├── Default Cache Behavior
│   └── Default S3 Origin
│       └── health.txt
│
└── Ordered Cache Behavior: /app/*
    └── Application S3 Origin
        ├── app/config.json
        └── app/feature.json
```

### Expected Routing

| Request | Intended Origin | Expected Content |
|---|---|---|
| `/health.txt` | Default origin | DEFAULT_ORIGIN |
| `/app/config.json` | Application origin | APP_ORIGIN |
| `/app/feature.json` | Application origin | APP_ORIGIN |

After a CloudFront configuration update, customers notice that an application feature is unexpectedly disabled.

The frontend retrieves:

```text
https://d123example.cloudfront.net/app/config.json
```

The request returns:

```http
HTTP/2 200 OK
```

However, the response contains:

```json
{
  "origin": "DEFAULT_ORIGIN",
  "feature_enabled": false
}
```

The correct response should contain:

```json
{
  "origin": "APP_ORIGIN",
  "feature_enabled": true
}
```

### Reported Symptoms

- CloudFront returns HTTP 200.
- Application configuration is incorrect.
- Feature flags contain unexpected values.
- Both S3 origins are available.
- The CloudFront distribution is deployed.
- OAC authentication is working.
- The application origin contains correct data.
- CloudFront serves data from the wrong S3 origin.

### Business Impact

- Application features become unavailable.
- Customers receive incorrect configurations.
- Frontend behavior changes unexpectedly.
- Health checks may continue passing.
- Incident detection becomes more difficult.
- Customer support cases may increase.
- Application functionality becomes inconsistent.

### Engineering Responsibility

The Cloud Engineer must determine whether the problem originates from:

- Wrong target origin.
- Wrong path pattern.
- Incorrect behavior priority.
- Default behavior fallback.
- Incorrect cache policy.
- Stale cached content.
- Incorrect origin request policy.
- Application deployment errors.
- Incorrect S3 object versions.
- Missing S3 permissions.

The objective is to identify the precise routing failure and restore correct application content.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Application Client] --> B[Amazon CloudFront]
    B --> C{Request Path}

    C -->|/app/*| D[Application Cache Behavior]
    C -->|Other Paths| E[Default Cache Behavior]

    D --> F[APP_ORIGIN]
    E --> G[DEFAULT_ORIGIN]

    F --> H[Private Application S3 Bucket]
    G --> I[Private Default S3 Bucket]

    H --> J[Correct App Configuration]
    I --> K[Website Content]

    J --> L[HTTP 200]
    K --> L
```

### Healthy Request Workflow

1. A customer sends an HTTPS request.
2. CloudFront receives the request.
3. CloudFront evaluates ordered cache behaviors.
4. Requests matching `/app/*` use the application behavior.
5. The behavior targets `APP_ORIGIN`.
6. CloudFront retrieves the application file from its S3 origin.
7. OAC signs the origin request.
8. S3 evaluates the distribution-specific bucket policy.
9. The correct object is returned.
10. CloudFront responds with HTTP 200 and the intended content.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront | Enabled |
| Default origin | DEFAULT_ORIGIN |
| Ordered path | /app/* |
| Ordered target | APP_ORIGIN |
| S3 buckets | Private |
| OAC | Enabled |
| Cache policy | CachingDisabled |
| Viewer protocol | Redirect to HTTPS |
| Application response | Correct JSON |

---

## 05. Faulty Architecture

### Fault 1 — Incorrect TargetOriginId

```mermaid
flowchart TD
    A[GET /app/config.json] --> B[CloudFront]
    B --> C[Path Matches /app/*]
    C --> D[Ordered Cache Behavior]
    D --> E[Incorrect TargetOriginId]
    E --> F[DEFAULT_ORIGIN]
    F --> G[Wrong app/config.json]
    G --> H[HTTP 200 with Wrong Content]
```

The path pattern matches correctly.

However, CloudFront forwards the request to the wrong origin.

### Fault 2 — Incorrect PathPattern

```mermaid
flowchart TD
    A[GET /app/config.json] --> B[CloudFront]
    B --> C{Matches /application/*?}
    C -->|No| D[Default Cache Behavior]
    D --> E[DEFAULT_ORIGIN]
    E --> F[Wrong app/config.json]
    F --> G[HTTP 200 with Wrong Content]
```

The ordered behavior targets the correct origin.

However, its path pattern does not match the requested URL.

CloudFront uses the default behavior.

### Fault Comparison

| Component | Healthy | Fault 1 | Fault 2 |
|---|---|---|---|
| PathPattern | /app/* | /app/* | /application/* |
| TargetOriginId | APP_ORIGIN | DEFAULT_ORIGIN | APP_ORIGIN |
| Matching behavior | Ordered | Ordered | Default |
| Response origin | APP_ORIGIN | DEFAULT_ORIGIN | DEFAULT_ORIGIN |
| HTTP status | 200 | 200 | 200 |
| Content | Correct | Incorrect | Incorrect |

---

## 06. Understanding CloudFront Cache Behaviors

A cache behavior defines how CloudFront processes requests.

CloudFront distributions have one default cache behavior and can have additional ordered cache behaviors.

### Default Cache Behavior

The default behavior handles requests that do not match any ordered cache behavior.

Conceptually:

```text
PathPattern = *
```

The default path pattern is managed by CloudFront and cannot be changed.

### Ordered Cache Behavior

An ordered cache behavior handles requests matching a specified pattern.

Examples:

```text
/app/*
/api/*
/images/*
/private/*
```

### Important Configuration Fields

| Field | Function |
|---|---|
| PathPattern | Matches viewer request paths |
| TargetOriginId | Selects destination origin |
| CachePolicyId | Controls caching and cache key |
| OriginRequestPolicyId | Controls additional values forwarded to origin |
| ViewerProtocolPolicy | Controls HTTP/HTTPS handling |
| AllowedMethods | Defines permitted HTTP methods |
| TrustedKeyGroups | Can restrict viewer access |
| FunctionAssociations | Associates CloudFront Functions |
| LambdaFunctionAssociations | Associates Lambda@Edge functions |

### Example

```text
Request:
GET /app/config.json

Matched Behavior:
/app/*

TargetOriginId:
S3-APP

Result:
Application S3 Origin
```

### Important

Cache behaviors are not limited to caching.

They also control routing and important security settings.

---

## 07. Understanding PathPattern, TargetOriginId, and Behavior Order

### PathPattern

`PathPattern` determines whether an ordered cache behavior applies to a request.

Example:

```text
/app/*
```

Matches:

```text
/app/config.json
/app/feature.json
/app/images/logo.png
```

Does not match:

```text
/application/config.json
/api/config.json
```

CloudFront supports wildcard characters in path patterns.

Path patterns are case-sensitive.

### TargetOriginId

`TargetOriginId` identifies the origin or origin group to which matching requests are routed.

Example:

```json
{
  "PathPattern": "/app/*",
  "TargetOriginId": "S3-APP"
}
```

### Behavior Order

CloudFront evaluates ordered cache behaviors in their configured order.

The first matching behavior is selected.

If none matches, CloudFront uses the default behavior.

### Example

| Priority | Pattern | Target |
|---|---|---|
| First | `/app/private/*` | Private origin |
| Second | `/app/*` | Application origin |
| Default | All remaining paths | Default origin |

If `/app/*` appears before `/app/private/*`, it may match requests before the more specific behavior can apply.

### Security Warning

Incorrect behavior ordering can affect security controls attached to individual behaviors.

For example, a path intended to require signed URLs may accidentally match a broader behavior that does not enforce that restriction.

---

## 08. Understanding Cache Policy vs. Cache Behavior

A cache behavior and a cache policy are different resources.

### Cache Behavior

Determines which settings apply to a request, including its destination origin.

### Cache Policy

Controls caching settings and components included in the cache key.

### Comparison

| Feature | Cache Behavior | Cache Policy |
|---|---|---|
| Select target origin | Yes | No |
| Match URL path | Yes | No |
| Control viewer protocol | Yes | No |
| Define cache TTL | Through associated policy | Yes |
| Define cache key headers | Through associated policy | Yes |
| Define cache key cookies | Through associated policy | Yes |
| Define cache key query strings | Through associated policy | Yes |
| Configure signed URL restrictions | Yes | No |

### Lab Cache Policy

```text
Managed-CachingDisabled
```

Policy ID:

```text
4135ea2d-6df8-44a3-9df3-4b5a84be39ad
```

Settings:

```text
MinTTL = 0
DefaultTTL = 0
MaxTTL = 0
```

### Why We Use It

We want to isolate request routing rather than investigate previously cached content.

This distinguishes Lab 11 from Lab 06, which focuses on cache expiration and invalidation.

---

## 09. Prerequisites and Safety

### Required Tools

- AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- Python 3.
- jq.
- curl.
- Git.

### Required AWS Permissions

| Service | Operations |
|---|---|
| STS | GetCallerIdentity |
| S3 | CreateBucket |
| S3 | PutBucketPublicAccessBlock |
| S3 | GetBucketPublicAccessBlock |
| S3 | PutBucketPolicy |
| S3 | GetBucketPolicy |
| S3 | HeadBucket, HeadObject |
| S3 | PutObject, GetObject |
| S3 | ListBucket, DeleteObject |
| S3 | DeleteBucketPolicy |
| S3 | DeleteBucket |
| CloudFront | CreateOriginAccessControl |
| CloudFront | GetOriginAccessControl |
| CloudFront | DeleteOriginAccessControl |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | GetCachePolicy |
| CloudFront | ListDistributions |
| CloudWatch | GetMetricStatistics |

### Safety Requirements

- Use an authorized AWS sandbox.
- Create new resources exclusively for Lab 11.
- Never inject faults into a production distribution.
- Use synthetic content in both S3 buckets.
- Keep S3 Block Public Access enabled.
- Restrict origin access using OAC.
- Do not store customer information in the wrong-origin test objects.
- Save investigation evidence locally.
- Do not commit AWS credentials.
- Delete temporary resources after testing.

---

## 10. Prepare WSL2 Ubuntu and Configure Variables

### Step 1 — Install Tools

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

### Step 6 — Configure Lab Variables

```bash
export INCIDENT_ID="INC-CF-011"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export DEFAULT_BUCKET="cf011-default-${ACCOUNT_ID}-${LAB_SUFFIX}"

export APP_BUCKET="cf011-app-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf011-oac-${LAB_SUFFIX}"

export DEFAULT_ORIGIN_ID="S3-DEFAULT-${LAB_SUFFIX}"

export APP_ORIGIN_ID="S3-APP-${LAB_SUFFIX}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

export APP_PATTERN="/app/*"
```

### Step 7 — Verify

```bash
echo "Incident: $INCIDENT_ID"
echo "Default Bucket: $DEFAULT_BUCKET"
echo "Application Bucket: $APP_BUCKET"
echo "Default Origin ID: $DEFAULT_ORIGIN_ID"
echo "Application Origin ID: $APP_ORIGIN_ID"
echo "Path Pattern: $APP_PATTERN"
```

---

## 11. Create the Lab Directory and Environment Helper

### Step 1 — Create Directories

```bash
cd ~/aws-cloudfront-troubleshooting-labs

mkdir -p 11-cloudfront-incorrect-cache-behavior

cd 11-cloudfront-incorrect-cache-behavior

mkdir -p \
  site/default/app \
  site/app/app \
  configs \
  evidence
```

### Step 2 — Create `.gitignore`

```bash
cat > .gitignore <<'EOF'
# Generated AWS configuration
configs/

# Investigation evidence
evidence/

# Local resource identifiers
lab11-resources.env

# Sensitive files
.env
.env.*
*.pem
*.key
.aws/

# Temporary files
*.log
*.tmp
EOF
```

### Step 3 — Create Environment Helper

```bash
cat > lab11-tools.sh <<'BASH'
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
BASH
```

### Step 4 — Load Helper

```bash
source ./lab11-tools.sh
```

### Step 5 — Save Environment

```bash
save_lab_env

chmod 600 lab11-resources.env
```

### Restore Variables in Another Terminal

```bash
cd ~/aws-cloudfront-troubleshooting-labs/11-cloudfront-incorrect-cache-behavior

source ./lab11-resources.env
source ./lab11-tools.sh

export AWS_PAGER=""
```

---

## 12. Create Two Private S3 Buckets

### Step 1 — Create Default Bucket

```bash
aws s3api create-bucket \
  --bucket "$DEFAULT_BUCKET" \
  --region "$AWS_REGION"
```

### Step 2 — Create Application Bucket

```bash
aws s3api create-bucket \
  --bucket "$APP_BUCKET" \
  --region "$AWS_REGION"
```

### Step 3 — Enable Public Access Blocking

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  aws s3api put-public-access-block \
    --bucket "$BUCKET" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
done
```

### Step 4 — Verify Both Buckets

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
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

### Step 5 — Verify Bucket Accessibility

```bash
aws s3api head-bucket \
  --bucket "$DEFAULT_BUCKET"

aws s3api head-bucket \
  --bucket "$APP_BUCKET"
```

### Security Matrix

| Setting | Default Bucket | App Bucket |
|---|---|---|
| BlockPublicAcls | true | true |
| IgnorePublicAcls | true | true |
| BlockPublicPolicy | true | true |
| RestrictPublicBuckets | true | true |
| Anonymous access | Denied | Denied |

---

## 13. Create Different Content in Both S3 Origins

The contents must be different so we can identify which origin responds.

### Step 1 — Create Default-Origin Health Check

```bash
cat > site/default/health.txt <<'EOF'
CloudFront Lab 11

Origin: DEFAULT_ORIGIN
Status: HEALTHY
EOF
```

### Step 2 — Create Incorrect Application Configuration in Default Origin

```bash
cat > site/default/app/config.json <<'EOF'
{
  "application": "CloudFront Lab 11",
  "origin": "DEFAULT_ORIGIN",
  "environment": "incorrect-routing-demo",
  "feature_enabled": false,
  "message": "WRONG ORIGIN - APPLICATION CONFIGURATION"
}
EOF
```

### Step 3 — Create Correct Application Configuration

```bash
cat > site/app/app/config.json <<'EOF'
{
  "application": "CloudFront Lab 11",
  "origin": "APP_ORIGIN",
  "environment": "production-simulation",
  "feature_enabled": true,
  "message": "CORRECT APPLICATION CONFIGURATION"
}
EOF
```

### Step 4 — Create Application-Only Feature File

```bash
cat > site/app/app/feature.json <<'EOF'
{
  "origin": "APP_ORIGIN",
  "feature": "application-only-file",
  "enabled": true
}
EOF
```

### Step 5 — Upload Default Origin

```bash
aws s3 cp site/default/ \
  "s3://${DEFAULT_BUCKET}/" \
  --recursive \
  --cache-control "no-store"
```

### Step 6 — Upload Application Origin

```bash
aws s3 cp site/app/ \
  "s3://${APP_BUCKET}/" \
  --recursive \
  --cache-control "no-store"
```

### Step 7 — Verify Both S3 Origins

```bash
aws s3 ls "s3://${DEFAULT_BUCKET}/" \
  --recursive

aws s3 ls "s3://${APP_BUCKET}/" \
  --recursive
```

### Step 8 — Compare Origin Data

```bash
jq '{origin, feature_enabled, message}' \
  site/default/app/config.json
```

```bash
jq '{origin, feature_enabled, message}' \
  site/app/app/config.json
```

### Expected Data

| Origin | Origin Marker | Feature Flag |
|---|---|---|
| Default S3 | DEFAULT_ORIGIN | false |
| Application S3 | APP_ORIGIN | true |

### Important

Both buckets contain:

```text
app/config.json
```

This allows the incorrect origin to return HTTP 200 rather than a missing-object error.

---

## 14. Create CloudFront Origin Access Control

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 11 Multiple S3 Origins",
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

```bash
jq '.OriginAccessControl.OriginAccessControlConfig' \
  evidence/oac-baseline.json
```

Expected relevant values:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

### OAC Security Explanation

OAC allows CloudFront to sign origin requests using SigV4.

The S3 bucket policies will authorize this distribution while keeping anonymous public access disabled.

---

## 15. Create the CloudFront Distribution with Two Origins

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf011-${LAB_SUFFIX}" \
  --arg defaultBucket "$DEFAULT_BUCKET" \
  --arg appBucket "$APP_BUCKET" \
  --arg defaultOrigin "$DEFAULT_ORIGIN_ID" \
  --arg appOrigin "$APP_ORIGIN_ID" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" \
  --arg pattern "$APP_PATTERN" '{
    CallerReference: $caller,
    Comment: "Lab 11 Incorrect CloudFront Cache Behavior",
    Enabled: true,

    Origins: {
      Quantity: 2,
      Items: [
        {
          Id: $defaultOrigin,
          DomainName: ($defaultBucket + ".s3.us-east-1.amazonaws.com"),
          S3OriginConfig: {
            OriginAccessIdentity: ""
          },
          OriginAccessControlId: $oac
        },
        {
          Id: $appOrigin,
          DomainName: ($appBucket + ".s3.us-east-1.amazonaws.com"),
          S3OriginConfig: {
            OriginAccessIdentity: ""
          },
          OriginAccessControlId: $oac
        }
      ]
    },

    DefaultCacheBehavior: {
      TargetOriginId: $defaultOrigin,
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

    CacheBehaviors: {
      Quantity: 1,
      Items: [{
        PathPattern: $pattern,
        TargetOriginId: $appOrigin,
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

### Step 3 — Inspect Origin Configuration

```bash
jq '{
  Origins: [
    .Origins.Items[] |
    {
      Id,
      DomainName
    }
  ],
  DefaultTarget:
    .DefaultCacheBehavior.TargetOriginId,
  OrderedBehaviors: [
    .CacheBehaviors.Items[] |
    {
      PathPattern,
      TargetOriginId
    }
  ]
}' configs/distribution.json
```

### Step 4 — Create Distribution

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > evidence/distribution-created.json
```

### Step 5 — Extract Identifiers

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

### Step 6 — Save Variables

```bash
save_lab_env
```

### Step 7 — Verify Distribution Details

```bash
echo "Distribution ID: $DIST_ID"
echo "CloudFront Domain: $CF_DOMAIN"
echo "Distribution ARN: $DIST_ARN"
```

### Expected Routing

| Behavior | Target Origin |
|---|---|
| Default | DEFAULT_ORIGIN |
| /app/* | APP_ORIGIN |

---

## 16. Configure Bucket Policies and Verify Healthy Routing

### Step 1 — Generate Default Bucket Policy

```bash
jq -n \
  --arg bucket "$DEFAULT_BUCKET" \
  --arg distribution "$DIST_ARN" '{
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
          "AWS:SourceArn": $distribution
        }
      }
    }]
  }' > configs/default-bucket-policy.json
```

### Step 2 — Generate App Bucket Policy

```bash
jq -n \
  --arg bucket "$APP_BUCKET" \
  --arg distribution "$DIST_ARN" '{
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
          "AWS:SourceArn": $distribution
        }
      }
    }]
  }' > configs/app-bucket-policy.json
```

### Step 3 — Apply Both Policies

```bash
aws s3api put-bucket-policy \
  --bucket "$DEFAULT_BUCKET" \
  --policy file://configs/default-bucket-policy.json
```

```bash
aws s3api put-bucket-policy \
  --bucket "$APP_BUCKET" \
  --policy file://configs/app-bucket-policy.json
```

### Step 4 — Verify Policies

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  echo "Bucket: $BUCKET"

  aws s3api get-bucket-policy \
    --bucket "$BUCKET" \
    --query Policy \
    --output text |
  jq -r '.Statement[].Condition.StringEquals."AWS:SourceArn"'
done
```

Both values should match `$DIST_ARN`.

### Step 5 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 6 — Verify Distribution Status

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

### Step 7 — Save Baseline Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

### Step 8 — Test Default Origin

```bash
curl -fsS \
  -D evidence/healthy-default-headers.txt \
  -o evidence/healthy-default.txt \
  "https://${CF_DOMAIN}/health.txt"
```

```bash
cat evidence/healthy-default.txt
```

Expected:

```text
Origin: DEFAULT_ORIGIN
Status: HEALTHY
```

### Step 9 — Test Application Origin

```bash
curl -fsS \
  -D evidence/healthy-app-headers.txt \
  -o evidence/healthy-app.json \
  "https://${CF_DOMAIN}/app/config.json"
```

```bash
jq . evidence/healthy-app.json
```

Expected:

```json
{
  "application": "CloudFront Lab 11",
  "origin": "APP_ORIGIN",
  "environment": "production-simulation",
  "feature_enabled": true,
  "message": "CORRECT APPLICATION CONFIGURATION"
}
```

### Step 10 — Verify Application-Only File

```bash
curl -fsS \
  -o evidence/healthy-feature.json \
  "https://${CF_DOMAIN}/app/feature.json"
```

```bash
jq -e \
  '.origin == "APP_ORIGIN"' \
  evidence/healthy-feature.json
```

Expected:

```text
true
```

### Step 11 — Assert Correct Application Content

```bash
jq -e \
  '.origin == "APP_ORIGIN" and .feature_enabled == true' \
  evidence/healthy-app.json
```

Expected:

```text
true
```

### Healthy Baseline Matrix

| Request | Expected HTTP | Expected Origin |
|---|---|---|
| /health.txt | 200 | DEFAULT_ORIGIN |
| /app/config.json | 200 | APP_ORIGIN |
| /app/feature.json | 200 | APP_ORIGIN |

**Do not continue until all requests return the intended content.**

---

## 17. Fault Injection 1 — Incorrect TargetOriginId

We will deliberately change the ordered `/app/*` cache behavior to target the default origin.

### Step 1 — Record Incident Start Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-start.txt
```

### Step 2 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-fault1.json
```

### Step 3 — Extract Current ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-fault1.json)
```

### Step 4 — Generate Faulty Configuration

```bash
jq \
  --arg wrongOrigin "$DEFAULT_ORIGIN_ID" '
    .DistributionConfig
    | .CacheBehaviors.Items[0].TargetOriginId = $wrongOrigin
  ' evidence/before-fault1.json \
  > configs/fault1-wrong-origin.json
```

### Step 5 — Inspect Fault

```bash
jq '.CacheBehaviors.Items[0] | {
  PathPattern,
  TargetOriginId
}' configs/fault1-wrong-origin.json
```

Expected:

```text
PathPattern = /app/*
TargetOriginId = S3-DEFAULT-...
```

### Step 6 — Update Distribution

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/fault1-wrong-origin.json \
  > evidence/fault1-update.json
```

### Step 7 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Fault Explanation

The request still matches `/app/*`.

However, the behavior now points to the default origin.

This creates the first routing failure.

---

## 18. Reproduce Fault 1 — HTTP 200 with Wrong Content

### Step 1 — Request Application Configuration

```bash
curl -sS \
  -D evidence/fault1-headers.txt \
  -o evidence/fault1-body.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/app/config.json"
```

Expected:

```text
HTTP 200
```

### Step 2 — Inspect Response

```bash
jq . evidence/fault1-body.json
```

Expected:

```json
{
  "application": "CloudFront Lab 11",
  "origin": "DEFAULT_ORIGIN",
  "environment": "incorrect-routing-demo",
  "feature_enabled": false,
  "message": "WRONG ORIGIN - APPLICATION CONFIGURATION"
}
```

### Step 3 — Verify Wrong Origin

```bash
jq -e \
  '.origin == "DEFAULT_ORIGIN" and .feature_enabled == false' \
  evidence/fault1-body.json
```

Expected:

```text
true
```

### Step 4 — Verify HTTP Status Separately

```bash
export FAULT1_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/app/config.json")
```

```bash
echo "$FAULT1_STATUS"
```

Expected:

```text
200
```

### Step 5 — Verify Default Website Still Works

```bash
curl -fsS \
  "https://${CF_DOMAIN}/health.txt"
```

Expected:

```text
Origin: DEFAULT_ORIGIN
Status: HEALTHY
```

### Step 6 — Test Application-Only File

```bash
curl -sS \
  -o evidence/fault1-feature-body.txt \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/app/feature.json"
```

Because the default bucket does not contain this object, a private S3 origin may return HTTP 403 for the missing key.

This is supporting evidence.

The primary fault remains:

```text
HTTP 200 + Incorrect Application Content
```

### Fault 1 Comparison

| Property | Baseline | Fault |
|---|---|---|
| HTTP status | 200 | 200 |
| Origin | APP_ORIGIN | DEFAULT_ORIGIN |
| Feature enabled | true | false |
| Application content | Correct | Incorrect |

### Important

HTTP status alone cannot prove successful application behavior.

---

## 19. Investigation — Identify the Incorrect Target Origin

### Investigation 1 — Retrieve Current Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/fault1-investigation.json
```

### Investigation 2 — Inspect Both Origins

```bash
jq '.DistributionConfig.Origins.Items[] | {
  Id,
  DomainName,
  OriginAccessControlId
}' evidence/fault1-investigation.json
```

Verify that both S3 origins are still configured.

### Investigation 3 — Inspect Default Cache Behavior

```bash
jq '.DistributionConfig.DefaultCacheBehavior | {
  TargetOriginId,
  CachePolicyId
}' evidence/fault1-investigation.json
```

Expected:

```text
TargetOriginId = S3-DEFAULT-...
```

### Investigation 4 — Inspect Ordered Cache Behavior

```bash
jq '.DistributionConfig.CacheBehaviors.Items[] | {
  PathPattern,
  TargetOriginId,
  CachePolicyId
}' evidence/fault1-investigation.json
```

Expected:

```text
PathPattern = /app/*
TargetOriginId = S3-DEFAULT-...
```

### Investigation 5 — Retrieve Default-Origin Object

```bash
aws s3 cp \
  "s3://${DEFAULT_BUCKET}/app/config.json" \
  evidence/default-origin-config.json
```

### Investigation 6 — Retrieve App-Origin Object

```bash
aws s3 cp \
  "s3://${APP_BUCKET}/app/config.json" \
  evidence/app-origin-config.json
```

### Investigation 7 — Compare Origin Markers

```bash
jq -r '.origin' \
  evidence/default-origin-config.json

jq -r '.origin' \
  evidence/app-origin-config.json

jq -r '.origin' \
  evidence/fault1-body.json
```

Expected:

```text
DEFAULT_ORIGIN
APP_ORIGIN
DEFAULT_ORIGIN
```

### Investigation 8 — Compare Complete Content

```bash
diff -u \
  evidence/default-origin-config.json \
  evidence/fault1-body.json
```

Expected: No differences.

```bash
diff -u \
  evidence/app-origin-config.json \
  evidence/fault1-body.json
```

Expected: Differences.

### Investigation Conclusion

The ordered cache behavior matched `/app/config.json`.

However, `TargetOriginId` was incorrectly configured to use `DEFAULT_ORIGIN_ID`.

The response body confirms that the wrong origin supplied the content.

---

## 20. Remediation 1 — Restore Correct TargetOriginId

### Step 1 — Retrieve Latest Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-fault1-fix.json
```

### Step 2 — Extract Latest ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-fault1-fix.json)
```

### Step 3 — Generate Corrected Configuration

```bash
jq \
  --arg correctOrigin "$APP_ORIGIN_ID" '
    .DistributionConfig
    | .CacheBehaviors.Items[0].TargetOriginId = $correctOrigin
  ' evidence/before-fault1-fix.json \
  > configs/fault1-fixed.json
```

### Step 4 — Verify Correct Target

```bash
jq '.CacheBehaviors.Items[0] | {
  PathPattern,
  TargetOriginId
}' configs/fault1-fixed.json
```

Expected:

```text
PathPattern = /app/*
TargetOriginId = S3-APP-...
```

### Step 5 — Apply the Fix

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/fault1-fixed.json \
  > evidence/fault1-fix-update.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 7 — Verify Recovery

```bash
curl -fsS \
  -o evidence/fault1-recovered.json \
  "https://${CF_DOMAIN}/app/config.json"
```

### Step 8 — Assert Correct Origin

```bash
jq -e \
  '.origin == "APP_ORIGIN" and .feature_enabled == true' \
  evidence/fault1-recovered.json
```

Expected:

```text
true
```

### Remediation Matrix

| Component | Fault | Recovery |
|---|---|---|
| PathPattern | /app/* | /app/* |
| TargetOriginId | DEFAULT_ORIGIN | APP_ORIGIN |
| HTTP status | 200 | 200 |
| Origin content | Wrong | Correct |

### Important

This is the remediation for Fault 1.

We will now inject a different failure involving `PathPattern`.

---

## 21. Fault Injection 2 — Incorrect PathPattern

This fault simulates an engineer configuring:

```text
/application/*
```

instead of:

```text
/app/*
```

### Step 1 — Retrieve Current Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-fault2.json
```

### Step 2 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-fault2.json)
```

### Step 3 — Generate Faulty Path Pattern

```bash
jq '
  .DistributionConfig
  | .CacheBehaviors.Items[0].PathPattern = "/application/*"
' evidence/before-fault2.json \
  > configs/fault2-wrong-pattern.json
```

### Step 4 — Inspect Configuration

```bash
jq '.CacheBehaviors.Items[0] | {
  PathPattern,
  TargetOriginId
}' configs/fault2-wrong-pattern.json
```

Expected:

```text
PathPattern = /application/*
TargetOriginId = S3-APP-...
```

### Step 5 — Apply Fault

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/fault2-wrong-pattern.json \
  > evidence/fault2-update.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Fault Explanation

The application URL remains:

```text
/app/config.json
```

The ordered behavior now matches:

```text
/application/*
```

The requested path does not match.

CloudFront falls back to the default behavior.

---

## 22. Reproduce Fault 2 — Default Behavior Fallback

### Test 1 — Request Application Configuration

```bash
curl -sS \
  -D evidence/fault2-headers.txt \
  -o evidence/fault2-body.json \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/app/config.json"
```

Expected:

```text
HTTP 200
```

### Test 2 — Inspect Origin Marker

```bash
jq -r '.origin' \
  evidence/fault2-body.json
```

Expected:

```text
DEFAULT_ORIGIN
```

### Test 3 — Verify Incorrect Content

```bash
jq -e \
  '.origin == "DEFAULT_ORIGIN" and .feature_enabled == false' \
  evidence/fault2-body.json
```

Expected:

```text
true
```

### Test 4 — Inspect Ordered Behaviors

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.CacheBehaviors.Items[].{Path:PathPattern,Origin:TargetOriginId}' \
  --output table
```

Expected:

```text
/application/* -> S3-APP-...
```

### Test 5 — Inspect Default Behavior

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultCacheBehavior.TargetOriginId' \
  --output text
```

Expected: Your `$DEFAULT_ORIGIN_ID`.

### Test 6 — Record Failure Status

```bash
export FAULT2_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/app/config.json")
```

Expected:

```text
200
```

### Routing Explanation

```text
Requested Path:
  /app/config.json

Configured Ordered Pattern:
  /application/*

Match:
  No

Fallback:
  DefaultCacheBehavior

Target:
  DEFAULT_ORIGIN

Result:
  HTTP 200 + Wrong JSON
```

### Fault 2 Matrix

| Property | Healthy | Fault |
|---|---|---|
| Requested path | /app/config.json | /app/config.json |
| Ordered pattern | /app/* | /application/* |
| Ordered target | APP_ORIGIN | APP_ORIGIN |
| Selected behavior | Ordered | Default |
| Response origin | APP_ORIGIN | DEFAULT_ORIGIN |
| HTTP status | 200 | 200 |

---

## 23. Investigation — Prove Default Behavior Fallback

### Investigation 1 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/fault2-investigation.json
```

### Investigation 2 — Inspect Default Origin

```bash
jq -r \
  '.DistributionConfig.DefaultCacheBehavior.TargetOriginId' \
  evidence/fault2-investigation.json
```

Expected: Your default origin ID.

### Investigation 3 — Inspect Ordered Path Pattern

```bash
jq -r \
  '.DistributionConfig.CacheBehaviors.Items[0].PathPattern' \
  evidence/fault2-investigation.json
```

Expected:

```text
/application/*
```

### Investigation 4 — Inspect Ordered Target

```bash
jq -r \
  '.DistributionConfig.CacheBehaviors.Items[0].TargetOriginId' \
  evidence/fault2-investigation.json
```

Expected: Your application origin ID.

### Investigation 5 — Compare Response with Default Object

```bash
diff -u \
  evidence/default-origin-config.json \
  evidence/fault2-body.json
```

Expected: No differences.

### Investigation 6 — Compare Response with App Object

```bash
diff -u \
  evidence/app-origin-config.json \
  evidence/fault2-body.json
```

Expected: Differences.

### Investigation 7 — Verify App S3 Origin Still Has Correct Content

```bash
aws s3 cp \
  "s3://${APP_BUCKET}/app/config.json" \
  - | jq '{origin, feature_enabled}'
```

Expected:

```json
{
  "origin": "APP_ORIGIN",
  "feature_enabled": true
}
```

### Investigation Conclusion

The application origin is healthy and contains the expected configuration.

However, the requested path does not match the ordered cache behavior.

CloudFront therefore selects the default cache behavior and retrieves the wrong file from the default bucket.

---

## 24. Remediation 2 — Restore Correct PathPattern

### Step 1 — Retrieve Latest Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/before-fault2-fix.json
```

### Step 2 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/before-fault2-fix.json)
```

### Step 3 — Generate Corrected Pattern

```bash
jq \
  --arg pattern "$APP_PATTERN" '
    .DistributionConfig
    | .CacheBehaviors.Items[0].PathPattern = $pattern
  ' evidence/before-fault2-fix.json \
  > configs/fault2-fixed.json
```

### Step 4 — Inspect Corrected Configuration

```bash
jq '.CacheBehaviors.Items[0] | {
  PathPattern,
  TargetOriginId
}' configs/fault2-fixed.json
```

Expected:

```text
PathPattern = /app/*
TargetOriginId = S3-APP-...
```

### Step 5 — Apply Fix

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/fault2-fixed.json \
  > evidence/fault2-fix-update.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 7 — Verify Correct Application Configuration

```bash
curl -fsS \
  -o evidence/fault2-recovered.json \
  "https://${CF_DOMAIN}/app/config.json"
```

### Step 8 — Verify Origin Marker

```bash
jq -e \
  '.origin == "APP_ORIGIN" and .feature_enabled == true' \
  evidence/fault2-recovered.json
```

Expected:

```text
true
```

### Step 9 — Verify Application-Only File

```bash
curl -fsS \
  -o evidence/fault2-feature-recovered.json \
  "https://${CF_DOMAIN}/app/feature.json"
```

```bash
jq -e \
  '.origin == "APP_ORIGIN"' \
  evidence/fault2-feature-recovered.json
```

Expected:

```text
true
```

### Fault 2 Remediation Matrix

| Property | Before | After |
|---|---|---|
| PathPattern | /application/* | /app/* |
| TargetOriginId | APP_ORIGIN | APP_ORIGIN |
| Selected behavior | Default | Ordered |
| Origin content | DEFAULT_ORIGIN | APP_ORIGIN |
| Feature enabled | false | true |
| HTTP response | 200 | 200 |

---

## 25. Root Cause Analysis — Five Whys

### Fault 1 — Incorrect TargetOriginId

| Question | Answer |
|---|---|
| Why did the application receive incorrect configuration? | CloudFront returned content from the default origin. |
| Why did CloudFront use the default origin? | The ordered cache behavior targeted the wrong origin. |
| Why was the target incorrect? | The simulated deployment modified TargetOriginId. |
| Why did HTTP monitoring not detect it? | The wrong origin returned HTTP 200. |
| How can it be prevented? | Validate origin selection and response content after deployments. |

### Fault 2 — Incorrect PathPattern

| Question | Answer |
|---|---|
| Why was the wrong configuration returned? | CloudFront used its default cache behavior. |
| Why did CloudFront use the default behavior? | No ordered behavior matched the request path. |
| Why did the ordered behavior fail to match? | PathPattern was set to /application/* instead of /app/*. |
| Why wasn't the problem immediately visible? | The default origin contained a valid JSON object at the same path. |
| How can it be prevented? | Test path pattern matching, behavior ordering, and default fallback. |

### Root Cause Statement

The CloudFront distribution returned incorrect application content because its ordered cache behavior was misconfigured.

The first fault changed the target origin.

The second fault changed the path pattern, causing CloudFront to use the default behavior.

Both failures produced HTTP 200 responses containing incorrect JSON.

### Contributing Factors

- Incomplete distribution change validation.
- Missing content-based monitoring.
- No post-deployment origin-routing smoke tests.
- Insufficient review of cache behavior configuration.
- Incorrect assumptions about HTTP 200 representing application correctness.

### Root Cause Matrix

| Field | Finding |
|---|---|
| Primary service | CloudFront |
| Failure layer | Cache behavior origin routing |
| Fault 1 | Wrong TargetOriginId |
| Fault 2 | Wrong PathPattern |
| Application impact | Incorrect configuration |
| HTTP status | 200 |
| S3 origin health | Healthy |
| OAC | Healthy |
| Immediate remediation | Correct CloudFront configuration |
| Prevention | Automated routing and content verification |

---

## 26. Final Recovery Verification and Evidence

### Verification 1 — Retrieve Default-Origin Content

```bash
curl -fsS \
  -D evidence/final-default-headers.txt \
  -o evidence/final-default.txt \
  "https://${CF_DOMAIN}/health.txt"
```

Verify:

```bash
grep "Origin: DEFAULT_ORIGIN" \
  evidence/final-default.txt
```

### Verification 2 — Retrieve Application Configuration

```bash
curl -fsS \
  -D evidence/final-app-headers.txt \
  -o evidence/final-app.json \
  "https://${CF_DOMAIN}/app/config.json"
```

Verify:

```bash
jq -e \
  '.origin == "APP_ORIGIN" and .feature_enabled == true' \
  evidence/final-app.json
```

Expected:

```text
true
```

### Verification 3 — Retrieve Application-Only File

```bash
curl -fsS \
  -o evidence/final-feature.json \
  "https://${CF_DOMAIN}/app/feature.json"
```

Verify:

```bash
jq -e \
  '.origin == "APP_ORIGIN" and .enabled == true' \
  evidence/final-feature.json
```

Expected:

```text
true
```

### Verification 4 — Verify Both Buckets Remain Private

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  echo "Testing $BUCKET"

  curl -sS \
    -o /dev/null \
    -w 'Direct S3 HTTP %{http_code}\n' \
    "https://${BUCKET}.s3.${AWS_REGION}.amazonaws.com/app/config.json"
done
```

Expected: HTTP 403 for anonymous access to both buckets.

### Verification 5 — Verify Final Behavior Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/final-routing-config.json
```

```bash
jq '{
  DefaultOrigin:
    .DistributionConfig.DefaultCacheBehavior.TargetOriginId,

  Ordered: [
    .DistributionConfig.CacheBehaviors.Items[] |
    {
      PathPattern,
      TargetOriginId,
      CachePolicyId
    }
  ]
}' evidence/final-routing-config.json
```

### Verification 6 — Assert Configuration Matches Lab Variables

```bash
jq -e \
  --arg default "$DEFAULT_ORIGIN_ID" \
  --arg app "$APP_ORIGIN_ID" \
  --arg pattern "$APP_PATTERN" '
    .DistributionConfig.DefaultCacheBehavior.TargetOriginId == $default
    and
    .DistributionConfig.CacheBehaviors.Items[0].TargetOriginId == $app
    and
    .DistributionConfig.CacheBehaviors.Items[0].PathPattern == $pattern
  ' evidence/final-routing-config.json
```

Expected:

```text
true
```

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
  --arg default "$DEFAULT_ORIGIN_ID" \
  --arg app "$APP_ORIGIN_ID" \
  --arg pattern "$APP_PATTERN" '{
    IncidentId: $incident,
    Scenario: "CloudFront Incorrect Cache Behavior",
    DistributionId: $distribution,
    DefaultOriginId: $default,
    ApplicationOriginId: $app,
    ExpectedAppPathPattern: $pattern,
    Fault1: "Incorrect TargetOriginId",
    Fault2: "Incorrect PathPattern",
    Symptom: "HTTP 200 with incorrect application content",
    RootCause: "Incorrect cache behavior origin routing",
    Remediation: "Restore TargetOriginId and PathPattern",
    ExpectedApplicationOrigin: "APP_ORIGIN",
    ExpectedFeatureEnabled: true,
    OriginSecurity: "Private S3 using OAC"
  }' > evidence/incident-summary.json
```

Inspect:

```bash
jq . evidence/incident-summary.json
```

### Final Recovery Matrix

| Test | Expected HTTP | Expected Result |
|---|---|---|
| Default health | 200 | DEFAULT_ORIGIN |
| Application configuration | 200 | APP_ORIGIN |
| Application feature | 200 | APP_ORIGIN |
| Feature flag | 200 | true |
| Default S3 anonymous access | 403 | Denied |
| Application S3 anonymous access | 403 | Denied |

---

## 27. CloudWatch Monitoring and Troubleshooting Metrics

### Step 1 — Configure Monitoring Window

```bash
export START_TIME=$(date -u -d '60 minutes ago' \
  '+%Y-%m-%dT%H:%M:%SZ')

export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

### Step 2 — Retrieve CloudFront Requests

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

### Step 3 — Inspect Request Metrics

```bash
jq '.Datapoints' \
  evidence/cloudfront-requests.json
```

### Step 4 — Retrieve CloudFront 4xx Error Rate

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

### Step 5 — Retrieve CloudFront 5xx Error Rate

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

### Monitoring Limitations

A wrong-origin response can return HTTP 200.

Therefore:

- 4xxErrorRate may remain normal.
- 5xxErrorRate may remain normal.
- Request counts may appear ordinary.
- CloudFront distribution status may remain Deployed.
- Application health checks may continue passing.

### Recommended Production Monitoring

| Monitoring Area | Purpose |
|---|---|
| Synthetic content checks | Verify expected origin content |
| Distribution configuration monitoring | Detect behavior changes |
| Application feature validation | Detect incorrect configuration |
| Origin response markers | Identify destination origin |
| CloudFront access logs | Investigate viewer requests |
| CloudTrail | Audit distribution configuration changes |
| Deployment smoke tests | Verify routing after changes |
| Security checks | Detect incorrect behavior-level restrictions |

### Important

Do not assume that HTTP 200 means the correct application version, origin, configuration, or user-specific content was returned.

---

## 28. Cloud Security, Production Prevention, and Cost Management

### 28.1 Cloud Security Considerations

CloudFront cache behaviors can influence security boundaries.

Incorrect behavior configuration may cause:

- Unauthorized origin access.
- Incorrect private-content routing.
- Failure to enforce signed URL restrictions.
- Unexpected HTTP methods.
- Missing required request headers.
- Incorrect edge function execution.
- Incorrect application authorization behavior.
- Cross-application data exposure.

### 28.2 Recommended Controls

| Control | Purpose |
|---|---|
| OAC | Authenticate requests to private S3 origins |
| S3 Block Public Access | Prevent anonymous access |
| AWS:SourceArn | Restrict S3 access to intended distribution |
| HTTPS | Encrypt viewer communication |
| Least-privilege IAM | Restrict distribution modifications |
| Path pattern review | Prevent incorrect behavior matching |
| Origin mapping validation | Prevent wrong-origin routing |
| Behavior order review | Preserve intended security policies |
| Signed URL configuration | Restrict private viewer access where needed |
| Change auditing | Detect unauthorized updates |

### 28.3 Production Deployment Checklist

Before deploying a CloudFront cache behavior change, verify:

1. PathPattern matches intended URLs.
2. TargetOriginId references the intended origin.
3. Ordered behaviors are in the correct sequence.
4. Default behavior is configured correctly.
5. Cache policy is appropriate for the content.
6. Origin request policy forwards required values.
7. HTTPS enforcement is correct.
8. Signed URL requirements are not bypassed.
9. S3 origin permissions remain restricted.
10. Representative application requests return correct content.

### 28.4 Additional Cache Behavior Troubleshooting Scenarios

**Incorrect cache key:** A required query string is excluded, causing different requests to share cached content.

**Incorrect origin request policy:** The origin doesn't receive an application-required cookie or header.

**Incorrect allowed methods:** The application uses POST but the matching behavior only allows GET and HEAD.

**Incorrect behavior order:** A broad path pattern takes precedence over a more restrictive pattern.

**Incorrect signed URL setting:** A protected path matches a behavior without the required trusted key group.

These scenarios are related to cache behaviors but are distinct from the two routing faults demonstrated in this lab.

### 28.5 FinOps — Cost Considerations

| Resource | Potential Cost |
|---|---|
| CloudFront distribution | Requests and data transfer |
| S3 default bucket | Storage and requests |
| S3 application bucket | Storage and requests |
| OAC | No separate OAC charge |
| CloudWatch | Additional monitoring where applicable |
| CloudFront logging | Optional logging and storage costs |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

The `CachingDisabled` policy means CloudFront does not serve fresh cached copies under that policy, potentially increasing origin requests.

This is useful for the lab but may be inefficient for production static assets.

Always select cache policies based on application requirements, performance, and cost.

---

## 29. Thorough AWS Cleanup

Delete only the resources created for Lab 11.

### Step 1 — Restore Environment

```bash
cd ~/aws-cloudfront-troubleshooting-labs/11-cloudfront-incorrect-cache-behavior

source ./lab11-resources.env
source ./lab11-tools.sh

export AWS_PAGER=""
```

### Step 2 — Verify Resources

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Default Bucket: $DEFAULT_BUCKET"
echo "Application Bucket: $APP_BUCKET"
```

Confirm both buckets start with `cf011-`.

### Step 3 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

### Step 4 — Extract ETag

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

Expected when deletion is reflected:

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

If AWS reports that the OAC remains in use, verify distribution deletion has propagated before retrying.

### Step 14 — Review Objects in Both Buckets

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  echo "Bucket: $BUCKET"

  aws s3 ls "s3://${BUCKET}/" \
    --recursive
done
```

### Step 15 — Delete All Lab Objects

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  aws s3 rm "s3://${BUCKET}/" \
    --recursive
done
```

### Step 16 — Delete Bucket Policies

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  aws s3api delete-bucket-policy \
    --bucket "$BUCKET"
done
```

### Step 17 — Delete Both Buckets

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  aws s3api delete-bucket \
    --bucket "$BUCKET" \
    --region "$AWS_REGION"
done
```

### Step 18 — Verify Deletion

```bash
for BUCKET in "$DEFAULT_BUCKET" "$APP_BUCKET"
do
  echo "Checking: $BUCKET"

  aws s3api head-bucket \
    --bucket "$BUCKET"
done
```

Expected: Neither bucket is available.

This cleanup assumes S3 Versioning was not enabled during the lab.

### Final Cleanup Matrix

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| Origin Access Control | Deleted |
| Default S3 bucket | Deleted |
| Application S3 bucket | Deleted |
| S3 objects | Deleted |
| S3 bucket policies | Removed |
| Production resources | Unchanged |
| Local evidence | Retained privately |
| Generated AWS configurations | Excluded from Git |

---

## 30. Interview Preparation, Repository Structure, and Final Outcome

### Interview Questions and Answers

#### Question 1 — What is a CloudFront cache behavior?

A configuration that determines how CloudFront handles requests matching a particular path pattern, including origin routing, caching, viewer protocol requirements, and other request-handling settings.

#### Question 2 — What is TargetOriginId?

The identifier of the origin or origin group receiving requests that match a cache behavior.

#### Question 3 — What is PathPattern?

A pattern used to determine which ordered cache behavior applies to a request path.

#### Question 4 — What happens when no ordered cache behavior matches?

CloudFront applies the default cache behavior.

#### Question 5 — How are ordered cache behaviors evaluated?

CloudFront evaluates them in their configured order and selects the first matching behavior.

#### Question 6 — Why did this lab return HTTP 200 with incorrect content?

Both origins contained a valid object at the requested path, but CloudFront routed the request to the wrong origin.

#### Question 7 — What is the difference between cache behavior and cache policy?

A cache behavior selects request-handling settings, including the target origin.

A cache policy defines caching TTLs and cache-key components.

#### Question 8 — Why did we use CachingDisabled?

To isolate origin routing errors from stale cached content.

#### Question 9 — What is the difference between Lab 06 and Lab 11?

Lab 06 investigates stale cached responses.

Lab 11 investigates incorrect behavior matching and origin selection.

#### Question 10 — Can an incorrect cache behavior become a security vulnerability?

Yes. It may route requests to unintended origins or apply incorrect security restrictions.

#### Question 11 — What is the importance of behavior ordering?

A broad behavior can match requests before a more specific behavior, resulting in unintended routing or security settings.

#### Question 12 — What is the purpose of CloudFront ETags?

ETags are used with `If-Match` to control distribution configuration updates and help prevent conflicting changes.

#### Question 13 — Why is HTTP 200 not enough to confirm application health?

HTTP 200 confirms that the request succeeded at the HTTP layer, but the response may still contain incorrect application content.

#### Question 14 — How do you investigate wrong-origin routing?

Inspect ordered behaviors, PathPattern, TargetOriginId, the default behavior, origin IDs, and response content.

#### Question 15 — What happens if the wrong origin doesn't contain the object?

The request may return HTTP 403 or 404, depending on the origin's permissions and error handling.

#### Question 16 — Why use OAC for private S3 origins?

OAC allows CloudFront to authenticate origin requests while keeping the S3 buckets private.

#### Question 17 — Can multiple S3 origins use the same OAC?

Yes, when configured appropriately for supported S3 origins. Each bucket must independently authorize the CloudFront distribution.

#### Question 18 — How can DevSecOps prevent incorrect cache behaviors?

Use infrastructure-as-code reviews, configuration validation, deployment smoke tests, and automated checks for expected path-to-origin mappings.

#### Question 19 — How would you monitor a wrong-origin incident?

Use synthetic checks that validate response content, monitor CloudFront configuration changes, inspect request logs, and verify critical application paths.

#### Question 20 — How would you explain Lab 11 during an interview?

I configured an Amazon CloudFront distribution with two private Amazon S3 origins protected by Origin Access Control.

The default cache behavior served general website content, while an ordered `/app/*` cache behavior served application configuration from a separate S3 bucket.

I established a healthy HTTP 200 baseline and verified that each request returned content from the intended origin.

I then introduced two production-style faults.

First, I changed `TargetOriginId` so that the application behavior routed requests to the default S3 origin.

Second, I changed `PathPattern` so that application requests no longer matched the ordered behavior and fell back to the default behavior.

Both failures returned HTTP 200 but served incorrect JSON content.

I investigated the CloudFront distribution configuration, compared response bodies with the source objects in both S3 buckets, identified the routing errors, and restored the correct `TargetOriginId` and `PathPattern`.

I verified that application content returned from the correct origin and confirmed that both S3 buckets remained private.

Finally, I removed the CloudFront distribution, OAC, bucket policies, objects, and S3 buckets.

This lab demonstrated multi-origin CloudFront troubleshooting, cache behavior configuration, application-level validation, incident root cause analysis, and secure CDN architecture.

### Repository Structure

```text
aws-cloudfront-troubleshooting-labs/
│
├── README.md
│
├── 01-cloudfront-403-access-denied/
│   └── README.md
│
├── 02-cloudfront-404-not-found/
│   └── README.md
│
├── 03-cloudfront-502-bad-gateway/
│   └── README.md
│
├── 04-cloudfront-504-gateway-timeout/
│   └── README.md
│
├── 05-origin-access-control-failure/
│   └── README.md
│
├── 06-cloudfront-cache-not-updating/
│   └── README.md
│
├── 07-cloudfront-https-certificate-error/
│   └── README.md
│
├── 08-cloudfront-custom-domain-misconfiguration/
│   └── README.md
│
├── 09-cloudfront-waf-blocking-legitimate-traffic/
│   └── README.md
│
├── 10-cloudfront-signed-url-failure/
│   └── README.md
│
└── 11-cloudfront-incorrect-cache-behavior/
    │
    ├── README.md
    ├── .gitignore
    ├── lab11-tools.sh
    │
    ├── site/
    │   ├── default/
    │   │   ├── health.txt
    │   │   └── app/
    │   │       └── config.json
    │   │
    │   └── app/
    │       └── app/
    │           ├── config.json
    │           └── feature.json
    │
    ├── configs/                           # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── default-bucket-policy.json
    │   ├── app-bucket-policy.json
    │   ├── fault1-wrong-origin.json
    │   ├── fault1-fixed.json
    │   ├── fault2-wrong-pattern.json
    │   ├── fault2-fixed.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                          # Local only
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── healthy-default-headers.txt
    │   ├── healthy-default.txt
    │   ├── healthy-app-headers.txt
    │   ├── healthy-app.json
    │   ├── healthy-feature.json
    │   ├── incident-start.txt
    │   ├── before-fault1.json
    │   ├── fault1-update.json
    │   ├── fault1-headers.txt
    │   ├── fault1-body.json
    │   ├── fault1-investigation.json
    │   ├── default-origin-config.json
    │   ├── app-origin-config.json
    │   ├── fault1-fixed.json
    │   ├── fault1-recovered.json
    │   ├── before-fault2.json
    │   ├── fault2-update.json
    │   ├── fault2-headers.txt
    │   ├── fault2-body.json
    │   ├── fault2-investigation.json
    │   ├── fault2-fix-update.json
    │   ├── fault2-recovered.json
    │   ├── final-routing-config.json
    │   ├── final-app.json
    │   ├── final-feature.json
    │   ├── cloudfront-requests.json
    │   ├── cloudfront-4xx.json
    │   ├── cloudfront-5xx.json
    │   └── incident-summary.json
    │
    └── lab11-resources.env                # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Create Two Private S3 Origins] --> B[Create OAC]
    B --> C[Create CloudFront Distribution]
    C --> D[Configure Default and Ordered Behaviors]
    D --> E[Verify Healthy Origin Routing]
    E --> F[Fault 1 - Wrong TargetOriginId]
    F --> G[HTTP 200 with Wrong Content]
    G --> H[Investigate Target Origin]
    H --> I[Restore TargetOriginId]
    I --> J[Fault 2 - Wrong PathPattern]
    J --> K[Default Behavior Fallback]
    K --> L[Investigate Pattern Matching]
    L --> M[Restore PathPattern]
    M --> N[Verify Correct Application Content]
    N --> O[Review Security and Monitoring]
    O --> P[Delete AWS Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | Multi-origin CDN architecture |
| Amazon CloudFront | Default cache behavior |
| Amazon CloudFront | Ordered cache behaviors |
| Amazon CloudFront | PathPattern matching |
| Amazon CloudFront | TargetOriginId troubleshooting |
| Amazon CloudFront | Distribution updates |
| Cloud Security | Behavior-level security controls |
| Amazon S3 | Private multi-origin configuration |
| AWS IAM | Resource-based bucket policies |
| OAC | SigV4 origin authentication |
| Linux | curl, jq, Bash |
| AWS CLI | Infrastructure management |
| CloudWatch | Monitoring limitations |
| Incident Response | Fault injection and Five Whys |
| DevSecOps | Routing validation |
| FinOps | Resource cleanup |

### Lessons Learned

- CloudFront cache behaviors control routing as well as caching.
- PathPattern determines which ordered behavior matches.
- TargetOriginId determines which origin receives the request.
- CloudFront evaluates ordered behaviors in sequence.
- Unmatched requests use the default behavior.
- HTTP 200 does not guarantee correct application content.
- Incorrect origin routing can produce subtle application failures.
- Incorrect behavior ordering can create security risks.
- Cache policy and cache behavior are different concepts.
- CachingDisabled helps isolate routing faults.
- OAC can protect multiple S3 origins.
- Each private S3 bucket must authorize the distribution.
- Distribution updates require current ETags.
- Content-based verification is essential.
- Synthetic monitoring should validate application behavior, not just availability.
- Temporary AWS resources should be deleted after testing.

### Incident Resolution Summary

| Field | Expected Resolution |
|---|---|
| Incident ID | INC-CF-011 |
| Original Symptom | HTTP 200 with Wrong Content |
| Failure Layer | Cache Behavior Routing |
| Fault 1 | Incorrect TargetOriginId |
| Fault 2 | Incorrect PathPattern |
| Root Cause | Misconfigured Ordered Cache Behavior |
| Correct Default Origin | DEFAULT_ORIGIN |
| Correct Application Origin | APP_ORIGIN |
| Correct PathPattern | /app/* |
| Correct TargetOriginId | APP_ORIGIN |
| Expected HTTP Status | 200 |
| Expected Application Content | Correct |
| Feature Enabled | true |
| Origin Security | Private S3 with OAC |
| Preventive Control | Automated Path and Content Validation |
| Cleanup | Delete CloudFront, OAC, and S3 |

### Final Outcome

This lab demonstrates how incorrectly configured CloudFront cache behaviors can cause an application to receive data from the wrong origin even when HTTP requests return 200.

Successful completion requires configuring two private S3 origins, establishing the correct default and ordered cache behaviors, reproducing both routing faults, investigating the resulting content differences, applying precise remediation, and verifying correct application behavior.

The troubleshooting methodology applies to multi-origin web applications, API routing, CDN migrations, static and dynamic application architectures, and Cloud Security Engineering operations.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront Cache Behavior Settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesCacheBehavior.html)
- [CloudFront CacheBehavior API](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_CacheBehavior.html)
- [CloudFront Distribution Configuration](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_DistributionConfig.html)
- [AWS-Managed Cache Policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html)
- [Controlling the CloudFront Cache Key](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/controlling-the-cache-key.html)
- [CloudFront Origin Request Policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/controlling-origin-requests.html)
- [CloudFront Distribution Troubleshooting](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/troubleshooting-distributions.html)
- [CloudFront Update Distribution — AWS CLI](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/update-distribution.html)
- [CloudFront Get Distribution Config — AWS CLI](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/get-distribution-config.html)
- [Restrict S3 Origins Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [CloudFront Cache Invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html)
- [CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 11 — Amazon CloudFront Incorrect Cache Behavior**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting