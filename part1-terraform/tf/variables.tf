# variables.tf — input variables

variable "region" {
  description = "AWS region. Mumbai chosen for Nepal proximity (~30ms from KTM vs ~200ms to us-east-1)."
  type        = string
  default     = "ap-south-1"
}

variable "environment" {
  description = "Environment name (dev/staging/prod)"
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "instance_type" {
  description = "EC2 instance type for the web tier"
  type        = string
  default     = "t3.medium"
}

variable "asg_min" {
  description = "ASG minimum instance count"
  type        = number
  default     = 2
}

variable "asg_max" {
  description = "ASG maximum instance count"
  type        = number
  default     = 6
}

variable "asg_desired" {
  description = "ASG desired instance count"
  type        = number
  default     = 3
}

