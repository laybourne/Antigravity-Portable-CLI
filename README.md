# Antigravity Portable CLI

用于 Windows 的 Antigravity CLI 便携式启动、代理管理与更新脚本。

## 内容

- `App/antigravity_proxy.ps1`：启动代理核心并为 Antigravity 配置代理环境。
- `App/stop_all_proxies.ps1`：停止由本工具启动的代理进程。
- `App/update.ps1`：检查并更新 Antigravity CLI 和 Windows Terminal。

## 使用说明

此仓库只提供脚本，不包含 Antigravity、Windows Terminal 或代理核心的二进制文件，也不包含个人代理配置。将本仓库的 `App` 目录放到便携式安装目录中的 `App` 子目录，并按脚本预期放置所需程序和本地配置。代理配置应由使用者自行创建，并仅保存在本机。

启动代理核心示例：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\App\antigravity_proxy.ps1 -Core 1
```

`-Core` 支持脚本中定义的编号 1–10。请先在脚本中确认对应核心、路径和端口设置适用于你的环境。运行更新脚本：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\App\update.ps1
```

## 安全与隐私

不要提交个人代理配置、订阅链接、访问令牌、密钥、日志、历史记录、数据库、缓存或本地备份。仓库的 `.gitignore` 已排除常见配置和运行数据文件；提交前仍应检查 `git status` 和变更内容。

Antigravity CLI、Windows Terminal 和代理核心均由各自项目提供，并遵循各自的许可条款。它们不随本仓库分发。

## License

本仓库中的脚本以 MIT License 发布，详见 [LICENSE](LICENSE)。


