# Lab 10 — Amazon CloudFront Signed URL Failure

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve Amazon CloudFront HTTP `403 Forbidden` errors caused by invalid or expired signed URLs.

Amazon CloudFront is a content delivery network (CDN) used to securely deliver websites, APIs, media, documents, and application content through globally distributed edge locations.

Organizations frequently use CloudFront to distribute private resources such as:

- Customer reports.
- Financial documents.
- Paid digital content.
- Training videos.
- Private application downloads.
- Software artifacts.
- Premium media.
- Confidential business files.
- Customer-specific documents.

These resources should not be publicly accessible.

CloudFront supports **signed URLs and signed cookies** to restrict viewer access to private content.

A signed URL includes cryptographic authorization information that CloudFront verifies before delivering the requested resource.

The URL typically includes an expiration time, signature, and public key identifier.

However, customers can encounter HTTP 403 errors when signed URL authorization fails.

Common causes include:

- Expired signed URLs.
- Incorrect public key identifiers.
- Invalid cryptographic signatures.
- Modified resource paths.
- Incorrect URL encoding.
- Incorrect signing algorithm.
- Incorrect private signing key.
- Public key missing from a trusted key group.
- Incorrect trusted key group configuration.
- CloudFront cache behavior misconfiguration.
- Incorrect application-generated URLs.
- Incorrect expiration timestamps.
- System clock problems.
- Incomplete signing-key rotation.
- Origin authorization failures.
- Incorrect use of S3 presigned URLs instead of CloudFront signed URLs.

This lab creates a private Amazon S3 origin protected by CloudFront Origin Access Control (OAC).

A CloudFront distribution is deployed and configured to serve synthetic customer reports.

An RSA-2048 signing key pair is created using OpenSSL.

The public key is uploaded to CloudFront and added to a trusted key group.

The distribution is then configured to require valid signed URLs or signed cookies.

A valid signed URL is generated using AWS CLI with SHA-256.

After verifying successful access, three controlled faults are introduced:

1. An expired signed URL.
2. An incorrect public key ID.
3. A modified resource path.

Each fault is expected to produce HTTP 403.

The investigation examines CloudFront trusted key groups, public key configuration, URL parameters, signature authorization, object availability, OAC, S3 permissions, and CloudWatch error metrics.

The incident is remediated by generating a new signed URL with the correct public key ID, resource path, signing key, and expiration time.

Finally, the lab verifies that authorized requests succeed while unauthorized requests remain denied.

All temporary AWS resources and local signing keys are then removed.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-010 |
| Incident Title | CloudFront Signed URL Failure |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch |
| Category | Content Delivery Security |
| Subcategory | Signed URL Authorization |
| Severity | SEV-2 — Private Content Access Failure |
| Difficulty | Intermediate–Advanced |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | CloudFront OAC |
| Viewer Authentication | CloudFront Signed URL |
| Trusted Signer | CloudFront Trusted Key Group |
| Key Algorithm | RSA-2048 |
| Signing Hash | SHA-256 |
| Policy Type | Canned Policy |
| Protected Resource | /private/report.txt |
| Expected Error | HTTP 403 Forbidden |
| Fault 1 | Expired Signed URL |
| Fault 2 | Incorrect Key-Pair-Id |
| Fault 3 | Modified Resource Path |
| Root Cause | Invalid Signed URL Authorization |
| Remediation | Regenerate Valid Signed URL |
| Expected Recovery | HTTP 200 OK |
| Incident Type | Controlled Fault Injection |
| Cleanup | CloudFront, Key Group, Public Key, OAC, S3 |

### Incident Classification

**Primary failure:** CloudFront rejects viewer authorization.

**Customer impact:** Authorized customers cannot download private content.

**Origin impact:** None in the simulated faults.

**Security objective:** Restore legitimate access without permitting unsigned or invalid requests.

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront private content delivery.
- Understand CloudFront signed URLs.
- Understand signed cookies.
- Understand canned policies.
- Understand custom policies.
- Understand public-key cryptography.
- Understand RSA signing.
- Understand SHA-256 signatures.
- Understand trusted key groups.
- Understand public key IDs.
- Understand the `Key-Pair-Id` parameter.
- Understand signed URL expiration.
- Understand resource-specific authorization.
- Create a private S3 origin.
- Configure Origin Access Control.
- Create a CloudFront distribution.
- Generate an RSA key pair using OpenSSL.
- Register a CloudFront public key.
- Create a trusted key group.
- Configure signed URL requirements.
- Generate signed URLs using AWS CLI.
- Verify valid signed URL access.
- Reproduce expired URL failures.
- Reproduce incorrect key ID failures.
- Reproduce modified-resource failures.
- Investigate HTTP 403 errors.
- Verify CloudFront key group configuration.
- Compare private and public keys.
- Investigate S3 object permissions.
- Restore valid signed URL access.
- Monitor CloudFront 4xx errors.
- Protect private signing keys.
- Understand signing-key rotation.
- Perform Five Whys root cause analysis.
- Safely remove temporary AWS resources.
- Prepare for Cloud Security Engineering interviews.

---

## 03. Production Incident Scenario

A company stores private customer reports in Amazon S3.

The reports are delivered through Amazon CloudFront.

The reports contain confidential customer information and must not be publicly downloadable.

A backend application authenticates customers, verifies that they are authorized to view a report, and generates a temporary CloudFront signed URL.

Example:

```text
https://d123example.cloudfront.net/private/report.txt
```

The application appends cryptographic authorization parameters to the URL.

Customers can then download their authorized reports without receiving direct S3 access.

However, customers begin reporting:

```http
HTTP/2 403 Forbidden
```

The application team confirms that the report exists in S3.

The CloudFront distribution is deployed.

OAC is enabled.

The S3 bucket policy is correct.

However, signed URL validation is failing.

### Reported Symptoms

| Request | Expected Response |
|---|---|
| Valid signed URL | HTTP 200 |
| Unsigned URL | HTTP 403 |
| Expired signed URL | HTTP 403 |
| Incorrect public key ID | HTTP 403 |
| Modified resource | HTTP 403 |
| Regenerated valid URL | HTTP 200 |
| Anonymous direct S3 URL | HTTP 403 |

### Customer Impact

- Authorized customers cannot download reports.
- Document delivery workflows fail.
- Premium content becomes inaccessible.
- Users may repeatedly request new download links.
- Application support tickets increase.
- Private content delivery appears unavailable.
- CloudFront 4xx errors may increase.

### Engineering Responsibility

The Cloud Engineer must determine whether the problem originates from:

- Expired URLs.
- Incorrect signing keys.
- Incorrect public key IDs.
- Missing trusted key groups.
- Invalid signatures.
- Modified request paths.
- URL encoding problems.
- Incorrect distribution behavior.
- S3 object permissions.
- Origin Access Control.
- S3 bucket policies.
- Application-generated URLs.

The goal is to restore valid access without exposing the protected content publicly.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Authenticated Customer] --> B[Backend Application]
    B --> C[Verify Customer Authorization]
    C --> D[Generate Signed URL]
    D --> E[Sign with Private RSA Key]
    E --> F[Customer Receives Temporary URL]
    F --> G[Amazon CloudFront]
    G --> H[Trusted Key Group]
    H --> I{Valid Signature and Policy?}
    I -->|Yes| J[CloudFront OAC]
    J -->|SigV4 Signed Origin Request| K[Private Amazon S3]
    K --> L[Customer Report]
    L --> M[HTTP 200 OK]
```

### Healthy Request Workflow

1. A customer signs in to the application.
2. The application authenticates the customer.
3. The application verifies access to the requested report.
4. The application generates a temporary signed URL.
5. The signing service uses its private RSA key.
6. The customer requests the signed CloudFront URL.
7. CloudFront identifies the public key from `Key-Pair-Id`.
8. CloudFront verifies the signature and policy restrictions.
9. CloudFront retrieves content from S3 when required.
10. OAC authenticates the request to S3.
11. S3 evaluates the bucket policy.
12. CloudFront returns the private report.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| Viewer protocol | HTTPS |
| Trusted key group | Enabled |
| Public key | Registered |
| Private key | Protected locally |
| Signature | Valid |
| Hash algorithm | SHA-256 |
| Expiration | Future UTC timestamp |
| Resource path | Correct |
| S3 bucket | Private |
| OAC | Enabled |
| HTTP response | 200 |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Customer] --> B[CloudFront Signed URL]
    B --> C[Amazon CloudFront]
    C --> D{Validate Signed URL}
    D --> E{Expired?}
    E -->|Yes| H[HTTP 403 Forbidden]
    E -->|No| F{Trusted Public Key?}
    F -->|No| H
    F -->|Yes| G{Signature Matches Resource?}
    G -->|No| H
    G -->|Yes| I[OAC]
    I --> J[Private S3]
    J --> K[HTTP 200 OK]
```

### Fault Scenarios

| Fault | Explanation | Expected |
|---|---|---|
| Missing signature | Viewer authorization absent | 403 |
| Expired link | Expiration time is in the past | 403 |
| Incorrect key ID | CloudFront cannot use the specified key | 403 |
| Modified path | Requested resource doesn't match authorization | 403 |

### Important

A signed URL authorization failure may occur before CloudFront retrieves the object from S3.

Therefore, HTTP 403 does not automatically indicate an S3 permission problem.

---

## 06. Understanding CloudFront Signed URLs

A signed URL is a URL that includes cryptographic authorization information.

It allows a viewer to access a restricted CloudFront resource under specified conditions.

### Example

```text
https://d123example.cloudfront.net/private/report.txt
?Expires=1798500000
&Signature=EXAMPLE_SIGNATURE
&Key-Pair-Id=EXAMPLE_PUBLIC_KEY_ID
&Hash-Algorithm=SHA256
```

The actual URL is a single continuous string.

### Important Parameters

| Parameter | Purpose |
|---|---|
| Expires | Expiration timestamp |
| Signature | Cryptographic authorization signature |
| Key-Pair-Id | CloudFront public key identifier |
| Hash-Algorithm | Signature hash algorithm |
| Policy | Encoded policy when using a custom policy |

### How Signed URLs Work

1. The application identifies the resource.
2. The application defines access restrictions.
3. A private key signs the policy.
4. The application generates the URL.
5. CloudFront receives the viewer request.
6. CloudFront locates the corresponding public key.
7. CloudFront verifies the signature and policy.
8. Valid requests are authorized.
9. Invalid requests receive HTTP 403.

### Security Principle

A signed URL is a bearer credential.

Anyone who possesses a valid signed URL may be able to use it until its restrictions prevent access.

Therefore, signed URLs must be protected against unnecessary exposure.

---

## 07. Understanding RSA, SHA-256, and Key Groups

CloudFront signed URLs use asymmetric cryptography.

Asymmetric cryptography uses two mathematically related keys.

### Private Key

Used by the application to create signatures.

Must remain secret.

### Public Key

Used by CloudFront to verify signatures.

Can be registered with CloudFront.

### RSA-2048

RSA is an asymmetric cryptographic algorithm.

This lab uses a 2048-bit RSA key.

### SHA-256

SHA-256 is a cryptographic hash function.

In this lab, RSA signing uses SHA-256.

### Trusted Key Group

A trusted key group contains one or more CloudFront public keys.

CloudFront uses trusted key groups to verify signed URLs and signed cookies.

### Key Relationship

```mermaid
flowchart LR
    A[Private RSA Key] -->|Signs Policy| B[Signed URL]
    C[Public RSA Key] --> D[CloudFront Key Group]
    B --> E[CloudFront Verification]
    D --> E
    E --> F{Signature Valid?}
    F -->|Yes| G[Allow]
    F -->|No| H[Deny]
```

### Important

The private signing key is never uploaded to CloudFront.

Only the corresponding public key is registered.

The `Key-Pair-Id` in a signed URL identifies the CloudFront public key, not the key group ID.

---

## 08. Understanding Canned and Custom Policies

CloudFront supports canned and custom policies.

### Canned Policy

A canned policy is useful for simple resource-specific access with an expiration time.

It does not require embedding the full policy JSON in the URL.

### Custom Policy

A custom policy supports more advanced restrictions.

These can include:

- Expiration time.
- Optional start time.
- Optional IP address restrictions.
- Wildcard resource patterns.

### Comparison

| Feature | Canned Policy | Custom Policy |
|---|---|---|
| Resource restriction | Yes | Yes |
| Expiration | Yes | Yes |
| Start time | No | Yes |
| IP restriction | No | Yes |
| Wildcard resources | No | Yes |
| Policy parameter | No | Yes |
| Complexity | Lower | Higher |

### Example Canned-Policy Parameters

```text
Expires
Signature
Key-Pair-Id
Hash-Algorithm
```

### Example Custom-Policy Parameters

```text
Policy
Signature
Key-Pair-Id
Hash-Algorithm
```

### Lab Choice

We use a canned policy because it is easier to understand and troubleshoot.

---

## 09. Signed URLs vs. Signed Cookies vs. OAC

These mechanisms protect different access paths.

| Feature | Signed URL | Signed Cookie | OAC |
|---|---|---|---|
| Protects | Viewer access | Viewer access | Origin access |
| Verification | CloudFront | CloudFront | S3 evaluates signed origin request |
| Credential location | URL query | Browser cookies | CloudFront-origin request |
| Common use | One private file | Multiple private files | Private S3 origin |
| Requires public/private signing keys | Yes | Yes | No application-managed signing pair |
| Prevents direct S3 access | No, not by itself | No, not by itself | Yes, when correctly configured |

### Example

A video application may use signed cookies to authorize many media segments.

A private document application may use signed URLs to authorize individual files.

Both can use OAC to keep the S3 origin private.

### Important

**OAC does not replace signed URLs.**

OAC authenticates CloudFront to S3.

Signed URLs authenticate authorization information supplied by viewers to CloudFront.

---

## 10. Prerequisites and Safety

### Required Tools

- AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- OpenSSL.
- Python 3.
- jq.
- curl.
- Git.

### Required AWS Permissions

| Service | Required Operations |
|---|---|
| STS | GetCallerIdentity |
| S3 | CreateBucket, PutObject, HeadObject |
| S3 | GetBucketPolicy, PutBucketPolicy |
| S3 | DeleteBucketPolicy, DeleteBucket |
| S3 | ListBucket, DeleteObject |
| S3 | PutPublicAccessBlock |
| S3 | GetPublicAccessBlock |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution, GetDistributionConfig |
| CloudFront | UpdateDistribution, DeleteDistribution |
| CloudFront | CreatePublicKey, GetPublicKey |
| CloudFront | DeletePublicKey |
| CloudFront | CreateKeyGroup, GetKeyGroup |
| CloudFront | DeleteKeyGroup |
| CloudFront | CreateOriginAccessControl |
| CloudFront | GetOriginAccessControl |
| CloudFront | DeleteOriginAccessControl |
| CloudWatch | GetMetricStatistics |

### Security Requirements

- Use an authorized sandbox.
- Generate a unique signing key pair.
- Never commit private keys.
- Never publish valid signed URLs.
- Use only synthetic report data.
- Keep S3 private.
- Use OAC for origin protection.
- Store sensitive files outside Git tracking.
- Protect resource identifiers and evidence.
- Remove lab keys after cleanup.

### Cost Warning

CloudFront and S3 requests may incur charges.

No EC2, ALB, or NAT gateway is required.

---

## 11. Prepare WSL2 and Create the Lab Workspace

### Step 1 — Install Tools

```bash
sudo apt update

sudo apt install -y \
  curl \
  jq \
  openssl \
  python3 \
  git \
  ca-certificates
```

Verify:

```bash
aws --version
openssl version
jq --version
python3 --version
```

### Step 2 — Verify AWS Authentication

```bash
aws sts get-caller-identity
```

### Step 3 — Configure Variables

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""

