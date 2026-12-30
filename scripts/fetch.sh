#!/usr/bin/env bash
# Downloads the pinned upstream stacks into vendor/ and applies this repo's config.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env
mkdir -p vendor/tracecat

# Wazuh
[ -d vendor/wazuh-docker ] || git clone --depth 1 -b v4.14.12 https://github.com/wazuh/wazuh-docker vendor/wazuh-docker
W=vendor/wazuh-docker/single-node
git -C vendor/wazuh-docker checkout -- single-node/config/wazuh_cluster/wazuh_manager.conf
sed "s|__TRACECAT_WEBHOOK_URL__|${TRACECAT_WEBHOOK_URL}|" wazuh/soar-integrations.conf >> "$W/config/wazuh_cluster/wazuh_manager.conf"
mkdir -p "$W/soar"
cp wazuh/local_rules.xml "$W/soar/"
cp wazuh/docker-compose.override.yml "$W/"

# IRIS
[ -d vendor/iris-web ] || git clone --depth 1 -b v2.4.29 https://github.com/dfir-iris/iris-web vendor/iris-web
cp iris/docker-compose.override.yml vendor/iris-web/
if [ ! -f vendor/iris-web/.env ]; then
  sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 16)|" \
      -e "s|^POSTGRES_ADMIN_PASSWORD=.*|POSTGRES_ADMIN_PASSWORD=$(openssl rand -hex 16)|" \
      -e "s|^IRIS_SECRET_KEY=.*|IRIS_SECRET_KEY=$(openssl rand -hex 32)|" \
      -e "s|^IRIS_SECURITY_PASSWORD_SALT=.*|IRIS_SECURITY_PASSWORD_SALT=$(openssl rand -hex 32)|" \
      -e "s|^INTERFACE_HTTPS_PORT=.*|INTERFACE_HTTPS_PORT=8443|" \
      vendor/iris-web/.env.model > vendor/iris-web/.env
  printf '\nIRIS_ADM_PASSWORD=%s\nIRIS_ADM_API_KEY=%s\n' "$IRIS_ADM_PASSWORD" "$IRIS_ADM_API_KEY" >> vendor/iris-web/.env
fi

# Tracecat
T=https://github.com/TracecatHQ/tracecat/releases/download/1.6.0
for f in env.sh docker-compose.yml Caddyfile; do curl -fsSL -o "vendor/tracecat/$f" "$T/$f"; done
curl -fsSL -o vendor/tracecat/.env.example "$T/env.example"
chmod +x vendor/tracecat/env.sh
cp tracecat/docker-compose.override.yml vendor/tracecat/
echo "Done."
