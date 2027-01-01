# =============================================================================
# Core
# =============================================================================

variable "domain" {
  description = "Public domain for Shoehorn (e.g., portal.acme.com)"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Shoehorn"
  type        = string
  default     = "shoehorn"
}

variable "release_name" {
  description = "Helm release name"
  type        = string
  default     = "shoehorn"
}

variable "organization_name" {
  description = "Organization display name shown in UI"
  type        = string
  default     = ""
}

variable "organization_slug" {
  description = "URL-safe organization identifier"
  type        = string
  default     = ""
}

# =============================================================================
# Helm Chart
# =============================================================================

variable "chart_repository" {
  description = "Helm chart repository URL (empty string when using chart_path for local charts)"
  type        = string
  default     = "oci://ghcr.io/shoehorn-dev/helm-charts"
}

variable "chart_path" {
  description = "Local path to the shoehorn Helm chart directory (overrides chart_repository when set)"
  type        = string
  default     = ""
}

variable "agent_chart_path" {
  description = "Local path to the shoehorn-k8s-agent Helm chart directory (overrides chart_repository when set)"
  type        = string
  default     = ""
}

variable "chart_version" {
  description = "Shoehorn Helm chart version (null = latest)"
  type        = string
  default     = null
}

variable "helm_timeout" {
  description = "Timeout in seconds for Helm operations"
  type        = number
  default     = 600
}

variable "image_tag" {
  description = "Docker image tag for Shoehorn services (null = chart default)"
  type        = string
  default     = null
}

# =============================================================================
# Database (external managed PostgreSQL)
# =============================================================================

variable "database_host" {
  description = "PostgreSQL host for external managed DB. Empty = use chart's built-in PostgreSQL."
  type        = string
  default     = ""
}

variable "database_port" {
  description = "PostgreSQL port"
  type        = number
  default     = 5432
}

variable "database_name" {
  description = "PostgreSQL database name"
  type        = string
  default     = "shoehorn"
}

variable "database_user" {
  description = "PostgreSQL admin/migration user"
  type        = string
  default     = "shoehorn_user"
}

# =============================================================================
# Authentication
# =============================================================================

variable "auth_provider" {
  description = "Authentication provider: zitadel, okta, entra-id, or keycloak"
  type        = string
  default     = "zitadel"

  validation {
    condition     = contains(["zitadel", "okta", "entra-id", "keycloak"], var.auth_provider)
    error_message = "auth_provider must be one of: zitadel, okta, entra-id, keycloak"
  }
}

variable "auth_config" {
  description = "Auth provider configuration (passed as Helm set values under auth.<provider>.*)"
  type        = map(string)
  default     = {}
}

variable "auth_audience" {
  description = "Expected JWT audience (helm auth.audience). Optional for Zitadel/Okta/Entra ID, which auto-derive a default; REQUIRED for Keycloak, which does not default a token's audience to the client_id."
  type        = string
  default     = ""
}

variable "admin_email" {
  description = "Email of the initial tenant admin user"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# MCP OAuth resource server (helm auth.mcp.*, mcp.resourceUrl). The chart
# default is auto; personal access tokens keep working in every mode.
# -----------------------------------------------------------------------------

variable "mcp_oauth_enabled" {
  description = "MCP company login (helm auth.mcp.enabled). Null keeps the chart default, auto: on when the audience and public MCP URL can be worked out, otherwise personal access tokens only with a warning. true makes a missing audience or URL a startup error; false allows personal access tokens only."
  type        = bool
  default     = null
}

variable "mcp_oauth_audience" {
  description = "Expected audience for MCP bearer tokens (helm auth.mcp.audience). Empty auto-derives a per-provider default: zitadel -> ZITADEL_PROJECT_ID, entra-id -> both api://<client-id> and the bare client id, okta's default authorization server -> api://default, keycloak -> the public MCP URL (add an Audience mapper in Keycloak that puts it in the token). Set explicitly for a dedicated Okta custom authorization server."
  type        = string
  default     = ""
}

variable "mcp_oauth_client_id" {
  description = "OAuth application registered in your IdP for MCP clients to authenticate as (helm auth.mcp.clientId). Required before the MCP setup page can offer company login: no IdP Shoehorn supports allows a client to register itself, so while this is empty the page keeps offering personal access tokens only."
  type        = string
  default     = ""
}

variable "mcp_oauth_callback_port" {
  description = "Loopback port an MCP client listens on for the sign-in redirect (helm auth.mcp.callbackPort). Must match the redirect URI registered in your IdP exactly, port included."
  type        = number
  default     = 8080
}

variable "mcp_resource_url" {
  description = "Canonical MCP endpoint URL advertised in the RFC 9728 Protected Resource Metadata document (helm mcp.resourceUrl). Empty derives \"https://<domain>/mcp\" — set only when this install's public MCP endpoint differs from that (e.g. behind a path-rewriting proxy)."
  type        = string
  default     = ""
}

# =============================================================================
# Credentials (the keys here become the K8s secret referenced by secret.defaultName).
# The module auto-wires per-credential *SecretRef paths from key names below.
# =============================================================================

variable "credentials" {
  description = <<-EOT
    Map of secret keys for the shoehorn-credentials K8s secret. Keys present
    here are wired into the chart's per-credential *SecretRef blocks
    automatically (e.g. okta_client_secret -> auth.okta.clientSecretRef.key).

    Required keys:
      postgres_password, db_password, jwt_secret, auth_encryption_key,
      session_encryption_key

    Optional keys (provide when the corresponding feature is in use):
      valkey_password, meilisearch_master_key,
      okta_client_secret, okta_api_token,
      entra_client_secret, zitadel_service_user_pat,
      keycloak_client_secret, keycloak_admin_client_secret,
      github_app_private_key, github_forge_private_key,
      smtp_password, upcloud_token, addons_https_proxy

    Note: session_encryption_key and auth_encryption_key must be base64 of 32
    raw bytes (use `random_bytes { length = 32 }.base64`, not random_password).
  EOT
  type        = map(string)
  sensitive   = true

  validation {
    condition = alltrue([
      contains(keys(var.credentials), "postgres_password"),
      contains(keys(var.credentials), "db_password"),
      contains(keys(var.credentials), "jwt_secret"),
      contains(keys(var.credentials), "auth_encryption_key"),
      contains(keys(var.credentials), "session_encryption_key"),
    ])
    error_message = "credentials must contain: postgres_password, db_password, jwt_secret, auth_encryption_key, session_encryption_key"
  }
}

variable "image_pull_secrets" {
  description = "List of image pull secret objects for private registries"
  type        = list(map(string))
  default     = []
}

# =============================================================================
# Infrastructure
# =============================================================================

variable "storage_class" {
  description = "Kubernetes storage class name"
  type        = string
  default     = ""
}

variable "ingress_type" {
  description = "Ingress type: ingressRoute (Traefik), ingress (standard), or httpRoute (Envoy Gateway)"
  type        = string
  default     = "ingressRoute"

  validation {
    condition     = contains(["ingressRoute", "ingress", "httpRoute"], var.ingress_type)
    error_message = "ingress_type must be one of: ingressRoute, ingress, httpRoute"
  }
}

variable "ingress_class" {
  description = "Ingress class name (only used when ingress_type = ingress)"
  type        = string
  default     = ""
}

variable "ingress_annotations" {
  description = "Annotations for the Ingress (only used when ingress_type = ingress), for example cert-manager.io/cluster-issuer."
  type        = map(string)
  default     = {}
}

variable "ingress_tls_secret_name" {
  description = "Name of the TLS Secret for var.domain (only used when ingress_type = ingress). Empty leaves TLS to your ingress controller's default."
  type        = string
  default     = ""
}

variable "replica_count" {
  description = "Replica count for application services"
  type        = number
  default     = 2
}

variable "api_replica_count" {
  description = "Replica count for the API only. Null follows replica_count. Before Shoehorn 0.8.0, set it to 1 if you use addons."
  type        = number
  default     = null
}

# =============================================================================
# Addons (need Shoehorn 0.8.0). Null leaves the setting to the chart.
# =============================================================================

variable "addons_enabled" {
  description = "Whether addon code runs. Set it to false to run Shoehorn without addons; installed ones keep their data."
  type        = bool
  default     = null
}

variable "addons_private_hosts" {
  description = "Hosts on your private network that addons may call, such as a self-hosted GitLab or Jira. Host names, or *.example.com for every subdomain."
  type        = list(string)
  default     = null
}

variable "addons_https_proxy" {
  description = "Proxy for addons' HTTP calls, such as http://proxy.example.com:3128, for a cluster that reaches the internet only through one. Calls to addons_private_hosts don't use it. Put a URL with a password in credentials as addons_https_proxy instead. The proxy has to refuse private and cloud metadata addresses."
  type        = string
  default     = null
  sensitive   = true # a refused value would print its password

  validation {
    condition     = var.addons_https_proxy == null ? true : can(regex("^(https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?/?)?$", var.addons_https_proxy))
    error_message = "addons_https_proxy must be an http or https URL with a host and an optional port. Put a URL with a password in credentials as addons_https_proxy"
  }
}

variable "addons_max_memory_mb" {
  description = "Most memory one addon run may use, in MB (32 to 512). Addon runs share 45% of the API pod's memory limit, so raise that limit when you raise this."
  type        = number
  default     = null

  validation {
    condition     = var.addons_max_memory_mb == null ? true : var.addons_max_memory_mb >= 32 && var.addons_max_memory_mb <= 512
    error_message = "addons_max_memory_mb must be from 32 to 512"
  }
}

variable "addons_max_route_seconds" {
  description = "Longest an addon route call, webhook call or read may take, in seconds (1 to 30)"
  type        = number
  default     = null

  validation {
    condition     = var.addons_max_route_seconds == null ? true : var.addons_max_route_seconds >= 1 && var.addons_max_route_seconds <= 30
    error_message = "addons_max_route_seconds must be from 1 to 30"
  }
}

variable "addons_max_http_per_minute" {
  description = "Most HTTP requests one addon may make a minute (1 to 3000)"
  type        = number
  default     = null

  validation {
    condition     = var.addons_max_http_per_minute == null ? true : var.addons_max_http_per_minute >= 1 && var.addons_max_http_per_minute <= 3000
    error_message = "addons_max_http_per_minute must be from 1 to 3000"
  }
}

# =============================================================================
# Bootstrap API Key (for single-apply agent deployment)
# =============================================================================

variable "enable_bootstrap" {
  description = "Seed a bootstrap API key with a Kubernetes Job so the agent can register in the same apply. Only has an effect with deploy_agent = true. The key is derived from JWT_SECRET, so there is no key value to pass."
  type        = bool
  default     = false
}

variable "bootstrap_image" {
  description = "Container image for the bootstrap API key Job. Empty means derive from image_tag as shoehorned/shoehorn-api:<image_tag>."
  type        = string
  default     = ""
}

variable "bootstrap_wait_db_image" {
  description = "Image for the bootstrap Job's wait-for-db init container. Needs pg_isready."
  type        = string
  default     = "shoehorned/shoehorn-postgres:v18.3-pgaudit-1.0"
}

variable "bootstrap_environment" {
  description = "ENVIRONMENT value for the bootstrap Job (must be a non-production environment)"
  type        = string
  default     = "staging"
}

variable "database_sslmode" {
  description = "PostgreSQL sslmode for external database connections (require, verify-full, etc.)"
  type        = string
  default     = "require"
}

# =============================================================================
# K8s Agent (Phase 2 - requires shoehorn_api_key to be configured on provider)
# =============================================================================

variable "deploy_agent" {
  description = "Deploy the Shoehorn K8s discovery agent"
  type        = bool
  default     = false
}

variable "cluster_id" {
  description = "Unique identifier for this Kubernetes cluster"
  type        = string
  default     = ""
}

variable "cluster_name" {
  description = "Human-readable cluster name"
  type        = string
  default     = ""
}

variable "agent_chart_version" {
  description = "K8s agent Helm chart version (null = latest)"
  type        = string
  default     = null
}

variable "agent_image_tag" {
  description = "Docker image tag for the K8s agent (null = chart default). Independent from the platform image_tag."
  type        = string
  default     = null
}

variable "agent_gitops_tool" {
  description = "GitOps tool to monitor: argocd, fluxcd, or empty string"
  type        = string
  default     = ""
}

variable "argocd_namespace" {
  description = "Kubernetes namespace where ArgoCD is installed (when agent_gitops_tool = argocd)"
  type        = string
  default     = "argocd"
}

variable "argocd_server_url" {
  description = "Public ArgoCD server URL. Optional. Only adds an \"open in Argo CD\" link in the Shoehorn UI."
  type        = string
  default     = ""
}

variable "argocd_token" {
  description = "Deprecated and ignored. Shoehorn no longer runs Argo CD Sync or Refresh, so the agent needs no token. Kept so existing configurations still apply; it will be removed in a later major version."
  type        = string
  default     = ""
  sensitive   = true
}

variable "agent_helm_enabled" {
  description = "Detect Helm releases in the cluster and report each release with the resources it manages. null follows the installed agent chart (off up to agent chart 0.7.1, on after). Needs list on Secrets, which returns Secret values to the agent, cluster-wide in the default scope; the agent sends only release summaries. Set false, together with agent_connected_enabled, to drop the Secrets permission."
  type        = bool
  default     = null
}

variable "agent_helm_namespace" {
  description = "Namespace the agent scans for Helm releases, or empty to scan all namespaces (used when agent_helm_enabled = true)."
  type        = string
  default     = ""
}

variable "agent_helm_interval" {
  description = "How often the agent rescans for Helm releases, between 30s and 1h (used when agent_helm_enabled = true)."
  type        = string
  default     = "5m"
}

variable "agent_connected_enabled" {
  description = "Collect connected resources (ServiceAccounts + RBAC, Services, ConfigMaps, Secrets, PVCs) to power rbac-risk / exposed signals. null follows the installed agent chart (off up to agent chart 0.7.1, on after). Needs list on Secrets, which returns Secret values to the agent, cluster-wide in the default scope; the agent sends only key names. Set false, together with agent_helm_enabled, to drop the Secrets permission."
  type        = bool
  default     = null
}

# =============================================================================
# Helm Value Overrides
# =============================================================================

variable "helm_values" {
  description = "List of raw YAML strings to pass as additional Helm values (applied in order)"
  type        = list(string)
  default     = []
}

variable "helm_set" {
  description = "Map of individual Helm value overrides (key = Helm value path, value = string value)"
  type        = map(string)
  default     = {}
}

variable "helm_set_sensitive" {
  description = "Map of sensitive Helm value overrides"
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "agent_helm_values" {
  description = "List of YAML strings with extra values for the shoehorn-k8s-agent chart, e.g. [file(\"values-large-cluster.yaml\")]. Applied after module-generated values."
  type        = list(string)
  default     = []
}

variable "agent_helm_set" {
  description = "Map of extra Helm value overrides for the shoehorn-k8s-agent chart (highest priority), e.g. { \"agent.kubernetes.scopeMode\" = \"namespaces\" }"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Health Check
# =============================================================================

variable "health_check_protocol" {
  description = "Protocol for health check (https or http)"
  type        = string
  default     = "https"
}

variable "health_check_enabled" {
  description = "Wait for the API's /api/v1/version to answer after the install. Terraform repeats the check when it plans a destroy, so set this to false to destroy an install whose site is down or whose DNS is gone. Leave it on for an install: with deploy_agent = true, the agent registers only after the site answers."
  type        = bool
  default     = true
}

variable "health_check_attempts" {
  description = "Number of health check retry attempts"
  type        = number
  default     = 30
}
