#!/usr/bin/env bash
# Render the Authelia configuration with the host secrets and start it.
#
# When the configuration declares OIDC clients it holds
# `key: OIDC_JWK_PLACEHOLDER`, and when the instance sets an SMTP notifier
# it holds `password: SMTP_PASSWORD_PLACEHOLDER`. Both secrets are created
# once on the host and never enter Git, so the rendered copy lives beside
# the other secrets under /data and is what the container mounts. Without
# either placeholder the configuration is copied unchanged.
# Pass the rendered configuration path as the first argument or via
# AUTHELIA_CONFIG_SOURCE; it defaults to configuration.yml beside this script.
# AUTHELIA_STATE_DIR and AUTHELIA_RENDER_ONLY are test/debug overrides.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
source=${1:-${AUTHELIA_CONFIG_SOURCE:-$here/configuration.yml}}
state=${AUTHELIA_STATE_DIR:-/data/homelab-ingress/authelia}
key=$state/oidc-jwk.pem
smtp_password=$state/smtp-password
rendered=$state/configuration.yml

[ -f "$source" ] || { echo "missing configuration source: $source" >&2; exit 2; }

has_oidc_placeholder=0
has_smtp_placeholder=0
if grep -q "OIDC_JWK_PLACEHOLDER" "$source"; then
  has_oidc_placeholder=1
fi
if grep -q "SMTP_PASSWORD_PLACEHOLDER" "$source"; then
  has_smtp_placeholder=1
fi
if [ "$has_oidc_placeholder" = 1 ]; then
  [ -s "$key" ] || { echo "missing OIDC signing key: $key" >&2; exit 2; }
fi
if [ "$has_smtp_placeholder" = 1 ]; then
  [ -s "$smtp_password" ] || { echo "missing SMTP password: $smtp_password" >&2; exit 2; }
fi

if [ "$has_oidc_placeholder" = 1 ] || [ "$has_smtp_placeholder" = 1 ]; then
  python3 - "$source" "$key" "$smtp_password" "$rendered" <<'PY'
import sys

source, key_path, smtp_path, out = sys.argv[1:5]
text = open(source).read()
if "OIDC_JWK_PLACEHOLDER" in text:
    pem = [line.rstrip("\n") for line in open(key_path) if line.strip()]
    block = "\n".join("          " + line for line in pem)
    text = text.replace("OIDC_JWK_PLACEHOLDER", "|\n" + block)
if "SMTP_PASSWORD_PLACEHOLDER" in text:
    password = open(smtp_path).read().rstrip("\r\n")
    if not password:
        raise SystemExit(f"SMTP password file is empty: {smtp_path}")
    quoted = "'" + password.replace("'", "''") + "'"
    text = text.replace("SMTP_PASSWORD_PLACEHOLDER", quoted)
open(out, "w").write(text)
PY
else
  cp "$source" "$rendered"
fi

if [[ "${AUTHELIA_RENDER_ONLY:-0}" == "1" ]]; then
  exit 0
fi

chown 65532:65532 "$rendered"
chmod 600 "$rendered"

docker compose -f "$here/compose.yaml" up -d --force-recreate