export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)

export INCIDENT_ID="INC-CF-010"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf010-signed-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf010-oac-${LAB_SUFFIX}"

export PUBLIC_KEY_NAME="cf010-public-${LAB_SUFFIX}"

export KEY_GROUP_NAME="cf010-keygroup-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
```

### Step 4 — Create Directories

```bash
cd ~/aws-cloudfront-troubleshooting-labs

mkdir -p 10-cloudfront-signed-url-failure

cd 10-cloudfront-signed-url-failure

mkdir -p site/private configs evidence secrets
```

Protect sensitive files.

```bash
chmod 700 secrets
umask 077
```

### Step 5 — Create `.gitignore`

```bash
cat > .gitignore <<'EOF'
# Signing keys and secrets
secrets/
*.pem
*.key

# Generated configuration
configs/

# Investigation evidence
evidence/

# Local resource state
lab10-resources.env

# Credentials
.env
.env.*
.aws/

# Temporary files
*.log
*.tmp
EOF
```

### Step 6 — Create Environment Helper

```bash
cat > lab10-tools.sh <<'BASH'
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
BASH
```

Load and execute.

```bash
source ./lab10-tools.sh

save_lab_env

chmod 600 lab10-resources.env
```

For a new terminal session:

```bash
cd ~/aws-cloudfront-troubleshooting-labs/10-cloudfront-signed-url-failure

source ./lab10-resources.env
source ./lab10-tools.sh

export AWS_PAGER=""
```

---

## 12. Create the Private Amazon S3 Bucket

### Step 1 — Create Bucket

```bash
aws s3api create-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

### Step 2 — Enable S3 Block Public Access

```bash
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

### Step 3 — Verify Configuration

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  > evidence/s3-public-access.json
```

Inspect:

```bash
jq . evidence/s3-public-access.json
```

Expected:

```json
{
  "PublicAccessBlockConfiguration": {
    "BlockPublicAcls": true,
    "IgnorePublicAcls": true,
    "BlockPublicPolicy": true,
    "RestrictPublicBuckets": true
  }
}
```

### Step 4 — Verify Bucket

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

A successful command normally produces no output.

---

## 13. Create and Upload Private Customer Reports

### Step 1 — Create the Authorized Report

```bash
cat > site/private/report.txt <<'EOF'
CloudFront Lab 10 - Private Customer Report

Customer: Demo Customer
Report ID: DEMO-010
Classification: Synthetic Lab Data

This report must only be accessible
through a valid CloudFront signed URL.
EOF
```

### Step 2 — Create Another Protected Report

```bash
cat > site/private/other.txt <<'EOF'
CloudFront Lab 10 - Another Private Report

This file represents a different
protected resource.

A signed URL for report.txt must not
authorize access to this file.
EOF
```

### Step 3 — Upload Both Files

```bash
aws s3 cp site/private/report.txt \
  "s3://${BUCKET_NAME}/private/report.txt" \
  --content-type "text/plain" \
  --cache-control "no-store"
```

```bash
aws s3 cp site/private/other.txt \
  "s3://${BUCKET_NAME}/private/other.txt" \
  --content-type "text/plain" \
  --cache-control "no-store"
```

### Step 4 — Verify Objects

```bash
aws s3 ls \
  "s3://${BUCKET_NAME}/private/"
```

Expected:

```text
report.txt
other.txt
```

### Step 5 — Verify Report Metadata

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key private/report.txt \
  > evidence/report-metadata.json
```

### Step 6 — Verify Anonymous S3 Access Is Denied

```bash
curl -sS \
  -o /dev/null \
  -w 'Direct S3 HTTP %{http_code}\n' \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/private/report.txt"
```

Expected:

```text
Direct S3 HTTP 403
```

This confirms that the reports cannot be downloaded anonymously through the S3 endpoint.

---

## 14. Create CloudFront Origin Access Control

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 10 private S3 origin",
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

Save variables.

```bash
save_lab_env
```

### Step 4 — Verify OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-baseline.json
```

Inspect:

```bash
jq '.OriginAccessControl.OriginAccessControlConfig' \
  evidence/oac-baseline.json
```

Expected relevant settings:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

---

## 15. Create the CloudFront Distribution

Initially, viewer signed URLs are not required.

This allows us to verify that the origin and distribution work before enabling private viewer authorization.

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf010-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 10 CloudFront Signed URL Failure",
    Enabled: true,

    Origins: {
      Quantity: 1,
      Items: [{
        Id: $origin,
        DomainName: ($bucket + ".s3.us-east-1.amazonaws.com"),
        S3OriginConfig: {
          OriginAccessIdentity: ""
        },
        OriginAccessControlId: $oac
      }]
    },

    DefaultCacheBehavior: {
      TargetOriginId: $origin,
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

### Step 3 — Create Distribution

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > evidence/distribution-created.json
```

### Step 4 — Extract Identifiers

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

export RESOURCE_URL="https://${CF_DOMAIN}/private/report.txt"
```

### Step 5 — Save Variables

```bash
save_lab_env
```

Verify:

```bash
echo "Distribution: $DIST_ID"
echo "Domain: $CF_DOMAIN"
echo "OAC: $OAC_ID"
echo "Protected Resource: $RESOURCE_URL"
```

---

## 16. Configure the S3 Bucket Policy

### Step 1 — Generate the Policy

```bash
jq -n \
  --arg bucket "$BUCKET_NAME" \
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
  }' > configs/bucket-policy.json
```

### Step 2 — Apply Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

### Step 3 — Verify Applied Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy.json
```

### Step 4 — Verify Distribution Restriction

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/bucket-policy.json
```

Expected: The output matches `$DIST_ARN`.

### Security Explanation

| Component | Purpose |
|---|---|
| CloudFront service principal | Authorize CloudFront |
| s3:GetObject | Retrieve reports |
| AWS:SourceArn | Restrict access to the distribution |
| OAC | Authenticate origin requests |
| S3 Block Public Access | Keep reports private |

---

## 17. Establish the Healthy HTTP 200 Baseline

### Step 1 — Wait for CloudFront

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 2 — Verify Deployment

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

### Step 3 — Request the Report

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-report.txt \
  -w 'HTTP %{http_code}\n' \
  "$RESOURCE_URL"
```

Expected:

```text
HTTP 200
```

### Step 4 — Verify Content

```bash
grep "Private Customer Report" \
  evidence/healthy-report.txt
```

### Step 5 — Record Baseline

```bash
export BASELINE_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$RESOURCE_URL")
```

Verify:

```bash
test "$BASELINE_STATUS" = "200" \
  && echo "CLOUDFRONT ORIGIN BASELINE VERIFIED"
```

### Baseline Matrix

| Test | Expected |
|---|---|
| Distribution | Deployed |
| OAC | Enabled |
| S3 object | Exists |
| Bucket policy | Correct |
| CloudFront unsigned request | 200 initially |
| Direct anonymous S3 request | 403 |

**Important:** Viewer restrictions have not yet been enabled.

The unsigned HTTP 200 is only the infrastructure baseline, not the final security configuration.

---

## 18. Generate an RSA Signing Key Pair

### Step 1 — Generate Private Key

```bash
openssl genpkey \
  -algorithm RSA \
  -pkeyopt rsa_keygen_bits:2048 \
  -out secrets/private_key.pem
```

### Step 2 — Secure Private Key Permissions

```bash
chmod 600 secrets/private_key.pem
```

### Step 3 — Generate Public Key

```bash
openssl pkey \
  -in secrets/private_key.pem \
  -pubout \
  -out secrets/public_key.pem
```

### Step 4 — Validate Private Key

```bash
openssl pkey \
  -in secrets/private_key.pem \
  -check \
  -noout
```

Expected:

```text
Key is valid
```

### Step 5 — Inspect Public Key Header

```bash
head -n 1 secrets/public_key.pem
```

Expected:

```text
-----BEGIN PUBLIC KEY-----
```

### Step 6 — Verify Git Ignore

```bash
git check-ignore secrets/private_key.pem
```

Expected:

```text
secrets/private_key.pem
```

### Key Storage

| File | Purpose | GitHub |
|---|---|---|
| private_key.pem | Sign URLs | Never commit |
| public_key.pem | Register with CloudFront | Kept local in this lab |
| derived-public.pem | Verification | Kept local |

### Security Requirement

Never print the private key or copy it into public documentation.

---

## 19. Register the Public Key with CloudFront

### Step 1 — Generate Public Key Configuration

```bash
jq -n \
  --arg caller "cf010-public-${LAB_SUFFIX}" \
  --arg name "$PUBLIC_KEY_NAME" \
  --rawfile key secrets/public_key.pem '{
    CallerReference: $caller,
    Name: $name,
    EncodedKey: $key,
    Comment: "Lab 10 Signed URL Verification"
  }' > configs/public-key.json
