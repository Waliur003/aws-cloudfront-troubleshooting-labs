# Lab 03 — Amazon CloudFront 502 Bad Gateway

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `502 Bad Gateway` caused by an origin protocol mismatch.

Amazon CloudFront is a content delivery network that routes viewer requests through globally distributed edge locations to an application origin.

Organizations use CloudFront with EC2 instances, Application Load Balancers, API Gateway, S3, and other origins to deliver websites, APIs, and application content.

A CloudFront 502 can occur when CloudFront cannot establish a working connection with the origin. Possible causes include TLS negotiation failures, invalid certificates, incorrect ports, DNS problems, and invalid origin responses.

This lab uses an EC2 instance running Nginx as a custom CloudFront origin.

The healthy configuration uses HTTPS from the viewer to CloudFront and HTTP from CloudFront to Nginx on port 8080. A controlled fault changes the origin protocol to HTTPS while Nginx remains HTTP-only.

The investigation checks the distribution, EC2 health, DNS, security group rules, TCP connectivity, HTTP responses, and TLS negotiation. The origin protocol is then corrected, recovery is verified, and temporary AWS resources are removed.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-003 |
| Incident Title | CloudFront 502 Bad Gateway |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon EC2 |
| Origin Application | Nginx |
| Category | Content Delivery |
| Subcategory | Origin Connectivity and TLS |
| Severity | SEV-2 — Application Unavailable |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | EC2 custom origin |
| Viewer Protocol | HTTPS |
| Healthy Origin Protocol | HTTP |
| Faulty Origin Protocol | HTTPS |
| HTTP Error | 502 Bad Gateway |
| Root Cause | HTTPS sent to an HTTP-only origin listener |
| Remediation | Restore the correct origin protocol |
| Expected Recovery | HTTP 200 OK |
| Estimated Duration | 40–60 minutes |
| Incident Type | Controlled fault injection |

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Create a temporary VPC and public subnet.
- Launch an EC2 instance running Nginx.
- Configure a CloudFront custom origin.
- Restrict origin traffic with security group rules.
- Understand viewer protocol and origin protocol settings.
- Establish a healthy application baseline.
- Introduce an origin protocol mismatch.
- Reproduce an HTTP 502 response.
- Investigate CloudFront response headers.
- Check EC2 instance and application health.
- Troubleshoot DNS and TCP connectivity.
- Test HTTP and HTTPS separately.
- Inspect TLS negotiation with OpenSSL.
- Update a CloudFront distribution using its ETag.
- Verify recovery and investigate CloudWatch metrics.
- Remove all temporary AWS resources.

---

## 03. Production Incident Scenario

A company delivers its website through Amazon CloudFront. The origin is an EC2 instance running Nginx.

Customers report that the website returns an HTTP 502 error. The EC2 instance appears to be running, but the application is unavailable through CloudFront.

A recent CloudFront distribution change may have altered how CloudFront connects to the origin.

### Reported Symptoms

| Request | Response |
|---|---|
| Viewer request to CloudFront | HTTP 502 |
| Direct origin request over HTTP | HTTP 200 |
| Direct origin request over HTTPS | TLS handshake failure |
| EC2 status checks | Passed |

### Customer Impact

- Customers cannot load the website.
- Application requests routed to the affected origin fail.
- The EC2 instance may remain healthy while the CloudFront origin connection is broken.
- Customer-facing service is degraded until the origin settings are corrected.

### Engineering Responsibility

The Cloud Engineering team must determine whether the incident originates from:

- CloudFront distribution configuration.
- EC2 instance health.
- Nginx listener configuration.
- Origin DNS resolution.
- Security group or network routing.
- Origin protocol or TLS configuration.
- Application response behavior.

The investigation must avoid unnecessary network changes and preserve restricted access to the origin.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[Amazon CloudFront]
    B -->|HTTP Request on Port 8080| C[EC2 Security Group]
    C --> D[Nginx Web Server]
    D --> E[Website Application]
    E -->|HTTP 200 OK| B
    B -->|HTTPS 200 OK| A
```

### Healthy Request Workflow

1. A customer requests a page over HTTPS.
2. CloudFront receives the viewer request.
3. CloudFront connects to the EC2 origin over HTTP on port 8080.
4. The EC2 security group permits the request from CloudFront.
5. Nginx receives and processes the HTTP request.
6. Nginx returns an HTTP 200 response.
7. CloudFront returns the response to the customer.

### Healthy Protocol Mapping

| Connection | Protocol | Port |
|---|---|---:|
| Customer to CloudFront | HTTPS | 443 |
| CloudFront to EC2 origin | HTTP | 8080 |
| Nginx listener | HTTP | 8080 |

CloudFront configures the viewer connection and the origin connection separately. See [CloudFront origin settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesOrigin.html).

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS Request| B[Amazon CloudFront]
    B -->|HTTPS Request on Port 8080| C[EC2 Security Group]
    C --> D[HTTP-only Nginx Listener]
    D --> E[TLS Handshake Failure]
    E --> F[CloudFront HTTP 502]
    F --> A
```

