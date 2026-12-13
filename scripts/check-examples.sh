#!/usr/bin/env bash
# Validates every example, and plans each one that has a var file in
# scripts/example-vars/. The plan needs no cluster: it runs against a kubeconfig
# that points nowhere. Examples that deploy the agent talk to a running Shoehorn
# during plan, so they have no var file and are validated only.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat > "$work/kubeconfig" <<'KUBECONFIG'
apiVersion: v1
kind: Config
clusters:
  - name: none
    cluster:
      server: https://127.0.0.1:1
contexts:
  - name: none
    context:
      cluster: none
      user: none
current-context: none
users:
  - name: none
    user:
      token: none
KUBECONFIG

# Terraform on Windows wants a Windows path.
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }

for dir in "$root"/examples/*/; do
  name=$(basename "$dir")
  echo "== $name: validate"
  terraform -chdir="$dir" init -backend=false -input=false >/dev/null
  terraform -chdir="$dir" validate

  vars="$root/scripts/example-vars/$name.tfvars"
  if [ -f "$vars" ]; then
    echo "== $name: plan"
    terraform -chdir="$dir" plan -input=false -lock=false -refresh=false \
      -var-file="$(native "$vars")" \
      -var "kubeconfig_path=$(native "$work/kubeconfig")" >/dev/null
  fi
done
echo "All examples passed."
