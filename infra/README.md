# Infrastructure

Terraform, local state, AWS CLI profile `flags`. Each folder under `envs/` is one region.

## Bring-up order

1. **Primary, infra only** (`desired_count = 0`, no tasks yet):
   `terraform -chdir=infra/envs/primary apply`
2. **Push the app image** to the primary ECR repo (output `ecr_repository_url`).
3. **Primary, start tasks**: `apply -var desired_count=1`. Check `http://<alb_dns_name>/actuator/health`.
4. **Add the replica**: `apply -var 'replica_regions=["us-west-2"]' -var desired_count=1` on primary.
5. **Secondary**: apply `envs/secondary`, push the image to its ECR repo, then `apply -var desired_count=1`.
6. **DNS failover**: copy `route53/terraform.tfvars.example` to `terraform.tfvars`, set your domain, apply.

## Tear-down order (reverse)

`route53` -> `envs/secondary` -> `envs/primary` (with the same `-var` values used to apply).
Then check the console for leftovers: ECS, ALB, ElastiCache, DynamoDB in both regions.

## Cost notes

- No NAT gateways: tasks use public IPs, inbound locked to the ALB security group.
- Fargate 0.25 vCPU / 0.5 GB, `cache.t4g.micro`, DynamoDB on-demand.
- Route 53 fast health checks (10 s) cost a little more than standard; worth it for failover timing.
