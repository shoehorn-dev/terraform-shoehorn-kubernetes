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

# ingress_type = "ingress" turned the chart's Ingress on and never gave it a
# host, so the chart rendered an Ingress without rules and the API server
# refused it: the install could not finish (2026-11-28 release audit, V11).
run "standard_ingress_gets_the_domain_as_its_host" {
  command = plan

  variables {
    ingress_type  = "ingress"
    ingress_class = "traefik"
  }

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.enabled) == true,
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.className) == "traefik",
      length(nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts)) == 1,
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].host) == "idp.example.com",
    ])
    error_message = "ingress must be enabled with one host rule for var.domain"
  }

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].paths[1].path) == "/",
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].paths[1].pathType) == "Prefix",
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].paths[1].backend.service.name) == "web",
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].paths[1].backend.service.port) == 4173,
    ])
    error_message = "the host rule must send / to the web service on 4173"
  }

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingressRoute.enabled) == false,
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).httpRoute.enabled) == false,
    ])
    error_message = "the other two ingress types must be off"
  }

  assert {
    condition     = !can(nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.tls))
    error_message = "no TLS block without ingress_tls_secret_name"
  }
}

run "standard_ingress_tls_and_annotations" {
  command = plan

  variables {
    ingress_type            = "ingress"
    ingress_tls_secret_name = "idp-tls"
    ingress_annotations = {
      "cert-manager.io/cluster-issuer" = "letsencrypt-prod"
    }
  }

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.tls[0].secretName) == "idp-tls",
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.tls[0].hosts) == ["idp.example.com"],
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.annotations["cert-manager.io/cluster-issuer"]) == "letsencrypt-prod",
    ])
    error_message = "TLS secret and annotations must reach ingress.tls and ingress.annotations"
  }
}

run "default_ingress_route_sets_no_ingress_hosts" {
  command = plan

  assert {
    condition = alltrue([
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingressRoute.enabled) == true,
      nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.enabled) == false,
      !can(nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts)),
    ])
    error_message = "the default IngressRoute install must not set ingress.hosts"
  }
}

# terraform destroy reads the health gate again. With the site down or its DNS
# gone it gave up after every retry and the destroy failed (V24).
run "health_gate_can_be_turned_off" {
  command = plan

  variables {
    health_check_enabled = false
  }

  assert {
    condition     = length(data.http.health) == 0
    error_message = "health_check_enabled = false must drop the health gate"
  }
}

run "health_gate_is_on_by_default" {
  command = plan

  assert {
    condition     = length(data.http.health) == 1
    error_message = "the health gate must stay on by default"
  }
}

# Chart 0.7.1 and earlier add no /api/v1 rule of its own, so with only "/" listed
# every API call went to web. The module lists the rule itself.
run "standard_ingress_routes_the_api_path" {
  command = plan

  variables {
    ingress_type = "ingress"
  }

  assert {
    condition = anytrue([
      for p in nonsensitive(yamldecode(helm_release.shoehorn.values[0]).ingress.hosts[0].paths) :
      p.path == "/api/v1" && p.pathType == "Prefix" && p.backend.service.name == "api" && p.backend.service.port == 8080
    ])
    error_message = "the host rule must send /api/v1 to the api service on 8080"
  }
}

# /healthz is answered by the web pod, so it stayed green with the API down or
# with API calls routed to web. The gate asks the API.
run "health_gate_asks_the_api" {
  command = plan

  assert {
    condition     = data.http.health[0].url == "https://idp.example.com/api/v1/version"
    error_message = "the health gate must call the API's version route"
  }
}

run "agent_without_the_health_gate_warns" {
  command = plan

  variables {
    deploy_agent         = true
    cluster_id           = "test-cluster"
    cluster_name         = "test-cluster"
    health_check_enabled = false
  }

  expect_failures = [check.agent_waits_for_the_site]
}

# A 200 with HTML is the web app answering an API path.
run "health_gate_refuses_the_web_fallback" {
  command = apply

  override_data {
    target = data.http.health[0]
    values = {
      status_code      = 200
      response_headers = { "Content-Type" = "text/html; charset=utf-8" }
    }
  }

  expect_failures = [data.http.health[0]]
}

run "health_gate_accepts_json_and_a_passing_404" {
  command = apply

  override_data {
    target = data.http.health[0]
    values = {
      status_code      = 404
      response_headers = { "Content-Type" = "text/html" }
    }
  }

  assert {
    condition     = data.http.health[0].status_code == 404
    error_message = "a 404 while the ingress syncs must not fail the gate"
  }
}
