#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Robert Hernandez (robert-hernandez-cenk)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://keptinventory.info/

APP="Kept"
var_tags="${var_tags:-inventory;home}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/kept ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "kept" "keptinventory/kept"; then
    msg_info "Stopping Kept"
    systemctl stop kept
    msg_ok "Stopped Kept"

    create_backup /opt/kept/.env

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "kept" "keptinventory/kept" "tarball"

    restore_backup
    sed -i "s|^KEPT_VERSION=.*|KEPT_VERSION=$(cat ~/.kept)|" /opt/kept/.env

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

    msg_info "Starting Kept"
    systemctl start kept
    msg_ok "Started Kept"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${TAB}${GATEWAY}${BGN}http://${IP}:8080${CL}"
echo -e "${INFO}${YW}First-run setup code: journalctl -u kept | grep 'KEPT SETUP CODE'${CL}"
