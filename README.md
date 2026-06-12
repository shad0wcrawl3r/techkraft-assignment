# Take Home Assignment: TechKraft

## Structure

```
.
├── README.md
├── part1-terraform/
│   ├── analysis.md
│   └── tf/
│       ├── main.tf
│       ├── outputs.tf
│       ├── provider.tf
│       ├── variables.tf
│       └── versions.tf
├── part2-linux/
│   ├── Dockerfile
│   └── troubleshooting.md
├── part3-python/
│   ├── config.json
│   └── ec2_monitor.py
├── part4-bash/
│   └── analyze_nginx_logs.sh
├── part5-network/
│   └── architecture.md
├── part6-cicd/
│   ├── improvements.md
│   └── improvements.yaml
└── k8s/
    ├── deployment.yaml
    ├── hpa.yaml
    └── service.yaml
```

## Solution Summary
### Part 1: Terraform 
The Terraform infrastructure was transformed from a basic, insecure setup into a production-ready AWS architecture. Key improvements included moving application servers to private subnets behind an Application Load Balancer, implementing Auto Scaling and Multi-AZ RDS for high availability, encrypting storage and databases, securing S3 and Terraform state, replacing SSH access with IAM-based management, enforcing IMDSv2, and storing credentials in AWS Secrets Manager. Operationally, the design now supports dynamic AMI selection, standardized tagging, configurable deployment settings, and improved outputs. While substantially more secure, scalable, and maintainable, additional enhancements such as HTTPS/TLS certificates, WAF protection, monitoring and alerting, refined scaling policies, and stronger backup controls would further improve production readiness.
  
### Part 2: Troubleshooting
### A. Linux
Start by verifying network connectivity from the jump host using tools like ping, traceroute, and nc to confirm reachability and SSH port access. If connectivity fails, review Security Groups, NACLs, routing, and SSH port configuration.

Once network connectivity is confirmed, verify that the SSH service is running using systemctl, review SSH logs with journalctl, and confirm it is listening on the expected port.

If SSH is running but connections still fail, investigate host-level issues such as firewall rules, incorrect listen addresses, custom SSH ports, disk space exhaustion, or connection tracking limits.

For general system health, check CPU, memory, and disk utilization using tools like top, free, and df. Finally, review recent system logs with dmesg, journalctl, and syslog files to identify errors or service failures.

### B.
> NOTE: Assuming that the project contains a requirements.txt file

**Summary:**

This is a multi-stage Docker build for a Python application.

* **Stage 1 (Builder):** Creates a Python virtual environment and installs application dependencies plus Gunicorn. Build tools (`gcc`, `build-essential`) are only installed in this stage to keep the final image small.
* **Stage 2 (Production):** Uses a clean Python slim image, copies the pre-built virtual environment from the builder stage, and installs only `curl` for health checks.
* Runs the application as a **non-root user** for improved security.
* Configures a **Docker health check** that periodically calls `/health` on port 5000.
* Starts the application using **Gunicorn** with 3 worker processes, listening on `0.0.0.0:5000`.

This approach reduces image size, improves security, and follows containerization best practices.

### Part 3
The Python program monitors EC2 instance CPU utilization across one or more AWS regions and generates a JSON report containing instance statistics and threshold-based alerts.

At startup, it loads configuration values from `config.json`. If the file is missing, sensible defaults are used, including a CPU alert threshold and a list of AWS regions. Invalid JSON configuration files cause the program to terminate with an error.

For each target region, the program:

* Connects to the EC2 and CloudWatch services using Boto3.
* Retrieves all currently running EC2 instances.
* Collects CPU utilization metrics from CloudWatch for the previous hour.
* Calculates average, minimum, and maximum CPU utilization for each instance.
* Identifies instances whose average CPU usage exceeds the configured alert threshold.

The generated report contains:

* Region information.
* Report generation timestamp.
* Configured CPU threshold.
* Details of all running instances, including:

  * Instance ID
  * Name tag
  * Instance type
  * CPU utilization statistics
* A list of alerting instances that exceed the threshold.

The program supports command-line overrides for:

* AWS region
* CPU alert threshold
* Output file location
* Configuration file path

Results from all scanned regions are written to a JSON report file. Throughout execution, structured logging provides visibility into scan progress, CloudWatch query failures, high-CPU alerts, and operational errors.

Robust error handling is implemented for common AWS failures, including missing credentials, API errors, network connectivity issues, and CloudWatch metric retrieval failures. The program returns non-zero exit codes when execution cannot be completed successfully, making it suitable for automation, scheduled monitoring jobs, and integration with operational workflows.

### Part 4
The script first validates that exactly one argument is provided, verifies that the specified log file exists, and confirms that it is readable. If any of these checks fail, it exits with an error message.

For valid log entries (defined as lines containing at least nine fields), it calculates:

* Total number of requests.
* Number of unique client IP addresses.
* Number of HTTP 4xx responses (client errors).
* Number of HTTP 5xx responses (server errors).

The report then displays:

1. **Top 10 IP addresses** by request count, helping identify the most active clients.
2. **Top 10 requested endpoints**, based on the request path extracted from each log entry.

The script assumes the log file follows the standard Nginx combined log format and uses common Unix text-processing utilities (`awk`, `sort`, `uniq`, `grep`, `wc`, and `head`) to extract and aggregate statistics. It is designed to fail safely on errors while handling cases where no 4xx or 5xx responses are present in the log.
The script is present in part4/analyze_nginx_logs.sh

### Part 5
  Core components:
  - Public hosted zone (techkraft.com) — internet-facing records on Route 53's global anycast edge
  - Private hosted zone (internal.techkraft) — VPC-internal service discovery (db, cache, etc.), replacing the old Unbound instance's internal role
  - Hybrid Resolver endpoints — inbound + outbound ENIs bridging AWS and on-prem (Proxmox/pfSense), so each can resolve the other's private zones

  Failover:
  - www.techkraft.com uses PRIMARY (Mumbai ALB) → SECONDARY (Singapore ALB) failover routing
  - Health checks: HTTPS /health, 30s interval, threshold 3 — realistic failover time is 1–3 minutes
  - 60s TTL for fast client re-resolution

  Region choice for Nepal:
  - Mumbai (ap-south-1) is primary at ~30ms from Kathmandu
  - Singapore is DR specifically because its network path (undersea cable) is independent of the India-Nepal terrestrial routes — correlated failure mitigation, not just distance

  Cost:
  - Resolver endpoints dominate at ~$365/mo — only deploy if hybrid resolution is actually needed
  - DR cost depends on tier: pilot light (~$15–30/mo, RTO 30–60 min) is recommended for an 11-engineer company over always-on active-active

  Timeline: 2–3 weeks — build in parallel with zero disruption, validate, cut over registrar NS, then decommission the old Unbound EC2.

---------------------

Time Tracking:
Started: 9:30 p.m
Completed: 12:48 a.m.
Breakdown: 
- System Setup: Install tools and confiure creds: 30m
- Terraform: ~1h
- Troubleshooting: ~20m
- Docker: <10m
- Python: ~15m
- Bash: ~10m
- Networking: ~10m
- GithubActions: ~25m
- Kubernetes: ~10m


---------------------

DISCLAIMER:
While the idea presented in this repository is mine, AI was used to make everything legible. 
