output "endpoint" {
  value = "http://${local.fqdn}"
}

output "health_check_ids" {
  value = { for k, v in aws_route53_health_check.region : k => v.id }
}

output "zone_id" {
  value = local.zone_id
}

output "name_servers" {
  value = local.name_servers
}

output "fqdn" {
  value = local.fqdn
}
