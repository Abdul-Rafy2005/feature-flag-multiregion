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
| `07-failover.png` | us-east-1 killed: errors, DNS switches to us-west-2 at 58 s, 0 of 20 writes lost |
| `08-failback.png` | us-east-1 restored: back after 146 s, 2 failed requests during the switch |
| `09-load-before-after.png` | Bar chart: highest clean load per setup, from failing at 100 req/s to 10,000 req/s |
| `10-load-10k.png` | k6 step test on 8 tasks: 10,000 req/s at p95 7.3 ms, 0% errors |
| `11-bottleneck.png` | Diagnosis of the CPU death spiral (logs, Redis and task CPU) |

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
| 7 | `c7-route53-health-checks.png` | Route 53 > Health checks | `ff-primary` and `ff-secondary`, both **Healthy**; open one > **Monitoring** tab to show the dip during the failover test (20:47 UTC) |
| 8 | `c8-route53-records.png` | Route 53 > Hosted zones > `flagsdemo-failover.com` | The two `flags` CNAME records: routing **Failover**, PRIMARY / SECONDARY, each with a health check |

## Still to come

| Stage | Generated | Console |
|---|---|---|
| Load test (done 21:41-21:48 UTC) | `10-load-10k.png` | N. Virginia > CloudWatch > Metrics > ApplicationELB > `ff-use1`: `RequestCount` (Sum, 1 min) and `TargetResponseTime` (p95), 21:30-21:50 UTC |
| Cost | | Billing > Cost Explorer, grouped by **Service**, filtered to the test day |
