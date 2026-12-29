#!/usr/bin/env bash
set -euo pipefail

# Validates all platform compose manifests and rendered workload compose overrides
# using Docker Compose with synthetic RFC 5737 / .example environment values.

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

export ALERT_WEBHOOK_URL="https://alerts.example.test/webhook"
export GITEA_DOMAIN="git.example.test"
export GITEA_ROOT_URL="https://git.example.test/"
export GRAFANA_ADMIN_PASSWORD="synthetic-grafana-password"
export GRAFANA_DOMAIN="grafana.example.test"
export GRAFANA_OIDC_SECRET="synthetic-grafana-oidc-secret"
export GRAFANA_ROOT_URL="https://grafana.example.test/"
export HOST_LAN_IP="192.0.2.10"
export HOST_MESH_IP="198.51.100.10"
export INGRESS_BIND_IP="192.0.2.20"
export INGRESS_EDGE_HOST="edge-01"
export INGRESS_EDGE_IP="198.51.100.20"
export INGRESS_EDGE_PUBLIC_IP="203.0.113.10"
export PORTAL_HOST="auth.example.test"
export ZONE="example.test"

compose_files=()
while IFS= read -r file; do
  compose_files+=("$file")
done < <(find platform -type f -name '*compose*.y*ml' | sort)

if [ "${#compose_files[@]}" -eq 0 ]; then
  echo "error: no compose files found under platform/" >&2
  exit 1
fi

for compose_file in "${compose_files[@]}"; do
  echo "Validating ${compose_file}"
  docker compose -f "$compose_file" config --quiet
done

tmp_dir="$(mktemp -d)"
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

render_out="${tmp_dir}/rendered"
python3 platform/render/render.py --config config.example --out "$render_out" >/dev/null

base_compose="${tmp_dir}/demo-base.yaml"
cat >"$base_compose" <<'EOF'
services:
  demo:
    image: ${IMAGE:-registry.example.test/lab/demo:latest}
EOF

echo "Validating rendered workloads/demo/compose.override.yaml"
docker compose \
  -f "$base_compose" \
  -f "${render_out}/workloads/demo/compose.override.yaml" \
  --env-file "${render_out}/workloads/demo/.env" \
  config --quiet