The EC2 instance is running and the security group allows traffic on port 8080.

Nginx accepts plain HTTP on that port. CloudFront is configured to use HTTPS, so the origin cannot complete the TLS handshake.

---

## 06. Understanding HTTP 502 Bad Gateway

HTTP 502 indicates that a gateway or proxy could not establish a usable connection with an upstream server or could not use the response it received.

In this lab:

- CloudFront is the gateway.
- EC2 is the origin server.
- Nginx is the web server.
- The origin listener accepts HTTP but not HTTPS.

CloudFront can return HTTP 502 for several origin problems, including TLS negotiation failures, certificate errors, unsupported TLS protocols, incorrect origin ports, DNS errors, and invalid origin responses.

See [Troubleshoot HTTP 502 responses from CloudFront](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-502-bad-gateway.html).

### Common HTTP Status Codes

| HTTP Code | Meaning | Common CloudFront Cause |
|---|---|---|
| 200 | OK | Successful content delivery |
| 301 | Moved Permanently | Redirect configuration |
| 302 | Found | Temporary redirect |
| 403 | Forbidden | Access denied |
| 404 | Not Found | Missing origin resource |
| 500 | Internal Server Error | Origin application failure |
| 502 | Bad Gateway | Origin connection or response failure |
| 503 | Service Unavailable | Origin availability or capacity issue |
| 504 | Gateway Timeout | Origin response timeout |

---

## 07. CloudFront 502 vs. 504

HTTP 502 and HTTP 504 both point to communication problems between a gateway and an upstream service. Their likely causes differ.

| Feature | HTTP 502 | HTTP 504 |
|---|---|---|
| Meaning | Gateway could not establish a usable connection or response | Gateway did not receive a timely response |
| Common cause | TLS failure, DNS issue, wrong port, invalid response | Slow or unreachable origin |
| First investigation | Protocol, port, certificate, DNS, origin response | Origin latency, network path, response timeout |
| This lab | Yes | No |

Increasing an origin timeout does not fix a TLS handshake failure. First establish which communication step is failing.

---

## 08. Viewer Protocol vs. Origin Protocol

CloudFront uses separate settings for viewer connections and origin connections.

| CloudFront Setting | Connection Controlled |
|---|---|
| `ViewerProtocolPolicy` | Customer to CloudFront |
| `OriginProtocolPolicy` | CloudFront to origin |

### Origin Protocol Policies

| Policy | Behavior |
|---|---|
| `http-only` | CloudFront always uses HTTP to the origin |
| `https-only` | CloudFront always uses HTTPS to the origin |
| `match-viewer` | CloudFront uses the viewer’s protocol to the origin |

This lab keeps `ViewerProtocolPolicy` set to `redirect-to-https`. The fault is introduced only in `OriginProtocolPolicy`.

---

## 09. Understanding Origin TLS Failures

When CloudFront connects to a custom origin over HTTPS, the origin must support the configured HTTPS port and TLS protocol. Its certificate must be valid and its name must match the configured origin domain or forwarded host.

Common certificate and TLS problems include:

- Origin does not have an HTTPS listener.
- Certificate is expired.
- Certificate is self-signed.
- Certificate name does not match the origin domain.
- Certificate chain is incomplete or incorrectly ordered.
- Origin and CloudFront cannot negotiate a supported protocol or cipher.
- CloudFront connects to a port that is not serving HTTPS.

In this lab, the origin does not present a certificate because Nginx is listening for plain HTTP only.

OpenSSL can help determine whether a TLS handshake succeeds and can display certificate details when a certificate is presented.

---

## 10. Prerequisites and Safety

### Required Tools

- AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- `curl`.
- `jq`.
- `openssl`.
- `dig`.
- `nc`.
- Git.

### AWS Permissions

The lab identity needs permissions to:

- Call STS `GetCallerIdentity`.
- Read the public SSM parameter containing the latest Amazon Linux AMI.
- Create and delete a CloudFormation stack.
- Create and describe VPC, subnet, route table, internet gateway, and security group resources.
- Launch, describe, and terminate EC2 instances.
- Describe the CloudFront managed prefix list.
- Create, describe, update, wait for, and delete a CloudFront distribution.
- Read CloudWatch metrics.

Your organization may grant these permissions through a managed role rather than individual IAM policies.

### Safety Requirements

- Use a dedicated AWS sandbox account.
- Do not use this lab’s settings on a production distribution.
- The EC2 origin is public so CloudFront can reach it.
- The origin security group allows port 8080 only from the CloudFront origin-facing prefix list and your current public IP.
- SSH is not opened.
- The instance serves synthetic content only.
- Remove CloudFront and EC2 resources after completing the lab.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

```bash
sudo apt update
```

