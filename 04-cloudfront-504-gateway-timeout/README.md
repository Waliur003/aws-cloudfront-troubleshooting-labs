# Lab 04 — Amazon CloudFront 504 Gateway Timeout

**Production-Style AWS Cloud Engineering & Cloud Security Engineering Troubleshooting**

## Overview

This lab demonstrates how to investigate and resolve an Amazon CloudFront HTTP `504 Gateway Timeout` error caused by excessive application response latency.

Amazon CloudFront is a content delivery network (CDN) that distributes websites, APIs, applications, and static content through globally distributed edge locations.

CloudFront communicates with configured origins such as Amazon EC2, Application Load Balancers, Amazon S3, and API Gateway to retrieve requested content.

However, when an origin takes too long to respond, CloudFront may terminate the request and return HTTP 504 Gateway Timeout to the viewer.

Common causes of CloudFront 504 errors include:

- Slow backend application processing.
- Database queries taking too long.
- Incorrect origin response timeout settings.
- Unreachable origin servers.
- Security group or firewall misconfigurations.
- Incorrect origin DNS configuration.
- Network connectivity problems.
- Origin resource exhaustion.
- Overloaded application servers.
- Application dependencies that respond too slowly.
- Upstream proxy timeouts.

This lab uses a dedicated Amazon EC2 instance running Nginx and a Python HTTP backend.

Amazon CloudFront serves as the content delivery layer, while Nginx operates as the reverse proxy between CloudFront and the Python application.

The application provides two endpoints:

- `/health` — Returns an immediate healthy response.
- `/slow` — Returns a configurable delayed response.

Initially, both endpoints respond successfully with HTTP 200.

We then use AWS Systems Manager Run Command to introduce a controlled 20-second delay into the `/slow` application endpoint.

Because CloudFront is configured with a five-second origin response timeout, the delayed endpoint exceeds the allowed response time and causes CloudFront to return HTTP 504.

We investigate the CloudFront distribution, EC2 instance health, Nginx configuration, security group rules, DNS resolution, TCP connectivity, and backend response latency.

After identifying the root cause, we remove the artificial application delay, verify successful recovery, investigate CloudWatch metrics, and safely delete all temporary AWS resources.

The entire exercise uses AWS CLI, Bash, and Linux troubleshooting tools without opening SSH access.

---

## 01. Incident Metadata

| Field | Details |
|---|---|
| Incident ID | INC-CF-004 |
| Incident Title | CloudFront 504 Gateway Timeout |
| AWS Service | Amazon CloudFront |
| Origin Service | Amazon EC2 |
| Web Server | Nginx |
| Application Backend | Python HTTP Server |
| Supporting Services | AWS Systems Manager, IAM, CloudFormation, CloudWatch |
| Category | Content Delivery |
| Subcategory | Origin Response Timeout |
| Severity | SEV-2 — Partial Application Unavailability |
| Difficulty | Intermediate |
| Environment | AWS Sandbox |
| Operating System | WSL2 Ubuntu |
| Interface | AWS CLI v2 |
| Region | us-east-1 |
| Origin Type | EC2 Custom Origin |
| Viewer Protocol | HTTPS |
| Origin Protocol | HTTP |
| Origin Port | 8080 |
| Backend Port | 9000 |
| Origin Response Timeout | 5 seconds |
| Injected Application Delay | 20 seconds |
| HTTP Error | 504 Gateway Timeout |
| Root Cause | Application response latency exceeds CloudFront timeout |
| Remediation | Remove excessive backend delay |
| Expected Recovery | HTTP 200 OK |
| Incident Type | Controlled fault injection |
| Cleanup | Delete CloudFront distribution and CloudFormation stack |

---

## 02. Learning Objectives

By completing this lab, you will learn how to:

- Understand CloudFront origin request processing.
- Configure a CloudFront custom origin.
- Deploy temporary EC2 infrastructure.
- Create a dedicated VPC and public subnet.
- Configure EC2 security group rules.
- Use the CloudFront origin-facing managed prefix list.
- Deploy Nginx as a reverse proxy.
- Deploy a Python HTTP application.
- Configure application health checks.
- Understand origin response timeouts.
- Understand origin connection timeouts.
- Understand CloudFront origin retry behavior.
- Establish a healthy HTTP 200 baseline.
- Inject a backend processing delay.
- Reproduce an HTTP 504 Gateway Timeout.
- Investigate CloudFront response headers.
- Inspect CloudFront origin configurations.
- Investigate EC2 instance health.
- Verify DNS and TCP connectivity.
- Measure HTTP response latency.
- Use AWS Systems Manager Run Command.
- Investigate Nginx proxy configuration.
- Perform Five Whys root cause analysis.
- Restore normal application performance.
- Verify successful recovery.
- Investigate CloudWatch metrics.
- Apply Cloud Security Engineering principles.
- Manage temporary AWS costs.
- Perform thorough AWS resource cleanup.

---

## 03. Production Incident Scenario

A company hosts a web application on Amazon EC2 and delivers the application through Amazon CloudFront.

The EC2 instance runs Nginx, which forwards application requests to a Python backend.

The application contains a health endpoint and a processing endpoint.

| Application Endpoint | Purpose |
|---|---|
| `/health` | Application health check |
| `/slow` | Simulated application processing |
| `/` | Application homepage |

During normal operation, the application responds quickly and CloudFront returns HTTP 200.

Following a backend application change, customers begin receiving HTTP 504 errors when accessing the processing endpoint.

The health endpoint continues working.

### Reported Symptoms

| Request | Response |
|---|---|
| CloudFront `/` | HTTP 200 |
| CloudFront `/health` | HTTP 200 |
| CloudFront `/slow` | HTTP 504 |
| Direct EC2 `/health` | HTTP 200 |
| Direct EC2 `/slow` | HTTP 200 after approximately 20 seconds |
| EC2 status checks | Passed |

### Customer Impact

- Processing requests become unavailable.
- Customers encounter Gateway Timeout errors.
- Application operations fail through CloudFront.
- The backend consumes resources handling long-running requests.
- User experience and service reliability deteriorate.
- Basic health checks may not detect the affected endpoint.

### Engineering Responsibility

The Cloud Engineering team must determine whether the incident originates from:

- CloudFront origin timeout configuration.
- EC2 instance availability.
- Security group restrictions.
- VPC routing.
- DNS resolution.
- Nginx reverse proxy configuration.
- Python application processing.
- Backend resource saturation.
- Network connectivity.
- CloudFront error caching.

The investigation should identify the actual bottleneck before increasing timeouts or changing network security controls.

---

## 04. Healthy Architecture

```mermaid
flowchart TD
    A[Website User] -->|HTTPS 443| B[Amazon CloudFront]
    B -->|HTTP 8080| C[EC2 Security Group]
    C --> D[Nginx Reverse Proxy]
    D -->|HTTP 9000| E[Python Backend]
    E --> F{Requested Endpoint}
    F -->|/health| G[Immediate Response]
    F -->|/slow| H[Zero-Second Delay]
    G --> I[HTTP 200 OK]
    H --> I
    I --> B
    B --> A
```

### Healthy Request Workflow

1. A customer sends an HTTPS request to CloudFront.
2. CloudFront checks the configured cache behavior.
3. CloudFront forwards the request to the EC2 custom origin.
4. The origin security group permits traffic on port 8080.
5. Nginx receives the HTTP request.
6. Nginx forwards the request to the Python backend on port 9000.
7. The backend processes the request immediately.
8. Nginx returns the response to CloudFront.
9. CloudFront returns HTTP 200 to the customer.

### Healthy Configuration

| Component | Configuration |
|---|---|
| CloudFront distribution | Enabled |
| Viewer protocol | HTTPS |
| Origin protocol | HTTP |
| Origin port | 8080 |
| Backend port | 9000 |
| Nginx | Active |
| Python backend | Active |
| Backend processing delay | 0 seconds |
| CloudFront response timeout | 5 seconds |
| HTTP response | 200 OK |

---

## 05. Faulty Architecture

```mermaid
flowchart TD
    A[Website User] -->|GET /slow| B[Amazon CloudFront]
    B -->|HTTP Request| C[Nginx Reverse Proxy]
    C --> D[Python Backend]
    D --> E[20-Second Processing Delay]
    E --> F{Response Within 5 Seconds?}
    F -->|No| G[CloudFront Origin Timeout]
    G --> H[Origin Retry When Applicable]
    H --> I[HTTP 504 Gateway Timeout]
    I --> A
```

The EC2 instance continues running.

Nginx remains active.

The security group and network path remain unchanged.

However, the Python backend takes approximately 20 seconds to generate the response.

CloudFront waits five seconds per origin response attempt.

