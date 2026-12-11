# Architecture

## Goal

Serve flag evaluations from two regions, keep one region as the only writer, and prove with
measurements what happens when the primary region fails.

## Diagram

```mermaid
flowchart TB
    client[Client SDK / curl / k6]
    r53[Route 53<br/>failover record + health check]
    client --> r53

    subgraph P[us-east-1 - primary]
        albP[ALB] --> ecsP[ECS Fargate<br/>Spring Boot]
        ecsP --> redisP[(ElastiCache Redis)]
        ecsP --> ddbP[(DynamoDB)]
    end

    subgraph S[us-west-2 - secondary]
        albS[ALB] --> ecsS[ECS Fargate<br/>Spring Boot]
        ecsS --> redisS[(ElastiCache Redis)]
        ecsS --> ddbS[(DynamoDB replica)]
    end

    r53 -- healthy --> albP
    r53 -. on failure .-> albS
    ddbP <== global table replication ==> ddbS
```

## Request paths

**Read: `GET /flags/{key}/evaluate?user=...`**
1. Look up the flag in the regional Redis.
2. On a miss, read DynamoDB in the same region and cache the result with a short TTL.
3. Evaluate rules (on/off, percentage rollout by user hash, allow list) in memory.

**Write: `POST /flags/{key}` with an `Idempotency-Key` header**
1. Reject with `409` unless this instance runs in the configured writer region.
2. Conditional write to DynamoDB keyed by the idempotency key, so retries never apply twice.
3. Invalidate the flag in the local Redis. The other region's cache expires by TTL (the
   stale-read window this project measures).

## Service choices

| Need | Choice | Why |
|---|---|---|
| Entry point | Route 53 failover -> regional ALB | Health checks and failover work directly on ALBs; one simple path. |
| Compute | ECS Fargate | No servers to manage; the same task definition runs in both regions. |
| Data | DynamoDB Global Tables, on-demand | Managed cross-region replication; pay per request for bursty tests. |
| Cache | ElastiCache Redis, one small node per region | Keeps hot reads off DynamoDB and gives a real staleness problem to measure. |
| Images | ECR with cross-region replication | Secondary region must be able to pull the image when primary is gone. |
| Infra | Terraform modules reused per region | Both regions come from the same code, so they cannot drift. |
| Load | k6 on a short-lived EC2 instance | A laptop cannot generate 10k req/s; an in-region runner can. |

## Cost guardrails

- Fargate tasks run in public subnets with public IPs: **no NAT gateways**.
- Smallest sizes: 0.25 vCPU / 0.5 GB tasks, `cache.t4g.micro` Redis, on-demand DynamoDB.
- Budget alert set before the first `terraform apply`.
- Everything is destroyed after each test window.

## Rejected options

- **API Gateway in front of the ALB**: adds latency and per-request cost with no benefit here.
- **API Gateway + Lambda read path**: valid, but two compute models doubles the work to fail over.
- **Active-active writes**: DynamoDB allows it, but last-writer-wins conflicts on flag rules
  are hard to reason about. One writer region keeps the consistency story simple.
- **Aurora Global Database**: stronger SQL features, much higher minimum cost for a test project.

## Open questions

- Domain for the failover record (needed for a real DNS failover test).
- Redis TTL: shorter TTL means less staleness but more DynamoDB reads. Decide from measurements.
