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

`loadtest` -> `route53` -> `envs/secondary` -> `envs/primary` (with the same `-var` values used
to apply). `scripts/teardown.ps1` does this and then lists anything still tagged with the project
in either region. The tag listing lags behind deletes for a while, so check a reported item
directly before assuming it is still there.

## Cost notes

- No NAT gateways: tasks use public IPs, inbound locked to the ALB security group.
- Fargate 1 vCPU / 2 GB per task (0.25 vCPU fell over below 100 req/s), `cache.t4g.micro`,
  DynamoDB on-demand. Keep `desired_count` low except during load tests.
- Route 53 fast health checks (10 s) cost a little more than standard; worth it for failover timing.

## Load test

`infra/loadtest` creates a temporary k6 machine (c7i.2xlarge) in the primary VPC, reachable only
through SSM. Seed flags with `loadtest/seed.sh`, run steps with
`WARMUP="1000 45s" loadtest/remote-run.sh <instance-id> http://<alb> "4000 8000 10000" 60s`,
then `terraform -chdir=infra/loadtest destroy`. Scale the primary first, e.g.
`-var desired_count=8` (default task size is 1 vCPU / 2 GB).