The application does not return its response within the configured timeout.

CloudFront eventually returns HTTP 504 to the viewer.

### Fault Comparison

| Component | Healthy | Faulty |
|---|---|---|
| EC2 | Running | Running |
| Nginx | Active | Active |
| Python backend | Active | Active |
| Security group | Correct | Correct |
| DNS | Resolves | Resolves |
| `/health` | 200 | 200 |
| `/slow` processing | Immediate | 20 seconds |
| CloudFront response timeout | 5 seconds | 5 seconds |
| CloudFront `/slow` | 200 | 504 |

---

## 06. Understanding HTTP 504 Gateway Timeout

HTTP 504 indicates that a gateway or proxy did not receive a timely response from an upstream server.

In this architecture:

- CloudFront acts as the content delivery gateway.
- Nginx acts as the origin reverse proxy.
- Python acts as the application backend.

CloudFront forwards viewer requests to Nginx.

Nginx forwards the requests to Python.

If the backend takes too long, CloudFront may reach its origin response timeout before receiving the response.

### Common HTTP Status Codes

| HTTP Code | Meaning | CloudFront Example |
|---|---|---|
| 200 | OK | Successful application response |
| 301 | Moved Permanently | Redirect |
| 302 | Found | Temporary redirect |
| 403 | Forbidden | Origin authorization or WAF block |
| 404 | Not Found | Missing object or route |
| 500 | Internal Server Error | Backend application error |
| 502 | Bad Gateway | Invalid origin response or TLS failure |
| 503 | Service Unavailable | Origin unavailable or overloaded |
| 504 | Gateway Timeout | Origin response exceeds timeout |

### Common CloudFront 504 Causes

1. Backend application takes too long.
2. Origin cannot be reached.
3. Security group blocks CloudFront.
4. Firewall blocks origin connections.
5. Origin DNS is incorrect.
6. Application dependencies respond too slowly.
7. Database queries are delayed.
8. Backend CPU or memory is exhausted.
9. Origin timeout is unsuitable for the workload.
10. An upstream gateway returns its own 504.

---

## 07. CloudFront 502 vs. 504

HTTP 502 and HTTP 504 both involve gateway-to-origin communication problems.

However, their likely causes differ.

| Feature | HTTP 502 | HTTP 504 |
|---|---|---|
| Error | Bad Gateway | Gateway Timeout |
| Typical cause | Connection, TLS, or invalid response | Origin response too slow |
| TLS negotiation | Common investigation | Usually not the primary issue |
| Backend latency | Possible | Primary investigation |
| Origin accessibility | May fail | May still work |
| Direct application response | May fail immediately | May succeed slowly |
| Remediation | Correct connection or response issue | Correct latency or justified timeout |
| This lab | No | Yes |

### Example 502

CloudFront attempts HTTPS on a port serving plain HTTP.

The TLS negotiation fails.

### Example 504

CloudFront successfully sends the request to Nginx, but the backend takes too long to return the response.

### Important

Do not increase CloudFront's response timeout to fix a certificate mismatch or other TLS problem.

Do not assume a healthy EC2 status check proves that every application endpoint responds within its required time.

---

## 08. Understanding CloudFront Origin Timeouts

CloudFront provides several origin connection and response settings.

### Origin Connection Timeout

Controls how long CloudFront waits while establishing a connection to the origin.

### Origin Connection Attempts

Controls how many times CloudFront attempts an origin connection.

For custom origins, this setting also affects retry behavior when an origin response times out.

### Origin Response Timeout

Controls how long CloudFront waits for response data from the origin.

This is also called the origin read timeout.

### Origin Keep-Alive Timeout

Controls how long CloudFront attempts to maintain an idle connection after receiving an origin response.

### Lab Configuration

| Setting | Value |
|---|---:|
| Origin connection attempts | 2 |
| Origin connection timeout | 5 seconds |
| Origin response timeout | 5 seconds |
| Origin keep-alive timeout | 5 seconds |
| Injected backend delay | 20 seconds |

### Why the Lab Produces 504

The backend needs approximately 20 seconds to return the first response byte.

CloudFront is configured to wait only five seconds per attempt.

For GET requests, CloudFront may retry an origin request after the response timeout.

After its configured attempts are exhausted, the viewer can receive HTTP 504.

The total viewer request duration may therefore exceed five seconds.

---

## 09. Understanding Nginx and Python Backend Latency

The lab uses two server processes on one EC2 instance.

### Nginx

Nginx listens on TCP port 8080 and forwards requests to the Python application.

Example configuration:

```nginx
server {
    listen 8080 default_server;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:9000;
        proxy_read_timeout 90s;
        proxy_connect_timeout 5s;
        proxy_buffering off;
    }
}
```

### Python Backend

The Python application listens on the loopback address:

```text
127.0.0.1:9000
```

It exposes:

```text
/health
/slow
/
```

The `/slow` endpoint reads a delay from:

```text
/etc/cf504/delay_seconds
```

### Healthy State

```text
delay_seconds = 0
```

### Faulty State

```text
delay_seconds = 20
```

### Timeout Comparison

| Layer | Timeout |
|---|---:|
| Python backend processing | 20 seconds during fault |
| Nginx proxy read timeout | 90 seconds |
| CloudFront response timeout | 5 seconds per attempt |

This difference is intentional.

Nginx allows the backend enough time to finish, but CloudFront times out earlier.

The lab therefore isolates CloudFront's origin response timeout instead of producing an Nginx-generated 504.

---

## 10. Prerequisites and Safety

### Required Environment

- Authorized AWS account.
- WSL2 Ubuntu.
- AWS CLI v2.
- Bash.
- Python 3.
- jq.
- curl.
- dig.
- netcat.
- Git.

### Required AWS Permissions

| Service | Permissions |
|---|---|
| STS | GetCallerIdentity |
| SSM | GetParameter |
| SSM | DescribeInstanceInformation |
| SSM | SendCommand |
| SSM | GetCommandInvocation |
| EC2 | DescribeInstances |
| EC2 | DescribeInstanceStatus |
| EC2 | DescribeManagedPrefixLists |
| EC2 | DescribeInstanceTypeOfferings |
| EC2 | DescribeSecurityGroups |
| CloudFormation | ValidateTemplate |
| CloudFormation | CreateStack |
| CloudFormation | DescribeStacks |
| CloudFormation | DescribeStackEvents |
| CloudFormation | DeleteStack |
| CloudFront | CreateDistribution |
| CloudFront | GetDistribution |
| CloudFront | GetDistributionConfig |
| CloudFront | UpdateDistribution |
| CloudFront | DeleteDistribution |
| CloudFront | ListDistributions |
| CloudWatch | GetMetricStatistics |
| IAM | Permissions required for stack-managed role and profile |

The AWS identity also requires permission to acknowledge IAM resource creation through CloudFormation.

### Safety Requirements

- Use a dedicated AWS sandbox.
- Create new lab infrastructure.
- Do not modify production distributions.
- Do not expose sensitive application data.
- Avoid opening SSH.
- Keep the Python backend bound to loopback.
- Restrict Nginx ingress.
- Preserve investigation evidence.
- Remove the injected delay after testing.
- Delete temporary infrastructure after completion.

---

## 11. Prepare WSL2 Ubuntu

Update the Ubuntu package index.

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
  dnsutils \
  netcat-openbsd
```

Verify the installed tools.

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

Verify the variables.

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

Create the Lab 04 folder.

```bash
mkdir -p 04-cloudfront-504-gateway-timeout
cd 04-cloudfront-504-gateway-timeout
```

Create working directories.

```bash
mkdir -p configs evidence
```

Configure lab variables.

```bash
export INCIDENT_ID="INC-CF-004"

export LAB_SUFFIX=$(python3 -c \
  'import uuid; print(uuid.uuid4().hex[:10])')

export STACK_NAME="cf504-origin-${LAB_SUFFIX}"

export ORIGIN_ID="cf504-nginx-origin"

