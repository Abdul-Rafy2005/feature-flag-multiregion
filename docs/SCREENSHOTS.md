# Screenshots for the README and the post

Two kinds:

- **Generated** from saved test output with `scripts/screenshot.ps1`. Already in `docs/screenshots/`.
- **AWS console**, taken by hand while the stacks are up. Save them into `docs/screenshots/`
  with the file names below. Crop out the account ID (top-right menu) before posting.

## Generated (done)

| File | Shows |
|---|---|
| `00-primary-baseline.png` | us-east-1: write `201`, retry replayed `200`, database then cache read |
| `01-architecture.png` | Architecture diagram (from `docs/diagrams/architecture.mmd`) |
| `03-replication.png` | 10 writes in us-east-1 read back in us-west-2 + CloudWatch replication latency |
| `04-single-writer.png` | us-west-2 rejects a write with `409`, still serves the replicated flag |
| `05-stale-cache.png` | us-west-2 serves the old value for ~30 s, then the new one |

## AWS console (take while both regions are running)

Region picker is top-right in the console. **N. Virginia** = us-east-1, **Oregon** = us-west-2.

| # | File name | Where | What must be visible |
|---|---|---|---|
| 1 | `c1-dynamodb-global-table.png` | N. Virginia > DynamoDB > Tables > `feature-flags` > **Global tables** tab | Both replicas, us-east-1 and us-west-2, status **Active** |
| 2 | `c2-ecs-use1.png` | N. Virginia > ECS > Clusters > `ff-use1` > **Services** tab | Service `ff-use1`, **1/1 tasks running** |
| 3 | `c3-ecs-usw2.png` | Oregon > ECS > Clusters > `ff-usw2` > **Services** tab | Service `ff-usw2`, **1/1 tasks running** |
| 4 | `c4-target-health.png` | N. Virginia > EC2 > Target groups > `ff-use1` > **Targets** tab | Target **healthy**, health check path `/actuator/health` |
| 5 | `c5-replication-latency.png` | N. Virginia > CloudWatch > Metrics > All metrics > DynamoDB > ReceivingRegion, TableName > `ReplicationLatency` (us-west-2) | Graph, last 1 hour, statistic **Average** and **Maximum** |
| 6 | `c6-elasticache.png` | N. Virginia > ElastiCache > Redis OSS caches | `ff-use1-redis`, **Available**, `cache.t4g.micro` |

## Still to come

| Stage | Generated | Console |
|---|---|---|
| Route 53 failover | loop output: errors, then answers from us-west-2; `nslookup` before/after | Route 53 > Health checks (primary **Unhealthy**, secondary Healthy) |
| Load test | k6 summary (req/s, p95) | CloudWatch: ALB `RequestCount` and `TargetResponseTime` |
| Cost | | Billing > Cost Explorer, grouped by **Service**, filtered to the test day |
