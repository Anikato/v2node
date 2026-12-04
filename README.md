# v2node for V2Board

基于 [wyx2685/v2node](https://github.com/wyx2685/v2node) 和修改版 Xray-core 的 V2Board 节点。节点通过 UniProxy 使用现有 ApiHost、NodeID 和 ApiKey。支持节点级 SpeedLimit，详见 [限速说明](docs/node-speed-limit.md)。

## 安装和更新

在 Linux x86-64 或 ARM64 节点上，以 root 身份运行以下命令，从 GitHub 直接安装：

```bash
curl -fLSs -o v2board-v2node-install.sh https://raw.githubusercontent.com/Anikato/v2node/v0.4.7.anikato.v2board.2/script/install.sh &&
bash v2board-v2node-install.sh
```

脚本使用此标签发布的兼容包，检查 SHA-256 后才替换二进制。已有 V2Board 配置会保留。安装后运行 `v2node update` 使用同一版本，运行 `v2node version` 查看节点版本。

安装后在终端运行 `v2node` 或 `v2node menu` 即可管理服务。按 `4` 启动、`5` 停止、`6` 重启、`7` 看状态、`8` 看日志、`14` 退出。子命令仍可直接使用，非交互环境下无参数运行只显示帮助。菜单不包含上游安装统计或遥测，节点仍按原有 UniProxy 协议与配置的面板通信。

同步和发版记录见 [定制记录](docs/custom-changes.md)。
