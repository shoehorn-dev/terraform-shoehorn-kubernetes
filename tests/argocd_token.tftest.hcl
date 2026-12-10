mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "http" {}
mock_provider "shoehorn" {}

variables {
  domain = "shoehorn.example.com"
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
  deploy_agent      = true
  cluster_id        = "test-cluster"
  agent_gitops_tool = "argocd"
  argocd_server_url = "https://argocd.example.com"
}

# Shoehorn no longer runs Argo CD Sync or Refresh, so the token is ignored.
# A configuration that still sets it must plan, and must not send it.
run "a_leftover_token_is_not_sent" {
  command = plan

  variables {
    argocd_token = "leftover"
  }

  assert {
    condition     = nonsensitive(length(helm_release.k8s_agent[0].set_sensitive)) == 1
    error_message = "only the agent API token may reach the chart as a sensitive value"
  }
  assert {
    condition     = yamldecode(helm_release.k8s_agent[0].values[0]).agent.gitops.argocd.serverURL == "https://argocd.example.com"
    error_message = "argocd_server_url must still reach the chart"
  }
}
