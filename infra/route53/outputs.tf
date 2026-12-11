output "endpoint" {
  value = "http://${local.fqdn}"
}

output "health_check_ids" {
  value = { for k, v in aws_route53_health_check.region : k => v.id }
}
