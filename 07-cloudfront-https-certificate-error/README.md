# Lab 07 — Amazon CloudFront HTTPS Certificate Error

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve a viewer-side HTTPS certificate validation failure associated with Amazon CloudFront.

Amazon CloudFront is a content delivery network (CDN) that securely delivers websites, applications, APIs, and static content through globally distributed edge locations.

Organizations use HTTPS with CloudFront to encrypt communication between viewers and CloudFront edge locations.

CloudFront supports its default `cloudfront.net` domain and custom domain names configured through alternate domain names (CNAMEs).

When using a custom domain, CloudFront requires a trusted SSL/TLS certificate that covers the requested hostname.

However, HTTPS connections can fail when the requested hostname does not match the certificate presented by the server.

Common causes of CloudFront HTTPS certificate errors include:

- Certificate hostname mismatch.
- Incorrect Subject Alternative Name (SAN).
- Expired SSL/TLS certificate.
- Untrusted certificate authority.
- Incorrect certificate chain.
- Incorrect CloudFront alternate domain name.
- Wrong DNS target.
- ACM certificate created in the wrong AWS Region.
- Certificate not issued or validated.
- Incorrect certificate association.
- Unsupported TLS configuration.
- Incorrect Server Name Indication (SNI).
- Misconfigured custom domain deployment.

This lab focuses on a **viewer-to-CloudFront certificate hostname mismatch**.

It is different from an origin-side TLS failure, which can cause CloudFront to return HTTP 502.

The lab creates a private Amazon S3 origin protected by CloudFront Origin Access Control.

A CloudFront distribution is created using the default CloudFront viewer certificate.

Initially, HTTPS works correctly when viewers use the assigned CloudFront hostname.

A controlled fault is then simulated using curl and OpenSSL to validate the CloudFront certificate against a deliberately incorrect hostname.

The certificate validation fails because the requested hostname is not covered by the certificate.

The investigation examines certificate SANs, certificate validity, the certificate issuer, SNI, CloudFront viewer certificate settings, alternate domain names, and DNS behavior.

The simulated incident is resolved by using the correct HTTPS hostname.

An additional production-focused procedure demonstrates how a real custom domain should be configured using AWS Certificate Manager, CloudFront, and DNS.

Finally, the lab verifies successful HTTPS communication and removes all temporary AWS resources.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-007 |
| Incident Title | CloudFront HTTPS Certificate Error |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon S3 |
| Supporting Services | AWS Certificate Manager, IAM, CloudWatch |
| Category | Content Delivery Security |
| Subcategory | Viewer SSL/TLS Certificate Validation |
| Severity | SEV-2 — HTTPS Access Failure |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | Private S3 REST Endpoint |
| Origin Authentication | CloudFront OAC |
| Viewer Protocol | HTTPS |
| Viewer Certificate | CloudFront Default Certificate |
| Healthy Hostname | Assigned CloudFront domain |
| Fault Hostname | Deliberately incorrect test hostname |
| Test Hostname | website-cf007.example.invalid |
| Primary Fault | Certificate hostname mismatch |
| Expected curl Error | SSL certificate verification failure |
| Typical curl Exit Code | 60 |
| OpenSSL Verification Error | Hostname mismatch |
| Root Cause | Requested hostname not covered by certificate |
| Remediation | Correct hostname/certificate configuration |
| Expected Recovery | HTTPS verified, HTTP 200 |
| Incident Type | Controlled viewer-side TLS simulation |
| Cleanup | Delete CloudFront, OAC, and S3 resources |

**Important:** The main lab does not deliberately attach an invalid ACM certificate to CloudFront. AWS validates certificate coverage when an alternate domain name is configured. Instead, the lab reproduces the client-side certificate verification failure using an incorrect test hostname.

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand HTTPS communication with Amazon CloudFront.
- Understand TLS certificate validation.
- Differentiate SSL and TLS terminology.
- Understand certificate Subject Alternative Names.
- Understand certificate Common Names.
- Understand certificate expiration dates.
- Understand trusted certificate authorities.
- Understand certificate chain validation.
- Understand Server Name Indication.
- Create a private Amazon S3 origin.
- Configure CloudFront Origin Access Control.
- Create a CloudFront distribution.
- Configure HTTPS viewer behavior.
- Establish a healthy HTTPS baseline.
- Inspect TLS certificates using OpenSSL.
- Inspect HTTPS connections using curl.
- Reproduce a certificate hostname mismatch.
- Interpret curl SSL verification errors.
- Investigate OpenSSL hostname mismatch errors.
- Inspect CloudFront viewer certificate settings.
- Verify CloudFront alternate domain names.
- Investigate DNS configuration.
- Understand ACM certificate requirements.
- Understand why CloudFront uses ACM certificates from us-east-1.
- Understand how custom domain names are associated with CloudFront.
- Restore successful HTTPS communication.
- Apply Cloud Security Engineering best practices.
- Investigate HTTPS monitoring limitations.
- Perform Five Whys root cause analysis.
- Safely remove all temporary AWS resources.
- Prepare for Cloud Engineering and Cloud Security interviews.

---

## 03. Production Incident Scenario

A company hosts its static website in a private Amazon S3 bucket.

Amazon CloudFront securely delivers website content to customers over HTTPS.

The website works correctly using the assigned CloudFront domain name.

For example:

```text
https://d123example.cloudfront.net
```

The company later introduces a custom hostname for the website.

However, some customers receive a browser security warning.

A common warning is:

```text
NET::ERR_CERT_COMMON_NAME_INVALID
```

A curl request may report:

```text
curl: (60) SSL: no alternative certificate subject name matches target hostname
```

The application team reports that the S3 content is healthy and the CloudFront distribution is deployed.

### Reported Symptoms

| Request | Result |
|---|---|
| Correct CloudFront hostname | HTTPS succeeds |
| Incorrect hostname | TLS verification fails |
| CloudFront distribution | Deployed |
| S3 object | Exists |
| Origin Access Control | Working |
| Certificate trust for correct hostname | Valid |
| Certificate name for incorrect hostname | Does not match |

### Customer Impact

- Customers cannot establish trusted HTTPS connections.
- Browsers display certificate warnings.
- API clients may reject requests.
- Automated HTTPS health checks may fail.
- Website access may be interrupted.
- Users may lose confidence in the website's security.
- Application monitoring may not show a corresponding HTTP 5xx error.

### Engineering Responsibility

The Cloud Engineering team must investigate:

- Requested HTTPS hostname.
- DNS resolution.
- CloudFront distribution configuration.
- Viewer certificate association.
- Certificate Subject Alternative Names.
- Certificate validity dates.
- Certificate issuer.
- Certificate trust chain.
- ACM certificate Region.
- CloudFront alternate domain names.
- SNI behavior.
- HTTPS protocol compatibility.

The investigation must preserve certificate verification rather than bypassing security controls.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[CloudFront Domain]
    B --> C[TLS Handshake]
    C --> D[CloudFront Default Certificate]
    D --> E{Hostname Matches Certificate?}
    E -->|Yes| F[TLS Verification Successful]
    F --> G[CloudFront Distribution]
    G -->|SigV4 Signed Request| H[Private S3 Origin]
    H --> I[Website index.html]
    I --> J[HTTP 200 OK]
    J --> A
