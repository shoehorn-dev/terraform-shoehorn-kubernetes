mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "http" {}
mock_provider "shoehorn" {}

variables {
  domain = "shoehorn.example.com"
  # Pre-existing gap fixed in passing (2026-11-18): the default auth_provider
  # is "zitadel", but these required fields were never set, so every run here
  # failed the auth_missing_keys precondition before even reaching the MCP
  # assertions below. Unrelated to MCP; this is just making the fixture valid.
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
  deploy_agent = true
  cluster_id   = "test-cluster"
}

# Unset (null) leaves both settings to the installed agent chart, so a module
# upgrade changes nothing: released agent charts up to 0.7.1 default both off,
# later ones on. An explicit false must always reach the chart, because the
# chart's default may be on, and false is what drops the Secrets permission.

run "defaults_leave_both_to_the_chart" {
  command = plan

  assert {
    condition     = !contains(keys(yamldecode(helm_release.k8s_agent[0].values[0]).agent), "helm")
    error_message = "agent.helm must be absent by default, so the installed chart decides"
  }
  assert {
    condition     = !contains(keys(yamldecode(helm_release.k8s_agent[0].values[0]).agent), "connected")
    error_message = "agent.connected must be absent by default, so the installed chart decides"
  }
}

run "false_reaches_the_chart" {
  command = plan

  variables {
    agent_helm_enabled      = false
    agent_connected_enabled = false
  }

  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.helm.enabled == false
    error_message = "agent_helm_enabled = false must render agent.helm.enabled: false"
  }
  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.connected.enabled == false
    error_message = "agent_connected_enabled = false must render agent.connected.enabled: false"
  }
}

run "true_passes_namespace_and_interval" {
  command = plan

  variables {
    agent_helm_enabled      = true
    agent_helm_namespace    = "platform"
    agent_helm_interval     = "10m"
    agent_connected_enabled = true
  }

  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.helm.enabled == true
    error_message = "agent_helm_enabled = true must render agent.helm.enabled: true"
  }
  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.helm.namespace == "platform" && yamldecode(helm_release.k8s_agent[0].values[0]).agent.helm.interval == "10m"
    error_message = "namespace and interval must reach the chart when Helm discovery is on"
  }
  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.connected.enabled == true
    error_message = "agent_connected_enabled = true must render agent.connected.enabled: true"
  }
}
