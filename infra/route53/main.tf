# Failover routing: clients resolve flags.<zone> to the primary ALB while its health
# check passes, and to the secondary ALB when it fails.
#
# CNAME records (not alias) so the TTL is ours to set: alias records always use the
# target's TTL, which would hide the "TTL too high" failure test.

data "terraform_remote_state" "primary" {
  backend = "local"
  config  = { path = "${path.module}/../envs/primary/terraform.tfstate" }
}

data "terraform_remote_state" "secondary" {
  backend = "local"
  config  = { path = "${path.module}/../envs/secondary/terraform.tfstate" }
}

data "aws_route53_zone" "this" {
  name         = var.zone_name
  private_zone = false
}

locals {
  fqdn = "${var.record_name}.${var.zone_name}"
  albs = {
    primary   = data.terraform_remote_state.primary.outputs.alb_dns_name
    secondary = data.terraform_remote_state.secondary.outputs.alb_dns_name
  }
}

resource "aws_route53_health_check" "region" {
  for_each          = local.albs
  type              = "HTTP"
  fqdn              = each.value
  port              = 80
  resource_path     = var.health_check_path
  request_interval  = 10 # fast checks: detection in ~20-30 s instead of ~90 s
  failure_threshold = 2
  tags              = { Name = "ff-${each.key}" }
}

resource "aws_route53_record" "failover" {
  for_each        = local.albs
  zone_id         = data.aws_route53_zone.this.zone_id
  name            = local.fqdn
  type            = "CNAME"
  ttl             = var.ttl
  records         = [each.value]
  set_identifier  = each.key
  health_check_id = aws_route53_health_check.region[each.key].id

  failover_routing_policy {
    type = upper(each.key) # PRIMARY or SECONDARY
  }
}
