# Lab 08 — Amazon CloudFront Custom Domain Misconfiguration

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `403 Forbidden` error caused by a missing or incorrectly configured custom domain name.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, applications, APIs, and static content through globally distributed edge locations.

Every standard CloudFront distribution receives an automatically generated domain name.

For example:

```text
d123example.cloudfront.net
```

Organizations frequently configure custom domain names so customers can access their applications through addresses such as:

```text
app.example.com
www.example.com
api.example.com
```

To use a custom domain with CloudFront, several components must be configured correctly:

- CloudFront distribution.
- CloudFront alternate domain name (CNAME).
- AWS Certificate Manager (ACM) certificate.
- Certificate Subject Alternative Name (SAN).
- DNS record.
- HTTPS viewer configuration.
- Application origin.

A common production mistake occurs when an engineer configures a DNS record pointing to CloudFront but does not register the requested hostname as an alternate domain name on the distribution.

In this situation, the custom hostname can return:

```http
HTTP/1.1 403 Forbidden
```

Even though:

- The CloudFront distribution is deployed.
- The S3 origin is healthy.
- The requested object exists.
- Origin Access Control works.
- The assigned CloudFront hostname returns HTTP 200.

Common causes of CloudFront custom domain failures include:

- Missing alternate domain name.
- Incorrect CloudFront alias configuration.
- Wrong DNS CNAME target.
- Incorrect Route 53 alias record.
- Certificate missing the custom hostname.
- ACM certificate in the wrong Region.
- ACM certificate not issued.
- Conflicting CloudFront aliases.
- Incorrect HTTP Host header.
- DNS pointing to an unexpected CloudFront distribution.
- HTTPS certificate mismatch.
- DNS propagation delays.
- Incorrect viewer protocol policy.
- Origin authorization failures mistaken for domain errors.

This lab focuses on a **missing CloudFront alternate domain name and HTTP Host-header routing failure**.

It differs from Lab 07, which focused on TLS certificate hostname validation.

The lab creates a private Amazon S3 origin protected by CloudFront Origin Access Control.

A CloudFront distribution is deployed using the assigned CloudFront hostname.

Initially, the website returns HTTP 200.

We then simulate a custom-domain configuration problem using curl to connect to CloudFront while sending an unregistered hostname in the HTTP Host header.

The request is expected to return HTTP 403.

We investigate CloudFront aliases, HTTP response headers, distribution configuration, S3 bucket policies, OAC signing, DNS behavior, and the correct production process for configuring a custom domain.

After investigating the problem, we restore HTTPS enforcement on the lab distribution and verify successful application access through its assigned hostname.

An optional production extension demonstrates how to configure a real custom domain using ACM, CloudFront, and Route 53.

Finally, all temporary AWS resources are safely deleted.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-008 |
| Incident Title | CloudFront Custom Domain Misconfiguration |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | ACM, IAM, Route 53, CloudWatch |
| Category | Content Delivery |
| Subcategory | Custom Domain and HTTP Host Routing |
| Severity | SEV-2 — Website Access Failure |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | Origin Access Control |
| Healthy Hostname | Assigned cloudfront.net domain |
| Fault Hostname | app-cf008.example.invalid |
| Fault | Missing CloudFront alternate domain name |
| Fault Protocol | HTTP for controlled Host-header testing |
| Expected Error | 403 Forbidden |
| Root Cause | Unregistered custom hostname |
| Main Lab Recovery | Correct hostname and HTTPS enforcement |
| Production Remediation | ACM certificate + CloudFront alias + DNS |
| Expected HTTP Recovery | 200 OK |
| Incident Type | Controlled fault simulation |
| Cleanup | Delete CloudFront, OAC, and S3 resources |

**Important:** The main lab does not register a public domain or modify production DNS. It reproduces the HTTP Host-header routing issue using an intentionally invalid test hostname.

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront custom domain names.
- Understand alternate domain names.
- Understand DNS CNAME records.
- Understand Route 53 alias records.
- Understand CloudFront HTTP Host-header routing.
- Differentiate DNS routing from CloudFront distribution routing.
- Create a private Amazon S3 origin.
- Configure CloudFront Origin Access Control.
- Create a CloudFront distribution using AWS CLI.
- Configure a least-privilege S3 bucket policy.
- Establish a healthy HTTP 200 baseline.
- Simulate DNS routing without changing public DNS.
- Reproduce HTTP 403 using an unregistered hostname.
- Use curl `--connect-to` for troubleshooting.
- Inspect CloudFront HTTP response headers.
- Inspect CloudFront alternate domain names.
- Investigate distribution configuration.
- Verify OAC signing behavior.
- Verify S3 bucket policy permissions.
- Investigate DNS using dig.
- Understand CloudFront hostname matching.
- Understand CloudFront wildcard aliases.
- Understand conflicting CloudFront aliases.
- Understand ACM certificate requirements.
- Understand CloudFront HTTPS viewer certificates.
- Restore HTTPS enforcement.
- Verify application recovery.
- Investigate CloudWatch metrics.
- Apply cloud security best practices.
- Perform Five Whys root cause analysis.
- Safely delete temporary AWS resources.
- Prepare for Cloud Engineering interviews.

---

## 03. Production Incident Scenario

A company hosts its frontend website in an Amazon S3 bucket.

CloudFront distributes the application to customers.

The CloudFront distribution receives the assigned hostname:

```text
d123example.cloudfront.net
```

The application works successfully using this hostname.

The company wants to introduce a custom hostname:

```text
app.company.com
```

A networking engineer creates a DNS CNAME record:

```text
app.company.com CNAME d123example.cloudfront.net
```

However, the custom hostname is not added to the CloudFront distribution's alternate domain names.

### Reported Symptoms

| Request | Expected Result |
|---|---|
| Assigned CloudFront hostname | HTTP 200 |
| Custom hostname without alias | HTTP 403 |
| CloudFront distribution | Deployed |
| S3 object | Exists |
| OAC signing | Enabled |
| S3 bucket policy | Correct |
| HTTP Host header | Unregistered custom hostname |

### Customer Impact

- Customers cannot access the application using the custom domain.
- Browser requests may display CloudFront 403 errors.
- API clients may fail.
- The website appears unavailable through its intended public hostname.
- Application availability monitoring may produce inconsistent results.
- Customers using the assigned CloudFront hostname may still access the application.
- DNS changes may appear successful even though routing is incomplete.

### Engineering Responsibility

The Cloud Engineering team must investigate:

- DNS records.
- CloudFront assigned hostname.
- CloudFront alternate domain names.
- HTTP Host header.
- Viewer certificate.
- Certificate SAN.
- ACM certificate Region.
- Distribution status.
- S3 origin configuration.
- OAC authentication.
- S3 bucket policy.
- Possible alias conflicts.

The objective is to isolate the domain-routing failure without weakening origin security.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTP or HTTPS| B[CloudFront Assigned Hostname]
    B --> C[CloudFront Distribution]
    C --> D[Default Cache Behavior]
    D --> E[Origin Access Control]
    E -->|SigV4 Signed Request| F[Private S3 Bucket]
    F --> G[index.html]
    G --> H[HTTP 200 OK]
    H --> A
```

### Healthy Request Workflow

1. A customer requests the assigned CloudFront hostname.
2. DNS resolves the CloudFront domain.
3. The request reaches CloudFront infrastructure.
4. CloudFront identifies the intended distribution.
5. CloudFront evaluates the cache behavior.
6. CloudFront retrieves content from the private S3 origin when required.
7. OAC signs the origin request.
8. S3 evaluates the bucket policy.
9. S3 returns the requested object.
10. CloudFront returns HTTP 200.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| Assigned hostname | Valid |
| Requested Host header | Assigned CloudFront hostname |
| Alternate domain names | None required |
| S3 bucket | Private |
| S3 Block Public Access | Enabled |
| OAC signing | always |
| S3 object | Exists |
| HTTP response | 200 |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|Custom Hostname| B[DNS Points Toward CloudFront]
    B --> C[CloudFront Edge]
    C --> D[Inspect HTTP Host Header]
    D --> E{Matching Distribution Alias?}
    E -->|No| F[Hostname Not Registered]
    F --> G[HTTP 403 Forbidden]
    G --> A
```