Install the required utilities.

```bash
sudo apt install -y curl jq unzip openssl dnsutils netcat-openbsd git
```

Verify the tools.

```bash
aws --version
jq --version
openssl version
curl --version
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

Set the AWS Region.

```bash
export AWS_REGION=us-east-1
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
```

Check the Region.

```bash
echo "$AWS_REGION"
```

Expected output:

```text
us-east-1
```

---

## 12. Configure Lab Directory and Variables

Navigate to your repository root.

```bash
cd ~/aws-cloudfront-troubleshooting-labs
```

Create the Lab 03 directory.

```bash
mkdir -p 03-cloudfront-502-bad-gateway
cd 03-cloudfront-502-bad-gateway
```

Create working directories.

```bash
mkdir -p configs evidence
```

Create `.gitignore`.

```bash
cat > .gitignore <<'EOF'
configs/
evidence/
lab.env
.env
*.pem
*.key
.aws/
EOF
```

Configure lab variables.

```bash
export ACCOUNT_ID=$(aws sts get-caller-identity \
  --query Account \
  --output text)

export LAB_ID=$(date +%s)

export STACK_NAME="cf-502-origin-${LAB_ID}"

export ORIGIN_ID="ec2-nginx-origin"

export MY_IP=$(curl -4fsS https://checkip.amazonaws.com)
```

Verify the values.

```bash
printf 'Account ID: %s\nRegion: %s\nStack: %s\nMy public IP: %s\n' \
  "$ACCOUNT_ID" "$AWS_REGION" "$STACK_NAME" "$MY_IP"
```

Your public IP is used for direct testing from WSL2. If your public IP changes during the lab, direct origin tests may stop working until you update the security group rule.

---

## 13. Find an AMI, Availability Zone, and CloudFront Prefix List

Retrieve the latest Amazon Linux 2023 AMI from the public SSM parameter.

```bash
export AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value \
  --output text)
```

Find an Availability Zone that offers `t3.micro`.

```bash
export LAB_AZ=$(aws ec2 describe-instance-type-offerings \
  --location-type availability-zone \
  --filters Name=instance-type,Values=t3.micro \
  --query 'sort_by(InstanceTypeOfferings,&Location)[0].Location' \
  --output text)
```

Find the CloudFront origin-facing managed prefix list.

```bash
export CF_PREFIX_LIST=$(aws ec2 describe-managed-prefix-lists \
  --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
  --query 'PrefixLists[0].PrefixListId' \
  --output text)
```

Verify the values.

```bash
printf 'AMI ID: %s\nAvailability Zone: %s\nCloudFront Prefix List: %s\n' \
  "$AMI_ID" "$LAB_AZ" "$CF_PREFIX_LIST"
```

CloudFront provides an origin-facing managed prefix list that can be used in VPC security group rules. See [CloudFront edge server IP ranges](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/LocationsOfEdgeServers.html).

---

## 14. Create and Deploy the EC2 Origin

Create `configs/origin.yaml`.

```bash
cat > configs/origin.yaml <<'EOF'
AWSTemplateFormatVersion: '2010-09-09'
Description: CloudFront 502 troubleshooting lab origin

Parameters:
  AmiId:
    Type: AWS::EC2::Image::Id

  AvailabilityZone:
    Type: AWS::EC2::AvailabilityZone::Name

  MyCidr:
    Type: String

  CloudFrontPrefixList:
    Type: String

Resources:
  LabVPC:
    Type: AWS::EC2::VPC
    Properties:
      CidrBlock: 10.52.0.0/16
      EnableDnsSupport: true
      EnableDnsHostnames: true
      Tags:
        - Key: Name
          Value: cf-502-vpc

  InternetGateway:
    Type: AWS::EC2::InternetGateway

  GatewayAttachment:
    Type: AWS::EC2::VPCGatewayAttachment
    Properties:
      VpcId: !Ref LabVPC
      InternetGatewayId: !Ref InternetGateway

  PublicSubnet:
    Type: AWS::EC2::Subnet
    Properties:
      VpcId: !Ref LabVPC
      CidrBlock: 10.52.1.0/24
      AvailabilityZone: !Ref AvailabilityZone
      MapPublicIpOnLaunch: true

  RouteTable:
    Type: AWS::EC2::RouteTable
    Properties:
      VpcId: !Ref LabVPC

  PublicRoute:
    Type: AWS::EC2::Route
    DependsOn: GatewayAttachment
    Properties:
      RouteTableId: !Ref RouteTable
      DestinationCidrBlock: 0.0.0.0/0
      GatewayId: !Ref InternetGateway

  RouteAssociation:
    Type: AWS::EC2::SubnetRouteTableAssociation
    Properties:
      SubnetId: !Ref PublicSubnet
      RouteTableId: !Ref RouteTable

  OriginSecurityGroup:
    Type: AWS::EC2::SecurityGroup
    Properties:
      GroupDescription: Allow CloudFront and lab operator on port 8080
      VpcId: !Ref LabVPC
      SecurityGroupIngress:
        - IpProtocol: tcp
          FromPort: 8080
          ToPort: 8080
          SourcePrefixListId: !Ref CloudFrontPrefixList
        - IpProtocol: tcp
          FromPort: 8080
          ToPort: 8080
          CidrIp: !Ref MyCidr

  OriginInstance:
    Type: AWS::EC2::Instance
    DependsOn:
      - PublicRoute
      - RouteAssociation
    Properties:
      ImageId: !Ref AmiId
      InstanceType: t3.micro
      SubnetId: !Ref PublicSubnet
      SecurityGroupIds:
        - !Ref OriginSecurityGroup
      MetadataOptions:
        HttpTokens: required
        HttpEndpoint: enabled
      Tags:
        - Key: Name
          Value: cf-502-nginx-origin
      UserData:
        Fn::Base64: |
          #!/bin/bash
          set -euxo pipefail

          dnf install -y nginx
          mkdir -p /var/www/cf502

          cat > /var/www/cf502/index.html <<'HTML'
          <!DOCTYPE html>
          <html>
          <head><title>CloudFront Lab 03</title></head>
          <body>
              <h1>CloudFront 502 Troubleshooting Lab</h1>
              <p>Nginx origin is healthy.</p>
          </body>
          </html>
          HTML

          cat > /etc/nginx/conf.d/cf502.conf <<'NGINX'
          server {
              listen 8080 default_server;
              server_name _;
              root /var/www/cf502;
              index index.html;

              location = /health {
                  default_type text/plain;
                  return 200 "HEALTHY\n";
              }
          }
          NGINX

          restorecon -Rv /var/www/cf502 || true
          nginx -t
          systemctl enable --now nginx
          curl -fsS http://localhost:8080/health

Outputs:
  InstanceId:
    Value: !Ref OriginInstance

  PublicDNS:
    Value: !GetAtt OriginInstance.PublicDnsName

  PublicIP:
    Value: !GetAtt OriginInstance.PublicIp

  SecurityGroupId:
    Value: !Ref OriginSecurityGroup
EOF
```

Validate the CloudFormation template.

```bash
aws cloudformation validate-template \
  --template-body file://configs/origin.yaml
```

Create the stack.

```bash
aws cloudformation create-stack \
  --stack-name "$STACK_NAME" \
  --template-body file://configs/origin.yaml \
  --parameters \
    ParameterKey=AmiId,ParameterValue="$AMI_ID" \
    ParameterKey=AvailabilityZone,ParameterValue="$LAB_AZ" \
    ParameterKey=MyCidr,ParameterValue="${MY_IP}/32" \
    ParameterKey=CloudFrontPrefixList,ParameterValue="$CF_PREFIX_LIST"
```

Wait for creation.

```bash
aws cloudformation wait stack-create-complete \
  --stack-name "$STACK_NAME"
```

Check stack status.

```bash
aws cloudformation describe-stacks \
  --stack-name "$STACK_NAME" \
  --query 'Stacks[0].StackStatus' \
  --output text
```

Expected output:

```text
CREATE_COMPLETE
```

---

## 15. Retrieve and Verify the EC2 Origin

Save the stack outputs.

```bash
aws cloudformation describe-stacks \
  --stack-name "$STACK_NAME" \
  --query 'Stacks[0].Outputs' \
  --output json > configs/stack-outputs.json
```

Set resource variables.

```bash
export INSTANCE_ID=$(jq -r \
  '.[] | select(.OutputKey=="InstanceId") | .OutputValue' \
  configs/stack-outputs.json)

export ORIGIN_DOMAIN=$(jq -r \
  '.[] | select(.OutputKey=="PublicDNS") | .OutputValue' \
  configs/stack-outputs.json)

export PUBLIC_IP=$(jq -r \
  '.[] | select(.OutputKey=="PublicIP") | .OutputValue' \
  configs/stack-outputs.json)

export SG_ID=$(jq -r \
  '.[] | select(.OutputKey=="SecurityGroupId") | .OutputValue' \
  configs/stack-outputs.json)
```

Wait for EC2 status checks.

```bash
aws ec2 wait instance-status-ok \
  --instance-ids "$INSTANCE_ID"
```

Test the health endpoint directly.

```bash
curl -i "http://${ORIGIN_DOMAIN}:8080/health"
```

Expected response:

```text
HTTP/1.1 200 OK

HEALTHY
```

If Nginx is still installing, retry for up to five minutes.

```bash
for i in {1..30}
do
  if curl -fsS --max-time 5 \
    "http://${ORIGIN_DOMAIN}:8080/health"
  then
    echo "Origin is ready"
    break
  fi

  sleep 10
