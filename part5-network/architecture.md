# Part 5 — Redundant DNS Architecture (Route 53)

## Problem

The current Unbound DNS server runs on a single EC2 instance — one instance,
one AZ, one EBS volume. Any failure stops name resolution for both public
records and internal service discovery. No health checks, no failover.

## Architecture

```
                        ┌──────────────────────────────────────────────┐
                        │                AWS Route 53                   │
                        │     (global anycast edge network)             │
                        │                                               │
  Internet users  ───▶  │  PUBLIC zone: techkraft.com                   │
  (Nepal resolves       │   ├─ www  FAILOVER PRIMARY   → ALB Mumbai     │
   via nearest edge)    │   ├─ www  FAILOVER SECONDARY → ALB Singapore  │
                        │   └─ health check: HTTPS /health, 30s, ×3     │
                        │                                               │
                        │  PRIVATE zone: internal.techkraft             │
                        │   └─ db / cache / svc records (VPC-assoc.)    │
                        └───────────────┬───────────────────────────────┘
                                        │
            ┌───────────────────────────┼────────────────────────────┐
            │  Route 53 Resolver        │                            │
            │   INBOUND endpoint  ◀─────┼── on-prem queries AWS       │
            │   OUTBOUND endpoint ──────┼─▶ AWS queries *.corp.local  │
            │   (2 ENIs across 2 AZs each)                            │
            └───────────────────────────┼────────────────────────────┘
                                        │  (VPN / Direct Connect)
                       ┌────────────────┴─────────────────┐
                       │   On-prem (Proxmox / pfSense)     │
                       │   2× Unbound caching resolvers    │
                       │   forward AWS zones → inbound EP  │
                       └───────────────────────────────────┘
```

## Components

**Public hosted zone (`techkraft.com`)** — internet-facing records served from
Route 53's global anycast edge network, so DNS *resolution* is low-latency
worldwide regardless of where the application runs.

**Private hosted zone (`internal.techkraft`)** — VPC-associated internal
service discovery (db, cache, service records). Queries against private zones
are **free**. This is what actually replaces the internal-resolution role of
the old Unbound instance.

**Hybrid resolution (Route 53 Resolver)** — because TechKraft runs on-prem
infrastructure (Proxmox, pfSense), two Resolver endpoints bridge the
environments: an **inbound** endpoint lets on-prem resolvers answer AWS
private names; an **outbound** endpoint with forwarding rules lets VPC
workloads resolve on-prem zones (`*.corp.local`). Each endpoint requires two
ENIs across two AZs for HA. The existing on-prem Unbound boxes are kept as
local caching resolvers forwarding AWS zones to the inbound endpoint — they
become a cache/fallback layer rather than a SPOF.

## Failover logic and health checks

- `www.techkraft.com` uses **failover routing**: PRIMARY alias record → Mumbai
  ALB; SECONDARY alias record → Singapore (DR) ALB.
- Health check: HTTPS against `/health`, standard 30-second interval, failure
  threshold 3 → unhealthy detection in ~90 seconds. (A 10s "fast" interval is
  available at extra cost if RTO demands it.)
- For alias records targeting ALBs, `Evaluate Target Health = true` is used
  instead of a standalone health check where possible — it is free and the
  AWS-recommended pattern for AWS-native targets.
- Record TTL is set to **60s** so clients re-resolve quickly after failover.
- Two operational behaviors worth noting:
  1. If **both** records are unhealthy, Route 53 returns the primary as a last
     resort — it never returns an empty answer.
  2. Failover is not instant: detection (~90s) + client TTL (≤60s) puts
     realistic failover at **1–3 minutes**. This is acceptable for TechKraft's
     RTO; anything faster requires application-level failover, not DNS.

## Latency considerations (Nepal)

There is **no AWS region or edge location in Nepal**, so region selection is
the latency decision:

- **Mumbai (ap-south-1)** is the primary anchor: ~28–34 ms RTT from Kathmandu
  over terrestrial routes through the Indian border gateways.
- **Singapore (ap-southeast-1)**: ~85 ms via undersea cable — chosen as the DR
  region precisely *because* its network path is independent of the
  India-Nepal terrestrial routes (a correlated-failure consideration, not just
  distance).
- If serving from both regions actively, **latency-based routing** steers each
  user to the lowest-measured-latency endpoint (note: measured latency, not
  geography — geolocation routing exists separately for policy-based routing).
  Within a region, traffic distribution across AZs is the ALB's job, not
  Route 53's.
- Route 53 itself answers queries from the nearest anycast edge, so resolution
  latency for Nepali users is low independent of the application region.

## Cost estimate (monthly, USD)

| Item | Cost | Notes |
|---|---|---|
| 2 hosted zones (public + private) | $1.00 | $0.50 each |
| DNS queries | ~$2–5 | $0.40/million; private-zone queries free — effectively noise at this scale |
| Health checks | ~$0–2 | $0.50/mo AWS-endpoint checks; first 50 free |
| 2× ALB (Mumbai + Singapore) | ~$45–55 | ~$22–25 each + LCU charges |
| Resolver endpoints (in + out) | ~$365 | ~$182.50 each (2 ENIs × $0.125/hr) — the dominant line item; deploy only if hybrid resolution is required |
| Inter-region replication transfer | variable | ~$0.02/GB Mumbai→Singapore; mostly RDS replication |
| DR compute | depends on tier | see below |

**DR cost is a spectrum, not a constant.** A DR site does not have to be
always-on:

- **Backup/restore** — cheapest, RTO in hours
- **Pilot light** — data replicated, minimal compute (~$15–30/mo), RTO ~30–60 min
- **Warm standby** — scaled-down full stack, RTO in minutes
- **Hot / active-active** — full duplicate cost, RTO in seconds

For an 11-engineer company, **pilot light or warm standby in Singapore** is
the right tradeoff: cross-region RDS replication + AMIs/IaC ready to scale up,
without doubling the compute bill for an RTO the business doesn't require.
The DR tier should be chosen against explicit RTO/RPO targets, not defaulted.

## Implementation timeline (~2–3 weeks)

1. **Week 1 — build in parallel (zero disruption):** create both hosted
   zones, import records, configure health checks + failover records, stand
   up Resolver endpoints, point on-prem Unbound forwarding at the inbound
   endpoint.
2. **Week 2 — validate:** test resolution from Nepali ISPs, from inside the
   VPCs, and from on-prem; pre-lower TTLs to 60s.
3. **Week 2–3 — cutover:** switch registrar NS records to Route 53; monitor;
   keep the Unbound EC2 instance running as fallback. Cutover scheduled in a
   low-traffic window in NPT (UTC+5:45) with on-call staffed locally.
4. **Week 3 — decommission:** after a stable observation window, terminate
   the Unbound EC2 instance; on-prem Unbound nodes remain as caching
   resolvers only.