### Fault Description

The request reaches CloudFront, but the custom hostname is not configured as an alternate domain name.

For this lab:

```text
Requested Host:
app-cf008.example.invalid
```

Actual connection destination:

```text
<distribution-id>.cloudfront.net
```

CloudFront cannot match the requested test hostname to the intended distribution.

### Fault Comparison

| Component | Healthy | Faulty |
|---|---|---|
| CloudFront | Deployed | Deployed |
| S3 | Healthy | Healthy |
| OAC | Enabled | Enabled |
| Bucket policy | Correct | Correct |
| Requested hostname | Assigned CloudFront domain | Unregistered hostname |
| CloudFront alias | Not required | Missing |
| HTTP response | 200 | 403 |

### Important

A DNS record pointing to CloudFront does not automatically authorize the hostname as an alternate domain name.

The DNS configuration and CloudFront distribution configuration must agree.

---

## 06. Understanding CloudFront Alternate Domain Names

CloudFront assigns a default domain name to every standard distribution.

Example:

```text
d123example.cloudfront.net
```

Organizations can configure alternate domain names to serve content through their own domains.

Examples:

```text
www.example.com
app.example.com
api.example.com
```

These alternate domain names are also called CNAMEs in CloudFront documentation.

### Requirements

A production custom hostname generally requires:

1. Control or authorization over the hostname.
2. A trusted TLS certificate covering the hostname.
3. An alternate domain entry on the CloudFront distribution.
4. A DNS record directing clients toward CloudFront.
5. Successful HTTPS verification.

### Example

```text
Custom Domain:
app.example.com

CloudFront Distribution:
d123example.cloudfront.net

ACM Certificate:
app.example.com

DNS Record:
app.example.com -> d123example.cloudfront.net
```

### Important

Adding a DNS record alone is insufficient.

CloudFront must also recognize the hostname through its alternate domain configuration.

---

## 07. Understanding DNS and CloudFront Routing

DNS resolves domain names to destinations.

CloudFront uses the request hostname to determine how to process the incoming request.

### DNS Responsibility

Example:

```text
app.example.com
       |
       v
d123example.cloudfront.net
```

DNS helps the client reach CloudFront infrastructure.

### CloudFront Responsibility

CloudFront examines the requested hostname and determines which distribution should handle the request.

### Example HTTP Request

```http
GET /index.html HTTP/1.1
Host: app.example.com
```

If `app.example.com` is not registered as a supported alternate domain name, CloudFront may return HTTP 403.

### DNS vs. CloudFront

| Layer | Responsibility |
|---|---|
| DNS | Resolve hostname toward infrastructure |
| CloudFront alias | Associate hostname with distribution |
| HTTP Host header | Identify requested HTTP hostname |
| TLS SNI | Identify requested TLS hostname |
| ACM certificate | Authenticate HTTPS hostname |
| CloudFront origin | Retrieve application content |

### Important

A DNS lookup can succeed while CloudFront still rejects the request.

DNS success does not prove custom-domain configuration is complete.

---

## 08. Understanding CNAME and Route 53 Alias Records

### CNAME

A DNS CNAME points one hostname to another hostname.

Example:

```text
app.example.com CNAME d123example.cloudfront.net
```

This is common for subdomains.

### Route 53 Alias

A Route 53 alias record can point directly to supported AWS resources.

CloudFront is one of those resources.

### Comparison

| Feature | CNAME | Route 53 Alias |
|---|---|---|
| Points to hostname | Yes | Yes |
| Supported by Route 53 | Yes | Yes |
| Zone apex support | No ordinary apex CNAME | Yes |
| CloudFront integration | Supported | Supported |
| A/AAAA alias | Not applicable | Supported |
| Requires CloudFront alternate domain | Yes | Yes |

### Example Route 53 Alias

```text
Record Name: app.example.com
Record Type: A
Alias Target: d123example.cloudfront.net
```

For IPv6-enabled CloudFront distributions, an AAAA alias can also be configured.

### Important

CloudFront alias configuration must be correct regardless of whether DNS uses a CNAME or Route 53 alias.

---

## 09. Understanding CloudFront Hostname Matching and Alias Conflicts

CloudFront can route requests based on the HTTP Host header.

This matters when organizations operate multiple distributions or wildcard domains.

### Example

Distribution A:

```text
*.example.com
```

Distribution B:

```text
app.example.com
```

The more specific matching alias takes precedence.

### Common Problems

- Custom hostname missing from distribution.
- Alias registered to another distribution.
- Wildcard alias overlapping with a specific alias.
- DNS routing toward a distribution different from the intended one.
- Certificate does not cover the custom alias.
- Incorrect Host header supplied by a proxy.
- Alias migration between AWS accounts.

### CNAMEAlreadyExists

CloudFront may reject an attempt to add an alias already associated with another distribution.

For supported migration situations, AWS provides tools and procedures to inspect conflicting aliases and move authorized domain associations.

### Important Security Consideration

CloudFront has protections against certain forms of domain fronting and mismatched HTTPS authority information.

Therefore, unusual Host and SNI combinations can produce errors different from a normal missing-alias HTTP 403.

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
- dig.
- OpenSSL.
- Git.

### Required AWS Permissions

| AWS Service | Permissions |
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
| CloudFront | ListDistributions |
| CloudWatch | GetMetricStatistics |

Optional production extension:

- ACM certificate permissions.
- Route 53 hosted zone and record management.
- CloudFront alternate-domain management.

### Safety Requirements

- Use an authorized AWS sandbox.
- Do not modify production distributions.
- Create a dedicated S3 bucket.
- Create a dedicated OAC.
- Do not configure DNS records for domains you do not control.
- Do not remove production aliases.
- Do not replace existing DNS records without authorization.
- Keep S3 Block Public Access enabled.
- Do not grant public-read S3 permissions.
- Use HTTP only for the controlled routing simulation.
- Restore HTTPS enforcement after testing.
- Remove temporary AWS resources.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

```bash
sudo apt update
```

Install required tools.

```bash
sudo apt install -y \
  curl \
  jq \
  python3 \
  dnsutils \
  openssl \
  git
```

Verify installations.

```bash
aws --version
curl --version
jq --version
python3 --version
openssl version
```

Verify AWS authentication.

```bash
aws sts get-caller-identity
```

Configure the Region.

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
```

Retrieve account ID.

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
mkdir -p 08-cloudfront-custom-domain-misconfiguration

cd 08-cloudfront-custom-domain-misconfiguration
```

Create working directories.

```bash
mkdir -p site configs evidence
```

Configure variables.

```bash
export INCIDENT_ID="INC-CF-008"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf008-domain-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf008-oac-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

export TEST_HOST="app-cf008.example.invalid"
```

The cache policy is AWS-managed `CachingDisabled`.

This prevents ordinary content caching from interfering with the routing investigation.

### Create .gitignore

```bash
cat > .gitignore <<'EOF'
# Investigation evidence
evidence/

# Generated AWS configurations
configs/

# AWS resource identifiers
lab08-resources.env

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
cat > lab08-tools.sh <<'BASH'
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
BASH
```

Load the helper.

```bash
source ./lab08-tools.sh
```

Save variables.

```bash
save_lab_env

chmod 600 lab08-resources.env
```

To restore variables after opening another terminal:

```bash
cd ~/aws-cloudfront-troubleshooting-labs/08-cloudfront-custom-domain-misconfiguration

source ./lab08-resources.env
source ./lab08-tools.sh

export AWS_PAGER=""
```

Verify the environment.

```bash
echo "Incident: $INCIDENT_ID"
echo "Bucket: $BUCKET_NAME"
echo "OAC: $OAC_NAME"
echo "Test Hostname: $TEST_HOST"
```

