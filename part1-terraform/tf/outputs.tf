# outputs.tf — values downstream stacks and operators need
# (fixes: original only exposed private IPs)

output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "data_subnet_ids" {
  value = aws_subnet.data[*].id
}

output "alb_dns_name" {
  description = "Point DNS (Route 53) at this"
  value       = aws_lb.main.dns_name
}

output "alb_zone_id" {
  description = "For Route 53 alias records"
  value       = aws_lb.main.zone_id
}

output "rds_endpoint" {
  value = aws_db_instance.mysql.endpoint
}

output "rds_master_secret_arn" {
  description = "Secrets Manager ARN holding the RDS master password"
  value       = aws_db_instance.mysql.master_user_secret[0].secret_arn
  sensitive   = true
}

output "uploads_bucket" {
  value = aws_s3_bucket.uploads.id
}
