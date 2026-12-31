#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Robert Hernandez (robert-hernandez-cenk)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://keptinventory.info/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  restic \
  openssh-client
msg_ok "Installed Dependencies"

PG_VERSION="18" PG_MODULES="pgvector" setup_postgresql
PG_DB_NAME="kept" PG_DB_USER="kept_admin" PG_DB_GRANT_SUPERUSER="true" setup_postgresql_db
fetch_and_deploy_gh_release "kept" "keptinventory/kept" "tarball"
NODE_VERSION="24" NODE_MODULE="pnpm@$(jq -r '.packageManager | split("@")[1]' /opt/kept/package.json)" setup_nodejs

msg_info "Building Kept"
cd /opt/kept
$STD pnpm install --frozen-lockfile --filter "@kept/server..." --filter "@kept/web..."
$STD pnpm --filter @kept/shared build
$STD pnpm --filter @kept/mcp build
$STD pnpm --filter @kept/server build
KEPT_VERSION="$(cat ~/.kept)" $STD pnpm --filter @kept/web build
node -e '
  const fs = require("node:fs");
  for (const file of ["packages/shared/package.json", "packages/mcp/package.json"]) {
    const pkg = JSON.parse(fs.readFileSync(file, "utf8"));
    Object.assign(pkg, pkg.publishConfig);
    delete pkg.publishConfig;
    fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n");
  }'
msg_ok "Built Kept"

msg_info "Configuring Kept"
mkdir -p /var/lib/kept/config /var/lib/kept/data /var/lib/kept/owner
chmod 700 /var/lib/kept/config /var/lib/kept/data /var/lib/kept/owner
cat <<EOF2 >/opt/kept/.env
NODE_ENV=production
KEPT_VERSION=$(cat ~/.kept)
KEPT_SOURCE_URL=https://github.com/keptinventory/kept
KEPT_PUBLIC_URL=http://${LOCAL_IP}:8080
KEPT_PORT=8080
KEPT_LOG_FORMAT=pretty
KEPT_CONFIG_DIR=/var/lib/kept/config
KEPT_DATA_DIR=/var/lib/kept/data
KEPT_DATABASE_URL=postgres://kept_app:@127.0.0.1:5432/kept
KEPT_AUTH_DATABASE_URL=postgres://kept_auth:@127.0.0.1:5432/kept
KEPT_SYSTEM_DATABASE_URL=postgres://kept_system:@127.0.0.1:5432/kept
KEPT_OWNER_DATABASE_URL=postgres://kept_owner:@127.0.0.1:5432/kept
KEPT_DB_APP_PASSWORD_FILE=/var/lib/kept/config/database/kept_app
KEPT_DB_AUTH_PASSWORD_FILE=/var/lib/kept/config/database/kept_auth
KEPT_DB_SYSTEM_PASSWORD_FILE=/var/lib/kept/config/database/kept_system
KEPT_DB_OWNER_PASSWORD_FILE=/var/lib/kept/owner/kept_owner
EOF2
chmod 600 /opt/kept/.env
cat <<'EOF2' >/usr/local/bin/kept
#!/bin/sh
set -a
. /opt/kept/.env
set +a
exec node /opt/kept/apps/server/dist/cli/index.js "$@"
EOF2
chmod 755 /usr/local/bin/kept
PGHOST=127.0.0.1 PGUSER=kept_admin PGPASSWORD="$PG_DB_PASS" PGDATABASE=kept \
  KEPT_DB_OWNER_PASSWORD_FILE=/var/lib/kept/owner/kept_owner \
  KEPT_DB_APP_PASSWORD_FILE=/var/lib/kept/config/database/kept_app \
  KEPT_DB_AUTH_PASSWORD_FILE=/var/lib/kept/config/database/kept_auth \
  KEPT_DB_SYSTEM_PASSWORD_FILE=/var/lib/kept/config/database/kept_system \
  $STD node /opt/kept/apps/server/dist/cli/index.js bootstrap
PGHOST=127.0.0.1 PGUSER=kept_admin PGPASSWORD="$PG_DB_PASS" PGDATABASE=kept $STD psql -c "ALTER ROLE kept_admin NOSUPERUSER NOLOGIN"
msg_ok "Configured Kept"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/kept.service
[Unit]
Description=Kept
After=network.target postgresql.service

[Service]
Type=simple
User=root
WorkingDirectory=/opt/kept
EnvironmentFile=/opt/kept/.env
ExecStartPre=/usr/local/bin/kept migrate
ExecStart=/usr/bin/node --import /opt/kept/apps/server/dist/observability/tracing.js /opt/kept/apps/server/dist/main.js
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now kept
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