---

## 13. Create the Private Amazon S3 Bucket

### Step 1 — Create Bucket

```bash
aws s3api create-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

For `us-east-1`, no location constraint is required.

### Step 2 — Enable Block Public Access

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

### Security Matrix

| Control | Expected |
|---|---|
| BlockPublicAcls | true |
| IgnorePublicAcls | true |
| BlockPublicPolicy | true |
| RestrictPublicBuckets | true |
| Anonymous S3 access | Denied |

---

## 14. Create and Upload the Sample Website

### Step 1 — Create index.html

```bash
cat > site/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront Custom Domain Lab</title>
</head>
<body>
    <h1>CloudFront Lab 08</h1>
    <h2>Custom Domain Troubleshooting</h2>
    <p>CloudFront successfully retrieved this private S3 object.</p>
</body>
</html>
EOF
```

### Step 2 — Inspect File

```bash
cat site/index.html
```

### Step 3 — Upload to S3

```bash
aws s3 cp site/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html" \
  --cache-control "no-store"
```

### Step 4 — Verify Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-object.json
```

Inspect metadata.

```bash
jq '{
  ContentType,
  ContentLength,
  CacheControl,
  ETag
}' evidence/s3-object.json
```

### Step 5 — Verify Anonymous Access Is Denied

```bash
curl --noproxy '*' -sS \
  -o /dev/null \
  -w "Direct S3 HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
Direct S3 HTTP 403
```

This is the correct private-origin behavior.

---

## 15. Create CloudFront Origin Access Control

### Step 1 — Generate OAC Configuration

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 08 CloudFront Custom Domain",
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

### Step 4 — Verify Signing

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

### Step 5 — Save Variables

```bash
save_lab_env
```

### OAC Configuration

| Setting | Value |
|---|---|
| SigningProtocol | sigv4 |
| SigningBehavior | always |
| OriginAccessControlOriginType | s3 |
| Origin | Private S3 |

---

## 16. Create the CloudFront Distribution

The main lab temporarily uses:

```text
ViewerProtocolPolicy = allow-all
```

This permits HTTP requests for the Host-header routing simulation.

It avoids the HTTPS certificate mismatch covered in Lab 07.

**Production deployments should enforce HTTPS unless there is a justified exception.**

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf008-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 08 CloudFront Custom Domain Misconfiguration",
    Enabled: true,
    DefaultRootObject: "index.html",

    Aliases: {
      Quantity: 0
    },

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
      ViewerProtocolPolicy: "allow-all",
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
  '.Distribution.Id' \
  evidence/distribution-created.json)
```

### Step 5 — Extract Domain

```bash
export CF_DOMAIN=$(jq -r \
  '.Distribution.DomainName' \
  evidence/distribution-created.json)
```

### Step 6 — Extract ARN

```bash
export DIST_ARN=$(jq -r \
  '.Distribution.ARN' \
  evidence/distribution-created.json)
```

### Step 7 — Save Variables

```bash
save_lab_env
```

Verify:

```bash
echo "Distribution: $DIST_ID"
echo "Domain: $CF_DOMAIN"
echo "ARN: $DIST_ARN"
echo "OAC: $OAC_ID"
```

### Distribution Configuration

| Setting | Value |
|---|---|
| S3 Origin | Private |
| OAC | Attached |
| Default Root Object | index.html |
| Cache Policy | CachingDisabled |
| Viewer Protocol | allow-all temporarily |
| Alternate Domain Names | None |
| Viewer Certificate | CloudFront default |
| Allowed Methods | GET, HEAD |

---

## 17. Configure the S3 Bucket Policy

CloudFront requires S3 object retrieval permission.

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

### Step 2 — Apply Policy

```bash
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy file://configs/bucket-policy.json
```

### Step 3 — Retrieve Applied Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy.json
```

### Step 4 — Verify CloudFront Authorization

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

### Security Explanation

| Element | Purpose |
|---|---|
| CloudFront service principal | Authorize CloudFront |
| s3:GetObject | Read objects |
| AWS:SourceArn | Restrict access to the distribution |
| OAC | Authenticate requests |
| Block Public Access | Prevent public-origin exposure |

---

## 18. Wait for Deployment and Establish a Healthy Baseline

### Step 1 — Wait for CloudFront

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 2 — Verify Distribution State

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Id:Id,Status:Status,Enabled:DistributionConfig.Enabled,Domain:DomainName}' \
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

### Step 4 — Verify No Alternate Domain Names

```bash
jq '.DistributionConfig.Aliases' \
  evidence/distribution-baseline.json
```

Expected:

```json
{
  "Quantity": 0
}
```

### Step 5 — Test HTTP Using Assigned Hostname

```bash
curl --noproxy '*' -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.html \
  -w "HTTP %{http_code}\n" \
  "http://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200
```

### Step 6 — Verify Website Content

```bash
cat evidence/healthy-body.html
```

Expected HTML includes:

```html
<h1>CloudFront Lab 08</h1>
```

### Step 7 — Verify HTTPS Works Independently

```bash
curl --noproxy '*' -sS \
  -o /dev/null \
  -w "HTTPS %{http_code} | TLS verification %{ssl_verify_result}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTPS 200 | TLS verification 0
```

### Step 8 — Record Healthy Status

```bash
export HEALTHY_STATUS=$(curl --noproxy '*' -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "http://${CF_DOMAIN}/index.html")
```

Verify:

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "HEALTHY HOSTNAME VERIFIED"
```

### Healthy Baseline Matrix

| Check | Expected |
|---|---|
| Distribution | Deployed |
| Assigned hostname | HTTP 200 |
| HTTPS using assigned hostname | HTTP 200 |
| S3 origin | Healthy |
| OAC signing | Enabled |
| S3 public access | Blocked |
| Custom aliases | None |
| Viewer policy | allow-all temporarily |

Do not inject the fault unless the assigned CloudFront hostname returns HTTP 200.

---

## 19. Fault Injection — Simulate an Unregistered Custom Hostname

The test hostname is:

```text
app-cf008.example.invalid
```

It is not registered as a CloudFront alternate domain.

### Step 1 — Verify Aliases

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Aliases' \
  --output json
```

Expected:

```json
{
  "Quantity": 0
}
```

### Step 2 — Verify Test Hostname

```bash
echo "$TEST_HOST"
```

### Step 3 — Inspect DNS

```bash
dig +short "$TEST_HOST"
```

Expected: No public DNS record.

This is intentional.

### Step 4 — Record Incident Start Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-start.txt
```

### Step 5 — Simulate the Custom-Domain Request

```bash
curl --noproxy '*' -sS \
  --connect-to "${TEST_HOST}:80:${CF_DOMAIN}:80" \
  -D evidence/fault-headers.txt \
  -o evidence/fault-body.html \
  -w "HTTP %{http_code}\n" \
  "http://${TEST_HOST}/index.html"
```

Expected:

```text
HTTP 403
```

### Understanding --connect-to

This option changes the connection destination while preserving the original URL hostname.

The request conceptually contains:

```text
Requested URL:
http://app-cf008.example.invalid/index.html

Connection destination:
d123example.cloudfront.net:80

HTTP Host:
app-cf008.example.invalid
```

It simulates the result of DNS sending the request to CloudFront without actually creating a DNS record.

### Step 6 — Inspect the Error

```bash
cat evidence/fault-headers.txt
```

```bash
cat evidence/fault-body.html
```

A CloudFront-generated error page may indicate that the request could not be satisfied.

Actual error text can vary.

### Step 7 — Record Failure Status

```bash
export FAILED_STATUS=$(curl --noproxy '*' -sS \
  --connect-to "${TEST_HOST}:80:${CF_DOMAIN}:80" \
  -o /dev/null \
  -w '%{http_code}' \
  "http://${TEST_HOST}/index.html")
```

### Step 8 — Verify Fault

```bash
test "$FAILED_STATUS" = "403" \
  && echo "CUSTOM DOMAIN ROUTING FAILURE REPRODUCED"
