# feature-flag-multiregion

A small feature-flag service ("is feature X on for user Y?") running in two AWS regions.
The product is deliberately simple. The point of the project is the reliability work around it:
reads served from both regions, writes to one primary region, and forced region failures
with measured recovery time, data loss and cache staleness.

> Status: **in progress**. Numbers below are filled in only from real test runs.

## Architecture

```
                      Route 53 (failover record + health check)
                      /                                        \
          primary: us-east-1                          secondary: us-west-2
          ALB -> ECS Fargate (Spring Boot)            ALB -> ECS Fargate (Spring Boot)
                |            |                              |            |
        ElastiCache Redis  DynamoDB  <== global table ==>  DynamoDB  ElastiCache Redis
```

- **Reads** (`GET /flags/{key}/evaluate`): served in both regions, Redis first, DynamoDB on miss.
- **Writes** (`POST /flags/{key}`): accepted only in the primary region, idempotent by request key.
- **Failover**: Route 53 health check on the primary ALB; on failure, DNS points to the secondary.

Full design, trade-offs and rejected options: [ARCHITECTURE.md](ARCHITECTURE.md).

## Stack

Java 21 + Spring Boot, ECS Fargate, Application Load Balancer, DynamoDB Global Tables,
ElastiCache Redis, Route 53 failover routing, CloudWatch, Terraform, k6.

## Repository layout

| Path | What it holds |
|---|---|
| `app/` | Spring Boot service and Dockerfile |
| `infra/modules/` | Reusable Terraform modules: network, ecs-service, dynamodb, redis |
| `infra/envs/primary`, `infra/envs/secondary` | One Terraform root per region |
| `infra/route53/` | Health check and failover DNS record |
| `loadtest/` | k6 scripts |
| `chaos/` | Failure-injection and measurement scripts |
| `docs/screenshots/` | Evidence from test runs |

## Results

| Test | Target | Measured |
|---|---|---|
| Read throughput | 10,000 evaluations/sec | _TBD_ |
| Read latency (p95) | stated after first run | _TBD_ |
| Failover time (RTO) | under 60 s | **58 s** from kill to first answer from us-west-2; clients saw **~31 s of errors** + a 3 s flap ([evidence](docs/evidence/07-failover.txt)) |
| Failback | clean | **146 s** to serve from us-east-1 again (mostly task start-up); **2 failed requests** as DNS moved back ([evidence](docs/evidence/08-failback.txt)) |
| Replication lag / RPO | under 2 s | **54 ms min, ~0.5 s avg, 1.2 s max** (CloudWatch `ReplicationLatency`, 19 writes) |
| Lost writes in controlled failover | 0 | **0 of 20** acknowledged writes lost; writes during the outage are **rejected (409)**, not lost |
| Stale-read window after a write | documented | **~30 s** in the other region, = Redis TTL ([evidence](docs/evidence/05-stale-cache.txt)) |
| Writes to the read-only region | rejected | **409**, reads still served from the local replica |
| Cost per 1M evaluations | from real bill + calculator | _TBD_ |

Raw output for every row is in [docs/evidence/](docs/evidence/); images in [docs/screenshots/](docs/screenshots/).

## Failure tests

1. **Kill the primary region**: measure time until the failover record serves the secondary.
2. **Stop writes in primary**: measure replication lag and what (if anything) was lost.
3. **Stale cache after failover**: measure how long the secondary serves old flag values.
4. **Traffic flood on one region**: per-region rate limits keep the other region healthy.
5. **Split-brain attempt**: writes to the secondary are rejected; admin writes are idempotent.
6. **DNS TTL too high**: failover time with a high TTL versus a low one.

## Running it

### Locally (no AWS account)

```bash
docker compose up --build          # APP_PORT=8088 docker compose up --build if 8080 is taken
curl localhost:8080/region
curl -X POST localhost:8080/flags/new-checkout \
  -H 'Content-Type: application/json' -H 'Idempotency-Key: req-0001' \
  -d '{"enabled":true,"rolloutPercent":30,"allowList":["alice"]}'
curl 'localhost:8080/flags/new-checkout/evaluate?user=alice'
```

### API

| Method | Path | Notes |
|---|---|---|
| `GET` | `/flags/{key}/evaluate?user=` | Hot path, every region. Returns value, reason, version, `CACHE`/`DATABASE`, region. |
| `GET` | `/flags/{key}` | Flag definition, uncached. |
| `POST` | `/flags/{key}` | Create/replace. Writer region only (else `409`). Needs `Idempotency-Key`; a retry returns `Idempotent-Replayed: true`. |
| `GET` | `/region` | Region, writer region, whether writes are accepted. |
| `GET` | `/actuator/health` | Used by the ALB and Route 53. Down only if this region's DynamoDB is unreachable. |

Every response carries `X-Served-By-Region`.

### In AWS

See [infra/README.md](infra/README.md) for the apply order.

Prerequisites: Terraform, AWS CLI (configured with your own profile), Docker, Java 21, k6.

## Cost

Everything is created for short test windows and destroyed after with `terraform destroy`.
A budget alert is set before any deploy. Measured spend: _TBD_.

## What broke and what I changed

- **Redis outage made every read ~0.4 s slower.** Each request waited for the Redis connect
  timeout before falling back to DynamoDB. Planned fix: a circuit breaker that skips Redis
  for a few seconds after a failure.
- **Route 53 answers flapped once during failover.** About 3 s after switching to us-west-2,
  one answer pointed back at the dead region while health-checker votes settled.
- **Failback moved DNS slightly early.** Route 53 marked us-east-1 healthy about 8 s before
  it reliably answered, so 2 requests failed. Options: a higher healthy threshold on the
  primary, or keep the secondary serving until the primary passes several checks.
- **Stopped tasks kept serving for ~20 s** (graceful shutdown + 10 s target deregistration).
  Good for planned deploys; it also delays detection in a real failure.
- **Test tooling bugs, found in the evidence:** a hard-coded `t=0.0s` label and a log line
  that reused the previous response region after a failed request. Both fixed in the
  scripts and noted in the evidence files rather than edited out.