export MY_IP=$(curl -4fsS https://checkip.amazonaws.com)

export CACHE_POLICY_ID="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
```

Create `.gitignore`.

```bash
cat > .gitignore <<'EOF'
configs/
evidence/
lab04-resources.env
.env
.env.*
*.pem
*.key
.aws/
*.log
*.tmp
EOF
```

Create a function to preserve resource identifiers.

```bash
save_lab_env() {
  local variable

  (
    umask 077

    for variable in \
      AWS_REGION AWS_DEFAULT_REGION ACCOUNT_ID \
      INCIDENT_ID LAB_SUFFIX STACK_NAME ORIGIN_ID \
      MY_IP CACHE_POLICY_ID AMI_ID LAB_AZ CF_PREFIX_LIST \
      INSTANCE_ID ORIGIN_DOMAIN PUBLIC_IP SG_ID \
      DIST_ID CF_DOMAIN DIST_ARN CMD_ID
    do
      if [[ -v "$variable" ]]; then
        printf 'export %s=%q\n' \
          "$variable" "${!variable}"
      fi
    done
  ) > lab04-resources.env
}
```

Save the initial state.

```bash
save_lab_env
chmod 600 lab04-resources.env
```

To restore variables after opening a new terminal:

```bash
source lab04-resources.env
export AWS_PAGER=""
```

---

## 13. Find the Amazon Linux AMI and CloudFront Prefix List

### Step 1 — Retrieve Amazon Linux 2023 AMI

```bash
export AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value \
  --output text)
```

### Step 2 — Find an Availability Zone

```bash
export LAB_AZ=$(aws ec2 describe-instance-type-offerings \
  --location-type availability-zone \
  --filters Name=instance-type,Values=t3.micro \
  --query 'sort_by(InstanceTypeOfferings,&Location)[0].Location' \
  --output text)
```

### Step 3 — Retrieve CloudFront Prefix List

```bash
export CF_PREFIX_LIST=$(aws ec2 describe-managed-prefix-lists \
  --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
  --query 'PrefixLists[0].PrefixListId' \
  --output text)
```

### Step 4 — Verify Variables

```bash
printf 'AMI: %s\nAZ: %s\nPrefix List: %s\n' \
  "$AMI_ID" \
  "$LAB_AZ" \
  "$CF_PREFIX_LIST"
```

Do not continue if a value is empty or `None`.

Save variables.

```bash
save_lab_env
```

### Cloud Security Consideration

The CloudFront origin-facing managed prefix list allows security group rules to reference CloudFront infrastructure without manually maintaining CloudFront IP ranges.

The prefix list has a security group rule weight of 55.

A security group using the default quota of 60 rules can therefore have limited space for additional rules.

The prefix list restricts the network source but does not authenticate a particular CloudFront distribution.

---

## 14. Create the EC2 Origin Infrastructure

We will use AWS CloudFormation to create:

- One VPC.
- One public subnet.
- One internet gateway.
- One route table.
- One security group.
- One EC2 instance.
- One IAM role.
- One IAM instance profile.
- Nginx.
- A Python application.
- A systemd service for the Python backend.

### Create the CloudFormation Template

```bash
cat > configs/origin.yaml <<'YAML'
AWSTemplateFormatVersion: '2010-09-09'
Description: CloudFront 504 Gateway Timeout troubleshooting lab

Parameters:
  AmiId:
    Type: AWS::EC2::Image::Id

  AvailabilityZone:
    Type: AWS::EC2::AvailabilityZone::Name

  OperatorCidr:
    Type: String

  CloudFrontPrefixList:
    Type: String

Resources:

  LabVPC:
    Type: AWS::EC2::VPC
    Properties:
      CidrBlock: 10.54.0.0/16
      EnableDnsSupport: true
      EnableDnsHostnames: true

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
      CidrBlock: 10.54.1.0/24
      AvailabilityZone: !Ref AvailabilityZone
      MapPublicIpOnLaunch: true

  RouteTable:
    Type: AWS::EC2::RouteTable
    Properties:
      VpcId: !Ref LabVPC

  DefaultRoute:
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
      GroupDescription: CloudFront 504 lab origin on port 8080
      VpcId: !Ref LabVPC
      SecurityGroupIngress:
        - IpProtocol: tcp
          FromPort: 8080
          ToPort: 8080
          SourcePrefixListId: !Ref CloudFrontPrefixList

        - IpProtocol: tcp
          FromPort: 8080
          ToPort: 8080
          CidrIp: !Ref OperatorCidr

  OriginRole:
    Type: AWS::IAM::Role
    Properties:
      AssumeRolePolicyDocument:
        Version: '2012-10-17'
        Statement:
          - Effect: Allow
            Principal:
              Service: ec2.amazonaws.com
            Action: sts:AssumeRole
      ManagedPolicyArns:
        - arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore

  OriginInstanceProfile:
    Type: AWS::IAM::InstanceProfile
    Properties:
      Roles:
        - !Ref OriginRole

  OriginInstance:
    Type: AWS::EC2::Instance
    DependsOn:
      - DefaultRoute
      - RouteAssociation
    Properties:
      ImageId: !Ref AmiId
      InstanceType: t3.micro
      SubnetId: !Ref PublicSubnet
      SecurityGroupIds:
        - !Ref OriginSecurityGroup
      IamInstanceProfile: !Ref OriginInstanceProfile

      MetadataOptions:
        HttpTokens: required
        HttpEndpoint: enabled

      Tags:
        - Key: Name
          Value: cf504-nginx-python-origin

      UserData:
        Fn::Base64: |
          #!/bin/bash
          set -euxo pipefail

          dnf install -y nginx python3

          mkdir -p /opt/cf504 /etc/cf504
          echo 0 > /etc/cf504/delay_seconds

          cat > /opt/cf504/app.py <<'PY'
          from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
          from pathlib import Path
          import time

          DELAY_FILE = Path("/etc/cf504/delay_seconds")

          class Handler(BaseHTTPRequestHandler):
              def do_GET(self):
                  path = self.path.split("?", 1)[0]

                  if path == "/health":
                      content = b"HEALTHY\n"
                      status = 200

                  elif path == "/slow":
                      try:
                          delay = float(DELAY_FILE.read_text().strip())
                      except (ValueError, OSError):
                          delay = 0

                      delay = max(0, min(delay, 60))
                      time.sleep(delay)

                      content = (
                          f"RESPONSE OK after {delay} seconds\n"
                      ).encode()
                      status = 200

                  elif path == "/":
                      content = b"CloudFront Lab 04 Origin\n"
                      status = 200

                  else:
                      content = b"Not Found\n"
                      status = 404

                  self.send_response(status)
                  self.send_header("Content-Type", "text/plain")
                  self.send_header("Cache-Control", "no-store")
                  self.send_header("Content-Length", str(len(content)))
                  self.end_headers()

                  try:
                      self.wfile.write(content)
                  except (BrokenPipeError, ConnectionResetError):
                      pass

          ThreadingHTTPServer(
              ("127.0.0.1", 9000), Handler
          ).serve_forever()
          PY

          cat > /etc/systemd/system/cf504-app.service <<'SERVICE'
          [Unit]
          Description=CloudFront 504 Python Backend
          After=network.target

          [Service]
          Type=simple
          User=ec2-user
          Group=ec2-user
          ExecStart=/usr/bin/python3 /opt/cf504/app.py
          Restart=always
          RestartSec=2

          [Install]
          WantedBy=multi-user.target
          SERVICE

          cat > /etc/nginx/conf.d/cf504.conf <<'NGINX'
          server {
              listen 8080 default_server;
              server_name _;

              location / {
                  proxy_pass http://127.0.0.1:9000;
                  proxy_http_version 1.1;
                  proxy_set_header Host $host;
                  proxy_read_timeout 90s;
                  proxy_connect_timeout 5s;
                  proxy_buffering off;
              }
          }
          NGINX

          if command -v setsebool >/dev/null 2>&1; then
              setsebool -P httpd_can_network_connect 1 || true
          fi

          systemctl daemon-reload
          systemctl enable --now cf504-app

          nginx -t
          systemctl enable --now nginx

          systemctl enable --now amazon-ssm-agent || true

          curl -fsS http://127.0.0.1:9000/health
          curl -fsS http://127.0.0.1:8080/health

Outputs:

  InstanceId:
    Value: !Ref OriginInstance

  PublicDNS:
    Value: !GetAtt OriginInstance.PublicDnsName

  PublicIP:
    Value: !GetAtt OriginInstance.PublicIp

  SecurityGroupId:
    Value: !Ref OriginSecurityGroup

  VpcId:
    Value: !Ref LabVPC
YAML
```

### Validate the Template

```bash
aws cloudformation validate-template \
  --template-body file://configs/origin.yaml
```

Expected result: AWS confirms the template is valid and returns recognized parameters.

---

## 15. Deploy the EC2 Origin Using CloudFormation

### Step 1 — Create the Stack

```bash
aws cloudformation create-stack \
  --stack-name "$STACK_NAME" \
  --template-body file://configs/origin.yaml \
  --capabilities CAPABILITY_IAM \
  --parameters \
    ParameterKey=AmiId,ParameterValue="$AMI_ID" \
    ParameterKey=AvailabilityZone,ParameterValue="$LAB_AZ" \
    ParameterKey=OperatorCidr,ParameterValue="${MY_IP}/32" \
    ParameterKey=CloudFrontPrefixList,ParameterValue="$CF_PREFIX_LIST"