```

### Step 2 — Validate Configuration

```bash
jq empty configs/public-key.json
```

### Step 3 — Create CloudFront Public Key

```bash
aws cloudfront create-public-key \
  --public-key-config file://configs/public-key.json \
  > evidence/public-key-created.json
```

### Step 4 — Extract Public Key ID

```bash
export PUBLIC_KEY_ID=$(jq -r \
  '.PublicKey.Id' \
  evidence/public-key-created.json)
```

### Step 5 — Save Identifier

```bash
save_lab_env
```

### Step 6 — Verify Public Key

```bash
aws cloudfront get-public-key \
  --id "$PUBLIC_KEY_ID" \
  > evidence/public-key-baseline.json
```

Inspect:

```bash
jq '{
  Id: .PublicKey.Id,
  Name: .PublicKey.PublicKeyConfig.Name
}' evidence/public-key-baseline.json
```

### Important

`PUBLIC_KEY_ID` is the identifier used by the `Key-Pair-Id` signed URL parameter.

It is not the key group ID.

---

## 20. Create the CloudFront Trusted Key Group

### Step 1 — Generate Key Group Configuration

```bash
jq -n \
  --arg name "$KEY_GROUP_NAME" \
  --arg key "$PUBLIC_KEY_ID" '{
    Name: $name,
    Items: [$key],
    Comment: "Lab 10 Trusted Signed URL Keys"
  }' > configs/key-group.json
```

### Step 2 — Create Key Group

```bash
aws cloudfront create-key-group \
  --key-group-config file://configs/key-group.json \
  > evidence/key-group-created.json
```

### Step 3 — Extract Key Group ID

```bash
export KEY_GROUP_ID=$(jq -r \
  '.KeyGroup.Id' \
  evidence/key-group-created.json)
```

### Step 4 — Save Identifier

```bash
save_lab_env
```

### Step 5 — Retrieve Key Group

```bash
aws cloudfront get-key-group \
  --id "$KEY_GROUP_ID" \
  > evidence/key-group-baseline.json
```

### Step 6 — Verify Public Key Membership

```bash
jq '.KeyGroup.KeyGroupConfig | {
  Name,
  Items
}' evidence/key-group-baseline.json
```

Expected: `Items` contains `$PUBLIC_KEY_ID`.

### Key Group Relationship

```text
Private Key (local signing service)
            |
            | signs
            v
        Signed URL
            |
            v
       CloudFront
            |
            v
       Key Group
            |
            v
        Public Key
            |
            v
    Signature Verification
```

---

## 21. Configure CloudFront to Require Signed URLs

Now we restrict viewer access.

### Step 1 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-restriction.json
```

### Step 2 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-restriction.json)
```

### Step 3 — Generate Restricted Configuration

```bash
jq \
  --arg group "$KEY_GROUP_ID" '
    .DistributionConfig
    | .DefaultCacheBehavior.TrustedKeyGroups = {
        Enabled: true,
        Quantity: 1,
        Items: [$group]
      }
    | .DefaultCacheBehavior.TrustedSigners = {
        Enabled: false,
        Quantity: 0
      }
  ' evidence/distribution-before-restriction.json \
  > configs/distribution-restricted.json
```

### Step 4 — Verify Configuration

```bash
jq '.DefaultCacheBehavior.TrustedKeyGroups' \
  configs/distribution-restricted.json
```

Expected:

```json
{
  "Enabled": true,
  "Quantity": 1,
  "Items": [
    "YOUR_KEY_GROUP_ID"
  ]
}
```

### Step 5 — Update CloudFront

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-restricted.json \
  > evidence/distribution-restriction-update.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 7 — Verify Restrictions

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultCacheBehavior.TrustedKeyGroups' \
  --output json
```

Expected:

```text
Enabled = true
Quantity = 1
```

### Important

This lab restricts the default cache behavior.

Therefore, all requests matching that behavior require signed URLs or signed cookies.

In production, you can instead protect selected paths through appropriately configured cache behaviors.

---

## 22. Verify Unsigned Requests Are Denied

### Step 1 — Request the Protected Report Without Signing

```bash
curl -sS \
  -D evidence/unsigned-headers.txt \
  -o evidence/unsigned-body.txt \
  -w 'Unsigned URL HTTP %{http_code}\n' \
  "$RESOURCE_URL"
```

Expected:

```text
Unsigned URL HTTP 403
```

### Step 2 — Inspect Response

```bash
cat evidence/unsigned-body.txt
```

### Step 3 — Inspect Headers

```bash
grep -iE \
  'HTTP/|content-type:|x-cache:|x-amz-cf-id:' \
  evidence/unsigned-headers.txt
```

### Step 4 — Verify HTTP Status

```bash
export UNSIGNED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$RESOURCE_URL")

test "$UNSIGNED_STATUS" = "403" \
  && echo "UNSIGNED ACCESS DENIED"
```

### Security Verification

| Request | Expected |
|---|---|
| CloudFront URL without signature | 403 |
| S3 anonymous URL | 403 |
| Valid signed URL | Tested next |

### Important

An unsigned HTTP 403 is expected.

It confirms that private viewer authorization is enforced.

---

## 23. Generate and Verify a Valid Signed URL

### Step 1 — Verify the Private Key

```bash
test -s secrets/private_key.pem \
  && echo "Signing key available"
```

### Step 2 — Generate Future Expiration

```bash
export EXPIRATION_EPOCH=$(date -u -d '+30 minutes' +%s)
```

Display expiration time:

```bash
date -u -d "@${EXPIRATION_EPOCH}" \
  '+%Y-%m-%d %H:%M:%S UTC'
```

### Step 3 — Generate Signed URL

```bash
export VALID_URL=$(aws cloudfront sign \
  --url "$RESOURCE_URL" \
  --key-pair-id "$PUBLIC_KEY_ID" \
  --private-key "file://$(pwd)/secrets/private_key.pem" \
  --date-less-than "$EXPIRATION_EPOCH" \
  --hash-algorithm SHA256)
```

### Step 4 — Inspect Parameters Safely

```bash
python3 - <<'PY'
import os
from urllib.parse import urlsplit, parse_qs

url = urlsplit(os.environ["VALID_URL"])
params = parse_qs(url.query)

print("Path:", url.path)
print("Expiration:", params.get("Expires", ["missing"])[0])
print("Public Key ID:", params.get("Key-Pair-Id", ["missing"])[0])
print("Hash Algorithm:", params.get("Hash-Algorithm", ["missing"])[0])
print("Signature Present:", bool(params.get("Signature")))
PY
```

Expected:

```text
Path: /private/report.txt
Expiration: <future timestamp>
Public Key ID: <your public key ID>
Hash Algorithm: SHA256
Signature Present: True
```

### Step 5 — Request the Signed URL

```bash
curl -sS \
  -D evidence/signed-healthy-headers.txt \
  -o evidence/signed-healthy-report.txt \
  -w 'Valid signed URL HTTP %{http_code}\n' \
  "$VALID_URL"
```

Expected:

```text
Valid signed URL HTTP 200
```

### Step 6 — Verify Report Content

```bash
grep "Private Customer Report" \
  evidence/signed-healthy-report.txt
```

### Step 7 — Record HTTP Status

```bash
export SIGNED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$VALID_URL")

test "$SIGNED_STATUS" = "200" \
  && echo "VALID SIGNED URL VERIFIED"
```

### Healthy Signed URL Matrix

| Check | Expected |
|---|---|
| Public key registered | Yes |
| Key group associated | Yes |
| Private key matches public key | Yes |
| URL expiration | Future |
| Requested resource | Correct |
| Signature | Valid |
| Hash algorithm | SHA256 |
| HTTP response | 200 |

**Do not begin fault injection until the valid signed URL returns HTTP 200.**

---

## 24. Fault Injection 1 — Expired Signed URL

A common production problem occurs when a customer opens a download link after its expiration.

### Step 1 — Record Incident Start

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-start.txt
```

### Step 2 — Generate an Expired Timestamp

```bash
export EXPIRED_EPOCH=$(date -u -d '5 minutes ago' +%s)
```

Verify:

```bash
date -u -d "@${EXPIRED_EPOCH}" \
  '+%Y-%m-%d %H:%M:%S UTC'
```

### Step 3 — Create Expired Signed URL

```bash
export EXPIRED_URL=$(aws cloudfront sign \
  --url "$RESOURCE_URL" \
  --key-pair-id "$PUBLIC_KEY_ID" \
  --private-key "file://$(pwd)/secrets/private_key.pem" \
  --date-less-than "$EXPIRED_EPOCH" \
  --hash-algorithm SHA256)
```

### Step 4 — Request Expired URL

```bash
curl -sS \
  -D evidence/expired-headers.txt \
  -o evidence/expired-body.txt \
  -w 'Expired URL HTTP %{http_code}\n' \
  "$EXPIRED_URL"
```

Expected:

```text
Expired URL HTTP 403
```

### Step 5 — Inspect Error

```bash
cat evidence/expired-body.txt
```

### Step 6 — Record Failure

```bash
export EXPIRED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$EXPIRED_URL")

test "$EXPIRED_STATUS" = "403" \
  && echo "EXPIRED URL FAILURE REPRODUCED"
```

### Root Cause

The URL expiration is earlier than the request time.

CloudFront rejects the request because its signed policy has expired.

### Production Considerations

- Incorrect UTC calculations.
- URLs generated with stale timestamps.
- Download links used after expiration.
- Incorrectly short expiration periods.
- Signing service clock problems.

### Important

CloudFront evaluates signed URL expiration when the HTTP request starts.

A download that begins before expiration can continue afterward under the applicable CloudFront behavior.

---

## 25. Fault Injection 2 — Incorrect Public Key ID

Now we will modify the signed URL's `Key-Pair-Id`.

### Step 1 — Verify the Valid URL Has Not Expired

```bash
date -u '+Current Unix Time: %s'
```

If necessary, regenerate the valid URL using Section 23.

### Step 2 — Replace Key-Pair-Id

```bash
export WRONG_KEY_URL=$(python3 - <<'PY'
import os
from urllib.parse import (
    urlsplit, urlunsplit,
    parse_qsl, urlencode
)

url = urlsplit(os.environ["VALID_URL"])

params = parse_qsl(
    url.query,
    keep_blank_values=True
)

params = [
    (
        key,
        "INVALID_PUBLIC_KEY_ID"
        if key == "Key-Pair-Id"
        else value
    )
    for key, value in params
]

print(urlunsplit((
    url.scheme,
    url.netloc,
    url.path,
    urlencode(params),
    url.fragment
)))
PY
)
```

### Step 3 — Inspect Key ID Safely

```bash
python3 - <<'PY'
import os
from urllib.parse import urlsplit, parse_qs

params = parse_qs(
    urlsplit(os.environ["WRONG_KEY_URL"]).query
)

print(
    "Key-Pair-Id:",
    params.get("Key-Pair-Id", ["missing"])[0]
)
PY
```

Expected:

```text
Key-Pair-Id: INVALID_PUBLIC_KEY_ID
```

### Step 4 — Request the Modified URL

```bash
curl -sS \
  -D evidence/wrong-key-headers.txt \
  -o evidence/wrong-key-body.txt \
  -w 'Wrong key ID HTTP %{http_code}\n' \
  "$WRONG_KEY_URL"
```

Expected:

```text
Wrong key ID HTTP 403
```

### Step 5 — Inspect Error

```bash
cat evidence/wrong-key-body.txt
```

### Step 6 — Verify Failure

```bash
export WRONG_KEY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$WRONG_KEY_URL")

test "$WRONG_KEY_STATUS" = "403" \
  && echo "INVALID KEY ID FAILURE REPRODUCED"
```

### Root Cause

The signed URL references an invalid public key identifier.

CloudFront cannot verify the signature using the intended trusted signing key.

### Production Causes

- Application configured with wrong public key ID.
- Key rotation incomplete.
- Public key deleted.
- Key group updated incorrectly.
- Old signing configuration deployed.
- Application uses a key from another distribution's authorization setup.

---

## 26. Fault Injection 3 — Signed Resource Path Mismatch

A signed URL authorizes the resource included in its signed policy.

We will attempt to use a signature generated for one file to access another file.

### Step 1 — Modify the Resource Path

```bash
export MODIFIED_PATH_URL="${VALID_URL/\/private\/report.txt/\/private\/other.txt}"
```

### Step 2 — Inspect the Modified Path

```bash
python3 - <<'PY'
import os
from urllib.parse import urlsplit

print(
    "Modified Path:",
    urlsplit(os.environ["MODIFIED_PATH_URL"]).path
)
PY
```

Expected:

```text
Modified Path: /private/other.txt
```

### Step 3 — Request the Modified URL

```bash
curl -sS \
  -D evidence/modified-path-headers.txt \
  -o evidence/modified-path-body.txt \
  -w 'Modified Path HTTP %{http_code}\n' \
  "$MODIFIED_PATH_URL"
```

Expected:

```text
Modified Path HTTP 403
```

### Step 4 — Verify Failure

```bash
export MODIFIED_PATH_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$MODIFIED_PATH_URL")

test "$MODIFIED_PATH_STATUS" = "403" \
  && echo "RESOURCE PATH MISMATCH REPRODUCED"
```

### Root Cause

The signature authorizes:

```text
/private/report.txt
```

But the viewer requested:

```text
/private/other.txt
```

The authorization no longer matches the requested resource.

### Security Importance

A customer should not be able to modify a valid signed link to gain access to another customer's private files.

### Fault Comparison

| Fault | Modification | Expected |
|---|---|---|
| Expired URL | Expiration in past | 403 |
| Wrong key | Incorrect Key-Pair-Id | 403 |
| Modified path | Different protected resource | 403 |
| Valid URL | No modification | 200 |

---

## 27. Investigation and Root Cause Analysis

### Investigation 1 — Inspect Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

Inspect trusted key groups:

```bash
jq '.DistributionConfig.DefaultCacheBehavior.TrustedKeyGroups' \
  evidence/distribution-investigation.json
```

Expected:

```text
Enabled = true
Quantity = 1
```

### Investigation 2 — Inspect Key Group

```bash
aws cloudfront get-key-group \
  --id "$KEY_GROUP_ID" \
  > evidence/key-group-investigation.json
```

Inspect:

```bash
jq '.KeyGroup.KeyGroupConfig.Items' \
  evidence/key-group-investigation.json
```

Expected: Your `$PUBLIC_KEY_ID`.

### Investigation 3 — Inspect Public Key

```bash
aws cloudfront get-public-key \
  --id "$PUBLIC_KEY_ID" \
  > evidence/public-key-investigation.json
```

Inspect:

```bash
jq '{
  Id: .PublicKey.Id,
  Name: .PublicKey.PublicKeyConfig.Name
}' evidence/public-key-investigation.json
```

### Investigation 4 — Verify Local Key Pair

```bash
openssl pkey \
  -in secrets/private_key.pem \
  -pubout \
  -out secrets/derived-public.pem