```

### Healthy Request Workflow

1. The customer requests the assigned CloudFront HTTPS URL.
2. The browser resolves the CloudFront hostname.
3. The browser initiates a TLS handshake.
4. CloudFront presents its default viewer certificate.
5. The browser verifies that the certificate covers the requested hostname.
6. The browser checks certificate trust and validity.
7. TLS negotiation completes successfully.
8. The browser sends its HTTPS application request.
9. CloudFront retrieves the requested content from S3 when needed.
10. CloudFront returns HTTP 200 to the customer.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| Viewer protocol | Redirect HTTP to HTTPS |
| Viewer certificate | CloudFront default |
| Viewer hostname | Assigned cloudfront.net domain |
| Certificate hostname match | Yes |
| Certificate trust | Valid |
| S3 bucket | Private |
| OAC | Attached |
| OAC signing | always |
| HTTP response | 200 OK |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request to Wrong Hostname| B[CloudFront TLS Endpoint]
    B --> C[TLS Certificate Presented]
    C --> D[Client Certificate Verification]
    D --> E{Certificate Covers Requested Hostname?}
    E -->|No| F[Hostname Mismatch]
    F --> G[TLS Verification Failure]
    G --> H[Browser Warning or curl Error]
```

The CloudFront distribution remains deployed.

The private S3 origin continues working.

The CloudFront default certificate remains valid for its intended hostname.

However, the simulated viewer attempts to validate that certificate against a different hostname.

The certificate does not cover the incorrect hostname.

### Fault Comparison

| Component | Healthy | Fault Simulation |
|---|---|---|
| CloudFront distribution | Deployed | Deployed |
| S3 bucket | Healthy | Healthy |
| OAC | Enabled | Enabled |
| Certificate | Valid | Valid |
| Requested hostname | Correct | Incorrect |
| SAN match | Yes | No |
| TLS verification | Successful | Failed |
| HTTP request | Completes | Usually not completed |
| Result | HTTP 200 | TLS error |

### Important

The main lab simulates a viewer-side TLS failure.

It does not create a broken CloudFront distribution or an expired ACM certificate.

The same working CloudFront certificate is intentionally verified against two different hostnames.

---

## 06. Understanding HTTPS and TLS

HTTPS stands for Hypertext Transfer Protocol Secure.

It protects HTTP communication using TLS.

TLS provides:

- Encryption.
- Server authentication.
- Data integrity.
- Protection against many forms of network interception.

### Simplified TLS Handshake

```mermaid
sequenceDiagram
    participant Client as Browser
    participant Server as CloudFront

    Client->>Server: ClientHello + SNI
    Server->>Client: ServerHello + Certificate
    Client->>Client: Validate trust, SAN, and dates
    Client->>Server: Complete TLS key exchange
    Server->>Client: Secure connection established
    Client->>Server: HTTPS GET /index.html
    Server->>Client: HTTP 200 OK
```

### Certificate Validation Checks

| Check | Purpose |
|---|---|
| Hostname | Verify certificate covers requested domain |
| Issuer | Verify issuing certificate authority |
| Trust chain | Verify certificate chains to trusted authority |
| Validity dates | Confirm certificate is currently valid |
| Signature | Verify certificate authenticity |
| TLS protocol | Negotiate a supported secure protocol |

### Important

A TLS failure can prevent the browser from completing an HTTP request.

Therefore, a certificate hostname mismatch does not necessarily produce HTTP 403, 502, or 504.

---

## 07. Understanding Certificate Subject Alternative Names

The Subject Alternative Name extension identifies hostnames covered by an SSL/TLS certificate.

For example:

```text
DNS:app.example.com
DNS:api.example.com
DNS:www.example.com
```

A client requesting `app.example.com` can validate a certificate containing that hostname, assuming all other checks succeed.

A client requesting `admin.example.com` cannot use the same certificate unless that hostname is also covered.

### Certificate Matching Examples

| Certificate SAN | Requested Hostname | Match |
|---|---|---|
| *.cloudfront.net | d123.cloudfront.net | Yes |
| *.cloudfront.net | app.example.com | No |
| *.example.com | app.example.com | Yes |
| *.example.com | api.example.com | Yes |
| *.example.com | api.dev.example.com | No |
| app.example.com | app.example.com | Yes |
| app.example.com | api.example.com | No |

### Wildcard Rule

A wildcard such as:

```text
*.example.com
```

covers one level of subdomain.

It does not automatically cover:

```text
api.dev.example.com
```

or:

```text
example.com
```

### Common Name vs. SAN

Older certificates often used the Common Name field as the main hostname identifier.

Modern certificate validation relies on the Subject Alternative Name extension.

Always inspect SAN entries when troubleshooting CloudFront viewer certificates.

---

## 08. Understanding Server Name Indication

Server Name Indication is a TLS extension that allows a client to identify the hostname it wants during the TLS handshake.

This matters because a CloudFront edge location can serve requests for multiple distributions and domains.

### Example

A client requests:

```text
https://app.example.com
```

During the TLS handshake, the client can send:

```text
SNI = app.example.com
```

CloudFront uses SNI information to help select the appropriate viewer certificate.

### SNI vs. Hostname Verification

| Concept | Purpose |
|---|---|
| SNI | Tells the TLS server which hostname the client requests |
| SAN | Lists hostnames covered by the certificate |
| Certificate verification | Checks trust, validity, and hostname match |
| HTTP Host header | Identifies the HTTP authority after TLS setup |

SNI and HTTP Host are not identical mechanisms.

A TLS certificate problem can occur before the HTTP Host header is processed.

### Important

CloudFront has protections against certain mismatches between SNI, HTTP Host, certificates, and distribution ownership.

Some incorrectly configured requests may receive HTTP 421 or be rejected during TLS negotiation.

---

## 09. Understanding ACM and CloudFront Viewer Certificates

AWS Certificate Manager manages SSL/TLS certificates used with supported AWS services.

For CloudFront custom-domain viewer certificates, ACM certificates must be located in:

```text
us-east-1
```

CloudFront is a global service.

This requirement applies even when the website origin is located in another AWS Region.

### Certificate Requirements

| Requirement | Explanation |
|---|---|
| ACM Region | us-east-1 |
| Certificate status | ISSUED |
| Certificate SAN | Must cover CloudFront alternate hostname |
| Certificate trust | Trusted certificate authority |
| Validity | Not expired |
| Certificate chain | Valid and complete |
| Domain authorization | Domain must be controlled or authorized |

### Default CloudFront Certificate

The assigned CloudFront hostname can use the default certificate.

Example:

```text
d123example.cloudfront.net
```

### Custom Domain Certificate

A custom domain such as:

```text
app.example.com
```

requires a valid certificate covering that hostname.

### Important

CloudFront validates certificate coverage when adding an alternate domain name.

An unrelated certificate cannot simply be attached to a newly configured custom hostname to intentionally reproduce a mismatch.

This lab therefore uses a client-side simulation.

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
- OpenSSL.
- dig.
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
| CloudFront | DeleteOriginAccessControl |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | ListDistributions |
| ACM | ListCertificates, DescribeCertificate (optional) |

### Safety Requirements

- Use an authorized AWS sandbox.
- Create new resources dedicated to Lab 07.
- Do not modify a production CloudFront distribution.
- Do not use a domain you do not control for real DNS or ACM changes.
- Do not disable SSL/TLS verification as a remediation.
- Never expose certificate private keys.
- Keep the S3 bucket private.
- Use OAC to authenticate origin requests.
- Preserve evidence locally.
- Delete temporary AWS resources after testing.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

```bash
sudo apt update
```

Install the required tools.

```bash
sudo apt install -y \
  curl \
  jq \
  openssl \
  ca-certificates \
  dnsutils \
  python3 \
  git
```

Verify installed tools.

```bash
aws --version
curl --version
openssl version
jq --version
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

Create the lab folder.

```bash
mkdir -p 07-cloudfront-https-certificate-error

cd 07-cloudfront-https-certificate-error
```

Create working directories.

```bash
mkdir -p site configs evidence
```

Configure lab variables.

```bash
export INCIDENT_ID="INC-CF-007"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export BUCKET_NAME="cf007-https-${ACCOUNT_ID}-${LAB_SUFFIX}"

export OAC_NAME="cf007-oac-${LAB_SUFFIX}"

export ORIGIN_ID="S3-${BUCKET_NAME}"

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

export TEST_HOST="website-cf007.example.invalid"
```

The test hostname is deliberately invalid and is never registered in DNS.

The cache policy is AWS-managed `CachingDisabled`.

Create `.gitignore`.

```bash
cat > .gitignore <<'EOF'
# Local investigation evidence
evidence/

# Generated AWS configuration
configs/

# Resource identifiers
lab07-resources.env

# Credentials and sensitive files
.env
.env.*
*.pem
*.key
.aws/

# Temporary outputs
*.log
*.tmp
EOF
```

Create `lab07-tools.sh`.

```bash
cat > lab07-tools.sh <<'BASH'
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
      HEALTHY_STATUS TLS_FAULT_EXIT_CODE \
      RECOVERED_STATUS
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab07-resources.env
}
BASH
```

Load the helper.

```bash
source ./lab07-tools.sh
```

Save variables.

```bash
save_lab_env

chmod 600 lab07-resources.env
```

To restore the environment after opening a new terminal:

```bash
cd ~/aws-cloudfront-troubleshooting-labs/07-cloudfront-https-certificate-error

source ./lab07-resources.env
source ./lab07-tools.sh

export AWS_PAGER=""
```

Verify:

```bash
echo "Incident: $INCIDENT_ID"
echo "Bucket: $BUCKET_NAME"
echo "OAC: $OAC_NAME"
echo "Test Hostname: $TEST_HOST"
```

---

## 13. Create the Private Amazon S3 Origin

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

A successful authenticated request normally produces no output.

### Security Verification

| Setting | Expected |
|---|---|
| BlockPublicAcls | true |
| IgnorePublicAcls | true |
| BlockPublicPolicy | true |
| RestrictPublicBuckets | true |
| Anonymous access | Denied |

---

## 14. Create and Upload the HTTPS Website

Create the sample homepage.

```bash
cat > site/index.html <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>CloudFront HTTPS Certificate Lab</title>
</head>
<body>
    <h1>CloudFront HTTPS Lab 07</h1>
    <p>Certificate verification succeeded.</p>
</body>
</html>
EOF
```

Verify the file.

```bash
cat site/index.html
```

Upload the website to S3.

```bash
aws s3 cp site/index.html \
  "s3://${BUCKET_NAME}/index.html" \
  --content-type "text/html" \
  --cache-control "no-store"
```

Verify the object.

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/s3-object-metadata.json
```

Inspect metadata.

```bash
jq '{
  ContentType,
  ContentLength,
  CacheControl,
  ETag
}' evidence/s3-object-metadata.json
```

List objects.

```bash
aws s3 ls "s3://${BUCKET_NAME}/"
```

Expected:

```text
index.html
```

Verify anonymous S3 access is denied.

```bash
curl -sS \
  -o /dev/null \
  -w "Direct S3 HTTP %{http_code}\n" \
  "https://${BUCKET_NAME}.s3.${AWS_REGION}.amazonaws.com/index.html"
```

Expected:

```text
Direct S3 HTTP 403
```

This is correct because the origin must remain private.

---

## 15. Create CloudFront Origin Access Control

Generate the OAC configuration.

```bash
jq -n \
  --arg name "$OAC_NAME" '{
    Name: $name,
    Description: "Lab 07 CloudFront HTTPS Certificate Error",
    SigningProtocol: "sigv4",
    SigningBehavior: "always",
    OriginAccessControlOriginType: "s3"
  }' > configs/oac.json
```

Create the OAC.

```bash
aws cloudfront create-origin-access-control \
  --origin-access-control-config file://configs/oac.json \
  > evidence/oac-created.json
```

Extract the OAC ID.

```bash
export OAC_ID=$(jq -r \
  '.OriginAccessControl.Id' \
  evidence/oac-created.json)
```

Save identifiers.

```bash
save_lab_env
```

Retrieve OAC configuration.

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

Expected relevant settings:

```text
SigningProtocol = sigv4
SigningBehavior = always
OriginAccessControlOriginType = s3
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

We will create a distribution with the CloudFront default viewer certificate.

No custom domain name or ACM certificate is required.

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf007-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg bucket "$BUCKET_NAME" \
  --arg oac "$OAC_ID" \
  --arg cache "$CACHE_POLICY_ID" '{
    CallerReference: $caller,
    Comment: "Lab 07 CloudFront HTTPS Certificate Error",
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

### Distribution Settings

| Configuration | Value |
|---|---|
| Origin Type | Private S3 |
| Origin Authentication | OAC |
| Viewer Protocol | Redirect to HTTPS |
| Viewer Certificate | CloudFront Default |
| Cache Policy | CachingDisabled |
| Alternate Domain Names | None |
| Default Root Object | index.html |
| Allowed Methods | GET, HEAD |

---

## 17. Configure the Private S3 Bucket Policy

CloudFront requires permission to retrieve content from the private S3 bucket.

The bucket policy will authorize only the intended CloudFront distribution.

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

Expected: Both values match.

### Security Explanation

| Element | Purpose |
|---|---|
| CloudFront service principal | Authorizes CloudFront |
| s3:GetObject | Allows object retrieval |
| AWS:SourceArn | Restricts permission to distribution |
| OAC | Signs origin requests |
| Block Public Access | Prevents unintended public access |

---

## 18. Wait for CloudFront Deployment

Wait for the distribution to deploy.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify distribution status.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Domain:DomainName,Enabled:DistributionConfig.Enabled}' \
  --output table
```

Expected:

```text
Status: Deployed
Enabled: True
```

Save the distribution configuration.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

Inspect the viewer certificate.

```bash
jq '.DistributionConfig.ViewerCertificate' \
  evidence/distribution-baseline.json
```

Expected:

```json
{
  "CloudFrontDefaultCertificate": true
}
```

Inspect alternate domain names.

```bash
jq '.DistributionConfig.Aliases // {
  Quantity: 0,
  Items: []
}' evidence/distribution-baseline.json
```

Expected: No custom alternate domain names.

Display the website URL.

```bash
echo "https://${CF_DOMAIN}/index.html"
```

---

## 19. Establish the Healthy HTTPS Baseline

### Test 1 — Request Website Over HTTPS

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.html \
  -w 'HTTP %{http_code} | TLS verification result %{ssl_verify_result}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification result 0
```

### Test 2 — Inspect Website Content

```bash
cat evidence/healthy-body.html
```

Expected HTML includes:

```html
<h1>CloudFront HTTPS Lab 07</h1>
```

### Test 3 — Inspect HTTP Response Headers

```bash
cat evidence/healthy-headers.txt
```

### Test 4 — Inspect TLS Details Using curl

```bash
curl -v \
  "https://${CF_DOMAIN}/index.html" \
  -o /dev/null \
  2> evidence/healthy-curl-tls.txt
```

Inspect TLS information.

```bash
grep -Ei \
  'SSL connection|certificate|subject:|issuer:|subjectAltName|SSL certificate verify ok' \
  evidence/healthy-curl-tls.txt
```

### Test 5 — Record Healthy Status

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

Verify:

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "HEALTHY HTTPS BASELINE VERIFIED"
```

### Healthy Baseline Matrix

| Test | Expected |
|---|---|
| Distribution | Deployed |
| Viewer certificate | CloudFront default |
| HTTPS hostname | Assigned CloudFront hostname |
| Certificate name match | Yes |
| Certificate trust | Valid |
| curl SSL verification result | 0 |
| HTTP response | 200 |
| S3 object | Accessible through CloudFront |
| S3 public access | Denied |

Do not begin fault injection until HTTPS verification succeeds.

---

## 20. Inspect the Healthy TLS Certificate with OpenSSL

### Investigation 1 — Verify TLS Handshake

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$CF_DOMAIN" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null \
  > evidence/openssl-healthy.txt 2>&1
```

### Investigation 2 — Inspect Verification Result

```bash
grep -Ei \
  'Verify return code|Verification|subject=|issuer=' \
  evidence/openssl-healthy.txt
```

Expected:

```text
Verify return code: 0 (ok)
```

### Investigation 3 — Extract Certificate Details

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -showcerts \
  </dev/null \
  2>/dev/null |
openssl x509 \
  -noout \
  -subject \
  -issuer \
  -dates \
  -ext subjectAltName \
  | tee evidence/certificate-details.txt
```

### Investigation 4 — Inspect Certificate SAN

Review:

```bash
cat evidence/certificate-details.txt
```

Look for:

```text
X509v3 Subject Alternative Name
```

The CloudFront default certificate typically covers hostnames under:

```text
*.cloudfront.net
```

### Investigation 5 — Inspect Validity Dates

The certificate output includes:

```text
notBefore=
notAfter=
```

### Certificate Investigation Matrix

| Certificate Field | Finding |
|---|---|
| Subject | Certificate identity |
| Issuer | Trusted certificate authority |
| SAN | Covers assigned CloudFront hostname |
| Not Before | Beginning of validity |
| Not After | End of validity |
| Verification result | 0 (ok) |

### Important

The certificate is valid for the correct CloudFront hostname.

The next step deliberately tests it against a different hostname.

---

## 21. Fault Injection — Simulate Incorrect HTTPS Hostname

We will simulate a client connecting to the real CloudFront endpoint while requesting an incorrect hostname.

### Step 1 — Verify Healthy Hostname

```bash
echo "$CF_DOMAIN"
```

### Step 2 — Verify Fault Hostname

```bash
echo "$TEST_HOST"
```

Expected:

```text
website-cf007.example.invalid
```

### Step 3 — Record Incident Start Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  | tee evidence/incident-start.txt
```

### Step 4 — Send Deliberately Incorrect HTTPS Request

```bash
if curl \
  --noproxy '*' \
  --connect-to "${TEST_HOST}:443:${CF_DOMAIN}:443" \
  --verbose \
  --max-time 20 \
  "https://${TEST_HOST}/index.html" \
  -D evidence/fault-headers.txt \
  -o evidence/fault-body.txt \
  2> evidence/fault-curl-tls.txt
then
  export TLS_FAULT_EXIT_CODE=0
  echo "UNEXPECTED: TLS request succeeded"
else
  export TLS_FAULT_EXIT_CODE=$?
  echo "TLS request failed with curl exit code $TLS_FAULT_EXIT_CODE"
fi
```

### Understanding the Command

The `--connect-to` option changes the network connection destination.

It does not change the URL hostname used for SNI, certificate verification, or HTTP authority.

In this test:

| Component | Value |
|---|---|
| Network destination | Actual CloudFront distribution |
| Requested URL hostname | Incorrect test hostname |
| TLS SNI hostname | Incorrect test hostname |
| Certificate verification hostname | Incorrect test hostname |

CloudFront may reject the unexpected SNI hostname before normal certificate validation completes.

Therefore, the exact curl error may vary.

The next OpenSSL experiment provides a controlled hostname comparison using the real CloudFront SNI hostname.

### Step 5 — Inspect curl Error

```bash
cat evidence/fault-curl-tls.txt
```

A possible error:

```text
curl: (60) SSL: no alternative certificate subject name matches target hostname
```

Other TLS handshake errors may appear if CloudFront rejects the unrecognized hostname.

### Step 6 — Record Exit Code

```bash
echo "$TLS_FAULT_EXIT_CODE"
```

A certificate verification failure commonly produces:

```text
60
```

### Step 7 — Inspect Relevant Error Text

```bash
grep -Ei \
  'certificate|SSL|TLS|subject|handshake|verify|error' \
  evidence/fault-curl-tls.txt
```

### Fault Verification Matrix

| Component | Healthy | Fault Simulation |
|---|---|---|
| CloudFront distribution | Deployed | Deployed |
| S3 origin | Healthy | Healthy |
| Network endpoint | CloudFront | CloudFront |
| Requested hostname | Correct | Incorrect |
| Certificate coverage | Valid | Mismatch |
| TLS verification | Successful | Failed or handshake rejected |
| HTTP request | Completed | Usually not completed |

### Important

Do not use `curl -k` or `--insecure` to make this request succeed.

Disabling verification would hide the security problem instead of fixing it.

---

## 22. Reproduce Hostname Mismatch with OpenSSL

This experiment isolates certificate hostname verification more directly.

We keep the actual CloudFront hostname for TLS SNI but deliberately verify the certificate against the wrong hostname.

### Test 1 — Correct Hostname Verification

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$CF_DOMAIN" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null \
  > evidence/openssl-correct-hostname.txt 2>&1
```

Inspect:

```bash
grep "Verify return code" \
  evidence/openssl-correct-hostname.txt
```

Expected:

```text
Verify return code: 0 (ok)
```

### Test 2 — Incorrect Hostname Verification

```bash
if openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$TEST_HOST" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null \
  > evidence/openssl-wrong-hostname.txt 2>&1
then
  echo "UNEXPECTED: Wrong-hostname verification succeeded"
else
  echo "EXPECTED: Certificate verification failed"
fi
```

### Test 3 — Inspect Verification Error

```bash
grep -Ei \
  'verify error|hostname mismatch|verification error|Verify return code' \
  evidence/openssl-wrong-hostname.txt
```

Expected error resembles:

```text
verify error:num=62:hostname mismatch
```

The exact OpenSSL message may vary.

### Test 4 — Compare Healthy and Faulty Results

```bash
grep -Ei \
  'Verify return code|hostname mismatch|verify error' \
  evidence/openssl-correct-hostname.txt \
  evidence/openssl-wrong-hostname.txt \
  | tee evidence/tls-verification-comparison.txt
```

### Investigation Comparison

| Test | SNI | Hostname Verified | Expected |
|---|---|---|---|
| Healthy | CloudFront domain | CloudFront domain | Pass |
| Fault | CloudFront domain | Incorrect test hostname | Fail |

### Key Finding

The certificate is valid for the actual CloudFront hostname.

The failure occurs only because the verification hostname does not match the certificate.

This confirms the simulated root cause.

---

## 23. Investigate CloudFront, DNS, and Certificate Configuration

### Investigation 1 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

### Investigation 2 — Inspect Viewer Certificate

```bash
jq '.DistributionConfig.ViewerCertificate' \
  evidence/distribution-investigation.json
```

Expected:

```json
{
  "CloudFrontDefaultCertificate": true
}
```

### Investigation 3 — Inspect Alternate Domain Names

```bash
jq '.DistributionConfig.Aliases // {
  Quantity: 0,
  Items: []
}' evidence/distribution-investigation.json
```

Expected: No alternate domain names.

### Investigation 4 — Verify Distribution Domain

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

The values should match.

### Investigation 5 — Verify HTTPS Viewer Policy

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

### Investigation 6 — Verify DNS Resolution

```bash
dig "$CF_DOMAIN" \
  > evidence/cloudfront-dns.txt
```

Display addresses:

```bash
dig +short "$CF_DOMAIN"
```

CloudFront may return different IP addresses depending on DNS resolution and network conditions.

### Investigation 7 — Verify Application Availability

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200
```

### Investigation 8 — Verify S3 Object Exists

```bash
aws s3api head-object \
  --bucket "$BUCKET_NAME" \
  --key index.html \
  > evidence/object-investigation.json
```

### Investigation 9 — Verify OAC Signing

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

### Investigation 10 — Inspect ACM Certificates

This is a read-only investigation.

```bash
aws acm list-certificates \
  --region us-east-1 \
  --output table \
  > evidence/acm-certificates.txt
```

The CloudFront default certificate does not need to appear as a certificate managed in your ACM account.

### Investigation Summary

| Component | Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| Viewer certificate | CloudFront default | Healthy |
| Alternate domain names | None | Expected |
| Assigned domain | Correct | Healthy |
| S3 origin | Available | Healthy |
| OAC | Signing enabled | Healthy |
| DNS for CloudFront hostname | Resolves | Healthy |
| Correct hostname verification | Pass | Healthy |
| Incorrect hostname verification | Fail | Fault |
| Root cause | Hostname mismatch | Confirmed |

---

## 24. Root Cause Analysis

### Primary Root Cause

The viewer-side TLS certificate validation fails because the requested hostname does not match the hostname covered by the certificate presented by CloudFront.

The CloudFront default certificate is intended for assigned CloudFront hostnames.

The test hostname:

```text
website-cf007.example.invalid
```

is not covered by that certificate.

### Contributing Factors in Real Production Incidents

- Missing custom domain certificate.
- Incorrect ACM certificate association.
- Incorrect alternate domain configuration.
- DNS pointing to the wrong HTTPS endpoint.
- Expired imported certificate.
- Incorrect certificate SAN.
- Incomplete custom-domain deployment validation.
- Inadequate HTTPS smoke testing.

These are possible production causes, not faults introduced into AWS during this simulation.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did HTTPS verification fail? | The certificate did not cover the requested hostname. |
| Why was the hostname not covered? | The viewer used a hostname different from the assigned CloudFront hostname. |
| Why did the default certificate not match? | The default certificate covers CloudFront hostnames, not arbitrary custom domains. |
| Why was a matching custom certificate unavailable? | This lab intentionally did not configure a custom domain or ACM certificate. |
| How can production incidents be prevented? | Validate ACM status, certificate SANs, CloudFront aliases, DNS, and HTTPS connectivity before deployment. |

### Root Cause Statement

The simulated HTTPS certificate error occurred because the TLS certificate presented for the CloudFront distribution did not contain the deliberately incorrect hostname used by the test client.

### Root Cause Matrix

| Component | Finding |
|---|---|
| Primary service | CloudFront |
| Failure layer | Viewer TLS |
| Origin health | Healthy |
| Certificate validity | Valid for correct hostname |
| Incorrect test hostname | Not covered |
| Root cause | Certificate hostname mismatch |
| Remediation | Use correct hostname or properly configure custom-domain HTTPS |

---

## 25. Remediation — Restore the Correct HTTPS Hostname

For the main lab, no CloudFront configuration change is required.

The distribution and default viewer certificate are healthy.

The remediation is to use the correct CloudFront HTTPS hostname.

### Step 1 — Display the Correct Hostname

```bash
echo "$CF_DOMAIN"
```

### Step 2 — Test Correct HTTPS URL

```bash
curl -sS \
  -D evidence/recovery-headers.txt \
  -o evidence/recovery-body.html \
  -w 'HTTP %{http_code} | TLS verification result %{ssl_verify_result}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification result 0
```

### Step 3 — Inspect Response Body

```bash
cat evidence/recovery-body.html
```

Expected:

```html
<h1>CloudFront HTTPS Lab 07</h1>
```

### Step 4 — Verify TLS Trust

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$CF_DOMAIN" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null \
  > evidence/openssl-recovery.txt 2>&1
```

Inspect:

```bash
grep "Verify return code" \
  evidence/openssl-recovery.txt
```

Expected:

```text
Verify return code: 0 (ok)
```

### Step 5 — Record Recovered Status

```bash
export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/index.html")
```

Verify:

```bash
test "$RECOVERED_STATUS" = "200" \
  && echo "HTTPS CERTIFICATE VERIFICATION RECOVERED"
```

### Step 6 — Save Environment

```bash
save_lab_env
```

### Step 7 — Record Recovery Time

```bash
date -u '+%Y-%m-%dT%H:%M:%SZ' \
  > evidence/incident-recovery.txt
```

### Recovery Matrix

| Check | Fault Simulation | Recovery |
|---|---|---|
| Requested hostname | Incorrect | Correct |
| Certificate match | No | Yes |
| TLS verification | Failed | Passed |
| HTTP response | Not normally completed | 200 |
| Distribution | Healthy | Healthy |
| S3 origin | Private | Private |

### Important Security Requirement

Do not use:

```bash
curl -k https://example.com
```

as a permanent remediation.

The `-k` option disables certificate verification.

It does not repair the certificate or hostname configuration.

---

## 26. Optional Production Remediation — Custom Domain with ACM

This section explains how to configure a real custom HTTPS hostname.

**It is optional and is not required for the main lab.**

Only perform these steps if you own or are authorized to administer the domain.

### Production Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS app.example.com| B[DNS Record]
    B --> C[CloudFront Distribution]
    C --> D[ACM Viewer Certificate]
    D --> E{Certificate SAN Matches?}
    E -->|Yes| F[Trusted HTTPS Connection]
    F --> G[CloudFront OAC]
    G --> H[Private S3 Origin]
    H --> I[HTTP 200 OK]
```

### Step 1 — Identify the Real Domain

Replace the placeholder with a domain you control.

```bash
export CUSTOM_DOMAIN="YOUR-OWNED-HOSTNAME"
```

Example format:

```text
app.yourdomain.com
```

Do not request certificates or modify DNS for domains you do not control.

### Step 2 — Check ACM Certificates in us-east-1

```bash
aws acm list-certificates \
  --region us-east-1 \
  --query 'CertificateSummaryList[].{
    Domain:DomainName,
    ARN:CertificateArn
  }' \
  --output table
```

### Step 3 — Request a Certificate if Necessary

For a real authorized domain:

```bash
export ACM_CERT_ARN=$(aws acm request-certificate \
  --domain-name "$CUSTOM_DOMAIN" \
  --validation-method DNS \
  --region us-east-1 \
  --query CertificateArn \
  --output text)
```

### Step 4 — Retrieve DNS Validation Information

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.DomainValidationOptions[].ResourceRecord' \
  --output json
```

Create the returned DNS validation record at your authoritative DNS provider.

Do not invent or guess validation records.

### Step 5 — Verify Certificate Status

```bash
aws acm describe-certificate \
  --certificate-arn "$ACM_CERT_ARN" \
  --region us-east-1 \
  --query 'Certificate.{
    Status:Status,
    Domain:DomainName,
    SANs:SubjectAlternativeNames,
    NotBefore:NotBefore,
    NotAfter:NotAfter
  }' \
  --output json
```

Expected status after successful DNS validation:

```text
ISSUED
```

Verify that the SAN covers the custom hostname.

### Step 6 — Retrieve Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/custom-domain-current.json
```

Extract current ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' configs/custom-domain-current.json)
```

### Step 7 — Generate the Custom Certificate Configuration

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

### Step 8 — Apply Only After Validation

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$DIST_ETAG" \
  --distribution-config file://configs/custom-domain-fixed.json \
  > evidence/custom-domain-update.json
```

Wait for deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Step 9 — Configure DNS

Create the appropriate DNS record at the provider controlling your domain.

For a subdomain, a CNAME may point to:

```bash
echo "$CF_DOMAIN"
```

For a zone apex, use an appropriate DNS-provider-supported alias mechanism.

### Step 10 — Verify DNS

```bash
dig "$CUSTOM_DOMAIN"
```

### Step 11 — Verify HTTPS

```bash
curl -v \
  "https://${CUSTOM_DOMAIN}/index.html"
```

### Step 12 — Verify Certificate Hostname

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

### Production Configuration Checklist

| Requirement | Expected |
|---|---|
| Domain ownership | Authorized |
| ACM Region | us-east-1 |
| ACM Status | ISSUED |
| Certificate SAN | Matches hostname |
| CloudFront alias | Matches hostname |
| CloudFront viewer certificate | Correct ACM certificate |
| DNS record | Points to intended CloudFront distribution |
| HTTPS validation | Successful |
| Application response | HTTP 200 |

### Important Cleanup Note

If you complete these optional steps, delete the temporary DNS records and any test ACM certificate you created after it is no longer associated with CloudFront.

Do not delete certificates or DNS records that are shared with production applications.

---

## 27. Recovery Verification, Evidence, and Monitoring

### Verification 1 — Test Correct HTTPS Hostname

```bash
curl -sS \
  -D evidence/final-headers.txt \
  -o evidence/final-body.html \
  -w 'HTTP %{http_code} | TLS verification result %{ssl_verify_result}\n' \
  "https://${CF_DOMAIN}/index.html"
```

Expected:

```text
HTTP 200 | TLS verification result 0
```

### Verification 2 — Confirm TLS Certificate Validation

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$CF_DOMAIN" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null \
  > evidence/final-openssl.txt 2>&1
```

```bash
grep "Verify return code" \
  evidence/final-openssl.txt
```

Expected:

```text
Verify return code: 0 (ok)
```

### Verification 3 — Confirm Application Response

```bash
grep "CloudFront HTTPS Lab 07" \
  evidence/final-body.html
```

### Verification 4 — Verify S3 Remains Private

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

### Verification 5 — Create Incident Summary

```bash
jq -n \
  --arg incident "$INCIDENT_ID" \
  --arg distribution "$DIST_ID" \
  --arg cloudfrontDomain "$CF_DOMAIN" \
  --arg testHost "$TEST_HOST" \
  --arg bucket "$BUCKET_NAME" \
  --arg healthy "$HEALTHY_STATUS" \
  --arg recovered "$RECOVERED_STATUS" \
  --arg faultExit "$TLS_FAULT_EXIT_CODE" '{
    IncidentId: $incident,
    Scenario: "CloudFront HTTPS Certificate Error",
    DistributionId: $distribution,
    CloudFrontDomain: $cloudfrontDomain,
    SimulatedIncorrectHostname: $testHost,
    S3Bucket: $bucket,
    HealthyHTTPStatus: $healthy,
    FaultCurlExitCode: $faultExit,
    RecoveredHTTPStatus: $recovered,
    RootCause: "Certificate hostname mismatch",
    Remediation: "Use matching HTTPS hostname or configure custom viewer certificate",
    FaultScope: "Client-side TLS simulation",
    S3OriginRemainedPrivate: true
  }' > evidence/incident-summary.json
```

Inspect:

```bash
jq . evidence/incident-summary.json
```

### Monitoring Considerations

CloudFront HTTP metrics do not necessarily capture viewer-side TLS certificate failures.

A client that rejects a certificate may never complete an HTTP request.

### Recommended Production Monitoring

| Monitoring Area | Purpose |
|---|---|
| Synthetic HTTPS checks | Detect public hostname failures |
| Certificate expiration | Detect expiring certificates |
| ACM renewal status | Detect renewal problems |
| Certificate SAN validation | Confirm hostname coverage |
| DNS monitoring | Detect incorrect routing |
| CloudTrail | Detect configuration changes |
| CloudFront Requests | Monitor completed viewer requests |
| CloudFront 4xx/5xx | Investigate HTTP errors |
| Application health checks | Verify content availability |

### Important

A CloudFront distribution can report `Deployed` while a customer-facing custom hostname has a DNS or certificate-related problem.

Infrastructure state and actual HTTPS endpoint validation must be checked separately.

---

## 28. Cloud Security, Prevention, Cost Management, and Cleanup

### 28.1 Cloud Security Considerations

HTTPS certificate errors should not be resolved by disabling verification.

Avoid:

- Using `curl -k` as a permanent workaround.
- Disabling certificate validation in applications.
- Ignoring certificate expiration warnings.
- Using self-signed certificates for public production HTTPS without an appropriate trust configuration.
- Exposing certificate private keys.
- Modifying unrelated CloudFront distributions.
- Deleting production ACM certificates.
- Changing DNS without authorization.
- Making private S3 origins publicly accessible.
- Ignoring CloudTrail configuration changes.

### Security Controls

| Security Control | Purpose |
|---|---|
| HTTPS | Encrypt viewer communication |
| TLS certificate verification | Authenticate server identity |
| SAN validation | Confirm requested hostname |
| SNI | Help select correct certificate |
| ACM | Certificate lifecycle management |
| ACM Region validation | Ensure certificate works with CloudFront |
| CloudFront aliases | Associate custom hostnames |
| DNS validation | Prove domain control |
| OAC | Protect private S3 origin |
| IAM least privilege | Restrict configuration changes |
| CloudTrail | Audit AWS management activity |

### 28.2 Preventive Controls

#### Check HTTPS Certificate Verification

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  -verify_hostname "$CF_DOMAIN" \
  -verify_return_error \
  -CApath /etc/ssl/certs \
  </dev/null
```

#### Check Certificate Expiration

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  </dev/null \
  2>/dev/null |
openssl x509 \
  -noout \
  -dates
```

#### Check Certificate SAN

```bash
openssl s_client \
  -connect "${CF_DOMAIN}:443" \
  -servername "$CF_DOMAIN" \
  </dev/null \
  2>/dev/null |
openssl x509 \
  -noout \
  -ext subjectAltName
```

#### Verify HTTPS Application Response

```bash
curl --fail --silent --show-error \
  "https://${CF_DOMAIN}/index.html" \
  | grep "CloudFront HTTPS Lab 07"
```

#### Verify Distribution Certificate Settings

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.ViewerCertificate' \
  --output json
```

### 28.3 Cost Management

| Resource | Potential Cost |
|---|---|
| CloudFront | Requests and data transfer |
| S3 | Storage and requests |
| OAC | No separate OAC charge |
| CloudFront default certificate | No separate certificate charge |
| ACM | Depends on certificate type and usage |
| Route 53 | Optional DNS charges |
| CloudWatch | Optional monitoring charges |
| EC2 | Not created |
| ALB | Not created |
| NAT gateway | Not created |

The main lab does not create a new ACM certificate or DNS records.

Always check current AWS pricing before deploying optional resources.

### 28.4 Cleanup — Restore Environment

```bash
source lab07-resources.env
export AWS_PAGER=""
```

### 28.5 Verify Resource Identifiers

```bash
echo "Distribution: $DIST_ID"
echo "OAC: $OAC_ID"
echo "Bucket: $BUCKET_NAME"
```

Confirm that the S3 bucket name starts with:

```text
cf007-https-
```

Only delete resources created for this lab.

### 28.6 Retrieve Current Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-before-cleanup.json
```

Extract current ETag.

```bash
export DIST_ETAG=$(jq -r \
  '.ETag' evidence/distribution-before-cleanup.json)
```

### 28.7 Disable CloudFront Distribution

Generate disabled configuration.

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

### 28.8 Wait for Disabled Distribution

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

### 28.9 Delete Distribution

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

Verify:

```bash
aws cloudfront list-distributions \
  --query "DistributionList.Items[?Id=='$DIST_ID'].Id"
```

Expected after deletion is reflected:

```json
[]
```

### 28.10 Delete OAC

Retrieve current OAC ETag.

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

If AWS reports that the OAC is still in use, verify the CloudFront distribution is fully deleted before retrying.

### 28.11 Delete S3 Objects

List objects.

```bash
aws s3 ls "s3://${BUCKET_NAME}/" \
  --recursive
```

Delete:

```bash
aws s3 rm "s3://${BUCKET_NAME}/" \
  --recursive
```

### 28.12 Delete S3 Bucket Policy

```bash
aws s3api delete-bucket-policy \
  --bucket "$BUCKET_NAME"
```

### 28.13 Delete S3 Bucket

```bash
aws s3api delete-bucket \
  --bucket "$BUCKET_NAME" \
  --region "$AWS_REGION"
```

### 28.14 Verify Deletion

```bash
aws s3api head-bucket \
  --bucket "$BUCKET_NAME"
```

Expected: The bucket is no longer available.

This assumes S3 Versioning was not enabled during the lab.

If you used the optional custom-domain exercise, also remove only the test DNS records and test ACM certificates you created, after they are no longer associated with CloudFront.

### Final Cleanup Matrix

| Resource | Expected Final State |
|---|---|
| CloudFront distribution | Deleted |
| OAC | Deleted |
| S3 objects | Deleted |
| Bucket policy | Removed |
| S3 bucket | Deleted |
| Test ACM certificate | None created by main lab |
| Test DNS records | None created by main lab |
| Local evidence | Retained privately |
| Generated configurations | Excluded from Git |
| Production resources | Unchanged |

---

## 29. Interview Preparation

### Question 1 — What causes a CloudFront HTTPS certificate error?

Common causes include certificate hostname mismatches, expired certificates, untrusted issuers, incorrect certificate chains, and misconfigured alternate domain names or DNS records.

### Question 2 — What caused the failure in this lab?

We intentionally verified the CloudFront certificate against a hostname not covered by its Subject Alternative Names.

### Question 3 — What is the difference between a viewer TLS error and an origin TLS error?

A viewer TLS error occurs between the customer and CloudFront.

An origin TLS error occurs between CloudFront and its backend origin.

Origin-side TLS failures can cause HTTP 502.

### Question 4 — What is a certificate SAN?

Subject Alternative Name identifies hostnames covered by an SSL/TLS certificate.

### Question 5 — What is SNI?

Server Name Indication lets a TLS client specify the hostname it wants to access during the TLS handshake.

### Question 6 — Why is SNI important for CloudFront?

CloudFront can serve multiple hostnames and distributions through shared infrastructure.

SNI helps CloudFront select the appropriate TLS certificate.

### Question 7 — Why must CloudFront viewer ACM certificates be in us-east-1?

CloudFront uses ACM certificates from the US East (N. Virginia) Region for custom viewer HTTPS configurations.

### Question 8 — What does curl exit code 60 mean?

It indicates that certificate verification failed.

The cause may be a hostname mismatch, trust-chain problem, or another certificate verification error.

### Question 9 — How do you inspect a website's certificate?

```bash
openssl s_client \
  -connect example.com:443 \
  -servername example.com \
  -showcerts \
  </dev/null
```

The certificate can then be examined using `openssl x509`.

### Question 10 — How do you verify a certificate hostname?

```bash
openssl s_client \
  -connect example.com:443 \
  -servername example.com \
  -verify_hostname example.com \
  -verify_return_error \
  </dev/null
```

### Question 11 — What does Verify return code: 0 (ok) mean?

OpenSSL successfully verified the certificate according to the specified trust and hostname checks.

### Question 12 — What causes a hostname mismatch?

The certificate does not cover the hostname the client is trying to verify.

### Question 13 — What is the difference between Common Name and SAN?

The Common Name is part of the certificate subject.

The SAN extension identifies the hostnames the certificate covers and is the primary field used by modern clients for hostname validation.

### Question 14 — Can CloudFront use a certificate from ACM in another Region?

For viewer-side ACM certificates on CloudFront, the certificate must be in `us-east-1`.

Origin-side TLS certificates follow different requirements.

### Question 15 — What is an alternate domain name in CloudFront?

An alternate domain name is a custom hostname associated with a CloudFront distribution.

Example:

```text
app.example.com
```

### Question 16 — Can you attach a certificate that does not cover the alternate domain?

CloudFront validates certificate coverage when adding alternate domain names and can reject invalid configurations.

### Question 17 — Why is curl -k not a valid solution?

It disables certificate verification and hides the security problem.

The correct solution is to repair the hostname, certificate, and DNS configuration.

### Question 18 — Can DNS resolve while HTTPS fails?

Yes.

DNS resolution and TLS certificate verification are separate operations.

A hostname can resolve to an HTTPS endpoint presenting a certificate for a different hostname.

### Question 19 — Why might HTTP metrics not detect certificate failures?

TLS verification can fail before an HTTP request is completed.

Therefore, HTTP 4xx and 5xx metrics alone cannot detect every viewer-side HTTPS problem.

### Question 20 — How would you explain this lab during an interview?

I created a CloudFront distribution connected to a private Amazon S3 origin using Origin Access Control.

I verified that the website worked over HTTPS using CloudFront's assigned hostname and default viewer certificate.

I then simulated a certificate hostname mismatch by connecting to CloudFront while validating its certificate against an incorrect hostname.

Using curl and OpenSSL, I investigated TLS verification, Subject Alternative Names, certificate validity, issuer information, and SNI.

I confirmed that the CloudFront distribution and S3 origin were healthy and isolated the failure to the certificate hostname mismatch.

I restored the correct HTTPS hostname, verified certificate trust and HTTP 200, and reviewed the production configuration requirements for ACM certificates, CloudFront alternate domain names, and DNS.

The lab demonstrated viewer-side TLS troubleshooting, certificate analysis, secure CDN architecture, root cause identification, and incident recovery.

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
└── 07-cloudfront-https-certificate-error/
    ├── README.md
    ├── .gitignore
    ├── lab07-tools.sh
    │
    ├── site/
    │   └── index.html
    │
    ├── configs/                         # Local only
    │   ├── oac.json
    │   ├── distribution.json
    │   ├── bucket-policy.json
    │   ├── custom-domain-current.json
    │   ├── custom-domain-fixed.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                        # Local only
    │   ├── public-access.json
    │   ├── s3-object-metadata.json
    │   ├── oac-created.json
    │   ├── oac-baseline.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── bucket-policy.json
    │   ├── healthy-headers.txt
    │   ├── healthy-body.html
    │   ├── healthy-curl-tls.txt
    │   ├── openssl-healthy.txt
    │   ├── certificate-details.txt
    │   ├── fault-headers.txt
    │   ├── fault-body.txt
    │   ├── fault-curl-tls.txt
    │   ├── openssl-correct-hostname.txt
    │   ├── openssl-wrong-hostname.txt
    │   ├── tls-verification-comparison.txt
    │   ├── distribution-investigation.json
    │   ├── cloudfront-dns.txt
    │   ├── object-investigation.json
    │   ├── acm-certificates.txt
    │   ├── recovery-headers.txt
    │   ├── recovery-body.html
    │   ├── openssl-recovery.txt
    │   ├── final-headers.txt
    │   ├── final-body.html
    │   ├── final-openssl.txt
    │   └── incident-summary.json
    │
    └── lab07-resources.env              # Local only
```

The optional custom-domain configuration files appear only if that extension is completed.

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Customer Reports HTTPS Certificate Error] --> B[Reproduce HTTPS Request]
    B --> C[Inspect curl Error]
    C --> D[Inspect TLS Certificate with OpenSSL]
    D --> E[Check Certificate SAN]
    E --> F[Check Requested Hostname]
    F --> G[Inspect SNI and Certificate Verification]
    G --> H[Inspect CloudFront Viewer Certificate]
    H --> I[Verify DNS and Custom Domain Settings]
    I --> J{Hostname Covered by Certificate?}
    J -->|No| K[Correct Hostname or Certificate]
    J -->|Yes| L[Investigate Trust Chain and Validity]
    K --> M[Verify HTTPS]
    L --> M
    M --> N[Verify HTTP 200]
    N --> O[Review Security and Monitoring]
    O --> P[Clean Up Lab Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN HTTPS troubleshooting |
| Cloud Security | TLS certificate validation |
| Amazon CloudFront | Viewer certificate configuration |
| Amazon CloudFront | Alternate domain name investigation |
| AWS ACM | Certificate status and SAN inspection |
| Amazon S3 | Private origin configuration |
| AWS IAM | Distribution-specific bucket policy |
| Networking | DNS, HTTPS, TLS, SNI |
| Linux | curl, OpenSSL, dig, jq |
| Bash | Variables, automation, evidence collection |
| AWS CLI | Infrastructure and security investigation |
| Incident Response | Five Whys and root cause analysis |
| DevSecOps | HTTPS deployment validation |
| Monitoring | Synthetic HTTPS checks |
| FinOps | Temporary resource cleanup |

### Lessons Learned

- Viewer-side and origin-side TLS failures are different.
- A valid certificate may not be valid for every hostname.
- Certificate SANs determine hostname coverage.
- SNI helps servers select an appropriate certificate.
- DNS resolution does not guarantee HTTPS certificate validity.
- CloudFront default certificates are intended for assigned CloudFront hostnames.
- Custom CloudFront domains require matching certificates.
- ACM viewer certificates for CloudFront must be in us-east-1.
- Certificate expiration and renewal should be monitored.
- TLS verification can fail before HTTP request processing.
- Disabling certificate verification is not a secure remediation.
- CloudFront can reject incorrect custom-domain certificate configurations.
- Proper HTTPS testing should be part of deployment validation.
- Private S3 origins should remain protected during troubleshooting.
- Temporary AWS resources should be deleted after testing.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-007 |
| Original Symptom | HTTPS certificate validation failure |
| Failure Layer | Viewer TLS |
| Healthy Hostname | Assigned CloudFront domain |
| Fault Hostname | Incorrect simulated hostname |
| Root Cause | Certificate hostname mismatch |
| Certificate Trust | Valid for correct hostname |
| Primary Remediation | Restore correct HTTPS hostname |
| Production Remediation | Valid ACM certificate, alias, and DNS |
| Expected HTTP Status | 200 |
| Expected TLS Verification | Pass |
| S3 Origin Security | Preserved |
| Preventive Action | Certificate and DNS validation |
| Cleanup | Delete temporary AWS resources |

### Final Outcome

This lab demonstrates how an HTTPS certificate hostname mismatch can prevent customers from establishing a trusted connection with Amazon CloudFront even when the distribution and application origin remain healthy.

Successful completion requires establishing a working HTTPS baseline, inspecting certificate details, reproducing the mismatch, identifying the incorrect hostname, verifying successful TLS authentication using the correct hostname, and cleaning up temporary AWS resources.

The optional production workflow demonstrates how ACM certificates, CloudFront alternate domain names, and DNS must work together to support trusted HTTPS custom domains.

The troubleshooting methodology applies to production websites, APIs, custom CDN domains, secure web applications, and Cloud Security Engineering operations.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront SSL/TLS Certificate Requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html)
- [Configure CloudFront Alternate Domain Names and HTTPS](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-procedures.html)
- [CloudFront Alternate Domain Name Requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/CNAMEs.html)
- [CloudFront ViewerCertificate API](https://docs.aws.amazon.com/cloudfront/latest/APIReference/API_ViewerCertificate.html)
- [Choose How CloudFront Serves HTTPS](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-https-dedicated-ip-or-sni.html)
- [Troubleshoot CloudFront Distribution Issues](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/troubleshooting-distributions.html)
- [CloudFront HTTP 502 Troubleshooting](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-502-bad-gateway.html)
- [AWS Certificate Manager User Guide](https://docs.aws.amazon.com/acm/latest/userguide/acm-overview.html)
- [AWS CLI ACM Reference](https://docs.aws.amazon.com/cli/latest/reference/acm/)
- [AWS CLI CloudFront Reference](https://docs.aws.amazon.com/cli/latest/reference/cloudfront/)
- [Restrict Access to an S3 Origin Using OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon S3 Pricing](https://aws.amazon.com/s3/pricing/)

---

**Lab 07 — Amazon CloudFront HTTPS Certificate Error**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting