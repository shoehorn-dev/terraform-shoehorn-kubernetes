mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "http" {}
mock_provider "shoehorn" {}

variables {
  domain = "idp.example.com"
  auth_config = {
    clientId    = "test-client-id"
    projectId   = "test-project-id"
    externalUrl = "https://auth.example.com"
  }
  credentials = {
    postgres_password      = "test"
    db_password            = "test"
    jwt_secret             = "test"
    auth_encryption_key    = "dGVzdHRlc3R0ZXN0dGVzdHRlc3R0ZXN0dGVzdHRlc3Q="
    session_encryption_key = "dGVzdHRlc3R0ZXN0dGVzdHRlc3R0ZXN0dGVzdHRlc3Q="
  }
}

# Null leaves a value to the chart, so an apply with an older chart or without
# these variables changes nothing.
run "addon_settings_are_left_to_the_chart" {
  command = plan

  assert {
    condition     = !can(nonsensitive(yamldecode(helm_release.shoehorn.values[0]).addons))
    error_message = "no addons block when no addons_ variable is set"
  }

  assert {
    condition     = nonsensitive(yamldecode(helm_release.shoehorn.values[0]).replicaCount.api) == 2
    error_message = "the API follows replica_count unless api_replica_count is set"
  }
}

run "addon_settings_reach_the_chart" {
  command = plan

  variables {
    addons_enabled             = false
    addons_private_hosts       = ["gitlab.corp.example", "*.tools.corp.example"]
    addons_https_proxy         = "http://proxy.corp.example:3128"
    addons_max_memory_mb       = 256
    addons_max_route_seconds   = 10
    addons_max_http_per_minute = 1000
    api_replica_count          = 1
  }

  assert {
    condition = nonsensitive(yamldecode(helm_release.shoehorn.values[0]).addons) == {
      enabled          = false
      privateHosts     = ["gitlab.corp.example", "*.tools.corp.example"]
      httpsProxy       = "http://proxy.corp.example:3128"
      maxMemoryMb      = 256
      maxRouteSeconds  = 10
      maxHttpPerMinute = 1000
    }
    error_message = "every addons_ variable must reach the chart's addons block"
  }

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).replicaCount.api) == 1,
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).replicaCount.web) == 2,
    ])
    error_message = "api_replica_count changes the API only"
  }
}

run "addon_proxy_with_a_password_comes_from_the_credentials" {
  command = plan

  variables {
    credentials = {
      postgres_password      = "test"
      db_password            = "test"
      jwt_secret             = "test"
      auth_encryption_key    = "dGVzdHRlc3R0ZXN0dGVzdHRlc3R0ZXN0dGVzdHRlc3Q="
      session_encryption_key = "dGVzdHRlc3R0ZXN0dGVzdHRlc3R0ZXN0dGVzdHRlc3Q="
      addons_https_proxy     = "http://user:pass@proxy.corp.example:3128"
    }
  }

  assert {
    condition = nonsensitive(yamldecode(helm_release.shoehorn.values[0]).addons) == {
      httpsProxySecretRef = { key = "addons_https_proxy" }
    }
    error_message = "the chart must read the proxy from the credentials Secret"
  }
}

run "addon_proxy_with_a_password_is_refused_as_a_plain_value" {
  command = plan

  variables {
    addons_https_proxy = "http://user:pass@proxy.corp.example:3128"
  }

  expect_failures = [var.addons_https_proxy]
}

run "addon_limits_outside_the_range_are_refused" {
  command = plan

  variables {
    addons_max_memory_mb       = 1024
    addons_max_route_seconds   = 31
    addons_max_http_per_minute = 0
  }

  expect_failures = [
    var.addons_max_memory_mb,
    var.addons_max_route_seconds,
    var.addons_max_http_per_minute,
  ]
}
