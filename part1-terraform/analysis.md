# TechKraft Infrastructure — Terraform Analysis

## Security Issues (original `old.tf.save`)
SSH is open to everyone on the internet.
Website traffic is not encrypted because HTTPS is not enabled.
EC2 instances have public IP addresses and are directly accessible from the internet.
IMDSv2 is not enforced, which can allow AWS credentials to be stolen through application vulnerabilities.
No IAM role is attached to instances, increasing the risk of using hardcoded credentials.
The S3 bucket lacks protections against accidental public access.
Data stored in the S3 bucket is not encrypted.
EC2 storage volumes and snapshots are not encrypted.
The AMI may be outdated and missing important security updates.
Terraform state is stored locally without encryption, exposing sensitive information.

---

## Architectural Problems (original `old.tf.save`)

All EC2 instances are deployed in public subnets with no private network segmentation.
There is no load balancer to distribute traffic or perform health checks.
The infrastructure cannot automatically scale or replace failed instances.
No database service is configured for persistent application data.
The AWS region and availability zones are hardcoded, reducing portability.
Terraform state is stored locally with no remote backend, locking, or team collaboration support.
Resources lack standardized tags for ownership, environment, and cost tracking.
No internet gateway or route table is configured to provide internet connectivity.
The configuration exports only private IP addresses and lacks useful operational outputs.

---

## Summary of Changes Made (original → fixed)

Redesigned the network into separate public, private, and database tiers.
Removed public IPs from EC2 instances; only the load balancer is internet-facing.
Eliminated SSH access and replaced it with AWS Systems Manager Session Manager.
Replaced the hardcoded AMI with a dynamically managed Amazon Linux 2023 AMI.
Replaced fixed EC2 instances with an Auto Scaling Group and Launch Template.
Added an Application Load Balancer with automatic HTTP-to-HTTPS redirection.
Enforced IMDSv2 for improved instance metadata security.
Added an IAM role and instance profile for secure AWS access.
Enabled encryption for all EBS volumes using gp3 storage.
Added a Multi-AZ MySQL RDS database with backups and encryption.
Managed database credentials securely through AWS Secrets Manager.
Secured the S3 bucket with public access blocking, encryption, versioning, and lifecycle policies.
Moved Terraform state to an encrypted remote backend with state locking.
Made the deployment region configurable instead of hardcoded.
Replaced hardcoded Availability Zones with dynamic discovery.
Implemented standardized resource tagging for governance and cost tracking.
Added operational outputs such as VPC IDs, subnet IDs, load balancer details, database endpoint, secret ARN, and bucket name.

---

## What Remains for Full Production-Readiness
Add an HTTPS listener and SSL/TLS certificate to enable secure encrypted traffic.
Attach a Web Application Firewall (WAF) to protect the application from common web attacks.
Enable VPC Flow Logs for network monitoring and forensic analysis.
Create CloudWatch alarms and notifications for key infrastructure metrics and failures.
Configure Auto Scaling policies so capacity adjusts automatically based on demand.
Create a separate bootstrap process for provisioning the Terraform state backend.
Grant the application IAM role permission to retrieve database credentials from Secrets Manager.
Add application bootstrapping (user data, cloud-init, SSM, or baked AMIs) to automate server setup.
Implement a proper multi-environment strategy for development, staging, and production deployments.
Add stronger S3 deletion protection such as Object Lock or MFA Delete.
