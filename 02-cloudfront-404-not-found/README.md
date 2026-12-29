# Lab 02 — Amazon CloudFront 404 Not Found

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `404 Not Found` error caused by a missing object in a private Amazon S3 origin.

Amazon CloudFront is a content delivery network (CDN) that distributes application content through globally distributed edge locations.

Organizations commonly use CloudFront with Amazon S3 to deliver websites, images, JavaScript files, CSS files, application assets, documents, and downloadable content.

However, CloudFront cannot retrieve an object when the requested resource does not exist at the expected origin location.

Common causes of CloudFront 404 errors include:

- Missing S3 objects.
- Incorrect object key names.
- Case-sensitive filename mismatches.
- Incorrect CloudFront origin paths.
- Incomplete application deployments.
- Incorrect application URLs.
- Missing default root objects.
- Cached HTTP error responses.
- Incorrect cache behavior routing.
- Accidental object deletion.

This lab uses a private S3 bucket, CloudFront Origin Access Control (OAC), a CloudFront distribution, AWS CLI, Bash, and Linux troubleshooting utilities.

A controlled deployment failure is introduced by withholding a required HTML file from the S3 origin.

The investigation follows a production-style incident response workflow to identify the missing resource, restore the object, invalidate cached errors, and verify service recovery.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-002 |
| Incident Title | CloudFront 404 Not Found |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Category | Content Delivery |
| Subcategory | Missing Origin Object |
| Severity | SEV-3 — Partial Service Degradation |
| Difficulty | Beginner |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | Origin Access Control |
| HTTP Error | 404 Not Found |
| S3 Error | NoSuchKey |
| Affected Resource | /products.html |
| Root Cause | Missing S3 object |
| Remediation | Upload missing object |
| Cache Recovery | Targeted invalidation |
| Expected Recovery | HTTP 200 OK |
| Estimated Duration | 30–60 minutes |
| Incident Type | Controlled fault injection |

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Create a private Amazon S3 origin.
- Configure CloudFront Origin Access Control.
- Create a CloudFront distribution using AWS CLI.
- Configure a distribution-specific S3 bucket policy.
- Establish a healthy application baseline.
- Simulate an incomplete application deployment.
- Reproduce an HTTP 404 error.
- Investigate HTTP response headers.
- Identify missing S3 objects.
- Investigate case-sensitive object keys.
- Inspect CloudFront origin configuration.
- Troubleshoot cached HTTP errors.
- Restore missing application content.
- Perform targeted CloudFront invalidation.
- Verify application recovery.
- Investigate CloudWatch metrics.
- Maintain private S3 origin security.
- Safely remove CloudFront and S3 resources.

---

## 03. Production Incident Scenario

A company hosts its static e-commerce website using Amazon S3 and Amazon CloudFront.

The website contains three application pages.

| Application Page | Object Key |
|---|---|
| Homepage | index.html |
| About Page | about.html |
| Products Page | products.html |

Following a frontend deployment, customers report that the products page is unavailable.

The homepage and about page continue working normally.

### Reported Symptoms

| Request | Response |
|---|---|
| `/` | 200 OK |
| `/index.html` | 200 OK |
| `/about.html` | 200 OK |
| `/products.html` | 404 Not Found |

### Customer Impact

- Customers cannot access the products page.
- Product browsing is interrupted.
- Website navigation contains a broken link.
- Potential customer purchases are affected.
- Other website resources remain available.

### Engineering Responsibility

The Cloud Engineering team must determine whether the incident originates from:

- CloudFront configuration.
- S3 object availability.
- Application deployment.
- Origin path configuration.
- Object permissions.
- Cached error responses.

The investigation must preserve the security of the private S3 bucket.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[Amazon CloudFront]
    B --> C{Cache Hit?}
    C -->|Yes| D[Return Cached Content]
    C -->|No| E[Origin Access Control]
    E -->|Signed Request| F[Private S3 Bucket]
    F --> G[index.html]
    F --> H[about.html]
    F --> I[products.html]
    G --> J[HTTP 200 OK]
    H --> J
    I --> J
    D --> J
```

### Healthy Request Workflow

1. A customer requests `/products.html`.
2. CloudFront receives the HTTPS request.
3. CloudFront checks its edge cache.
4. A cache miss causes CloudFront to contact S3.
5. OAC signs the origin request using AWS Signature Version 4.
6. S3 evaluates the bucket policy.
7. S3 locates the requested object.
8. S3 returns the object.
9. CloudFront caches the response.
10. The customer receives HTTP 200 OK.

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|GET /products.html| B[Amazon CloudFront]
    B --> C[Cache Miss]
    C --> D[Origin Access Control]
    D --> E[Private S3 Bucket]
    E --> F{Object Exists?}
    F -->|Yes| G[HTTP 200 OK]
    F -->|No| H[NoSuchKey]
    H --> I[HTTP 404 Not Found]
    I --> J[CloudFront Error Cache]
    J --> K[Customer Receives 404]
```

The CloudFront distribution remains operational.

The S3 bucket remains accessible through OAC.

However, the requested object is missing from the origin.

CloudFront can also temporarily cache the error response, allowing the failure to continue after the object has been restored.

---

## 06. Understanding HTTP 404 Not Found

HTTP 404 indicates that the requested resource could not be found.

For example, a customer requests:

```text
https://d123example.cloudfront.net/products.html
```

CloudFront attempts to retrieve the following S3 object when no origin path is configured:

```text
s3://example-bucket/products.html
```

If the object does not exist and the requesting principal has the appropriate bucket-listing permission, S3 returns:

```xml
<Error>
    <Code>NoSuchKey</Code>
    <Message>The specified key does not exist.</Message>
    <Key>products.html</Key>
</Error>
```

CloudFront forwards the HTTP error response to the viewer unless a custom error response changes that behavior.

### Common HTTP Status Codes

| HTTP Code | Meaning | Common CloudFront Cause |
|---|---|---|
| 200 | OK | Successful content delivery |
| 301 | Moved Permanently | Redirect configuration |
| 302 | Found | Temporary redirect |
| 403 | Forbidden | Access denied |
| 404 | Not Found | Missing origin resource |
| 500 | Internal Server Error | Origin application failure |
| 502 | Bad Gateway | Origin TLS or connectivity failure |
| 503 | Service Unavailable | Origin availability or capacity issue |
| 504 | Gateway Timeout | Origin response timeout |

---

## 07. CloudFront 403 vs. 404

Understanding the difference between HTTP 403 and HTTP 404 is important when troubleshooting private S3 origins.

| Feature | HTTP 403 | HTTP 404 |
|---|---|---|
| Error | AccessDenied | Not Found |
| Typical Issue | Authorization failure | Missing resource |
| Object Exists | Possibly | Usually missing |
| Bucket Policy | Potentially incorrect | May be correct |
| OAC Configuration | Investigate | Verify |
| Object Key | Verify | Investigate |
| Primary Investigation | Permissions | Resource availability |
| Example Remediation | Correct bucket policy | Restore missing object |

### Important Amazon S3 Behavior

When a requested object does not exist, S3 can return different responses depending on the requester's permissions.

| Permission | Missing Object Response |
|---|---|
| With `s3:ListBucket` | 404 Not Found |
| Without `s3:ListBucket` | 403 Access Denied |

This behavior prevents unauthorized users from discovering whether specific objects exist.

This lab intentionally grants the CloudFront distribution `s3:ListBucket` permission on a dedicated sandbox bucket so that the missing object produces a reproducible HTTP 404 response.

Production environments should evaluate whether CloudFront requires this permission because it can expose object listings through certain requests.

---

## 08. Understanding S3 Object Keys

Amazon S3 uses object keys to identify stored resources.

S3 object keys are case-sensitive.

The following keys represent different objects.

```text
products.html
Products.html
PRODUCTS.html
products.HTML
```

The following paths also represent different objects.

```text
products.html
pages/products.html
website/products.html
assets/products.html
```

### Example Object Mapping

| CloudFront Request | S3 Object Key | Expected Result |
|---|---|---|
| `/index.html` | index.html | 200 |
| `/about.html` | about.html | 200 |
| `/products.html` | products.html | 200 if present |
| `/Products.html` | Products.html | 404 if absent |
| `/pages/products.html` | pages/products.html | 404 if absent |
| `/product.html` | product.html | 404 if absent |

These examples assume an empty CloudFront origin path and no URL rewriting.

---

## 09. Understanding CloudFront Error Caching

CloudFront can cache HTTP error responses to reduce repeated requests to unhealthy or unavailable origins.

Consider the following sequence.

```mermaid
sequenceDiagram
    participant U as User
    participant CF as CloudFront
    participant S3 as Amazon S3

    U->>CF: GET /products.html
    CF->>S3: Retrieve products.html
    S3-->>CF: 404 NoSuchKey
    CF-->>U: HTTP 404
    Note over CF: Cache error response
    Note over S3: Engineer uploads products.html
    U->>CF: GET /products.html
    CF-->>U: Cached HTTP 404
    Note over CF: Invalidation or expiration
    U->>CF: GET /products.html
    CF->>S3: Retrieve products.html
    S3-->>CF: HTTP 200
    CF-->>U: HTTP 200
```

CloudFront normally caches supported error responses for a default duration of 10 seconds.

This lab configures a 60-second error caching minimum TTL for HTTP 404 to make the behavior easier to observe.

### Recovery Options

- Wait for the cached error to expire.
- Invalidate the affected object path.
- Correct inappropriate error caching settings.
- Use versioned application assets where appropriate.

A cache invalidation cannot restore a missing origin object. The origin issue must be corrected first.

---

## 10. Prerequisites and Safety

### Required Tools

- AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- jq.
- curl.
- Git.

### Required AWS Permissions

The following permissions cover the main lab operations.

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
| CloudFront | DeleteOriginAccessControl |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | CreateInvalidation |
| CloudFront | GetInvalidation |
| CloudWatch | GetMetricStatistics |

### Safety Requirements

- Use a dedicated AWS sandbox account.
- Create a new S3 bucket for this lab.
- Keep S3 Block Public Access enabled.
- Use non-sensitive sample application content.
- Never modify production CloudFront distributions.
- Never commit AWS credentials.
- Review generated configuration files before publishing.
- Remove all AWS resources after completing the lab.

CloudFront distributions are globally accessible through their assigned domain names. Only synthetic website content should be uploaded.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

```bash
sudo apt update
```

Install the required Linux utilities.

```bash
sudo apt install -y curl jq unzip git
```

Verify the installed tools.

```bash
aws --version
```

```bash
jq --version
```

```bash
curl --version
```

```bash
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
export AWS_REGION=us-east-1
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
```

Verify the configured Region.

```bash
echo "$AWS_REGION"
```

Expected output:

```text
us-east-1
```

---

## 12. Configure Lab Directory and Variables

Navigate to the repository root.

```bash
cd ~/aws-cloudfront-troubleshooting-labs
```

Create the lab directory.

```bash
mkdir -p 02-cloudfront-404-not-found
cd 02-cloudfront-404-not-found
```

Create working directories.

```bash
mkdir -p website configs evidence
```

Configure lab variables.

```bash
export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)

export LAB_ID=$(date +%s)

export BUCKET_NAME="cf-404-lab-${ACCOUNT_ID}-${LAB_ID}"

export OAC_NAME="cf-404-oac-${LAB_ID}"

export ORIGIN_ID="s3-origin-404"

export ORIGIN_DOMAIN="${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com"
```

Verify the variables.

```bash
echo "Account ID: $ACCOUNT_ID"
echo "Region: $AWS_REGION"
echo "Bucket: $BUCKET_NAME"
echo "OAC: $OAC_NAME"
echo "Origin: $ORIGIN_DOMAIN"
```

Create a local `.gitignore` file.

```bash
cat > .gitignore <<'EOF'
.env
lab.env
configs/
evidence/
*.pem
*.key
.aws/
EOF
```

Create a helper function to save resource identifiers locally.

```bash
save_lab_state() {
  (
    umask 077

    declare -p AWS_REGION AWS_DEFAULT_REGION \
      ACCOUNT_ID LAB_ID BUCKET_NAME OAC_NAME \
      ORIGIN_ID ORIGIN_DOMAIN > lab.env

    for variable in OAC_ID DIST_ID CF_DOMAIN DIST_ARN INVALIDATION_ID
    do
      if [[ -v "$variable" ]]; then
        declare -p "$variable" >> lab.env
      fi
    done
  )
}
```

Save the initial lab state.

```bash
save_lab_state
```

If the terminal is closed, restore the saved variables from the lab directory.

```bash
source lab.env
export AWS_PAGER=""
```

Run the helper function definition again before saving additional resource identifiers in a new terminal.

---

## 13. Create the Private Amazon S3 Bucket

Create a new S3 bucket.

```bash
aws s3api create-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

Explicitly enable all four S3 Block Public Access settings.

```bash
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

Verify the configuration.

```bash
aws s3api get-public-access-block \
  --bucket "$BUCKET_NAME" \
  | tee evidence/s3-public-access-block.json
```

Expected output:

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

Confirm the bucket is accessible using the authenticated AWS CLI identity.

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

A successful command normally produces no terminal output.

---

## 14. Create Website Application Files

Create the homepage.

```bash
cat > website/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront Lab 02</title>
</head>
<body>
    <h1>CloudFront Troubleshooting Lab</h1>
    <p>Homepage is working successfully.</p>

    <a href="/about.html">About Us</a>
    <a href="/products.html">Products</a>
</body>
</html>
EOF
```

Create the about page.

```bash
cat > website/about.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>About Us</title>
</head>
<body>
    <h1>About Us</h1>
    <p>Our website uses Amazon CloudFront and Amazon S3.</p>
</body>
</html>
EOF
```

Create the products page locally.

```bash
cat > website/products.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>Products</title>
</head>
<body>
    <h1>Products Page</h1>
    <p>Products page restored successfully.</p>
</body>
</html>
EOF
```

Verify the local files.

```bash
ls -lh website/
```

Expected files:

```text
about.html
index.html
products.html
```

All three files exist locally.

Only two files will initially be deployed to Amazon S3 to simulate an incomplete application deployment.

---

## 15. Upload Initial Website Content

Upload the homepage.

```bash
aws s3 cp website/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html"
```

Upload the about page.

```bash
aws s3 cp website/about.html \
  "s3://${BUCKET_NAME}/about.html" \
  --content-type "text/html"
```

Intentionally withhold `products.html`.

Verify the uploaded objects.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  | tee evidence/initial-s3-objects.txt
```

Expected object listing:

```text
about.html
index.html
```

Compare the local application with the deployed content.

| File | Local Filesystem | S3 Origin |
|---|---|---|
| index.html | Present | Present |
| about.html | Present | Present |
| products.html | Present | Missing |

Verify that anonymous S3 access is blocked.

```bash
curl -sSI "https://${ORIGIN_DOMAIN}/index.html"
```

Expected response:

```text
HTTP/1.1 403 Forbidden
```

This confirms that the existing object cannot be retrieved anonymously through the S3 REST endpoint.

---

## 16. Create CloudFront Origin Access Control

Origin Access Control allows CloudFront to authenticate requests to the private S3 origin.

Create the OAC configuration.

```bash
cat > configs/oac.json <<EOF
{
    "Name": "${OAC_NAME}",
    "Description": "CloudFront 404 troubleshooting lab",
    "SigningProtocol": "sigv4",
    "SigningBehavior": "always",
    "OriginAccessControlOriginType": "s3"
}
EOF
```

Create the OAC.

```bash
aws cloudfront create-origin-access-control \
  --origin-access-control-config file://configs/oac.json \
  > configs/oac-output.json
```

Extract the OAC ID.

```bash
export OAC_ID=$(jq -r \
  '.OriginAccessControl.Id' configs/oac-output.json)
```

Verify the OAC ID.

```bash
echo "$OAC_ID"
```

Save the resource identifier.

```bash
save_lab_state
```

Inspect the OAC configuration.

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  | tee evidence/oac-configuration.json
```

### Configuration Explanation

| Setting | Value | Purpose |
|---|---|---|
| SigningProtocol | sigv4 | AWS Signature Version 4 |
| SigningBehavior | always | Sign origin requests |
| Origin Type | s3 | Amazon S3 origin |
| Name | Unique lab name | Identify the OAC |

The lab uses an S3 REST endpoint because OAC does not support S3 website endpoints.

---

## 17. Create the CloudFront Distribution

Create the distribution configuration.

```bash
cat > configs/distribution.json <<EOF
{
    "CallerReference": "cf-404-${LAB_ID}",
    "Comment": "Lab 02 CloudFront 404 Not Found",
    "Enabled": true,
    "DefaultRootObject": "index.html",
    "Origins": {
        "Quantity": 1,
        "Items": [
            {
                "Id": "${ORIGIN_ID}",
                "DomainName": "${ORIGIN_DOMAIN}",
                "OriginPath": "",
                "OriginAccessControlId": "${OAC_ID}",
                "S3OriginConfig": {
                    "OriginAccessIdentity": ""
                }
            }
        ]
    },
    "DefaultCacheBehavior": {
        "TargetOriginId": "${ORIGIN_ID}",
        "ViewerProtocolPolicy": "redirect-to-https",
        "AllowedMethods": {
            "Quantity": 2,
            "Items": ["GET", "HEAD"],
            "CachedMethods": {
                "Quantity": 2,
                "Items": ["GET", "HEAD"]
            }
        },
        "Compress": true,
        "ForwardedValues": {
            "QueryString": false,
            "Cookies": {
                "Forward": "none"
            }
        },
        "MinTTL": 0,
        "DefaultTTL": 300,
        "MaxTTL": 86400
    },
    "CustomErrorResponses": {
        "Quantity": 1,
        "Items": [
            {
                "ErrorCode": 404,
                "ErrorCachingMinTTL": 60
            }
        ]
    },
    "ViewerCertificate": {
        "CloudFrontDefaultCertificate": true
    },
    "PriceClass": "PriceClass_100",
    "HttpVersion": "http2",
    "IsIPV6Enabled": true
}
EOF
```

Validate the JSON configuration.

```bash
jq empty configs/distribution.json
```

Create the distribution.

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > configs/distribution-output.json
```

Extract the distribution ID.

```bash
export DIST_ID=$(jq -r \
  '.Distribution.Id' configs/distribution-output.json)
```

Extract the CloudFront domain name.

```bash
export CF_DOMAIN=$(jq -r \
  '.Distribution.DomainName' configs/distribution-output.json)
```

Extract the distribution ARN.

```bash
export DIST_ARN=$(jq -r \
  '.Distribution.ARN' configs/distribution-output.json)
```

Verify the resource identifiers.

```bash
echo "Distribution ID: $DIST_ID"
echo "CloudFront Domain: $CF_DOMAIN"
echo "Distribution ARN: $DIST_ARN"
```

Save the lab state.

```bash
save_lab_state
```

### Important Distribution Settings

| Configuration | Value |
|---|---|
| Default Root Object | index.html |
| Origin Path | Empty |
| Viewer Protocol | Redirect to HTTPS |
| Allowed Methods | GET, HEAD |
| Default TTL | 300 seconds |
| Maximum TTL | 86400 seconds |
| 404 Error Caching TTL | 60 seconds |
| Origin Authentication | OAC |
| Price Class | PriceClass_100 |
| Certificate | CloudFront default certificate |

This example uses the legacy inline cache settings for visibility into TTL behavior. Managed cache policies are generally preferable for new production distributions.

---

## 18. Configure the S3 Bucket Policy

The S3 bucket must authorize CloudFront to retrieve objects.

Create a distribution-specific bucket policy.

```bash
cat > configs/bucket-policy.json <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "AllowCloudFrontReadObjects",
            "Effect": "Allow",
            "Principal": {
                "Service": "cloudfront.amazonaws.com"
            },
            "Action": "s3:GetObject",
            "Resource": "arn:aws:s3:::${BUCKET_NAME}/*",
            "Condition": {
                "StringEquals": {
                    "AWS:SourceArn": "${DIST_ARN}"
                }
            }
        },
        {
            "Sid": "AllowCloudFrontListFor404Lab",
            "Effect": "Allow",
            "Principal": {
                "Service": "cloudfront.amazonaws.com"
            },
            "Action": "s3:ListBucket",
            "Resource": "arn:aws:s3:::${BUCKET_NAME}",
            "Condition": {
                "StringEquals": {
                    "AWS:SourceArn": "${DIST_ARN}"
                }
            }
        }
    ]
}
EOF
```

Apply the policy.

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

Verify the policy.

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text \
  | jq . \
  | tee evidence/bucket-policy.json
```

### Policy Explanation

| Policy Element | Purpose |
|---|---|
| cloudfront.amazonaws.com | Authorizes CloudFront service |
| s3:GetObject | Retrieves website objects |
| s3:ListBucket | Allows missing objects to return 404 |
| AWS:SourceArn | Restricts access to the lab distribution |
| Bucket ARN | Applies bucket-level permissions |
| Object ARN | Applies object-level permissions |

The bucket remains private.

No anonymous public-read bucket policy is required.

---

## 19. Wait for CloudFront Deployment

Check the distribution deployment status.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Domain:DomainName,Enabled:DistributionConfig.Enabled}' \
  --output table
```

A newly created distribution may initially display:

```text
InProgress
```

Wait for deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify the final deployment status.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.Status' \
  --output text
```

Expected output:

```text
Deployed
```

Save the distribution configuration.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

Display the application URL.

```bash
echo "https://${CF_DOMAIN}"
```

CloudFront deployment can take several minutes.

If the AWS CLI waiter times out, inspect the distribution status and run the waiter again.

---

## 20. Establish the Healthy Baseline

Before investigating the affected page, confirm that the distribution and existing application resources are operational.

### Test 1 — Homepage

```bash
curl -sS -D evidence/homepage-headers.txt \
  -o evidence/homepage-body.html \
  "https://${CF_DOMAIN}/"
```

```bash
cat evidence/homepage-headers.txt
```

Expected response:

```text
HTTP/2 200
content-type: text/html
```

### Test 2 — Explicit Index Object

```bash
curl -sSI "https://${CF_DOMAIN}/index.html" \
  | tee evidence/index-headers.txt
```

Expected response:

```text
HTTP/2 200
```

### Test 3 — About Page

```bash
curl -sSI "https://${CF_DOMAIN}/about.html" \
  | tee evidence/about-headers.txt
```

Expected response:

```text
HTTP/2 200
```

### Test 4 — Direct S3 Access

```bash
curl -sSI "https://${ORIGIN_DOMAIN}/index.html" \
  | tee evidence/direct-s3-headers.txt
```

Expected response:

```text
HTTP/1.1 403 Forbidden
```

### Baseline Validation

| Test | Expected Result |
|---|---|
| CloudFront homepage | 200 OK |
| CloudFront index.html | 200 OK |
| CloudFront about.html | 200 OK |
| Direct anonymous S3 access | 403 Forbidden |
| Distribution status | Deployed |
| S3 Block Public Access | Enabled |
| OAC signing | Enabled |

The baseline confirms that CloudFront can retrieve existing objects from the private origin.

The products page has intentionally been excluded from the deployment.

---

## 21. Fault Injection — Incomplete Application Deployment

The controlled fault was introduced during the initial file upload.

The application contains three HTML files, but the deployment process uploaded only two files.

### Local Application Files

```bash
ls -1 website/
```

Expected output:

```text
about.html
index.html
products.html
```

### Deployed Application Files

```bash
aws s3api list-objects-v2 \
  --bucket "$BUCKET_NAME" \
  --query 'Contents[].Key' \
  --output json
```

Expected output:

```json
[
    "about.html",
    "index.html"
]
```

### Fault Description

| Resource | Local | S3 |
|---|---|---|
| index.html | Present | Present |
| about.html | Present | Present |
| products.html | Present | Missing |

The application homepage contains a link pointing to `/products.html`.

However, the deployment process failed to upload the corresponding object.

### Production Equivalents

This failure can occur when:

- A CI/CD pipeline excludes a required file.
- A build artifact is incomplete.
- An incorrect deployment directory is selected.
- A developer renames a file.
- An object is accidentally deleted.
- An S3 synchronization command uses an incorrect exclusion rule.
- A frontend application references an outdated asset.

---

## 22. Reproduce the CloudFront 404 Error

Record the incident start time.

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-start.txt
```

Request the missing products page.

```bash
curl -sS \
  -D evidence/404-headers.txt \
  -o evidence/404-body.xml \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/products.html"
```

Expected output:

```text
HTTP Status: 404
```

Inspect the response headers.

```bash
cat evidence/404-headers.txt
```

Example response:

```text
HTTP/2 404
content-type: application/xml
server: AmazonS3
x-cache: Error from cloudfront
via: 1.1 example.cloudfront.net (CloudFront)
x-amz-cf-pop: JFK50-P1
x-amz-cf-id: EXAMPLE_REQUEST_ID
```

Inspect the response body.

```bash
cat evidence/404-body.xml
```

Example response:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Error>
    <Code>NoSuchKey</Code>
    <Message>The specified key does not exist.</Message>
    <Key>products.html</Key>
</Error>
```

The exact headers, edge location, request identifiers, and XML fields may vary.

### Test All Application Endpoints

```bash
for path in / /index.html /about.html /products.html
do
  curl -sS -o /dev/null \
    -w "${path} -> HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}${path}"
done | tee evidence/affected-endpoints.txt
```

Expected output:

```text
/ -> HTTP 200
/index.html -> HTTP 200
/about.html -> HTTP 200
/products.html -> HTTP 404
```

The incident is isolated to a specific application resource.

---

## 23. Investigate CloudFront Response Headers and Configuration

### Investigation 1 — Inspect HTTP Response Headers

```bash
grep -Ei \
  'HTTP/|server:|x-cache:|age:|via:|x-amz-cf-pop:|x-amz-cf-id:' \
  evidence/404-headers.txt
```

### Header Interpretation

| Header | Purpose |
|---|---|
| HTTP Status | Identifies the response status |
| Server | Provides information about the responding server |
| X-Cache | Indicates CloudFront cache or error handling |
| Age | Indicates the age of a cached response when present |
| Via | Identifies intermediate proxy infrastructure |
| X-Amz-Cf-Pop | Identifies the CloudFront edge location |
| X-Amz-Cf-Id | Provides a request identifier for investigation |

An `X-Cache: Error from cloudfront` header alone does not establish the root cause.

The origin response body and configuration must also be investigated.

### Investigation 2 — Verify Distribution Status

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Enabled:DistributionConfig.Enabled,Domain:DomainName}' \
  --output table
```

Expected findings:

```text
Status: Deployed
Enabled: True
```

### Investigation 3 — Verify Origin Domain

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[].{OriginId:Id,Domain:DomainName,Path:OriginPath,OAC:OriginAccessControlId}' \
  --output table
```

Verify that:

- The origin domain belongs to the correct S3 bucket.
- The OAC ID matches the created OAC.
- The origin path is empty.
- The origin ID matches the default cache behavior.

### Investigation 4 — Inspect the Origin Path

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].OriginPath' \
  --output json
```

Expected output:

```json
""
```

An incorrect origin path can cause CloudFront to request an unexpected S3 object.

| Origin Path | Viewer Request | Requested S3 Key |
|---|---|---|
| Empty | /products.html | products.html |
| /website | /products.html | website/products.html |
| /production | /products.html | production/products.html |
| /assets | /products.html | assets/products.html |

### Investigation 5 — Verify the Default Root Object

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultRootObject' \
  --output text
```

Expected output:

```text
index.html
```

The default root object handles requests to the distribution root.

It does not automatically create or resolve missing application pages.

### Investigation 6 — Inspect Cache Behavior

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultCacheBehavior' \
  --output json \
  | tee evidence/cache-behavior.json
```

Verify that the correct origin is selected.

```bash
jq '.TargetOriginId' evidence/cache-behavior.json
```

Expected output:

```json
"s3-origin-404"
```

### Investigation 7 — Inspect Error Caching

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.CustomErrorResponses' \
  --output json \
  | tee evidence/error-caching.json
```

Expected output:

```json
{
    "Quantity": 1,
    "Items": [
        {
            "ErrorCode": 404,
            "ErrorCachingMinTTL": 60
        }
    ]
}
```

The configuration confirms that CloudFront can temporarily cache the affected 404 response.

---

## 24. Investigate Amazon S3 Objects

### Investigation 1 — List All Origin Objects

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive \
  | tee evidence/s3-object-list.txt
```

Expected objects:

```text
about.html
index.html
```

The requested object is absent.

### Investigation 2 — Verify an Existing Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  | tee evidence/index-object-metadata.json
```

Example output:

```json
{
    "ContentLength": 300,
    "ContentType": "text/html",
    "ServerSideEncryption": "AES256"
}
```

### Investigation 3 — Verify the Missing Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key products.html \
  2>&1 | tee evidence/missing-object.txt
```

Expected output for a lab identity with `s3:ListBucket`:

```text
An error occurred (404) when calling the HeadObject operation: Not Found
```

This provides evidence that the requested object is missing from the S3 origin.

### Investigation 4 — Search for Case-Sensitive Mismatches

```bash
aws s3api list-objects-v2 \
  --bucket "$BUCKET_NAME" \
  --query 'Contents[].Key' \
  --output json \
  | jq -r '.[]' \
  | grep -i 'products.html'
```

Expected result:

```text
No matching object
```

The command produces no matching output if the object is absent.

Possible filename mismatches include:

```text
Products.html
PRODUCTS.HTML
products.HTML
Product.html
```

### Investigation 5 — Compare Local and Remote Files

Create a sorted list of local files.

```bash
find website/ -type f -printf '%P\n' \
  | sort > evidence/local-files.txt
```

Create a sorted list of remote objects.

```bash
aws s3api list-objects-v2 \
  --bucket "$BUCKET_NAME" \
  --query 'Contents[].Key' \
  --output json \
  | jq -r '.[]' \
  | sort > evidence/remote-files.txt
```

Compare both lists.

```bash
comm -23 \
  evidence/local-files.txt \
  evidence/remote-files.txt \
  | tee evidence/missing-deployment-files.txt
```

Expected output:

```text
products.html
```

### Investigation 6 — Perform an S3 Synchronization Dry Run

```bash
aws s3 sync website/ \
  "s3://${BUCKET_NAME}/" \
  --dryrun \
  | tee evidence/deployment-dry-run.txt
```

Expected output includes:

```text
(dryrun) upload: website/products.html to s3://example-bucket/products.html
```

The dry run identifies the missing deployment artifact without modifying the S3 bucket.

---

## 25. Root Cause Analysis

### Investigation Summary

| Investigation | Expected Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| CloudFront enabled | True | Healthy |
| Homepage | HTTP 200 | Healthy |
| About page | HTTP 200 | Healthy |
| Products page | HTTP 404 | Failed |
| S3 bucket | Accessible through AWS CLI | Healthy |
| OAC configuration | Correct | Healthy |
| Bucket policy | Distribution authorized | Healthy |
| Origin domain | Correct | Healthy |
| Origin path | Empty | Healthy |
| Default root object | index.html | Healthy |
| Local products.html | Present | Healthy |
| S3 products.html | Missing | Root cause |
| Error caching | 60 seconds | Contributing factor |

### Primary Root Cause

The application deployment process failed to upload `products.html` to the private S3 origin.

CloudFront attempted to retrieve the object from the correct origin location.

Amazon S3 could not locate the requested key and returned `NoSuchKey`.

CloudFront forwarded the HTTP 404 response to the customer.

### Contributing Factors

- Incomplete deployment validation.
- Missing post-deployment endpoint testing.
- Missing artifact comparison.
- Broken application navigation.
- Temporary caching of the HTTP error response.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did customers receive HTTP 404? | CloudFront could not retrieve the requested page. |
| Why could CloudFront not retrieve the page? | S3 returned NoSuchKey. |
| Why did S3 return NoSuchKey? | products.html was missing from the bucket. |
| Why was products.html missing? | The deployment process uploaded only two HTML files. |
| Why was the incomplete deployment accepted? | The deployment workflow lacked artifact validation and endpoint testing. |

### Root Cause Statement

An incomplete frontend deployment omitted the required `products.html` object from the S3 origin. CloudFront returned HTTP 404 for the affected resource and temporarily cached the error response.

---

## 26. Remediation — Restore the Missing Object

### Step 1 — Verify the Local Application File

```bash
ls -lh website/products.html
```

Inspect the file content.

```bash
cat website/products.html
```

### Step 2 — Refresh the Failed Request

If the investigation took longer than the configured error TTL, request the missing page again before uploading it.

```bash
curl -sS -o /dev/null \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/products.html"
```

Expected output:

```text
HTTP Status: 404
```

### Step 3 — Upload the Missing Object

```bash
aws s3 cp website/products.html \
  "s3://${BUCKET_NAME}/products.html" \
  --content-type "text/html" \
  --cache-control "max-age=300"
```

### Step 4 — Verify Object Availability

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key products.html \
  | tee evidence/restored-object-metadata.json
```

Expected metadata includes:

```json
{
    "ContentType": "text/html",
    "CacheControl": "max-age=300"
}
```

Verify the complete bucket contents.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  | tee evidence/restored-s3-objects.txt
```

Expected objects:

```text
about.html
index.html
products.html
```

### Step 5 — Investigate Cached Error Behavior

Immediately request the restored page.

```bash
curl -sSI "https://${CF_DOMAIN}/products.html" \
  | tee evidence/before-invalidation.txt
```

Possible response:

```text
HTTP/2 404
x-cache: Error from cloudfront
age: 15
```

The object now exists in S3, but CloudFront may still serve a cached error.

An immediate HTTP 200 is also valid if the cached error has expired or the request reaches a different cache location.

### Step 6 — Create a Targeted CloudFront Invalidation

Invalidate only the affected object.

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/products.html" \
  > configs/invalidation.json
```

Extract the invalidation ID.

```bash
export INVALIDATION_ID=$(jq -r \
  '.Invalidation.Id' configs/invalidation.json)
```

Verify the ID.

```bash
echo "$INVALIDATION_ID"
```

Save the lab state.

```bash
save_lab_state
```

### Step 7 — Wait for Invalidation Completion

```bash
aws cloudfront wait invalidation-completed \
  --distribution-id "$DIST_ID" \
  --id "$INVALIDATION_ID"
```

Verify the invalidation status.

```bash
aws cloudfront get-invalidation \
  --distribution-id "$DIST_ID" \
  --id "$INVALIDATION_ID" \
  --query 'Invalidation.{Status:Status,Paths:InvalidationBatch.Paths.Items}' \
  --output json \
  | tee evidence/invalidation-status.json
```

Expected output:

```json
{
    "Status": "Completed",
    "Paths": [
        "/products.html"
    ]
}
```

### Why Use Targeted Invalidation?

A targeted invalidation:

- Removes the affected cached response.
- Preserves unrelated cached application content.
- Reduces unnecessary origin requests.
- Limits application-wide cache disruption.
- Makes the remediation easier to validate.

---

## 27. Recovery Verification and CloudWatch Monitoring

### Verification 1 — Test the Restored Endpoint

```bash
curl -sS \
  -D evidence/recovery-headers.txt \
  -o evidence/recovery-body.html \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/products.html"
```

Expected output:

```text
HTTP Status: 200
```

Inspect the response.

```bash
cat evidence/recovery-body.html
```

Expected content includes:

```html
<h1>Products Page</h1>
<p>Products page restored successfully.</p>
```

### Verification 2 — Compare the Delivered Content

```bash
diff -u \
  website/products.html \
  evidence/recovery-body.html
```

No output indicates that the downloaded content matches the local application file.

### Verification 3 — Test All Application Endpoints

```bash
for path in / /index.html /about.html /products.html
do
  curl -sS -o /dev/null \
    -w "${path} -> HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}${path}"
done | tee evidence/recovery-endpoints.txt
```

Expected output:

```text
/ -> HTTP 200
/index.html -> HTTP 200
/about.html -> HTTP 200
/products.html -> HTTP 200
```

### Verification 4 — Verify CloudFront Cache Behavior

```bash
for i in 1 2 3
do
  echo "Request $i"

  curl -sSI "https://${CF_DOMAIN}/products.html" \
    | grep -Ei 'HTTP/|x-cache:|age:|x-amz-cf-pop:'

  sleep 2
done | tee evidence/cache-recovery.txt
```

Possible output:

```text
Request 1
HTTP/2 200
x-cache: Miss from cloudfront

Request 2
HTTP/2 200
x-cache: Hit from cloudfront
age: 2

Request 3
HTTP/2 200
x-cache: Hit from cloudfront
age: 4
```

The exact cache results depend on previous requests and edge location selection.

### Verification 5 — Confirm Private Origin Security

```bash
curl -sSI "https://${ORIGIN_DOMAIN}/products.html" \
  | tee evidence/direct-s3-after-recovery.txt
```

Expected response:

```text
HTTP/1.1 403 Forbidden
```

The recovered object remains inaccessible through anonymous direct S3 requests.

### Verification 6 — Record Recovery Time

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-recovery.txt
```

Calculate the observed incident duration.

```bash
START=$(date -d "$(cat evidence/incident-start.txt)" +%s)

END=$(date -d "$(cat evidence/incident-recovery.txt)" +%s)

echo "Observed incident duration: $((END-START)) seconds" \
  | tee evidence/incident-duration.txt
```

### Verification 7 — Investigate CloudWatch Metrics

CloudFront publishes distribution metrics to CloudWatch in `us-east-1`.

Configure the monitoring window.

```bash
export START_TIME=$(date -u -d "30 minutes ago" \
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
  | tee evidence/cloudwatch-4xx-errors.json
```

Retrieve the total request count.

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
  | tee evidence/cloudwatch-requests.json
```

Retrieve the total error rate.

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/CloudFront \
  --metric-name TotalErrorRate \
  --dimensions \
    Name=DistributionId,Value="$DIST_ID" \
    Name=Region,Value=Global \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Average \
  --region us-east-1 \
  | tee evidence/cloudwatch-total-errors.json
```

CloudWatch metrics may take several minutes to appear.

An empty `Datapoints` array immediately after testing does not establish that no errors occurred.

### Recommended CloudFront Metrics

| Metric | Purpose |
|---|---|
| Requests | Total viewer requests |
| 4xxErrorRate | Percentage of client error responses |
| 5xxErrorRate | Percentage of server error responses |
| TotalErrorRate | Percentage of all error responses |
| BytesDownloaded | Data delivered to viewers |
| BytesUploaded | Data uploaded by viewers |
| 404ErrorRate | Specific 404 errors when additional metrics are enabled |
| CacheHitRate | Cache effectiveness when additional metrics are enabled |
| OriginLatency | Origin response latency when additional metrics are enabled |

Additional CloudFront metrics can incur CloudWatch charges.

### Before and After Comparison

| Component | Before Remediation | After Remediation |
|---|---|---|
| Homepage | 200 | 200 |
| About page | 200 | 200 |
| Products page | 404 | 200 |
| products.html in S3 | Missing | Present |
| OAC | Enabled | Enabled |
| S3 public access | Blocked | Blocked |
| Distribution | Deployed | Deployed |
| Affected cached error | Possible | Invalidated |
| Website navigation | Partially broken | Restored |

---

## 28. Cloud Security, Cost Management, Prevention, and Cleanup

### 28.1 Cloud Security Considerations

A missing application object should be investigated without weakening the origin's access controls.

Avoid the following actions:

- Disabling S3 Block Public Access.
- Granting anonymous `s3:GetObject` access.
- Applying unrestricted bucket policies.
- Removing OAC unnecessarily.
- Granting administrative permissions to deployment pipelines.
- Exposing application secrets in static files.
- Publishing sensitive troubleshooting evidence.

### Security Controls

| Security Control | Purpose |
|---|---|
| S3 Block Public Access | Prevent unintended public bucket access |
| Origin Access Control | Authenticate CloudFront origin requests |
| AWS:SourceArn | Restrict access to the intended distribution |
| HTTPS | Protect viewer traffic |
| SigV4 | Authenticate origin requests |
| Least privilege | Limit unnecessary permissions |
| Deployment validation | Reduce application failures |
| S3 Versioning | Support recovery from accidental deletion |
| CloudTrail S3 data events | Investigate object-level operations when enabled |

The `s3:ListBucket` permission used in this lab supports the 404 demonstration. Reassess this permission before using a similar policy in production.

### 28.2 Preventive Controls

#### Validate Required Application Files

```bash
for file in index.html about.html products.html
do
  if [[ ! -s "website/$file" ]]; then
    echo "Deployment failed: Missing or empty $file"
    exit 1
  fi

  echo "Validated: $file"
done
```

#### Preview Deployment Changes

```bash
aws s3 sync website/ \
  "s3://${BUCKET_NAME}/" \
  --dryrun
```

#### Deploy Application Content

```bash
aws s3 sync website/ \
  "s3://${BUCKET_NAME}/"
```

#### Validate Deployed Objects

```bash
for file in index.html about.html products.html
do
  if aws s3api head-object \
    --bucket "$BUCKET_NAME" \
    --key "$file" > /dev/null
  then
    echo "PASS: $file"
  else
    echo "FAIL: $file"
    exit 1
  fi
done
```

#### Perform Post-Deployment Smoke Testing

```bash
for path in / /about.html /products.html
do
  STATUS=$(curl -sS -o /dev/null \
    -w "%{http_code}" \
    "https://${CF_DOMAIN}${path}") || exit 1

  if [[ "$STATUS" != "200" ]]; then
    echo "FAILED: $path returned HTTP $STATUS"
    exit 1
  fi

  echo "PASSED: $path returned HTTP $STATUS"
done
```

These validations can be incorporated into GitHub Actions, Jenkins, AWS CodeBuild, or other CI/CD pipelines.

### 28.3 Cost Management

The lab uses a small number of static HTML files and HTTP requests.

| Resource | Potential Cost |
|---|---|
| S3 bucket | No separate bucket storage fee |
| S3 objects | Storage usage |
| S3 PUT requests | Request charges |
| S3 GET requests | Request charges |
| CloudFront distribution | Applicable CloudFront pricing model |
| CloudFront HTTPS requests | Request usage |
| CloudFront data transfer | Delivered data volume |
| Origin Access Control | No separate OAC fee |
| CloudFront invalidation | Based on applicable monthly allowance |
| Additional CloudWatch metrics | Optional charges |
| CloudFront access logging | Optional logging and storage charges |

Under standard pay-as-you-go invalidation pricing, the first 1,000 invalidation paths per month are free across the AWS account.

This lab uses one targeted invalidation path.

### Estimated Lab Cost

With a few small HTML files and limited requests, expected usage charges are typically only a few cents or less under standard usage-based pricing.

Actual charges depend on account allowances, pricing plans, request volume, and traffic.

Always verify the AWS Billing dashboard after completing the lab.

### 28.4 Cleanup — Verify Resource Identifiers

If necessary, restore the saved variables.

```bash
source lab.env
export AWS_PAGER=""
```

Verify the resources before deletion.

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm that the identifiers belong to this lab.

### 28.5 Retrieve the Current Distribution Configuration

CloudFront requires an ETag when updating or deleting distributions.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/current-distribution.json
```

Extract the current ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' configs/current-distribution.json)
```

Verify it.

```bash
echo "$DIST_ETAG"
```

### 28.6 Disable the CloudFront Distribution

Generate an updated distribution configuration.

```bash
jq '.DistributionConfig | .Enabled = false' \
  configs/current-distribution.json \
  > configs/disabled-distribution.json
```

Apply the configuration.

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/disabled-distribution.json \
  > configs/disable-output.json
```

Wait for the disabled configuration to deploy.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify that the distribution is disabled.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Enabled:DistributionConfig.Enabled,Status:Status}' \
  --output json
```

Expected output:

```json
{
    "Enabled": false,
    "Status": "Deployed"
}
```

### 28.7 Delete the CloudFront Distribution

Retrieve the latest ETag after the update.

```bash
export DIST_ETAG=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query ETag \
  --output text)
```

Delete the distribution.

```bash
aws cloudfront delete-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG"
```

Verify deletion.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID"
```

Expected response after deletion:

```text
NoSuchDistribution
```

If deletion has not fully propagated, wait and check again before removing the OAC.

### 28.8 Delete Origin Access Control

Retrieve the OAC ETag.

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

Delete the OAC.

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

Verify deletion.

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID"
```

Expected response:

```text
NoSuchOriginAccessControl
```

If AWS reports that the OAC is still in use, confirm that the distribution deletion has completed and retry.

### 28.9 Remove the S3 Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 28.10 Delete the S3 Objects

Review the bucket contents.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" --recursive
```

Delete only the three lab objects.

```bash
for file in index.html about.html products.html
do
  aws s3api delete-object \
    --bucket "$BUCKET_NAME" \
    --key "$file"
done
```

Verify that the bucket is empty.

```bash
aws s3api list-objects-v2 \
  --bucket "$BUCKET_NAME" \
  --query KeyCount \
  --output text
```

Expected output:

```text
0
```

### 28.11 Delete the S3 Bucket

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

Expected response:

```text
404 Not Found
```

The cleanup procedure assumes that S3 Versioning was not enabled during the lab.

### 28.12 Final Cleanup Checklist

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| Origin Access Control | Deleted |
| S3 bucket policy | Removed |
| S3 objects | Deleted |
| S3 bucket | Deleted |
| Local evidence | Retained privately |
| Generated configuration | Excluded from Git |
| AWS credentials | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What causes a CloudFront 404 error?

A CloudFront 404 error occurs when the requested resource cannot be found. Common causes include missing S3 objects, incorrect object keys, incorrect origin paths, incomplete deployments, and cached error responses.

### Question 2 — How would you troubleshoot a CloudFront 404 error?

I would reproduce the request using curl, inspect the HTTP response headers and body, verify the distribution configuration, identify the origin, check the exact S3 object key, investigate origin paths, and determine whether CloudFront is caching an earlier error.

After correcting the origin issue, I would invalidate the affected path if necessary and verify recovery.

### Question 3 — Why can a missing S3 object return 403 instead of 404?

S3 evaluates the requester's `s3:ListBucket` permission.

When the requester lacks that permission, S3 can return HTTP 403 for a missing object to prevent unauthorized disclosure of object existence.

### Question 4 — What is the difference between CloudFront 403 and 404?

HTTP 403 generally indicates an authorization problem.

HTTP 404 generally indicates that the requested resource cannot be found.

With private S3 origins, both permissions and object availability must be investigated because missing objects can also produce HTTP 403.

### Question 5 — Are Amazon S3 object keys case-sensitive?

Yes.

The following object keys are different:

```text
products.html
Products.html
PRODUCTS.html
```

A filename capitalization mismatch can cause a CloudFront 404 error.

### Question 6 — Why does CloudFront still return 404 after uploading the missing object?

CloudFront may have cached the original HTTP 404 response.

The cached error remains available until its expiration or until the affected path is invalidated.

### Question 7 — How do you invalidate a specific CloudFront object?

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/products.html"
```

A targeted invalidation removes the affected cached content while preserving unrelated cached resources.

### Question 8 — What is CloudFront Origin Path?

Origin Path is a directory prefix that CloudFront appends to the origin domain when retrieving content.

For example, if the origin path is `/website`, a viewer request for `/products.html` retrieves the S3 key `website/products.html`.

An incorrect origin path can cause HTTP 404 responses.

### Question 9 — What is the default root object?

The default root object specifies the resource CloudFront returns when a viewer requests the distribution root.

For example:

```text
https://example.cloudfront.net/
```

CloudFront can retrieve:

```text
index.html
```

The default root object does not automatically resolve every directory or missing application route.

### Question 10 — How do you verify whether an S3 object exists?

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key products.html
```

A successful response returns object metadata.

A missing object normally returns HTTP 404 when the investigating identity has the required bucket-listing permission.

### Question 11 — What does X-Cache: Error from cloudfront mean?

It indicates that CloudFront is returning an error response.

Additional investigation is required to determine whether the error originated from CloudFront, the configured origin, or an earlier cached response.

### Question 12 — Which CloudWatch metrics would you investigate?

I would investigate:

- `Requests`
- `4xxErrorRate`
- `5xxErrorRate`
- `TotalErrorRate`
- `404ErrorRate` when enabled
- `CacheHitRate` when enabled
- `OriginLatency` when enabled

I would also inspect CloudFront access logs if logging was configured.

### Question 13 — Would you make the S3 bucket public to resolve a 404 error?

No.

I would investigate the object key, origin configuration, bucket permissions, and deployment artifacts while maintaining private origin access through OAC.

Making the bucket public introduces unnecessary security exposure.

### Question 14 — How can CI/CD pipelines prevent this incident?

A deployment pipeline can:

- Validate required application files.
- Compare local build artifacts with deployed objects.
- Run deployment dry runs.
- Verify uploaded S3 objects.
- Perform application endpoint smoke tests.
- Stop or roll back failed deployments.
- Invalidate updated CloudFront paths when necessary.

### Question 15 — How would you recover an accidentally deleted S3 object?

If S3 Versioning is enabled, I would investigate previous object versions and restore the appropriate version.

Otherwise, I would redeploy the object from a trusted application artifact or backup.

After restoring the object, I would verify CloudFront delivery and invalidate any affected cached errors.

### Question 16 — How would you explain this incident during a Cloud Engineering interview?

A frontend deployment omitted a required HTML object from a private S3 origin behind CloudFront. The homepage and other resources remained operational, but the products page returned HTTP 404.

I investigated the HTTP response, verified the CloudFront distribution and OAC configuration, checked the origin path, and compared the local deployment artifacts with the S3 object inventory.

The investigation identified the missing object. I restored it, invalidated the affected CloudFront path, verified HTTP 200 responses, and confirmed that direct anonymous S3 access remained blocked.

I also recommended automated deployment validation and post-deployment smoke testing to prevent recurrence.

---

## 30. Repository Structure, Lessons Learned, and Final Outcome

### Repository Structure

```text
aws-cloudfront-troubleshooting-labs/
│
├── README.md
│
├── 01-cloudfront-403-access-denied/
│   └── README.md
│
└── 02-cloudfront-404-not-found/
    ├── README.md
    ├── .gitignore
    │
    ├── website/
    │   ├── index.html
    │   ├── about.html
    │   └── products.html
    │
    ├── configs/                         # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   ├── invalidation.json
    │   └── disabled-distribution.json
    │
    ├── evidence/                        # Local only
    │   ├── homepage-headers.txt
    │   ├── 404-headers.txt
    │   ├── 404-body.xml
    │   ├── affected-endpoints.txt
    │   ├── s3-object-list.txt
    │   ├── missing-object.txt
    │   ├── missing-deployment-files.txt
    │   ├── error-caching.json
    │   ├── invalidation-status.json
    │   ├── recovery-headers.txt
    │   ├── recovery-endpoints.txt
    │   └── cloudwatch-4xx-errors.json
    │
    └── lab.env                         # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Customer Reports HTTP 404] --> B[Reproduce Request]
    B --> C[Inspect HTTP Headers and Body]
    C --> D[Verify CloudFront Distribution]
    D --> E[Inspect Origin and Cache Behavior]
    E --> F[Check Exact S3 Object Key]
    F --> G{Object Exists?}
    G -->|No| H[Investigate Deployment Artifacts]
    H --> I[Restore Missing Object]
    G -->|Yes| J[Investigate Path and Cached Errors]
    I --> K[Invalidate Affected Path]
    J --> K
    K --> L[Verify HTTP 200]
    L --> M[Verify Private Origin Security]
    M --> N[Implement Preventive Controls]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN and origin troubleshooting |
| Cloud Security | Private S3 origin protection |
| Amazon CloudFront | Distribution configuration |
| Amazon CloudFront | Origin Access Control |
| Amazon CloudFront | Error caching and invalidation |
| Amazon S3 | Object key investigation |
| AWS IAM | Resource-based bucket policies |
| Linux | curl, grep, jq, find, comm, diff |
| Bash | Variables, loops, functions, automation |
| AWS CLI | Infrastructure provisioning and investigation |
| Monitoring | CloudWatch metric analysis |
| DevOps | Deployment artifact validation |
| Incident Response | Root cause analysis |
| FinOps | Resource cleanup and cost awareness |

### Lessons Learned

- CloudFront can remain healthy while individual application resources fail.
- A missing S3 object can generate HTTP 403 or HTTP 404 depending on permissions.
- S3 object keys are case-sensitive.
- Incorrect origin paths can cause resource lookup failures.
- CloudFront can cache HTTP error responses.
- Restoring an origin object may require cache invalidation for immediate recovery.
- Targeted invalidations minimize unnecessary cache disruption.
- Application deployments should validate all required artifacts.
- Private S3 buckets should remain private during troubleshooting.
- Post-deployment smoke tests can identify broken application endpoints before customers report them.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-002 |
| Original Symptom | HTTP 404 Not Found |
| Affected Endpoint | /products.html |
| Root Cause | Missing S3 object |
| Contributing Factor | Cached HTTP error |
| Primary Remediation | Upload products.html |
| Secondary Remediation | Targeted cache invalidation |
| Expected HTTP Response | 200 OK |
| Origin Security | Preserved |
| Preventive Action | Automated deployment validation |
| Cleanup | Remove all lab infrastructure |

### Final Outcome

The lab demonstrates how an incomplete application deployment can cause a customer-facing CloudFront 404 error even when the distribution, origin authentication, and S3 bucket configuration are operating correctly.

Successful completion requires restoring the missing application object, verifying CloudFront content delivery, confirming that the S3 origin remains private, and removing all temporary AWS resources.

The troubleshooting methodology applies to production static websites, frontend deployments, CDN-delivered application assets, and private S3-backed content delivery architectures.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront HTTP 404 Not Found](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-404-not-found.html)
- [Restrict Access to an Amazon S3 Origin](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Amazon S3 GetObject API](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html)
- [Amazon S3 Object Key Naming Guidelines](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-keys.html)
- [CloudFront Default Root Object](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DefaultRootObject.html)
- [CloudFront Error Caching](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/custom-error-pages-expiration.html)
- [CloudFront Cache Invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html)
- [CloudFront Invalidation Pricing](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html)
- [Monitoring CloudFront with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)
- [AWS CLI CloudFront Reference](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 02 — Amazon CloudFront 404 Not Found**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting