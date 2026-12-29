# Amazon CloudFront — Production Troubleshooting Labs

**12 Hands-On AWS Cloud Engineering and Cloud Security Engineering Labs**

## Overview

This repository contains 12 production-style troubleshooting labs focused on Amazon CloudFront, AWS's content delivery network (CDN) service.

The labs demonstrate how to investigate, reproduce, diagnose, remediate, verify, and document real-world CloudFront operational and security problems using AWS CLI, Linux Bash, curl, DNS tools, and related AWS services.

Amazon CloudFront accelerates the delivery of websites, APIs, images, videos, and other content by distributing requests across AWS's global edge network.

It integrates with services such as Amazon S3, Application Load Balancer, Amazon Route 53, AWS Certificate Manager (ACM), AWS WAF, and Amazon CloudWatch.

However, incorrect CloudFront configurations can cause HTTP errors, inaccessible origins, stale cached content, TLS certificate failures, unauthorized access, and failed origin failover.

This repository is designed to develop the troubleshooting skills required for Cloud Engineers, Cloud Operations Engineers, DevOps Engineers, Cloud Security Engineers, and Site Reliability Engineers.

Each lab uses a practical incident-response approach:

**Healthy Baseline → Fault Injection → Investigation → Root Cause Analysis → Remediation → Verification → Cleanup**

The objective is to understand not only how to fix CloudFront failures, but also why they occur and how to prevent them in production.

---

## 01. Skills and Technologies

### AWS Services

- Amazon CloudFront
- Amazon S3
- AWS Identity and Access Management (IAM)
- CloudFront Origin Access Control (OAC)
- AWS Certificate Manager (ACM)
- Amazon Route 53
- AWS WAF
- Amazon CloudWatch
- AWS CloudTrail
- Elastic Load Balancing
- AWS Key Management Service (KMS), where applicable

### Tools

- AWS CLI v2
- WSL2 Ubuntu
- Linux Bash
- curl
- jq
- dig
- nslookup
- openssl
- Git and GitHub

### Engineering Skills

- CDN architecture
- HTTP status code troubleshooting
- Origin connectivity investigation
- S3 origin security
- IAM resource-based policies
- HTTP caching and TTL analysis
- Cache invalidation
- HTTPS and TLS troubleshooting
- DNS investigation
- AWS WAF troubleshooting
- Signed URL authorization
- Origin failover
- Root cause analysis
- Production incident documentation
- Cost management
- Safe infrastructure cleanup

---

## 02. Amazon CloudFront Architecture

```text
                     Internet Users
                           |
                           v
                       DNS Lookup
                           |
                           v
                   Amazon CloudFront
                    Global Edge Network
                           |
               +-----------+-----------+
               |                       |
               v                       v
          Cache Hit                 Cache Miss
               |                       |
               v                       v
       Return Cached Object       Origin Request
                                       |
                           +-----------+-----------+
                           |                       |
                           v                       v
                      Amazon S3               Custom Origin
                           |                 ALB / Web Server
                           |                       |
                           +-----------+-----------+
                                       |
                                       v
                                Origin Response
                                       |
                                       v
                                 CloudFront Cache
                                       |
                                       v
                                  End User
```

### Request Flow

1. The viewer requests a website or object.
2. DNS directs the viewer to CloudFront.
3. CloudFront checks the selected cache behavior.
4. If the object is cached and valid, CloudFront serves it.
5. Otherwise, CloudFront requests the object from the configured origin.
6. CloudFront processes the origin response.
7. Eligible content is cached according to the cache configuration.
8. CloudFront sends the response to the viewer.

### Security Components

| Component | Purpose |
|---|---|
| CloudFront | Content delivery and edge caching |
| Amazon S3 | Private content storage |
| Origin Access Control | Signed access to supported S3 origins |
| AWS WAF | Web request filtering |
| ACM | TLS certificate management |
| IAM | AWS administrative permissions |
| CloudWatch | Metrics and observability |
| Signed URLs | Restricted viewer access |
| Origin failover | Application availability |

---

## 03. Troubleshooting Labs

| Lab | Scenario | Primary Focus | Difficulty |
|---|---|---|---|
| 01 | CloudFront 403 AccessDenied | S3 permissions, OAC, origin access | Beginner |
| 02 | CloudFront 404 Not Found | Missing objects, paths, cache errors | Beginner |
| 03 | CloudFront 502 Bad Gateway | Origin TLS, DNS, connectivity | Intermediate |
| 04 | CloudFront 504 Gateway Timeout | Origin timeout and network response | Intermediate |
| 05 | Origin Access Control Failure | CloudFront-to-S3 authorization | Intermediate |
| 06 | CloudFront Cache Not Updating | TTL, invalidations, stale responses | Intermediate |
| 07 | HTTPS Certificate Error | ACM, TLS, certificate validation | Intermediate |
| 08 | CloudFront Custom Domain Problem | DNS, aliases, certificate matching | Intermediate |
| 09 | CloudFront WAF Blocking Request | AWS WAF rule investigation | Advanced |
| 10 | CloudFront Signed URL Failure | Trusted key groups and signature validation | Advanced |
| 11 | Incorrect Cache Behavior | Behavior precedence, policies, request routing | Advanced |
| 12 | CloudFront Origin Failover | Origin groups, failover criteria, availability | Advanced |

---

## 04. Lab 01 — CloudFront 403 AccessDenied

**Incident:** CloudFront returns HTTP 403 when accessing content hosted in Amazon S3.

### Potential Causes

- Missing S3 bucket-policy permissions.
- Incorrect CloudFront distribution ARN.
- Improper Origin Access Control configuration.
- S3 object permissions.
- KMS authorization issues where applicable.
- Incorrect origin configuration.

### Investigation

- Inspect CloudFront distribution configuration.
- Review S3 bucket permissions.
- Inspect OAC configuration.
- Test viewer requests using curl.
- Analyze HTTP response headers.
- Identify the source of the 403 response.

### Expected Learning Outcome

Understand how CloudFront securely accesses private S3 content and how to troubleshoot authorization failures without making the S3 bucket public.

---

## 05. Lab 02 — CloudFront 404 Not Found

**Incident:** Requests to CloudFront return HTTP 404.

### Potential Causes

- Requested object does not exist.
- Incorrect origin path.
- Incorrect URL path.
- Application routing issue.
- Cached 404 error.
- Incorrect default root object.
- Unexpected cache behavior selection.

### Investigation

- Inspect object keys.
- Compare viewer paths with origin paths.
- Test the origin.
- Review error caching.
- Inspect relevant cache behaviors.

### Expected Learning Outcome

Differentiate genuine missing-object errors from routing and cache-related problems.

---

## 06. Lab 03 — CloudFront 502 Bad Gateway

**Incident:** CloudFront cannot successfully communicate with its custom origin.

### Potential Causes

- Origin TLS certificate mismatch.
- Expired or invalid origin certificate.
- Unsupported TLS configuration.
- Incorrect origin port.
- DNS resolution failure.
- Backend-generated 502 response.
- Origin protocol configuration.

### Investigation

- Test origin connectivity.
- Inspect TLS certificates with openssl.
- Validate origin DNS.
- Review CloudFront origin configuration.
- Inspect CloudWatch metrics.
- Compare direct origin and CloudFront responses.

### Expected Learning Outcome

Troubleshoot CloudFront-to-origin TLS and network failures.

---

## 07. Lab 04 — CloudFront 504 Gateway Timeout

**Incident:** CloudFront times out while connecting to or waiting for the origin.

### Potential Causes

- Slow origin response.
- Origin connection timeout.
- Network connectivity issue.
- Overloaded backend service.
- Origin firewall restrictions.
- Incorrect origin availability or routing.

### Investigation

- Measure origin response time.
- Inspect CloudFront origin timeout configuration.
- Test connectivity with curl.
- Review load balancer and backend health.
- Examine relevant network restrictions.

### Expected Learning Outcome

Identify origin connectivity and performance bottlenecks responsible for timeout errors.

---

## 08. Lab 05 — Origin Access Control Failure

**Incident:** CloudFront cannot retrieve objects from a private S3 origin because of OAC or policy misconfiguration.

### Potential Causes

- OAC not attached to the intended origin.
- Incorrect signing configuration.
- Missing S3 bucket policy.
- Wrong CloudFront distribution ARN.
- Improper origin endpoint.
- KMS permission issues for protected objects.

### Investigation

- Inspect OAC details.
- Review distribution origin configuration.
- Analyze bucket-policy conditions.
- Validate the CloudFront service principal.
- Compare denied and allowed requests.

### Expected Learning Outcome

Understand CloudFront Origin Access Control, AWS Signature Version 4 signing, and least-privilege S3 origin authorization.

---

## 09. Lab 06 — CloudFront Cache Not Updating

**Incident:** Viewers continue receiving old content after the origin has been updated.

### Potential Causes

- Long cache TTL.
- Cache-Control response headers.
- Existing cached objects.
- Incorrect invalidation path.
- Versioned content mismatch.
- Unexpected cache key configuration.

### Investigation

- Inspect HTTP caching headers.
- Compare CloudFront and origin responses.
- Analyze `X-Cache`.
- Review cache policy.
- Inspect invalidation status.
- Test controlled cache updates.

### Expected Learning Outcome

Diagnose stale content and understand safe cache invalidation and content versioning practices.

---

## 10. Lab 07 — HTTPS Certificate Error

**Incident:** HTTPS requests fail or the distribution cannot use the intended TLS certificate.

### Potential Causes

- ACM certificate in the wrong Region.
- Certificate not issued or validated.
- Expired certificate.
- Certificate domain mismatch.
- Unsupported TLS settings.
- Incorrect certificate association.

### Investigation

- Inspect ACM certificate metadata.
- Validate certificate domain names.
- Check SAN entries.
- Test HTTPS with openssl and curl.
- Examine CloudFront viewer certificate configuration.

### Expected Learning Outcome

Understand CloudFront TLS requirements and certificate troubleshooting.

**Important:** ACM certificates used for CloudFront viewer HTTPS must be provisioned in `us-east-1`.

---

## 11. Lab 08 — CloudFront Custom Domain Problem

**Incident:** A custom domain does not correctly route to a CloudFront distribution.

### Potential Causes

- Incorrect DNS record.
- Missing alternate domain name.
- Certificate does not cover the domain.
- DNS propagation issue.
- Incorrect distribution association.
- Conflicting DNS configuration.

### Investigation

- Inspect Route 53 or external DNS.
- Validate DNS using dig.
- Check distribution aliases.
- Verify certificate SAN coverage.
- Test the CloudFront domain directly.
- Compare custom-domain and distribution responses.

### Expected Learning Outcome

Troubleshoot DNS, CloudFront alternate domain names, and viewer certificate configuration.

---

## 12. Lab 09 — CloudFront WAF Blocking Request

**Incident:** Legitimate requests receive HTTP 403 because of AWS WAF filtering.

### Potential Causes

- Incorrect WAF rule conditions.
- Overly strict managed rules.
- IP-based restrictions.
- Rate-based rule matches.
- Request headers triggering rules.
- Unexpected default web ACL action.

### Investigation

- Inspect CloudFront WAF association.
- Review WAF web ACL rules.
- Investigate matching rule details.
- Analyze WAF logs where available.
- Compare blocked and allowed requests.
- Implement narrow, approved rule adjustments.

### Expected Learning Outcome

Troubleshoot AWS WAF false positives without disabling web application protection.

---

## 13. Lab 10 — CloudFront Signed URL Failure

**Incident:** Restricted CloudFront content returns access-denied errors when accessed through a signed URL.

### Potential Causes

- Expired signed URL.
- Invalid signature.
- Incorrect resource URL.
- Incorrect trusted key group.
- Incorrect key pair ID.
- Invalid custom policy.
- URL encoding issues.

### Investigation

- Inspect trusted key-group configuration.
- Examine signed URL parameters.
- Check expiration timestamps.
- Review signing key configuration.
- Validate the resource URL.
- Compare authorized and unauthorized requests.

### Expected Learning Outcome

Understand CloudFront private-content authorization and secure signed URL troubleshooting.

---

## 14. Lab 11 — Incorrect Cache Behavior

**Incident:** CloudFront routes requests or caches responses incorrectly because of cache behavior configuration.

### Potential Causes

- Incorrect path pattern.
- Unexpected behavior precedence.
- Wrong target origin.
- Incorrect cache policy.
- Missing query strings or headers in the cache key.
- Incorrect origin request policy.
- Unsupported HTTP method configuration.

### Investigation

- Inspect ordered cache behaviors.
- Compare path patterns.
- Review target origin IDs.
- Analyze cache and origin request policies.
- Inspect HTTP response headers.
- Test requests across multiple URL paths.

### Expected Learning Outcome

Understand CloudFront request routing, cache behavior precedence, and origin policy configuration.

---

## 15. Lab 12 — CloudFront Origin Failover

**Incident:** CloudFront does not switch to a secondary origin when the primary origin becomes unavailable.

### Potential Causes

- Missing origin group.
- Incorrect failover status codes.
- Wrong primary or secondary origin.
- Unsupported request method.
- Origin timeout configuration.
- Secondary origin unavailable.
- Misconfigured cache behavior.

### Investigation

- Inspect origin group configuration.
- Review failover status codes.
- Test primary-origin failure.
- Examine secondary-origin health.
- Verify eligible request methods.
- Compare responses before and after failure.

### Expected Learning Outcome

Understand CloudFront high availability and origin failover behavior.

**Important:** Origin failover applies to supported request methods and configured failure conditions. It does not automatically retry every type of request.

---

## 16. Standard Troubleshooting Methodology

Every lab follows the same production-oriented workflow.

```text
                    INCIDENT DETECTED
                           |
                           v
                    Healthy Baseline
                           |
                           v
                  Controlled Fault Injection
                           |
                           v
                    Reproduce Failure
                           |
                           v
                   Collect AWS Evidence
                           |
                           v
                    Root Cause Analysis
                           |
                           v
                      Remediation
                           |
                           v
                    Verify Recovery
                           |
                           v
                     Cost Review
                           |
                           v
                       Cleanup
                           |
                           v
                  Incident Documentation
```

### Investigation Questions

For each incident:

1. What failed?
2. What is the expected behavior?
3. What changed?
4. Which AWS component caused the failure?
5. What evidence supports the root cause?
6. What is the safest remediation?
7. How can recovery be verified?
8. What prevents recurrence?

---

## 17. Standard Lab Structure

Each individual lab directory will contain:

```text
XX-lab-name/
├── README.md
├── .gitignore
└── evidence/
```

Some labs may also require:

```text
src/
scripts/
config/
```

Evidence files and local resource identifiers will be excluded from Git when they contain sensitive information.

### Individual README Contents

Each lab README documents:

1. Incident metadata.
2. Production scenario.
3. System architecture.
4. Healthy baseline.
5. Faulty architecture.
6. AWS prerequisites.
7. Safety requirements.
8. AWS CLI setup.
9. Resource creation.
10. Fault injection.
11. Failure reproduction.
12. Evidence collection.
13. Diagnostic commands.
14. Root cause investigation.
15. Five Whys.
16. Remediation.
17. Verification.
18. Security implications.
19. Logging and metrics.
20. Cost management.
21. Complete cleanup.
22. Interview preparation.
23. Lessons learned.
24. Official AWS references.

---

## 18. Prerequisites

### AWS Environment

- Authorized AWS account.
- AWS CLI v2.
- Suitable IAM permissions.
- CloudFront distribution access.
- Amazon S3 access where required.
- Permission to create and delete temporary lab resources.

### Linux Environment

- WSL2 Ubuntu.
- Bash.
- curl.
- jq.
- dig.
- openssl.
- Git.

### Verify Tools

```bash
aws --version
curl --version
jq --version
dig -v
openssl version
git --version
```

### Verify AWS Authentication

```bash
aws sts get-caller-identity
```

### Set Default Region

```bash
export AWS_REGION="us-east-1"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
```

### CloudFront Regional Consideration

CloudFront distributions are global resources.

Some integrated AWS services still have important regional requirements.

For example, viewer-facing ACM certificates for CloudFront must be in `us-east-1`.

AWS WAF web ACLs with CloudFront scope are managed using the relevant global CloudFront configuration and the `us-east-1` endpoint.

---

## 19. Essential AWS CLI Commands

### List Distributions

```bash
aws cloudfront list-distributions
```

### Inspect Distribution

```bash
aws cloudfront get-distribution \
  --id DISTRIBUTION_ID
```

### Inspect Distribution Configuration

```bash
aws cloudfront get-distribution-config \
  --id DISTRIBUTION_ID
```

### List Origin Access Controls

```bash
aws cloudfront list-origin-access-controls
```

### List Cache Policies

```bash
aws cloudfront list-cache-policies
```

### List Origin Request Policies

```bash
aws cloudfront list-origin-request-policies
```

### List Invalidations

```bash
aws cloudfront list-invalidations \
  --distribution-id DISTRIBUTION_ID
```

### Test HTTP Response

```bash
curl -I https://YOUR_DISTRIBUTION_DOMAIN
```

### Inspect Detailed Response

```bash
curl -v https://YOUR_DISTRIBUTION_DOMAIN
```

### Inspect DNS

```bash
dig YOUR_DOMAIN
```

### Inspect TLS

```bash
openssl s_client \
  -connect YOUR_DOMAIN:443 \
  -servername YOUR_DOMAIN
```

These are reference commands. Lab-specific walkthroughs will supply actual environment variables, safe configurations, and cleanup procedures.

---

## 20. CloudFront Troubleshooting Signals

### HTTP Status Codes

| Code | General Meaning | Investigation |
|---|---|---|
| 200 | Successful request | Confirm expected content |
| 301/302 | Redirect | Check redirect configuration |
| 403 | Forbidden | Access policy, WAF, OAC, signatures |
| 404 | Not Found | Object path and origin |
| 502 | Bad Gateway | Origin TLS, DNS, backend |
| 503 | Service Unavailable | Origin or service availability |
| 504 | Gateway Timeout | Origin connectivity and timing |

### Useful HTTP Headers

| Header | Purpose |
|---|---|
| `X-Cache` | CloudFront cache result context |
| `Age` | Cached response age |
| `Cache-Control` | Caching instructions |
| `ETag` | Object version validation |
| `Last-Modified` | Resource modification metadata |
| `Via` | Proxy/CDN routing context |
| `X-Amz-Cf-Id` | CloudFront request identifier |
| `X-Amz-Cf-Pop` | CloudFront edge location identifier |

### Important

A CloudFront error response does not automatically identify which AWS component caused the original failure.

Investigate origin responses, cache behavior, distribution configuration, WAF, and permissions before determining root cause.

---

## 21. Security Best Practices

### Protect S3 Origins

Use Origin Access Control for supported private S3 origins.

Do not make an S3 bucket public simply to resolve an authorization error.

### Use Least Privilege

Grant only the required access to CloudFront and supporting services.

### Protect Viewer Connections

Use HTTPS and valid TLS certificates.

### Protect Application Origins

Apply appropriate origin network and application security controls.

### Configure AWS WAF Carefully

Investigate false positives without disabling production protection unnecessarily.

### Secure Private Content

Use supported CloudFront signed URL or signed cookie mechanisms when access must be restricted.

### Review Caching of Sensitive Content

Prevent sensitive or personalized responses from being cached and shared incorrectly.

### Preserve Logs

Keep relevant CloudFront, WAF, and origin evidence according to organizational requirements.

### Avoid Production Disruption

Use dedicated sandbox resources and approved fault-injection procedures.

---

## 22. Cost Management

CloudFront troubleshooting can involve charges from:

- CloudFront requests.
- Data transfer.
- Cache invalidations.
- Amazon S3 requests and storage.
- Application origins.
- AWS WAF.
- CloudWatch metrics and logs.
- Route 53.
- Supporting compute and networking resources.

### Cost-Safety Principles

1. Use small test objects.
2. Avoid generating unnecessary traffic.
3. Review CloudFront invalidation pricing.
4. Do not leave temporary distributions active.
5. Avoid expensive compute origins where possible.
6. Delete only lab-created resources.
7. Check AWS Cost Explorer after testing.

### Important

A CloudFront distribution may continue incurring charges when it serves traffic. Simply stopping lab commands does not necessarily remove billable resources.

---

## 23. Repository Structure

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
├── 05-origin-access-control-failure/
│   └── README.md
│
├── 06-cloudfront-cache-not-updating/
│   └── README.md
│
├── 07-https-certificate-error/
│   └── README.md
│
├── 08-cloudfront-custom-domain-problem/
│   └── README.md
│
├── 09-cloudfront-waf-blocking-request/
│   └── README.md
│
├── 10-cloudfront-signed-url-failure/
│   └── README.md
│
├── 11-incorrect-cache-behavior/
│   └── README.md
│
└── 12-cloudfront-origin-failover/
    └── README.md
```

Each lab README will be added after completing that lab's practical procedure.

---

## 24. Production Interview Preparation

These labs prepare engineers to answer questions such as:

**Q1. What is Amazon CloudFront?**

A global content delivery network that helps deliver content to viewers with lower latency and improved performance.

**Q2. What is the difference between a cache hit and a cache miss?**

A cache hit returns content from CloudFront's cache. A cache miss requires fetching the content from an appropriate origin.

**Q3. Why might CloudFront return 403?**

Possible causes include S3 authorization, WAF rules, origin restrictions, incorrect alternate domain configuration, and signed URL failures.

**Q4. What is Origin Access Control?**

A CloudFront capability that signs requests to supported origins, including private S3 bucket origins.

**Q5. Why might CloudFront return 502?**

Possible causes include origin TLS negotiation failure, DNS errors, unsupported origin configuration, or backend errors.

**Q6. Why might CloudFront return 504?**

CloudFront may be unable to connect to the origin or receive its response within the relevant timeout.

**Q7. How do you troubleshoot stale CloudFront content?**

Investigate cache policies, TTLs, caching headers, cache keys, versioned content, and invalidations.

**Q8. Why does CloudFront require viewer ACM certificates in us-east-1?**

CloudFront uses certificates from the US East (N. Virginia) Region for viewer-facing HTTPS integration with ACM.

**Q9. How do you troubleshoot CloudFront WAF blocking?**

Inspect the associated web ACL, matching rule, request context, WAF logs, and relevant metrics.

**Q10. What is CloudFront origin failover?**

A high-availability capability that routes supported requests to a secondary origin when the primary origin meets configured failure conditions.

---

## 25. Project Outcomes

By completing these 12 labs, the repository demonstrates practical experience in:

- CloudFront operations.
- Global CDN architecture.
- HTTP troubleshooting.
- Origin connectivity.
- S3 access security.
- OAC and IAM policies.
- TLS certificate troubleshooting.
- DNS and custom domains.
- AWS WAF.
- Private content authorization.
- Caching strategies.
- High-availability architectures.
- Production root cause analysis.
- Security incident documentation.
- AWS CLI and Linux troubleshooting.

The labs emphasize evidence-based diagnosis, safe remediation, verification, and professional technical documentation.

---

## 26. Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [Troubleshooting HTTP 403 Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-403-permission-denied.html)
- [Troubleshooting HTTP 502 Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-502-bad-gateway.html)
- [Troubleshooting HTTP 504 Errors](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-504-gateway-timeout.html)
- [CloudFront Origin Access Control](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [CloudFront Cache Behavior Settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesCacheBehavior.html)
- [Invalidating CloudFront Files](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html)
- [CloudFront HTTPS Certificate Requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html)
- [CloudFront Alternate Domain Names](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/CNAMEs.html)
- [CloudFront Signed URLs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html)
- [CloudFront Origin Failover](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/high_availability_origin_failover.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)

---

## Final Conclusion

This repository provides a structured, hands-on approach to troubleshooting Amazon CloudFront across performance, availability, networking, caching, authorization, and security.

The goal is not simply to resolve HTTP errors, but to understand how CloudFront interacts with its origins, cache policies, certificates, DNS configuration, security controls, and viewer authorization.

Every incident is approached through a repeatable workflow:

**Establish a healthy baseline, reproduce the failure safely, collect evidence, identify the root cause, remediate the issue, verify recovery, and clean up temporary resources.**

This repository serves as a practical technical portfolio demonstrating production-oriented Cloud Engineering and Cloud Security Engineering troubleshooting skills.
