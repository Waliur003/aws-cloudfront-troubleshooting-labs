# Lab 05 — Amazon CloudFront Origin Access Control (OAC) Failure

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `403 AccessDenied` error caused by an incorrect Origin Access Control (OAC) signing configuration.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, application assets, images, documents, and other content through globally distributed edge locations.

Organizations commonly use CloudFront with Amazon S3 to deliver static websites and application content while keeping the S3 origin private.

CloudFront Origin Access Control allows CloudFront to authenticate requests to supported origins using AWS Signature Version 4 (SigV4).

For private S3 origins, CloudFront commonly uses OAC with the following settings:

- Signing protocol: `sigv4`
- Signing behavior: `always`
- Origin type: `s3`

The S3 bucket policy grants the CloudFront service principal permission to retrieve objects and restricts the permission to a specific CloudFront distribution using `AWS:SourceArn`.

However, an incorrect OAC configuration can prevent CloudFront from authenticating to the private origin.

Common causes of CloudFront OAC failures include:

- OAC signing disabled.
- Incorrect OAC signing behavior.
- OAC not attached to the origin.
- Incorrect OAC ID.
- Incorrect S3 bucket policy.
- Missing `s3:GetObject` permission.
- Incorrect `AWS:SourceArn` condition.
- Incorrect S3 origin endpoint.
- Missing KMS permissions for encrypted S3 objects.
- Changes that have not fully propagated.
- Cached HTTP 403 error responses.

This lab uses a private Amazon S3 bucket, a CloudFront distribution, Origin Access Control, AWS CLI, Bash, and Linux troubleshooting tools.

A controlled authentication failure is introduced by changing the OAC signing behavior from `always` to `never`.

The S3 bucket remains private, the bucket policy remains correctly configured, and the requested objects remain present throughout the incident.

CloudFront then sends unsigned requests to the private S3 origin, resulting in HTTP 403 AccessDenied.

The investigation follows a production-style troubleshooting workflow to identify the OAC signing issue, verify the bucket policy, confirm object availability, restore authenticated origin requests, and verify HTTP 200 recovery.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-005 |
| Incident Title | CloudFront Origin Access Control Failure |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch, CloudTrail |
| Category | Content Delivery Security |
| Subcategory | Origin Authentication Failure |
| Severity | SEV-2 — Application Access Failure |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | Origin Access Control |
| Signing Protocol | SigV4 |
| Healthy Signing Behavior | always |
| Faulty Signing Behavior | never |
| HTTP Error | 403 Forbidden |
| S3 Error | AccessDenied |
| Affected Resource | CloudFront-served S3 objects |
| Root Cause | OAC request signing disabled |
| Remediation | Restore SigningBehavior to always |
| Expected Recovery | HTTP 200 OK |
| Incident Type | Controlled fault injection |
| Cleanup | Delete CloudFront, OAC, and S3 resources |

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront Origin Access Control.
- Differentiate OAC from Origin Access Identity.
- Create a private S3 origin.
- Enable S3 Block Public Access.
- Configure CloudFront Origin Access Control.
- Understand SigV4 request signing.
- Configure OAC signing behavior.
- Create a CloudFront distribution using AWS CLI.
- Attach an OAC to a private S3 origin.
- Configure a least-privilege S3 bucket policy.
- Understand the CloudFront service principal.
- Restrict origin access using `AWS:SourceArn`.
- Establish a healthy HTTP 200 baseline.
- Simulate an OAC authentication failure.
- Reproduce HTTP 403 AccessDenied.
- Investigate CloudFront response headers.
- Inspect OAC configuration with AWS CLI.
- Compare healthy and faulty configurations.
- Verify S3 object existence.
- Investigate S3 bucket policies.
- Troubleshoot cached HTTP errors.
- Restore SigV4 request signing.
- Verify successful application recovery.
- Investigate CloudWatch 4xx metrics.
- Apply cloud security best practices.
- Perform Five Whys root cause analysis.
- Safely delete all temporary resources.
- Explain OAC troubleshooting during interviews.

---

## 03. Production Incident Scenario

A company hosts its static application content in a private Amazon S3 bucket.

The company uses Amazon CloudFront to distribute the content securely to customers.

CloudFront authenticates to the S3 origin using Origin Access Control.

The bucket policy allows only the intended CloudFront distribution to retrieve objects.

The website contains three objects.

| Object | Purpose |
|---|---|
| healthy.html | Establish a healthy baseline |
| fault-\<suffix\>.html | Reproduce the authentication failure |
| recovery-\<suffix\>.html | Verify recovery |

Initially, CloudFront successfully retrieves application content.

After an infrastructure configuration change, customers begin receiving HTTP 403 errors.

The CloudFront distribution remains deployed.

The S3 bucket policy is still correct.

The requested objects still exist.

However, OAC signing has been disabled.

### Reported Symptoms

| Request | Expected Response During Incident |
|---|---|
| CloudFront request before fault | HTTP 200 |
| CloudFront request after signing disabled | HTTP 403 |
| Direct anonymous S3 request | HTTP 403 |
| Authenticated S3 object lookup | Successful |
| CloudFront distribution status | Deployed |
| S3 object availability | Present |

### Customer Impact

- Customers cannot retrieve application content.
- Previously working website assets become inaccessible.
- Static content delivery fails.
- The application may become partially or completely unavailable.
- Customers receive HTTP 403 AccessDenied.
- Security controls remain active, but authentication is misconfigured.

### Engineering Responsibility

The Cloud Engineering team must determine whether the failure originates from:

- CloudFront distribution configuration.
- Origin Access Control association.
- OAC request signing.
- S3 bucket policy.
- S3 object availability.
- Incorrect distribution ARN.
- S3 Block Public Access.
- Object encryption permissions.
- CloudFront error caching.

The investigation must restore secure access without making the S3 bucket public.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[Amazon CloudFront]
    B --> C{CloudFront Cache}
    C -->|Hit| D[Return Cached Content]
    C -->|Miss| E[Origin Access Control]
    E -->|SigV4 Signed Request| F[Private S3 Bucket]
    F --> G{Bucket Policy}
    G -->|Authorized Distribution| H[S3 Object]
    H --> I[HTTP 200 OK]
    I --> B
    B --> A
    D --> A
```

### Healthy Request Workflow

1. A customer requests an application object.
2. CloudFront receives the HTTPS request.
3. CloudFront evaluates its cache behavior.
4. CloudFront identifies the configured S3 origin.
5. OAC signs the origin request using SigV4.
6. S3 evaluates the authenticated request.
7. The bucket policy verifies the CloudFront service principal.
8. The policy checks the distribution ARN.
9. S3 authorizes the `s3:GetObject` request.
10. S3 returns the requested object.
11. CloudFront returns HTTP 200 to the viewer.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| S3 bucket | Private |
| S3 Block Public Access | Enabled |
| Origin Access Control | Attached |
| Signing protocol | sigv4 |
| Signing behavior | always |
| Bucket policy | Allows specific CloudFront distribution |
| S3 objects | Present |
| CloudFront response | HTTP 200 |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|GET /fault.html| B[Amazon CloudFront]
    B --> C[Origin Access Control]
    C --> D{SigningBehavior}
    D -->|never| E[Unsigned Origin Request]
    E --> F[Private Amazon S3 Bucket]
    F --> G{S3 Authorization}
    G -->|Not Authorized| H[AccessDenied]
    H --> I[HTTP 403 Forbidden]
    I --> B
    B --> A
```

The CloudFront distribution remains enabled.

The requested S3 objects remain available.

The S3 bucket policy remains unchanged.

However, the OAC signing behavior has been changed from:

```text
always
```

to:

```text
never
```

CloudFront no longer signs origin requests.

The private S3 bucket rejects the unauthenticated request.

### Fault Comparison

| Component | Healthy | Faulty |
|---|---|---|
| CloudFront distribution | Deployed | Deployed |
| S3 bucket | Private | Private |
| S3 bucket policy | Correct | Correct |
| OAC attached | Yes | Yes |
| Signing protocol | sigv4 | sigv4 |
| Signing behavior | always | never |
| Requested object | Exists | Exists |
| Origin authentication | Successful | Failed |
| HTTP response | 200 | 403 |

### Important

An OAC can remain attached to an origin even when its signing behavior is disabled.

Therefore, verifying the OAC ID alone is insufficient.

The actual signing configuration must also be inspected.

---

## 06. Understanding HTTP 403 AccessDenied

HTTP 403 indicates that a request was understood but access was denied.

For example, a customer requests:

```text
https://d123example.cloudfront.net/healthy.html
```

CloudFront attempts to retrieve:

```text
s3://example-private-bucket/healthy.html
```

If CloudFront sends an unauthenticated request to a private bucket, S3 denies access.

A typical error response may contain:

```xml
<Error>
    <Code>AccessDenied</Code>
    <Message>Access Denied</Message>
</Error>
```

### Common HTTP Status Codes

| HTTP Code | Meaning | Common CloudFront Cause |
|---|---|---|
| 200 | OK | Successful content delivery |
| 301 | Moved Permanently | Redirect |
| 302 | Found | Temporary redirect |
| 403 | Forbidden | Origin authorization failure |
| 404 | Not Found | Missing origin resource |
| 500 | Internal Server Error | Application failure |
| 502 | Bad Gateway | Origin connection or TLS failure |
| 503 | Service Unavailable | Origin unavailable |
| 504 | Gateway Timeout | Origin response timeout |

### Important Difference

HTTP 403 does not always mean that the object is missing.

An object can exist in S3 but remain inaccessible because of:

- Missing IAM permissions.
- Incorrect bucket policy.
- Invalid OAC configuration.
- Missing KMS permissions.
- Explicit deny statements.
- Unauthorized access attempts.

---

## 07. Understanding Origin Access Control

Origin Access Control is a CloudFront feature that allows CloudFront to send authenticated requests to supported origins.

For Amazon S3, OAC commonly uses AWS Signature Version 4.

### Main OAC Components

| Component | Purpose |
|---|---|
| OAC ID | Identifies the origin access control |
| Name | Human-readable OAC identifier |
| SigningProtocol | Specifies the signing protocol |
| SigningBehavior | Controls when requests are signed |
| OriginAccessControlOriginType | Specifies the supported origin type |

### Signing Protocol

```text
sigv4
```

SigV4 is the AWS request-signing process used to authenticate many AWS service API requests.

### Why OAC Matters

Without a properly configured private-origin access mechanism, organizations may be tempted to make S3 buckets publicly readable.

OAC supports a stronger design by allowing CloudFront to retrieve private objects while restricting direct public S3 access.

### Benefits

- Authenticated S3 origin requests.
- Distribution-specific bucket policies.
- Support for modern AWS Regions.
- Integration with supported SSE-KMS configurations.
- Improved private-origin access management.
- No need for public-read S3 bucket permissions.

---

## 08. OAC vs. Origin Access Identity

Before OAC, CloudFront commonly used Origin Access Identity (OAI) to access private S3 origins.

AWS recommends OAC for supported modern S3 configurations.

| Feature | OAC | OAI |
|---|---|---|
| Origin authentication | SigV4 request signing | CloudFront origin identity |
| Modern AWS Region support | Yes | More limited |
| SSE-KMS integration | Supported with correct permissions | Limited |
| Dynamic S3 requests | Supported | Limited |
| Recommended for new S3 configurations | Yes | No |
| Private S3 access | Yes | Yes |
| Distribution-specific policy | Yes | Possible with different policy structure |

### Important

OAC is designed for supported S3 origins using S3 REST endpoints.

S3 static website endpoints are treated as custom origins and do not support OAC or OAI.

### Example S3 REST Endpoint

```text
example-bucket.s3.us-east-1.amazonaws.com
```

### Example S3 Website Endpoint

```text
example-bucket.s3-website-us-east-1.amazonaws.com
```

This lab uses the S3 REST endpoint.

---

## 09. Understanding OAC Signing Behavior

OAC signing behavior determines whether CloudFront authenticates origin requests.

### SigningBehavior = always

CloudFront signs every origin request.

```text
SigningBehavior = always
```

This is the recommended setting for the private S3 origin in this lab.

### SigningBehavior = never

CloudFront does not sign origin requests.

```text
SigningBehavior = never
```

This disables OAC request signing for every origin that uses the OAC.

### SigningBehavior = no-override

CloudFront signs the origin request when the viewer request does not contain an Authorization header.

If a viewer Authorization header is present, CloudFront can forward it instead, subject to the required cache policy configuration.

### Comparison

| Signing Behavior | CloudFront Action | Private S3 Outcome |
|---|---|---|
| always | Signs origin requests | Authorized when policy permits |
| never | Does not sign | Normally denied |
| no-override | Conditional signing | Depends on request and configuration |

### Production Risk

Changing a shared OAC to `never` can affect multiple CloudFront origins and distributions.

Always identify which distributions use an OAC before modifying it.

This lab creates a dedicated OAC to prevent changes to unrelated resources.

---

## 10. Prerequisites and Safety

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

| Service | Permissions |
|---|---|
| STS | GetCallerIdentity |
| S3 | CreateBucket |
| S3 | PutBucketPublicAccessBlock |
| S3 | GetBucketPublicAccessBlock |
| S3 | PutBucketPolicy |
| S3 | GetBucketPolicy |
| S3 | DeleteBucketPolicy |
| S3 | ListBucket |
| S3 | PutObject |
| S3 | GetObject |
| S3 | DeleteObject |
| S3 | DeleteBucket |
| CloudFront | CreateOriginAccessControl |
| CloudFront | GetOriginAccessControl |
| CloudFront | UpdateOriginAccessControl |
| CloudFront | DeleteOriginAccessControl |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | ListDistributions |
| CloudWatch | GetMetricStatistics |

### Safety Requirements

- Use a dedicated AWS sandbox account.
- Create a unique S3 bucket.
- Create a dedicated OAC.
- Create a separate CloudFront distribution.
- Never modify production OAC configurations.
- Keep S3 Block Public Access enabled.
- Never grant anonymous public-read permission.
- Do not commit AWS credentials.
- Preserve troubleshooting evidence locally.
- Restore signing behavior after fault injection.
- Delete all temporary resources after testing.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

```bash
sudo apt update
```

Install the required utilities.

```bash
sudo apt install -y \
  curl \
  jq \
  python3 \
  git
```

Verify installed tools.

```bash
aws --version
jq --version
curl --version
python3 --version
git --version
```

Verify AWS authentication.

```bash
aws sts get-caller-identity
```

Example output:

```json
{
    "UserId": "EXAMPLEUSERID",
    "Account": "123456789012",
    "Arn": "arn:aws:iam::123456789012:user/lab-user"
}
```

Configure the AWS Region.

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
```

Retrieve the AWS account ID.

```bash
export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)
```

Verify:

```bash
echo "$AWS_REGION"
echo "$ACCOUNT_ID"
```

---

## 12. Configure Lab Directory and Variables

Navigate to the repository root.

```bash
cd ~/aws-cloudfront-troubleshooting-labs
```

Create the lab folder.

```bash
mkdir -p 05-origin-access-control-failure
cd 05-origin-access-control-failure
```

Create working directories.

```bash
mkdir -p site configs evidence
```

Configure lab variables.

```bash
export INCIDENT_ID="INC-CF-005"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf-005-oac-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf005-oac-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
```

The cache policy is AWS-managed `CachingDisabled`.

This avoids ordinary content caching during the investigation.

Create `.gitignore`.

```bash
cat > .gitignore <<'EOF'
# Investigation evidence
evidence/

# Generated AWS configurations
configs/

# Resource identifiers
lab05-resources.env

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

Create a helper function to preserve AWS resource identifiers.

```bash
save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX BUCKET_NAME OAC_NAME \
      ORIGIN_ID CACHE_POLICY_ID OAC_ID DIST_ID \
      CF_DOMAIN DIST_ARN
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab05-resources.env
}
```

Save initial variables.

```bash
save_lab_env

chmod 600 lab05-resources.env
```

To restore the environment after opening a new terminal:

```bash
source lab05-resources.env
export AWS_PAGER=""
```

---

## 13. Create the Private Amazon S3 Bucket

### Step 1 — Create S3 Bucket

```bash
aws s3api create-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

For `us-east-1`, no location constraint is required.

### Step 2 — Enable S3 Block Public Access

```bash
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

### Step 3 — Verify Public Access Settings

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  > evidence/public-access-baseline.json
```

Inspect the result.

```bash
jq . evidence/public-access-baseline.json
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

### Step 4 — Verify Bucket Accessibility

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

A successful authenticated request normally produces no terminal output.

### Security Verification

| Setting | Expected |
|---|---|
| BlockPublicAcls | true |
| IgnorePublicAcls | true |
| BlockPublicPolicy | true |
| RestrictPublicBuckets | true |
| Anonymous object access | Denied |

---

## 14. Create Website Application Files

We will create three separate HTML files.

This allows the healthy, faulty, and recovered states to be tested using different object paths.

### Step 1 — Create Healthy Object

```bash
cat > site/healthy.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront OAC Lab</title>
</head>
<body>
    <h1>Healthy OAC - HTTP 200</h1>
    <p>CloudFront SigV4 origin signing works.</p>
</body>
</html>
EOF
```

### Step 2 — Create Fault-Test Object

```bash
cat > "site/fault-${LAB_SUFFIX}.html" <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront OAC Failure</title>
</head>
<body>
    <h1>OAC Signing Failure Investigation</h1>
    <p>This object exists but unsigned access must be denied.</p>
</body>
</html>
EOF
```

### Step 3 — Create Recovery Object

```bash
cat > "site/recovery-${LAB_SUFFIX}.html" <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront OAC Recovery</title>
</head>
<body>
    <h1>OAC Signing Restored - HTTP 200</h1>
    <p>CloudFront can authenticate to the private S3 origin again.</p>
</body>
</html>
EOF
```

### Step 4 — Verify Local Files

```bash
ls -lh site/
```

Expected object names:

```text
healthy.html
fault-<unique-suffix>.html
recovery-<unique-suffix>.html
```

The unique suffix is generated automatically.

---

## 15. Upload Application Objects to S3

Upload all HTML objects.

```bash
aws s3 cp site/ \
  "s3://${BUCKET_NAME}/" \
  --recursive \
  --content-type text/html \
  --cache-control "no-store"
```

Verify uploaded objects.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  | tee evidence/s3-objects.txt
```

Verify an object exists.

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key healthy.html \
  > evidence/healthy-object-metadata.json
```

Inspect metadata.

```bash
jq '{
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/healthy-object-metadata.json
```

### Verify Anonymous S3 Access Is Blocked

```bash
curl -sS \
  -o /dev/null \
  -w 'Direct S3 HTTP %{http_code}\n' \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/healthy.html"
```

Expected:

```text
Direct S3 HTTP 403
```

This is correct because the bucket must remain private.

---

## 16. Create CloudFront Origin Access Control

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "CloudFront OAC Failure Lab 05",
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

Verify:

```bash
echo "$OAC_ID"
```

Save the resource identifier.

```bash
save_lab_env
```

### Step 4 — Retrieve OAC Configuration

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-baseline.json
```

### Step 5 — Inspect Signing Settings

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  Name,
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-baseline.json
```

Expected relevant settings:

```json
{
    "SigningProtocol": "sigv4",
    "SigningBehavior": "always",
    "OriginAccessControlOriginType": "s3"
}
```

The actual response also includes the generated OAC name.

### OAC Configuration Explanation

| Setting | Value | Purpose |
|---|---|---|
| Name | Unique lab name | Identify OAC |
| SigningProtocol | sigv4 | Authenticate requests |
| SigningBehavior | always | Sign every origin request |
| OriginAccessControlOriginType | s3 | Identify S3 origin |

---

## 17. Create the CloudFront Distribution

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf005-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 05 CloudFront Origin Access Control Failure",
    Enabled: true,
    DefaultRootObject: "healthy.html",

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

### Step 3 — Create Distribution

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > evidence/distribution-created.json
```

### Step 4 — Extract Distribution ID

```bash
export DIST_ID=$(jq -r \
  '.Distribution.Id' \
  evidence/distribution-created.json)
```

### Step 5 — Extract CloudFront Domain

```bash
export CF_DOMAIN=$(jq -r \
  '.Distribution.DomainName' \
  evidence/distribution-created.json)
```

### Step 6 — Extract Distribution ARN

```bash
export DIST_ARN=$(jq -r \
  '.Distribution.ARN' \
  evidence/distribution-created.json)
```

### Step 7 — Save Identifiers

```bash
save_lab_env
```

Verify:

```bash
echo "Distribution ID: $DIST_ID"
echo "CloudFront Domain: $CF_DOMAIN"
echo "Distribution ARN: $DIST_ARN"
echo "OAC ID: $OAC_ID"
```

### Important Distribution Settings

| Configuration | Value |
|---|---|
| Default root object | healthy.html |
| Origin type | Private S3 REST |
| OAC | Attached |
| Viewer protocol | Redirect to HTTPS |
| Cache policy | CachingDisabled |
| Allowed methods | GET, HEAD |
| Error caching minimum TTL | 0 |
| Default certificate | CloudFront |
| Price class | PriceClass_100 |

CloudFront still applies a minimum error caching duration of approximately one second for S3 origins when an error caching minimum TTL of zero is configured.

---

## 18. Configure the Least-Privilege S3 Bucket Policy

The bucket policy authorizes the CloudFront distribution to retrieve S3 objects.

The policy uses the CloudFront service principal and a distribution-specific ARN condition.

### Step 1 — Generate Bucket Policy

```bash
jq -n \
  --arg bucket "$BUCKET_NAME" \
  --arg distribution "$DIST_ARN" '{
    Version: "2012-10-17",

    Statement: [{
      Sid: "AllowOnlyLabCloudFrontDistribution",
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

### Step 2 — Inspect Policy

```bash
jq . configs/bucket-policy.json
```

### Step 3 — Apply Bucket Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

### Step 4 — Retrieve Applied Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-baseline.json
```

### Step 5 — Verify Required Permission

```bash
jq -e \
  --arg arn "$DIST_ARN" '
    any(.Statement[];
      .Effect == "Allow"
      and .Principal.Service == "cloudfront.amazonaws.com"
      and .Action == "s3:GetObject"
      and .Condition.StringEquals."AWS:SourceArn" == $arn
    )
  ' evidence/bucket-policy-baseline.json
```

Expected output:

```text
true
```

### Bucket Policy Explanation

| Policy Element | Purpose |
|---|---|
| CloudFront service principal | Authorize CloudFront |
| s3:GetObject | Retrieve objects |
| S3 object ARN | Limit permission to bucket objects |
| AWS:SourceArn | Restrict access to the intended distribution |
| Effect Allow | Grant specified access |

### Security Importance

The bucket does not require public-read access.

CloudFront uses signed requests and distribution-specific authorization.

The bucket policy must remain unchanged during this lab's fault injection.

---

## 19. Wait for CloudFront Deployment

### Step 1 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 2 — Verify Distribution

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Id:Id,Status:Status,Domain:DomainName,Enabled:DistributionConfig.Enabled}' \
  --output table
```

Expected:

```text
Status: Deployed
Enabled: True
```

### Step 3 — Verify OAC Attachment

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].OriginAccessControlId' \
  --output text
```

Expected: The returned ID matches `$OAC_ID`.

### Step 4 — Save Distribution Evidence

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

### Step 5 — Display Application URL

```bash
echo "https://${CF_DOMAIN}"
```

CloudFront deployment can take several minutes.

If the AWS CLI waiter times out, inspect the distribution status and run the waiter again.

---

## 20. Establish the Healthy HTTP 200 Baseline

Before introducing the fault, verify that CloudFront can retrieve existing S3 objects.

### Test 1 — Retrieve Healthy Object

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/healthy.html"
```

Expected:

```text
HTTP 200
```

### Test 2 — Inspect Response Body

```bash
cat evidence/healthy-body.html
```

Expected HTML includes:

```html
<h1>Healthy OAC - HTTP 200</h1>
```

### Test 3 — Verify OAC Signing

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

### Test 4 — Record Healthy Status

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/healthy.html")
```

Verify:

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "OAC HEALTHY BASELINE VERIFIED"
```

### Test 5 — Verify Direct S3 Access Is Denied

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/healthy.html"
```

Expected:

```text
HTTP 403
```

### Test 6 — Verify S3 Objects Exist

```bash
aws s3 ls "s3://${BUCKET_NAME}/"
```

The three HTML objects should exist.

### Healthy Baseline Matrix

| Component | Expected |
|---|---|
| Distribution | Deployed |
| OAC attached | Yes |
| SigV4 | Enabled |
| Signing behavior | always |
| Bucket policy | Correct |
| S3 objects | Present |
| Direct anonymous S3 | 403 |
| CloudFront | 200 |

Do not inject the fault until CloudFront successfully returns HTTP 200.

---

## 21. Fault Injection — Disable OAC Request Signing

We will deliberately disable request signing on the dedicated lab OAC.

This changes how CloudFront authenticates to the origin.

The S3 bucket policy and S3 objects will remain unchanged.

### Step 1 — Verify Target Resources

```bash
echo "OAC ID: $OAC_ID"
echo "Distribution ID: $DIST_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm that these resources belong only to this lab.

### Step 2 — Back Up OAC Configuration

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-before-fault.json
```

### Step 3 — Extract OAC ETag

```bash
export OAC_ETAG=$(jq -r \
  '.ETag' \
  evidence/oac-before-fault.json)
```

### Step 4 — Generate Faulty Configuration

```bash
jq '
  .OriginAccessControl.OriginAccessControlConfig
  | .SigningBehavior = "never"
' evidence/oac-before-fault.json \
  > configs/oac-faulty.json
```

### Step 5 — Verify Fault Configuration

```bash
jq . configs/oac-faulty.json
```

Expected relevant settings:

```json
{
    "SigningProtocol": "sigv4",
    "SigningBehavior": "never",
    "OriginAccessControlOriginType": "s3"
}
```

### Step 6 — Apply Fault

```bash
aws cloudfront update-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG" \
  --origin-access-control-config file://configs/oac-faulty.json \
  > evidence/oac-fault-update.json
```

### Step 7 — Verify Actual OAC Configuration

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-faulty-actual.json
```

Inspect signing behavior.

```bash
jq -r \
  '.OriginAccessControl.OriginAccessControlConfig.SigningBehavior' \
  evidence/oac-faulty-actual.json
```

Expected:

```text
never
```

### Fault Explanation

CloudFront still references the OAC.

However, it no longer signs origin requests.

The S3 bucket requires properly authenticated CloudFront requests.

Therefore, the unsigned origin request will be denied.

### Important

Changes to OAC signing behavior must propagate through CloudFront.

The API showing `never` does not guarantee that every edge location has already applied the change.

---

## 22. Reproduce the CloudFront HTTP 403 Error

Record the incident start time.

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-start.txt
```

### Test 1 — Request the Fault-Test Object

```bash
curl -sS \
  -D evidence/fault-headers.txt \
  -o evidence/fault-body.xml \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/fault-${LAB_SUFFIX}.html"
```

Expected after propagation:

```text
HTTP 403
```

### Test 2 — Inspect Response Headers

```bash
cat evidence/fault-headers.txt
```

Example:

```text
HTTP/2 403
content-type: application/xml
x-cache: Error from cloudfront
via: 1.1 example.cloudfront.net (CloudFront)
x-amz-cf-id: EXAMPLE_REQUEST_ID
```

Actual response headers vary.

### Test 3 — Inspect Response Body

```bash
cat evidence/fault-body.xml
```

A typical S3 error response is:

```xml
<Error>
    <Code>AccessDenied</Code>
    <Message>Access Denied</Message>
</Error>
```

### Test 4 — Record Failure Status

```bash
export FAILED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/fault-${LAB_SUFFIX}.html")
```

Verify:

```bash
echo "$FAILED_STATUS"
```

Expected:

```text
403
```

### Test 5 — Confirm the Fault

```bash
test "$FAILED_STATUS" = "403" \
  && echo "OAC FAILURE REPRODUCED"
```

### Test 6 — Retry if Propagation Is Incomplete

If CloudFront still returns HTTP 200 immediately after the OAC update:

1. Verify that `SigningBehavior` is `never`.
2. Verify the distribution still references the expected OAC.
3. Allow the changed configuration to propagate.
4. Retry the fault-test object.
5. Do not change the bucket's public access settings.

### Fault Verification Matrix

| Component | Expected |
|---|---|
| CloudFront distribution | Deployed |
| S3 object | Exists |
| Bucket policy | Correct |
| OAC attached | Yes |
| OAC signing | never |
| CloudFront response | 403 |
| Direct anonymous S3 | 403 |

The fault demonstrates an authentication failure rather than a missing object.

---

## 23. Investigate CloudFront OAC and Distribution Configuration

### Investigation 1 — Inspect HTTP Response Headers

```bash
grep -Ei \
  'HTTP/|server:|x-cache:|age:|via:|x-amz-cf-id:|x-amz-cf-pop:' \
  evidence/fault-headers.txt
```

### Important Headers

| Header | Purpose |
|---|---|
| HTTP Status | Identifies the response code |
| Server | Provides information about the responder |
| X-Cache | Provides CloudFront cache/error context |
| Age | Indicates cached response age when present |
| Via | Identifies intermediate proxy infrastructure |
| X-Amz-Cf-Id | Identifies the CloudFront request |
| X-Amz-Cf-Pop | Identifies the CloudFront edge location |

An `X-Cache: Error from cloudfront` header does not independently establish that OAC caused the failure.

The origin configuration and S3 authorization must also be inspected.

### Investigation 2 — Retrieve OAC Configuration

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-investigation.json
```

### Investigation 3 — Inspect Signing Settings

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  Name,
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-investigation.json
```

Expected:

```text
SigningProtocol = sigv4
SigningBehavior = never
OriginAccessControlOriginType = s3
```

### Investigation 4 — Verify Distribution State

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

Inspect:

```bash
jq '.Distribution | {
  Id,
  Status,
  DomainName,
  Enabled: .DistributionConfig.Enabled
}' evidence/distribution-investigation.json
```

Expected:

```text
Status = Deployed
Enabled = true
```

### Investigation 5 — Verify OAC Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-config-investigation.json
```

Inspect origins.

```bash
jq '.DistributionConfig.Origins.Items[] | {
  Id,
  DomainName,
  OriginAccessControlId,
  S3OriginConfig
}' evidence/distribution-config-investigation.json
```

Verify that the OAC ID matches:

```bash
echo "$OAC_ID"
```

### Investigation 6 — Compare Healthy and Faulty OAC

```bash
diff -u \
  <(jq -S '.OriginAccessControl.OriginAccessControlConfig' \
    evidence/oac-before-fault.json) \
  <(jq -S '.OriginAccessControl.OriginAccessControlConfig' \
    evidence/oac-investigation.json) \
  | tee evidence/oac-configuration-difference.txt
```

Expected difference:

```diff
- "SigningBehavior": "always"
+ "SigningBehavior": "never"
```

### Investigation 7 — Inspect Default Cache Behavior

```bash
jq '.DistributionConfig.DefaultCacheBehavior | {
  TargetOriginId,
  ViewerProtocolPolicy,
  CachePolicyId
}' evidence/distribution-config-investigation.json
```

Verify that the correct S3 origin is selected.

### Investigation Conclusion

The CloudFront distribution and OAC association remain correct.

The significant configuration difference is that origin request signing has been disabled.

---

## 24. Investigate S3 Bucket Policy, Objects, and Public Access

### Investigation 1 — Retrieve Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-investigation.json
```

### Investigation 2 — Inspect Bucket Policy

```bash
jq . evidence/bucket-policy-investigation.json
```

### Investigation 3 — Verify CloudFront Principal

```bash
jq -r '.Statement[].Principal.Service' \
  evidence/bucket-policy-investigation.json
```

Expected:

```text
cloudfront.amazonaws.com
```

### Investigation 4 — Verify Permission

```bash
jq -r '.Statement[].Action' \
  evidence/bucket-policy-investigation.json
```

Expected:

```text
s3:GetObject
```

### Investigation 5 — Verify Distribution ARN Condition

```bash
jq -r '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/bucket-policy-investigation.json
```

Compare:

```bash
echo "$DIST_ARN"
```

The values must match.

### Investigation 6 — Compare Bucket Policy with Baseline

```bash
diff -u \
  evidence/bucket-policy-baseline.json \
  evidence/bucket-policy-investigation.json
```

Expected: No difference.

### Investigation 7 — List S3 Objects

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive \
  | tee evidence/s3-objects-investigation.txt
```

All three HTML objects should still exist.

### Investigation 8 — Verify Fault-Test Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key "fault-${LAB_SUFFIX}.html" \
  > evidence/fault-object-metadata.json
```

Inspect metadata.

```bash
jq '{
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/fault-object-metadata.json
```

### Investigation 9 — Verify Block Public Access

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  > evidence/public-access-investigation.json
```

Inspect:

```bash
jq . evidence/public-access-investigation.json
```

All four settings should remain enabled.

### Investigation Summary

| Component | Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| OAC association | Correct | Healthy |
| S3 origin | Correct | Healthy |
| S3 bucket policy | Unchanged | Healthy |
| Distribution ARN | Correct | Healthy |
| S3 objects | Present | Healthy |
| Block Public Access | Enabled | Healthy |
| Signing protocol | sigv4 | Healthy |
| Signing behavior | never | Root cause |
| CloudFront response | HTTP 403 | Failed |

---

## 25. Root Cause Analysis

### Primary Root Cause

The CloudFront OAC signing behavior was changed from `always` to `never`.

This stopped CloudFront from signing origin requests.

The private S3 bucket policy authorizes authenticated CloudFront requests from the specified distribution.

Because the request was no longer authenticated through OAC, S3 denied access.

### Contributing Factors

- Incorrect infrastructure configuration change.
- Insufficient OAC configuration validation.
- Lack of deployment smoke testing.
- Missing security guardrails for OAC updates.
- Potential propagation delays.
- Temporary CloudFront error caching.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did customers receive HTTP 403? | S3 denied CloudFront's origin requests. |
| Why were the requests denied? | The requests were not authenticated as the authorized CloudFront service principal. |
| Why were the requests unsigned? | OAC signing behavior was set to never. |
| Why was signing disabled? | A configuration change modified the OAC. |
| How can this be prevented? | Validate OAC settings, review infrastructure changes, monitor configuration changes, and test application endpoints. |

### Root Cause Statement

The CloudFront distribution returned HTTP 403 AccessDenied because Origin Access Control request signing was disabled while the S3 origin remained private and required authenticated CloudFront access.

### Important Finding

The S3 bucket policy was not the root cause.

The requested object existed.

The distribution was deployed.

The failure originated from the OAC authentication configuration.

---

## 26. Remediation — Restore OAC Request Signing

We will restore the recommended OAC signing behavior.

No public S3 permissions are required.

### Step 1 — Retrieve Current OAC Configuration

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-before-remediation.json
```

### Step 2 — Extract Current ETag

```bash
export OAC_ETAG=$(jq -r \
  '.ETag' \
  evidence/oac-before-remediation.json)
```

### Step 3 — Generate Corrected Configuration

```bash
jq '
  .OriginAccessControl.OriginAccessControlConfig
  | .SigningBehavior = "always"
' evidence/oac-before-remediation.json \
  > configs/oac-fixed.json
```

### Step 4 — Inspect Corrected Configuration

```bash
jq . configs/oac-fixed.json
```

Expected relevant values:

```json
{
    "SigningProtocol": "sigv4",
    "SigningBehavior": "always",
    "OriginAccessControlOriginType": "s3"
}
```

### Step 5 — Restore Origin Signing

```bash
aws cloudfront update-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG" \
  --origin-access-control-config file://configs/oac-fixed.json \
  > evidence/oac-remediation-result.json
```

### Step 6 — Verify Updated OAC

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

### Step 7 — Verify OAC Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].OriginAccessControlId' \
  --output text
```

Expected: The ID matches `$OAC_ID`.

### Remediation Explanation

CloudFront is once again configured to authenticate requests to the private S3 origin using SigV4.

The bucket policy and public access restrictions remain unchanged.

CloudFront configuration changes can require propagation time before every location reflects the restored behavior.

---

## 27. Recovery Verification and CloudWatch Monitoring

### Verification 1 — Request the Recovery Object

```bash
curl -sS \
  -D evidence/recovery-headers.txt \
  -o evidence/recovery-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/recovery-${LAB_SUFFIX}.html"
```

Expected after propagation:

```text
HTTP 200
```

### Verification 2 — Inspect Response Body

```bash
cat evidence/recovery-body.html
```

Expected HTML includes:

```html
<h1>OAC Signing Restored - HTTP 200</h1>
```

### Verification 3 — Record Recovery Status

```bash
export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/recovery-${LAB_SUFFIX}.html")
```

### Verification 4 — Confirm HTTP 200

```bash
test "$RECOVERED_STATUS" = "200" \
  && echo "OAC RECOVERY VERIFIED"
```

If the request still returns HTTP 403 immediately after remediation, allow CloudFront configuration propagation and verify the signing configuration again.

### Verification 5 — Compare All Three Stages

```bash
printf '%-22s %s\n' \
  "Healthy baseline:" "$HEALTHY_STATUS" \
  "Fault injection:" "$FAILED_STATUS" \
  "After remediation:" "$RECOVERED_STATUS"
```

Expected:

```text
Healthy baseline:       200
Fault injection:        403
After remediation:      200
```

### Verification 6 — Test All Application Objects

```bash
for path in \
  healthy.html \
  "fault-${LAB_SUFFIX}.html" \
  "recovery-${LAB_SUFFIX}.html"
do
  curl -sS \
    -o /dev/null \
    -w "${path} -> HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}/${path}"
done | tee evidence/recovery-endpoints.txt
```

Expected: HTTP 200 for every object after recovery and relevant error cache expiration.

### Verification 7 — Verify Direct S3 Access

```bash
curl -sS \
  -o /dev/null \
  -w "Direct S3 HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/healthy.html"
```

Expected:

```text
Direct S3 HTTP 403
```

This confirms that the origin remains private.

### Verification 8 — Record Recovery Time

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  > evidence/incident-recovery.txt
```

### Verification 9 — Investigate CloudWatch Metrics

Configure a monitoring window.

```bash
export START_TIME=$(date -u -d "60 minutes ago" \
  +"%Y-%m-%dT%H:%M:%SZ")

export END_TIME=$(date -u \
  +"%Y-%m-%dT%H:%M:%SZ")
```

Retrieve the CloudFront 4xx error rate.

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
  > evidence/cloudfront-4xx-metrics.json
```

Retrieve the request count.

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

Inspect metrics.

```bash
jq '.Datapoints' \
  evidence/cloudfront-4xx-metrics.json
```

CloudWatch metrics may take several minutes to appear.

### Recommended Monitoring Metrics

| Metric | Purpose |
|---|---|
| Requests | Viewer request count |
| 4xxErrorRate | Percentage of client error responses |
| TotalErrorRate | Overall error rate |
| 403ErrorRate | Specific 403 errors when additional metrics are enabled |
| CacheHitRate | Cache effectiveness when enabled |
| CloudTrail management events | Investigate OAC configuration changes |

### Verification Summary

| Component | During Incident | After Remediation |
|---|---|---|
| Distribution | Deployed | Deployed |
| OAC attached | Yes | Yes |
| Signing behavior | never | always |
| S3 bucket policy | Correct | Correct |
| S3 objects | Present | Present |
| CloudFront response | 403 | 200 |
| Anonymous direct S3 access | Denied | Denied |
| Application availability | Failed | Restored |

---

## 28. Cloud Security, Cost Management, Prevention, and Cleanup

### 28.1 Cloud Security Considerations

An OAC authentication failure should never be resolved by unnecessarily exposing the S3 bucket.

Avoid the following actions:

- Disabling S3 Block Public Access.
- Granting public-read bucket permissions.
- Removing bucket policy restrictions.
- Using wildcard principals unnecessarily.
- Disabling OAC request signing in production.
- Reusing an experimental OAC across production distributions.
- Granting excessive administrative permissions.
- Publishing AWS credentials.
- Ignoring CloudTrail configuration changes.

### Security Controls

| Security Control | Purpose |
|---|---|
| S3 Block Public Access | Prevent unintended public S3 access |
| Origin Access Control | Authenticate CloudFront origin requests |
| SigV4 | Sign AWS service requests |
| AWS:SourceArn | Restrict permission to a distribution |
| Least-privilege bucket policy | Limit object permissions |
| HTTPS | Protect data in transit |
| IAM least privilege | Restrict infrastructure changes |
| CloudTrail | Investigate management activity |
| Change management | Reduce accidental misconfiguration |
| Configuration validation | Prevent invalid deployments |

### 28.2 Preventive Controls

#### Validate OAC Signing Behavior

```bash
SIGNING=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query 'OriginAccessControl.OriginAccessControlConfig.SigningBehavior' \
  --output text)

if [[ "$SIGNING" != "always" ]]; then
  echo "FAILED: OAC signing is $SIGNING"
  exit 1
fi

echo "PASSED: OAC signing is always"
```

#### Validate OAC Attachment

```bash
ATTACHED_OAC=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].OriginAccessControlId' \
  --output text)

if [[ "$ATTACHED_OAC" != "$OAC_ID" ]]; then
  echo "FAILED: Incorrect OAC attachment"
  exit 1
fi

echo "PASSED: Correct OAC attachment"
```

#### Validate S3 Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq -e \
  --arg arn "$DIST_ARN" '
    any(.Statement[];
      .Effect == "Allow"
      and .Principal.Service == "cloudfront.amazonaws.com"
      and .Action == "s3:GetObject"
      and .Condition.StringEquals."AWS:SourceArn" == $arn
    )
  '
```

#### Perform Post-Deployment Smoke Testing

```bash
STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/healthy.html")

if [[ "$STATUS" != "200" ]]; then
  echo "FAILED: CloudFront returned HTTP $STATUS"
  exit 1
fi

echo "PASSED: CloudFront returned HTTP 200"
```

These validations can be incorporated into CI/CD pipelines that manage CloudFront distributions and S3 origin access.

### 28.3 Cost Management

| Resource | Potential Cost |
|---|---|
| CloudFront distribution | Applicable pricing model |
| CloudFront HTTPS requests | Request usage |
| CloudFront data transfer | Delivered data volume |
| S3 objects | Storage |
| S3 PUT requests | Request charges |
| S3 GET requests | Request charges |
| Origin Access Control | No separate OAC charge |
| CloudWatch standard metrics | Standard CloudFront metrics available |
| Additional CloudWatch metrics | Optional charges |
| CloudTrail data events | Optional charges |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

The lab uses small HTML objects and a limited number of requests.

Actual charges depend on account allowances, pricing arrangements, and usage.

Delete all temporary resources after testing.

### 28.4 Cleanup — Verify Resource Identifiers

Restore saved variables if necessary.

```bash
source lab05-resources.env
export AWS_PAGER=""
```

Verify the resources.

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm these resources belong to Lab 05.

### 28.5 Retrieve Current Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

Extract the current ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### 28.6 Disable CloudFront Distribution

Generate the disabled configuration.

```bash
jq '.DistributionConfig | .Enabled = false' \
  evidence/distribution-before-cleanup.json \
  > configs/distribution-disabled.json
```

Apply the configuration.

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-disabled.json \
  > evidence/distribution-disabled-result.json
```

Wait until the disabled configuration has deployed.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify the disabled state.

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

### 28.7 Delete CloudFront Distribution

Retrieve the latest ETag.

```bash
export DELETE_ETAG=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query ETag \
  --output text)
```

Delete the distribution.

```bash
aws cloudfront delete-distribution \
  --id "$DIST_ID" \
  --if-match "$DELETE_ETAG"
```

Verify deletion.

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID'].Id"
```

Expected:

```json
[]
```

### 28.8 Retrieve Current OAC ETag

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

### 28.9 Delete Origin Access Control

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

If AWS reports that the OAC is still in use, verify that the distribution has been removed and that no other distribution references it.

Do not modify unrelated CloudFront distributions.

### 28.10 Delete S3 Objects

Review the objects before deletion.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

Delete the lab objects.

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 28.11 Remove Bucket Policy and Delete S3 Bucket

Remove the bucket policy.

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

Delete the S3 bucket.

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

Verify deletion.

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: The bucket is no longer available.

This cleanup assumes S3 Versioning was not enabled during the lab.

### 28.12 Final Cleanup Checklist

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| Origin Access Control | Deleted |
| S3 objects | Deleted |
| S3 bucket policy | Removed |
| S3 bucket | Deleted |
| Production infrastructure | Unchanged |
| Local evidence | Retained privately |
| Generated configurations | Excluded from Git |
| AWS credentials | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What is CloudFront Origin Access Control?

Origin Access Control allows CloudFront to authenticate requests to supported origins, including Amazon S3.

For S3, OAC commonly uses SigV4 request signing.

### Question 2 — What caused the HTTP 403 in this lab?

The OAC signing behavior was changed from `always` to `never`.

CloudFront stopped signing requests to the private S3 origin.

S3 denied the unauthenticated requests.

### Question 3 — What is the difference between OAC and OAI?

OAC is the newer recommended mechanism for accessing supported private S3 origins.

It uses request signing and supports modern AWS Regions, dynamic requests, and SSE-KMS integration with appropriate permissions.

OAI is the older mechanism.

### Question 4 — What does SigningBehavior=always mean?

CloudFront signs every origin request using the configured signing protocol.

### Question 5 — What does SigningBehavior=never mean?

CloudFront does not sign origin requests.

This disables OAC signing for every origin using that OAC.

### Question 6 — What does SigningBehavior=no-override mean?

CloudFront signs requests without a viewer Authorization header.

When the viewer supplies an Authorization header, CloudFront can forward it according to the required cache policy configuration.

### Question 7 — Does an attached OAC guarantee authenticated origin requests?

No.

The OAC may remain attached while its signing behavior is set to `never`.

The signing configuration must be verified separately.

### Question 8 — Which S3 permission does CloudFront need to retrieve objects?

The distribution needs `s3:GetObject` permission for the requested S3 objects.

### Question 9 — Why use AWS:SourceArn in the bucket policy?

It restricts the CloudFront service principal's permission to requests associated with the intended distribution.

### Question 10 — Why did the S3 bucket remain private during the lab?

Private-origin access prevents customers from bypassing the intended CloudFront delivery path.

Making the bucket public is not required to resolve OAC authentication failures.

### Question 11 — What is the difference between Lab 01 and Lab 05?

Lab 01 simulates a missing S3 bucket policy.

Lab 05 keeps the bucket policy correct but disables OAC request signing.

Both can produce HTTP 403, but their root causes are different.

### Question 12 — What if OAC is correctly configured but CloudFront still returns 403?

Investigate:

- S3 bucket policy.
- Distribution ARN.
- Object key.
- Explicit deny statements.
- KMS permissions.
- OAC association.
- CloudFront configuration propagation.
- Cached errors.

### Question 13 — Why can SSE-KMS cause an OAC-related 403?

An S3 object encrypted with a customer-managed KMS key may require additional KMS permissions.

Proper OAC signing alone does not grant KMS access.

### Question 14 — Can CloudFront cache HTTP 403?

Yes.

CloudFront can cache error responses.

After correcting the root cause, a previously cached error can remain briefly until expiration or invalidation.

### Question 15 — How can you detect accidental OAC changes?

Use infrastructure-as-code reviews, configuration validation, CloudTrail management events, change monitoring, and post-deployment smoke tests.

### Question 16 — Why should you avoid modifying a shared OAC during troubleshooting?

The signing behavior affects all origins associated with that OAC.

Changing a shared production OAC could interrupt multiple distributions.

### Question 17 — How do you verify whether an S3 object exists?

Use:

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key healthy.html
```

A successful response confirms the object exists and is accessible to the investigating AWS identity.

### Question 18 — How would you investigate a production CloudFront OAC failure?

I would reproduce the HTTP error, inspect CloudFront response headers, verify the distribution and origin configuration, check the OAC ID and signing behavior, examine the S3 bucket policy, compare the distribution ARN, verify object existence, and investigate encryption and cached errors.

### Question 19 — Why is OAC useful for Cloud Security Engineering?

OAC supports authenticated origin access, private S3 content delivery, distribution-specific authorization, and stronger separation between public viewer access and private origin access.

### Question 20 — How would you explain this incident during a Cloud Engineering interview?

I created a private S3 origin protected by CloudFront Origin Access Control and a least-privilege bucket policy.

I verified that the healthy configuration returned HTTP 200.

I then disabled OAC signing to simulate a production authentication failure.

The CloudFront distribution remained operational, but S3 denied the unsigned origin requests and CloudFront returned HTTP 403.

I investigated the OAC signing behavior, distribution association, bucket policy, object existence, and public access restrictions.

The root cause was disabled OAC request signing rather than a missing object or incorrect bucket policy.

I restored `SigningBehavior=always`, verified HTTP 200 recovery, reviewed CloudWatch metrics, and safely removed the temporary AWS resources.

The lab demonstrated secure CDN origin authentication, troubleshooting, root cause analysis, and incident remediation.

---

## 30. Repository Structure, Lessons Learned, and Final Outcome

### Repository Structure

```text
aws-cloudfront-troubleshooting-labs/
│
├── README.md
│
├── 01-cloudfront-403-accessdenied/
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
└── 05-origin-access-control-failure/
    ├── README.md
    ├── .gitignore
    │
    ├── site/
    │   ├── healthy.html
    │   ├── fault-<suffix>.html
    │   └── recovery-<suffix>.html
    │
    ├── configs/                         # Local only
    │   ├── oac.json
    │   ├── oac-faulty.json
    │   ├── oac-fixed.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                        # Local only
    │   ├── public-access-baseline.json
    │   ├── public-access-investigation.json
    │   ├── s3-objects.txt
    │   ├── healthy-object-metadata.json
    │   ├── fault-object-metadata.json
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── oac-before-fault.json
    │   ├── oac-faulty-actual.json
    │   ├── oac-investigation.json
    │   ├── oac-configuration-difference.txt
    │   ├── bucket-policy-baseline.json
    │   ├── bucket-policy-investigation.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── distribution-investigation.json
    │   ├── healthy-headers.txt
    │   ├── healthy-body.html
    │   ├── fault-headers.txt
    │   ├── fault-body.xml
    │   ├── recovery-headers.txt
    │   ├── recovery-body.html
    │   ├── recovery-endpoints.txt
    │   ├── cloudfront-4xx-metrics.json
    │   ├── cloudfront-requests.json
    │   └── incident-summary.json
    │
    └── lab05-resources.env             # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Customer Reports HTTP 403] --> B[Reproduce CloudFront Request]
    B --> C[Inspect HTTP Response]
    C --> D[Verify Distribution]
    D --> E[Inspect OAC Association]
    E --> F[Inspect SigningBehavior]
    F --> G{Signing Enabled?}
    G -->|No| H[Restore OAC Signing]
    G -->|Yes| I[Investigate Bucket Policy and S3]
    I --> J[Inspect SourceArn and Permissions]
    J --> K[Correct Identified Authorization Issue]
    H --> L[Verify HTTP 200]
    K --> L
    L --> M[Verify Private Origin]
    M --> N[Review Metrics and Evidence]
    N --> O[Clean Up Lab Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN and origin access troubleshooting |
| Cloud Security | Private S3 origin protection |
| Amazon CloudFront | Distribution configuration |
| Amazon CloudFront | Origin Access Control |
| Amazon CloudFront | SigV4 signing |
| Amazon CloudFront | Error response investigation |
| Amazon S3 | Private object delivery |
| AWS IAM | Resource-based bucket policy analysis |
| AWS IAM | Distribution-specific authorization |
| Linux | curl, jq, diff, grep |
| Bash | Variables, functions, automation |
| AWS CLI | Infrastructure configuration and investigation |
| Monitoring | CloudWatch 4xx analysis |
| Incident Response | Five Whys and root cause analysis |
| DevSecOps | Configuration validation |
| FinOps | Cost awareness and resource cleanup |

### Lessons Learned

- CloudFront OAC authenticates requests to supported private origins.
- An attached OAC does not necessarily mean signing is enabled.
- `SigningBehavior=never` disables origin request signing.
- Private S3 buckets reject unauthorized requests.
- HTTP 403 can have several different root causes.
- Bucket policies must be investigated separately from OAC configuration.
- The `AWS:SourceArn` condition helps restrict distribution access.
- OAC changes can affect multiple distributions when the same OAC is shared.
- S3 objects may exist even when CloudFront cannot access them.
- Making the S3 bucket public is not an appropriate remediation.
- CloudFront configuration propagation and cached errors can affect recovery verification.
- Configuration validation and change monitoring help prevent OAC incidents.
- Temporary AWS resources should be removed after troubleshooting.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-005 |
| Original Symptom | HTTP 403 AccessDenied |
| Affected Component | CloudFront OAC |
| Root Cause | Disabled request signing |
| Fault Configuration | SigningBehavior=never |
| Primary Remediation | SigningBehavior=always |
| Expected HTTP Response | 200 OK |
| S3 Bucket Policy | Preserved |
| S3 Public Access | Blocked |
| Security | Authenticated origin access restored |
| Preventive Action | OAC configuration validation |
| Cleanup | Remove all lab resources |

### Final Outcome

This lab demonstrates how a misconfigured CloudFront Origin Access Control can cause customer-facing HTTP 403 errors even when the distribution, S3 bucket, bucket policy, and requested objects are correctly configured.

Successful completion requires reproducing the access-denied response, identifying disabled request signing, restoring the recommended OAC configuration, verifying HTTP 200 recovery, confirming that the S3 origin remains private, and deleting all temporary resources.

The troubleshooting methodology applies to production static websites, private S3 origins, secure content delivery systems, and AWS environments using CloudFront Origin Access Control.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [Restrict Access to an S3 Origin Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [CloudFront Origin Access Control Advanced Settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [CloudFront HTTP 403 Troubleshooting](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [AWS CLI Create Origin Access Control](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/create-origin-access-control.html)
- [AWS CLI Update Origin Access Control](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/update-origin-access-control.html)
- [AWS CLI Delete Origin Access Control](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/delete-origin-access-control.html)
- [CloudFront Error Caching](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/custom-error-pages-expiration.html)
- [CloudFront Managed Cache Policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html)
- [Amazon S3 Bucket Policies](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucket-policies.html)
- [Monitoring CloudFront with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 05 — Amazon CloudFront Origin Access Control (OAC) Failure**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting