# feature-flag-multiregion

A feature-flag service ("is feature X on for user Y?") running active-passive across two AWS
regions, built to be broken on purpose. The flag logic is deliberately small. The project is the
reliability work around it: serving reads from both regions, accepting writes in only one,
killing a region and measuring what happens.

**Headline numbers, all from real runs in AWS:**

- **10,000 evaluations/s at 0% errors**, p95 **7.3 ms**, on 8 Fargate tasks of 1 vCPU each
- **58 s** failover from killing us-east-1 to DNS serving us-west-2, with **0 of 20** acknowledged writes lost
- **~0.5 s** average cross-region replication (54 ms min, 1.2 s max)
- From **failing at 100 req/s to 10,000 req/s** by fixing a CPU death spiral in the DynamoDB HTTP client

The stacks were torn down after testing; raw output for every number is in [docs/evidence/](docs/evidence/).

## Architecture

```mermaid
flowchart TB
    client[Client / curl / k6]
    r53[Route 53<br/>failover record + health checks]
    client --> r53

    subgraph P[us-east-1 - primary, the only writer]
        albP[ALB] --> ecsP[ECS Fargate<br/>Spring Boot]
        ecsP --> redisP[(ElastiCache Redis)]
        ecsP --> ddbP[(DynamoDB)]
    end

    subgraph S[us-west-2 - secondary, read-only]
        albS[ALB] --> ecsS[ECS Fargate<br/>Spring Boot]
        ecsS --> redisS[(ElastiCache Redis)]
        ecsS --> ddbS[(DynamoDB replica)]
    end

    r53 -- healthy --> albP
    r53 -. on failure .-> albS
    ddbP <== global table replication ==> ddbS
```

- **Reads** (`GET /flags/{key}/evaluate`) are served in both regions: Redis first, DynamoDB on a miss.
  Redis is a fail-open cache, so a Redis outage slows reads but does not fail them.
- **Writes** (`POST /flags/{key}`) are accepted only in us-east-1. The other region returns `409`,
  so a split brain cannot create two versions of a flag. Writes are idempotent: a retry with the
  same `Idempotency-Key` replays the first result instead of writing twice.
- **Failover**: Route 53 health checks call `/actuator/health` on each ALB every 10 s. When the
  primary fails, the failover CNAME (TTL 30 s) points to us-west-2.

Design choices, trade-offs and rejected options: [ARCHITECTURE.md](ARCHITECTURE.md).

**Stack:** Java 21, Spring Boot 4, AWS SDK v2, ECS Fargate, Application Load Balancer,
DynamoDB Global Tables, ElastiCache Redis, Route 53 failover routing, CloudWatch, Terraform, k6.

## Results

| Test | Target | Measured |
|---|---|---|
| Read throughput | 10,000 evaluations/s | **10,000/s at 0% errors** on 8 x 1 vCPU tasks; 12,000/s at 0.06% errors ([evidence](docs/evidence/14-load-8tasks.txt)) |
| Read latency | stated after first run | **p95 7.3 ms** at 10,000/s (p50 1.7 ms, p99 129 ms), load generated inside us-east-1 |
| Failover time (RTO) | under 60 s | **58 s** from kill to the first answer from us-west-2; clients saw **~31 s of errors** plus a 3 s flap ([evidence](docs/evidence/07-failover.txt)) |
| Failback | clean | **146 s** until us-east-1 served again, mostly task start-up; **2 failed requests** as DNS moved back ([evidence](docs/evidence/08-failback.txt)) |
| Replication lag (RPO) | under 2 s | **54 ms min, ~0.5 s avg, 1.2 s max** (CloudWatch `ReplicationLatency`, 19 writes) ([evidence](docs/evidence/03-replication.txt)) |
| Lost writes in a region kill | 0 | **0 of 20** acknowledged writes lost; writes during the outage are **rejected with 409**, not silently lost |
| Stale reads in the other region | documented | **~30 s**, equal to the Redis TTL ([evidence](docs/evidence/05-stale-cache.txt)) |
| Writes to the read-only region | rejected | **409**, while reads keep working from the local replica ([evidence](docs/evidence/04-single-writer.txt)) |
| Cost per 1M evaluations | from the real bill | _pending: Cost Explorer data posts up to 24 h after teardown_ |

### Failover: killing us-east-1

![Failover test output](docs/screenshots/07-failover.png)

Route 53's view of the same window: the share of health checkers reporting us-east-1 healthy
drops while it is down and returns to 100% once it is restored.

![Route 53 health check dip during failover](docs/screenshots/c2-route53-health-check-failover-dip.png)

### Load: from 100 req/s to 10,000 req/s

![Highest clean load per setup](docs/screenshots/09-load-before-after.png)

![k6 step test on 8 tasks](docs/screenshots/10-load-10k.png)

### More evidence

| | |
|---|---|
| [Replication across regions](docs/screenshots/03-replication.png) | [Single writer: us-west-2 rejects writes](docs/screenshots/04-single-writer.png) |
| [Stale cache window](docs/screenshots/05-stale-cache.png) | [Failback to us-east-1](docs/screenshots/08-failback.png) |
| [Bottleneck diagnosis](docs/screenshots/11-bottleneck.png) | [DynamoDB global table, both replicas Active](docs/screenshots/c3-dynamodb-global-table-replicas.png) |
| [Route 53 failover records](docs/screenshots/c7-route53-failover-records.png) | [ALB request count during the load test](docs/screenshots/c4-cloudwatch-alb-requests-load-test.png) |
| [ECS in us-east-1](docs/screenshots/c5-ecs-cluster-us-east-1.png) | [ECS in us-west-2](docs/screenshots/c6-ecs-cluster-us-west-2.png) |

What each image shows: [docs/SCREENSHOTS.md](docs/SCREENSHOTS.md).

## What broke and what I changed

- **0.25 vCPU tasks fell over below 100 req/s.** The JVM pinned the CPU, health checks timed
  out, and ECS replaced the task mid-test, turning overload into an outage. The same starvation
  made start-up take ~3 minutes. The default is now 1 vCPU / 2 GB.
- **CPU death spiral from the DynamoDB HTTP client.** `UrlConnectionHttpClient` barely reuses
  connections, so most DynamoDB calls paid for a new TLS handshake. CPU-starved tasks answered
  Redis late, every Redis timeout fell back to DynamoDB, and that added more CPU load: 4 tasks
  failed at 500 req/s while Redis sat at 2% CPU. Switching to the pooled Apache client took the
  same 4 tasks to 6,000 req/s at p95 9.2 ms ([diagnosis](docs/evidence/11-bottleneck.txt)).
- **Cold tasks fail their first seconds of traffic.** The Redis connection opens lazily on the
  first request and the JIT is cold, so new tasks timed out on Redis for ~4 s. 4 freshly
  scaled-out tasks failed 5% of a 1,000 req/s warm-up. The load tests use a warm-up step;
  the real fix is below.
- **A Redis outage made every read ~0.4 s slower.** Each request waited for the Redis connect
  timeout before falling back to DynamoDB.
- **Route 53 answers flapped once during failover.** About 3 s after switching to us-west-2, one
  answer pointed back at the dead region while health-checker votes settled.
- **Failback moved DNS slightly early.** Route 53 marked us-east-1 healthy about 8 s before it
  reliably answered, so 2 requests failed.
- **Stopped tasks kept serving for ~20 s** (graceful shutdown plus 10 s target deregistration).
  Good for planned deploys; it also delays detection in a real failure.
- **Bugs in my own test scripts**, found by reading the evidence: a hard-coded `t=0.0s` label
  and a log line that reused the previous response's region after a failed request. Both are
  fixed in the scripts and noted in the evidence files rather than edited out.

## Limits of these tests

- **The domain is not registered.** `flagsdemo-failover.com` is a Route 53 hosted zone only, so
  the tests asked its AWS name servers directly instead of going through public resolvers.
  Real clients would also wait out resolver caching on top of the 30 s TTL.
- **The failover target was smaller than the primary.** During the failover tests us-west-2 ran
  one 0.25 vCPU task on the first app version. It served correctly at test traffic; it would not
  have absorbed 10,000 req/s.
- **The 10,000 req/s run was in-region.** k6 ran on an EC2 instance inside us-east-1, so the
  latency numbers exclude internet round trips.
- **Single-node Redis per region**, and Terraform state is local.

### Not done yet

- Open and ping Redis at start-up, before the task reports healthy (fixes the cold-start errors).
- Circuit breaker that skips Redis for a few seconds after a failure (fixes the +0.4 s per read).
- Per-region rate limits, so a traffic flood on one region cannot take it down.
- Failover time with a high DNS TTL compared with the 30 s used here.
- Require several passing checks before failing back to the primary.

## Running it

### Locally, no AWS account

```bash
docker compose up --build          # APP_PORT=8088 docker compose up --build if 8080 is taken
curl localhost:8080/region
curl -X POST localhost:8080/flags/new-checkout \
  -H 'Content-Type: application/json' -H 'Idempotency-Key: req-0001' \
  -d '{"enabled":true,"rolloutPercent":30,"allowList":["alice"]}'
curl 'localhost:8080/flags/new-checkout/evaluate?user=alice'
```

Compose runs the app with Redis and DynamoDB Local. Unit tests: `cd app && mvn test`.

### API

| Method | Path | Notes |
|---|---|---|
| `GET` | `/flags/{key}/evaluate?user=` | Hot path, every region. Returns value, reason, version, `CACHE` or `DATABASE`, region. |
| `GET` | `/flags/{key}` | Flag definition, uncached. |
| `POST` | `/flags/{key}` | Create or replace. Writer region only (else `409`). Needs `Idempotency-Key`; a retry returns `Idempotent-Replayed: true`, reusing a key for a different body returns `422`. |
| `GET` | `/region` | This region, the writer region, and whether writes are accepted. |
| `GET` | `/actuator/health` | Used by the ALB and Route 53. Down only if this region's DynamoDB is unreachable. |

Every response carries `X-Served-By-Region`.

### In AWS

Prerequisites: Terraform, AWS CLI with your own profile, Docker, Java 21. Set a billing budget
alert first.

1. Bring up the regions in order: [infra/README.md](infra/README.md).
2. Failure tests: `chaos/replication-check.sh`, `chaos/stale-cache-check.sh`,
   `chaos/failover-test.sh`, `chaos/failback-test.sh`.
3. Load test: `infra/loadtest` creates a temporary k6 machine reached through SSM;
   `loadtest/remote-run.sh` runs the steps ([details](infra/README.md#load-test)).
4. Tear everything down: `./scripts/teardown.ps1` destroys the stacks in reverse order and
   lists anything left over in either region.

## Cost

Everything ran for short test windows behind a budget alert, and was destroyed on 2026-12-12.
No NAT gateways (tasks use public IPs, with inbound traffic allowed only from the ALB), on-demand
DynamoDB, `cache.t4g.micro` Redis. Total measured spend: _pending Cost Explorer_.

## Repository layout

| Path | What it holds |
|---|---|
| `app/` | Spring Boot service and Dockerfile |
| `infra/modules/` | Terraform modules: network, ecs-service, dynamodb, redis |
| `infra/envs/primary`, `infra/envs/secondary` | One Terraform root per region |
| `infra/route53/` | Hosted zone, health checks and failover records |
| `infra/loadtest/` | Temporary k6 load generator |
| `chaos/` | Failure-injection and measurement scripts |
| `loadtest/` | k6 script, seeding and remote runner |
| `scripts/` | Screenshot rendering and teardown |
| `docs/evidence/` | Raw output of every test run |
| `docs/screenshots/` | Rendered evidence and AWS console screenshots |
