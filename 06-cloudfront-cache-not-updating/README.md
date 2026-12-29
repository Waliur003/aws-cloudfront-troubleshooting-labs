# Lab 06 — Amazon CloudFront Cache Not Updating

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront caching issue in which customers continue receiving outdated website content even after the origin has been updated.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, APIs, images, JavaScript files, CSS files, application assets, and other content through globally distributed edge locations.

Organizations commonly use CloudFront with Amazon S3 to improve application performance, reduce origin requests, improve availability, and deliver content closer to customers.

CloudFront stores copies of origin responses in its caching infrastructure.

When a customer requests an object, CloudFront can return the cached response without contacting the origin again.

However, when application content changes at the origin, CloudFront does not necessarily retrieve the new version immediately.

Common causes of CloudFront cache update problems include:

- Cached objects that have not expired.
- Long cache time-to-live settings.
- Incorrect `Cache-Control` headers.
- Incorrect cache policies.
- Missing CloudFront invalidations.
- Incomplete application deployment procedures.
- Browser caching.
- Incorrect cache keys.
- Query strings excluded from cache keys.
- Incorrect origin configuration.
- Incorrect origin paths.
- Cached HTTP error responses.
- Different cache states across edge locations.
- Unversioned application assets.

This lab uses a private Amazon S3 bucket, Amazon CloudFront, Origin Access Control (OAC), an AWS-managed cache policy, AWS CLI, Bash, and Linux troubleshooting utilities.

A controlled content delivery failure is introduced by updating an existing S3 HTML object without invalidating its cached CloudFront response.

CloudFront initially retrieves Website Version 1 and caches it.

The application is then updated to Website Version 2 using the same S3 object key.

Although Amazon S3 contains the updated file, CloudFront can continue serving the cached Version 1 until its cache entry expires or is invalidated.

The investigation follows a production-style troubleshooting workflow to identify stale cached content, compare S3 and CloudFront responses, inspect caching headers and cache policies, perform targeted invalidation, and verify application recovery.

The lab also demonstrates versioned filenames as an alternative method for deploying updated application assets.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-006 |
| Incident Title | CloudFront Cache Not Updating |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch |
| Category | Content Delivery |
| Subcategory | CDN Cache Consistency |
| Severity | SEV-3 — Stale Application Content |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | Origin Access Control |
| Cache Policy | CachingOptimized |
| Cache Policy ID | 658327ea-f89d-4fab-a63d-7e88639e58f6 |
| Origin Cache-Control | public,max-age=0,s-maxage=1800 |
| Cache TTL | 1,800 seconds |
| Affected Resource | /index.html |
| Original Content | Website Version 1 |
| Updated Content | Website Version 2 |
| HTTP Status During Incident | 200 OK |
| Root Cause | Existing cached object has not expired |
| Primary Remediation | Targeted CloudFront invalidation |
| Alternative Remediation | Versioned filenames |
| Expected Recovery | Website Version 2 |
| Incident Type | Controlled fault injection |
| Cleanup | Delete CloudFront, OAC, and S3 resources |

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Create a private Amazon S3 origin.
- Configure CloudFront Origin Access Control.
- Create a CloudFront distribution using AWS CLI.
- Configure a distribution-specific S3 bucket policy.
- Understand CloudFront cache behavior.
- Understand cache hits and cache misses.
- Understand cache time-to-live.
- Understand minimum, default, and maximum TTL.
- Configure AWS-managed cache policies.
- Understand `Cache-Control` response headers.
- Differentiate `max-age` and `s-maxage`.
- Understand the HTTP `Age` header.
- Inspect `X-Cache` response headers.
- Establish a healthy application baseline.
- Populate CloudFront's cache.
- Update an S3 object without invalidating the cache.
- Reproduce stale content delivery.
- Compare current S3 content with cached CloudFront content.
- Investigate S3 object metadata.
- Inspect CloudFront origin configuration.
- Troubleshoot cache policy misconfigurations.
- Understand CloudFront cache keys.
- Understand query string caching.
- Create targeted CloudFront invalidations.
- Verify invalidation completion.
- Verify updated website delivery.
- Understand versioned application filenames.
- Investigate CloudWatch metrics.
- Apply cloud security best practices.
- Perform Five Whys root cause analysis.
- Manage CloudFront invalidation costs.
- Safely remove temporary AWS resources.

---

## 03. Production Incident Scenario

A company hosts its frontend website in a private Amazon S3 bucket.

Amazon CloudFront distributes the website to customers.

The application includes a homepage:

```text
index.html
```

CloudFront is configured to cache the page for approximately 30 minutes.

Initially, customers receive Website Version 1.

A developer deploys an updated homepage to the S3 bucket.

The deployment completes successfully.

The S3 object now contains Website Version 2.

However, customers report that the website still displays Version 1.

### Reported Symptoms

| Request | Expected Response |
|---|---|
| S3 object before deployment | Version 1 |
| CloudFront before deployment | Version 1 |
| S3 object after deployment | Version 2 |
| CloudFront after deployment | Version 1 |
| HTTP status | 200 OK |
| CloudFront cache status | Often Hit from cloudfront |
| CloudFront after invalidation | Version 2 |

### Customer Impact

- Customers see outdated website content.
- Newly deployed features may not appear.
- Updated pricing or product information may not be visible.
- Application behavior may differ from the latest deployment.
- Frontend and backend versions may become inconsistent.
- Customers may report that the deployment was unsuccessful.
- Incident monitoring based only on HTTP errors may not detect the issue.

### Engineering Responsibility

The Cloud Engineering team must determine whether the issue originates from:

- Amazon S3 object availability.
- Incomplete deployment.
- Incorrect S3 object keys.
- CloudFront cache policy.
- Cache-Control response headers.
- CloudFront origin configuration.
- Incorrect cache behavior.
- Browser caching.
- Edge cache expiration.
- Missing invalidation.
- Application asset versioning.

The investigation must preserve the private S3 origin and avoid unnecessarily invalidating unrelated cached resources.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[Amazon CloudFront]
    B --> C{Cache Hit?}
    C -->|Yes| D[Return Cached Version 1]
    C -->|No| E[Origin Access Control]
    E -->|SigV4 Signed Request| F[Private S3 Bucket]
    F --> G[index.html - Version 1]
    G --> H[HTTP 200 OK]
    H --> B
    B --> A
    D --> A
```

### Healthy Request Workflow

1. A customer requests `/index.html`.
2. CloudFront receives the HTTPS request.
3. CloudFront checks whether the object is cached.
4. If the object is not cached, CloudFront contacts the S3 origin.
5. OAC signs the origin request using SigV4.
6. S3 evaluates the bucket policy.
7. S3 returns Website Version 1.
8. CloudFront calculates the cache expiration from the applicable caching configuration.
9. CloudFront caches Version 1.
10. Subsequent requests can receive Version 1 directly from CloudFront.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| S3 origin | Private |
| S3 Block Public Access | Enabled |
| OAC | Attached |
| OAC signing | always |
| Cache policy | CachingOptimized |
| Origin Cache-Control | public,max-age=0,s-maxage=1800 |
| S3 object | Version 1 |
| CloudFront response | Version 1 |
| HTTP status | 200 |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Developer] -->|Upload Version 2| B[Private S3 Bucket]
    B --> C[index.html - Version 2]
    D[Website User] -->|GET /index.html| E[Amazon CloudFront]
    E --> F{Cached Object Fresh?}
    F -->|Yes| G[Cached Version 1]
    G --> H[HTTP 200 - Old Content]
    H --> D
    C -.->|Not fetched until expiration or invalidation| E
```

The S3 deployment succeeds.

The current origin object contains Version 2.

However, CloudFront can continue serving Version 1 because the previously cached copy has not expired.

### Fault Comparison

| Component | Healthy | During Incident |
|---|---|---|
| CloudFront distribution | Deployed | Deployed |
| S3 bucket | Private | Private |
| OAC | Enabled | Enabled |
| S3 object | Version 1 | Version 2 |
| CloudFront cached object | Version 1 | Version 1 |
| HTTP response | 200 | 200 |
| Application content | Current | Outdated |
| Invalidation | Not required | Missing |

### Important

This incident does not necessarily produce an HTTP error.

CloudFront can return HTTP 200 while delivering outdated content.

Application version validation is therefore important in addition to HTTP status monitoring.

---

## 06. Understanding CloudFront Caching

Amazon CloudFront caches content at distributed caching locations.

When a viewer requests an object, CloudFront attempts to satisfy the request using an available cached response.

### Cache Hit

CloudFront already has a usable cached response.

The object can be returned without retrieving a fresh copy from S3.

### Cache Miss

CloudFront does not have a usable cached response.

CloudFront contacts the configured origin to retrieve the object.

### Cache Expiration

A cached response is considered expired when its applicable freshness lifetime has elapsed.

CloudFront can then contact the origin again when needed.

### Cache Invalidation

An invalidation removes specified objects from CloudFront caching locations before their normal expiration.

### Important Cache Terms

| Term | Meaning |
|---|---|
| Cache Hit | Cached response is available |
| Cache Miss | Origin retrieval is required |
| TTL | Time-to-live |
| Cache Key | Values identifying a cached response |
| Cache-Control | HTTP caching directives |
| Age | Age of cached response |
| Invalidation | Removal of specified cached objects |
| Origin | Backend source of the content |
| Cache Policy | CloudFront caching configuration |

---

## 07. Understanding CloudFront Cache Headers

HTTP response headers help engineers investigate caching behavior.

### X-Cache

Common CloudFront responses include:

```text
Miss from cloudfront
Hit from cloudfront
RefreshHit from cloudfront
```

### Miss from cloudfront

A CloudFront caching location did not have a usable cached response and retrieved or revalidated content through its caching/origin path.

### Hit from cloudfront

CloudFront served a cached response.

### RefreshHit from cloudfront

CloudFront refreshed or revalidated a previously cached response.

### Age Header

Example:

```http
Age: 120
```

The response is approximately 120 seconds old according to HTTP cache age calculations.

### Important Response Headers

| Header | Purpose |
|---|---|
| Cache-Control | Defines caching instructions |
| X-Cache | Indicates CloudFront cache handling |
| Age | Indicates cached response age |
| ETag | Identifies an object representation |
| Last-Modified | Indicates resource modification time |
| X-Amz-Cf-Pop | Identifies CloudFront edge location |
| X-Amz-Cf-Id | CloudFront request identifier |

### Example Cache Hit

```http
HTTP/2 200
cache-control: public,max-age=0,s-maxage=1800
x-cache: Hit from cloudfront
age: 45
```

The exact headers depend on the request and CloudFront cache state.

---

## 08. Understanding CloudFront TTL and Cache-Control

TTL determines how long a cached object can remain fresh.

CloudFront cache policies define minimum, default, and maximum TTL values.

### Minimum TTL

The minimum duration CloudFront can cache a response.

A nonzero minimum TTL can cause CloudFront to cache a response even when the origin sends certain directives requesting no caching.

### Default TTL

Used when the origin does not provide applicable caching freshness instructions.

### Maximum TTL

The upper limit applied to the origin-provided freshness lifetime.

### AWS-Managed CachingOptimized Policy

| Setting | Value |
|---|---:|
| Minimum TTL | 1 second |
| Default TTL | 86,400 seconds |
| Maximum TTL | 31,536,000 seconds |
| Query strings in cache key | None |
| Cookies in cache key | None |
| Compression support | Enabled |

### Lab Cache-Control Header

```http
Cache-Control: public,max-age=0,s-maxage=1800
```

### Directive Explanation

| Directive | Meaning |
|---|---|
| public | Response can be stored by shared caches |
| max-age=0 | Browser freshness lifetime is zero |
| s-maxage=1800 | Shared-cache freshness lifetime is 1,800 seconds |

CloudFront can use `s-maxage=1800` because the value falls within the cache policy's minimum and maximum TTL limits.

### Important

Changing the S3 object's Cache-Control metadata does not immediately update objects already cached by CloudFront.

Existing cached entries retain the applicable expiration calculated when they were stored unless evicted or invalidated.

---

## 09. Understanding Cache Invalidation and Versioned Files

CloudFront supports two common approaches for delivering updated content.

### Method 1 — Cache Invalidation

Remove the affected cached object.

Example:

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/index.html"
```

### Method 2 — Versioned Filenames

Deploy updated content using a new object name.

Example:

```text
app-v1.js
app-v2.js
app-v3.js
```

Or content-hashed filenames:

```text
app.a1b2c3.js
app.d4e5f6.js
```

### Comparison

| Feature | Invalidation | Versioned Filenames |
|---|---|---|
| Existing URL | Preserved | Changes |
| Cached object | Invalidated | New cache entry |
| Invalidation required | Yes | Usually no |
| Deployment complexity | Lower | Requires reference updates |
| Rollback | Redeploy or invalidate | Switch version references |
| Best use | Updated HTML pages | JavaScript, CSS, images |

### Browser Cache vs. CloudFront Cache

CloudFront invalidation clears the selected CloudFront cached content.

It does not directly clear cached copies stored in browsers or corporate proxies.

This is why versioned filenames are valuable for frequently updated application assets.

### Important Difference

S3 Versioning is not the same as CloudFront filename versioning.

Enabling S3 Versioning alone does not automatically change the CloudFront cache key.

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
| S3 | HeadObject |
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
| CloudFront | GetCachePolicy |
| CloudFront | CreateInvalidation |
| CloudFront | GetInvalidation |
| CloudWatch | GetMetricStatistics |

### Safety Requirements

- Use a dedicated AWS sandbox.
- Create a unique S3 bucket.
- Keep S3 Block Public Access enabled.
- Use Origin Access Control.
- Use non-sensitive sample HTML content.
- Do not modify production CloudFront distributions.
- Never expose AWS credentials.
- Avoid unnecessary wildcard invalidations.
- Verify affected paths before invalidation.
- Delete all temporary resources after completing the lab.

---

## 11. Prepare WSL2 Ubuntu

Update the package index.

```bash
sudo apt update
```

Install required utilities.

```bash
sudo apt install -y \
  curl \
  jq \
  python3 \
  git
```

Verify the tools.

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

Configure the Region.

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

Create the lab directory.

```bash
mkdir -p 06-cloudfront-cache-not-updating
cd 06-cloudfront-cache-not-updating
```

Create working directories.

```bash
mkdir -p site configs evidence
```

Configure variables.

```bash
export INCIDENT_ID="INC-CF-006"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf006-cache-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf006-oac-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export CACHE_POLICY_ID="658327ea-f89d-4fab-a63d-7e88639e58f6"
```

Verify:

```bash
echo "Incident: $INCIDENT_ID"
echo "Bucket: $BUCKET_NAME"
echo "OAC: $OAC_NAME"
echo "Region: $AWS_REGION"
```

Create `.gitignore`.

```bash
cat > .gitignore <<'EOF'
# Local investigation evidence
evidence/

# Generated AWS configurations
configs/

# Resource identifiers
lab06-resources.env

# Credentials and sensitive files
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

Create the resource-saving helper.

```bash
save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX BUCKET_NAME OAC_NAME \
      ORIGIN_ID CACHE_POLICY_ID OAC_ID DIST_ID \
      CF_DOMAIN DIST_ARN INVALIDATION_ID \
      HEALTHY_STATUS STALE_STATUS RECOVERED_STATUS
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab06-resources.env
}
```

Save initial variables.

```bash
save_lab_env

chmod 600 lab06-resources.env
```

To restore variables after opening a new terminal:

```bash
source lab06-resources.env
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

## 14. Create Website Version 1

Create the initial homepage.

```bash
cat > site/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront Cache Lab</title>
</head>
<body>
    <h1>Website Version 1</h1>
    <p>This is the original cached website.</p>
</body>
</html>
EOF
```

Verify the file.

```bash
cat site/index.html
```

Expected HTML includes:

```html
<h1>Website Version 1</h1>
```

Save the original content locally for comparison.

```bash
cp site/index.html evidence/website-version-1.html
```

### Initial Website State

| File | Version |
|---|---|
| site/index.html | Version 1 |
| evidence/website-version-1.html | Version 1 |
| S3 object | Not uploaded yet |
| CloudFront cache | Empty |

---

## 15. Upload Version 1 to Amazon S3

### Step 1 — Upload Website Version 1

```bash
aws s3 cp site/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html" \
  --cache-control "public,max-age=0,s-maxage=1800"
```

### Step 2 — Verify S3 Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-v1-metadata.json
```

### Step 3 — Inspect Metadata

```bash
jq '{
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/s3-v1-metadata.json
```

Expected Cache-Control:

```text
public,max-age=0,s-maxage=1800
```

### Step 4 — Verify S3 Object Contents

```bash
aws s3 cp \
  "s3://${BUCKET_NAME}/index.html" \
  - \
  | grep "Website Version"
```

Expected:

```html
<h1>Website Version 1</h1>
```

### Step 5 — List S3 Objects

```bash
aws s3 ls "s3://${BUCKET_NAME}/"
```

Expected object:

```text
index.html
```

### Step 6 — Verify Anonymous S3 Access Is Denied

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
HTTP 403
```

The object exists but is not anonymously accessible.

---

## 16. Create CloudFront Origin Access Control

Create the OAC configuration.

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 06 CloudFront Cache Not Updating",
    SigningProtocol: "sigv4",
    SigningBehavior: "always",
    OriginAccessControlOriginType: "s3"
  }' > configs/oac.json
```

Create OAC.

```bash
aws cloudfront create-origin-access-control \
  --origin-access-control-config file://configs/oac.json \
  > evidence/oac-created.json
```

Extract OAC ID.

```bash
export OAC_ID=$(jq -r \
  '.OriginAccessControl.Id' evidence/oac-created.json)
```

Verify:

```bash
echo "$OAC_ID"
```

Save the resource ID.

```bash
save_lab_env
```

Retrieve OAC details.

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-baseline.json
```

Inspect signing settings.

```bash
jq '.OriginAccessControl.OriginAccessControlConfig' \
  evidence/oac-baseline.json
```

### OAC Configuration

| Setting | Value |
|---|---|
| SigningProtocol | sigv4 |
| SigningBehavior | always |
| OriginAccessControlOriginType | s3 |
| OAC attachment | Applied during distribution creation |

The S3 bucket remains private throughout the lab.

---

## 17. Create the CloudFront Distribution

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf006-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 06 CloudFront Cache Not Updating",
    Enabled: true,
    DefaultRootObject: "index.html",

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

### Step 4 — Extract Distribution ID

```bash
export DIST_ID=$(jq -r \
  '.Distribution.Id' evidence/distribution-created.json)
```

### Step 5 — Extract CloudFront Domain

```bash
export CF_DOMAIN=$(jq -r \
  '.Distribution.DomainName' evidence/distribution-created.json)
```

### Step 6 — Extract Distribution ARN

```bash
export DIST_ARN=$(jq -r \
  '.Distribution.ARN' evidence/distribution-created.json)
```

### Step 7 — Save Identifiers

```bash
save_lab_env
```

Verify:

```bash
echo "Distribution: $DIST_ID"
echo "Domain: $CF_DOMAIN"
echo "OAC: $OAC_ID"
echo "ARN: $DIST_ARN"
```

### Important Distribution Settings

| Configuration | Value |
|---|---|
| Default Root Object | index.html |
| Origin Type | Private S3 REST |
| Origin Authentication | OAC |
| Cache Policy | CachingOptimized |
| Origin s-maxage | 1,800 seconds |
| Viewer Protocol | Redirect to HTTPS |
| HTTP Methods | GET, HEAD |
| Price Class | PriceClass_100 |

---

## 18. Configure the S3 Bucket Policy

Create a distribution-specific bucket policy.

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

Apply the bucket policy.

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

Retrieve the policy.

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy.json
```

Verify the required permission.

```bash
jq -e \
  --arg arn "$DIST_ARN" '
    any(.Statement[];
      .Effect == "Allow"
      and .Principal.Service == "cloudfront.amazonaws.com"
      and .Action == "s3:GetObject"
      and .Condition.StringEquals."AWS:SourceArn" == $arn
    )
  ' evidence/bucket-policy.json
```

Expected:

```text
true
```

### Policy Explanation

| Element | Purpose |
|---|---|
| CloudFront service principal | Authorizes CloudFront |
| s3:GetObject | Allows object retrieval |
| AWS:SourceArn | Restricts permission to distribution |
| Object ARN | Specifies S3 objects |
| OAC | Signs the origin request |

The bucket remains private.

---

## 19. Verify CloudFront Cache Policy and Deployment

### Step 1 — Retrieve Managed Cache Policy

```bash
aws cloudfront get-cache-policy \
  --id "$CACHE_POLICY_ID" \
  > evidence/cache-policy.json
```

### Step 2 — Inspect TTL Settings

```bash
jq '{
  Name: .CachePolicy.CachePolicyConfig.Name,
  MinTTL: .CachePolicy.CachePolicyConfig.MinTTL,
  DefaultTTL: .CachePolicy.CachePolicyConfig.DefaultTTL,
  MaxTTL: .CachePolicy.CachePolicyConfig.MaxTTL
}' evidence/cache-policy.json
```

Expected:

```json
{
    "Name": "Managed-CachingOptimized",
    "MinTTL": 1,
    "DefaultTTL": 86400,
    "MaxTTL": 31536000
}
```

### Step 3 — Wait for CloudFront Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 4 — Verify Distribution Status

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

### Step 5 — Verify Cache Policy Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultCacheBehavior.CachePolicyId' \
  --output text
```

Expected:

```text
658327ea-f89d-4fab-a63d-7e88639e58f6
```

### Step 6 — Save Distribution Baseline

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

---

## 20. Establish the Healthy Version 1 Baseline

### Test 1 — Request Website Version 1

```bash
curl -sS \
  -D evidence/cf-v1-first-headers.txt \
  -o evidence/cf-v1-first-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200
```

### Test 2 — Verify Version 1 Content

```bash
grep "Website Version" \
  evidence/cf-v1-first-body.html
```

Expected:

```html
<h1>Website Version 1</h1>
```

### Test 3 — Inspect Response Headers

```bash
grep -iE \
  'HTTP/|cache-control:|x-cache:|age:|x-amz-cf-pop:' \
  evidence/cf-v1-first-headers.txt
```

A first request from a cache location may show:

```text
x-cache: Miss from cloudfront
```

### Test 4 — Request the Same Object Again

```bash
curl -sS \
  -D evidence/cf-v1-second-headers.txt \
  -o evidence/cf-v1-second-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/index.html"
```

### Test 5 — Inspect Cache Headers

```bash
grep -iE \
  'HTTP/|cache-control:|x-cache:|age:|x-amz-cf-pop:' \
  evidence/cf-v1-second-headers.txt
```

Expected after the cache is populated:

```text
x-cache: Hit from cloudfront
```

The response may also contain an `Age` header.

### Test 6 — Populate the Cache

```bash
for i in {1..5}
do
  curl -sS \
    -D "evidence/cache-prime-${i}-headers.txt" \
    -o /dev/null \
    -w "Request ${i}: HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}/index.html"

  sleep 1
done
```

### Test 7 — Record Healthy Status

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

Verify:

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "VERSION 1 BASELINE VERIFIED"
```

### Healthy Baseline Matrix

| Test | Expected Result |
|---|---|
| S3 object | Version 1 |
| CloudFront content | Version 1 |
| HTTP status | 200 |
| Cache policy | CachingOptimized |
| Cache-Control | public,max-age=0,s-maxage=1800 |
| Cache state after repeated requests | Usually Hit |
| OAC | Enabled |
| S3 public access | Blocked |

### Important

CloudFront uses distributed caching locations.

A cache hit cannot be guaranteed for every request.

For a reliable demonstration, perform the cache warm-up and subsequent object update close together in the same WSL2 session.

---

## 21. Fault Injection — Deploy Version 2 Without Invalidation

We will update the S3 object while leaving the CloudFront cache unchanged.

### Step 1 — Replace Local Website

```bash
cat > site/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront Cache Lab</title>
</head>
<body>
    <h1>Website Version 2</h1>
    <p>The website has been updated successfully in S3.</p>
</body>
</html>
EOF
```

### Step 2 — Verify Local Version

```bash
grep "Website Version" site/index.html
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Step 3 — Upload Version 2 to Same Object Key

```bash
aws s3 cp site/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html" \
  --cache-control "public,max-age=0,s-maxage=1800"
```

The S3 object key remains:

```text
index.html
```

### Step 4 — Save Version 2 Evidence

```bash
cp site/index.html evidence/website-version-2.html
```

### Step 5 — Verify S3 Content

```bash
aws s3 cp \
  "s3://${BUCKET_NAME}/index.html" \
  - \
  | grep "Website Version"
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Step 6 — Retrieve Updated Metadata

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-v2-metadata.json
```

### Step 7 — Compare S3 Object ETags

```bash
jq -n \
  --slurpfile old evidence/s3-v1-metadata.json \
  --slurpfile new evidence/s3-v2-metadata.json '{
    Version1ETag: $old[0].ETag,
    Version2ETag: $new[0].ETag,
    Version1CacheControl: $old[0].CacheControl,
    Version2CacheControl: $new[0].CacheControl
  }'
```

Because this simple HTML object's content changed, its ETag should also change.

### Fault Description

| Component | Before Update | After Update |
|---|---|---|
| Local index.html | Version 1 | Version 2 |
| S3 index.html | Version 1 | Version 2 |
| CloudFront cached copy | Version 1 | Potentially Version 1 |
| S3 upload | Complete | Complete |
| Cache invalidation | None | None |

### Production Equivalents

This issue can occur when:

- A deployment pipeline uploads updated HTML files.
- A developer replaces an existing S3 object.
- A frontend application is deployed without invalidation.
- The CDN uses a long cache TTL.
- An application references unversioned CSS or JavaScript files.
- Customers use different CloudFront edge locations.
- Browser caches preserve previous content.

---

## 22. Reproduce the CloudFront Stale Cache

Record the incident start time.

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-start.txt
```

### Test 1 — Request Updated Website Through CloudFront

```bash
curl -sS \
  -D evidence/stale-headers.txt \
  -o evidence/stale-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected HTTP status:

```text
HTTP 200
```

### Test 2 — Inspect Delivered Content

```bash
grep "Website Version" \
  evidence/stale-body.html
```

Expected if the old cached response is still present:

```html
<h1>Website Version 1</h1>
```

### Test 3 — Inspect Cache Headers

```bash
grep -iE \
  'HTTP/|x-cache:|age:|cache-control:|x-amz-cf-pop:' \
  evidence/stale-headers.txt
```

Example:

```text
HTTP/2 200
cache-control: public,max-age=0,s-maxage=1800
x-cache: Hit from cloudfront
age: 42
```

The actual values may vary.

### Test 4 — Record Stale Response Status

```bash
export STALE_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

Expected:

```text
200
```

### Test 5 — Confirm Stale Content

```bash
if grep -q "Website Version 1" \
  evidence/stale-body.html
then
  echo "STALE CLOUDFRONT CACHE REPRODUCED"
else
  echo "This cache location did not serve the old object."
fi
```

### Important Troubleshooting Note

CloudFront cache state depends on edge location, cache expiration, previous requests, and cache eviction.

A stale response is expected when the original cached entry remains fresh, but it is not guaranteed.

If CloudFront already returns Version 2, inspect `X-Cache` and `X-Amz-Cf-Pop`.

Do not claim the stale-cache incident was reproduced unless the actual response contains Version 1 after S3 has been updated to Version 2.

### Expected Incident Matrix

| Component | Expected Finding |
|---|---|
| S3 object | Version 2 |
| CloudFront content | Version 1 |
| HTTP status | 200 |
| X-Cache | Usually Hit from cloudfront |
| Cache expiration | Not reached |
| Customer experience | Outdated website |

---

## 23. Investigate CloudFront Response Headers and Configuration

### Investigation 1 — Inspect HTTP Response Headers

```bash
grep -iE \
  'HTTP/|server:|cache-control:|x-cache:|age:|via:|x-amz-cf-pop:|x-amz-cf-id:' \
  evidence/stale-headers.txt
```

### Header Interpretation

| Header | Purpose |
|---|---|
| HTTP Status | Confirms successful HTTP response |
| Cache-Control | Origin freshness instructions |
| X-Cache | Indicates CloudFront cache handling |
| Age | Indicates cached response age |
| Via | Identifies proxy infrastructure |
| X-Amz-Cf-Pop | Identifies CloudFront edge location |
| X-Amz-Cf-Id | Provides CloudFront request identifier |

### Investigation 2 — Verify Distribution Status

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

### Investigation 3 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/config-investigation.json
```

### Investigation 4 — Inspect Cache Behavior

```bash
jq '.DistributionConfig.DefaultCacheBehavior | {
  TargetOriginId,
  CachePolicyId,
  ViewerProtocolPolicy,
  Compress
}' evidence/config-investigation.json
```

Verify that the cache policy is:

```text
658327ea-f89d-4fab-a63d-7e88639e58f6
```

### Investigation 5 — Inspect Cache Policy TTL

```bash
aws cloudfront get-cache-policy \
  --id "$CACHE_POLICY_ID" \
  > evidence/cache-policy-investigation.json
```

```bash
jq '.CachePolicy.CachePolicyConfig | {
  Name,
  MinTTL,
  DefaultTTL,
  MaxTTL
}' evidence/cache-policy-investigation.json
```

Expected:

```json
{
    "Name": "Managed-CachingOptimized",
    "MinTTL": 1,
    "DefaultTTL": 86400,
    "MaxTTL": 31536000
}
```

### Investigation 6 — Verify Origin Configuration

```bash
jq '.DistributionConfig.Origins.Items[] | {
  Id,
  DomainName,
  OriginAccessControlId,
  OriginPath
}' evidence/config-investigation.json
```

Verify that:

- The origin domain points to the correct bucket.
- OAC is attached.
- The origin path is empty.
- The default cache behavior targets the intended origin.

### Investigation 7 — Verify OAC Signing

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

### Investigation 8 — Inspect Default Root Object

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultRootObject' \
  --output text
```

Expected:

```text
index.html
```

### Investigation Conclusion

CloudFront is correctly configured to retrieve content from the private S3 origin.

The problem is not a disabled distribution or incorrect origin authentication.

The previously cached response has not expired.

---

## 24. Investigate Amazon S3 Object Content and Metadata

### Investigation 1 — Download Current S3 Object

```bash
aws s3 cp \
  "s3://${BUCKET_NAME}/index.html" \
  evidence/latest-s3.html
```

### Investigation 2 — Inspect S3 Version

```bash
grep "Website Version" \
  evidence/latest-s3.html
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Investigation 3 — Inspect Cached CloudFront Version

```bash
grep "Website Version" \
  evidence/stale-body.html
```

Expected when the incident is reproduced:

```html
<h1>Website Version 1</h1>
```

### Investigation 4 — Compare S3 and CloudFront Files

```bash
diff -u \
  evidence/stale-body.html \
  evidence/latest-s3.html \
  | tee evidence/content-difference.txt
```

Expected difference includes:

```diff
-    <h1>Website Version 1</h1>
+    <h1>Website Version 2</h1>
```

### Investigation 5 — Verify S3 Object Metadata

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-current-metadata.json
```

Inspect:

```bash
jq '{
  LastModified,
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/s3-current-metadata.json
```

### Investigation 6 — Compare Original and Updated ETags

```bash
jq -n \
  --slurpfile old evidence/s3-v1-metadata.json \
  --slurpfile new evidence/s3-current-metadata.json '{
    Before: $old[0].ETag,
    After: $new[0].ETag
  }'
```

### Investigation 7 — Verify Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-investigation.json
```

Compare with the baseline.

```bash
diff -u \
  evidence/bucket-policy.json \
  evidence/bucket-policy-investigation.json
```

Expected: No difference.

### Investigation 8 — Verify Direct S3 Security

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
HTTP 403
```

### Investigation Summary

| Investigation | Expected Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| Origin domain | Correct | Healthy |
| OAC | Enabled | Healthy |
| Bucket policy | Correct | Healthy |
| S3 object | Exists | Healthy |
| S3 object version | Version 2 | Updated |
| CloudFront content | Version 1 | Stale |
| Cache-Control | 1,800-second shared TTL | Configured |
| Cache invalidation | Not performed | Contributing factor |

---

## 25. Root Cause Analysis

### Primary Root Cause

CloudFront cached Website Version 1 when it originally retrieved `index.html` from Amazon S3.

The object was configured with a shared-cache freshness lifetime of 1,800 seconds.

The deployment process later replaced the S3 object with Website Version 2 using the same object key.

However, the deployment did not invalidate the existing CloudFront cache entry.

CloudFront therefore continued serving Version 1 while the cached response was still fresh.

### Contributing Factors

- Long cache freshness lifetime.
- Reuse of the same S3 object key.
- Missing post-deployment invalidation.
- Missing deployment version verification.
- Reliance on HTTP 200 as the only success criterion.
- Lack of content-based smoke tests.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did customers see Version 1? | CloudFront returned its cached response. |
| Why was Version 1 still cached? | The cache TTL had not expired. |
| Why did the S3 update not refresh CloudFront? | S3 object replacement does not automatically invalidate CloudFront cache entries. |
| Why was there no cache invalidation? | The deployment process did not include it. |
| Why was the deployment considered successful? | Validation checked deployment status but did not verify the content served through CloudFront. |

### Root Cause Statement

The application deployment successfully replaced the S3 object with Website Version 2, but CloudFront continued serving a previously cached Version 1 response because the cache entry had not expired and no invalidation was performed.

### Root Cause Matrix

| Component | Finding |
|---|---|
| AWS service | CloudFront |
| Origin | Amazon S3 |
| S3 upload | Successful |
| Current S3 content | Version 2 |
| CloudFront cached content | Version 1 |
| HTTP status | 200 |
| Cache policy | CachingOptimized |
| Cache TTL | 1,800 seconds |
| Root cause | Unexpired cached response |
| Remediation | Targeted invalidation |

---

## 26. Remediation — Invalidate Affected CloudFront Paths

### Step 1 — Verify Current S3 Object

```bash
aws s3 cp \
  "s3://${BUCKET_NAME}/index.html" \
  - \
  | grep "Website Version"
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Step 2 — Verify Stale CloudFront Content

```bash
curl -sS \
  "https://${CF_DOMAIN}/index.html" \
  | grep "Website Version"
```

If the cache remains stale:

```html
<h1>Website Version 1</h1>
```

If Version 2 already appears, the cache may have expired, been evicted, or the request may have reached another cache location.

### Step 3 — Create Targeted Invalidation

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/index.html" "/" \
  > evidence/invalidation-created.json
```

### Step 4 — Extract Invalidation ID

```bash
export INVALIDATION_ID=$(jq -r \
  '.Invalidation.Id' \
  evidence/invalidation-created.json)
```

### Step 5 — Verify ID

```bash
echo "$INVALIDATION_ID"
```

### Step 6 — Save Lab State

```bash
save_lab_env
```

### Step 7 — Wait for Completion

```bash
aws cloudfront wait invalidation-completed \
  --distribution-id "$DIST_ID" \
  --id "$INVALIDATION_ID"
```

### Step 8 — Verify Invalidation Status

```bash
aws cloudfront get-invalidation \
  --distribution-id "$DIST_ID" \
  --id "$INVALIDATION_ID" \
  > evidence/invalidation-completed.json
```

Inspect:

```bash
jq '{
  Status: .Invalidation.Status,
  Paths: .Invalidation.InvalidationBatch.Paths.Items
}' evidence/invalidation-completed.json
```

Expected:

```json
{
    "Status": "Completed",
    "Paths": [
        "/index.html",
        "/"
    ]
}
```

### Why Invalidate Both Paths?

The website can be accessed through:

```text
https://example.cloudfront.net/
https://example.cloudfront.net/index.html
```

The distribution uses `index.html` as its default root object.

Including both paths ensures the test covers the explicitly requested file and the root URL.

### Why Targeted Invalidation?

A targeted invalidation:

- Removes the affected cached content.
- Preserves unrelated cache entries.
- Reduces unnecessary origin traffic.
- Limits cache disruption.
- Supports controlled application recovery.
- Avoids unnecessary distribution-wide invalidation.

---

## 27. Recovery Verification and CloudWatch Monitoring

### Verification 1 — Request Updated Website

```bash
curl -sS \
  -D evidence/recovered-headers.txt \
  -o evidence/recovered-body.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200
```

### Verification 2 — Inspect Delivered Content

```bash
grep "Website Version" \
  evidence/recovered-body.html
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Verification 3 — Compare CloudFront with S3

```bash
diff -u \
  evidence/latest-s3.html \
  evidence/recovered-body.html
```

No output indicates the files match.

### Verification 4 — Inspect Cache Headers

```bash
grep -iE \
  'HTTP/|x-cache:|age:|cache-control:|x-amz-cf-pop:' \
  evidence/recovered-headers.txt
```

The first request after invalidation typically retrieves the latest object.

Later requests may become cache hits again.

### Verification 5 — Verify Default Root Path

```bash
curl -sS \
  -o evidence/recovered-root.html \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/"
```

Inspect:

```bash
grep "Website Version" \
  evidence/recovered-root.html
```

Expected:

```html
<h1>Website Version 2</h1>
```

### Verification 6 — Record Recovered Status

```bash
export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

### Verification 7 — Confirm Content Recovery

```bash
test "$RECOVERED_STATUS" = "200" \
  && grep -q "Website Version 2" \
    evidence/recovered-body.html \
  && echo "CLOUDFRONT CACHE INCIDENT RESOLVED"
```

### Verification 8 — Record Recovery Time

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  > evidence/incident-recovery.txt
```

### Verification 9 — Investigate CloudWatch Metrics

Configure the monitoring window.

```bash
export START_TIME=$(date -u -d "60 minutes ago" \
  +"%Y-%m-%dT%H:%M:%SZ")

export END_TIME=$(date -u \
  +"%Y-%m-%dT%H:%M:%SZ")
```

Retrieve CloudFront request counts.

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
  | tee evidence/cloudfront-requests.json
```

### Verification 10 — Inspect CloudWatch Results

```bash
jq '.Datapoints' \
  evidence/cloudfront-requests.json
```

CloudWatch metrics may take several minutes to appear.

### Recommended Monitoring Metrics

| Metric | Purpose |
|---|---|
| Requests | Total CloudFront requests |
| 4xxErrorRate | Client error percentage |
| 5xxErrorRate | Server error percentage |
| TotalErrorRate | Overall error percentage |
| CacheHitRate | Cache effectiveness when enabled |
| OriginLatency | Origin latency when enabled |
| BytesDownloaded | Data delivered to viewers |

### Important Monitoring Limitation

The stale-cache incident may not increase 4xx or 5xx error metrics.

CloudFront can return HTTP 200 while serving outdated content.

For this reason, deployment monitoring should also validate the expected application version or content.

### Before and After Comparison

| Component | Before Remediation | After Remediation |
|---|---|---|
| S3 object | Version 2 | Version 2 |
| CloudFront object | Version 1 | Version 2 |
| HTTP status | 200 | 200 |
| Cache state | Old entry | Refreshed |
| Invalidation | Not performed | Completed |
| OAC | Enabled | Enabled |
| S3 public access | Blocked | Blocked |
| Application content | Outdated | Updated |

---

## 28. Cloud Security, Cost Management, Prevention, and Cleanup

### 28.1 Cloud Security Considerations

A stale-cache problem should be investigated without weakening origin security.

Avoid:

- Disabling S3 Block Public Access.
- Making the S3 bucket public.
- Removing Origin Access Control.
- Granting unrestricted S3 permissions.
- Using excessive IAM privileges.
- Publishing sensitive troubleshooting evidence.
- Caching personalized responses incorrectly.
- Invalidating all cached files without justification.

### Security Controls

| Security Control | Purpose |
|---|---|
| S3 Block Public Access | Prevent public origin access |
| Origin Access Control | Authenticate CloudFront requests |
| SigV4 | Sign origin requests |
| AWS:SourceArn | Restrict access to intended distribution |
| HTTPS | Protect viewer communication |
| Least privilege | Limit unnecessary IAM permissions |
| Cache policy review | Prevent unintended content sharing |
| Deployment validation | Detect outdated application versions |
| CloudTrail | Investigate infrastructure changes |
| Targeted invalidation | Minimize cache disruption |

### 28.2 Preventive Controls

#### Validate Local Application Content

```bash
grep -q "Website Version 2" site/index.html \
  || {
    echo "FAILED: Incorrect application version"
    exit 1
  }

echo "PASSED: Version 2 validated locally"
```

#### Verify the Deployed S3 Object

```bash
aws s3 cp \
  "s3://${BUCKET_NAME}/index.html" \
  - \
  | grep "Website Version"
```

#### Perform a Targeted Invalidation After Deployment

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/index.html" "/"
```

#### Perform a Post-Deployment Content Test

```bash
BODY=$(curl -fsS \
  "https://${CF_DOMAIN}/index.html") || exit 1

if ! grep -q "Website Version 2" <<< "$BODY"; then
  echo "FAILED: CloudFront is not serving Version 2"
  exit 1
fi

echo "PASSED: CloudFront serves Version 2"
```

#### Use Versioned Filenames

Create a new application version.

```bash
cat > site/index-v3.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront Versioned Content</title>
</head>
<body>
    <h1>Website Version 3</h1>
    <p>This page uses a versioned filename.</p>
</body>
</html>
EOF
```

Upload the new object.

```bash
aws s3 cp site/index-v3.html \
  "s3://${BUCKET_NAME}/index-v3.html" \
  --content-type "text/html" \
  --cache-control "public,max-age=0,s-maxage=1800"
```

Request the versioned filename.

```bash
curl -sS \
  "https://${CF_DOMAIN}/index-v3.html" \
  | grep "Website Version"
```

Expected:

```html
<h1>Website Version 3</h1>
```

Because the new filename has not previously been cached, CloudFront can retrieve it without invalidating the old `index.html` cache entry.

### 28.3 Cost Management

| Resource | Potential Cost |
|---|---|
| S3 bucket | Storage and requests |
| S3 PUT requests | Object upload requests |
| S3 GET requests | Object retrieval |
| CloudFront distribution | Applicable pricing model |
| CloudFront HTTPS requests | Request usage |
| CloudFront data transfer | Delivered data |
| Origin Access Control | No separate OAC charge |
| CloudFront invalidation | Based on invalidation path count |
| CloudWatch additional metrics | Optional charges |
| CloudFront logging | Optional logging and storage |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

### Invalidation Pricing

Under standard pay-as-you-go CloudFront invalidation pricing, the first 1,000 invalidation paths per AWS account per month are free.

The lab uses two targeted paths:

```text
/index.html
/
```

Additional invalidation usage may incur charges.

### 28.4 Cleanup — Verify Resource Identifiers

Restore variables if necessary.

```bash
source lab06-resources.env
export AWS_PAGER=""
```

Verify:

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm that these resources belong to Lab 06.

### 28.5 Retrieve Current Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

Extract the ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### 28.6 Disable CloudFront Distribution

Generate disabled configuration.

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
  > evidence/distribution-disabled.json
```

Wait for deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify disabled state.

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

Delete distribution.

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

Expected when the distribution is no longer listed:

```json
[]
```

### 28.8 Delete Origin Access Control

Retrieve the OAC ETag.

```bash
export OAC_ETAG=$(aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  --query ETag \
  --output text)
```

Delete OAC.

```bash
aws cloudfront delete-origin-access-control \
  --id "$OAC_ID" \
  --if-match "$OAC_ETAG"
```

If AWS reports the OAC is still in use, verify that distribution deletion has fully propagated and retry.

### 28.9 Delete S3 Objects

Review bucket contents.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

Delete lab objects.

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 28.10 Delete S3 Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 28.11 Delete S3 Bucket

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
| Local evidence | Retained privately |
| Generated configuration | Excluded from Git |
| AWS credentials | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What causes CloudFront to serve outdated content?

CloudFront can continue serving a previously cached object until its TTL expires or the affected cache entry is invalidated.

Other causes include browser caching, incorrect cache keys, incorrect origins, and unversioned application assets.

### Question 2 — How would you troubleshoot CloudFront cache not updating?

I would verify that S3 contains the updated object, retrieve the page through CloudFront, compare the response bodies, inspect Cache-Control and X-Cache headers, review the cache policy, and check whether the cached object has expired.

After identifying stale content, I would invalidate the affected path and verify the updated response.

### Question 3 — What is CloudFront TTL?

TTL is the freshness lifetime of a cached response.

CloudFront uses its cache policy and applicable origin cache headers to determine the freshness lifetime.

### Question 4 — What is the difference between minimum, default, and maximum TTL?

Minimum TTL defines the lower caching bound.

Default TTL applies when the origin does not provide applicable freshness information.

Maximum TTL defines the upper bound for origin-provided freshness values.

### Question 5 — What does Cache-Control: s-maxage=1800 mean?

It allows a shared cache such as CloudFront to consider the response fresh for approximately 1,800 seconds, subject to the applicable cache policy limits.

### Question 6 — What is the difference between max-age and s-maxage?

`max-age` defines general HTTP cache freshness, including browser freshness.

`s-maxage` provides a freshness lifetime specifically for shared caches.

### Question 7 — What does X-Cache: Hit from cloudfront mean?

CloudFront served the response from its caching infrastructure.

### Question 8 — What does the Age header mean?

It provides information about the current age of the cached response.

It can help determine how long a response has been stored or since it was last validated.

### Question 9 — Why did CloudFront return HTTP 200 during the incident?

The cached HTML file was valid and successfully delivered.

However, it was an outdated version of the application.

HTTP 200 does not prove content freshness.

### Question 10 — How do you invalidate one CloudFront object?

```bash
aws cloudfront create-invalidation \
  --distribution-id "$DIST_ID" \
  --paths "/index.html"
```

### Question 11 — Why should you use targeted invalidation instead of /*?

A targeted invalidation removes only affected entries.

It preserves unrelated cached content, reduces unnecessary origin requests, and limits cache disruption.

### Question 12 — Why might adding ?v=2 not refresh CloudFront content?

The cache policy may exclude query strings from its cache key.

When query strings are excluded, different query string values can map to the same cached object.

### Question 13 — Can a CloudFront invalidation clear browser cache?

No.

CloudFront invalidation removes selected CloudFront cached entries.

It does not directly clear previously stored browser or corporate proxy caches.

### Question 14 — What are versioned filenames?

Versioned filenames use a new object name for each deployment or content revision.

For example:

```text
app-v1.js
app-v2.js
```

Or:

```text
app.a1b2c3.js
app.d4e5f6.js
```

The new filename produces a different cache key.

### Question 15 — Does changing CloudFront TTL immediately remove cached objects?

No.

Previously cached objects can retain their calculated expiration times.

A targeted invalidation may be needed when immediate refresh is required.

### Question 16 — What is the difference between S3 Versioning and CloudFront file versioning?

S3 Versioning stores historical versions of an object under the same key.

CloudFront filename versioning uses different object names or paths for different content versions.

Enabling S3 Versioning alone does not automatically refresh CloudFront.

### Question 17 — Which CloudWatch metrics would you investigate?

I would investigate:

- Requests.
- CacheHitRate when enabled.
- OriginLatency when enabled.
- 4xxErrorRate.
- 5xxErrorRate.
- TotalErrorRate.

I would also inspect application version checks and HTTP response headers because a stale-cache incident may not produce HTTP errors.

### Question 18 — How can CI/CD pipelines prevent stale-cache incidents?

A pipeline can:

- Validate build artifacts.
- Upload the correct S3 objects.
- Verify object metadata.
- Use versioned asset filenames.
- Create targeted invalidations.
- Wait for invalidation completion when required.
- Perform CloudFront content smoke tests.
- Fail the deployment when the expected application version is not visible.

### Question 19 — Should you disable caching to resolve every stale-content problem?

No.

CloudFront caching improves performance, reduces origin traffic, and lowers latency.

The better approach is to configure suitable TTLs, cache keys, asset versioning, and deployment invalidations.

### Question 20 — How would you explain this incident during a Cloud Engineering interview?

I deployed a static website to a private Amazon S3 bucket behind CloudFront using Origin Access Control.

I configured CloudFront to cache the HTML response for 1,800 seconds and verified that Website Version 1 was being delivered successfully.

I then uploaded Website Version 2 to the same S3 object key without invalidating the CloudFront cache.

Although S3 contained Version 2, CloudFront continued serving the cached Version 1 with HTTP 200.

I investigated the response headers, cache policy, S3 object metadata, and CloudFront origin configuration.

The root cause was an unexpired cached response.

I created a targeted invalidation for the affected application paths, waited for completion, and verified that CloudFront returned Version 2.

I also demonstrated versioned filenames as a preventive deployment strategy and confirmed that the private S3 origin remained protected by OAC.

The lab demonstrated CDN troubleshooting, cache management, deployment verification, root cause analysis, and incident remediation.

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
└── 06-cloudfront-cache-not-updating/
    ├── README.md
    ├── .gitignore
    │
    ├── site/
    │   ├── index.html
    │   └── index-v3.html
    │
    ├── configs/                         # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                        # Local only
    │   ├── s3-public-access.json
    │   ├── s3-v1-metadata.json
    │   ├── s3-v2-metadata.json
    │   ├── website-version-1.html
    │   ├── website-version-2.html
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── cache-policy.json
    │   ├── cache-policy-investigation.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── distribution-investigation.json
    │   ├── bucket-policy.json
    │   ├── cf-v1-first-headers.txt
    │   ├── cf-v1-first-body.html
    │   ├── cf-v1-second-headers.txt
    │   ├── cf-v1-second-body.html
    │   ├── stale-headers.txt
    │   ├── stale-body.html
    │   ├── latest-s3.html
    │   ├── content-difference.txt
    │   ├── s3-current-metadata.json
    │   ├── config-investigation.json
    │   ├── invalidation-created.json
    │   ├── invalidation-completed.json
    │   ├── recovered-headers.txt
    │   ├── recovered-body.html
    │   ├── recovered-root.html
    │   ├── cloudfront-requests.json
    │   └── incident-summary.json
    │
    └── lab06-resources.env              # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Deploy Website Version 1] --> B[CloudFront Fetches Version 1]
    B --> C[CloudFront Caches Version 1]
    C --> D[Deploy Website Version 2 to S3]
    D --> E[CloudFront Still Returns Version 1]
    E --> F[Inspect HTTP Cache Headers]
    F --> G[Verify CloudFront Configuration]
    G --> H[Compare S3 and CloudFront Content]
    H --> I{Cached Content Outdated?}
    I -->|Yes| J[Identify Unexpired Cached Object]
    I -->|No| K[Investigate Origin and Deployment]
    J --> L[Create Targeted Invalidation]
    L --> M[Wait for Completion]
    M --> N[Verify Website Version 2]
    K --> N
    N --> O[Review Preventive Controls]
    O --> P[Verify Private Origin Security]
    P --> Q[Clean Up AWS Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN cache troubleshooting |
| Cloud Security | Private S3 origin protection |
| Amazon CloudFront | Distribution configuration |
| Amazon CloudFront | Cache policy management |
| Amazon CloudFront | Cache hit and miss investigation |
| Amazon CloudFront | TTL and Cache-Control analysis |
| Amazon CloudFront | Cache invalidation |
| Amazon CloudFront | Cache key investigation |
| Amazon S3 | Object version comparison |
| Amazon S3 | Object metadata investigation |
| AWS IAM | Resource-based bucket policy |
| Linux | curl, grep, jq, diff |
| Bash | Variables, functions, automation |
| AWS CLI | Resource creation and investigation |
| Monitoring | CloudWatch metrics and HTTP headers |
| DevOps | Deployment validation |
| DevSecOps | Secure content delivery |
| Incident Response | Five Whys root cause analysis |
| FinOps | Efficient invalidation and cleanup |

### Lessons Learned

- CloudFront can serve outdated content even when HTTP status is 200.
- Updating an S3 object does not automatically invalidate CloudFront's cached copy.
- CloudFront caches content according to its TTL and cache policy.
- `s-maxage` controls shared-cache freshness.
- `max-age` affects browser freshness.
- `X-Cache` helps identify cache hits and misses.
- `Age` helps investigate cached response freshness.
- Previously cached objects may retain their expiration after origin metadata changes.
- Query strings do not always create separate cache entries.
- Targeted invalidation can refresh affected application paths.
- CloudFront invalidation does not directly clear browser caches.
- Versioned filenames reduce the need for invalidations.
- Application deployments should verify content, not only HTTP status.
- Private S3 origins should remain private during cache troubleshooting.
- Post-deployment smoke tests can detect outdated content.
- Temporary AWS resources should be deleted after troubleshooting.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-006 |
| Original Symptom | CloudFront serves outdated content |
| Affected Resource | /index.html |
| Original Version | Version 1 |
| Updated Origin Version | Version 2 |
| Root Cause | Unexpired cached response |
| Contributing Factor | Missing deployment invalidation |
| Cache TTL | 1,800 seconds |
| Primary Remediation | Invalidate /index.html and / |
| Alternative Prevention | Versioned filenames |
| HTTP Response | 200 throughout |
| Expected Content Recovery | Website Version 2 |
| Origin Security | Preserved |
| Preventive Action | Automated cache management and deployment validation |
| Cleanup | Delete temporary AWS resources |

### Final Outcome

This lab demonstrates how a successful S3 application deployment can still result in outdated customer-facing content when CloudFront continues serving an unexpired cached response.

Successful completion requires verifying the current S3 object, reproducing stale CloudFront content, inspecting the cache configuration and response headers, performing targeted invalidation, and confirming that the updated application version is delivered.

The lab also demonstrates the value of versioned application assets, appropriate TTL configurations, deployment smoke tests, and private S3 origin protection.

The troubleshooting methodology applies to production static websites, frontend applications, JavaScript and CSS deployments, CDN-delivered application assets, and secure S3-backed content delivery architectures.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront Cache Expiration and TTL](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Expiration.html)
- [CloudFront Managed Cache Policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html)
- [CloudFront Cache Behavior Settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesCacheBehavior.html)
- [CloudFront Cache Invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html)
- [CloudFront Invalidation Paths](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/invalidation-specifying-objects.html)
- [CloudFront File Versioning](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/UpdatingExistingObjects.html)
- [CloudFront Invalidation Pricing](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html)
- [CloudFront Default Root Object](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DefaultRootObject.html)
- [Restrict Access to an Amazon S3 Origin](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Amazon S3 Object Metadata](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingMetadata.html)
- [Monitoring CloudFront with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)
- [AWS CLI CloudFront Reference](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 06 — Amazon CloudFront Cache Not Updating**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting