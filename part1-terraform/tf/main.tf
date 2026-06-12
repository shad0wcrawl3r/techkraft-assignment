# main.tf — core infrastructure

data "aws_availability_zones" "available" {
  state = "available"
} // gets the AZs automatically


data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
} // Use names instead of IDs

data "aws_caller_identity" "current" {}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

# VPC now contains 3 subnets, each for its own purpose
# fixes: all hosts exposed on public internet
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = { Name = "techkraft-${var.environment}" }
}

/// the public subet, connected to the internet. SHould only contain the NAT gateway and the Load Banalcer
resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index) # 10.0.0/24, 10.0.1/24
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false # fixes: auto-assigned public IPs; ALB doesn't need it

  tags = { Name = "public-${local.azs[count.index]}", Tier = "public" }
}

// The provate subnet, hidden behind the NAT gateway
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 10) # 10.0.10/24, 10.0.11/24
  availability_zone = local.azs[count.index]

  tags = { Name = "private-${local.azs[count.index]}", Tier = "private" }
}

// The data subnet, for things like databases
resource "aws_subnet" "data" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 20) # 10.0.20/24, 10.0.21/24
  availability_zone = local.azs[count.index]

  tags = { Name = "data-${local.azs[count.index]}", Tier = "data" }
}

# No internet throughout the VPC if this is missing
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "techkraft-igw" }
}

# NAT per AZ for AZ-failure isolation 
## fixes: no NAT / no egress for private tier
resource "aws_eip" "nat" {
  count  = length(local.azs)
  domain = "vpc"
  tags   = { Name = "nat-${local.azs[count.index]}" }
}

resource "aws_nat_gateway" "main" {
  count         = length(local.azs)
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id
  depends_on    = [aws_internet_gateway.main]

  tags = { Name = "nat-${local.azs[count.index]}" }
}

## Defines how to route traffic to public internet. Everything goes to the internet
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "public-rt" }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

## Defines how to route traffic to private subnets. Everything goes to the NAT
resource "aws_route_table" "private" {
  count  = 2
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[count.index].id
  }

  tags = { Name = "private-rt-${local.azs[count.index]}" }
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}

# Data subnets: no default route, they typically dont ned internet
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "data-rt" }
}

resource "aws_route_table_association" "data" {
  count          = 2
  subnet_id      = aws_subnet.data[count.index].id
  route_table_id = aws_route_table.data.id
}

# Free S3 gateway endpoint — cuts NAT data-processing cost for S3 traffic, and is somewhat faster
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(aws_route_table.private[*].id, [aws_route_table.data.id])

  tags = { Name = "s3-gateway-endpoint" }
}

# Security Groups: fixes: SSH 0.0.0.0/0, RDS sharing web SG
resource "aws_security_group" "alb" {
  name_prefix = "alb-"
  description = "ALB: HTTPS from internet"
  vpc_id      = aws_vpc.main.id
  # All http and http traffic is allowed to the ALB
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP (redirected to HTTPS at the listener)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "web" {
  name_prefix = "web-"
  description = "App tier: traffic from ALB only. No SSH - use SSM Session Manager."
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "App port from ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id] # SG reference, not CIDR
  }

  # NOTE: no port 22 ingress (fixes: SSH open to world)

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "db" {
  name_prefix = "db-"
  description = "Data tier: MySQL from app tier only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from web tier"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  # No egress block: DB initiates nothing

  lifecycle {
    create_before_destroy = true
  }
}

# ----------------------------------------------------------------------------
# IAM for instances — SSM access (replaces SSH) + least privilege
# ----------------------------------------------------------------------------
## Create temp creds instead of static ones
resource "aws_iam_role" "web" {
  name_prefix = "web-instance-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

## Instead of SSH we will use SSM Session Manager to connect to the instance
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "web" {
  name_prefix = "web-"
  role        = aws_iam_role.web.name
}

# launch template + ASG behind ALB
# (fixes: 3 static pets, no self-healing, no LB, no IMDSv2)
resource "aws_launch_template" "web" {
  name_prefix   = "web-"
  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = var.instance_type

  vpc_security_group_ids = [aws_security_group.web.id]

  iam_instance_profile {
    name = aws_iam_instance_profile.web.name
  }

  # IMDSv2 enforced — blocks the SSRF credential-theft
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 20
      volume_type = "gp3"
      encrypted   = true # EBS encryption at rest
    }
  }

  monitoring {
    enabled = true # CloudWatch monitoring
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "web-server" }
  }
}

# THe load balancer
resource "aws_lb" "main" {
  name               = "techkraft-alb"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "web" {
  name     = "web-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/health"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }
}

# HTTP -> HTTPS redirect
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

# Autoscaling
# Makes 2-6 servers, dynamically scales up and down
resource "aws_autoscaling_group" "web" {
  name_prefix         = "web-asg-"
  min_size            = var.asg_min
  max_size            = var.asg_max
  desired_capacity    = var.asg_desired
  vpc_zone_identifier = aws_subnet.private[*].id # app tier in PRIVATE subnets
  target_group_arns   = [aws_lb_target_group.web.arn]

  health_check_type         = "ELB" # replace instances that fail ALB health checks
  health_check_grace_period = 120

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 66
    }
  }

  tag {
    key                 = "Name"
    value               = "web-server"
    propagate_at_launch = true
  }
}

# RDS MySQL — encrypted, Multi-AZ, backed up, password in Secrets Manager
# fixes: plaintext password, no encryption, no backups, no protection, shared SG, default subnet group

resource "aws_kms_key" "rds" {
  description         = "CMK for RDS encryption at rest"
  enable_key_rotation = true
}

resource "aws_db_subnet_group" "data" {
  name_prefix = "techkraft-data-"
  subnet_ids  = aws_subnet.data[*].id
}

resource "aws_db_instance" "mysql" {
  identifier_prefix = "techkraft-db-"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = "db.t3.medium"

  allocated_storage     = 20
  max_allocated_storage = 100 # storage autoscaling headroom
  storage_type          = "gp3"
  storage_encrypted     = true # cannot be enabled later without snapshot-restore
  kms_key_id            = aws_kms_key.rds.arn

  db_name  = "techkraft"
  username = "admin"
  # Password generated + stored + rotated by RDS in Secrets Manager.
  # Never appears in code OR in Terraform state.
  manage_master_user_password = true

  multi_az               = true # ~60-120s automatic AZ failover (doubles instance cost — deliberate tradeoff)
  db_subnet_group_name   = aws_db_subnet_group.data.name
  vpc_security_group_ids = [aws_security_group.db.id] # dedicated SG, not web SG

  backup_retention_period   = 14            # enables PITR (5-min granularity)
  backup_window             = "20:00-21:00" # ~01:45-02:45 NPT, low-traffic
  maintenance_window        = "Sun:21:00-Sun:22:00"
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "techkraft-db-final"

  auto_minor_version_upgrade = true
  apply_immediately          = false

  performance_insights_enabled = true

  lifecycle {
    prevent_destroy = true # deleteion_protection
  }
}

# ----------------------------------------------------------------------------
# S3 uploads bucket — encrypted, versioned, public access blocked
# ----------------------------------------------------------------------------

resource "aws_s3_bucket" "uploads" {
  # Account ID suffix: S3 names are global; avoids cross-env collisions
  bucket = "techkraft-uploads-${var.environment}-${data.aws_caller_identity.current.account_id}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = aws_s3_bucket.uploads.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true # cuts KMS request costs
  }
}

resource "aws_s3_bucket_versioning" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