done
```

Do not continue until the origin returns HTTP 200.

---

## 16. Create the Healthy CloudFront Distribution

The managed `CachingDisabled` cache policy has minimum, default, and maximum TTL values of zero. This helps avoid cached responses hiding the origin behavior during troubleshooting.

```bash
export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
```

Create the distribution configuration.

```bash
cat > configs/distribution.json <<EOF
{
  "CallerReference": "cf-502-${LAB_ID}",
  "Comment": "Lab 03 CloudFront 502 Bad Gateway",
  "Enabled": true,
  "Origins": {
    "Quantity": 1,
    "Items": [
      {
        "Id": "${ORIGIN_ID}",
        "DomainName": "${ORIGIN_DOMAIN}",
        "OriginPath": "",
        "CustomOriginConfig": {
          "HTTPPort": 8080,
          "HTTPSPort": 443,
          "OriginProtocolPolicy": "http-only",
          "OriginSslProtocols": {
            "Quantity": 1,
            "Items": ["TLSv1.2"]
          },
          "OriginReadTimeout": 30,
          "OriginKeepaliveTimeout": 5
        }
      }
    ]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "${ORIGIN_ID}",
    "ViewerProtocolPolicy": "redirect-to-https",
    "CachePolicyId": "${CACHE_POLICY_ID}",
    "AllowedMethods": {
      "Quantity": 2,
      "Items": ["GET", "HEAD"],
      "CachedMethods": {
        "Quantity": 2,
        "Items": ["GET", "HEAD"]
      }
    },
    "Compress": true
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

Validate the JSON.

```bash
jq empty configs/distribution.json
```

Create the distribution.

```bash
aws cloudfront create-distribution \
  --distribution-config file://configs/distribution.json \
  > configs/distribution-output.json
```

Extract the distribution ID, domain, and ARN.

```bash
export DIST_ID=$(jq -r '.Distribution.Id' \
  configs/distribution-output.json)

export CF_DOMAIN=$(jq -r '.Distribution.DomainName' \
  configs/distribution-output.json)

export DIST_ARN=$(jq -r '.Distribution.ARN' \
  configs/distribution-output.json)
```

Save identifiers for cleanup.

```bash
(
  umask 077
  declare -p AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID LAB_ID \
    STACK_NAME INSTANCE_ID ORIGIN_DOMAIN PUBLIC_IP SG_ID \
    ORIGIN_ID DIST_ID CF_DOMAIN DIST_ARN > lab.env
)
```

---

## 17. Wait for CloudFront Deployment

Wait until the distribution is deployed.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Check the distribution.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Enabled:DistributionConfig.Enabled,Domain:DomainName}' \
  --output table
```

Expected status is `Deployed`, and the distribution should be enabled.

---

## 18. Establish the Healthy Baseline

Test the health endpoint through CloudFront.

```bash
curl -i "https://${CF_DOMAIN}/health"
```

Expected response:

```text
HTTP/2 200

HEALTHY
```

Save response evidence.

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.txt \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/health"
```

Save the CloudFront configuration.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/healthy-distribution.json
```

| Check | Baseline Result |
|---|---|
| EC2 instance | Running |
| EC2 status checks | Passed |
| Nginx | Running |
| Origin DNS | Resolves |
| TCP port 8080 | Reachable |
| Direct origin HTTP | HTTP 200 |
| CloudFront HTTPS | HTTP 200 |
| Origin protocol policy | `http-only` |

---

## 19. Fault Injection — Set the Wrong Origin Protocol

Retrieve the current distribution configuration and ETag.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/before-fault.json

export ETAG=$(jq -r '.ETag' configs/before-fault.json)
```

Change CloudFront to HTTPS on port 8080. Nginx still accepts plain HTTP on that port.

```bash
jq '
  .DistributionConfig
  | .Origins.Items[0].CustomOriginConfig.OriginProtocolPolicy = "https-only"
  | .Origins.Items[0].CustomOriginConfig.HTTPPort = 80
  | .Origins.Items[0].CustomOriginConfig.HTTPSPort = 8080
' configs/before-fault.json \
  > configs/faulty-distribution.json
```

Check the injected fault.

```bash
jq '.Origins.Items[0].CustomOriginConfig' \
  configs/faulty-distribution.json
```

Update the distribution.

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$ETAG" \
  --distribution-config file://configs/faulty-distribution.json \
  > configs/fault-output.json
```

Wait for deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Record the incident start time.

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-start.txt
```

---

## 20. Reproduce the CloudFront 502 Error

Request the health endpoint through CloudFront.

```bash
curl -sS \
  -D evidence/502-headers.txt \
  -o evidence/502-body.html \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/health"
```

Expected output:

```text
HTTP Status: 502
```

Inspect the response headers and body.

```bash
cat evidence/502-headers.txt
cat evidence/502-body.html
```

Repeat the request and save the results.

```bash
for i in {1..5}
do
  curl -sS -o /dev/null \
    -w "Request $i -> HTTP %{http_code}\n" \
    "https://${CF_DOMAIN}/health"

  sleep 2
done | tee evidence/failed-requests.txt
```

The exact response headers and body can vary. Look for HTTP 502 and CloudFront-related headers such as `X-Cache`, `Via`, and `X-Amz-Cf-Id`.

---

## 21. Investigate CloudFront Response Headers and Configuration

Review the response headers.

```bash
grep -Ei \
  'HTTP/|server:|x-cache:|via:|x-amz-cf-id:|x-amz-cf-pop:' \
  evidence/502-headers.txt
```

Check distribution state.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Status:Status,Enabled:DistributionConfig.Enabled,Domain:Distribution.DomainName}' \
  --output table
```

Inspect the origin settings.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].{
    Id:Id,
    Domain:DomainName,
    Protocol:CustomOriginConfig.OriginProtocolPolicy,
    HTTPPort:CustomOriginConfig.HTTPPort,
    HTTPSPort:CustomOriginConfig.HTTPSPort
  }' \
  --output table
```

A distribution can be deployed while its origin settings are incorrect.

---

## 22. Investigate EC2 Health and DNS

Check the EC2 instance state and address.

```bash
aws ec2 describe-instances \
  --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].{
    State:State.Name,
    PublicIP:PublicIpAddress,
    PublicDNS:PublicDnsName,
    Type:InstanceType
  }' \
  --output table
```

Check instance status.

```bash
aws ec2 describe-instance-status \
  --instance-ids "$INSTANCE_ID" \
  --query 'InstanceStatuses[0].{
    System:SystemStatus.Status,
    Instance:InstanceStatus.Status
  }' \
  --output table \
  | tee evidence/ec2-health.txt
```

Resolve the origin DNS name.

```bash
dig "$ORIGIN_DOMAIN" | tee evidence/origin-dns.txt
dig +short "$ORIGIN_DOMAIN"
```

Compare the result with the current EC2 public IP.

```bash
echo "$PUBLIC_IP"
```

An EC2 instance can pass system checks while the web listener or application configuration is incorrect.

---

## 23. Investigate Security Group and TCP Connectivity

Inspect security group rules.

```bash
aws ec2 describe-security-groups \
  --group-ids "$SG_ID" \
  --query 'SecurityGroups[0].IpPermissions' \
  --output json \
  | tee evidence/security-group-rules.json
```

Review port ranges and sources.

```bash
jq '.[] | {
  Protocol: .IpProtocol,
  FromPort: .FromPort,
  ToPort: .ToPort,
  IPs: .IpRanges,
  PrefixLists: .PrefixListIds
}' evidence/security-group-rules.json
```

Test TCP port 8080 from WSL2.

```bash
nc -vz -w 5 "$ORIGIN_DOMAIN" 8080 \
  2>&1 | tee evidence/tcp-connectivity.txt
```

A successful TCP connection confirms that a listener is reachable from your current IP. It does not prove that HTTPS or TLS works.

If the direct test fails, check whether your public IP changed since the security group rule was created.

---

## 24. Investigate HTTP and TLS Separately

Test the origin over HTTP.

```bash
curl -v --max-time 10 \
  "http://${ORIGIN_DOMAIN}:8080/health" \
  2>&1 | tee evidence/origin-http-test.txt
```

Expected result is HTTP 200.

Test the same port over HTTPS.

```bash
curl -v --max-time 10 \
  "https://${ORIGIN_DOMAIN}:8080/health" \
  2>&1 | tee evidence/origin-https-test.txt
```

The HTTPS test should fail because Nginx is configured for HTTP only.

Test TLS negotiation with OpenSSL.

```bash
timeout 10 openssl s_client \
  -connect "${ORIGIN_DOMAIN}:8080" \
  -servername "$ORIGIN_DOMAIN" \
  -tls1_2 \
  </dev/null \
  2>&1 | tee evidence/tls-handshake.txt
```

Possible output includes `wrong version number`, a failed handshake, or no peer certificate. The exact message depends on the OpenSSL version.

---

## 25. Compare Healthy and Faulty Configurations

Save the faulty configuration returned by CloudFront.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/faulty-distribution.json
```

Compare the healthy and faulty origin settings.

```bash
diff -u \
  <(jq -S '.DistributionConfig.Origins' evidence/healthy-distribution.json) \
  <(jq -S '.DistributionConfig.Origins' evidence/faulty-distribution.json) \
  | tee evidence/configuration-difference.txt
```

| Setting | Healthy | Faulty |
|---|---|---|
| Origin protocol | `http-only` | `https-only` |
| HTTP port | 8080 | 80 |
| HTTPS port | 443 | 8080 |
| Nginx listener | HTTP on 8080 | HTTP on 8080 |
| CloudFront response | 200 | 502 |

---

## 26. Root Cause Analysis

### Investigation Summary

| Investigation | Finding | Status |
|---|---|---|
| CloudFront distribution | Enabled and deployed | Healthy |
| EC2 instance | Running | Healthy |
| EC2 status checks | Passed | Healthy |
| Origin DNS | Resolves | Healthy |
| TCP port 8080 | Reachable | Healthy |
| Nginx over HTTP | HTTP 200 | Healthy |
| Nginx over HTTPS | TLS handshake fails | Failed |
| Origin protocol policy | `https-only` | Incorrect |
| Viewer response | HTTP 502 | Failed |

### Five Whys

| Question | Answer |
|---|---|
| Why did customers receive HTTP 502? | CloudFront could not complete a valid origin request. |
| Why did the origin request fail? | TLS negotiation failed. |
| Why did TLS fail? | Nginx served plain HTTP on port 8080. |
| Why did CloudFront attempt TLS? | The origin policy was set to `https-only`. |
| Why was the change deployed? | Origin protocol and listener settings were not validated together. |

### Root Cause Statement

CloudFront attempted HTTPS communication with an HTTP-only Nginx listener on TCP port 8080. The TLS handshake failed, and CloudFront returned HTTP 502.

---

## 27. Remediation — Restore the Healthy Origin Configuration

For this lab, restore the origin policy to HTTP. In production, use a trusted HTTPS origin listener and matching certificate before enforcing HTTPS between CloudFront and the origin.

Retrieve the latest configuration and ETag.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/before-remediation.json

export ETAG=$(jq -r '.ETag' configs/before-remediation.json)
```

Create the corrected configuration.

```bash
jq '
  .DistributionConfig
  | .Origins.Items[0].CustomOriginConfig.OriginProtocolPolicy = "http-only"
  | .Origins.Items[0].CustomOriginConfig.HTTPPort = 8080
  | .Origins.Items[0].CustomOriginConfig.HTTPSPort = 443
' configs/before-remediation.json \
  > configs/fixed-distribution.json
```

Apply the remediation.

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$ETAG" \
  --distribution-config file://configs/fixed-distribution.json \
  > configs/remediation-output.json
```

Wait for deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify recovery.

```bash
curl -sS \
  -D evidence/recovery-headers.txt \
  -o evidence/recovery-body.txt \
  -w "HTTP Status: %{http_code}\n" \
  "https://${CF_DOMAIN}/health"
```

Expected response:

```text
HTTP Status: 200
```

Check the response body.

```bash
cat evidence/recovery-body.txt
```

Expected output:

```text
HEALTHY
```

---

## 28. Recovery Verification, Monitoring, Security, Cost, and Cleanup

### Test the Application Multiple Times

```bash
for i in {1..5}
do
  curl -sS -o /dev/null \
    -w "Request $i -> HTTP %{http_code} | Time %{time_total}s\n" \
    "https://${CF_DOMAIN}/health"

  sleep 2
done | tee evidence/recovery-requests.txt
```

Each request should return HTTP 200.

### Check CloudWatch Metrics

CloudFront publishes distribution metrics to CloudWatch. Its standard metrics are available through CloudWatch, and optional additional metrics may incur charges. CloudFront metrics use the `us-east-1` Region.

See [Monitor CloudFront metrics with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html).

```bash
export START_TIME=$(date -u -d "60 minutes ago" \
  +"%Y-%m-%dT%H:%M:%SZ")

export END_TIME=$(date -u \
  +"%Y-%m-%dT%H:%M:%SZ")
```

Retrieve the 5xx error rate.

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
  | tee evidence/cloudwatch-5xx.json
```

Metrics may take several minutes to appear. An empty `Datapoints` array immediately after testing does not prove that no errors occurred.

### Cloud Security Considerations

- Use HTTPS between CloudFront and production origins.
- Use a trusted certificate that matches the origin hostname.
- Check certificate expiration and the complete certificate chain.
- Restrict origin ingress to expected sources.
- Avoid opening SSH for routine troubleshooting.
- Use IMDSv2 and least-privilege IAM permissions.
- Review CloudTrail when investigating distribution changes.

### Cost Considerations

Possible charges include EC2 runtime, EBS storage, public IPv4 usage, CloudFront requests and data transfer, and optional monitoring or logging. Actual cost depends on usage and current pricing. Delete the lab resources after use.

### Cleanup — Disable CloudFront

Restore saved variables if needed.

```bash
source lab.env
export AWS_PAGER=""
```

Retrieve the current configuration and ETag.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > configs/cleanup-distribution.json

export ETAG=$(jq -r '.ETag' configs/cleanup-distribution.json)
```

Disable the distribution.

```bash
jq '.DistributionConfig | .Enabled = false' \
  configs/cleanup-distribution.json \
  > configs/disabled-distribution.json
```

```bash
aws cloudfront update-distribution \
  --id "$DIST_ID" \
  --if-match "$ETAG" \
  --distribution-config file://configs/disabled-distribution.json
```

Wait for the disabled configuration to deploy.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

### Cleanup — Delete CloudFront

Retrieve the latest ETag.

```bash
export ETAG=$(aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query ETag \
  --output text)
```

Delete the distribution.

```bash
aws cloudfront delete-distribution \
  --id "$DIST_ID" \
  --if-match "$ETAG"
```

### Cleanup — Delete the Origin Stack

```bash
aws cloudformation delete-stack \
  --stack-name "$STACK_NAME"
```

```bash
aws cloudformation wait stack-delete-complete \
  --stack-name "$STACK_NAME"
```

If stack deletion fails, inspect the CloudFormation stack events.

```bash
aws cloudformation describe-stack-events \
  --stack-name "$STACK_NAME" \
  --query 'StackEvents[?ResourceStatus==`DELETE_FAILED`].[LogicalResourceId,ResourceStatusReason]' \
  --output table
```

---

## 29. Interview Preparation

### Question 1 — What does a CloudFront 502 indicate?

CloudFront could not establish a usable connection with the origin or could not use the origin response.

### Question 2 — What caused the 502 in this lab?

CloudFront attempted HTTPS on port 8080, but Nginx accepted plain HTTP only.

### Question 3 — How is a 502 different from a 504?

A 502 indicates an origin connection or response problem. A 504 means the origin did not respond within the allowed time.

### Question 4 — Why is a successful `nc` test insufficient?

It proves TCP connectivity to the tested port. It does not prove TLS negotiation, certificate validity, or application health.

### Question 5 — How do you inspect origin TLS?

```bash
openssl s_client \
  -connect origin.example.com:443 \
  -servername origin.example.com \
  -showcerts
```

### Question 6 — What is the difference between viewer and origin protocol policies?

The viewer protocol policy controls the customer-to-CloudFront connection. The origin protocol policy controls the CloudFront-to-backend connection.

### Question 7 — What should be checked when a CloudFront origin uses HTTPS?

Check that the origin listener supports HTTPS, the port is correct, the TLS protocol is supported, and the certificate is valid and matches the configured origin domain.

### Question 8 — How would you explain this incident in an interview?

> I investigated the CloudFront 502 by checking distribution state, EC2 health, DNS, security group rules, TCP connectivity, and the origin’s HTTP and HTTPS responses. HTTP worked, but OpenSSL showed that TLS could not be negotiated on the Nginx listener. CloudFront was configured for HTTPS against an HTTP-only origin. I restored the working origin protocol, verified HTTP 200 through CloudFront, and removed the lab resources.

---

## 30. Repository Structure, Lessons Learned, and Final Outcome

### Repository Structure

```text
aws-cloudfront-troubleshooting-labs/
│
├── README.md
│
└── 03-cloudfront-502-bad-gateway/
    ├── README.md
    ├── .gitignore
    ├── configs/                      # Excluded from Git
    │   ├── origin.yaml
    │   ├── distribution.json
    │   ├── before-fault.json
    │   ├── faulty-distribution.json
    │   ├── fixed-distribution.json
    │   └── disabled-distribution.json
    ├── evidence/                     # Excluded from Git
    │   ├── healthy-headers.txt
    │   ├── 502-headers.txt
    │   ├── origin-dns.txt
    │   ├── tcp-connectivity.txt
    │   ├── origin-http-test.txt
    │   ├── origin-https-test.txt
    │   ├── tls-handshake.txt
    │   └── cloudwatch-5xx.json
    └── lab.env                       # Excluded from Git
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[CloudFront 502] --> B[Inspect response and distribution]
    B --> C[Check origin health and DNS]
    C --> D[Check security group and TCP]
    D --> E[Test HTTP and HTTPS separately]
    E --> F[Inspect TLS and origin settings]
    F --> G[Correct configuration]
    G --> H[Verify HTTP 200]
    H --> I[Clean up resources]
```

### Lessons Learned

- A deployed CloudFront distribution can still have incorrect origin settings.
- Viewer and origin protocols are configured separately.
- TCP connectivity does not confirm TLS support.
- TLS failures, wrong ports, DNS problems, and invalid certificates can cause 502 responses.
- Test HTTP and HTTPS separately to isolate protocol issues.
- Verify recovery through CloudFront after remediation.
- Delete CloudFront and origin resources after the lab.

### Final Outcome

This lab reproduces a CloudFront 502 caused by an origin protocol mismatch, gathers evidence across DNS, TCP, HTTP, TLS, and CloudFront configuration, restores the working origin policy, verifies recovery, and cleans up temporary AWS resources.

### Official AWS Documentation

- [Troubleshoot CloudFront HTTP 502](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-502-bad-gateway.html)
- [CloudFront origin settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesOrigin.html)
- [CloudFront managed cache policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html)
- [Monitor CloudFront metrics with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)
- [CloudFront origin-facing managed prefix list](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/LocationsOfEdgeServers.html)