```

### Fault Matrix

| Component | Expected |
|---|---|
| Distribution | Healthy |
| S3 origin | Healthy |
| OAC | Enabled |
| Requested Host | Unregistered |
| CloudFront alias | Missing |
| HTTP response | 403 |

### Important

If your response differs from HTTP 403, preserve the actual output.

Check the Host header, CloudFront configuration, and error response before concluding that the missing alias caused the result.

---

## 20. Reproduce and Compare HTTP 200 vs. HTTP 403

### Test 1 — Correct Hostname

```bash
curl --noproxy '*' -sS \
  -o /dev/null \
  -w "Correct hostname: HTTP %{http_code}\n" \
  "http://${CF_DOMAIN}/index.html"
```

Expected:

```text
Correct hostname: HTTP 200
```

### Test 2 — Incorrect Hostname

```bash
curl --noproxy '*' -sS \
  --connect-to "${TEST_HOST}:80:${CF_DOMAIN}:80" \
  -o /dev/null \
  -w "Unregistered hostname: HTTP %{http_code}\n" \
  "http://${TEST_HOST}/index.html"
```

Expected:

```text
Unregistered hostname: HTTP 403
```

### Test 3 — Compare HTTP Responses

```bash
echo "Healthy Response:"
head -n 15 evidence/healthy-headers.txt

echo "Faulty Response:"
head -n 15 evidence/fault-headers.txt
```

### Test 4 — Inspect Relevant Headers

```bash
grep -Ei \
  'HTTP/|server:|content-type:|x-cache:|via:|x-amz-cf-id:|x-amz-cf-pop:' \
  evidence/fault-headers.txt
```

### Important Headers

| Header | Purpose |
|---|---|
| HTTP Status | Identifies request outcome |
| Server | Identifies response infrastructure |
| X-Cache | CloudFront cache/error handling |
| Via | Shows intermediary information |
| X-Amz-Cf-Id | CloudFront request identifier |
| X-Amz-Cf-Pop | CloudFront edge location |

### Test 5 — Save Response Comparison

```bash
{
  echo "Correct Hostname:"
  curl --noproxy '*' -sS \
    -o /dev/null \
    -w '%{http_code}\n' \
    "http://${CF_DOMAIN}/index.html"

  echo "Incorrect Hostname:"
  curl --noproxy '*' -sS \
    --connect-to "${TEST_HOST}:80:${CF_DOMAIN}:80" \
    -o /dev/null \
    -w '%{http_code}\n' \
    "http://${TEST_HOST}/index.html"
} | tee evidence/host-routing-comparison.txt
```

### Incident Finding

The same CloudFront infrastructure behaves differently depending on the requested hostname.

The assigned CloudFront hostname works.

The unregistered test hostname fails.

This is evidence of a hostname-routing issue rather than an origin outage.

---

## 21. Investigation — Verify CloudFront Aliases and Viewer Configuration

### Investigation 1 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

### Investigation 2 — Inspect Alternate Domain Names

```bash
jq '.DistributionConfig.Aliases' \
  evidence/distribution-investigation.json
```

Expected:

```json
{
  "Quantity": 0
}
```

### Investigation 3 — Inspect Default Cache Behavior

```bash
jq '.DistributionConfig.DefaultCacheBehavior | {
  TargetOriginId,
  ViewerProtocolPolicy,
  CachePolicyId
}' evidence/distribution-investigation.json
```

Expected viewer policy:

```text
allow-all
```

### Investigation 4 — Inspect Viewer Certificate

```bash
jq '.DistributionConfig.ViewerCertificate' \
  evidence/distribution-investigation.json
```

Expected relevant value:

```json
{
  "CloudFrontDefaultCertificate": true
}
```

### Investigation 5 — Inspect Origins

```bash
jq '.DistributionConfig.Origins.Items[] | {
  Id,
  DomainName,
  OriginAccessControlId
}' evidence/distribution-investigation.json
```

Verify:

- Origin points to the intended S3 bucket.
- OAC ID matches the lab OAC.
- Default cache behavior targets the expected origin.

### Investigation 6 — Verify Distribution State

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

### Investigation 7 — Verify Assigned Domain

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.DomainName' \
  --output text
```

Compare:

```bash
echo "$CF_DOMAIN"
```

### Investigation Conclusion

The distribution is healthy.

The origin configuration is correct.

However, the requested custom test hostname is absent from the alternate domain names.

This is the principal fault being simulated.

---

## 22. Investigation — Verify S3, OAC, and Bucket Policy

We must rule out origin authorization failures.

### Investigation 1 — Verify S3 Object

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/object-investigation.json
```

### Investigation 2 — Inspect Object Metadata

```bash
jq '{
  ContentLength,
  ContentType,
  CacheControl,
  ETag
}' evidence/object-investigation.json
```

### Investigation 3 — Retrieve Bucket Policy

```bash
aws s3api get-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --query Policy \
  --output text |
jq . > evidence/bucket-policy-investigation.json
```

### Investigation 4 — Verify CloudFront Principal

```bash
jq -r '.Statement[].Principal.Service' \
  evidence/bucket-policy-investigation.json
```

Expected:

```text
cloudfront.amazonaws.com
```

### Investigation 5 — Verify S3 Permission

```bash
jq -r '.Statement[].Action' \
  evidence/bucket-policy-investigation.json
```

Expected:

```text
s3:GetObject
```

### Investigation 6 — Verify Distribution ARN

```bash
jq -r \
  '.Statement[].Condition.StringEquals."AWS:SourceArn"' \
  evidence/bucket-policy-investigation.json
```

Compare:

```bash
echo "$DIST_ARN"
```

### Investigation 7 — Verify OAC

```bash
aws cloudfront get-origin-access-control \
  --id "$OAC_ID" \
  > evidence/oac-investigation.json
```

Inspect:

```bash
jq '.OriginAccessControl.OriginAccessControlConfig | {
  SigningProtocol,
  SigningBehavior,
  OriginAccessControlOriginType
}' evidence/oac-investigation.json
```

Expected:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
```

### Investigation 8 — Verify Correct Host Still Works

```bash
curl --noproxy '*' -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "http://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200
```

### Investigation Matrix

| Component | Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| S3 object | Present | Healthy |
| OAC | Signing enabled | Healthy |
| Bucket policy | Correct | Healthy |
| Distribution ARN | Correct | Healthy |
| Assigned hostname | HTTP 200 | Healthy |
| Custom hostname | HTTP 403 | Failed |
| Alternate domain | Missing | Root cause |

---

## 23. Investigation — DNS and Real Custom Domain Configuration

The main lab uses a simulated hostname.

In production, engineers investigate actual DNS records and CloudFront alternate domain settings.

### Investigation 1 — Inspect CloudFront DNS

```bash
dig "$CF_DOMAIN" \
  > evidence/cloudfront-dns.txt
```

Display resolved IP addresses.

```bash
dig +short "$CF_DOMAIN"
```

### Investigation 2 — Inspect a Domain You Control

Only for a hostname you administer:

```bash
export CUSTOM_DOMAIN="app.yourdomain.com"
```

Inspect CNAME:

```bash
dig +short CNAME "$CUSTOM_DOMAIN"
```

Inspect A records:

```bash
dig +short A "$CUSTOM_DOMAIN"
```

Inspect AAAA records:

```bash
dig +short AAAA "$CUSTOM_DOMAIN"
```

### Investigation 3 — Verify CloudFront Aliases

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Aliases' \
  --output json
```

In a production deployment, the authorized custom hostname should be present.

### Investigation 4 — Inspect ACM Certificates

```bash
aws acm list-certificates \
  --region us-east-1 \
  --query 'CertificateSummaryList[].{
    Domain:DomainName,
    ARN:CertificateArn,
    Status:Status
  }' \
  --output table
```

### Investigation 5 — Inspect a Specific Certificate

If an actual certificate ARN is available:

```bash
export ACM_CERT_ARN="YOUR-ACTUAL-CERTIFICATE-ARN"
```

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.{
    Status:Status,
    Domain:DomainName,
    SANs:SubjectAlternativeNames,
    NotAfter:NotAfter
  }' \
  --output json
```

### Investigation 6 — Understand Alias Conflicts

For a distribution with a matching attached certificate and appropriate IAM permissions, conflicting aliases can be investigated using:

```bash
aws cloudfront list-conflicting-aliases \
  --distribution-id "$DIST_ID" \
  --alias "$CUSTOM_DOMAIN"
```

This command has prerequisites, including a certificate attached to the supplied distribution that covers the queried alias.

It is not expected to work with the default certificate and unregistered `.invalid` hostname used in the main lab.

### DNS and Alias Investigation Summary

| Investigation | Expected Production Configuration |
|---|---|
| DNS | Points to intended CloudFront endpoint |
| CloudFront aliases | Includes custom hostname |
| ACM certificate | Issued |
| ACM Region | us-east-1 |
| SAN | Covers custom hostname |
| Viewer certificate | Correct certificate |
| HTTPS | Trusted |
| S3 origin | Healthy |

### Important

Do not conclude that a custom domain is correctly configured merely because its DNS record resolves.

Verify the actual HTTPS request and CloudFront alias configuration.

---

## 24. Root Cause Analysis

### Primary Root Cause

The custom test hostname was not configured as an alternate domain name on the CloudFront distribution.

The request reached CloudFront infrastructure but used an HTTP Host header that did not match an authorized hostname association.

CloudFront returned HTTP 403.

### Contributing Factors in Production

- Incomplete custom-domain deployment.
- DNS changes performed before CloudFront configuration was ready.
- Missing ACM certificate.
- Incorrect certificate SAN.
- Unreviewed infrastructure changes.
- Missing post-deployment hostname tests.
- Insufficient coordination between DNS and Cloud Engineering teams.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did customers receive HTTP 403? | CloudFront could not match the requested hostname to the intended distribution. |
| Why was the hostname unrecognized? | It was not registered as an alternate domain name. |
| Why was the alias missing? | The simulated domain setup did not configure CloudFront's alias field. |
| Why was a DNS destination insufficient? | CloudFront requires an authorized hostname association and matching certificate for custom domains. |
| How can this be prevented? | Validate the ACM certificate, CloudFront alias, DNS record, and HTTPS response as part of deployment. |

### Root Cause Statement

The simulated custom-domain request returned HTTP 403 because the requested HTTP Host hostname was not registered as a CloudFront alternate domain name.

The private S3 origin, OAC, and bucket policy remained healthy throughout the incident.

### Root Cause Matrix

| Component | Finding |
|---|---|
| Primary service | CloudFront |
| Failure layer | Viewer hostname routing |
| Distribution | Deployed |
| S3 origin | Healthy |
| OAC | Healthy |
| Correct hostname | HTTP 200 |
| Unregistered hostname | HTTP 403 |
| Root cause | Missing CloudFront alias |
| Production fix | Correct ACM certificate, alias, and DNS |

---

## 25. Remediation — Restore Correct Hostname and HTTPS

In the main lab, the `.invalid` hostname cannot be registered as a real customer-facing domain.

We will restore a valid viewer configuration by using the assigned CloudFront hostname and enabling HTTPS enforcement.

### Step 1 — Verify Assigned Hostname

```bash
echo "$CF_DOMAIN"
```

### Step 2 — Verify HTTPS Works

```bash
curl --noproxy '*' -sS \
  -o evidence/pre-remediation-body.html \
  -w "HTTP %{http_code} | TLS verification %{ssl_verify_result}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification 0
```

### Step 3 — Retrieve Current Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/config-before-remediation.json
```

### Step 4 — Extract ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/config-before-remediation.json)
```

### Step 5 — Generate Corrected HTTPS Configuration

```bash
jq '
  .DistributionConfig
  | .DefaultCacheBehavior.ViewerProtocolPolicy = "redirect-to-https"
' evidence/config-before-remediation.json \
  > configs/distribution-https-fixed.json
```

### Step 6 — Update CloudFront

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/distribution-https-fixed.json \
  > evidence/https-remediation-result.json
```

### Step 7 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 8 — Verify Viewer Policy

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.DefaultCacheBehavior.ViewerProtocolPolicy' \
  --output text
```

Expected:

```text
redirect-to-https
```

### Step 9 — Verify HTTPS

```bash
curl --noproxy '*' -sS \
  -D evidence/recovery-headers.txt \
  -o evidence/recovery-body.html \
  -w "HTTP %{http_code} | TLS verification %{ssl_verify_result}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification 0
```

### Step 10 — Verify HTTP Redirect

```bash
curl --noproxy '*' -sS \
  -D evidence/http-redirect-headers.txt \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "http://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 301
```

### Remediation Explanation

The lab distribution is once again configured to enforce HTTPS.

The assigned hostname works correctly.

The simulated custom hostname remains intentionally unregistered.

**This restores the lab's valid access path, but does not constitute a complete production custom-domain repair.**

A real custom domain requires the next section.

---

## 26. Production Remediation — ACM Certificate, CloudFront Alias, and Route 53

**This section is optional.**

Only perform it if you control the domain and have permission to manage its certificate, CloudFront configuration, and DNS records.

### Production Architecture

```mermaid
flowchart TD
    A[Customer] -->|HTTPS app.example.com| B[DNS Record]
    B --> C[CloudFront Distribution]
    C --> D[ACM Viewer Certificate]
    D --> E{Certificate Matches Hostname?}
    E -->|Yes| F[Trusted HTTPS]
    F --> G[CloudFront OAC]
    G --> H[Private S3 Origin]
    H --> I[HTTP 200 OK]
```

### Step 1 — Configure Authorized Hostname

```bash
export CUSTOM_DOMAIN="YOUR-OWNED-SUBDOMAIN"
```

Replace the placeholder with an actual authorized hostname.

Example format:

```text
app.yourdomain.com
```

### Step 2 — Inspect ACM Certificates

```bash
aws acm list-certificates \
  --region us-east-1 \
  --query 'CertificateSummaryList[].{
    Domain:DomainName,
    ARN:CertificateArn,
    Status:Status
  }' \
  --output table
```

### Step 3 — Request Certificate If Necessary

If no suitable issued certificate exists:

```bash
export ACM_CERT_ARN=$(aws acm request-certificate \
  --domain-name "$CUSTOM_DOMAIN" \
  --validation-method DNS \
  --region us-east-1 \
  --query CertificateArn \
  --output text)
```

### Step 4 — Retrieve DNS Validation Record

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.DomainValidationOptions[].ResourceRecord' \
  --output json
```

Add the returned DNS validation record to the authoritative DNS zone for your domain.

Do not guess the validation record.

### Step 5 — Verify Certificate Status

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.{
    Status:Status,
    Domain:DomainName,
    SANs:SubjectAlternativeNames,
    NotAfter:NotAfter
  }' \
  --output json
```

Expected:

```text
ISSUED
```

Verify that the certificate SAN covers the custom hostname.

### Step 6 — Retrieve CloudFront Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/custom-domain-current.json
```

Extract ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' configs/custom-domain-current.json)
```

### Step 7 — Generate Custom Domain Configuration

```bash
jq \
  --arg domain "$CUSTOM_DOMAIN" \
  --arg certificate "$ACM_CERT_ARN" '
  .DistributionConfig
  | .Aliases = {
      Quantity: 1,
      Items: [$domain]
    }
  | .ViewerCertificate = {
      ACMCertificateArn: $certificate,
      SSLSupportMethod: "sni-only",
      MinimumProtocolVersion: "TLSv1.2_2021",
      CloudFrontDefaultCertificate: false
    }
' configs/custom-domain-current.json \
  > configs/custom-domain-fixed.json
```

**Important:** This example replaces the existing alias list with one hostname. It is suitable for this dedicated lab distribution, not for an existing production distribution containing other aliases. Production changes must preserve all intended aliases.

### Step 8 — Apply Configuration

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/custom-domain-fixed.json \
  > evidence/custom-domain-update.json
```

### Step 9 — Wait for Deployment

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 10 — Verify Alias

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Aliases' \
  --output json
```

Expected: Your authorized hostname appears.

### Step 11 — Identify Route 53 Hosted Zone

Only if Route 53 manages the domain:

```bash
aws route53 list-hosted-zones \
  --query 'HostedZones[].{
    Id:Id,
    Name:Name,
    Private:Config.PrivateZone
  }' \
  --output table
```

Select the correct public hosted zone.

```bash
export ZONE_ID="YOUR-PUBLIC-HOSTED-ZONE-ID"
```

### Step 12 — Back Up Existing DNS Records

```bash
aws route53 list-resource-record-sets \
  --hosted-zone-id "$ZONE_ID" \
  > evidence/dns-before-update.json
```

Review existing A, AAAA, and CNAME records for the hostname.

Do not overwrite records used by another application.

### Step 13 — Generate Route 53 Alias Records

For a newly allocated test hostname that has no conflicting records:

```bash
jq -n \
  --arg domain "$CUSTOM_DOMAIN" \
  --arg target "$CF_DOMAIN" '{
    Comment: "Lab 08 authorized custom domain",
    Changes: (
      ["A", "AAAA"] | map({
        Action: "CREATE",
        ResourceRecordSet: {
          Name: $domain,
          Type: .,
          AliasTarget: {
            HostedZoneId: "Z2FDTNDATAQYW2",
            DNSName: $target,
            EvaluateTargetHealth: false
          }
        }
      })
    )
  }' > configs/dns-route53.json
```

`Z2FDTNDATAQYW2` is the standard hosted zone ID used by Route 53 alias targets for CloudFront.

`CREATE` is used rather than `UPSERT` so an existing record is not silently replaced.

### Step 14 — Apply DNS Only After Review

```bash
aws route53 change-resource-record-sets \
  --hosted-zone-id "$ZONE_ID" \
  --change-batch file://configs/dns-route53.json \
  > evidence/dns-update.json
```

If your DNS provider is not Route 53, configure the appropriate CNAME or equivalent alias record there instead.

### Step 15 — Verify DNS

```bash
dig +short A "$CUSTOM_DOMAIN"
```

```bash
dig +short AAAA "$CUSTOM_DOMAIN"
```

For a traditional CNAME configuration:

```bash
dig +short CNAME "$CUSTOM_DOMAIN"
```

### Step 16 — Verify HTTPS

```bash
curl -v \
  "https://${CUSTOM_DOMAIN}/index.html"
```

### Step 17 — Verify TLS Certificate

```bash
openssl s_client \
  -connect "${CUSTOM_DOMAIN}:443" \
  -servername "$CUSTOM_DOMAIN" \
  -verify_hostname "$CUSTOM_DOMAIN" \
  -verify_return_error \
  </dev/null
```

Expected:

```text
Verify return code: 0 (ok)
```

### Step 18 — Verify Website

```bash
curl -fsS \
  "https://${CUSTOM_DOMAIN}/index.html" \
  | grep "CloudFront Lab 08"
```

Expected: The application content is returned.

### Production Remediation Matrix

| Requirement | Expected |
|---|---|
| Domain ownership | Authorized |
| ACM Region | us-east-1 |
| ACM status | ISSUED |
| SAN | Matches hostname |
| CloudFront alias | Configured |
| CloudFront certificate | Attached |
| DNS | Points toward intended distribution |
| HTTPS | Verified |
| Application | HTTP 200 |

### Important Cleanup Requirement

If you complete the optional extension, remove only the DNS records and test certificate created exclusively for this lab.

Do not delete shared production certificates or existing DNS records.

---

## 27. Recovery Verification, Evidence, and Monitoring

### Verification 1 — Test Assigned Hostname

```bash
curl --noproxy '*' -sS \
  -D evidence/final-headers.txt \
  -o evidence/final-body.html \
  -w "HTTP %{http_code} | TLS verification %{ssl_verify_result}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification 0
```

### Verification 2 — Inspect Application Content

```bash
grep "CloudFront Lab 08" \
  evidence/final-body.html
```

### Verification 3 — Record Recovered Status

```bash
export RECOVERED_STATUS=$(curl --noproxy '*' -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

### Verification 4 — Compare All Stages

```bash
printf '%-24s %s\n' \
  "Healthy baseline:" "$HEALTHY_STATUS" \
  "Unregistered hostname:" "$FAILED_STATUS" \
  "Recovered valid hostname:" "$RECOVERED_STATUS"
```

Expected:

```text
Healthy baseline:         200
Unregistered hostname:    403
Recovered valid hostname: 200
```

### Verification 5 — Record Recovery Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-recovery.txt
```

### Verification 6 — Generate Incident Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg distribution "$DIST_ID" \
  --arg domain "$CF_DOMAIN" \
  --arg test "$TEST_HOST" \
  --arg healthy "$HEALTHY_STATUS" \
  --arg failed "$FAILED_STATUS" \
  --arg recovered "$RECOVERED_STATUS" '{
    IncidentId: $incident,
    Scenario: "CloudFront Custom Domain Misconfiguration",
    DistributionId: $distribution,
    CloudFrontDomain: $domain,
    SimulatedCustomHostname: $test,
    HealthyHTTPStatus: $healthy,
    FaultHTTPStatus: $failed,
    RecoveredHTTPStatus: $recovered,
    RootCause: "Missing CloudFront alternate domain name",
    LabRecovery: "Correct hostname and HTTPS enforcement",
    ProductionRemediation: "Configure ACM certificate, CloudFront alias, and DNS",
    FaultType: "HTTP Host-header routing simulation"
  }' > evidence/incident-summary.json
```

Inspect:

```bash
jq . evidence/incident-summary.json
```

### Verification 7 — Configure CloudWatch Time Window

```bash
export START_TIME=$(date -u -d "60 minutes ago" \
  +"%Y-%m-%dT%H:%M:%SZ")

export END_TIME=$(date -u \
  +"%Y-%m-%dT%H:%M:%SZ")
```

### Verification 8 — Retrieve 4xx Error Rate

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

### Verification 9 — Inspect Metrics

```bash
jq '.Datapoints' \
  evidence/cloudfront-4xx.json
```

CloudWatch metrics may take several minutes to appear.

An HTTP request rejected before being associated with the intended distribution may not appear in that distribution's error metrics.

### Monitoring Recommendations

| Monitoring Area | Purpose |
|---|---|
| Synthetic HTTPS requests | Verify custom hostname availability |
| DNS checks | Detect wrong DNS routing |
| CloudFront distribution status | Detect incomplete deployments |
| Alternate domain configuration | Detect missing aliases |
| ACM certificate status | Detect certificate problems |
| Certificate expiration | Detect impending expiry |
| CloudFront 4xxErrorRate | Monitor certain HTTP client errors |
| CloudTrail | Investigate infrastructure changes |

### Important

Do not rely only on CloudFront 4xx metrics to detect custom-domain misconfigurations.

Synthetic tests using the actual customer-facing hostname provide stronger end-to-end verification.

---

## 28. Cloud Security, Cost Management, Prevention, and Cleanup

### 28.1 Cloud Security Considerations

Custom-domain troubleshooting should not weaken application security.

Avoid:

- Disabling TLS certificate verification.
- Making the S3 bucket public.
- Removing OAC.
- Deleting unrelated CloudFront aliases.
- Modifying production DNS without authorization.
- Replacing existing certificates unnecessarily.
- Configuring wildcard aliases without reviewing conflicts.
- Disabling HTTPS permanently.
- Granting excessive IAM permissions.
- Ignoring CloudTrail configuration events.

### 28.2 Security Controls

| Security Control | Purpose |
|---|---|
| HTTPS | Encrypt viewer traffic |
| ACM certificate | Authenticate custom hostname |
| Certificate SAN | Verify hostname coverage |
| CloudFront alias | Associate domain with distribution |
| Route 53 DNS | Direct traffic to intended endpoint |
| OAC | Authenticate origin requests |
| S3 Block Public Access | Protect private origin |
| AWS:SourceArn | Restrict S3 bucket policy to distribution |
| IAM least privilege | Control infrastructure changes |
| CloudTrail | Audit management activity |

### 28.3 Preventive Controls

#### Verify CloudFront Alias Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Aliases' \
  --output json
```

#### Verify DNS

```bash
dig +short "$CUSTOM_DOMAIN"
```

Only use this command after setting a real authorized domain.

#### Verify HTTPS

```bash
curl --fail --silent --show-error \
  "https://${CUSTOM_DOMAIN}/index.html" \
  | grep "CloudFront Lab 08"
```

#### Verify Certificate Hostname

```bash
openssl s_client \
  -connect "${CUSTOM_DOMAIN}:443" \
  -servername "$CUSTOM_DOMAIN" \
  -verify_hostname "$CUSTOM_DOMAIN" \
  -verify_return_error \
  </dev/null
```

#### Verify ACM Certificate Status

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.Status' \
  --output text
```

Expected for production:

```text
ISSUED
```

### 28.4 Cost Management

| Resource | Potential Cost |
|---|---|
| CloudFront distribution | Requests and data transfer |
| S3 bucket | Storage and requests |
| OAC | No separate OAC charge |
| ACM | Depends on certificate type and applicable pricing |
| Route 53 | Optional DNS hosting and queries |
| CloudWatch | Optional monitoring charges |
| CloudTrail | Depends on enabled features |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

The main lab does not create an ACM certificate or public DNS record.

Actual charges depend on AWS account pricing and usage.

### 28.5 Cleanup — Restore Environment

```bash
source lab08-resources.env
source lab08-tools.sh

export AWS_PAGER=""
```

### 28.6 Verify Resource Identifiers

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm the bucket name begins with:

```text
cf008-domain-
```

Only delete resources created for Lab 08.

### 28.7 Optional Custom-Domain Cleanup

If you completed Section 26, review the DNS records you created.

For records created using the lab's Route 53 `CREATE` batch, create the corresponding deletion batch:

```bash
jq '
  .Changes
  | map(.Action = "DELETE")
  | {
      Comment: "Remove Lab 08 DNS records",
      Changes: .
    }
' configs/dns-route53.json \
  > configs/dns-route53-delete.json
```

Review:

```bash
jq . configs/dns-route53-delete.json
```

Verify the records still match what the lab created.

Then, only with authorization:

```bash
aws route53 change-resource-record-sets \
  --hosted-zone-id "$ZONE_ID" \
  --change-batch file://configs/dns-route53-delete.json
```

Do not delete production records or records whose values have changed since the lab.

ACM test certificates should be deleted only after they are no longer attached to CloudFront or other AWS resources.

### 28.8 Retrieve Current CloudFront Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

### 28.9 Extract Current ETag

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### 28.10 Disable CloudFront Distribution

```bash
jq '.DistributionConfig | .Enabled = false' \
  evidence/distribution-before-cleanup.json \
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

### 28.11 Wait for Distribution Deployment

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

### 28.12 Delete CloudFront Distribution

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

Expected when deletion is reflected:

```json
[]
```

### 28.13 Delete Origin Access Control

Retrieve OAC ETag.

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

If AWS reports that the OAC is still in use, verify the distribution has been deleted and retry after propagation.

### 28.14 Delete S3 Objects

List objects:

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

Delete:

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 28.15 Delete S3 Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 28.16 Delete S3 Bucket

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

### 28.17 Verify Deletion

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: The bucket is no longer accessible.

This assumes S3 Versioning was not enabled.

### 28.18 Optional ACM Cleanup

If you requested an ACM certificate exclusively for this lab:

1. Confirm the CloudFront distribution has been removed.
2. Confirm the certificate is not used by any other AWS resource.
3. Remove obsolete validation records only when appropriate.
4. Delete the lab certificate if authorized.

Example:

```bash
aws acm delete-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1
```

Do not delete certificates shared with production workloads.

### Final Cleanup Matrix

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| Origin Access Control | Deleted |
| S3 objects | Deleted |
| S3 bucket policy | Removed |
| S3 bucket | Deleted |
| Test DNS records | Removed if created |
| Test ACM certificate | Removed if exclusively lab-owned |
| Production resources | Unchanged |
| Local evidence | Retained privately |
| Generated configuration | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What is a CloudFront alternate domain name?

An alternate domain name is a custom hostname associated with a CloudFront distribution.

It allows an application to use a hostname such as `app.example.com` rather than only its assigned CloudFront URL.

### Question 2 — Why can CloudFront return HTTP 403 even when DNS points to CloudFront?

Because the requested custom hostname may not be registered as an alternate domain name.

### Question 3 — Is creating a CNAME record enough to use a custom CloudFront domain?

No.

The hostname must also be associated with CloudFront, and HTTPS requires a valid certificate covering that hostname.

### Question 4 — What is the role of the HTTP Host header?

It identifies the hostname requested by the HTTP client.

CloudFront uses the Host header when matching requests to distributions.

### Question 5 — What is the difference between DNS routing and CloudFront routing?

DNS directs clients toward an endpoint.

CloudFront uses the requested hostname and configured distribution associations to determine how to handle the request.

### Question 6 — What is the difference between a DNS CNAME and a Route 53 alias?

A CNAME points a hostname to another hostname.

A Route 53 alias can point directly to supported AWS resources and can be used at a hosted zone apex.

### Question 7 — Which AWS Region must contain ACM viewer certificates for CloudFront?

`us-east-1`.

### Question 8 — Why does CloudFront require a certificate for a custom hostname?

The certificate helps establish that the hostname is authorized for use and provides trusted HTTPS communication.

### Question 9 — What causes CNAMEAlreadyExists?

An alternate domain name may already be associated with another CloudFront distribution or conflict with existing domain associations.

### Question 10 — Can two distributions use overlapping wildcard and specific aliases?

CloudFront supports certain overlapping wildcard and specific aliases.

It selects the more specific matching hostname for routing.

### Question 11 — Can a DNS record point to the wrong CloudFront distribution?

Yes.

DNS can point toward unintended CloudFront infrastructure while hostname routing follows the configured alternate domain associations.

### Question 12 — Why did this lab use HTTP for fault injection?

To isolate the HTTP Host-header routing problem without triggering a viewer-side TLS certificate mismatch.

### Question 13 — What does curl --connect-to do?

It connects to a specified network destination while preserving the original URL hostname.

This is useful for testing hostname routing without changing public DNS.

### Question 14 — Why did the S3 origin remain healthy during the incident?

The custom-domain failure occurred at CloudFront's viewer hostname routing layer.

The S3 bucket, OAC, and bucket policy were unchanged.

### Question 15 — How would you troubleshoot a custom-domain HTTP 403?

I would check:

- Requested hostname.
- DNS resolution.
- CloudFront assigned domain.
- Alternate domain names.
- Viewer certificate.
- ACM certificate SAN.
- Distribution status.
- S3 origin permissions.
- OAC authentication.
- HTTP response headers.
- Possible WAF or alias conflicts.

### Question 16 — What is the difference between Lab 07 and Lab 08?

Lab 07 focuses on TLS certificate hostname verification.

Lab 08 focuses on missing or incorrect CloudFront hostname routing and alternate domain configuration.

### Question 17 — Why should you avoid wildcard aliases without reviewing existing distributions?

Wildcard aliases can overlap with more specific hostname associations and can complicate routing and migration between distributions.

### Question 18 — What are the main production remediation steps?

Verify domain ownership, issue the correct ACM certificate, configure CloudFront alternate domains, update DNS, and validate HTTPS using the actual custom hostname.

### Question 19 — How can CI/CD prevent custom-domain misconfigurations?

A deployment pipeline can validate:

- ACM certificate status.
- Certificate SAN coverage.
- CloudFront aliases.
- DNS configuration.
- Distribution deployment status.
- HTTPS certificate trust.
- HTTP response status.
- Application content.

### Question 20 — How would you explain this lab during an interview?

I created a CloudFront distribution connected to a private Amazon S3 origin using Origin Access Control.

I verified that the application returned HTTP 200 through the assigned CloudFront hostname.

I then simulated a custom-domain configuration error by directing an HTTP request toward CloudFront while using a hostname that was not registered in the distribution's alternate domain names.

The request returned HTTP 403.

I investigated the HTTP response headers, Host header, CloudFront alias configuration, distribution status, S3 bucket policy, and OAC signing behavior.

I confirmed that the origin was healthy and identified the missing custom-domain association as the root cause.

After the investigation, I restored HTTPS enforcement and verified HTTP 200 using the assigned CloudFront hostname.

I also reviewed the complete production remediation process involving an ACM certificate, a CloudFront alternate domain name, and Route 53 DNS records.

The lab demonstrated CloudFront hostname routing, DNS troubleshooting, secure origin access, root cause analysis, and incident recovery.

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
└── 08-cloudfront-custom-domain-misconfiguration/
    ├── README.md
    ├── .gitignore
    ├── lab08-tools.sh
    │
    ├── site/
    │   └── index.html
    │
    ├── configs/                           # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   ├── distribution-https-fixed.json
    │   ├── custom-domain-current.json
    │   ├── custom-domain-fixed.json
    │   ├── dns-route53.json
    │   ├── dns-route53-delete.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                          # Local only
    │   ├── public-access.json
    │   ├── s3-object.json
    │   ├── oac-created.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── bucket-policy.json
    │   ├── healthy-headers.txt
    │   ├── healthy-body.html
    │   ├── fault-headers.txt
    │   ├── fault-body.html
    │   ├── host-routing-comparison.txt
    │   ├── distribution-investigation.json
    │   ├── object-investigation.json
    │   ├── bucket-policy-investigation.json
    │   ├── oac-investigation.json
    │   ├── cloudfront-dns.txt
    │   ├── config-before-remediation.json
    │   ├── https-remediation-result.json
    │   ├── recovery-headers.txt
    │   ├── recovery-body.html
    │   ├── http-redirect-headers.txt
    │   ├── final-headers.txt
    │   ├── final-body.html
    │   ├── cloudfront-4xx.json
    │   └── incident-summary.json
    │
    └── lab08-resources.env                # Local only
```

The optional custom-domain configuration and DNS files appear only if the optional production extension is completed.

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Customer Reports Custom Domain HTTP 403] --> B[Reproduce Request]
    B --> C[Inspect HTTP Headers]
    C --> D[Verify Correct CloudFront Hostname]
    D --> E[Inspect Alternate Domain Names]
    E --> F[Verify Distribution Status]
    F --> G[Verify S3 and OAC]
    G --> H[Compare HTTP Host Headers]
    H --> I{Custom Host Registered?}
    I -->|No| J[Identify Missing Alias]
    I -->|Yes| K[Investigate DNS, Certificate, WAF and Origin]
    J --> L[Configure Authorized Custom Domain]
    K --> L
    L --> M[Verify ACM Certificate]
    M --> N[Verify DNS]
    N --> O[Verify HTTPS and HTTP 200]
    O --> P[Review Security and Monitoring]
    P --> Q[Clean Up Lab Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN hostname routing troubleshooting |
| Amazon CloudFront | Distribution configuration |
| Amazon CloudFront | Alternate domain names |
| Amazon CloudFront | HTTP Host routing |
| Amazon CloudFront | Viewer protocol policies |
| Amazon S3 | Private origin configuration |
| AWS IAM | Distribution-specific bucket policy |
| Cloud Security | OAC and SigV4 |
| AWS ACM | Certificate and SAN inspection |
| Amazon Route 53 | DNS and alias records |
| Networking | DNS, HTTP, HTTPS, Host, SNI |
| Linux | curl, dig, jq, OpenSSL |
| Bash | Variables, helpers, evidence collection |
| AWS CLI | AWS resource investigation |
| Incident Response | Five Whys and root cause analysis |
| DevSecOps | Domain deployment validation |
| Monitoring | CloudWatch and synthetic HTTPS testing |
| FinOps | Temporary resource cleanup |

### Lessons Learned

- CloudFront custom domains require correct alias configuration.
- A DNS record alone does not register a hostname with CloudFront.
- HTTP Host routing and DNS resolution are different.
- CloudFront can return HTTP 403 for an unregistered custom hostname.
- A CloudFront distribution can be healthy while its custom domain fails.
- OAC and S3 permissions must be investigated separately.
- ACM viewer certificates for CloudFront must be in us-east-1.
- Certificates must cover the intended custom hostname.
- Route 53 alias records can point to CloudFront.
- Wildcard and specific CloudFront aliases can overlap.
- Incorrect custom-domain routing must not be confused with origin errors.
- curl --connect-to can simulate hostname routing without changing DNS.
- HTTP should only be used for controlled testing when HTTPS is required in production.
- HTTPS enforcement should be restored after troubleshooting.
- Synthetic HTTPS checks help detect custom-domain failures.
- Production changes must preserve existing aliases and DNS records.
- Temporary AWS resources should be deleted after testing.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-008 |
| Original Symptom | HTTP 403 for custom hostname |
| Failure Layer | Viewer hostname routing |
| Healthy Hostname | Assigned CloudFront domain |
| Fault Hostname | Unregistered test hostname |
| Root Cause | Missing alternate domain name |
| S3 Origin | Healthy |
| OAC | Healthy |
| Main Lab Recovery | Correct hostname and HTTPS enforcement |
| Production Remediation | ACM certificate, CloudFront alias, and DNS |
| Healthy HTTP Status | 200 |
| Fault HTTP Status | 403 |
| Recovered HTTP Status | 200 |
| Security | Private S3 origin preserved |
| Preventive Action | DNS, alias, and HTTPS validation |
| Cleanup | Delete temporary AWS resources |

### Final Outcome

This lab demonstrates how an incorrectly configured custom domain can cause HTTP 403 errors even when an Amazon CloudFront distribution and its private S3 origin are fully operational.

Successful completion requires establishing a healthy CloudFront baseline, simulating an unregistered custom hostname, reproducing the routing error, inspecting the Host header and alternate domain configuration, verifying that the origin is healthy, and restoring HTTPS access using the correct hostname.

The optional production procedure demonstrates how to complete a genuine custom-domain configuration using AWS Certificate Manager, CloudFront alternate domain names, and DNS records.

The troubleshooting methodology applies to production websites, APIs, CDN migrations, domain cutovers, multi-distribution environments, and secure CloudFront architectures.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [Troubleshoot CloudFront HTTP 403 Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [Use Custom URLs with CloudFront Alternate Domain Names](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/CNAMEs.html)
- [CloudFront SSL/TLS Certificate Requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html)
- [Configure HTTPS for Alternate Domain Names](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-procedures.html)
- [Add a Domain to an Existing CloudFront Distribution](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/add-domain-existing-distribution.html)
- [Troubleshoot CloudFront Distributions](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/troubleshooting-distributions.html)
- [CloudFront ListConflictingAliases CLI](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/list-conflicting-aliases.html)
- [AWS Certificate Manager User Guide](https://docs.aws.amazon.com/acm/latest/userguide/acm-overview.html)
- [Route 53 Routing to CloudFront](https://docs.aws.amazon.com/AmazonRoute53/latest/DeveloperGuide/routing-to-cloudfront-distribution.html)
- [Route 53 CLI ChangeResourceRecordSets](https://docs.aws.amazon.com/cli/latest/reference/route53/change-resource-record-sets.html)
- [Restrict Access to S3 Using CloudFront OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [AWS CLI CloudFront Reference](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 08 — Amazon CloudFront Custom Domain Misconfiguration**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting