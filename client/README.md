# PkgRelay 客户端

执行服务端提供的安装脚本：

```bash
wget -qO /tmp/setenv.sh http://cache.internal:45612/bootstrap/setenv.sh && bash /tmp/setenv.sh && exec bash -l
```

之后直接使用 `conda`、`pip`、`pip3`、`python -m pip` 或 `python3 -m pip`。显式 HTTPS `--index-url` 会自动经由 PkgRelay，不需要为 CUDA 等额外源手动配置映射。

已有客户端在网关发布新版后，先运行 `pip --version` 触发自动升级，再打开新的 Bash 终端。模块调用须在已加载 PkgRelay 客户端的 Bash 中运行。

uv 用户无需修改命令。原有的 `uv pip install`、`uv pip sync`、`uv pip compile`、`uv sync` 和 `uv run` 会自动接入 PkgRelay。PkgRelay 中央缓存与 uv 本地缓存可同时使用，`--offline` 使用已有的本地缓存。

安装会备份并替换当前用户的 `~/.condarc`，由网关统一控制 Conda Channel；卸载会恢复原文件。
