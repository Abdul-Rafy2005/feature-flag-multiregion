# Screenshots for the README and the post

Two kinds:

- **Generated** from saved test output with `scripts/screenshot.ps1`. Already in `docs/screenshots/`.
- **AWS console**, taken by hand while the stacks were up, in `docs/screenshots/`.

## Generated (done)

| File | Shows |
|---|---|
| `00-primary-baseline.png` | us-east-1: write `201`, retry replayed `200`, database then cache read |
| `01-architecture.png` | Architecture diagram (from `docs/diagrams/architecture.mmd`) |
| `../diagrams/aws-architecture.png` | AWS architecture diagram, dark, official AWS icons (from `docs/diagrams/aws_architecture.py`) |
| `../diagrams/aws-architecture-light.png` | Same diagram, light (`aws_architecture.py --light`) |
| `03-replication.png` | 10 writes in us-east-1 read back in us-west-2 + CloudWatch replication latency |
| `04-single-writer.png` | us-west-2 rejects a write with `409`, still serves the replicated flag |
| `05-stale-cache.png` | us-west-2 serves the old value for ~30 s, then the new one |
| `07-failover.png` | us-east-1 killed: errors, DNS switches to us-west-2 at 58 s, 0 of 20 writes lost |
| `08-failback.png` | us-east-1 restored: back after 146 s, 2 failed requests during the switch |
| `09-load-before-after.png` | Bar chart: highest clean load per setup, from failing at 100 req/s to 10,000 req/s |
| `10-load-10k.png` | k6 step test on 8 tasks: 10,000 req/s at p95 7.3 ms, 0% errors |
| `11-bottleneck.png` | Diagnosis of the CPU death spiral (logs, Redis and task CPU) |

## AWS console (taken 2026-12-12, both regions running)

The account name and ID in the top-right corner are blacked out in these copies.

| File | Shows |
|---|---|
| `c1-route53-health-checks.png` | Route 53 health checks `ff-primary` and `ff-secondary`, both enabled |
| `c2-route53-health-check-failover-dip.png` | `ff-primary` health check metrics (UTC): the drop to about 55% of checkers reporting healthy during the failover test around 20:47, then the flap and recovery |
| `c3-dynamodb-global-table-replicas.png` | DynamoDB global table `feature-flags`: replicas in us-east-1 and us-west-2, both **Active**, on-demand |
| `c4-cloudwatch-alb-requests-load-test.png` | CloudWatch, `ff-use1` ALB `RequestCount` (Sum, 1 min), 21:30-22:09 UTC: request volume during the load-test runs, falling to zero when they ended |
| `c5-ecs-cluster-us-east-1.png` | ECS cluster `ff-use1` in N. Virginia: 1 service, 1 task running, Container Insights on |
| `c6-ecs-cluster-us-west-2.png` | ECS cluster `ff-usw2` in Oregon: 1 service, 1 task running |
| `c7-route53-failover-records.png` | Hosted zone `flagsdemo-failover.com`: the two `flags` CNAME records, routing **Failover**, Primary to the us-east-1 ALB and Secondary to the us-west-2 ALB, TTL 30, each with its health check |

## Still to come

| Stage | Where |
|---|---|
| Cost | Billing > Cost Explorer, grouped by **Service**, filtered to the test days (data posts up to 24 h later) |