```

### Step 2 — Wait for Deployment

```bash
aws cloudformation wait stack-create-complete \
  --stack-name "$STACK_NAME"
```

### Step 3 — Verify Stack Status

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

### Step 4 — Retrieve Stack Outputs

```bash
aws cloudformation describe-stacks \
  --stack-name "$STACK_NAME" \
  --query 'Stacks[0].Outputs' \
  --output json \
  > evidence/stack-outputs.json
```

### Step 5 — Extract Resource Identifiers

```bash
export INSTANCE_ID=$(jq -r \
  '.[] | select(.OutputKey=="InstanceId") | .OutputValue' \
  evidence/stack-outputs.json)

export ORIGIN_DOMAIN=$(jq -r \
  '.[] | select(.OutputKey=="PublicDNS") | .OutputValue' \
  evidence/stack-outputs.json)

export PUBLIC_IP=$(jq -r \
  '.[] | select(.OutputKey=="PublicIP") | .OutputValue' \
  evidence/stack-outputs.json)

export SG_ID=$(jq -r \
  '.[] | select(.OutputKey=="SecurityGroupId") | .OutputValue' \
  evidence/stack-outputs.json)
```

### Step 6 — Save Resource Identifiers

```bash
save_lab_env
```

### Step 7 — Verify EC2 Status

```bash
aws ec2 wait instance-status-ok \
  --instance-ids "$INSTANCE_ID"
```

### Step 8 — Verify Origin Endpoint

```bash
curl -i \
  "http://${ORIGIN_DOMAIN}:8080/health"
```

Expected:

```text
HTTP/1.1 200 OK

HEALTHY
```

The instance can pass EC2 status checks before its user-data script finishes.

If needed, retry the endpoint until Nginx and the Python backend have started.

---

## 16. Verify Nginx, Python Backend, and Systems Manager

### Test 1 — Health Endpoint

```bash
curl -sS \
  -w "HTTP %{http_code}\n" \
  "http://${ORIGIN_DOMAIN}:8080/health"
```

Expected:

```text
HEALTHY
HTTP 200
```

### Test 2 — Slow Endpoint Before Fault Injection

```bash
curl -sS \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "http://${ORIGIN_DOMAIN}:8080/slow"
```

Expected:

```text
RESPONSE OK after 0.0 seconds
HTTP 200
```

### Test 3 — Verify SSM Instance Registration

```bash
aws ssm describe-instance-information \
  --query "InstanceInformationList[?InstanceId=='${INSTANCE_ID}'].[InstanceId,PingStatus]" \
  --output table
```

Expected status:

```text
Online
```

### Test 4 — Verify EC2 Instance Status

```bash
aws ec2 describe-instance-status \
  --instance-ids "$INSTANCE_ID" \
  --output table \
  | tee evidence/ec2-initial-status.txt
```

### Test 5 — Verify TCP Connectivity

```bash
nc -vz -w 5 "$ORIGIN_DOMAIN" 8080
```

Expected: TCP connection succeeds.

### Baseline Origin Verification

| Component | Expected |
|---|---|
| EC2 | Running |
| Nginx | Active |
| Python backend | Active |
| Port 8080 | Reachable |
| Port 9000 | Bound to localhost |
| `/health` | HTTP 200 |
| `/slow` | HTTP 200 |
| Backend delay | 0 seconds |
| SSM | Online |

---

## 17. Create the CloudFront Distribution

### Step 1 — Generate Distribution Configuration

```bash
jq -n \
  --arg caller "cf504-${LAB_SUFFIX}" \
  --arg origin "$ORIGIN_ID" \
  --arg domain "$ORIGIN_DOMAIN" \
  --arg cache "$CACHE_POLICY_ID" '
{
  CallerReference: $caller,
  Comment: "Lab 04 CloudFront 504 Gateway Timeout",
  Enabled: true,

  Origins: {
    Quantity: 1,
    Items: [{
      Id: $origin,
      DomainName: $domain,
      OriginPath: "",
      ConnectionAttempts: 2,
      ConnectionTimeout: 5,

      CustomOriginConfig: {
        HTTPPort: 8080,
        HTTPSPort: 443,
        OriginProtocolPolicy: "http-only",

        OriginSslProtocols: {
          Quantity: 1,
          Items: ["TLSv1.2"]
        },

        OriginReadTimeout: 5,
        OriginKeepaliveTimeout: 5
      }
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
      ErrorCode: 504,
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

### Step 3 — Create the Distribution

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

### Step 5 — Extract Distribution Domain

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

### Distribution Configuration

| Setting | Value |
|---|---|
| Origin type | EC2 custom origin |
| Origin protocol | HTTP only |
| Origin HTTP port | 8080 |
| Viewer protocol | Redirect to HTTPS |
| Cache policy | CachingDisabled |
| Origin response timeout | 5 seconds |
| Origin connection timeout | 5 seconds |
| Origin connection attempts | 2 |
| Origin keep-alive timeout | 5 seconds |
| 504 error caching minimum TTL | 0 |
| CloudFront certificate | Default CloudFront certificate |

### Important

The response timeout is intentionally shorter than the delay we will inject.

The cache policy disables normal content caching so repeated application requests reach the origin.

---

## 18. Wait for CloudFront Deployment

Check the distribution status.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.{Id:Id,Status:Status,Domain:DomainName,Enabled:DistributionConfig.Enabled}' \
  --output table
```

A newly created distribution may show:

```text
InProgress
```

Wait for global deployment.

```bash
aws cloudfront wait distribution-deployed \
  --id "$DIST_ID"
```

Verify the final status.

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  --query 'Distribution.Status' \
  --output text
```

Expected:

```text
Deployed
```

Save the deployed distribution configuration.

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-baseline.json
```

Display the application URL.

```bash
echo "https://${CF_DOMAIN}"
```

---

## 19. Establish the Healthy HTTP Baseline

Before introducing the fault, verify that CloudFront can retrieve content from the EC2 origin.

### Test 1 — Health Endpoint

```bash
curl -sS \
  -D evidence/healthy-headers.txt \
  -o evidence/healthy-body.txt \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "https://${CF_DOMAIN}/health"
```

Expected status:

```text
HTTP 200
```

Expected body:

```text
HEALTHY
```

### Test 2 — Slow Endpoint Before Fault

```bash
curl -sS \
  -D evidence/slow-healthy-headers.txt \
  -o evidence/slow-healthy-body.txt \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "https://${CF_DOMAIN}/slow"
```

Expected:

```text
HTTP 200
```

### Test 3 — Homepage

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/"
```

Expected:

```text
HTTP 200
```

### Test 4 — Record Healthy Status

```bash
export HEALTHY_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/slow")
```

Verify:

```bash
test "$HEALTHY_STATUS" = "200" \
  && echo "HEALTHY BASELINE VERIFIED"
```

### Healthy Baseline Matrix

| Endpoint | Expected |
|---|---|
| Direct origin `/health` | 200 |
| Direct origin `/slow` | 200 |
| CloudFront `/health` | 200 |
| CloudFront `/slow` | 200 |
| CloudFront `/` | 200 |
| EC2 status | Running |
| SSM | Online |
| Backend delay | 0 seconds |

---

## 20. Fault Injection — Introduce Backend Latency

The application currently responds immediately.

We will use Systems Manager Run Command to configure a 20-second delay.

### Step 1 — Verify Systems Manager Connectivity

```bash
aws ssm describe-instance-information \
  --query "InstanceInformationList[?InstanceId=='${INSTANCE_ID}'].[InstanceId,PingStatus]" \
  --output table
```

Expected:

```text
Online
```

### Step 2 — Create the Fault-Injection Command

```bash
jq -n '{
  commands: [
    "printf 20 > /etc/cf504/delay_seconds",
    "cat /etc/cf504/delay_seconds",
    "systemctl is-active cf504-app",
    "systemctl is-active nginx"
  ]
}' > configs/ssm-inject-fault.json
```

### Step 3 — Execute Fault Injection

```bash
export CMD_ID=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --comment "INC-CF-004 controlled application delay" \
  --parameters file://configs/ssm-inject-fault.json \
  --query Command.CommandId \
  --output text)
```

### Step 4 — Wait for Execution

```bash
aws ssm wait command-executed \
  --command-id "$CMD_ID" \
  --instance-id "$INSTANCE_ID"
```

### Step 5 — Retrieve Results

```bash
aws ssm get-command-invocation \
  --command-id "$CMD_ID" \
  --instance-id "$INSTANCE_ID" \
  > evidence/ssm-fault-result.json
```

### Step 6 — Inspect Results

```bash
jq '{
  Status,
  StandardOutputContent,
  StandardErrorContent
}' evidence/ssm-fault-result.json
```

Expected output includes:

```text
20
active
active
```

### Step 7 — Save State

```bash
save_lab_env
```

### Fault Result

The `/slow` endpoint now waits approximately 20 seconds before returning HTTP 200 from the backend.

CloudFront's five-second origin response timeout remains unchanged.

---

## 21. Reproduce the CloudFront HTTP 504 Error

Record the incident start time.

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  | tee evidence/incident-start.txt
```

### Test 1 — Request the Slow Endpoint

```bash
curl -sS \
  --max-time 35 \
  -D evidence/504-headers.txt \
  -o evidence/504-body.html \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "https://${CF_DOMAIN}/slow"
```

Expected:

```text
HTTP 504
```

CloudFront may perform more than one origin attempt, so the viewer's total request duration can exceed five seconds.

### Test 2 — Inspect HTTP Headers

```bash
cat evidence/504-headers.txt
```

Example response:

```text
HTTP/2 504
content-type: text/html
x-cache: Error from cloudfront
via: 1.1 example.cloudfront.net (CloudFront)
x-amz-cf-id: EXAMPLE_REQUEST_ID
```

Exact headers and response content may vary.

### Test 3 — Inspect Error Body

```bash
cat evidence/504-body.html
```

A CloudFront-generated response may indicate that the request could not be satisfied because communication with the origin failed or timed out.

### Test 4 — Record Failure Status

```bash
export FAILED_STATUS=$(curl -sS \
  --max-time 35 \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/slow")
```

Verify:

```bash
test "$FAILED_STATUS" = "504" \
  && echo "CLOUDFRONT HTTP 504 REPRODUCED"
```

### Test 5 — Verify Health Endpoint Still Works

```bash
curl -sS \
  -o /dev/null \
  -w "HTTP %{http_code}\n" \
  "https://${CF_DOMAIN}/health"
```

Expected:

```text
HTTP 200
```

### Fault Verification Matrix

| Test | Expected Result |
|---|---|
| EC2 instance | Running |
| Nginx | Active |
| Python backend | Active |
| `/health` | 200 |
| `/slow` through CloudFront | 504 |
| Backend delay | 20 seconds |
| CloudFront timeout | 5 seconds per attempt |

---

## 22. Investigate CloudFront Response and Configuration

### Investigation 1 — Inspect Response Headers

```bash
grep -Ei \
  'HTTP/|server:|x-cache:|age:|via:|x-amz-cf-id:|x-amz-cf-pop:' \
  evidence/504-headers.txt
```

### Important Headers

| Header | Purpose |
|---|---|
| HTTP Status | Confirms the error |
| X-Cache | Provides cache/error handling context |
| Via | Shows intermediate proxy information |
| X-Amz-Cf-Id | Identifies the CloudFront request |
| X-Amz-Cf-Pop | Identifies the CloudFront edge location |
| Age | Indicates cached response age when present |

### Investigation 2 — Retrieve Distribution Details

```bash
aws cloudfront get-distribution \
  --id "$DIST_ID" \
  > evidence/distribution-investigation.json
```

### Investigation 3 — Inspect Distribution State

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

### Investigation 4 — Retrieve Origin Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  > evidence/distribution-config-investigation.json
```

### Investigation 5 — Inspect Origin Timeout Settings

```bash
jq '.DistributionConfig.Origins.Items[] | {
  Id,
  DomainName,
  ConnectionAttempts,
  ConnectionTimeout,
  OriginReadTimeout: .CustomOriginConfig.OriginReadTimeout,
  Protocol: .CustomOriginConfig.OriginProtocolPolicy,
  HTTPPort: .CustomOriginConfig.HTTPPort
}' evidence/distribution-config-investigation.json
```

Expected values include:

```text
ConnectionAttempts = 2
ConnectionTimeout = 5
OriginReadTimeout = 5
Protocol = http-only
HTTPPort = 8080
```

### Investigation 6 — Verify Target Origin

```bash
jq '.DistributionConfig.DefaultCacheBehavior | {
  TargetOriginId,
  ViewerProtocolPolicy,
  CachePolicyId
}' evidence/distribution-config-investigation.json
```

Expected origin:

```text
cf504-nginx-origin
```

### Investigation 7 — Inspect Error Caching

```bash
jq '.DistributionConfig.CustomErrorResponses' \
  evidence/distribution-config-investigation.json
```

Expected values include:

```json
{
  "ErrorCode": 504,
  "ErrorCachingMinTTL": 0
}
```

### Investigation Conclusion

CloudFront is enabled, deployed, and configured to contact the intended EC2 origin.

The origin response timeout is five seconds per attempt, while the application delay is 20 seconds.

---

## 23. Investigate EC2, Nginx, DNS, and Network Connectivity

### Investigation 1 — Verify EC2 Instance State

```bash
aws ec2 describe-instances \
  --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].{
    State:State.Name,
    PublicIP:PublicIpAddress,
    PublicDNS:PublicDnsName,
    InstanceType:InstanceType
  }' \
  --output table
```

Expected instance state:

```text
running
```

### Investigation 2 — Verify Instance Status Checks

```bash
aws ec2 describe-instance-status \
  --instance-ids "$INSTANCE_ID" \
  > evidence/ec2-status.json
```

```bash
jq '.InstanceStatuses[] | {
  InstanceId,
  InstanceStatus,
  SystemStatus
}' evidence/ec2-status.json
```

Expected: Instance and system checks pass.

### Investigation 3 — Verify Nginx and Python Processes

Create a Systems Manager diagnostic command.

```bash
jq -n '{
  commands: [
    "systemctl is-active nginx",
    "systemctl is-active cf504-app",
    "ss -ltnp | grep -E \":(8080|9000)\"",
    "cat /etc/cf504/delay_seconds",
    "curl -fsS http://127.0.0.1:8080/health"
  ]
}' > configs/ssm-health-check.json
```

Execute the command.

```bash
export HEALTH_CMD=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --parameters file://configs/ssm-health-check.json \
  --query Command.CommandId \
  --output text)
```

Wait for completion.

```bash
aws ssm wait command-executed \
  --command-id "$HEALTH_CMD" \
  --instance-id "$INSTANCE_ID"
```

Retrieve the result.

```bash
aws ssm get-command-invocation \
  --command-id "$HEALTH_CMD" \
  --instance-id "$INSTANCE_ID" \
  > evidence/origin-health-check.json
```

Inspect output.

```bash
jq -r '.StandardOutputContent' \
  evidence/origin-health-check.json
```

Expected output includes:

```text
active
active
20
HEALTHY
```

### Investigation 4 — Check Nginx Configuration

```bash
jq -n '{
  commands: [
    "nginx -t",
    "grep -n \"proxy_read_timeout\" /etc/nginx/conf.d/cf504.conf",
    "grep -n \"proxy_pass\" /etc/nginx/conf.d/cf504.conf"
  ]
}' > configs/ssm-nginx-check.json
```

Execute using Systems Manager.

```bash
export NGINX_CMD=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --parameters file://configs/ssm-nginx-check.json \
  --query Command.CommandId \
  --output text)
```

```bash
aws ssm wait command-executed \
  --command-id "$NGINX_CMD" \
  --instance-id "$INSTANCE_ID"
```

```bash
aws ssm get-command-invocation \
  --command-id "$NGINX_CMD" \
  --instance-id "$INSTANCE_ID" \
  > evidence/nginx-config-check.json
```

### Investigation 5 — Verify DNS Resolution

```bash
dig "$ORIGIN_DOMAIN" \
  > evidence/origin-dns.txt
```

Display resolved IP addresses.

```bash
dig +short "$ORIGIN_DOMAIN"
```

Compare with the instance public IP.

```bash
echo "$PUBLIC_IP"
```

### Investigation 6 — Verify TCP Connectivity

```bash
nc -vz -w 5 "$ORIGIN_DOMAIN" 8080 \
  2>&1 | tee evidence/tcp-check.txt
```

Expected: TCP connection succeeds.

### Investigation 7 — Inspect Security Group

```bash
aws ec2 describe-security-groups \
  --group-ids "$SG_ID" \
  > evidence/security-group.json
```

```bash
jq '.SecurityGroups[0].IpPermissions' \
  evidence/security-group.json
```

Verify that the security group permits port 8080 from the CloudFront managed prefix list and the lab operator's public IP.

### Investigation Summary

| Component | Expected Finding |
|---|---|
| EC2 | Running |
| EC2 status checks | Passed |
| Nginx | Active |
| Python backend | Active |
| DNS | Resolves |
| TCP 8080 | Reachable |
| Security group | Correct |
| Health endpoint | HTTP 200 |
| Slow endpoint | Delayed |
| Backend delay | 20 seconds |

---

## 24. Measure Origin Response Latency

### Investigation 1 — Measure the Direct Origin

```bash
curl -sS \
  --max-time 35 \
  -o evidence/direct-slow-body.txt \
  -w 'DNS: %{time_namelookup}s\nConnect: %{time_connect}s\nFirst byte: %{time_starttransfer}s\nTotal: %{time_total}s\nHTTP: %{http_code}\n' \
  "http://${ORIGIN_DOMAIN}:8080/slow" \
  | tee evidence/direct-slow-timing.txt
```

Expected observations:

```text
DNS: small
Connect: small
First byte: approximately 20 seconds
Total: approximately 20 seconds
HTTP: 200
```

Exact timing values vary.

### Investigation 2 — Measure CloudFront

```bash
curl -sS \
  --max-time 35 \
  -o evidence/cloudfront-slow-body.txt \
  -w 'DNS: %{time_namelookup}s\nConnect: %{time_connect}s\nFirst byte: %{time_starttransfer}s\nTotal: %{time_total}s\nHTTP: %{http_code}\n' \
  "https://${CF_DOMAIN}/slow" \
  | tee evidence/cloudfront-slow-timing.txt
```

Expected HTTP status:

```text
504
```

CloudFront's total response time can exceed five seconds because of the configured origin retry behavior.

### Investigation 3 — Compare Results

| Measurement | Direct EC2 | CloudFront |
|---|---|---|
| TCP connection | Successful | Successful |
| Backend processing | 20 seconds | 20-second backend delay |
| Origin response timeout | Nginx allows 90 seconds | 5 seconds per attempt |
| HTTP result | 200 | 504 |

### Investigation 4 — Verify the Application Delay File

```bash
jq -n '{
  commands: [
    "cat /etc/cf504/delay_seconds"
  ]
}' > configs/ssm-read-delay.json
```

Execute:

```bash
export DELAY_CMD=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --parameters file://configs/ssm-read-delay.json \
  --query Command.CommandId \
  --output text)
```

Wait:

```bash
aws ssm wait command-executed \
  --command-id "$DELAY_CMD" \
  --instance-id "$INSTANCE_ID"
```

Retrieve the value:

```bash
aws ssm get-command-invocation \
  --command-id "$DELAY_CMD" \
  --instance-id "$INSTANCE_ID" \
  --query StandardOutputContent \
  --output text
```

Expected:

```text
20
```

### Latency Interpretation

The backend application needs approximately 20 seconds to generate the response.

CloudFront waits five seconds per origin response attempt.

The backend exceeds the configured timeout.

This explains why the direct EC2 request succeeds while the CloudFront request returns HTTP 504.

---

## 25. Root Cause Analysis

### Investigation Summary

| Investigation | Expected Finding | Status |
|---|---|---|
| CloudFront distribution | Deployed | Healthy |
| CloudFront enabled | True | Healthy |
| EC2 instance | Running | Healthy |
| EC2 status checks | Passed | Healthy |
| Nginx | Active | Healthy |
| Python backend | Running | Healthy |
| DNS resolution | Successful | Healthy |
| Security group | Allows required traffic | Healthy |
| TCP connectivity | Successful | Healthy |
| `/health` | HTTP 200 | Healthy |
| Direct `/slow` | HTTP 200 after 20 seconds | Slow |
| CloudFront `/slow` | HTTP 504 | Failed |
| Origin response timeout | 5 seconds | Configured limit |
| Application processing | 20 seconds | Root cause |

### Primary Root Cause

The Python backend requires approximately 20 seconds to generate a response from the `/slow` endpoint.

CloudFront is configured with a five-second origin response timeout.

The application does not return the expected response within that interval.

CloudFront retries eligible GET requests according to the configured origin connection attempts.

After the unsuccessful attempts, the viewer receives HTTP 504.

### Five Whys Analysis

| Question | Answer |
|---|---|
| Why did users receive HTTP 504? | CloudFront did not receive a timely origin response. |
| Why was the response delayed? | The backend took 20 seconds to process the request. |
| Why did the backend take 20 seconds? | A controlled application delay was introduced. |
| Why did CloudFront terminate the request? | The five-second response timeout was exceeded. |
| How could the incident be prevented? | Monitor application latency, validate deployments, optimize backend processing, and configure appropriate timeouts. |

### Root Cause Statement

The CloudFront distribution returned HTTP 504 Gateway Timeout because the Python backend's 20-second response delay exceeded CloudFront's configured five-second origin response timeout.

The incident was caused by excessive application latency rather than a failed EC2 instance, incorrect security group, or DNS problem.

---

## 26. Remediation — Restore Backend Performance

### Step 1 — Prepare Remediation

We will remove the artificial backend delay.

The remediation does not require increasing CloudFront's timeout.

```bash
jq -n '{
  commands: [
    "printf 0 > /etc/cf504/delay_seconds",
    "cat /etc/cf504/delay_seconds",
    "systemctl is-active cf504-app",
    "systemctl is-active nginx"
  ]
}' > configs/ssm-remediation.json
```

### Step 2 — Execute Remediation

```bash
export REMEDIATION_CMD=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --comment "INC-CF-004 restore backend performance" \
  --parameters file://configs/ssm-remediation.json \
  --query Command.CommandId \
  --output text)
```

### Step 3 — Wait for Execution

```bash
aws ssm wait command-executed \
  --command-id "$REMEDIATION_CMD" \
  --instance-id "$INSTANCE_ID"
```

### Step 4 — Retrieve Remediation Results

```bash
aws ssm get-command-invocation \
  --command-id "$REMEDIATION_CMD" \
  --instance-id "$INSTANCE_ID" \
  > evidence/remediation-result.json
```

### Step 5 — Verify the Result

```bash
jq '{
  Status,
  StandardOutputContent,
  StandardErrorContent
}' evidence/remediation-result.json
```

Expected output includes:

```text
0
active
active
```

### Step 6 — Verify Direct Origin Recovery

```bash
curl -sS \
  -D evidence/origin-recovered-headers.txt \
  -o evidence/origin-recovered-body.txt \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "http://${ORIGIN_DOMAIN}:8080/slow"
```

Expected status:

```text
HTTP 200
```

Expected body:

```text
RESPONSE OK after 0.0 seconds
```

### Security Consideration

Increasing CloudFront's timeout is not always the correct solution.

For real production workloads, investigate:

- Slow SQL queries.
- CPU saturation.
- Memory pressure.
- Excessive synchronous processing.
- Slow external APIs.
- Database connection exhaustion.
- Application thread exhaustion.
- Network latency.

Only increase origin timeouts when justified by legitimate application requirements.

---

## 27. Recovery Verification and CloudWatch Monitoring

### Verification 1 — Test Recovered CloudFront Endpoint

```bash
curl -sS \
  -D evidence/recovered-headers.txt \
  -o evidence/recovered-body.txt \
  -w "HTTP %{http_code} | Total %{time_total}s\n" \
  "https://${CF_DOMAIN}/slow"
```

Expected:

```text
HTTP 200
```

### Verification 2 — Inspect Response Body

```bash
cat evidence/recovered-body.txt
```

Expected:

```text
RESPONSE OK after 0.0 seconds
```

### Verification 3 — Record Recovered Status

```bash
export RECOVERED_STATUS=$(curl -sS \
  -o /dev/null \
  -w '%{http_code}' \
  "https://${CF_DOMAIN}/slow")
```

Verify:

```bash
test "$RECOVERED_STATUS" = "200" \
  && echo "CLOUDFRONT 504 INCIDENT RESOLVED"
```

### Verification 4 — Compare All Three Stages

```bash
printf '%-22s %s\n' \
  "Healthy baseline:" "$HEALTHY_STATUS" \
  "Fault injection:" "$FAILED_STATUS" \
  "After remediation:" "$RECOVERED_STATUS"
```

Expected:

```text
Healthy baseline:       200
Fault injection:        504
After remediation:      200
```

### Verification 5 — Test All Endpoints

```bash
for path in / /health /slow
do
  curl -sS \
    -o /dev/null \
    -w "${path} -> HTTP %{http_code} | %{time_total}s\n" \
    "https://${CF_DOMAIN}${path}"
done | tee evidence/recovery-endpoints.txt
```

Expected:

```text
/ -> HTTP 200
/health -> HTTP 200
/slow -> HTTP 200
```

### Verification 6 — Verify Origin Timeout Configuration

```bash
aws cloudfront get-distribution-config \
  --id "$DIST_ID" \
  --query 'DistributionConfig.Origins.Items[0].CustomOriginConfig.OriginReadTimeout' \
  --output text
```

Expected:

```text
5
```

The application was repaired without increasing the CloudFront timeout.

### Verification 7 — Record Recovery Time

```bash
date -u +"%Y-%m-%dT%H:%M:%SZ" \
  > evidence/incident-recovery.txt
```

### Verification 8 — Investigate CloudWatch 5xx Metrics

Configure a monitoring window.

```bash
export START_TIME=$(date -u -d "60 minutes ago" \
  +"%Y-%m-%dT%H:%M:%SZ")

export END_TIME=$(date -u \
  +"%Y-%m-%dT%H:%M:%SZ")
```

Retrieve CloudFront 5xx error rate.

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
  | tee evidence/cloudfront-5xx-metrics.json
```

Retrieve request count.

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

CloudWatch metrics may take several minutes to appear.

An empty `Datapoints` array immediately after testing does not mean that no errors occurred.

### Recommended Monitoring Metrics

| Metric | Purpose |
|---|---|
| Requests | Total viewer requests |
| 5xxErrorRate | Server error percentage |
| TotalErrorRate | Overall error percentage |
| OriginLatency | Origin latency when enabled |
| EC2 CPUUtilization | Instance CPU usage |
| Application request duration | Application processing time |
| Nginx upstream response time | Backend response latency |
| Database query duration | Identify slow database operations |

### Before and After Comparison

| Component | During Incident | After Remediation |
|---|---|---|
| CloudFront `/health` | 200 | 200 |
| CloudFront `/slow` | 504 | 200 |
| EC2 | Running | Running |
| Nginx | Active | Active |
| Python backend | Active | Active |
| Backend processing delay | 20 seconds | 0 seconds |
| CloudFront response timeout | 5 seconds | 5 seconds |
| Application availability | Degraded | Restored |

---

## 28. Cloud Security, Cost Management, Prevention, and Cleanup

### 28.1 Cloud Security Considerations

A CloudFront timeout should not automatically result in relaxed network security or increased application timeouts.

Avoid:

- Opening origin ports to the entire internet unnecessarily.
- Disabling security groups.
- Granting excessive IAM permissions.
- Increasing timeouts without investigating latency.
- Exposing application credentials.
- Using SSH when Systems Manager is sufficient.
- Making configuration changes to production infrastructure during testing.

### Security Controls

| Security Control | Purpose |
|---|---|
| CloudFront HTTPS | Protect viewer communication |
| Origin-facing prefix list | Restrict origin network sources |
| EC2 security group | Control inbound traffic |
| IMDSv2 | Protect instance metadata access |
| IAM instance role | Allow managed SSM access |
| Systems Manager | Remote administration without SSH |
| Least privilege | Limit access to required actions |
| Origin timeout | Bound waiting time for upstream responses |
| Application monitoring | Detect performance regressions |
| CloudTrail | Investigate infrastructure changes |

### 28.2 Production Prevention

#### Application Latency Testing

Measure time to first byte and total response duration.

```bash
curl -sS \
  -o /dev/null \
  -w "First byte: %{time_starttransfer}s\nTotal: %{time_total}s\n" \
  "https://${CF_DOMAIN}/slow"
```

#### Endpoint Smoke Testing

```bash
for path in /health /slow
do
  STATUS=$(curl -sS \
    --max-time 10 \
    -o /dev/null \
    -w '%{http_code}' \
    "https://${CF_DOMAIN}${path}") || exit 1

  if [[ "$STATUS" != "200" ]]; then
    echo "FAILED: $path returned HTTP $STATUS"
    exit 1
  fi

  echo "PASSED: $path returned HTTP $STATUS"
done
```

#### Backend Performance Testing

Inspect:

- P50 response latency.
- P95 response latency.
- P99 response latency.
- Request throughput.
- CPU utilization.
- Memory usage.
- Database latency.
- External API latency.

#### Monitoring Recommendations

CloudWatch alarms can be configured to detect increases in CloudFront 5xx errors.

Additional application and Nginx telemetry can help distinguish origin latency from connectivity failures.

### 28.3 Cost Management

| Resource | Potential Cost |
|---|---|
| CloudFront distribution | Request and data transfer charges |
| EC2 t3.micro | Instance runtime |
| EBS root volume | Storage |
| Public IPv4 | Address usage |
| Systems Manager | Depends on features used |
| CloudWatch | Optional metrics and logs |
| IAM role | No separate role charge |
| VPC | No separate VPC creation charge |
| Internet gateway | No separate gateway creation charge |
| NAT gateway | Not created |
| Application Load Balancer | Not created |

This lab creates temporary billable infrastructure.

Avoid unnecessary repeated requests and remove the resources after testing.

Actual costs depend on account pricing, usage, and applicable allowances.

### 28.4 Cleanup — Verify Resource Identifiers

Restore saved variables if necessary.

```bash
source lab04-resources.env
export AWS_PAGER=""
```

Verify the resources.

```bash
echo "Distribution: $DIST_ID"
echo "CloudFormation Stack: $STACK_NAME"
echo "EC2 Instance: $INSTANCE_ID"
```

Only proceed with the resources created for this lab.

### 28.5 Retrieve Current CloudFront Configuration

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
  --distribution-config file://configs/distribution-disabled.json \
  --if-match "$DIST_ETAG" \
  > evidence/distribution-disabled-response.json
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

### 28.8 Inspect CloudFormation Resources

```bash
aws cloudformation list-stack-resources \
  --stack-name "$STACK_NAME" \
  --output table
```

Confirm the stack belongs to this lab.

### 28.9 Delete CloudFormation Stack

```bash
aws cloudformation delete-stack \
  --stack-name "$STACK_NAME"
```

Wait for deletion.

```bash
aws cloudformation wait stack-delete-complete \
  --stack-name "$STACK_NAME"
```

### 28.10 Investigate Cleanup Failures

If stack deletion fails:

```bash
aws cloudformation describe-stack-events \
  --stack-name "$STACK_NAME" \
  --query 'StackEvents[?ResourceStatus==`DELETE_FAILED`].[LogicalResourceId,ResourceStatusReason]' \
  --output table
```

Do not delete unrelated infrastructure to force cleanup.

### 28.11 Verify EC2 Cleanup

```bash
aws ec2 describe-instances \
  --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].State.Name' \
  --output text
```

The instance may temporarily show `terminated`, or AWS may no longer return the resource.

### 28.12 Final Cleanup Checklist

| Resource | Required Final State |
|---|---|
| CloudFront distribution | Deleted |
| EC2 instance | Terminated |
| EC2 security group | Deleted |
| Public subnet | Deleted |
| Route table | Deleted |
| Internet gateway | Deleted |
| VPC | Deleted |
| IAM instance profile | Deleted |
| IAM role | Deleted |
| Local evidence | Retained privately |
| Generated configuration | Excluded from Git |
| AWS credentials | Excluded from Git |

---

## 29. Interview Preparation

### Question 1 — What causes a CloudFront 504 Gateway Timeout?

CloudFront may return 504 when an origin fails to respond within the configured timeout, when origin connectivity is blocked, or when the origin itself returns HTTP 504.

### Question 2 — What caused the 504 in this lab?

The Python backend took 20 seconds to respond, while CloudFront was configured with a five-second origin response timeout.

### Question 3 — How is a 502 different from a 504?

HTTP 502 generally indicates a problem establishing or using the origin connection or response.

HTTP 504 indicates that a timely response was not received.

### Question 4 — What is CloudFront Origin Response Timeout?

It is the amount of time CloudFront waits for response data from the configured origin.

### Question 5 — What is Origin Connection Timeout?

It controls how long CloudFront waits to establish a connection with the origin.

### Question 6 — Why did the EC2 instance remain healthy?

EC2 status checks examine instance and infrastructure health.

They do not measure whether every application endpoint responds within the required time.

### Question 7 — Why did `/health` return 200 while `/slow` returned 504?

The health endpoint responded immediately.

The slow endpoint exceeded CloudFront's response timeout.

### Question 8 — How do you measure application response time?

Use `curl -w` to measure connection time, time to first byte, and total response time.

### Question 9 — What does `time_starttransfer` mean?

It measures the elapsed time before receiving the first response byte, including connection setup and waiting for the response.

### Question 10 — Why did we configure Nginx's proxy read timeout to 90 seconds?

To allow Nginx to wait longer than the backend's 20-second delay.

This lets the lab demonstrate CloudFront timing out before Nginx.

### Question 11 — Why use AWS Systems Manager instead of SSH?

Systems Manager allows controlled remote administration without opening SSH access or distributing SSH keys.

### Question 12 — Can a security group cause HTTP 504?

Yes. If the security group blocks CloudFront from reaching the origin, CloudFront can return HTTP 504.

### Question 13 — What is the purpose of the CloudFront managed prefix list?

It helps restrict origin network traffic to CloudFront's origin-facing infrastructure.

### Question 14 — Should you immediately increase CloudFront timeouts?

No. First investigate the application, database, networking, CPU, memory, and upstream dependencies.

Increase timeouts only when justified.

### Question 15 — Can CloudFront retry an origin request after a response timeout?

Yes, for eligible methods such as GET and HEAD, subject to the configured origin connection attempts.

### Question 16 — How would you investigate a production CloudFront 504?

I would reproduce the error, inspect the CloudFront distribution, check the origin DNS and network path, test the origin directly, measure application latency, examine reverse proxy logs, and identify which timeout was exceeded.

### Question 17 — How can application developers prevent this incident?

They can optimize slow operations, set realistic application timeouts, use caching where appropriate, reduce unnecessary synchronous work, and perform latency testing before deployment.

### Question 18 — Which CloudWatch metrics are useful?

CloudFront `5xxErrorRate`, `Requests`, `TotalErrorRate`, and optionally `OriginLatency`.

I would also check EC2 CPU utilization and application-level latency metrics.

### Question 19 — Why is increasing the timeout sometimes dangerous?

It can hide underlying performance problems, keep resources occupied longer, and increase the effects of slow backend dependencies.

### Question 20 — How would you explain this incident during a Cloud Engineering interview?

I created a CloudFront distribution with an EC2 origin running Nginx and a Python backend.

The application initially responded successfully with HTTP 200.

I configured a five-second CloudFront origin response timeout and then introduced a 20-second delay into one backend endpoint using AWS Systems Manager.

CloudFront returned HTTP 504 while the health endpoint continued working.

I investigated CloudFront configuration, EC2 health, DNS, security group rules, TCP connectivity, Nginx configuration, and application response latency.

The investigation identified excessive backend latency as the root cause.

I removed the delay, verified HTTP 200 recovery, reviewed CloudWatch metrics, and removed the temporary AWS resources.

The lab demonstrated real-world CDN timeout troubleshooting, application performance investigation, secure remote administration, and incident remediation.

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
└── 04-cloudfront-504-gateway-timeout/
    ├── README.md
    ├── .gitignore
    │
    ├── configs/                         # Local only
    │   ├── origin.yaml
    │   ├── distribution.json
    │   ├── ssm-inject-fault.json
    │   ├── ssm-health-check.json
    │   ├── ssm-nginx-check.json
    │   ├── ssm-read-delay.json
    │   ├── ssm-remediation.json
    │   └── distribution-disabled.json
    │
    ├── evidence/                        # Local only
    │   ├── stack-outputs.json
    │   ├── distribution-created.json
    │   ├── distribution-baseline.json
    │   ├── healthy-headers.txt
    │   ├── healthy-body.txt
    │   ├── slow-healthy-headers.txt
    │   ├── slow-healthy-body.txt
    │   ├── ssm-fault-result.json
    │   ├── 504-headers.txt
    │   ├── 504-body.html
    │   ├── distribution-investigation.json
    │   ├── distribution-config-investigation.json
    │   ├── ec2-status.json
    │   ├── origin-health-check.json
    │   ├── nginx-config-check.json
    │   ├── origin-dns.txt
    │   ├── security-group.json
    │   ├── tcp-check.txt
    │   ├── direct-slow-timing.txt
    │   ├── cloudfront-slow-timing.txt
    │   ├── remediation-result.json
    │   ├── recovered-headers.txt
    │   ├── recovered-body.txt
    │   ├── recovery-endpoints.txt
    │   ├── cloudfront-5xx-metrics.json
    │   ├── cloudfront-requests.json
    │   └── incident-summary.json
    │
    └── lab04-resources.env             # Local only
```

### Troubleshooting Workflow

```mermaid
flowchart TD
    A[Customer Reports HTTP 504] --> B[Reproduce CloudFront Request]
    B --> C[Inspect HTTP Headers]
    C --> D[Verify CloudFront Origin Settings]
    D --> E[Check EC2 and Nginx Health]
    E --> F[Verify DNS and TCP Connectivity]
    F --> G[Measure Direct Origin Latency]
    G --> H{Response Exceeds Timeout?}
    H -->|Yes| I[Investigate Slow Backend]
    H -->|No| J[Investigate Network and Proxy Layers]
    I --> K[Optimize Backend Response]
    J --> K
    K --> L[Verify HTTP 200]
    L --> M[Check CloudWatch Metrics]
    M --> N[Implement Preventive Controls]
    N --> O[Clean Up AWS Resources]
```

### Skills Demonstrated

| Category | Skills |
|---|---|
| Cloud Engineering | CDN and origin timeout troubleshooting |
| Cloud Security | Origin network access restrictions |
| Amazon CloudFront | Distribution configuration |
| Amazon CloudFront | Origin response timeouts |
| Amazon CloudFront | Origin retry behavior |
| Amazon EC2 | Instance health investigation |
| Amazon VPC | Network troubleshooting |
| AWS IAM | EC2 instance role and least privilege |
| AWS Systems Manager | Remote commands without SSH |
| AWS CloudFormation | Infrastructure provisioning and cleanup |
| Nginx | Reverse proxy troubleshooting |
| Python | Backend latency simulation |
| Linux | curl, dig, nc, jq, systemctl |
| Bash | Variables, automation, evidence collection |
| Monitoring | CloudWatch metric analysis |
| Incident Response | Five Whys and root cause analysis |
| FinOps | Temporary resource cost management |

### Lessons Learned

- CloudFront can return HTTP 504 even when an EC2 instance is running.
- Successful health checks do not prove every application route is healthy.
- Application latency must be compared with CloudFront's timeout configuration.
- Connection timeouts and response timeouts are different.
- CloudFront can retry eligible origin requests.
- DNS and TCP checks help isolate network failures.
- Direct origin testing helps separate CloudFront behavior from backend behavior.
- Nginx proxy timeouts can differ from CloudFront origin timeouts.
- Increasing timeouts should not replace backend performance optimization.
- AWS Systems Manager enables troubleshooting without SSH.
- CloudWatch metrics help identify production error trends.
- Temporary AWS infrastructure should be deleted after testing.

### Incident Resolution Summary

| Field | Resolution Target |
|---|---|
| Incident ID | INC-CF-004 |
| Original Symptom | HTTP 504 Gateway Timeout |
| Affected Endpoint | /slow |
| Root Cause | Excessive backend response latency |
| Backend Delay | 20 seconds |
| CloudFront Timeout | 5 seconds |
| Primary Remediation | Remove backend delay |
| Expected HTTP Response | 200 OK |
| Security | Origin access restrictions maintained |
| Preventive Action | Performance monitoring and smoke testing |
| Cleanup | Delete all lab infrastructure |

### Final Outcome

This lab demonstrates how excessive backend processing time can cause customer-facing CloudFront 504 errors even when EC2, networking, and Nginx remain healthy.

Successful completion requires reproducing the timeout, isolating the slow application endpoint, removing the artificial delay, confirming HTTP 200 recovery, and deleting the temporary infrastructure.

The troubleshooting methodology applies to production websites, APIs, microservices, containerized applications, and reverse proxy architectures using Amazon CloudFront.

---

## Official AWS Documentation

- [Amazon CloudFront Developer Guide](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html)
- [CloudFront HTTP 504 Gateway Timeout](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/http-504-gateway-timeout.html)
- [CloudFront Origin Settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesOrigin.html)
- [CloudFront Custom Origin Request Behavior](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/RequestAndResponseBehaviorCustomOrigin.html)
- [CloudFront Managed Cache Policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html)
- [Monitoring CloudFront with CloudWatch](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)
- [CloudFront Origin-Facing Managed Prefix List](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/LocationsOfEdgeServers.html)
- [AWS Systems Manager Run Command](https://docs.aws.amazon.com/systems-manager/latest/userguide/execute-remote-commands.html)
- [AWS CLI SendCommand](https://docs.aws.amazon.com/cli/latest/reference/ssm/send-command.html)
- [AWS CloudFormation User Guide](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/Welcome.html)
- [Amazon CloudFront Pricing](https://aws.amazon.com/cloudfront/pricing/)
- [Amazon EC2 Pricing](https://aws.amazon.com/ec2/pricing/)

---

**Lab 04 — Amazon CloudFront 504 Gateway Timeout**

**Repository:** `aws-cloudfront-troubleshooting-labs`

**Domain:** Cloud Engineering · Cloud Security Engineering · AWS Troubleshooting