# Changelog

All notable changes to this module are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the module follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `api_replica_count` for the API's replicas alone. Set it to `1` if you use addons. Without it the API follows `replica_count`, as before.
- `addons_enabled`, `addons_private_hosts`, `addons_max_memory_mb`, `addons_max_route_seconds` and `addons_max_http_per_minute`. They need Shoehorn 0.8.0.

## [0.3.0] - 2026-12-16

### Added

- `ingress_annotations` and `ingress_tls_secret_name` for the standard Ingress.
- `health_check_enabled`. Set it to `false` to destroy an install whose site is down or whose DNS is gone.

### Changed

- `agent_helm_enabled` and `agent_connected_enabled` default to `null`, so the installed agent chart decides. A value you set is always passed on.
- The health check asks the API's `/api/v1/version`.

### Deprecated

- `argocd_token` is ignored. Shoehorn no longer runs Argo CD Sync or Refresh, so the agent needs no token. The variable stays so existing configurations still apply.

### Fixed

- The standard Ingress had no host and no route to the API.
- The three basic examples couldn't plan: they had no `shoehorn` provider block.

## [0.2.0] - 2026-11-27

### Added

- Microsoft Entra ID (`auth_provider = "entra-id"`) and Keycloak (`auth_provider = "keycloak"`) sign-in, each with a basic example.
- `auth_audience`.
- MCP company login: `mcp_oauth_enabled`, `mcp_oauth_audience`, `mcp_resource_url`, `mcp_oauth_client_id` and `mcp_oauth_callback_port`.
- Agent Helm release detection: `agent_helm_enabled`, `agent_helm_namespace` and `agent_helm_interval`.
- `agent_connected_enabled` for connected resources.
- `agent_helm_values`, to pass YAML values to the agent's Helm release.
- `auth_config` is checked for the keys the chosen provider needs.

### Changed

- `mcp_oauth_enabled` defaults to `null`, so the chart's default applies.

### Fixed

- `database_name`, `database_user` and `database_sslmode` never reached the chart for an external database.
- A plan failed when `image_tag` wasn't set.

### Removed

- The event bus replica count and image values, which the chart no longer has.

## [0.1.0] - 2026-05-22

First release.

[Unreleased]: https://github.com/shoehorn-dev/terraform-shoehorn-kubernetes/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/shoehorn-dev/terraform-shoehorn-kubernetes/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/shoehorn-dev/terraform-shoehorn-kubernetes/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/shoehorn-dev/terraform-shoehorn-kubernetes/releases/tag/v0.1.0
