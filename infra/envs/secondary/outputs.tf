output "alb_dns_name" {
  value = module.service.alb_dns_name
}

output "alb_zone_id" {
  value = module.service.alb_zone_id
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "cluster_name" {
  value = module.service.cluster_name
}

output "service_name" {
  value = module.service.service_name
}
