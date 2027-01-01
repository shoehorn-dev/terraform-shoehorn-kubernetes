---
page_title: "Deployment Guide"
subcategory: "Getting Started"
layout: "guides"
description: |-
  Full Shoehorn deployment with the Terraform modules: secrets generation,
  auth provider wiring, bootstrap mechanism, and the day-2 lifecycle. For
  operators self-hosting Shoehorn, deploying it for a customer, or shipping
  it as part of a managed offering.
keywords:
  - shoehorn
  - terraform
  - kubernetes
  - deployment
  - self-hosting
  - okta
  - zitadel
  - bootstrap
audience:
  - platform-engineers
  - cloud-partners
  - self-hosters
prerequisites:
  - kubernetes-cluster
  - kubectl-access
  - oidc-provider
canonical_url: https://github.com/shoehorn-dev/terraform-shoehorn-kubernetes/blob/main/docs/guides/deployment-guide.md
---

# Deployment Guide

This guide covers a full Shoehorn deployment with the Terraform modules: secrets generation, auth provider wiring, the bootstrap mechanism, and the day-2 lifecycle. The audience is anyone running Shoehorn on Kubernetes, whether you're operating it for your own org, deploying it for a customer, or shipping it as part of a managed offering.

## Architecture

```
Your Terraform config
    │
    ├── Your infrastructure (K8s cluster, managed DB, DNS, etc.)
    │
    └── module "shoehorn" {
          source = "shoehorn-dev/kubernetes"
          # Deploys: Shoehorn platform + K8s Agent
          # In a single apply using the bootstrap API key
        }
```

**Prerequisite**: a running Kubernetes cluster with `kubectl` access. The module handles everything else.

## The module

The module deploys Shoehorn onto any existing Kubernetes cluster:

```hcl
module "shoehorn" {
  source  = "shoehorn-dev/kubernetes/shoehorn"
  version = "~> 0.1"

  # Required
  domain            = "portal.example.com"
  credentials       = { ... }    # Secrets (passwords, JWT, encryption keys)

  # Auth (Okta, Zitadel, or Entra ID)
  auth_provider     = "okta"
  auth_config       = { domain = "...", clientId = "...", issuer = "..." }
  admin_email       = "admin@example.com"

  # Bootstrap: single-apply agent deployment
  enable_bootstrap  = true
  deploy_agent      = true
  cluster_id        = "prod-eu"
  cluster_name      = "Production EU"
}
```

### What it creates

| Phase | Resources | Depends on |
|---|---|---|
| 1 | Kubernetes namespace + credentials secret | none |
| 2 | Shoehorn Helm release (all microservices) | Phase 1 |
| 3 | Health check gate | Phase 2 |
| 4 | Bootstrap API key K8s Job | Phase 3 |
| 5 | K8s Agent registration | Phase 4 |
| 6 | K8s Agent Helm release | Phase 5 |

## Bootstrap: single-apply deployment

The bootstrap mechanism solves a chicken-and-egg problem. The Shoehorn provider needs an API key to register the agent, but API keys are created through the Shoehorn API, which isn't running yet.

### How it works

1. **Terraform derives a deterministic API key** from `JWT_SECRET` using `HMAC-SHA256`.
2. **A K8s Job seeds that key** into the database after the platform is healthy.
3. **The Shoehorn provider authenticates** with the same derived key to register the agent.
4. **The key auto-expires** after 1 hour.
5. **After deploy**, the operator creates a permanent API key in the UI for subsequent applies.

### Security safeguards

The bootstrap key is designed for initial deployment only:

| Safeguard | Description |
|---|---|
| HMAC-SHA256 derivation | Not plain SHA256. Prevents length-extension attacks. |
| Minimal scope | `k8s-agents:write` only. Cannot access admin APIs. |
| 1-hour TTL | Auto-expires, cannot be used for persistent access. |
| Environment gate | Refuses to run in production (fail-closed allowlist). |
| Deterministic UUID5 | Idempotent upserts. Safe to re-run. |
| Revocation guard | Cannot un-revoke a manually revoked key. |
| Audit logging | WARN-level log on creation with key prefix, tenant, scopes. |

### Bootstrap key derivation

Both sides (Terraform and Go) independently compute the same key:

```
raw_key = "shp_svc_" + base64url(HMAC-SHA256(key=JWT_SECRET, msg="shoehorn-bootstrap-api-key-v1"))
```

**Terraform** (via Python external data source):
```python
hmac.new(jwt_secret.encode(), b"shoehorn-bootstrap-api-key-v1", hashlib.sha256)
```

**Go** (in the K8s Job via `--bootstrap-api-key` CLI flag):
```go
mac := hmac.New(sha256.New, []byte(jwtSecret))
mac.Write([]byte("shoehorn-bootstrap-api-key-v1"))
```

## Two-phase lifecycle

### Phase 1: initial deploy (bootstrap)

```hcl
provider "shoehorn" {
  host    = "https://portal.example.com"
  api_key = local.bootstrap_api_key  # Derived from JWT_SECRET
}

module "shoehorn" {
  enable_bootstrap = true
  deploy_agent     = true
  # ... full config
}
```

```bash
terraform apply  # Single command deploys everything
```

### Phase 2: ongoing management (permanent key)

After the initial deploy:

1. Log into the Shoehorn UI.
2. Create a permanent API key (Settings → API Keys).
3. Update the Terraform config:

```hcl
provider "shoehorn" {
  host    = "https://portal.example.com"
  api_key = var.shoehorn_api_key  # Permanent key from UI
}
```

Subsequent `terraform apply` calls use the permanent key. Bootstrap is no longer needed.

## Database options

The module supports two PostgreSQL modes.

### Chart-deployed (default)

The Helm chart deploys its own PostgreSQL StatefulSet. No external database needed.

```hcl
module "shoehorn" {
  # database_host not set → chart deploys PostgreSQL
  storage_class = "your-storage-class"
}
```

### External managed database

For production, use a managed PostgreSQL 18 or 19 (RDS, Cloud SQL, UpCloud Managed DB, etc.):

```hcl
module "shoehorn" {
  database_host    = "managed-db.provider.com"
  database_port    = 5432
  database_name    = "shoehorn"
  database_user    = "shoehorn_user"
  database_sslmode = "require"
}
```

**Note**: when using a managed database, the `shoehorn_user` role must be created beforehand with `BYPASSRLS` and `LOGIN` privileges.

## Secrets generation

Shoehorn requires several secrets, each with a specific format. **Do not reuse secrets across keys**, especially `postgres_password` and `db_password`, which protect Row-Level Security separation.

### Terraform (recommended)

```hcl
# Database passwords (separate for migration user vs runtime user. RLS depends on this)
resource "random_password" "postgres_password" {
  length  = 32
  special = false
}

resource "random_password" "db_password" {
  length  = 32
  special = false
}

# JWT signing secret (hex-encoded, 256-bit)
resource "random_password" "jwt_secret" {
  length  = 64
  special = false
}

# Auth encryption key (MUST be base64-encoded 32 bytes for AES-256-GCM)
resource "random_bytes" "auth_encryption_key" {
  length = 32
}

# Session encryption key (MUST be base64-encoded 32 bytes, same shape as auth_encryption_key)
resource "random_bytes" "session_encryption_key" {
  length = 32
}

# Service passwords
resource "random_password" "valkey_password" {
  length  = 32
  special = false
}

resource "random_password" "meilisearch_master_key" {
  length  = 32
  special = false
}
```

Then pass them to the module:

```hcl
module "shoehorn" {
  credentials = {
    # Database (MUST be different. RLS depends on this)
    postgres_password      = random_password.postgres_password.result       # Migration user (BYPASSRLS)
    db_password            = random_password.db_password.result             # Runtime user (NOBYPASSRLS)

    # Signing & encryption
    jwt_secret             = random_password.jwt_secret.result              # JWT token signing
    auth_encryption_key    = random_bytes.auth_encryption_key.base64        # AES-256-GCM (base64)
    session_encryption_key = random_bytes.session_encryption_key.base64     # base64 of 32 bytes

    # Service passwords
    valkey_password        = random_password.valkey_password.result         # Valkey/Redis
    meilisearch_master_key = random_password.meilisearch_master_key.result  # Meilisearch

    # Auth provider (add based on your provider)
    okta_client_secret     = var.okta_client_secret                        # Okta only
    okta_api_token         = var.okta_api_token                            # Okta user/group sync
  }
}
```

### Manual (kubectl)

Equivalent using `openssl`:

```bash
kubectl create secret generic shoehorn-credentials -n shoehorn \
  --from-literal=postgres_password="$(openssl rand -base64 24)" \
  --from-literal=db_password="$(openssl rand -base64 24)" \
  --from-literal=jwt_secret="$(openssl rand -hex 32)" \
  --from-literal=auth_encryption_key="$(openssl rand -base64 32)" \
  --from-literal=session_encryption_key="$(openssl rand -base64 32)" \
  --from-literal=valkey_password="$(openssl rand -base64 24)" \
  --from-literal=meilisearch_master_key="$(openssl rand -hex 32)" \
  --from-literal=okta_client_secret="YOUR_OKTA_CLIENT_SECRET"
```

### Key format reference

#### Core (always required)

| Secret | Format | Description |
|---|---|---|
| `postgres_password` | Any string | Password for `shoehorn_user` (migration, BYPASSRLS) |
| `db_password` | Any string, **different from above** | Password for `app_user` (runtime, NOBYPASSRLS enforces RLS) |
| `jwt_secret` | Hex string, min 32 chars | HMAC signing key for JWT tokens |
| `auth_encryption_key` | **Base64-encoded 32 bytes** | AES-256-GCM encryption for auth credentials |
| `session_encryption_key` | Any string, min 32 chars | Session cookie encryption |
| `valkey_password` | Any string | Valkey/Redis authentication |
| `meilisearch_master_key` | Hex string | Meilisearch API master key |

#### Auth provider (one set required)

**Okta:**

| Credential key | Source | Used for |
|---|---|---|
| `okta_client_secret` | Okta app → General → Client Credentials | OAuth2 OIDC client secret |
| `okta_api_token` | Okta → Security → API → Tokens | User/group sync (orgdata) |

Drop the keys into the `credentials` map. The module wires
`auth.okta.clientSecretRef.key` and `auth.okta.apiTokenSecretRef.key`
automatically. Enable orgdata with:

```hcl
helm_set = {
  "auth.orgdata.enabled"          = "true"
  "auth.orgdata.providers[0]"     = "okta"
  "auth.orgdata.primaryProvider"  = "okta"
}
```

**Zitadel:**

| Credential key | Source | Used for |
|---|---|---|
| `zitadel_service_user_pat` | Zitadel → Service Users → Personal Access Token | Service-to-service auth |

Same pattern: drop the key in `credentials`. The module wires
`auth.zitadel.serviceUserPatSecretRef.key` automatically. Enable orgdata with:

```hcl
helm_set = {
  "auth.orgdata.enabled"          = "true"
  "auth.orgdata.providers[0]"     = "zitadel"
  "auth.orgdata.primaryProvider"  = "zitadel"
}
```

#### GitHub integration (optional, for repo crawling + workflow engine)

GitHub requires two separate GitHub Apps: one for **Crawler** (repo discovery) and one for **Forge** (workflow execution). Each app has an App ID, Installation ID, and a private key (PEM file).

| Secret | Source | Description |
|---|---|---|
| `github_app_id` | GitHub → Settings → Developer Settings → GitHub Apps | Crawler app ID |
| `github_app_installation_id` | GitHub → Settings → Installations | Crawler installation ID |
| `github_forge_app_id` | Separate GitHub App for Forge | Forge app ID |
| `github_forge_installation_id` | Forge app installation | Forge installation ID |

**Private keys** are file-based (PEM), not stored in the credentials map. Mount them via `extraVolumes`:

```hcl
helm_values = [yamlencode({
  extraVolumes = [
    {
      name = "github-private-key"
      secret = {
        secretName = "github-app-credentials"
        items = [{ key = "github_app_private_key", path = "private-key" }]
      }
    },
    {
      name = "github-forge-private-key"
      secret = {
        secretName = "github-forge-credentials"
        optional = true
        items = [{ key = "github_forge_private_key", path = "private-key" }]
      }
    }
  ]
  extraVolumeMounts = [
    { name = "github-private-key",       mountPath = "/var/secrets/github" },
    { name = "github-forge-private-key", mountPath = "/var/secrets/github-forge" }
  ]
})]
```

Create the K8s secrets separately:
```bash
kubectl create secret generic github-app-credentials -n shoehorn \
  --from-file=github_app_private_key=crawler-app.pem

kubectl create secret generic github-forge-credentials -n shoehorn \
  --from-file=github_forge_private_key=forge-app.pem
```

#### Optional services

| Secret | When needed | Description |
|---|---|---|
| `smtp_password` | Email notifications | SMTP server password |
| `upcloud_token` | UpCloud cloud resource discovery | UpCloud API token |

Drop the keys above into the `credentials` map; the module wires the matching `*SecretRef` paths in the chart automatically.

### Important notes

-> **`auth_encryption_key` and `session_encryption_key` must be base64 of 32 raw bytes.** Using `random_password { length = 32 }` will fail with _"encryption key must be 32 bytes (256 bits), got 24 bytes"_ because 32 ASCII chars decode to 24 bytes. Use `random_bytes { length = 32 }` and pass `.base64`.

-> **`postgres_password` and `db_password` must be different.** Same password defeats Row-Level Security: a compromised runtime app could authenticate as the migration user and bypass all tenant isolation.

-> **GitHub private keys are PEM files, not strings.** Mount them as volumes via `extraVolumes` (see the GitHub Integration section above).

-> **Numeric-string IDs need `helm_values`, not `helm_set`.** GitHub App IDs and installation IDs are numeric strings. The Helm provider's `--set` syntax coerces numeric values to integers and the chart schema rejects them as `expected: string, given: integer`. Pass these via `helm_values` (raw YAML) where types are preserved:

```hcl
helm_values = [yamlencode({
  auth = {
    github = {
      appId          = "1234567"
      installationId = "98765432"
    }
  }
})]
```

-> **The `shoehorn` Terraform provider must be configured even when `deploy_agent = false`.** The module declares the `shoehorn_k8s_agent` resource with `count = var.deploy_agent ? 1 : 0`, but Terraform still validates the provider block at init time. Add a stub provider block to your root module:

```hcl
provider "shoehorn" {
  host    = "https://${var.domain}"
  api_key = var.deploy_agent ? var.shoehorn_api_key : "stub-not-used"
}
```

## Auth provider configuration

### Okta

```hcl
module "shoehorn" {
  auth_provider = "okta"
  auth_config = {
    domain              = "dev-12345.okta.com"
    clientId            = "0oa..."
    issuer              = "https://dev-12345.okta.com/oauth2/default"
    authorizationServer = "default"
  }
  credentials = {
    okta_client_secret = var.okta_client_secret
    # ... other secrets
  }
}
```

**Okta App Requirements**:
- Type: Web Application
- Grant type: Authorization Code
- PKCE: Enabled
- Sign-in redirect URI: `https://<domain>/api/v1/auth/callback`
- Sign-out redirect URI: `https://<domain>/logout` (Okta needs an exact match, so the bare domain fails sign-out)

### Zitadel

```hcl
module "shoehorn" {
  auth_provider = "zitadel"
  auth_config = {
    externalUrl = "https://auth.example.com"
    clientId    = "..."
    projectId   = "..."
  }
}
```

## Example: UpCloud Managed Kubernetes

A complete deployment that provisions an UpCloud-managed Kubernetes cluster and lands Shoehorn on top of it. The same shape works for any managed Kubernetes (EKS, GKE, AKS): swap the `upcloud_kubernetes_*` resources for your provider's equivalents.

```hcl
# 1. Provision the cluster
resource "upcloud_kubernetes_cluster" "main" { ... }
resource "upcloud_kubernetes_node_group" "workers" { ... }

# 2. Configure providers using cluster outputs
provider "kubernetes" {
  host                   = data.upcloud_kubernetes_cluster.creds.host
  client_certificate     = base64decode(data.upcloud_kubernetes_cluster.creds.client_certificate)
  client_key             = base64decode(data.upcloud_kubernetes_cluster.creds.client_key)
  cluster_ca_certificate = base64decode(data.upcloud_kubernetes_cluster.creds.cluster_ca_certificate)
}

provider "helm" {
  kubernetes = {
    host                   = data.upcloud_kubernetes_cluster.creds.host
    client_certificate     = base64decode(data.upcloud_kubernetes_cluster.creds.client_certificate)
    client_key             = base64decode(data.upcloud_kubernetes_cluster.creds.client_key)
    cluster_ca_certificate = base64decode(data.upcloud_kubernetes_cluster.creds.cluster_ca_certificate)
  }
}

# 3. Deploy Shoehorn
module "shoehorn" {
  source = "shoehorn-dev/kubernetes"

  domain            = "portal.example.com"
  organization_name = "Example Corp"
  organization_slug = "example-corp"
  storage_class     = "upcloud-block-storage-maxiops"

  auth_provider = "okta"
  auth_config   = { ... }
  admin_email   = "admin@example.com"
  credentials   = { ... }

  enable_bootstrap = true
  deploy_agent     = true
  cluster_id       = "prod-fi-hel1"
  cluster_name     = "Production (Finland)"

  depends_on = [upcloud_kubernetes_node_group.workers]
}
```

If you're shipping Shoehorn as part of a managed offering, this is the shape to copy: provision infrastructure, then drop the module on top in the same root config.

## Removing an install

`terraform destroy` removes the Helm releases, the Secret and the namespace. Two things to know before you run it:

- **Terraform checks the site again while it plans the destroy.** If the site is down, or its DNS record is already gone, the check runs out of retries and the destroy stops. Run it with `-var health_check_enabled=false`. With `deploy_agent = true`, Terraform also asks Shoehorn about the agent, so first run `terraform state rm 'module.shoehorn.shoehorn_k8s_agent.cluster[0]'`, with your own module name.
- **Your storage class decides what happens to the data volumes.** With a reclaim policy of `Retain` (the default on some managed Kubernetes services), deleting the namespace leaves the PostgreSQL, Meilisearch, Valkey and Redpanda volumes behind as `Released`, and your cloud provider keeps billing for them. List them with `kubectl get pv` and delete the ones you no longer need, or set their reclaim policy to `Delete` before the destroy.

## Module reference

### Required variables

| Variable | Type | Description |
|---|---|---|
| `domain` | string | Public domain for Shoehorn |
| `credentials` | map(string) | Secret keys (see Credentials section) |

### Optional variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `auth_provider` | string | `"zitadel"` | Auth: `zitadel` or `okta` |
| `auth_config` | map(string) | `{}` | Provider-specific auth config |
| `admin_email` | string | `""` | Initial tenant admin email |
| `database_host` | string | `""` | External DB host (empty = chart PostgreSQL) |
| `enable_bootstrap` | bool | `false` | Seed a bootstrap API key so the agent registers in the same apply. Only has an effect with `deploy_agent = true` |
| `deploy_agent` | bool | `false` | Deploy K8s discovery agent |
| `ingress_type` | string | `"ingressRoute"` | `ingressRoute` (Traefik), `ingress`, or `httpRoute` |
| `ingress_class` | string | `""` | Ingress class, with `ingress_type = "ingress"` |
| `ingress_annotations` | map(string) | `{}` | Ingress annotations, with `ingress_type = "ingress"`, e.g. `cert-manager.io/cluster-issuer` |
| `ingress_tls_secret_name` | string | `""` | TLS Secret for `domain`, with `ingress_type = "ingress"` |
| `health_check_enabled` | bool | `true` | Wait for the API's `/api/v1/version` after the install. Set `false` to destroy an install whose site is unreachable |
| `replica_count` | number | `2` | Replicas per service |
| `api_replica_count` | number | `null` | Replicas for the API only. `null` follows `replica_count`. Before Shoehorn 0.8.0, set it to 1 if you use addons |
| `addons_enabled` | bool | `null` | Whether addon code runs. `false` runs Shoehorn without addons. The `addons_` variables need Shoehorn 0.8.0 |
| `addons_private_hosts` | list(string) | `null` | Hosts on your private network that addons may call, e.g. `["gitlab.corp.example"]` |
| `addons_https_proxy` | string | `null` | Proxy for addons' HTTP calls, e.g. `http://proxy.example.com:3128`. Put a URL with a password in `credentials` as `addons_https_proxy` instead. The proxy has to refuse private and cloud metadata addresses |
| `addons_max_memory_mb` | number | `null` | Most memory one addon run may use, 32 to 512 MB. Addon runs share 45% of the API pod's memory limit, so raise that limit when you raise this |
| `addons_max_route_seconds` | number | `null` | Longest an addon route call, webhook call or read may take, 1 to 30 seconds |
| `addons_max_http_per_minute` | number | `null` | Most HTTP requests one addon may make a minute, 1 to 3000 |
| `image_tag` | string | `null` | Pin image version |
| `chart_path` | string | `""` | Local chart path (for development) |
| `agent_helm_values` | list(string) | `[]` | YAML strings appended to agent chart values after module-generated values, e.g. `[file("values-large-cluster.yaml")]` |
| `agent_helm_set` | map(string) | `{}` | Individual agent chart value overrides at highest priority, e.g. `{ "agent.kubernetes.scopeMode" = "namespaces" }` |

### Outputs

| Output | Description |
|---|---|
| `url` | Shoehorn portal URL |
| `namespace` | Kubernetes namespace |
| `release_name` | Helm release name |
| `agent_deployed` | Whether agent was deployed |
| `agent_status` | Agent registration status |
