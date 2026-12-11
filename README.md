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
| Failover time (RTO) | under 60 s | _TBD_ |
| Replication lag / RPO | under 2 s | **54 ms min, ~0.5 s avg, 1.2 s max** (CloudWatch `ReplicationLatency`, 19 writes) |
| Lost writes in controlled failover | 0 | _TBD_ |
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

_Filled in after testing._
