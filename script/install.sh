#!/usr/bin/env bash
# Shared installer and node manager for the V2Board (UniProxy) release.
set -euo pipefail

readonly version=v0.4.7.anikato.v2board.2
readonly repository=Anikato/v2node
readonly config_dir=/etc/v2node
readonly config_file="$config_dir/config.json"
readonly bin_dir=/usr/local/v2node
readonly manager=/usr/bin/v2node

fail() { printf '%s\n' "$*" >&2; exit 1; }

usage() {
    printf '%s\n' "V2Board v2node $version" \
        '首次安装：bash install.sh --api-host URL --node-id ID --api-key KEY' \
        '交互管理：在终端直接运行 v2node，或运行 v2node menu' \
        '节点管理：v2node install|update|update_shell|uninstall|version|start|stop|restart|status|log|enable|disable|config|generate'
}

# LOCAL: Keep the numeric menu as a frontend to the V2Board-only commands.
show_menu() {
    local choice action
    while true; do
        printf '\n%s\n' "V2Board v2node $version 管理菜单"
        printf '%s\n' \
            '  0. 修改节点配置' \
            '  2. 更新节点程序（当前兼容版本）' \
            '  4. 启动 v2node' \
            '  5. 停止 v2node' \
            '  6. 重启 v2node' \
            '  7. 查看服务状态' \
            '  8. 查看服务日志' \
            '  9. 启用开机自启' \
            ' 10. 取消开机自启' \
            ' 11. 查看节点版本' \
            ' 14. 退出'

        if ! read -r -p '请选择操作编号: ' choice; then
            printf '\n'
            return 0
        fi
        case "$choice" in
            0) action=config ;;
            2) action=update ;;
            4) action=start ;;
            5) action=stop ;;
            6) action=restart ;;
            7) action=status ;;
            8) action=log ;;
            9) action=enable ;;
            10) action=disable ;;
            11) action=version ;;
            14) return 0 ;;
            *) printf '%s\n' '请输入菜单中列出的编号。' >&2; continue ;;
        esac

        if "$BASH" "${BASH_SOURCE[0]}" "$action"; then
            :
        else
            printf 'v2node %s 执行失败（退出码 %d）。\n' "$action" "$?" >&2
        fi
    done
}

service_action() {
    if command -v rc-service >/dev/null && [[ -x /sbin/openrc-run ]]; then
        case "$1" in
            enable) rc-update add v2node default ;;
            disable) rc-update del v2node default ;;
            *) rc-service v2node "$1" ;;
        esac
    else
        systemctl "$1" v2node
    fi
}

protect_config() {
    if [[ -e "$config_file" ]] && grep -Eiq '"NodeToken"[[:space:]]*:' "$config_file"; then
        fail '检测到星核 NodeToken 配置，已停止 V2Board 安装。'
    fi
}

json_string() {
    local value=$1
    [[ "$value" != *[[:cntrl:]]* ]] || fail '配置值不能含控制字符。'
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    printf '"%s"' "$value"
}

write_config() {
    local api_host=$1 node_id=$2 api_key=$3 host_json key_json
    [[ "$api_host" == http://* || "$api_host" == https://* ]] || fail '请输入完整的面板 API 地址。'
    [[ "$node_id" =~ ^[1-9][0-9]*$ && -n "$api_key" ]] || fail '请输入有效的 NodeID 和 ApiKey。'
    host_json=$(json_string "$api_host")
    key_json=$(json_string "$api_key")
    install -d "$config_dir"
    (
        umask 077
        cat > "$config_file" <<EOF
{
    "Log": {"Level": "warning", "Output": "", "Access": "none"},
    "Nodes": [{
        "ApiHost": $host_json,
        "NodeID": $node_id,
        "ApiKey": $key_json,
        "Timeout": 15,
        "SpeedLimit": 0
    }]
}
EOF
    )
}

prompt_config() {
    local api_host node_id api_key
    read -rp 'V2Board 节点 API 地址: ' api_host
    read -rp 'NodeID: ' node_id
    read -rsp 'ApiKey: ' api_key
    printf '\n'
    write_config "$api_host" "$node_id" "$api_key"
}

install_dependencies() {
    if command -v curl >/dev/null && command -v unzip >/dev/null; then
        return
    fi
    if command -v apt-get >/dev/null; then
        apt-get update
        apt-get install -y curl unzip ca-certificates
    elif command -v apk >/dev/null; then
        apk add --no-cache curl unzip ca-certificates
    elif command -v dnf >/dev/null; then
        dnf install -y curl unzip ca-certificates
    elif command -v yum >/dev/null; then
        yum install -y curl unzip ca-certificates
    elif command -v pacman >/dev/null; then
        pacman -S --needed --noconfirm curl unzip ca-certificates
    else
        fail '请先安装 curl、unzip 和 ca-certificates。'
    fi
}

install_service() {
    if command -v rc-service >/dev/null && [[ -x /sbin/openrc-run ]]; then
        if [[ ! -e /etc/init.d/v2node ]]; then
            cat > /etc/init.d/v2node <<'UNIT'
#!/sbin/openrc-run
description="V2Board v2node"
command="/usr/local/v2node/v2node"
command_args="server"
directory="/usr/local/v2node"
command_background="yes"
pidfile="/run/v2node.pid"
depend() { need net; }
UNIT
            chmod 755 /etc/init.d/v2node
        fi
    elif [[ ! -e /etc/systemd/system/v2node.service ]]; then
        cat > /etc/systemd/system/v2node.service <<'UNIT'
[Unit]
Description=V2Board v2node
After=network-online.target
Wants=network-online.target

[Service]
WorkingDirectory=/usr/local/v2node
ExecStart=/usr/local/v2node/v2node server
Restart=on-failure
LimitNOFILE=999999

[Install]
WantedBy=multi-user.target
UNIT
        systemctl daemon-reload
    fi
}

install_release() {
    local api_host='' node_id='' api_key='' asset sha release_url

    while [[ $# -gt 0 ]]; do
        case "$1" in
            "$version"|"${version#v}") shift ;;
            --api-host|--node-id|--api-key)
                [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "参数缺少值：$1"
                case "$1" in
                    --api-host) api_host=$2 ;;
                    --node-id) node_id=$2 ;;
                    --api-key) api_key=$2 ;;
                esac
                shift 2 ;;
            *) fail "兼容入口仅安装 $version，未知参数或版本：$1" ;;
        esac
    done
    protect_config
    if [[ -n "$api_host$node_id$api_key" ]]; then
        [[ -n "$api_host" && -n "$node_id" && -n "$api_key" ]] || fail '请同时提供 ApiHost、NodeID 和 ApiKey。'
    fi
    case "$(uname -m)" in
        x86_64|amd64)
            asset=v2node-linux-64.zip ;;
        aarch64|arm64)
            asset=v2node-linux-arm64-v8a.zip ;;
        *) fail 'V2Board 兼容发行版仅提供 x86-64 和 ARM64 安装包。' ;;
    esac

    install_dependencies
    install -d "$bin_dir"
    # Keep staging on the same filesystem as the installed binary for atomic replacement.
    stage=$(mktemp -d "$bin_dir/.v2board-release.XXXXXXXX")
    trap 'rm -rf -- "$stage"' EXIT
    release_url="https://github.com/$repository/releases/download/$version"
    curl -fLSs --retry 2 "$release_url/$asset.dgst" -o "$stage/checksums"
    sha=$(awk -F= '$1 ~ /^(SHA2-256|SHA256)[[:space:]]*$/ {gsub(/[[:space:]]/, "", $2); print $2}' "$stage/checksums")
    [[ "$sha" =~ ^[[:xdigit:]]{64}$ ]] || fail '发布校验文件缺少有效的 SHA-256。'
    curl -fLSs --retry 2 "$release_url/$asset" -o "$stage/$asset"
    printf '%s  %s\n' "$sha" "$stage/$asset" | sha256sum -c >/dev/null || fail '兼容安装包 SHA-256 不匹配。'
    unzip -q "$stage/$asset" v2node geoip.dat geosite.dat -d "$stage"
    chmod 755 "$stage/v2node"

    if [[ ! -e "$config_file" ]]; then
        if [[ -n "$api_host" ]]; then
            write_config "$api_host" "$node_id" "$api_key"
        else
            prompt_config
        fi
    fi
    mv -f -- "$stage/v2node" "$bin_dir/v2node"
    install -m 644 "$stage/geoip.dat" "$stage/geosite.dat" "$config_dir/"
    if [[ ! "${BASH_SOURCE[0]}" -ef "$manager" ]]; then
        install -m 755 "${BASH_SOURCE[0]}" "$manager"
    fi
    install_service
    service_action enable
    service_action restart
    printf 'V2Board v2node %s 已安装。\n' "$version"
}

update_manager() {
    protect_config
    staged_manager=$(mktemp "$manager.compat.XXXXXXXX")
    trap 'rm -f -- "$staged_manager"' EXIT
    curl -fLSs --retry 2 "https://raw.githubusercontent.com/$repository/$version/script/install.sh" -o "$staged_manager"
    bash -n "$staged_manager"
    chmod 755 "$staged_manager"
    mv -f -- "$staged_manager" "$manager"
}

uninstall() {
    protect_config
    local answer
    read -rp '卸载 v2node 并删除本机节点配置？[y/N] ' answer
    [[ "$answer" == y || "$answer" == Y ]] || return 0

    service_action stop
    service_action disable
    if command -v rc-service >/dev/null && [[ -x /sbin/openrc-run ]]; then
        rm -f /etc/init.d/v2node
    else
        rm -f /etc/systemd/system/v2node.service
        systemctl daemon-reload
    fi
    rm -rf -- "$config_dir" "$bin_dir"
}

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then usage; exit 0; fi
[[ $EUID == 0 ]] || fail '请以 root 运行此脚本。'

if [[ "${0##*/}" == v2node ]]; then
    case "${1:-}" in
        menu|'')
            if [[ -t 0 && -t 1 ]]; then show_menu; else usage; fi ;;
        install|update) shift; install_release "$@" ;;
        update_shell) update_manager ;;
        uninstall) uninstall ;;
        version) exec "$bin_dir/v2node" version ;;
        start|stop|restart|status|enable|disable) service_action "$1" ;;
        log)
            command -v journalctl >/dev/null || fail '当前系统请通过 OpenRC 的日志设施查看 v2node 日志。'
            exec journalctl -u v2node -e --no-pager ;;
        config) "${EDITOR:-vi}" "$config_file" ;;
        generate) protect_config; prompt_config; service_action restart ;;
        *) usage ;;
    esac
else
    install_release "$@"
fi
