# Part 6 — CI/CD Pipeline Review

## Problems with the Original Pipeline

**1. No approval gate before production**
The pipeline deploys directly to production on every push to `main` with zero human review. A broken commit goes live immediately. Production deployments must require explicit sign-off from at least one reviewer.

**2. No rollback mechanism**
The `rsync` approach overwrites files in place with no record of what was there before. If a deploy breaks production there is no automated or manual path to revert — the only option is to push a new fix and hope it works. A proper pipeline deploys immutable artifacts (container images tagged by Git SHA) so rollback is just re-deploying the previous tag.

**3. No security or dependency scanning**
The pipeline runs `pytest` and nothing else. There is no SAST, no dependency vulnerability check (e.g. `pip audit`, Trivy), and no container image scanning. A vulnerable dependency or a secret accidentally committed would pass straight through to production.

**4. No environment promotion**
There is a single `deploy` job — no staging, no smoke test, no validation before production traffic is affected. Any environment-specific regression (config, migrations, integration) is discovered by real users.

**5. Floating action version (`checkout@v3`)**
Pinning to a tag rather than a full commit SHA means the action's behaviour can change silently under you (a tag can be force-pushed). This is a supply-chain risk. All external actions should be pinned to a full 40-character SHA.

**6. No linting or type checking**
Only `pytest` runs. Missing `ruff`/`flake8`, `mypy`, or `bandit` means style regressions and type errors reach reviewers (and production) undetected.

---

## Proposed Improvements

The improved pipeline (see `improvements.yaml`) makes the following changes:

| Concern | Solution |
|---|---|
| Approval gate | GitHub **environment protection rules** on the `prod` environment require a designated reviewer to approve before the job runs |
| Rollback | Deploy **immutable Docker images** tagged by `github.sha` to ECS; rollback = re-deploy previous SHA via `aws ecs update-service` |
| Security scanning | Trivy filesystem scan after tests; Trivy image scan of the pushed ECR image before staging deploy; both gate promotion |
| Testing strategy | `pytest` → static analysis → staging smoke test → manual approval → prod smoke test |
| Environment promotion | `test` → `static-analysis` → `deploy-staging` → (approval) → `deploy-prod`; prod `needs: deploy-staging` |
| Pinned actions | Every `uses:` line is pinned to a full commit SHA with the version in a comment |
| Concurrency | `concurrency` groups prevent overlapping deploys per environment |
| OIDC auth | `configure-aws-credentials` uses OIDC (`role-to-assume`) — no static AWS keys stored as secrets |
| Smoke tests | `curl` health checks run against each environment after deploy; failure fails the job and prevents promotion |