```

Compare:

```bash
diff -u \
  secrets/public_key.pem \
  secrets/derived-public.pem
```

Expected: No difference.

### Investigation 5 — Verify Current UTC Time

```bash
date -u '+%Y-%m-%d %H:%M:%S UTC'
date -u '+Unix Timestamp: %s'
```

### Investigation 6 — Inspect Expiration Without Revealing Signatures

```bash
python3 - <<'PY'
import os
from urllib.parse import urlsplit, parse_qs
from datetime import datetime, timezone

now = int(datetime.now(timezone.utc).timestamp())

for label, variable in [
    ("Valid", "VALID_URL"),
    ("Expired", "EXPIRED_URL"),
]:
    params = parse_qs(
        urlsplit(os.environ[variable]).query
    )

    expiry = int(params["Expires"][0])

    print(label, "expires in", expiry - now, "seconds")
PY
```

Expected:

```text
Valid expires in: positive value
Expired expires in: negative value
```

The valid URL must still be within its expiration window.

### Investigation 7 — Verify S3 Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key private/report.txt \
  > evidence/s3-investigation.json
```

### Investigation 8 — Verify OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query 'OriginAccessControl.OriginAccessControlConfig.SigningBehavior' \
  --output text
```

Expected:

```text
always
```

### Investigation 9 — Verify Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-investigation.json
```

Verify the distribution ARN:

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/bucket-policy-investigation.json
```

### Investigation Matrix

| Component | Expected Finding | Status |
|---|---|---|
| CloudFront | Deployed | Healthy |
| Trusted key group | Enabled | Healthy |
| Public key | Registered | Healthy |
| Private/public keys | Matching | Healthy |
| S3 object | Exists | Healthy |
| OAC signing | Enabled | Healthy |
| Bucket policy | Correct | Healthy |
| Expired URL | 403 | Expected failure |
| Incorrect key ID | 403 | Expected failure |
| Modified path | 403 | Expected failure |
| Valid URL | 200 before expiration | Healthy |

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did the customer receive HTTP 403? | CloudFront rejected signed URL authorization. |
| Why did authorization fail? | The URL failed expiration, trusted-key, or resource verification. |
| Why did those checks fail? | The controlled faults supplied invalid authorization information. |
| Why can this happen in production? | Signing services may use wrong keys, expired timestamps, or incorrect resources. |
| How can it be prevented? | Validate signer configuration, expiration, resource mapping, and key rotation. |

### Root Cause Statement

The HTTP 403 errors occurred because CloudFront signed URL authorization failed due to expired access, an incorrect public key identifier, or a resource mismatch.

The underlying CloudFront distribution, private S3 origin, OAC, and bucket policy remained healthy.

---

## 28. Remediation, Verification, and Monitoring

### Step 1 — Verify Signing Key

```bash
test -s secrets/private_key.pem \
  && echo "Signing key available"
```

### Step 2 — Verify Public Key ID

```bash
echo "$PUBLIC_KEY_ID"
```

### Step 3 — Generate Fresh Expiration

```bash
export NEW_EXPIRATION=$(date -u -d '+30 minutes' +%s)
```

### Step 4 — Generate a New Signed URL

```bash
export RECOVERED_URL=$(aws cloudfront sign \
  --url "$RESOURCE_URL" \
  --key-pair-id "$PUBLIC_KEY_ID" \
  --private-key "file://$(pwd)/secrets/private_key.pem" \
  --date-less-than "$NEW_EXPIRATION" \
  --hash-algorithm SHA256)
```

### Step 5 — Verify Parameters Safely

```bash
python3 - <<'PY'
import os
from datetime import datetime, timezone
from urllib.parse import urlsplit, parse_qs

url = urlsplit(os.environ["RECOVERED_URL"])
params = parse_qs(url.query)

expiry = int(params["Expires"][0])
now = int(datetime.now(timezone.utc).timestamp())

print("Resource:", url.path)
print("Key ID:", params["Key-Pair-Id"][0])
print("Hash Algorithm:",
      params.get("Hash-Algorithm", ["missing"])[0])
print("Seconds Remaining:", expiry - now)
print("Signature Present:", bool(params.get("Signature")))
PY
```

Expected:

- Correct resource path.
- Correct public key ID.
- SHA256.
- Future expiration.
- Signature present.

### Step 6 — Request the Recovered Signed URL

```bash
curl -sS \
  -D evidence/recovered-headers.txt \
  -o evidence/recovered-report.txt \
  -w 'Recovered HTTP %{http_code}\n' \
  "$RECOVERED_URL"
```

Expected:

```text
Recovered HTTP 200
```

### Step 7 — Verify Report Content

```bash
grep "Private Customer Report" \
  evidence/recovered-report.txt
```

### Step 8 — Verify Unsigned Access Remains Denied

```bash
curl -sS \
  -o /dev/null \
  -w 'Unsigned HTTP %{http_code}\n' \
  "$RESOURCE_URL"
```

Expected:

```text
Unsigned HTTP 403
```

### Step 9 — Record Recovery Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-recovery.txt
```

### Step 10 — Collect CloudWatch Metrics

Configure time window.

```bash
export START_TIME=$(date -u -d '60 minutes ago' \
  '+%Y-%m-%dT%H:%M:%SZ')

export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

Retrieve CloudFront 4xx error rate.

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

Inspect:

```bash
jq '.Datapoints' evidence/cloudfront-4xx.json
```

CloudWatch metrics may be delayed.

### Step 11 — Compare Final HTTP Statuses

```bash
export UNSIGNED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$RESOURCE_URL")

export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "$RECOVERED_URL")
```

Display:

```bash
printf '%-28s %s\n' \
  "Unsigned:" "$UNSIGNED_STATUS" \
  "Expired:" "$EXPIRED_STATUS" \
  "Wrong Key ID:" "$WRONG_KEY_STATUS" \
  "Modified Path:" "$MODIFIED_PATH_STATUS" \
  "Recovered:" "$RECOVERED_STATUS"
```

Expected:

```text
Unsigned:                     403
Expired:                      403
Wrong Key ID:                 403
Modified Path:                403
Recovered:                    200
```

### Step 12 — Create Incident Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg distribution "$DIST_ID" \
  --arg key "$PUBLIC_KEY_ID" \
  --arg group "$KEY_GROUP_ID" \
  --arg unsigned "$UNSIGNED_STATUS" \
  --arg expired "$EXPIRED_STATUS" \
  --arg wrongKey "$WRONG_KEY_STATUS" \
  --arg modified "$MODIFIED_PATH_STATUS" \
  --arg recovered "$RECOVERED_STATUS" '{
    IncidentId: $incident,
    Scenario: "CloudFront Signed URL Failure",
    DistributionId: $distribution,
    PublicKeyId: $key,
    KeyGroupId: $group,
    UnsignedHTTPStatus: $unsigned,
    ExpiredHTTPStatus: $expired,
    WrongKeyHTTPStatus: $wrongKey,
    ModifiedPathHTTPStatus: $modified,
    RecoveredHTTPStatus: $recovered,
    RootCause: "Invalid signed URL authorization",
    Remediation: "Generate a new valid signed URL",
    OriginSecurity: "Private S3 using OAC",
    SigningAlgorithm: "RSA with SHA256"
  }' > evidence/incident-summary.json
```

Inspect:

```bash
jq . evidence/incident-summary.json
```

### Recovery Matrix

| Request | During Fault | After Remediation |
|---|---|---|
| Valid authorized request | Failed in fault cases | 200 |
| Expired URL | 403 | Remains invalid |
| Wrong key ID | 403 | Remains invalid |
| Modified resource | 403 | Remains invalid |
| Unsigned URL | 403 | 403 |
| S3 public access | 403 | 403 |

### Monitoring Considerations

CloudFront 4xx metrics identify client-side failures but do not automatically identify which signed URL parameter caused a request to fail.

In production, correlate CloudFront logs with application signing events, while redacting signature parameters and avoiding the exposure of complete signed URLs.

---

## 29. Cloud Security, FinOps, and Thorough Cleanup

### 29.1 Security Best Practices

| Security Control | Purpose |
|---|---|
| Private S3 bucket | Prevent anonymous origin access |
| OAC | Authenticate CloudFront to S3 |
| Trusted key group | Define authorized public signing keys |
| Secure private key | Prevent unauthorized signed URL generation |
| Short expiration | Limit link validity |
| HTTPS | Protect bearer URLs in transit |
| Application authorization | Verify access before signing |
| Key rotation | Reduce long-term signing key exposure |
| Logging redaction | Protect signed URL credentials |
| Least-privilege IAM | Restrict configuration changes |

### 29.2 Private Key Management

Private signing keys must never be:

- Committed to GitHub.
- Embedded in public README files.
- Stored in plaintext CI/CD logs.
- Shared through public chat or tickets.
- Distributed to unauthorized services.
- Included in application frontend bundles.

Production signing systems should use appropriate secret storage and restricted signing access.

### 29.3 Signed URL Expiration

Short expiration periods reduce exposure when links are leaked.

However, extremely short expiration periods can interrupt legitimate workflows.

The correct expiration depends on:

- File size.
- Network conditions.
- Business requirements.
- Customer experience.
- Security risk.
- Application authorization model.

### 29.4 Key Rotation

Recommended rotation process:

1. Generate a new signing key pair.
2. Register the new public key.
3. Add it to the trusted key group.
4. Update the application to use the new private key.
5. Verify new signed URLs.
6. Preserve the old key temporarily if needed.
7. Allow existing URLs to expire.
8. Remove the old public key.
9. Retire the old private key securely.

### 29.5 Cost Considerations

| Resource | Potential Cost |
|---|---|
| CloudFront | Requests and data transfer |
| S3 | Storage and requests |
| CloudFront public key | No separate key registration charge |
| Trusted key group | No separate key group registration charge |
| OAC | No separate OAC charge |
| CloudWatch | Monitoring charges where applicable |
| CloudFront logging | Optional logging/storage charges |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

Actual AWS charges depend on usage and applicable pricing.

### 29.6 Restore Lab Environment

```bash
cd ~/aws-cloudfront-troubleshooting-labs/10-cloudfront-signed-url-failure

source ./lab10-resources.env
source ./lab10-tools.sh

export AWS_PAGER=""
```

### 29.7 Verify Resource Identifiers

```bash
echo "Distribution: $DIST_ID"
echo "Key Group: $KEY_GROUP_ID"
echo "Public Key: $PUBLIC_KEY_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Verify that every resource belongs to Lab 10.

### 29.8 Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

### 29.9 Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### 29.10 Remove Trusted Keys and Disable Distribution

```bash
jq '
  .DistributionConfig
  | .Enabled = false
  | .DefaultCacheBehavior.TrustedKeyGroups = {
      Enabled: false,
      Quantity: 0
    }
' evidence/distribution-before-cleanup.json \
  > configs/distribution-disabled.json
```

### 29.11 Apply CloudFront Update

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-disabled.json \
  > evidence/distribution-disabled.json
```

### 29.12 Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify:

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

### 29.13 Delete CloudFront Distribution

Retrieve latest ETag.

```bash
export DELETE_ETAG=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query ETag \
  --output text)
```

Delete:

```bash
aws cloudfront delete-distribution \
  --id "$DIST_ID" \
  --if-match "$DELETE_ETAG"
```

Verify:

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID'].Id"
```

Expected after deletion is reflected:

```json
[]
```

### 29.14 Delete Trusted Key Group

Retrieve current ETag.

```bash
export GROUP_ETAG=$(aws cloudfront get-key-group \
  --id "$KEY_GROUP_ID" \
  --query ETag \
  --output text)
```

Delete:

```bash
aws cloudfront delete-key-group \
  --id "$KEY_GROUP_ID" \
  --if-match "$GROUP_ETAG"
```

If the group is still in use, confirm that the distribution has been deleted and the change has propagated.

### 29.15 Delete CloudFront Public Key

Retrieve public key ETag.

```bash
export PUBLIC_KEY_ETAG=$(aws cloudfront get-public-key \
  --id "$PUBLIC_KEY_ID" \
  --query ETag \
  --output text)
```

Delete:

```bash
aws cloudfront delete-public-key \
  --id "$PUBLIC_KEY_ID" \
  --if-match "$PUBLIC_KEY_ETAG"
```

### 29.16 Delete OAC

Retrieve ETag.

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

Delete:

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

### 29.17 Delete S3 Objects

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 29.18 Delete S3 Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 29.19 Delete S3 Bucket

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

Verify:

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: The bucket no longer exists.

This assumes S3 Versioning was not enabled.

### 29.20 Delete Local Signing Keys

Only after confirming the signing keys are not used by other resources:

```bash
rm -f secrets/private_key.pem
rm -f secrets/public_key.pem
rm -f secrets/derived-public.pem
```

Ordinary file deletion does not guarantee forensic erasure from every storage medium. Production keys require appropriate secure lifecycle management.

### Final Cleanup Matrix

| Resource | Final State |
|---|---|
| CloudFront distribution | Deleted |
| Trusted key group | Deleted |
| CloudFront public key | Deleted |
| OAC | Deleted |
| S3 reports | Deleted |
| S3 bucket policy | Removed |
| S3 bucket | Deleted |
| Local signing keys | Removed |
| Private evidence | Retained locally as appropriate |
| Production infrastructure | Unchanged |

---

## 30. Interview Preparation, Repository Structure, and Final Outcome

### Interview Questions and Answers

#### Question 1 — What is a CloudFront signed URL?

A URL containing cryptographic authorization information that allows temporary access to protected CloudFront resources.

#### Question 2 — What causes a signed URL to return HTTP 403?

Common causes include expired URLs, invalid signatures, incorrect public key IDs, modified resources, and missing trusted key group configuration.

#### Question 3 — What is a trusted key group?

A CloudFront resource containing public keys used to verify signed URLs and signed cookies.

#### Question 4 — What is the difference between a public and private key?

The private key signs authorization policies.

The public key verifies the resulting signatures.

#### Question 5 — What is Key-Pair-Id?

The CloudFront public key identifier included in a signed URL.

#### Question 6 — Does Key-Pair-Id refer to the trusted key group?

No.

It identifies the public key.

#### Question 7 — What is a canned policy?

A policy that restricts a signed URL to a resource and expiration time without embedding full custom policy JSON.

#### Question 8 — What is a custom policy?

A policy supporting additional restrictions such as optional start times, IP restrictions, and wildcard resources.

#### Question 9 — Why can a modified resource path cause HTTP 403?

The modified URL requests a resource not authorized by the original signed policy.

#### Question 10 — What is the difference between CloudFront signed URLs and S3 presigned URLs?

CloudFront signed URLs use CloudFront's trusted public-key verification.

S3 presigned URLs use AWS Signature Version 4 authorization against S3.

#### Question 11 — Does OAC replace signed URLs?

No.

OAC protects the CloudFront-to-S3 connection.

Signed URLs protect viewer access to CloudFront.

#### Question 12 — How do you investigate a signed URL failure?

I verify expiration, signature, public key ID, trusted key group, resource path, signing algorithm, distribution behavior, and origin permissions.

#### Question 13 — Why should signed URLs use HTTPS?

HTTPS helps prevent interception of URLs that grant temporary access to private content.

#### Question 14 — Can someone share a signed URL with another person?

Yes.

Anyone possessing the complete valid URL may be able to access the resource during its validity period.

#### Question 15 — How should signing keys be rotated?

Add a new public key, update the signer, verify newly generated URLs, allow an appropriate overlap period, and retire the old key.

#### Question 16 — Can CloudFront return HTTP 403 when S3 is healthy?

Yes.

CloudFront can reject a viewer's signed URL before contacting S3.

#### Question 17 — What is the benefit of trusted key groups?

They support IAM-managed public key administration and signing-key rotation without relying on legacy root-account CloudFront key pairs.

#### Question 18 — What does Expires represent?

The Unix timestamp after which the canned-policy signed URL is no longer valid for new requests.

#### Question 19 — When would you choose signed cookies instead of signed URLs?

When an application needs to authorize access to multiple protected files, such as related video segments or a collection of assets.

#### Question 20 — How would you explain this lab during a Cloud Security Engineering interview?

I deployed a CloudFront distribution backed by a private Amazon S3 bucket protected through Origin Access Control.

I generated an RSA-2048 signing key pair, registered the public key with CloudFront, created a trusted key group, and configured the distribution to require signed URLs.

After verifying that a valid signed URL returned HTTP 200 and an unsigned URL returned HTTP 403, I reproduced three failure scenarios: an expired signed URL, an incorrect public key ID, and a modified resource path.

I investigated the CloudFront trusted key group, public key configuration, URL parameters, expiration timestamps, cryptographic signing configuration, S3 object availability, and OAC permissions.

I identified invalid viewer authorization as the cause of the HTTP 403 responses.

I regenerated a correctly signed URL using the authorized public key ID, correct resource path, and future expiration time.

The regenerated URL returned HTTP 200, while unsigned and invalid requests remained denied.

Finally, I deleted the temporary CloudFront, key group, public key, OAC, and S3 resources.

This lab demonstrated secure CDN design, signed URL troubleshooting, public-key cryptography, AWS CLI automation, incident investigation, and least-privilege content delivery.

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
└── 10-cloudfront-signed-url-failure/
    │
    ├── README.md
    ├── .gitignore
    ├── lab10-tools.sh
    │
    ├── site/
    │   └── private/
    │       ├── report.txt
    │       └── other.txt
    │
    ├── secrets/                        # Local only
    │   ├── private_key.pem
    │   ├── public_key.pem
    │   └── derived-public.pem
    │
    ├── configs/                        # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   ├── public-key.json
    │   ├── key-group.json
    │   ├── distribution-restricted.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                       # Local only
    │   ├── s3-public-access.json
    │   ├── report-metadata.json
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── distribution-created.json
    │   ├── bucket-policy.json
    │   ├── healthy-headers.txt
    │   ├── healthy-report.txt
    │   ├── public-key-created.json
    │   ├── public-key-baseline.json
    │   ├── key-group-created.json
    │   ├── key-group-baseline.json
    │   ├── distribution-before-restriction.json
    │   ├── distribution-restriction-update.json
    │   ├── unsigned-headers.txt
    │   ├── unsigned-body.txt
    │   ├── signed-healthy-headers.txt
    │   ├── signed-healthy-report.txt
    │   ├── expired-headers.txt
    │   ├── expired-body.txt
    │   ├── wrong-key-headers.txt
    │   ├── wrong-key-body.txt
    │   ├── modified-path-headers.txt
    │   ├── modified-path-body.txt
    │   ├── distribution-investigation.json
    │   ├── key-group-investigation.json
    │   ├── public-key-investigation.json
    │   ├── s3-investigation.json
    │   ├── bucket-policy-investigation.json
    │   ├── recovered-headers.txt
    │   ├── recovered-report.txt
    │   ├── cloudfront-4xx.json
    │   └── incident-summary.json
    │
    └── lab10-resources.env             # Local only
```

Generated resources and evidence are local-only and intentionally excluded from Git tracking.

Files under `secrets/` should not be committed under any circumstances.

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Create Private S3] --> B[Create CloudFront and OAC]
    B --> C[Verify HTTP 200 Baseline]
    C --> D[Generate RSA Signing Keys]
    D --> E[Register CloudFront Public Key]
    E --> F[Create Trusted Key Group]
    F --> G[Require Signed URLs]
    G --> H[Verify Unsigned HTTP 403]
    H --> I[Generate Valid Signed URL]
    I --> J[Verify Signed HTTP 200]
    J --> K[Inject Expired URL]
    K --> L[Inject Incorrect Key ID]
    L --> M[Inject Modified Resource Path]
    M --> N[Investigate Signature Authorization]
    N --> O[Identify Root Causes]
    O --> P[Regenerate Valid Signed URL]
    P --> Q[Verify HTTP 200 Recovery]
    Q --> R[Confirm Unauthorized Access Denied]
    R --> S[Delete Temporary Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | Private CDN content delivery |
| Cloud Security | Signed URL authorization |
| CloudFront | Trusted key groups |
| CloudFront | Public key configuration |
| CloudFront | Restricted cache behaviors |
| Cryptography | RSA-2048 and SHA-256 |
| Amazon S3 | Private origin access |
| OAC | SigV4 origin authentication |
| Linux | OpenSSL, curl, jq |
| Bash | Variables and automation |
| AWS CLI | Resource management and URL signing |
| Incident Response | Fault injection and Five Whys |
| DevSecOps | Secure signing and authorization testing |
| CloudWatch | 4xx error investigation |
| FinOps | Cost-aware resource cleanup |

### Lessons Learned

- Signed URL authorization is separate from origin authorization.
- OAC does not replace signed URLs.
- CloudFront trusted key groups contain public keys.
- Private signing keys must remain secret.
- `Key-Pair-Id` identifies a public key, not a key group.
- Expired signed URLs return HTTP 403.
- Incorrect key IDs can cause authorization failure.
- Modifying an authorized resource path invalidates access.
- Signed URL generation must use the correct private key.
- URL expiration must be calculated correctly.
- Signed URLs should be treated as bearer credentials.
- Valid signed URLs should use HTTPS.
- Signing-key rotation requires coordination.
- CloudFront can reject viewer access before contacting S3.
- CloudWatch 4xx metrics alone may not identify the precise authorization failure.
- Private origin access should remain enforced during remediation.
- Temporary AWS resources and keys must be removed after testing.

### Incident Resolution Summary

| Field | Expected Resolution |
|---|---|
| Incident ID | INC-CF-010 |
| Original Symptom | Signed URL returns HTTP 403 |
| Failure Layer | Viewer Authorization |
| Fault 1 | Expired URL |
| Fault 2 | Incorrect Public Key ID |
| Fault 3 | Modified Resource |
| Root Cause | Invalid Signed URL Authorization |
| Remediation | Generate Valid Signed URL |
| Valid Signed Request | HTTP 200 |
| Expired Request | HTTP 403 |
| Wrong Key Request | HTTP 403 |
| Modified Path Request | HTTP 403 |
| Unsigned Request | HTTP 403 |
| S3 Direct Anonymous Access | HTTP 403 |
| Origin Security | Preserved |
| Preventive Control | Secure signing and key management |
| Cleanup | Remove AWS Resources and Local Keys |

### Final Outcome

This lab demonstrates how CloudFront signed URL failures can prevent authorized customers from accessing private content even when the CDN and S3 origin are working correctly.

Successful completion requires establishing a healthy distribution, configuring public-key cryptography and trusted key groups, verifying valid signed URL access, reproducing authorization failures, investigating their causes, and restoring valid access without weakening the security configuration.

The troubleshooting methodology applies to production document delivery, premium content distribution, secure downloads, private media platforms, and Cloud Security Engineering operations.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront Signed URLs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html)
- [CloudFront Trusted Signers and Key Groups](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-trusted-signers.html)
- [Creating Canned-Policy Signed URLs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-creating-signed-url-canned-policy.html)
- [Creating Custom-Policy Signed URLs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-creating-signed-url-custom-policy.html)
- [Choose Between Signed URLs and Signed Cookies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-choosing-signed-urls-cookies.html)
- [AWS CLI — CloudFront Sign](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/sign.html)
- [AWS CLI — Create Public Key](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/create-public-key.html)
- [AWS CLI — Create Key Group](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/create-key-group.html)
- [AWS CLI — Delete Key Group](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/delete-key-group.html)
- [AWS CLI — Delete Public Key](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/delete-public-key.html)
- [CloudFront HTTP 403 Troubleshooting](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [Restrict Access to S3 Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 10 — Amazon CloudFront Signed URL Failure**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting