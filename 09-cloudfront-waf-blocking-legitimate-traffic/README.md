# Lab 09 — Amazon CloudFront WAF Blocking Legitimate Traffic

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `403 Forbidden` incident caused by an AWS WAF rule incorrectly blocking legitimate customer traffic.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, APIs, and application content through globally distributed edge locations.

Organizations frequently integrate CloudFront with AWS WAF to protect applications against unwanted HTTP and HTTPS traffic.

AWS WAF evaluates incoming viewer requests against configurable security rules. Depending on the matched rule, AWS WAF can allow, block, count, challenge, or apply other supported actions.

However, incorrectly configured rules can block legitimate customers.

This is known as a **false positive**.

Common causes of AWS WAF false positives include:

- Overly broad custom rules.
- Incorrect byte-match conditions.
- Improperly configured geographic restrictions.
- Aggressive rate-based rules.
- AWS-managed rules matching legitimate application traffic.
- Incorrect IP allowlists or blocklists.
- Application requests resembling SQL injection patterns.
- Legitimate requests matching XSS detection patterns.
- Incorrect URI path restrictions.
- Misconfigured header conditions.
- Incorrect rule priorities.
- Missing application-specific exceptions.
- Security policies deployed without sufficient testing.

This lab creates a private Amazon S3 origin, an Amazon CloudFront distribution, and an AWS WAFv2 web ACL.

The private S3 origin uses CloudFront Origin Access Control (OAC) with AWS Signature Version 4.

Initially, legitimate website requests return HTTP 200.

A deliberately incorrect AWS WAF rule is then created.

The rule matches a synthetic legitimate customer header:

```http
X-Client-Tier: trusted-customer
```

The rule incorrectly applies the terminating `Block` action.

After the WAF web ACL is associated with CloudFront, requests containing that header receive HTTP 403.

The application origin remains healthy.

The investigation examines CloudFront responses, WAF rule conditions, WAF sampled requests, CloudWatch metrics, and S3 origin health.

The immediate mitigation changes the faulty rule from `Block` to `Count`.

This restores legitimate traffic while preserving visibility into matching requests.

The permanent remediation corrects the matching condition and restores selective blocking.

Finally, the lab verifies recovery and removes the temporary AWS resources.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-009 |
| Incident Title | CloudFront WAF Blocking Legitimate Traffic |
| AWS Service | Amazon CloudFront |
| Security Service | AWS WAFv2 |
| Origin Service | Amazon S3 |
| Supporting Services | IAM, CloudWatch, CloudTrail |
| Category | Cloud Security |
| Subcategory | Web Application Firewall False Positive |
| Severity | SEV-2 — Legitimate Customer Access Failure |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| AWS Region | us-east-1 |
| WAF Scope | CLOUDFRONT |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | CloudFront OAC |
| Signing Protocol | SigV4 |
| HTTP Error | 403 Forbidden |
| Faulty Rule | IncorrectlyBlockTrustedCustomers |
| Faulty Action | Block |
| Temporary Mitigation | Count |
| Permanent Remediation | Correct match condition and restore Block |
| Root Cause | Custom WAF rule incorrectly matches legitimate traffic |
| Expected Recovery | HTTP 200 for legitimate traffic |
| Incident Type | Controlled fault injection |
| Cleanup | Delete CloudFront, WAF, OAC, and S3 resources |

### Incident Classification

**Primary failure:** AWS WAF incorrectly blocks a legitimate customer request.

**Application impact:** Some customers cannot access the website.

**Origin impact:** None.

**Security impact:** Legitimate requests are denied by an incorrectly configured security rule.

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand AWS WAF and CloudFront integration.
- Understand WAF web ACLs.
- Understand WAF rule evaluation.
- Understand terminating and nonterminating actions.
- Differentiate Block, Allow, and Count.
- Identify false-positive security rules.
- Create a private Amazon S3 origin.
- Configure CloudFront Origin Access Control.
- Create a CloudFront distribution using AWS CLI.
- Create a WAFv2 web ACL using AWS CLI.
- Configure WAF byte-match statements.
- Configure WAF HTTP header inspection.
- Understand Base64-encoded byte-match values.
- Associate WAF with CloudFront.
- Reproduce an HTTP 403 false positive.
- Investigate CloudFront response headers.
- Retrieve and inspect WAF rule configurations.
- Analyze WAF sampled requests.
- Investigate BlockedRequests metrics.
- Investigate CountedRequests metrics.
- Use WAF optimistic locking.
- Temporarily mitigate false positives using Count.
- Correct an overly broad rule.
- Restore selective WAF blocking.
- Verify legitimate traffic is allowed.
- Verify selected test traffic is still blocked.
- Perform Five Whys root cause analysis.
- Apply production WAF security practices.
- Understand WAF pricing and monitoring costs.
- Safely delete temporary AWS resources.
- Prepare for Cloud Security Engineering interviews.

---

## 03. Production Incident Scenario

A company hosts its customer-facing frontend website in a private Amazon S3 bucket.

Amazon CloudFront distributes the website globally.

The Cloud Security team uses AWS WAF to filter unwanted traffic before requests reach the application origin.

The team deploys a new custom WAF rule intended to block a particular class of requests.

After the deployment, legitimate customers begin reporting HTTP 403 errors.

The application team investigates Amazon S3 and confirms:

- The requested object exists.
- The bucket policy is correct.
- The CloudFront distribution is deployed.
- Origin Access Control is working.
- Normal requests continue returning HTTP 200.

However, requests with a particular HTTP header return HTTP 403.

### Reported Symptoms

| Request | Before WAF | After Faulty WAF |
|---|---|---|
| Normal customer | HTTP 200 | HTTP 200 |
| Legitimate customer with test header | HTTP 200 | HTTP 403 |
| S3 object availability | Available | Available |
| CloudFront distribution | Healthy | Healthy |
| OAC signing | Enabled | Enabled |
| WAF rule | Not attached | Block |
| Customer experience | Successful | Partially unavailable |

### Customer Impact

- Legitimate users receive HTTP 403.
- Some customer requests are blocked unexpectedly.
- Application functionality appears unavailable.
- Customers may incorrectly assume the website is down.
- Application support tickets increase.
- CloudFront and S3 health checks may remain successful.
- Security monitoring may show increased WAF blocks.
- Business operations may be affected.

### Engineering Responsibility

The Cloud Security Engineer must determine whether the 403 response originates from:

- AWS WAF.
- S3 bucket policy.
- CloudFront Origin Access Control.
- CloudFront alternate domain configuration.
- CloudFront signed URL restrictions.
- Application authorization.
- Incorrect object permissions.
- WAF managed rules.
- WAF custom rules.
- Geographic restrictions.
- IP-based blocking.
- Rate-based restrictions.

The engineer must restore legitimate traffic while retaining appropriate protection against actual threats.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Legitimate Customer] -->|HTTPS Request| B[Amazon CloudFront]
    B --> C[CloudFront Cache Behavior]
    C --> D[Origin Access Control]
    D -->|SigV4 Signed Request| E[Private Amazon S3]
    E --> F[index.html]
    F --> G[HTTP 200 OK]
    G --> A
```

### Healthy Request Workflow

1. A customer sends an HTTPS request.
2. CloudFront receives the request.
3. CloudFront processes the applicable viewer configuration.
4. CloudFront serves cached content or retrieves the object from S3.
5. OAC authenticates the origin request.
6. S3 evaluates the bucket policy.
7. S3 returns the requested HTML object.
8. CloudFront returns HTTP 200.

### Healthy Baseline

| Component | Configuration |
|---|---|
| CloudFront | Enabled |
| S3 origin | Private |
| S3 Block Public Access | Enabled |
| OAC | Attached |
| Signing behavior | always |
| WAF association | None initially |
| Normal request | HTTP 200 |
| Legitimate request | HTTP 200 |

The website operates normally before the faulty WAF rule is introduced.

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Legitimate Customer] -->|HTTPS Request| B[Amazon CloudFront]
    B --> C[AWS WAF Web ACL]
    C --> D{Custom Byte-Match Rule}
    D -->|Header Matches trusted-customer| E[Block Action]
    E --> F[HTTP 403 Forbidden]
    F --> A

    D -->|Header Does Not Match| G[Default Allow]
    G --> H[CloudFront Origin Routing]
    H --> I[OAC]
    I --> J[Private S3]
    J --> K[HTTP 200 OK]
```

### Fault Description

The faulty WAF rule examines:

```text
HTTP Header: x-client-tier
```

It looks for:

```text
trusted-customer
```

And performs:

```text
Action: Block
```

### Why This Is Incorrect

The value represents a legitimate test customer.

The rule should not deny this request.

However, the deployed security configuration blocks it.

### Fault Comparison

| Component | Healthy | Faulty |
|---|---|---|
| CloudFront | Deployed | Deployed |
| S3 origin | Healthy | Healthy |
| OAC | Enabled | Enabled |
| WAF | Not attached | Attached |
| WAF custom rule | Not active | Active |
| Legitimate header | Allowed | Blocked |
| HTTP response | 200 | 403 |

### Important

AWS WAF can block a request before it reaches the origin.

Therefore, a WAF-generated HTTP 403 does not automatically indicate that the S3 bucket policy is incorrect.

---

## 06. Understanding AWS WAF

AWS WAF is a web application firewall that evaluates HTTP and HTTPS requests using configurable rules.

It can protect services such as:

- Amazon CloudFront.
- Application Load Balancer.
- Amazon API Gateway.
- AWS AppSync.
- Amazon Cognito.
- Other supported AWS application resources.

### Main WAF Components

| Component | Purpose |
|---|---|
| Web ACL | Collection of security rules |
| Rule | Defines matching conditions and actions |
| Statement | Specifies what the rule checks |
| Action | Determines how matching requests are handled |
| Priority | Defines evaluation order |
| VisibilityConfig | Configures metrics and sampled requests |
| Rule group | Collection of related rules |
| Managed rule group | Rules maintained by AWS or another provider |

### Common WAF Rule Types

- Byte-match statements.
- IP set references.
- Geographic match statements.
- Rate-based statements.
- Size constraint statements.
- SQL injection match statements.
- XSS match statements.
- Regex match statements.
- Managed rule groups.

### Rule Evaluation

AWS WAF evaluates rules according to their priority.

A matching terminating rule stops further evaluation.

If no rule applies a terminating action, the web ACL's default action is used.

For this lab:

```text
DefaultAction = Allow
```

Only requests matching the faulty custom rule are blocked.

---

## 07. Understanding WAF False Positives

A false positive occurs when a security rule identifies legitimate traffic as unwanted traffic.

### Example

A customer submits a search query containing:

```text
SELECT
```

An overly aggressive security rule may interpret the query as suspicious.

However, the customer may be using an ordinary search feature.

### Other Examples

| Legitimate Activity | Potential False-Positive Cause |
|---|---|
| Customer submits a long form | Request size restriction |
| Developer uses API testing tool | Bot detection rule |
| User sends unusual query string | SQL injection rule |
| Customer accesses application from abroad | Geographic restriction |
| Large organization shares one IP | Rate-based blocking |
| Application uses special characters | XSS detection |
| Customer sends a custom application header | Incorrect byte-match rule |

### False Positive vs. True Positive

| Classification | Meaning |
|---|---|
| True positive | Actual unwanted request correctly detected |
| False positive | Legitimate request incorrectly detected |
| True negative | Legitimate request correctly allowed |
| False negative | Unwanted request incorrectly allowed |

### Production Challenge

A rule that blocks too little traffic can leave the application exposed.

A rule that blocks too much traffic can interrupt legitimate business operations.

The objective is to improve detection accuracy while minimizing unintended customer impact.

---

## 08. Understanding WAF Actions

AWS WAF supports multiple actions.

### Allow

Permits a matching request and terminates evaluation.

### Block

Rejects a matching request.

For this lab, the default block response is HTTP 403.

### Count

Records a rule match without terminating request evaluation.

Subsequent rules can continue evaluating the request.

### CAPTCHA

Can require the client to complete a CAPTCHA challenge, depending on token state and configuration.

### Challenge

Can require a supported client-side challenge, depending on token state and configuration.

### Action Comparison

| Action | Typical Behavior | Terminates Evaluation? |
|---|---|---|
| Allow | Permit request | Yes |
| Block | Reject request | Yes |
| Count | Record match | No |
| CAPTCHA | Challenge or continue with valid token | Depends |
| Challenge | Challenge or continue with valid token | Depends |

### Why Count Mode Matters

Count mode is useful when introducing or investigating security rules.

A rule can continue recording matches without directly blocking requests.

For this lab:

```text
Block → Count → Corrected Block
```

This represents:

1. Incident.
2. Temporary mitigation.
3. Permanent correction.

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

| Service | Required Operations |
|---|---|
| STS | GetCallerIdentity |
| S3 | CreateBucket, PutObject, GetObject |
| S3 | HeadBucket, HeadObject, ListBucket |
| S3 | PutBucketPolicy, GetBucketPolicy |
| S3 | DeleteBucketPolicy, DeleteBucket |
| S3 | PutPublicAccessBlock, GetPublicAccessBlock |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution, GetDistributionConfig |
| CloudFront | UpdateDistribution, DeleteDistribution |
| CloudFront | ListDistributions |
| CloudFront | CreateOriginAccessControl |
| CloudFront | GetOriginAccessControl |
| CloudFront | DeleteOriginAccessControl |
| CloudFront | ListDistributionsByWebACLId |
| WAFv2 | CreateWebACL, GetWebACL |
| WAFv2 | UpdateWebACL, DeleteWebACL |
| WAFv2 | GetSampledRequests |
| CloudWatch | GetMetricStatistics |

### WAF Scope Requirement

For CloudFront:

```text
Scope = CLOUDFRONT
Region = us-east-1
```

### WAF Association Requirement

For CloudFront, attach the WAFv2 web ACL ARN through the CloudFront distribution's `WebACLId`.

Do not use the regional WAFv2 `associate-web-acl` command for this distribution.

### Safety Requirements

- Use a dedicated AWS sandbox.
- Never test a false-positive rule against production customers.
- Create a separate CloudFront distribution.
- Create a dedicated WAF web ACL.
- Use synthetic test request headers.
- Keep S3 Block Public Access enabled.
- Never publish AWS credentials.
- Keep sampled requests private.
- Avoid making the entire S3 bucket public.
- Delete temporary resources after testing.

### Important Pricing Note

AWS WAF and CloudFront can incur charges.

The availability of certain security capabilities and the ability to detach WAF depend on the distribution's pricing arrangement.

This lab assumes a distribution configuration that permits the WAF association to be removed during cleanup.

---

## 10. Prepare WSL2 Ubuntu

Update package information.

```bash
sudo apt update
```

Install required utilities.

```bash
sudo apt install -y \
  curl \
  jq \
  python3 \
  git \
  coreutils
```

Verify:

```bash
aws --version
curl --version
jq --version
python3 --version
```

Verify AWS authentication.

```bash
aws sts get-caller-identity
```

Configure AWS variables.

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
```

Get the AWS account ID.

```bash
export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)
```

Verify:

```bash
echo "Region: $AWS_REGION"
echo "Account: $ACCOUNT_ID"
```

---

## 11. Configure Lab Directory and Environment Variables

Navigate to the repository root.

```bash
cd ~/aws-cloudfront-troubleshooting-labs
```

Create the lab directory.

```bash
mkdir -p 09-cloudfront-waf-blocking-legitimate-traffic

cd 09-cloudfront-waf-blocking-legitimate-traffic
```

Create working directories.

```bash
mkdir -p site configs evidence
```

### Configure Variables

```bash
export INCIDENT_ID="INC-CF-009"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf009-waf-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf009-oac-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export WAF_NAME="cf009-waf-${LAB_SUFFIX}"

export RULE_NAME="IncorrectlyBlockTrustedCustomers"

export WAF_METRIC="CF009WebACL${LAB_SUFFIX}"

export RULE_METRIC="CF009FalsePositive${LAB_SUFFIX}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

export TEST_HEADER="x-client-tier"

export LEGITIMATE_VALUE="trusted-customer"

export BLOCKED_VALUE="known-bad-client"
```

### Understand the Test Values

| Variable | Value |
|---|---|
| Header | x-client-tier |
| Legitimate value | trusted-customer |
| Synthetic blocked value | known-bad-client |
| Default WAF action | Allow |
| Faulty rule action | Block |

These values are synthetic testing markers.

They are not reliable production security indicators.

### Create `.gitignore`

```bash
cat > .gitignore <<'EOF'
# Investigation evidence
evidence/

# Generated AWS configurations
configs/

# Resource identifiers
lab09-resources.env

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

### Create Environment Helper

```bash
cat > lab09-tools.sh <<'BASH'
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
BASH
```

Load the helper.

```bash
source ./lab09-tools.sh
```

Save the environment.

```bash
save_lab_env
chmod 600 lab09-resources.env
```

If using another terminal later:

```bash
cd ~/aws-cloudfront-troubleshooting-labs/09-cloudfront-waf-blocking-legitimate-traffic

source ./lab09-resources.env
source ./lab09-tools.sh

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
  > evidence/public-access.json
```

Inspect:

```bash
jq . evidence/public-access.json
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

### Security Verification

| Setting | Expected |
|---|---|
| BlockPublicAcls | true |
| IgnorePublicAcls | true |
| BlockPublicPolicy | true |
| RestrictPublicBuckets | true |
| Anonymous S3 access | Denied |

---

## 13. Create and Upload the Sample Website

Create the sample website.

```bash
cat > site/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront WAF Lab 09</title>
</head>
<body>
    <h1>CloudFront WAF Lab 09</h1>
    <p>Private S3 origin is healthy.</p>
    <p>A legitimate customer should be allowed.</p>
</body>
</html>
EOF
```

Verify:

```bash
cat site/index.html
```

### Upload to S3

```bash
aws s3 cp site/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html" \
  --cache-control "no-store"
```

### Verify Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-object.json
```

Inspect:

```bash
jq '{
  ContentType,
  ContentLength,
  CacheControl,
  ETag
}' evidence/s3-object.json
```

### Verify Direct S3 Access Is Blocked

```bash
curl -sS \
  -o /dev/null \
  -w 'Direct S3 HTTP %{http_code}\n' \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
Direct S3 HTTP 403
```

This result is correct because the origin is private.

---

## 14. Create CloudFront Origin Access Control

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 09 CloudFront WAF False Positive",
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
jq '.OriginAccessControl.OriginAccessControlConfig | {
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-baseline.json
```

Expected values:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

---

## 15. Create the CloudFront Distribution

Initially, the CloudFront distribution will not have the lab WAF web ACL attached.

This allows us to establish a healthy baseline.

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf009-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 09 CloudFront WAF Blocking Legitimate Traffic",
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

    WebACLId: "",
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
```

Save identifiers.

```bash
save_lab_env
```

Verify:

```bash
echo "Distribution: $DIST_ID"
echo "CloudFront Domain: $CF_DOMAIN"
echo "Distribution ARN: $DIST_ARN"
echo "OAC ID: $OAC_ID"
```

### Distribution Configuration

| Setting | Value |
|---|---|
| Origin | Private S3 |
| Origin authentication | OAC |
| Viewer protocol | Redirect to HTTPS |
| Cache policy | CachingDisabled |
| Default root object | index.html |
| WAF association | None initially |
| Allowed methods | GET, HEAD |

---

## 16. Configure the S3 Bucket Policy

CloudFront requires permission to read objects from the private S3 bucket.

### Step 1 — Generate Bucket Policy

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

### Step 2 — Apply Bucket Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

### Step 3 — Verify Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy.json
```

### Step 4 — Verify Distribution ARN

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/bucket-policy.json
```

Compare:

```bash
echo "$DIST_ARN"
```

The values should match.

### Bucket Policy Explanation

| Component | Purpose |
|---|---|
| CloudFront service principal | Authorize CloudFront |
| s3:GetObject | Retrieve objects |
| AWS:SourceArn | Limit permission to intended distribution |
| OAC | Authenticate origin requests |
| Block Public Access | Keep S3 private |

---

## 17. Establish the Healthy HTTP 200 Baseline

### Step 1 — Wait for CloudFront Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 2 — Verify Distribution Status

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{
    Id:Id,
    Status:Status,
    Enabled:DistributionConfig.Enabled,
    Domain:DomainName
  }' \
  --output json
```

Expected:

```text
Status = Deployed
Enabled = true
```

### Step 3 — Test Normal Customer

```bash
curl -sS \
  -D evidence/healthy-normal-headers.txt \
  -o evidence/healthy-normal-body.html \
  -w 'Normal request HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Normal request HTTP 200
```

### Step 4 — Test Legitimate Customer Header

```bash
curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -D evidence/healthy-customer-headers.txt \
  -o evidence/healthy-customer-body.html \
  -w 'Legitimate customer HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Legitimate customer HTTP 200
```

### Step 5 — Inspect the HTML

```bash
grep "CloudFront WAF Lab 09" \
  evidence/healthy-customer-body.html
```

Expected:

```html
<h1>CloudFront WAF Lab 09</h1>
```

### Step 6 — Verify WAF Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.WebACLId' \
  --output text
```

Expected: No lab WAF ARN is attached.

### Step 7 — Save Baseline Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

### Healthy Baseline Matrix

| Component | Expected |
|---|---|
| CloudFront | Deployed |
| OAC | Enabled |
| S3 object | Present |
| Bucket policy | Correct |
| Normal customer | 200 |
| Legitimate customer | 200 |
| Lab WAF association | None |

**Do not continue until the legitimate request returns HTTP 200.**

If the distribution has an automatically managed WAF association due to its pricing plan, investigate that configuration before attempting to replace it.

---

## 18. Create the Faulty AWS WAF Web ACL

We will create a web ACL containing one deliberately incorrect custom rule.

### Step 1 — Encode the Legitimate Test Value

AWS CLI JSON represents WAF byte-match search strings using Base64 encoding.

```bash
export LEGITIMATE_VALUE_B64=$(printf '%s' \
  "$LEGITIMATE_VALUE" | base64 -w0)
```

Verify:

```bash
echo "$LEGITIMATE_VALUE_B64"
```

### Step 2 — Generate Web ACL Configuration

```bash
jq -n \
  --arg name "$WAF_NAME" \
  --arg rule "$RULE_NAME" \
  --arg aclMetric "$WAF_METRIC" \
  --arg ruleMetric "$RULE_METRIC" \
  --arg header "$TEST_HEADER" \
  --arg encoded "$LEGITIMATE_VALUE_B64" '{
    Name: $name,
    Scope: "CLOUDFRONT",

    Description: "Lab 09 simulated WAF false positive",

    DefaultAction: {
      Allow: {}
    },

    Rules: [{
      Name: $rule,
      Priority: 0,

      Statement: {
        ByteMatchStatement: {
          SearchString: $encoded,

          FieldToMatch: {
            SingleHeader: {
              Name: $header
            }
          },

          TextTransformations: [{
            Priority: 0,
            Type: "NONE"
          }],

          PositionalConstraint: "EXACTLY"
        }
      },

      Action: {
        Block: {}
      },

      VisibilityConfig: {
        SampledRequestsEnabled: true,
        CloudWatchMetricsEnabled: true,
        MetricName: $ruleMetric
      }
    }],

    VisibilityConfig: {
      SampledRequestsEnabled: true,
      CloudWatchMetricsEnabled: true,
      MetricName: $aclMetric
    }
  }' > configs/waf-faulty.json
```

### Step 3 — Validate JSON

```bash
jq empty configs/waf-faulty.json
```

### Step 4 — Inspect the Rule

```bash
jq '.Rules[0] | {
  Name,
  Priority,
  Statement,
  Action,
  VisibilityConfig
}' configs/waf-faulty.json
```

### Faulty Rule Configuration

| Setting | Value |
|---|---|
| Rule name | IncorrectlyBlockTrustedCustomers |
| Rule priority | 0 |
| Statement | ByteMatchStatement |
| Header inspected | x-client-tier |
| Search value | trusted-customer |
| Match constraint | EXACTLY |
| Rule action | Block |
| Default web ACL action | Allow |
| Sampled requests | Enabled |
| CloudWatch metrics | Enabled |

### Important

The rule intentionally blocks a legitimate test customer.

It exists only to reproduce a WAF false-positive incident in a controlled environment.

---

## 19. Create and Attach AWS WAF to CloudFront

### Step 1 — Create Web ACL

```bash
aws wafv2 create-web-acl \
  --cli-input-json file://configs/waf-faulty.json \
  --region us-east-1 \
  > evidence/waf-created.json
```

### Step 2 — Extract WAF Identifiers

```bash
export WAF_ID=$(jq -r \
  '.Summary.Id' \
  evidence/waf-created.json)

export WAF_ARN=$(jq -r \
  '.Summary.ARN' \
  evidence/waf-created.json)
```

Save identifiers:

```bash
save_lab_env
```

### Step 3 — Verify Web ACL

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-baseline.json
```

### Step 4 — Inspect Rule Action

```bash
jq '.WebACL.Rules[] | {
  Name,
  Action
}' evidence/waf-baseline.json
```

Expected:

```json
{
  "Name": "IncorrectlyBlockTrustedCustomers",
  "Action": {
    "Block": {}
  }
}
```

### Step 5 — Retrieve Current Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-waf.json
```

### Step 6 — Extract Distribution ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' \
  evidence/distribution-before-waf.json)
```

### Step 7 — Generate WAF-Enabled Configuration

```bash
jq \
  --arg arn "$WAF_ARN" '
    .DistributionConfig
    | .WebACLId = $arn
  ' evidence/distribution-before-waf.json \
  > configs/distribution-with-waf.json
```

### Step 8 — Attach WAF to CloudFront

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-with-waf.json \
  > evidence/distribution-waf-update.json
```

### Step 9 — Wait for CloudFront Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 10 — Verify Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.WebACLId' \
  --output text
```

Expected: The value matches `$WAF_ARN`.

### Step 11 — Record Incident Start

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-start.txt
```

### Important

WAF configuration changes can take time to propagate.

If a newly created web ACL is not immediately available for association, inspect the error, retrieve a fresh CloudFront ETag, and retry after the service configuration becomes available.

---

## 20. Fault Injection — Reproduce HTTP 403

The faulty WAF web ACL is now attached to CloudFront.

### Test 1 — Normal Customer

```bash
curl -sS \
  -D evidence/normal-after-waf-headers.txt \
  -o evidence/normal-after-waf-body.html \
  -w 'Normal request HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Normal request HTTP 200
```

### Test 2 — Legitimate Customer

```bash
curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -D evidence/fault-headers.txt \
  -o evidence/fault-body.html \
  -w 'Legitimate customer HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Legitimate customer HTTP 403
```

### Test 3 — Inspect Response Headers

```bash
cat evidence/fault-headers.txt
```

Common headers may include:

```text
HTTP/2 403
x-cache: Error from cloudfront
via: ...
x-amz-cf-id: ...
```

The actual response varies.

### Test 4 — Inspect Error Body

```bash
cat evidence/fault-body.html
```

The response may contain an AWS WAF or CloudFront-generated error page.

### Test 5 — Verify Normal Requests Still Work

```bash
curl -sS \
  -o /dev/null \
  -w 'Normal customer HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/"
```

Expected:

```text
Normal customer HTTP 200
```

### Test 6 — Record Failure Status

```bash
export FAILED_STATUS=$(curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

Verify:

```bash
test "$FAILED_STATUS" = "403" \
  && echo "WAF FALSE POSITIVE REPRODUCED"
```

### Test 7 — Repeat Several Times

```bash
for i in {1..5}
do
  curl -sS \
    -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
    -o /dev/null \
    -w "Test ${i}: HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}/index.html"
done
```

### Fault Verification Matrix

| Request | Expected |
|---|---|
| No special header | HTTP 200 |
| trusted-customer | HTTP 403 |
| CloudFront | Deployed |
| WAF | Attached |
| WAF rule action | Block |
| S3 origin | Healthy |

**Do not claim the incident was reproduced unless the actual legitimate customer request returns HTTP 403.**

---

## 21. Investigation — Inspect WAF Rule Configuration

### Investigation 1 — Retrieve Web ACL

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-investigation.json
```

### Investigation 2 — Inspect Rule Actions

```bash
jq '.WebACL.Rules[] | {
  Name,
  Priority,
  Action,
  VisibilityConfig
}' evidence/waf-investigation.json
```

Expected action:

```json
{
  "Block": {}
}
```

### Investigation 3 — Inspect Byte-Match Statement

```bash
jq '.WebACL.Rules[0].Statement.ByteMatchStatement' \
  evidence/waf-investigation.json
```

### Investigation 4 — Decode Search String

```bash
jq -r \
  '.WebACL.Rules[0].Statement.ByteMatchStatement.SearchString' \
  evidence/waf-investigation.json |
base64 -d
```

Expected:

```text
trusted-customer
```

### Investigation 5 — Verify Inspected Header

```bash
jq -r \
  '.WebACL.Rules[0].Statement.ByteMatchStatement.FieldToMatch.SingleHeader.Name' \
  evidence/waf-investigation.json
```

Expected:

```text
x-client-tier
```

### Investigation 6 — Verify Positional Constraint

```bash
jq -r \
  '.WebACL.Rules[0].Statement.ByteMatchStatement.PositionalConstraint' \
  evidence/waf-investigation.json
```

Expected:

```text
EXACTLY
```

### Investigation 7 — Verify Default Action

```bash
jq '.WebACL.DefaultAction' \
  evidence/waf-investigation.json
```

Expected:

```json
{
  "Allow": {}
}
```

### Investigation Conclusion

The rule matches an HTTP header containing the legitimate customer marker and applies Block.

The default action allows requests that do not match the rule.

This explains why some requests receive HTTP 403 while others return HTTP 200.

---

## 22. Investigation — Inspect WAF Sampled Requests

AWS WAF can provide samples of inspected HTTP requests.

Sampled requests help identify which WAF rules matched particular traffic.

**Important:** Sampled requests are not a complete record of every request. They cover a limited recent time window and may not immediately include low-volume test traffic.

### Step 1 — Generate Test Traffic

```bash
for i in {1..10}
do
  curl -sS \
    -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
    -o /dev/null \
    -w "Request ${i}: HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}/index.html"
done
```

### Step 2 — Configure Time Window

```bash
export START_TIME=$(date -u -d '30 minutes ago' \
  '+%Y-%m-%dT%H:%M:%SZ')

export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

### Step 3 — Retrieve Sampled Requests

```bash
aws wafv2 get-sampled-requests \
  --web-acl-arn "$WAF_ARN" \
  --rule-metric-name "$RULE_METRIC" \
  --scope CLOUDFRONT \
  --time-window "StartTime=$START_TIME,EndTime=$END_TIME" \
  --max-items 100 \
  --region us-east-1 \
  > evidence/waf-blocked-samples.json
```

### Step 4 — Inspect Actions

```bash
jq '.SampledRequests[] | {
  Action,
  Timestamp,
  HTTPRequest
}' evidence/waf-blocked-samples.json
```

Expected action if the faulty requests were sampled:

```text
BLOCK
```

### Step 5 — Inspect Request Headers

```bash
jq '.SampledRequests[].HTTPRequest.Headers' \
  evidence/waf-blocked-samples.json
```

Look for:

```text
x-client-tier: trusted-customer
```

### Step 6 — Inspect Request Path and Client IP

```bash
jq '[.SampledRequests[] | {
  Action,
  ClientIP: .HTTPRequest.ClientIP,
  URI: .HTTPRequest.URI
}]' evidence/waf-blocked-samples.json
```

### Investigation Findings

| Evidence | Meaning |
|---|---|
| Action BLOCK | WAF blocked request |
| Rule metric | Identifies matching rule |
| Request URI | Identifies affected application path |
| Header | Helps explain why rule matched |
| Client IP | Helps investigate affected traffic |
| Timestamp | Correlates with incident window |

### Privacy and Security

Sampled requests can contain IP addresses, headers, and other customer request information.

Do not commit raw sampled-request data to public GitHub repositories.

This lab excludes `evidence/` using `.gitignore`.

---

## 23. Investigation — CloudWatch Metrics and Origin Health

### Part A — Investigate WAF Metrics

AWS WAF publishes metrics under:

```text
AWS/WAFV2
```

### Step 1 — Retrieve BlockedRequests

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/WAFV2 \
  --metric-name BlockedRequests \
  --dimensions \
    Name=WebACL,Value="$WAF_METRIC" \
    Name=Rule,Value="$RULE_METRIC" \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Sum \
  --region us-east-1 \
  > evidence/waf-blocked-metrics.json
```

### Step 2 — Inspect Metrics

```bash
jq '.Datapoints' \
  evidence/waf-blocked-metrics.json
```

### Step 3 — Inspect Metric Configuration

```bash
jq '.WebACL.Rules[0].VisibilityConfig' \
  evidence/waf-investigation.json
```

Verify:

```text
CloudWatchMetricsEnabled = true
SampledRequestsEnabled = true
```

### Key Metrics

| Metric | Purpose |
|---|---|
| AllowedRequests | Count of allowed requests |
| BlockedRequests | Count of blocked requests |
| CountedRequests | Count of requests matching Count rules |
| CaptchaRequests | CAPTCHA-related requests |
| ChallengeRequests | Challenge-related requests |

CloudWatch metrics may take several minutes to appear.

### Part B — Rule Out Origin Failures

### Step 4 — Verify S3 Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/object-investigation.json
```

### Step 5 — Verify Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-investigation.json
```

### Step 6 — Verify OAC Signing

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

### Step 7 — Verify WAF Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.WebACLId' \
  --output text
```

Expected: Your WAF ARN.

### Step 8 — Verify Normal Application Requests

```bash
curl -sS \
  -o /dev/null \
  -w 'Normal request HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Normal request HTTP 200
```

### Final Investigation Matrix

| Component | Finding | Status |
|---|---|---|
| CloudFront | Deployed | Healthy |
| S3 object | Exists | Healthy |
| Bucket policy | Correct | Healthy |
| OAC | Signing enabled | Healthy |
| WAF association | Active | Expected |
| Default WAF action | Allow | Correct |
| Custom WAF rule | Block | Fault |
| Legitimate request | 403 | Failed |
| Normal request | 200 | Healthy |

---

## 24. Root Cause Analysis — Five Whys

### Why 1 — Why did legitimate customers receive HTTP 403?

AWS WAF blocked their requests.

### Why 2 — Why did WAF block those requests?

The requests matched a custom rule using the Block action.

### Why 3 — Why did the requests match?

The rule inspected a header value identifying a legitimate test customer and incorrectly treated it as traffic to block.

### Why 4 — Why was the incorrect rule active?

The simulated security rule was deployed without first validating its effect on representative legitimate traffic.

### Why 5 — How could the incident be prevented?

Use Count mode to test new rules, analyze sampled requests, define appropriate exceptions, and verify legitimate application traffic before enabling Block.

### Five Whys Summary

| Question | Finding |
|---|---|
| Why HTTP 403? | WAF blocked request |
| Why blocked? | Block rule matched |
| Why matched? | Incorrect header condition |
| Why deployed? | Insufficient validation |
| Prevention | Count testing and rule review |

### Root Cause Statement

The CloudFront distribution returned HTTP 403 to legitimate customers because a custom AWS WAF byte-match rule incorrectly matched their requests and applied a terminating Block action.

The private S3 origin remained healthy.

### Contributing Factors

- Incorrect custom rule condition.
- Immediate use of Block instead of Count.
- Missing representative traffic tests.
- Insufficient deployment verification.
- Lack of narrow rule scoping.

### Root Cause Matrix

| Field | Finding |
|---|---|
| Service | AWS WAF |
| Failure type | False positive |
| Trigger | Faulty web ACL association |
| Rule | IncorrectlyBlockTrustedCustomers |
| Match | trusted-customer |
| Action | Block |
| HTTP response | 403 |
| Immediate mitigation | Count |
| Permanent remediation | Corrected Block rule |

---

## 25. Immediate Remediation — Change Block to Count

We will temporarily change the faulty WAF rule to Count.

This allows us to observe the rule's matches without having that rule block the traffic.

### Step 1 — Retrieve Current Web ACL

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-before-remediation.json
```

### Step 2 — Generate Count Configuration

```bash
jq \
  --arg rule "$RULE_NAME" '
    . as $root
    | {
        Name: $root.WebACL.Name,
        Id: $root.WebACL.Id,
        Scope: "CLOUDFRONT",
        LockToken: $root.LockToken,
        Description: ($root.WebACL.Description // ""),
        DefaultAction: $root.WebACL.DefaultAction,
        VisibilityConfig: $root.WebACL.VisibilityConfig,

        Rules: (
          $root.WebACL.Rules
          | map(
              if .Name == $rule
              then .Action = {"Count": {}}
              else .
              end
            )
        )
      }
  ' evidence/waf-before-remediation.json \
  > configs/waf-count.json
```

### Step 3 — Inspect Count Action

```bash
jq '.Rules[] | {
  Name,
  Action
}' configs/waf-count.json
```

Expected:

```json
{
  "Name": "IncorrectlyBlockTrustedCustomers",
  "Action": {
    "Count": {}
  }
}
```

### Step 4 — Update WAF

```bash
aws wafv2 update-web-acl \
  --cli-input-json file://configs/waf-count.json \
  --region us-east-1 \
  > evidence/waf-count-update.json
```

### Step 5 — Verify Current Rule

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-count-actual.json
```

Inspect:

```bash
jq '.WebACL.Rules[0].Action' \
  evidence/waf-count-actual.json
```

Expected:

```json
{
  "Count": {}
}
```

### Step 6 — Retest Legitimate Request

```bash
curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -D evidence/count-headers.txt \
  -o evidence/count-body.html \
  -w 'HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected after WAF propagation:

```text
HTTP 200
```

### Step 7 — Verify Website Content

```bash
grep "CloudFront WAF Lab 09" \
  evidence/count-body.html
```

### Step 8 — Retrieve Count Metrics

```bash
export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/WAFV2 \
  --metric-name CountedRequests \
  --dimensions \
    Name=WebACL,Value="$WAF_METRIC" \
    Name=Rule,Value="$RULE_METRIC" \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Sum \
  --region us-east-1 \
  > evidence/waf-count-metrics.json
```

Inspect:

```bash
jq '.Datapoints' \
  evidence/waf-count-metrics.json
```

### Important WAF Update Requirement

AWS WAF uses optimistic locking.

When updating a web ACL, retrieve its current LockToken.

A stale lock token may result in:

```text
WAFOptimisticLockException
```

This means another update occurred or the token is no longer current.

Retrieve the latest web ACL configuration and repeat the update using a fresh lock token.

### Important Production Limitation

`UpdateWebACL` replaces the supplied mutable web ACL configuration.

The generated example is appropriate for this dedicated lab ACL.

For a production ACL with managed rule groups, custom response bodies, token domains, or other advanced settings, preserve all required existing configuration fields during updates.

### Immediate Recovery Matrix

| Component | Before | After |
|---|---|---|
| WAF rule action | Block | Count |
| Legitimate request | 403 | 200 |
| Rule matching | Active | Active |
| Request blocked by rule | Yes | No |
| Origin | Healthy | Healthy |

**Count mode is a temporary mitigation, not automatically a permanent security solution.**

---

## 26. Permanent Remediation — Correct the Rule

We will fix the simulated rule's matching condition and restore Block.

Instead of matching:

```text
trusted-customer
```

The corrected lab rule will match:

```text
known-bad-client
```

This is a synthetic demonstration of narrowing the rule, not a recommended real-world attacker-identification method.

### Step 1 — Encode Corrected Test Value

```bash
export BLOCKED_VALUE_B64=$(printf '%s' \
  "$BLOCKED_VALUE" | base64 -w0)
```

### Step 2 — Retrieve Current Web ACL

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-before-permanent-fix.json
```

### Step 3 — Generate Corrected Configuration

```bash
jq \
  --arg rule "$RULE_NAME" \
  --arg encoded "$BLOCKED_VALUE_B64" '
    . as $root
    | {
        Name: $root.WebACL.Name,
        Id: $root.WebACL.Id,
        Scope: "CLOUDFRONT",
        LockToken: $root.LockToken,
        Description: ($root.WebACL.Description // ""),
        DefaultAction: $root.WebACL.DefaultAction,
        VisibilityConfig: $root.WebACL.VisibilityConfig,

        Rules: (
          $root.WebACL.Rules
          | map(
              if .Name == $rule
              then
                .Action = {"Block": {}}
                | .Statement.ByteMatchStatement.SearchString = $encoded
              else .
              end
            )
        )
      }
  ' evidence/waf-before-permanent-fix.json \
  > configs/waf-corrected.json
```

### Step 4 — Inspect the Corrected Rule

```bash
jq '.Rules[0] | {
  Name,
  Statement,
  Action
}' configs/waf-corrected.json
```

### Step 5 — Apply the Corrected Web ACL

```bash
aws wafv2 update-web-acl \
  --cli-input-json file://configs/waf-corrected.json \
  --region us-east-1 \
  > evidence/waf-corrected-update.json
```

### Step 6 — Retrieve the Updated Rule

```bash
aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  > evidence/waf-corrected-actual.json
```

### Step 7 — Verify Search String

```bash
jq -r \
  '.WebACL.Rules[0].Statement.ByteMatchStatement.SearchString' \
  evidence/waf-corrected-actual.json |
base64 -d
```

Expected:

```text
known-bad-client
```

### Step 8 — Verify Block Action

```bash
jq '.WebACL.Rules[0].Action' \
  evidence/waf-corrected-actual.json
```

Expected:

```json
{
  "Block": {}
}
```

### Step 9 — Verify Legitimate Customer

```bash
curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -o evidence/legitimate-recovered.html \
  -w 'Legitimate customer HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Legitimate customer HTTP 200
```

### Step 10 — Verify Synthetic Blocked Request

```bash
curl -sS \
  -H "${TEST_HEADER}: ${BLOCKED_VALUE}" \
  -o evidence/synthetic-blocked.html \
  -w 'Synthetic blocked request HTTP %{http_code}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
Synthetic blocked request HTTP 403
```

Allow WAF propagation if the results are inconsistent immediately after updating the rule.

### Final Remediation Comparison

| Request | Faulty Block | Count Mitigation | Corrected Block |
|---|---|---|---|
| Normal customer | 200 | 200 | 200 |
| trusted-customer | 403 | 200 | 200 |
| known-bad-client | 200 | 200 | 403 |
| False positive | Yes | Mitigated | Corrected |

### Production Security Principle

In production, correct a false-positive rule using reliable request characteristics, validated application behavior, and narrowly scoped exceptions.

Do not rely on client-controlled headers as proof that a user is legitimate or malicious.

---

## 27. Final Verification, Incident Evidence, and Monitoring

### Verification 1 — Normal Customer

```bash
export NORMAL_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

### Verification 2 — Legitimate Customer

```bash
export RECOVERED_STATUS=$(curl -sS \
  -H "${TEST_HEADER}: ${LEGITIMATE_VALUE}" \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

### Verification 3 — Synthetic Blocked Client

```bash
export BLOCKED_STATUS=$(curl -sS \
  -H "${TEST_HEADER}: ${BLOCKED_VALUE}" \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

### Verification 4 — Compare Results

```bash
printf '%-30s %s\n' \
  "Normal customer:" "$NORMAL_STATUS" \
  "Legitimate customer:" "$RECOVERED_STATUS" \
  "Synthetic blocked request:" "$BLOCKED_STATUS"
```

Expected:

```text
Normal customer:              200
Legitimate customer:          200
Synthetic blocked request:    403
```

### Verification 5 — Confirm Expected Status Codes

```bash
if [[ "$NORMAL_STATUS" == "200" \
   && "$RECOVERED_STATUS" == "200" \
   && "$BLOCKED_STATUS" == "403" ]]
then
  echo "WAF FALSE POSITIVE REMEDIATION VERIFIED"
else
  echo "VERIFICATION FAILED - INVESTIGATE ACTUAL RESPONSES"
fi
```

### Verification 6 — Record Recovery Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-recovery.txt
```

### Verification 7 — Generate Incident Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg distribution "$DIST_ID" \
  --arg webacl "$WAF_ARN" \
  --arg rule "$RULE_NAME" \
  --arg normal "$NORMAL_STATUS" \
  --arg recovered "$RECOVERED_STATUS" \
  --arg blocked "$BLOCKED_STATUS" '{
    IncidentId: $incident,
    Scenario: "CloudFront WAF Blocking Legitimate Traffic",
    DistributionId: $distribution,
    WebACLArn: $webacl,
    FaultyRule: $rule,
    RootCause: "Incorrect WAF rule match condition",
    OriginalAction: "Block",
    TemporaryMitigation: "Count",
    PermanentRemediation: "Correct match condition and restore Block",
    NormalHTTPStatus: $normal,
    LegitimateHTTPStatus: $recovered,
    SyntheticBlockedHTTPStatus: $blocked
  }' > evidence/incident-summary.json
```

Inspect:

```bash
jq . evidence/incident-summary.json
```

### Verification 8 — Confirm WAF Association

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.WebACLId' \
  --output text
```

Expected: Your `$WAF_ARN`.

### Verification 9 — Confirm S3 Remains Private

```bash
curl -sS \
  -o /dev/null \
  -w 'Direct S3 HTTP %{http_code}\n' \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
Direct S3 HTTP 403
```

### Verification 10 — Review WAF Metrics

Set a recent monitoring window.

```bash
export START_TIME=$(date -u -d '60 minutes ago' \
  '+%Y-%m-%dT%H:%M:%SZ')

export END_TIME=$(date -u \
  '+%Y-%m-%dT%H:%M:%SZ')
```

Retrieve BlockedRequests:

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/WAFV2 \
  --metric-name BlockedRequests \
  --dimensions \
    Name=WebACL,Value="$WAF_METRIC" \
    Name=Rule,Value="$RULE_METRIC" \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Sum \
  --region us-east-1 \
  > evidence/final-blocked-metrics.json
```

Retrieve CountedRequests:

```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/WAFV2 \
  --metric-name CountedRequests \
  --dimensions \
    Name=WebACL,Value="$WAF_METRIC" \
    Name=Rule,Value="$RULE_METRIC" \
  --start-time "$START_TIME" \
  --end-time "$END_TIME" \
  --period 60 \
  --statistics Sum \
  --region us-east-1 \
  > evidence/final-counted-metrics.json
```

### Final Recovery Matrix

| Component | During Incident | After Remediation |
|---|---|---|
| CloudFront | Healthy | Healthy |
| S3 origin | Healthy | Healthy |
| OAC | Enabled | Enabled |
| WAF | Attached | Attached |
| Legitimate customer | 403 | 200 |
| Synthetic blocked request | 200 | 403 |
| Rule condition | Incorrect | Corrected |
| Rule action | Block | Block |
| Incident | Active | Resolved after verification |

---

## 28. Cloud Security, Prevention, Cost Management, and Cleanup

### 28.1 Cloud Security Considerations

AWS WAF false positives should be investigated without unnecessarily reducing application protection.

Avoid:

- Removing the entire web ACL as the first troubleshooting action.
- Disabling all managed rule groups.
- Creating broad unconditional Allow rules.
- Making the S3 origin public.
- Removing OAC.
- Ignoring sampled-request evidence.
- Trusting client-controlled request headers as security identities.
- Modifying unrelated production rules.
- Committing sampled requests containing sensitive information.
- Leaving temporary WAF resources deployed.

### 28.2 Production WAF False-Positive Remediation

| Method | Appropriate Use | Consideration |
|---|---|---|
| Count mode | Test a suspicious rule | Rule no longer blocks |
| Narrow match | Reduce incorrect matches | Requires careful validation |
| Scope-down statement | Limit rule evaluation | Verify coverage |
| Managed subrule override | Address specific managed-rule issue | Reduces that subrule's enforcement |
| Narrow exception | Allow known legitimate workflow | Avoid broad bypasses |
| Rule removal | Last-resort corrective action | Removes protection |

### 28.3 Recommended Production Workflow

1. Identify affected customer requests.
2. Capture response status and request details.
3. Confirm the traffic is legitimate.
4. Retrieve matching WAF rules.
5. Review sampled requests or WAF logs.
6. Check BlockedRequests metrics.
7. Verify application origin health.
8. Temporarily switch the affected rule to Count if appropriate.
9. Confirm customer recovery.
10. Correct the actual matching condition.
11. Restore selective blocking.
12. Continue monitoring false-positive rates.

### 28.4 Cloud Security Controls

| Control | Purpose |
|---|---|
| AWS WAF | Filter unwanted HTTP/HTTPS traffic |
| CloudFront | Secure global content distribution |
| OAC | Authenticate private origin requests |
| S3 Block Public Access | Prevent public origin exposure |
| AWS:SourceArn | Restrict S3 access to distribution |
| IAM least privilege | Restrict configuration changes |
| CloudTrail | Audit management operations |
| CloudWatch | Monitor rule actions |
| Sampled requests | Investigate matching behavior |
| Change management | Reduce misconfigured security deployments |

### 28.5 Cost Management

| Resource | Potential Cost |
|---|---|
| WAF web ACL | Depends on pricing plan |
| WAF rules | Depends on pricing plan |
| WAF inspected requests | Depends on pricing plan |
| CloudFront | Requests and data transfer |
| S3 | Storage and requests |
| OAC | No separate OAC charge |
| CloudWatch | Additional metrics or monitoring where applicable |
| WAF logging | Optional logging and storage charges |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

Under WAF pay-as-you-go pricing, charges can depend on web ACLs, rules, and request volume.

CloudFront pricing plans can include different WAF arrangements.

Check current AWS pricing before running the lab.

### 28.6 Cleanup — Restore Environment

```bash
cd ~/aws-cloudfront-troubleshooting-labs/09-cloudfront-waf-blocking-legitimate-traffic

source ./lab09-resources.env
source ./lab09-tools.sh

export AWS_PAGER=""
```

### 28.7 Verify Resource Identifiers

```bash
echo "Distribution: $DIST_ID"
echo "WAF: $WAF_ARN"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Verify:

- Bucket starts with `cf009-waf-`.
- WAF name starts with `cf009-waf-`.
- Distribution belongs to Lab 09.
- OAC belongs to Lab 09.

**Never delete resources based only on similar names.**

### 28.8 Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

### 28.9 Extract Distribution ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' \
  evidence/distribution-before-cleanup.json)
```

### 28.10 Detach WAF and Disable CloudFront

Generate the cleanup configuration.

```bash
jq '
  .DistributionConfig
  | .WebACLId = ""
  | .Enabled = false
' evidence/distribution-before-cleanup.json \
  > configs/distribution-disabled.json
```

Apply:

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-disabled.json \
  > evidence/distribution-disabled.json
```

**Note:** Certain CloudFront pricing plans require a WAF association. If AWS prevents detachment, do not force changes to unrelated resources. Follow the applicable CloudFront plan or distribution deletion workflow.

### 28.11 Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### 28.12 Verify WAF Is Detached

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.WebACLId' \
  --output text
```

Expected: Empty or `None`.

### 28.13 Verify Distribution Is Disabled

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

### 28.14 Delete CloudFront Distribution

Retrieve the latest ETag.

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

### 28.15 Verify Distribution Deletion

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID'].Id"
```

Expected when no longer listed:

```json
[]
```

### 28.16 Verify WAF Has No Remaining Associations

```bash
aws cloudfront list-distributions-by-web-acl-id \
  --web-acl-id "$WAF_ARN" \
  --output json \
  > evidence/waf-associations-before-delete.json
```

Inspect:

```bash
jq . evidence/waf-associations-before-delete.json
```

Confirm that no distribution still references this web ACL.

### 28.17 Retrieve WAF Lock Token

```bash
export WAF_LOCK_TOKEN=$(aws wafv2 get-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --region us-east-1 \
  --query LockToken \
  --output text)
```

### 28.18 Delete AWS WAF Web ACL

```bash
aws wafv2 delete-web-acl \
  --name "$WAF_NAME" \
  --scope CLOUDFRONT \
  --id "$WAF_ID" \
  --lock-token "$WAF_LOCK_TOKEN" \
  --region us-east-1
```

If AWS reports that the ACL is still associated, investigate remaining associations and allow service propagation before retrying.

### 28.19 Verify WAF Deletion

```bash
aws wafv2 list-web-acls \
  --scope CLOUDFRONT \
  --region us-east-1 \
  --query "WebACLs[?Id=='$WAF_ID']"
```

Expected:

```json
[]
```

### 28.20 Delete Origin Access Control

Retrieve OAC ETag:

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

### 28.21 Delete S3 Objects

Review:

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

Delete:

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 28.22 Delete Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 28.23 Delete S3 Bucket

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

### 28.24 Verify S3 Deletion

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: The bucket is no longer accessible.

This cleanup assumes S3 Versioning was not enabled.

### Final Cleanup Matrix

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| WAF association | Removed |
| AWS WAF web ACL | Deleted |
| CloudFront OAC | Deleted |
| S3 objects | Deleted |
| S3 bucket policy | Removed |
| S3 bucket | Deleted |
| Production infrastructure | Unchanged |
| Local evidence | Retained privately |
| Generated AWS configuration | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What is AWS WAF?

AWS WAF is a web application firewall that inspects HTTP and HTTPS requests and applies actions based on configured security rules.

### Question 2 — What is a WAF false positive?

A false positive occurs when a legitimate request incorrectly matches a security rule and receives an unwanted action.

### Question 3 — Why did CloudFront return HTTP 403 in this lab?

A custom AWS WAF rule incorrectly matched a legitimate customer request and applied Block.

### Question 4 — What is a web ACL?

A web ACL is a collection of rules and a default action used to evaluate web requests.

### Question 5 — What is the difference between Block and Count?

Block terminates a matching request.

Count records the match and permits evaluation to continue.

### Question 6 — Why is Count mode useful?

It allows engineers to test rule matching behavior without having that rule block legitimate traffic.

### Question 7 — What is a terminating WAF action?

An action that stops additional rule evaluation for the request.

Block and Allow are terminating actions.

### Question 8 — What happens if no WAF rule matches?

AWS WAF applies the web ACL's default action.

### Question 9 — What is a byte-match statement?

A rule condition that compares a selected request component against a specified byte string.

### Question 10 — Why is us-east-1 required for CloudFront-scoped WAF?

CloudFront-scoped WAFv2 resources are managed through the US East (N. Virginia) endpoint.

### Question 11 — How do you associate WAF with CloudFront?

Update the CloudFront distribution's `WebACLId` with the WAFv2 web ACL ARN.

### Question 12 — What is a WAF lock token?

A token used for optimistic locking when updating or deleting a WAF resource.

### Question 13 — What is WAFOptimisticLockException?

It indicates that the provided lock token is no longer current or conflicts with another update.

### Question 14 — How do you identify which WAF rule blocked a request?

Inspect WAF sampled requests or configured WAF logs, rule configurations, metric names, and CloudWatch metrics.

### Question 15 — Why should you not disable the entire WAF because one rule blocks legitimate users?

Disabling the entire web ACL can remove unrelated protections.

It is generally safer to investigate and correct the affected rule.

### Question 16 — What is the difference between a custom rule and a managed rule group?

A custom rule is configured by the organization.

A managed rule group contains rules maintained by AWS or another rule provider.

### Question 17 — What are WAF BlockedRequests and CountedRequests?

BlockedRequests measures blocked requests.

CountedRequests measures requests matching Count-mode rules.

### Question 18 — Can AWS WAF block a request before it reaches S3?

Yes.

For a CloudFront-associated WAF web ACL, the viewer request can be blocked before it reaches the origin.

### Question 19 — What are recommended methods for minimizing false positives?

Use Count-mode testing, representative traffic samples, narrow conditions, carefully scoped exceptions, and post-deployment monitoring.

### Question 20 — How would you explain this lab during a Cloud Security Engineering interview?

I created a CloudFront distribution connected to a private Amazon S3 origin using Origin Access Control.

I verified that the website returned HTTP 200 for legitimate requests.

I then created an AWS WAFv2 web ACL containing a deliberately misconfigured custom rule that blocked a known legitimate test request.

After associating the web ACL with CloudFront, the legitimate request returned HTTP 403 while normal requests continued returning HTTP 200.

I investigated the custom WAF rule, its match condition, sampled requests, CloudWatch metrics, the CloudFront WAF association, and S3 origin health.

I identified the WAF false-positive rule as the root cause.

I temporarily changed its action from Block to Count and verified that legitimate requests could reach the application again.

Next, I corrected the rule's matching condition and restored selective blocking.

I confirmed that legitimate traffic returned HTTP 200 while the synthetic blocked request returned HTTP 403.

Finally, I detached and deleted the web ACL and removed all temporary CloudFront, OAC, and S3 resources.

The lab demonstrated AWS WAF troubleshooting, incident investigation, safe mitigation, security-rule tuning, and production-style root cause analysis.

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
├── 06-cloudfront-cache-not-updating/
│   └── README.md
│
├── 07-cloudfront-https-certificate-error/
│   └── README.md
│
├── 08-cloudfront-custom-domain-misconfiguration/
│   └── README.md
│
└── 09-cloudfront-waf-blocking-legitimate-traffic/
    │
    ├── README.md
    ├── .gitignore
    ├── lab09-tools.sh
    │
    ├── site/
    │   └── index.html
    │
    ├── configs/                        # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   ├── waf-faulty.json
    │   ├── distribution-with-waf.json
    │   ├── waf-count.json
    │   ├── waf-corrected.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                       # Local only
    │   ├── public-access.json
    │   ├── s3-object.json
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── bucket-policy.json
    │   ├── healthy-normal-headers.txt
    │   ├── healthy-normal-body.html
    │   ├── healthy-customer-headers.txt
    │   ├── healthy-customer-body.html
    │   ├── waf-created.json
    │   ├── waf-baseline.json
    │   ├── distribution-before-waf.json
    │   ├── distribution-waf-update.json
    │   ├── normal-after-waf-headers.txt
    │   ├── normal-after-waf-body.html
    │   ├── fault-headers.txt
    │   ├── fault-body.html
    │   ├── waf-investigation.json
    │   ├── waf-blocked-samples.json
    │   ├── waf-blocked-metrics.json
    │   ├── object-investigation.json
    │   ├── bucket-policy-investigation.json
    │   ├── waf-before-remediation.json
    │   ├── waf-count-update.json
    │   ├── waf-count-actual.json
    │   ├── count-headers.txt
    │   ├── count-body.html
    │   ├── waf-count-metrics.json
    │   ├── waf-before-permanent-fix.json
    │   ├── waf-corrected-update.json
    │   ├── waf-corrected-actual.json
    │   ├── legitimate-recovered.html
    │   ├── synthetic-blocked.html
    │   ├── incident-summary.json
    │   └── waf-associations-before-delete.json
    │
    └── lab09-resources.env             # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Legitimate User Reports HTTP 403] --> B[Reproduce the Request]
    B --> C[Inspect CloudFront Response]
    C --> D[Verify WAF Association]
    D --> E[Inspect WAF Rules]
    E --> F[Review Sampled Requests]
    F --> G[Check WAF Metrics]
    G --> H[Verify Origin Health]
    H --> I{False Positive Confirmed?}
    I -->|Yes| J[Change Rule to Count]
    I -->|No| K[Continue Investigating Other Causes]
    J --> L[Verify HTTP 200 Recovery]
    L --> M[Correct Rule Match]
    M --> N[Restore Selective Block]
    N --> O[Verify Legitimate 200 and Synthetic 403]
    O --> P[Review Monitoring and Security]
    P --> Q[Clean Up AWS Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CloudFront troubleshooting |
| Cloud Security | AWS WAF rule evaluation |
| Cloud Security | False-positive investigation |
| AWS WAF | Web ACL configuration |
| AWS WAF | Byte-match statements |
| AWS WAF | Block and Count actions |
| AWS WAF | Sampled requests |
| AWS WAF | Rule tuning |
| AWS WAF | Optimistic locking |
| CloudFront | WAF association |
| Amazon S3 | Private origin |
| AWS IAM | Resource-based bucket policy |
| OAC | SigV4 authentication |
| Linux | curl, jq, base64 |
| Bash | Variables and automation |
| AWS CLI | Resource management |
| CloudWatch | WAF metrics |
| Incident Response | Root cause analysis |
| DevSecOps | Security change validation |
| FinOps | Cost-aware cleanup |

### Lessons Learned

- HTTP 403 does not always indicate an S3 permission problem.
- AWS WAF can block a request before it reaches the origin.
- Incorrect security rules can affect legitimate customers.
- AWS WAF Block is terminating.
- AWS WAF Count is nonterminating.
- Count mode helps investigate possible false positives.
- Sampled requests provide useful matching evidence but are not complete logs.
- CloudWatch BlockedRequests helps monitor WAF blocking behavior.
- A WAF web ACL can be healthy while its rule logic is incorrect.
- Rule match conditions must be validated using representative traffic.
- WAF configuration changes require fresh lock tokens.
- CloudFront-scoped WAF uses the `us-east-1` endpoint.
- CloudFront WAFv2 association uses the web ACL ARN.
- Permanent remediation should correct the faulty rule instead of unnecessarily removing all protections.
- Private S3 origin security should remain unchanged.
- Production WAF changes should include deployment verification.
- Temporary AWS resources must be removed after testing.

### Incident Resolution Summary

| Field | Expected Resolution |
|---|---|
| Incident ID | INC-CF-009 |
| Original Symptom | Legitimate customer receives HTTP 403 |
| Failure Layer | AWS WAF |
| Faulty Rule | IncorrectlyBlockTrustedCustomers |
| Root Cause | Incorrect byte-match rule |
| Faulty Action | Block |
| Temporary Mitigation | Count |
| Permanent Remediation | Correct rule condition |
| Legitimate Recovery | HTTP 200 |
| Synthetic Blocked Request | HTTP 403 |
| CloudFront | Healthy |
| S3 Origin | Healthy |
| OAC | Enabled |
| Security Protection | Selective blocking restored |
| Preventive Control | Count-mode testing and monitoring |
| Cleanup | Delete temporary AWS resources |

### Final Outcome

This lab demonstrates how an overly broad or incorrectly configured AWS WAF rule can block legitimate customer requests even when the CloudFront distribution and private S3 origin are functioning correctly.

Successful completion requires establishing a healthy baseline, creating and associating a faulty WAF rule, reproducing an HTTP 403 false positive, inspecting rule and request evidence, applying a temporary Count mitigation, correcting the rule, and verifying both legitimate access and selective blocking.

The troubleshooting methodology applies to production web applications, APIs, managed rule groups, rate-based protections, custom security rules, and CloudFront environments protected by AWS WAF.

---

## Official AWS Documentation

- [AWS WAF Developer Guide](https://docs.aws.amazon.com/waf/latest/developerguide/what-is-aws-waf.html)
- [Using AWS WAF with CloudFront](https://docs.aws.amazon.com/waf/latest/developerguide/cloudfront-features.html)
- [AWS WAF Rule Actions](https://docs.aws.amazon.com/waf/latest/developerguide/waf-rule-action.html)
- [AWS WAF Byte-Match Statements](https://docs.aws.amazon.com/waf/latest/developerguide/waf-rule-statement-type-string-match.html)
- [AWS WAF Web ACLs](https://docs.aws.amazon.com/waf/latest/developerguide/web-acl.html)
- [AWS WAF Sampled Requests](https://docs.aws.amazon.com/waf/latest/developerguide/web-acl-testing-view-sample.html)
- [AWS WAF CloudWatch Metrics](https://docs.aws.amazon.com/waf/latest/developerguide/waf-metrics.html)
- [AWS CLI Create Web ACL](https://docs.aws.amazon.com/cli/latest/reference/wafv2/create-web-acl.html)
- [AWS CLI Update Web ACL](https://docs.aws.amazon.com/cli/latest/reference/wafv2/update-web-acl.html)
- [AWS CLI Get Sampled Requests](https://docs.aws.amazon.com/cli/latest/reference/wafv2/get-sampled-requests.html)
- [AWS CLI Delete Web ACL](https://docs.aws.amazon.com/cli/latest/reference/wafv2/delete-web-acl.html)
- [CloudFront WAF Integration](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/distribution-web-awswaf.html)
- [CloudFront HTTP 403 Troubleshooting](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [Restrict S3 Access Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [AWS WAF Pricing](https://aws.amazon.com/waf/pricing/)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 09 — Amazon CloudFront WAF Blocking Legitimate Traffic**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting