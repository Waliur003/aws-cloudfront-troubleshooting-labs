# Lab 01 — Amazon CloudFront 403 AccessDenied

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate, reproduce, troubleshoot, and remediate an HTTP 403 AccessDenied error in an Amazon CloudFront distribution using a private Amazon S3 origin.

Amazon CloudFront is a global content delivery network (CDN) that helps deliver websites, applications, APIs, images, and static files through AWS edge locations.

Amazon S3 is commonly used as an origin for CloudFront distributions because it provides durable object storage and integrates with CloudFront Origin Access Control (OAC).

A secure CloudFront and S3 architecture keeps the S3 bucket private while allowing an authorized CloudFront distribution to retrieve objects.

However, an incorrect S3 bucket policy can prevent CloudFront from accessing the objects.

This can cause CloudFront to return:

```http
HTTP/2 403 Forbidden
```

In this lab, we create a private S3 bucket, upload three HTML files, create a CloudFront OAC, configure a CloudFront distribution, and establish a healthy baseline.

We then deliberately remove the S3 bucket policy that authorizes CloudFront to retrieve the private objects.

After reproducing HTTP 403, we investigate the CloudFront distribution, S3 origin, OAC settings, bucket policy, object metadata, public access configuration, and HTTP response headers.

We identify the root cause, restore the least-privilege bucket policy, and verify successful recovery.

Finally, we document the incident and safely delete the temporary CloudFront distribution, OAC, and S3 bucket.

**Primary Learning Outcome:** Understand how CloudFront securely accesses private Amazon S3 objects, how S3 authorization failures cause HTTP 403 responses, and how to investigate and remediate those failures without making the S3 bucket public.

---

## 01. Incident Metadata

| Item | Configuration |
|---|---|
| Incident ID | `INC-CF-001` |
| Lab | 01 — CloudFront 403 AccessDenied |
| Difficulty | Beginner–Intermediate |
| Incident Category | CDN Origin Authorization Failure |
| Primary Service | Amazon CloudFront |
| Supporting Services | Amazon S3, IAM |
| AWS Region | `us-east-1` |
| CloudFront Scope | Global |
| Operating System | WSL2 Ubuntu |
| Tools | AWS CLI v2, Bash, jq, curl, Python |
| Origin | Private Amazon S3 bucket |
| Origin Type | S3 REST endpoint |
| Origin Authentication | Origin Access Control |
| Signing Protocol | AWS Signature Version 4 |
| Fault Injection | Delete lab S3 bucket policy |
| Missing Permission | `s3:GetObject` |
| Root Cause | CloudFront not authorized by S3 |
| Remediation | Restore least-privilege bucket policy |
| Healthy Response | HTTP 200 |
| Fault Response | HTTP 403 |
| Recovered Response | HTTP 200 |
| Security Requirement | Keep S3 private |
| Cleanup | Delete temporary AWS resources |

### Simulated Incident Severity

**Medium — CDN content availability failure**

A production 403 incident can have higher business priority when critical applications or public-facing websites become inaccessible.

### Potential Business Impact

- Website content unavailable.
- Application assets fail to load.
- Customers receive AccessDenied errors.
- Increased HTTP 4xx error rates.
- Failed application functionality.
- Reduced customer experience.
- Failed external integrations.
- Potential revenue loss.
- Increased support requests.
- Increased incident response workload.

---

## 02. Learning Objectives

This lab covers:

1. Amazon CloudFront architecture.
2. Amazon S3 origins.
3. Private S3 buckets.
4. S3 Block Public Access.
5. CloudFront Origin Access Control.
6. AWS Signature Version 4.
7. CloudFront distribution configuration.
8. CloudFront origin configuration.
9. S3 bucket resource policies.
10. CloudFront service principals.
11. `s3:GetObject` permissions.
12. `AWS:SourceArn` conditions.
13. HTTP 200 and 403 responses.
14. CloudFront response headers.
15. S3 object metadata.
16. Fault injection.
17. AccessDenied investigation.
18. HTTP error caching.
19. Root cause analysis.
20. Five Whys analysis.
21. Least-privilege remediation.
22. Security verification.
23. Incident evidence collection.
24. Cost management.
25. CloudFront resource cleanup.
26. AWS CLI troubleshooting.
27. Linux Bash.
28. curl testing.
29. Production incident documentation.
30. Interview preparation.

---

## 03. Production Incident Scenario

### Business Context

A company hosts a static website in Amazon S3 and distributes the content using Amazon CloudFront.

The company uses Origin Access Control so that users cannot access the S3 bucket directly.

Expected request flow:

```text
Internet User
     |
     v
Amazon CloudFront
     |
     v
Origin Access Control
     |
     v
Private Amazon S3
     |
     v
HTML Object
     |
     v
HTTP 200 OK
```

### Incident Description

Users suddenly report that the website returns:

```http
HTTP/2 403 Forbidden
```

The CloudFront distribution remains enabled.

The S3 objects still exist.

The OAC remains attached to the distribution.

However, a bucket-policy configuration change removed the permission that allows CloudFront to read objects.

### Investigation Questions

1. Is the CloudFront distribution enabled?
2. Is the correct S3 origin configured?
3. Does the requested object exist?
4. Is the OAC attached?
5. Is CloudFront signing origin requests?
6. Does the S3 bucket policy authorize CloudFront?
7. Is the CloudFront distribution ARN correct?
8. Is S3 Block Public Access enabled?
9. Is AWS WAF responsible?
10. Is the error cached?
11. How can the permission be restored?
12. How can successful recovery be verified?

### Fault Injection

We deliberately delete the policy from the lab-created S3 bucket.

This removes the authorization CloudFront needs to retrieve private S3 objects.

---

## 04. Healthy CloudFront Architecture

```text
                    INTERNET USERS
                           |
                           v
                      HTTPS REQUEST
                           |
                           v
                    Amazon CloudFront
                           |
                     Global Edge CDN
                           |
                           v
                    Cache Behavior
                           |
                           v
                    Cache Miss / Fetch
                           |
                           v
                  Origin Access Control
                           |
                     SigV4 Signed Request
                           |
                           v
                    Private Amazon S3
                           |
                           v
                       Bucket Policy
                           |
                 CloudFront Principal
                    s3:GetObject
                    AWS:SourceArn
                           |
                           v
                       ACCESS ALLOWED
                           |
                           v
                       HTTP 200 OK
```

### Healthy Configuration

| Component | Expected |
|---|---|
| CloudFront distribution | Enabled |
| Origin | Correct S3 REST endpoint |
| OAC | Attached |
| Signing protocol | SigV4 |
| Signing behavior | Always |
| S3 bucket | Private |
| S3 Block Public Access | Enabled |
| HTML objects | Exist |
| Bucket policy | Allows CloudFront read |
| Source ARN | Correct distribution |
| HTTP result | 200 OK |

### Security Principle

A viewer should be able to retrieve approved content through CloudFront without being able to retrieve that content directly through anonymous S3 requests.

---

## 05. Faulty Architecture

```text
                   INTERNET USERS
                          |
                          v
                     Amazon CloudFront
                          |
                          v
                  Origin Access Control
                          |
                    Signed Request
                          |
                          v
                    Private S3 Bucket
                          |
                          v
                      Bucket Policy
                          |
                          X
                    POLICY MISSING
                          |
                          X
                 s3:GetObject DENIED
                          |
                          v
                    AccessDenied
                          |
                          v
                 CloudFront HTTP 403
```

### Failure Explanation

OAC signs the request, but signing alone does not grant access to the S3 object.

S3 evaluates the request against applicable identity-based and resource-based policies, explicit denies, and other authorization controls.

Without an applicable permission allowing the CloudFront service principal to retrieve the object, S3 denies the request.

### Important

**Authentication and authorization are different.**

OAC provides signed origin requests.

The bucket policy authorizes the intended CloudFront distribution.

Both must be configured correctly.

---

## 06. Understanding Amazon CloudFront

Amazon CloudFront is AWS's content delivery network.

It delivers content using a global network of edge locations.

### Basic Request Flow

1. A viewer requests content.
2. The request reaches CloudFront.
3. CloudFront evaluates the selected cache behavior.
4. CloudFront checks its cache.
5. If the object is cached and valid, CloudFront returns it.
6. If not, CloudFront requests it from the configured origin.
7. The origin returns the response.
8. CloudFront returns the response to the viewer.

### Important CloudFront Concepts

| Concept | Meaning |
|---|---|
| Distribution | CloudFront delivery configuration |
| Origin | Backend content source |
| Edge location | Content delivery location |
| Cache behavior | Request routing and caching rules |
| Cache hit | Cached response served |
| Cache miss | Response fetched from origin |
| OAC | Origin request signing |
| Default root object | Object returned for root requests |
| Invalidation | Removes specified cached objects |

### CloudFront and S3

S3 is an object storage service.

CloudFront can retrieve objects from a configured S3 origin and deliver them to viewers through its global network.

---

## 07. Understanding Origin Access Control

Origin Access Control allows CloudFront to securely access supported origins, including private S3 buckets.

### Important OAC Settings

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

### Signing Protocol

AWS Signature Version 4 signs origin requests.

### Signing Behavior

`always` tells CloudFront to sign the origin requests using the configured OAC.

### Origin Type

`s3` identifies an Amazon S3 origin.

### OAC Versus OAI

| Feature | OAC | Legacy OAI |
|---|---|---|
| Signed origin requests | Yes | Supported legacy mechanism |
| New S3 origin deployments | Recommended | Generally not preferred |
| SSE-KMS support | Supported with correct permissions | Limited |
| Policy principal | CloudFront service principal | OAI identity |
| AWS recommendation | Preferred for supported S3 origins | Legacy |

### Important

OAC is intended for supported S3 origins using S3 REST endpoints.

An S3 static website endpoint is configured as a custom origin, not as an OAC-protected S3 REST origin.

---

## 08. Understanding S3 Authorization

### Required Permission

```text
s3:GetObject
```

### Required Principal

```text
cloudfront.amazonaws.com
```

### Required Resource

```text
arn:aws:s3:::BUCKET_NAME/*
```

### Distribution Restriction

```text
AWS:SourceArn
```

### Example Policy

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontRead",
      "Effect": "Allow",
      "Principal": {
        "Service": "cloudfront.amazonaws.com"
      },
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::EXAMPLE-BUCKET/*",
      "Condition": {
        "StringEquals": {
          "AWS:SourceArn": "arn:aws:cloudfront::111122223333:distribution/EXAMPLE"
        }
      }
    }
  ]
}
```

### Why SourceArn Matters

It restricts the authorization to requests associated with the intended CloudFront distribution.

### Important

Do not fix the incident by adding:

```json
{
  "Principal": "*",
  "Action": "s3:GetObject"
}
```

That would not preserve the intended private-origin security model.

---

## 09. Prerequisites and Safety

### Required Environment

- Authorized AWS sandbox.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- jq.
- curl.
- Python 3.
- Git.

### Required AWS Permissions

```text
sts:GetCallerIdentity

s3:CreateBucket
s3:DeleteBucket
s3:ListBucket
s3:PutObject
s3:GetObject
s3:HeadBucket
s3:PutBucketPolicy
s3:GetBucketPolicy
s3:DeleteBucketPolicy
s3:PutBucketPublicAccessBlock
s3:GetBucketPublicAccessBlock

cloudfront:CreateOriginAccessControl
cloudfront:GetOriginAccessControl
cloudfront:DeleteOriginAccessControl
cloudfront:CreateDistribution
cloudfront:GetDistribution
cloudfront:GetDistributionConfig
cloudfront:UpdateDistribution
cloudfront:DeleteDistribution
cloudfront:ListDistributions
```

### Safety Requirements

1. Use a dedicated sandbox.
2. Verify AWS account and Region.
3. Create uniquely named resources.
4. Do not use an existing production bucket.
5. Keep S3 Block Public Access enabled.
6. Do not grant public object access.
7. Limit test object sizes.
8. Preserve the healthy bucket policy.
9. Modify only the lab-created bucket policy.
10. Save incident evidence.
11. Review AWS costs.
12. Delete lab resources after completion.

---

## 10. Prepare WSL2 Ubuntu

### Step 1 — Open the Repository

```bash
cd ~/aws-cloudfront-troubleshooting-labs
```

### Step 2 — Create the Lab Directory

```bash
mkdir -p 01-cloudfront-403-accessdenied

cd 01-cloudfront-403-accessdenied

mkdir -p evidence site
```

### Step 3 — Verify Dependencies

```bash
aws --version
jq --version
curl --version
python3 --version
```

### Step 4 — Configure Environment Variables

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""

export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account --output text)

export INCIDENT_ID="INC-CF-001"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:12])')

export BUCKET_NAME="cf-403-lab-${ACCOUNT_ID}-${LAB_SUFFIX}"
export OAC_NAME="cf-403-oac-${LAB_SUFFIX}"
export ORIGIN_ID="S3-${BUCKET_NAME}"
```

### Step 5 — Create `.gitignore`

```bash
cat > .gitignore <<'EOF'
# Investigation evidence
evidence/

# Local AWS resource identifiers
lab01-resources.env

# Local generated AWS configuration
distribution-config.json
bucket-policy.json

# Temporary and sensitive files
*.tmp
*.log
.env
.env.*
*.pem
*.key
EOF
```

### Step 6 — Save Resource Identifiers

```bash
cat > lab01-resources.env <<EOF
export AWS_REGION="$AWS_REGION"
export AWS_DEFAULT_REGION="$AWS_REGION"
export ACCOUNT_ID="$ACCOUNT_ID"
export INCIDENT_ID="$INCIDENT_ID"
export BUCKET_NAME="$BUCKET_NAME"
export OAC_NAME="$OAC_NAME"
export ORIGIN_ID="$ORIGIN_ID"
EOF

chmod 600 lab01-resources.env
```

### Step 7 — Verify AWS Identity

```bash
aws sts get-caller-identity \
  > evidence/aws-identity.json

jq . evidence/aws-identity.json
```

### Step 8 — Confirm Variables

```bash
echo "Incident: $INCIDENT_ID"
echo "Account: $ACCOUNT_ID"
echo "Region: $AWS_REGION"
echo "Bucket: $BUCKET_NAME"
echo "OAC: $OAC_NAME"
```

---

## 11. Create a Private S3 Bucket

### Step 1 — Create Bucket

```bash
aws s3api create-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

For `us-east-1`, the create-bucket command does not require a `LocationConstraint`.

### Step 2 — Enable Block Public Access

```bash
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

### Step 3 — Verify Public Access Block

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  > evidence/s3-public-access.json
```

### Step 4 — Inspect Settings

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

### Step 5 — Verify Bucket

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

### Security Lesson

A bucket can remain private while still allowing an authorized CloudFront distribution to retrieve objects.

S3 Block Public Access and a narrowly scoped CloudFront bucket policy are compatible.

---

## 12. Create and Upload HTML Objects

### Objective

Create three distinct paths for baseline, failure, and recovery testing.

### Step 1 — Healthy Object

```bash
cat > site/healthy.html <<'EOF'
<!DOCTYPE html>
<html>
<head>
  <title>CloudFront Lab 01</title>
</head>
<body>
  <h1>Healthy Baseline - HTTP 200</h1>
  <p>CloudFront can access the private S3 origin.</p>
</body>
</html>
EOF
```

### Step 2 — Fault-Test Object

```bash
cat > site/denied.html <<'EOF'
<!DOCTYPE html>
<html>
<head>
  <title>CloudFront Lab 01</title>
</head>
<body>
  <h1>AccessDenied Investigation</h1>
  <p>The object exists but CloudFront access is denied.</p>
</body>
</html>
EOF
```

### Step 3 — Recovery Object

```bash
cat > site/recovered.html <<'EOF'
<!DOCTYPE html>
<html>
<head>
  <title>CloudFront Lab 01</title>
</head>
<body>
  <h1>Recovery Verified - HTTP 200</h1>
  <p>The least-privilege S3 bucket policy was restored.</p>
</body>
</html>
EOF
```

### Step 4 — Upload Objects

```bash
aws s3 cp site/ "s3://$BUCKET_NAME/" \
  --recursive \
  --content-type text/html \
  --cache-control "no-store"
```

### Step 5 — List Objects

```bash
aws s3 ls "s3://$BUCKET_NAME/"
```

Expected:

```text
healthy.html
denied.html
recovered.html
```

### Step 6 — Verify Object Metadata

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key denied.html \
  > evidence/denied-object-metadata.json
```

### Step 7 — Inspect Metadata

```bash
jq '{
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/denied-object-metadata.json
```

### Important

This test verifies that the object exists and that the authorized CLI identity can retrieve its metadata.

It does not prove that CloudFront has permission to read it.

---

## 13. Create Origin Access Control

### Step 1 — Create OAC

```bash
aws cloudfront create-origin-access-control \
  --origin-access-control-config \
  "Name=$OAC_NAME,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3" \
  > evidence/oac-created.json
```

### Step 2 — Extract OAC ID

```bash
export OAC_ID=$(jq -r \
  '.OriginAccessControl.Id' \
  evidence/oac-created.json)
```

### Step 3 — Inspect OAC

```bash
jq '.OriginAccessControl' \
  evidence/oac-created.json
```

### Step 4 — Verify OAC Settings

```bash
jq -e '
  .OriginAccessControl.OriginAccessControlConfig
  | .SigningProtocol == "sigv4"
    and .SigningBehavior == "always"
    and .OriginAccessControlOriginType == "s3"
' evidence/oac-created.json
```

Expected:

```text
true
```

### Step 5 — Save OAC ID

```bash
echo "export OAC_ID=\"$OAC_ID\"" \
  >> lab01-resources.env
```

### Result

CloudFront Origin Access Control has been created.

It will be attached to the CloudFront distribution.

---

## 14. Create the CloudFront Distribution

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf403-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" '
{
  CallerReference: $caller,
  Comment: "CloudFront 403 AccessDenied lab",
  Enabled: true,
  DefaultRootObject: "healthy.html",
  Origins: {
    Quantity: 1,
    Items: [
      {
        Id: $origin,
        DomainName: ($bucket + ".s3.us-east-1.amazonaws.com"),
        S3OriginConfig: {
          OriginAccessIdentity: ""
        },
        OriginAccessControlId: $oac
      }
    ]
  },
  DefaultCacheBehavior: {
    TargetOriginId: $origin,
    ViewerProtocolPolicy: "redirect-to-https",
    AllowedMethods: {
      Quantity: 2,
      Items: ["GET", "HEAD"],
      CachedMethods: {
        Quantity: 2,
        Items: ["GET", "HEAD"]
      }
    },
    ForwardedValues: {
      QueryString: false,
      Cookies: {
        Forward: "none"
      }
    },
    MinTTL: 0,
    DefaultTTL: 0,
    MaxTTL: 0,
    Compress: true
  },
  PriceClass: "PriceClass_100"
}' > distribution-config.json
```

### Step 2 — Validate JSON

```bash
jq empty distribution-config.json \
  && echo "DISTRIBUTION CONFIG VALID"
```

### Step 3 — Create Distribution

```bash
aws cloudfront create-distribution \
  --distribution-config file://distribution-config.json \
  > evidence/distribution-created.json
```

### Step 4 — Extract Distribution ID

```bash
export DISTRIBUTION_ID=$(jq -r \
  '.Distribution.Id' \
  evidence/distribution-created.json)
```

### Step 5 — Extract Domain Name

```bash
export DOMAIN_NAME=$(jq -r \
  '.Distribution.DomainName' \
  evidence/distribution-created.json)
```

### Step 6 — Save Identifiers

```bash
cat >> lab01-resources.env <<EOF
export DISTRIBUTION_ID="$DISTRIBUTION_ID"
export DOMAIN_NAME="$DOMAIN_NAME"
EOF
```

### Step 7 — Inspect Distribution

```bash
aws cloudfront get-distribution \
  --id "$DISTRIBUTION_ID" \
  --query 'Distribution.[Id,Status,DomainName]' \
  --output table
```

### Step 8 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DISTRIBUTION_ID"
```

### Important

CloudFront configuration changes propagate to its global infrastructure.

Do not assume a distribution is ready immediately after creating it.

---

## 15. Configure Healthy S3 Bucket Authorization

### Step 1 — Create Least-Privilege Bucket Policy

```bash
jq -n \
  --arg bucket "$BUCKET_NAME" \
  --arg account "$ACCOUNT_ID" \
  --arg distribution "$DISTRIBUTION_ID" '
{
  Version: "2012-10-17",
  Statement: [
    {
      Sid: "AllowCloudFrontRead",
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
          "AWS:SourceArn": (
            "arn:aws:cloudfront::" +
            $account +
            ":distribution/" +
            $distribution
          )
        }
      }
    }
  ]
}' > bucket-policy.json
```

### Step 2 — Inspect Policy

```bash
jq . bucket-policy.json
```

### Step 3 — Apply Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://bucket-policy.json
```

### Step 4 — Retrieve Applied Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-healthy.json
```

### Step 5 — Verify Authorization

```bash
jq -e \
  --arg account "$ACCOUNT_ID" \
  --arg distribution "$DISTRIBUTION_ID" '
  any(.Statement[];
    .Effect == "Allow"
    and .Principal.Service == "cloudfront.amazonaws.com"
    and .Action == "s3:GetObject"
    and
    .Condition.StringEquals."AWS:SourceArn" ==
    (
      "arn:aws:cloudfront::" +
      $account +
      ":distribution/" +
      $distribution
    )
  )
' evidence/bucket-policy-healthy.json
```

Expected:

```text
true
```

### Security Explanation

The policy allows CloudFront to retrieve objects only when the request is associated with the intended distribution.

It does not make the bucket publicly readable.

---

## 16. Establish the Healthy HTTP Baseline

### Step 1 — Request the Healthy Object

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.html \
  "https://$DOMAIN_NAME/healthy.html"
```

### Step 2 — Inspect Headers

```bash
cat evidence/healthy-headers.txt
```

Expected:

```http
HTTP/2 200
```

### Step 3 — Inspect Body

```bash
cat evidence/healthy-body.html
```

Expected content:

```html
<h1>Healthy Baseline - HTTP 200</h1>
```

### Step 4 — Save Status Code

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://$DOMAIN_NAME/healthy.html")
```

### Step 5 — Verify Status

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "HEALTHY BASELINE VERIFIED"
```

### Step 6 — Verify Anonymous Direct S3 Access

```bash
curl -sS \
  -o /dev/null \
  -w '%{http_code}\n' \
  "https://$BUCKET_NAME.s3.$AWS_REGION.amazonaws.com/healthy.html"
```

Expected:

```text
403
```

### Baseline Matrix

| Test | Expected |
|---|---|
| CloudFront request | 200 |
| Direct anonymous S3 request | 403 |
| Authorized S3 HEAD request | Success |
| OAC | Attached |
| Bucket policy | Correct |
| S3 Block Public Access | Enabled |

### Important

A direct S3 403 is expected because the bucket is private.

It is not a fault in this architecture.

---

## 17. Fault Injection — Remove Bucket Authorization

### Objective

Remove CloudFront's authorization to access the private S3 origin.

### Step 1 — Verify Target Bucket

```bash
echo "$BUCKET_NAME"
echo "$DISTRIBUTION_ID"
```

Only proceed if the bucket is the dedicated lab bucket created earlier.

### Step 2 — Back Up Bucket Policy

```bash
cp evidence/bucket-policy-healthy.json \
   evidence/bucket-policy-backup.json
```

### Step 3 — Delete Lab Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### Step 4 — Verify Policy Missing

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME"
```

Expected AWS error:

```text
NoSuchBucketPolicy
```

### Step 5 — Verify Object Still Exists

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key denied.html \
  > evidence/denied-object-still-exists.json
```

### Step 6 — Inspect Object Metadata

```bash
jq '{
  ContentLength,
  ContentType,
  ETag
}' evidence/denied-object-still-exists.json
```

### Fault Result

The S3 object exists, but CloudFront no longer has an applicable bucket-policy permission to retrieve it.

### Important

Do not disable S3 Block Public Access.

Do not change the OAC signing settings.

The only intended fault is removal of the lab bucket's authorization policy.

---

## 18. Reproduce CloudFront HTTP 403

### Step 1 — Request the Fault-Test Object

```bash
curl -sS \
  -D evidence/denied-headers.txt \
  -o evidence/denied-body.xml \
  "https://$DOMAIN_NAME/denied.html"
```

### Step 2 — Inspect HTTP Headers

```bash
cat evidence/denied-headers.txt
```

Expected:

```http
HTTP/2 403
```

### Step 3 — Inspect Response Body

```bash
cat evidence/denied-body.xml
```

A typical origin AccessDenied response includes:

```xml
<Error>
  <Code>AccessDenied</Code>
  <Message>Access Denied</Message>
</Error>
```

The exact response format can vary.

### Step 4 — Record HTTP Status

```bash
export FAILED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://$DOMAIN_NAME/denied.html")
```

### Step 5 — Verify Failure

```bash
test "$FAILED_STATUS" = "403" \
  && echo "HTTP 403 REPRODUCED"
```

### Step 6 — Inspect CloudFront Headers

```bash
grep -iE \
  'HTTP/|x-cache:|x-amz-cf-id:|x-amz-cf-pop:|server:' \
  evidence/denied-headers.txt
```

### Important Headers

| Header | Investigation Purpose |
|---|---|
| HTTP status | Confirms failure |
| `X-Cache` | Cache and origin response context |
| `X-Amz-Cf-Id` | CloudFront request identifier |
| `X-Amz-Cf-Pop` | CloudFront edge location |
| `Server` | Response server information |

### Expected Observation

CloudFront returns HTTP 403 while the requested S3 object still exists.

This supports an origin authorization failure.

---

## 19. Investigate the CloudFront Distribution

### Step 1 — Retrieve Distribution Details

```bash
aws cloudfront get-distribution \
  --id "$DISTRIBUTION_ID" \
  > evidence/distribution-investigation.json
```

### Step 2 — Inspect Status and Domain

```bash
jq '.Distribution | {
  Id,
  Status,
  DomainName
}' evidence/distribution-investigation.json
```

### Step 3 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DISTRIBUTION_ID" \
  > evidence/distribution-config-investigation.json
```

### Step 4 — Inspect the Origin

```bash
jq '
  .DistributionConfig.Origins.Items[]
  | {
      Id,
      DomainName,
      OriginAccessControlId,
      S3OriginConfig
    }
' evidence/distribution-config-investigation.json
```

### Step 5 — Verify Expected OAC ID

```bash
jq -e \
  --arg oac "$OAC_ID" '
  any(
    .DistributionConfig.Origins.Items[];
    .OriginAccessControlId == $oac
  )
' evidence/distribution-config-investigation.json
```

Expected:

```text
true
```

### Step 6 — Verify Distribution Enabled

```bash
jq -e '.DistributionConfig.Enabled == true' \
  evidence/distribution-config-investigation.json
```

Expected:

```text
true
```

### Interpretation

The distribution remains configured and enabled.

The root cause is not that the CloudFront distribution was disabled or pointed to the wrong bucket.

---

## 20. Investigate OAC and S3 Permissions

### Step 1 — Retrieve OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-investigation.json
```

### Step 2 — Inspect Signing Configuration

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  Name,
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-investigation.json
```

### Step 3 — Confirm Object Existence

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key denied.html \
  > evidence/object-investigation.json
```

### Step 4 — Inspect Public Access Settings

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  > evidence/public-access-investigation.json
```

### Step 5 — Confirm Missing Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  > evidence/missing-policy-output.json \
  2> evidence/missing-policy-error.txt
```

Expected:

```text
NoSuchBucketPolicy
```

The output JSON file may be empty because the API call failed.

### Investigation Matrix

| Component | Evidence | Finding |
|---|---|---|
| CloudFront distribution | Distribution configuration | Enabled |
| S3 origin | Origin configuration | Correct |
| OAC | OAC configuration | Attached |
| SigV4 | OAC signing configuration | Enabled |
| S3 object | HeadObject | Exists |
| Block Public Access | Public access configuration | Enabled |
| Bucket policy | GetBucketPolicy | Missing |
| Viewer result | curl | HTTP 403 |

### Root Cause Evidence

The private S3 bucket does not have a policy granting the CloudFront service principal `s3:GetObject`.

---

## 21. Root Cause Analysis — Five Whys

### Why 1 — Why did CloudFront return HTTP 403?

CloudFront could not retrieve the requested object from its S3 origin.

### Why 2 — Why couldn't CloudFront retrieve the object?

S3 denied the origin request.

### Why 3 — Why did S3 deny the request?

The bucket policy that allowed CloudFront to read objects was missing.

### Why 4 — Why was the policy missing?

We deliberately deleted the lab bucket policy to simulate a production configuration error.

### Why 5 — How can the incident be prevented?

Use infrastructure-as-code reviews, bucket policy validation, configuration monitoring, and automated post-deployment HTTP checks.

### Root Cause Matrix

| Item | Finding |
|---|---|
| Incident | INC-CF-001 |
| Service | Amazon CloudFront |
| Origin | Private S3 |
| OAC | Healthy |
| Object | Exists |
| Missing permission | `s3:GetObject` |
| Missing authorization | Bucket policy |
| HTTP error | 403 AccessDenied |
| Root cause | Origin authorization failure |
| Remediation | Restore bucket policy |

### Root Cause Statement

**CloudFront returned HTTP 403 because the private S3 bucket no longer authorized the CloudFront service principal to retrieve the requested object through the intended distribution.**

---

## 22. Remediation — Restore Secure S3 Access

### Step 1 — Inspect Policy Backup

```bash
jq . evidence/bucket-policy-backup.json
```

### Step 2 — Restore Bucket Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://evidence/bucket-policy-backup.json
```

### Step 3 — Retrieve Restored Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-restored.json
```

### Step 4 — Verify Authorization

```bash
jq -e \
  --arg account "$ACCOUNT_ID" \
  --arg distribution "$DISTRIBUTION_ID" '
  any(.Statement[];
    .Effect == "Allow"
    and .Principal.Service == "cloudfront.amazonaws.com"
    and .Action == "s3:GetObject"
    and
    .Condition.StringEquals."AWS:SourceArn" ==
    (
      "arn:aws:cloudfront::" +
      $account +
      ":distribution/" +
      $distribution
    )
  )
' evidence/bucket-policy-restored.json
```

Expected:

```text
true
```

### Step 5 — Confirm Public Access Remains Blocked

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  --query PublicAccessBlockConfiguration
```

### Security Result

The private S3 origin is once again accessible to the intended CloudFront distribution.

Anonymous direct S3 access remains restricted.

### Important

A secure remediation restores the required authorization rather than weakening the bucket's public access controls.

---

## 23. Verification — HTTP 200 Recovery

### Step 1 — Request the Recovery Object

```bash
curl -sS \
  -D evidence/recovered-headers.txt \
  -o evidence/recovered-body.html \
  "https://$DOMAIN_NAME/recovered.html"
```

### Step 2 — Inspect Headers

```bash
cat evidence/recovered-headers.txt
```

Expected:

```http
HTTP/2 200
```

### Step 3 — Inspect Body

```bash
cat evidence/recovered-body.html
```

Expected content:

```html
<h1>Recovery Verified - HTTP 200</h1>
```

### Step 4 — Save Recovered Status

```bash
export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://$DOMAIN_NAME/recovered.html")
```

### Step 5 — Verify HTTP 200

```bash
test "$RECOVERED_STATUS" = "200" \
  && echo "RECOVERY VERIFIED"
```

### Step 6 — Compare All Three Stages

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

### Step 7 — Save Verification Evidence

```bash
jq -n \
  --arg healthy "$HEALTHY_STATUS" \
  --arg failed "$FAILED_STATUS" \
  --arg recovered "$RECOVERED_STATUS" '
{
  IncidentId: "INC-CF-001",
  HealthyStatus: $healthy,
  FaultStatus: $failed,
  RecoveryStatus: $recovered,
  RootCause: "Missing CloudFront S3 read permission",
  Remediation: "Restored least-privilege bucket policy"
}' > evidence/verification.json
```

### Final Verification Matrix

| Component | Expected |
|---|---|
| Distribution | Enabled |
| OAC | Attached |
| OAC signing | SigV4 |
| Object | Exists |
| S3 policy | Restored |
| Block Public Access | Enabled |
| Anonymous S3 access | Denied |
| CloudFront recovery path | HTTP 200 |
| Incident status | Resolved when verified |

---

## 24. Troubleshooting Other CloudFront 403 Causes

CloudFront 403 errors have multiple potential causes.

### Scenario A — Missing S3 Object

A nonexistent object can produce HTTP 403 when the requesting principal lacks `s3:ListBucket`.

Investigation:

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key missing.html
```

### Scenario B — Incorrect OAC

Inspect:

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID"
```

### Scenario C — Incorrect Distribution ARN

Review the bucket policy's:

```text
AWS:SourceArn
```

Ensure it identifies the intended CloudFront distribution.

### Scenario D — Public Access Block Misunderstanding

S3 Block Public Access should remain enabled.

A properly scoped OAC bucket policy is not the same as allowing anonymous public access.

### Scenario E — SSE-KMS Object Encryption

An SSE-KMS-protected object may require additional authorization through the KMS key policy.

### Scenario F — AWS WAF

A WAF rule associated with CloudFront can return HTTP 403 before a request reaches S3.

### Scenario G — Signed URLs

Restricted CloudFront content can return access-denied errors when signatures or trusted key configuration are incorrect.

### Scenario H — Cached Error Response

CloudFront can cache HTTP errors separately from normal object TTL settings.

Even when normal content caching is minimized, S3 origin errors can still be cached briefly.

Use a fresh object path or an approved invalidation when necessary.

### Troubleshooting Matrix

| Symptom | Possible Cause | Investigation |
|---|---|---|
| 403 for existing object | S3 bucket policy | `get-bucket-policy` |
| 403 with new OAC | OAC misconfiguration | `get-origin-access-control` |
| 403 on missing path | Object not found | `head-object` |
| 403 for encrypted object | KMS authorization | Key policy |
| 403 at edge | WAF rule | WAF logs |
| 403 for private content | Signed URL | Signature and key group |
| 403 after remediation | Cached error | New path or invalidation |
| Direct S3 returns 403 | Private bucket | Expected in this design |

---

## 25. Monitoring and Security Considerations

### CloudFront HTTP Metrics

Useful production monitoring signals include:

- Total requests.
- 4xx error rate.
- 5xx error rate.
- Origin error trends.
- Cache hit rate.
- Request volume.

### HTTP Evidence

Useful response headers include:

```text
X-Cache
X-Amz-Cf-Id
X-Amz-Cf-Pop
Age
Cache-Control
```

### Production Logging

Depending on the organization's requirements, investigations may use:

- CloudFront standard logs.
- CloudFront real-time logs.
- S3 server access logs.
- CloudTrail management events.
- CloudTrail S3 data events when explicitly enabled.
- AWS WAF logs when applicable.

### Security Best Practices

**1. Private origins:** Keep the S3 bucket private and use OAC.

**2. Least privilege:** Grant only necessary S3 object permissions to the intended distribution.

**3. Configuration review:** Review bucket-policy and CloudFront changes before deployment.

**4. Explicit deny investigation:** Check other policies for denies that override intended allows.

**5. KMS permissions:** Ensure encrypted objects have the required key-policy permissions.

**6. Access monitoring:** Detect unexpected changes to S3 bucket policies.

**7. Evidence preservation:** Retain relevant HTTP responses and configuration evidence.

**8. Safe remediation:** Do not grant public S3 access to fix an authorization incident.

### Production Prevention

Organizations can reduce recurrence through infrastructure-as-code reviews, policy validation, automated HTTP health tests, configuration change alerts, and least-privilege security controls.

---

## 26. Cost Management

### Potential AWS Costs

| Resource | Cost Consideration |
|---|---|
| CloudFront distribution | Requests and data transfer |
| S3 bucket | Storage and requests |
| OAC | No separate OAC charge |
| CloudFront invalidations | Charges may apply |
| CloudWatch | Additional logging or monitoring charges |
| Route 53 | Not created |
| AWS WAF | Not created |
| EC2 | Not created |
| ALB | Not created |

### Cost Controls

1. Use only three small HTML objects.
2. Avoid traffic-generation tools.
3. Avoid unnecessary invalidations.
4. Use a dedicated CloudFront distribution.
5. Do not enable optional paid logging for this lab.
6. Delete temporary resources after investigation.
7. Review actual AWS charges through billing tools when needed.

### Important

CloudFront is a global service.

The distribution can continue serving traffic until it is disabled and deleted.

Cleanup is an essential part of the lab.

---

## 27. Thorough Cleanup

### Objective

Remove only the CloudFront distribution, OAC, and S3 bucket created for this lab.

Preserve investigation evidence locally.

### Step 1 — Confirm Resource Identifiers

```bash
echo "$DISTRIBUTION_ID"
echo "$BUCKET_NAME"
echo "$OAC_ID"
```

### Step 2 — Retrieve Current Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DISTRIBUTION_ID" \
  > evidence/distribution-before-cleanup.json
```

### Step 3 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' \
  evidence/distribution-before-cleanup.json)
```

### Step 4 — Build Disabled Configuration

```bash
jq '
  .DistributionConfig
  | .Enabled = false
' evidence/distribution-before-cleanup.json \
  > evidence/distribution-disabled-config.json
```

### Step 5 — Disable Distribution

```bash
aws cloudfront update-distribution \
  --id "$DISTRIBUTION_ID" \
  --distribution-config file://evidence/distribution-disabled-config.json \
  --if-match "$DIST_ETAG" \
  > evidence/distribution-disabled-response.json
```

### Step 6 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DISTRIBUTION_ID"
```

### Step 7 — Verify Distribution Disabled

```bash
aws cloudfront get-distribution \
  --id "$DISTRIBUTION_ID" \
  --query 'Distribution.[Status,DistributionConfig.Enabled]' \
  --output text
```

Expected:

```text
Deployed    False
```

### Step 8 — Retrieve Current ETag

```bash
export DELETE_ETAG=$(aws cloudfront get-distribution-config \
  --id "$DISTRIBUTION_ID" \
  --query ETag \
  --output text)
```

### Step 9 — Delete Distribution

```bash
aws cloudfront delete-distribution \
  --id "$DISTRIBUTION_ID" \
  --if-match "$DELETE_ETAG"
```

### Step 10 — Retrieve OAC ETag

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

### Step 11 — Delete OAC

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

### Step 12 — Delete S3 Objects

```bash
aws s3 rm "s3://$BUCKET_NAME/" \
  --recursive
```

### Step 13 — Delete Bucket

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

### Step 14 — Verify CloudFront Cleanup

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DISTRIBUTION_ID'].Id"
```

Expected:

```json
[]
```

### Step 15 — Verify S3 Cleanup

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: a non-success response indicating the bucket is no longer available.

### Cleanup Matrix

| Resource | Final State |
|---|---|
| Lab CloudFront distribution | Deleted |
| Lab OAC | Deleted |
| Lab S3 objects | Deleted |
| Lab S3 bucket | Deleted |
| Existing distributions | Unchanged |
| Existing S3 buckets | Unchanged |
| Production resources | Unmodified |
| Private evidence | Preserved locally |

### Important

If CloudFront reports that an OAC is still in use, check its distribution references.

Do not modify unrelated distributions to force deletion.

---

## 28. Generate Incident Report

### Step 1 — Generate Structured Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg distribution "$DISTRIBUTION_ID" \
  --arg domain "$DOMAIN_NAME" \
  --slurpfile verification evidence/verification.json '
{
  IncidentId: $incident,
  Scenario: "CloudFront 403 AccessDenied",
  DistributionId: $distribution,
  DistributionDomain: $domain,
  S3Bucket: $bucket,
  RootCause: "Missing S3 bucket authorization",
  RequiredPermission: "s3:GetObject",
  Remediation: "Restore CloudFront OAC bucket policy",
  Verification: $verification[0],
  S3MadePublic: false,
  InfrastructureModified: true,
  ModificationScope: "Lab resources only"
}' > evidence/incident-summary.json
```

### Step 2 — Inspect Incident Summary

```bash
jq . evidence/incident-summary.json
```

### Step 3 — Create Human-Readable Conclusion

```bash
cat > evidence/investigation-conclusion.txt <<'EOF'
Incident: INC-CF-001
Scenario: CloudFront 403 AccessDenied

Architecture:
CloudFront -> OAC -> Private S3

Healthy Baseline:
CloudFront returned HTTP 200.

Fault Injection:
Deleted the lab S3 bucket policy.

Observed Behavior:
CloudFront returned HTTP 403 for an existing S3 object.

Investigation:
Verified CloudFront distribution.
Verified S3 origin.
Verified OAC signing.
Verified object existence.
Verified S3 public access restrictions.
Confirmed missing bucket policy.

Root Cause:
CloudFront lacked s3:GetObject authorization.

Remediation:
Restored least-privilege bucket policy.

Verification:
HTTP 200 -> HTTP 403 -> HTTP 200.

Security:
S3 Block Public Access remained enabled.
No anonymous public read permission granted.

Cleanup:
Remove lab distribution, OAC, and S3 bucket.
Preserve local incident evidence.
EOF
```

### Step 4 — Record Completion Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/investigation-completed.txt
```

### Incident Outcome

| Item | Expected Result |
|---|---|
| Incident | INC-CF-001 |
| Fault | Missing S3 bucket policy |
| Root cause | CloudFront authorization |
| Healthy baseline | 200 |
| Failure | 403 |
| Recovery | 200 |
| S3 public access | Remained blocked |
| Remediation | Completed |
| Evidence | Saved |
| Cleanup | Completed after verification |

---

## 29. Interview Preparation and Repository Structure

### Interview Questions

**Q1. Why does CloudFront return HTTP 403 with an S3 origin?**

S3 may deny the request because of a missing bucket policy, incorrect OAC configuration, explicit deny, KMS authorization, or other access restrictions.

**Q2. What is CloudFront Origin Access Control?**

OAC allows CloudFront to sign requests to supported private origins using AWS Signature Version 4.

**Q3. Which principal must the S3 bucket policy allow?**

`cloudfront.amazonaws.com`.

**Q4. Which permission is needed to read S3 objects?**

`s3:GetObject`.

**Q5. Why use `AWS:SourceArn`?**

To restrict permission to the intended CloudFront distribution.

**Q6. Why should the S3 bucket remain private?**

To prevent viewers from bypassing the intended CloudFront access path.

**Q7. Does creating an OAC automatically grant S3 object access?**

No. The S3 bucket policy must authorize the CloudFront distribution.

**Q8. What is the difference between OAC and OAI?**

OAC is the newer recommended access mechanism for supported S3 origins, while OAI is the legacy approach.

**Q9. What is SigV4?**

AWS Signature Version 4 is a mechanism for signing authenticated AWS requests.

**Q10. Why can a nonexistent object produce 403 instead of 404?**

S3 may return AccessDenied when the requester lacks `s3:ListBucket`, preventing disclosure of whether the object exists.

**Q11. Can AWS WAF cause CloudFront 403?**

Yes. A WAF rule can block a viewer request before it reaches the S3 origin.

**Q12. Can SSE-KMS cause AccessDenied?**

Yes. CloudFront may need additional KMS authorization to retrieve encrypted objects.

**Q13. Why might 403 remain after fixing the bucket policy?**

CloudFront may serve a cached error response until it expires or is invalidated.

**Q14. What evidence should you collect during the investigation?**

HTTP headers, request IDs, distribution configuration, OAC settings, bucket policy, object metadata, and relevant logging.

**Q15. Should you disable S3 Block Public Access to fix 403?**

No. Restore the required least-privilege authorization instead.

**Q16. Why verify the CloudFront origin endpoint?**

An incorrect origin endpoint can produce different errors and may not support the intended OAC architecture.

**Q17. What is a CloudFront cache miss?**

A request for content that CloudFront does not currently have cached, requiring an origin fetch.

**Q18. Why did we use three separate HTML files?**

To distinguish baseline, fault, and recovery responses while reducing the effect of previously cached content or error responses.

**Q19. How do you delete a CloudFront distribution?**

Disable it, wait for deployment, then delete it using the current ETag.

**Q20. What is the main Cloud Security Engineering lesson?**

Authentication, origin authorization, content availability, and public access restrictions must be investigated independently.

**Q21. How would you explain this lab in a Cloud Security Engineer interview?**

I created a CloudFront distribution using a private S3 bucket protected by Origin Access Control.

I configured a least-privilege S3 bucket policy allowing the CloudFront service principal to retrieve objects only through the intended distribution.

I first verified that CloudFront returned HTTP 200 while anonymous direct S3 access was denied.

To simulate a production incident, I deleted the bucket policy and reproduced an HTTP 403 AccessDenied response.

I investigated the distribution configuration, OAC signing settings, S3 object existence, public access restrictions, and missing bucket authorization.

After identifying the root cause as missing `s3:GetObject` permission, I restored the bucket policy and verified HTTP 200 recovery.

Finally, I documented the incident and removed the CloudFront distribution, OAC, and S3 bucket without making the origin public.

This lab demonstrated CloudFront troubleshooting, private S3 origin security, IAM resource policies, AWS CLI investigation, and safe remediation.

### Repository Structure

```text
aws-cloudfront-troubleshooting-labs/
│
├── README.md
│
├── 01-cloudfront-403-accessdenied/
│   ├── README.md
│   ├── .gitignore
│   └── site/
│       ├── healthy.html
│       ├── denied.html
│       └── recovered.html
│
├── 02-cloudfront-404-not-found/
├── 03-cloudfront-502-bad-gateway/
├── 04-cloudfront-504-gateway-timeout/
├── 05-origin-access-control-failure/
├── 06-cloudfront-cache-not-updating/
├── 07-https-certificate-error/
├── 08-cloudfront-custom-domain-problem/
├── 09-cloudfront-waf-blocking-request/
├── 10-cloudfront-signed-url-failure/
├── 11-incorrect-cache-behavior/
└── 12-cloudfront-origin-failover/
```

### Local Investigation Evidence

```text
01-cloudfront-403-accessdenied/
│
├── README.md
├── .gitignore
├── lab01-resources.env
├── distribution-config.json
├── bucket-policy.json
│
├── site/
│   ├── healthy.html
│   ├── denied.html
│   └── recovered.html
│
└── evidence/
    ├── aws-identity.json
    ├── s3-public-access.json
    ├── denied-object-metadata.json
    ├── oac-created.json
    ├── distribution-created.json
    ├── bucket-policy-healthy.json
    ├── healthy-headers.txt
    ├── healthy-body.html
    ├── bucket-policy-backup.json
    ├── denied-object-still-exists.json
    ├── denied-headers.txt
    ├── denied-body.xml
    ├── distribution-investigation.json
    ├── distribution-config-investigation.json
    ├── oac-investigation.json
    ├── object-investigation.json
    ├── public-access-investigation.json
    ├── missing-policy-error.txt
    ├── bucket-policy-restored.json
    ├── recovered-headers.txt
    ├── recovered-body.html
    ├── verification.json
    ├── incident-summary.json
    ├── investigation-conclusion.txt
    ├── investigation-completed.txt
    ├── distribution-before-cleanup.json
    ├── distribution-disabled-config.json
    └── distribution-disabled-response.json
```

Some files are generated only when their corresponding steps have completed successfully.

### Recommended Public GitHub Directory

```text
01-cloudfront-403-accessdenied/
├── README.md
├── .gitignore
└── site/
    ├── healthy.html
    ├── denied.html
    └── recovered.html
```

### Skills Demonstrated

- Amazon CloudFront.
- Amazon S3.
- Origin Access Control.
- AWS Signature Version 4.
- IAM resource-based policies.
- S3 Block Public Access.
- HTTP 403 investigation.
- curl troubleshooting.
- AWS CLI and jq.
- Fault injection.
- Root cause analysis.
- Secure remediation.
- CloudFront error caching.
- Cloud Security Engineering incident reporting.
- AWS resource cleanup.

---

## 30. Lessons Learned and Final Outcome

### Lessons Learned

This lab demonstrated how CloudFront can return HTTP 403 even when the distribution is enabled and the requested object exists.

We created a private Amazon S3 bucket and kept S3 Block Public Access enabled.

We uploaded three HTML files and configured CloudFront Origin Access Control using AWS Signature Version 4.

We then created a CloudFront distribution and applied a least-privilege bucket policy granting read access to the intended distribution.

Our healthy baseline confirmed that CloudFront could retrieve an HTML object successfully.

Next, we deliberately removed the S3 bucket policy.

CloudFront then returned HTTP 403 AccessDenied for an existing object.

We investigated the CloudFront distribution, S3 origin, OAC configuration, object existence, public access controls, and bucket-policy authorization.

The evidence showed that the distribution and OAC were functioning as configured, but S3 no longer granted CloudFront permission to retrieve objects.

We identified the root cause as missing `s3:GetObject` authorization.

We restored the original bucket policy and verified HTTP 200 recovery using a separate object path.

Throughout the exercise, S3 Block Public Access remained enabled and the bucket was never made publicly readable.

Finally, we prepared an incident report and documented safe cleanup of the CloudFront distribution, OAC, and S3 bucket.

### Final Outcome

| Item | Expected Result |
|---|---|
| Incident ID | INC-CF-001 |
| Scenario | CloudFront 403 AccessDenied |
| AWS Region | us-east-1 |
| CloudFront distribution | Created |
| S3 origin | Private |
| OAC | Configured |
| SigV4 signing | Enabled |
| S3 Block Public Access | Enabled |
| HTML objects | Created |
| Healthy bucket policy | Applied |
| Healthy HTTP response | 200 |
| Fault injection | Bucket policy removed |
| Fault HTTP response | 403 |
| Root cause | Missing `s3:GetObject` authorization |
| Remediation | Bucket policy restored |
| Recovery HTTP response | 200 |
| Public S3 access | Not granted |
| Incident report | Created |
| Cleanup | Lab resources deleted |
| Incident status | Resolved when verified |

### Final Conclusion

Amazon CloudFront and Amazon S3 form a common architecture for securely delivering static content.

Origin Access Control allows CloudFront to authenticate its origin requests, but the S3 bucket policy must still authorize the distribution.

A missing or incorrect policy can cause HTTP 403 responses even when the object exists and CloudFront is otherwise healthy.

Cloud Security Engineers should identify the authorization failure and restore the required least-privilege policy without exposing the S3 bucket publicly.

**Key Takeaway: Secure CloudFront troubleshooting requires understanding the distinction between signed origin requests, S3 authorization, object existence, and HTTP error caching.**

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [Troubleshooting CloudFront HTTP 403 Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [Restrict Access to an S3 Origin Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Create a CloudFront Distribution Using AWS CLI](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/get-started-cli-tutorial.html)
- [Troubleshooting Amazon S3 AccessDenied](https://docs.aws.amazon.com/AmazonS3/latest/userguide/troubleshoot-403-errors.html)
- [Control How Long CloudFront Caches Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/custom-error-pages-expiration.html)
- [AWS CLI — CreateDistribution](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/create-distribution.html)
- [AWS CLI — GetDistributionConfig](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/get-distribution-config.html)
- [AWS CLI — DeleteDistribution](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/delete-distribution.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)