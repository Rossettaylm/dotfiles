# 模型切换脚本

`switch_model.py` 为 Claude Code 派生模型组并更新用户配置，支持 HTTP 模型列表、原生二进制中的模型列表、缓存和快照兜底。

## 本地服务配置

服务名称、环境变量名、非公开模型别名、路由规则及二进制定位信息只写入 `switch_model.local.json`。该文件被 Git 忽略，不随 dotfiles 同步；换机器时需单独配置。文件中不存放实际凭据、网关地址或请求头值，这些值仍从环境变量读取。

默认读取脚本目录中的 `switch_model.local.json`；可通过 `MODEL_SWITCHER_CONFIG` 指定仓库外的其他配置文件。推荐权限为 `600`。

配置包含三个对象：

- `providers`：键为本地服务名称；每项包含 `source`（`http` 或 `embedded`）、`base_url_env`、`token_env`、可选的 `headers_env`。这些环境变量字段只填写变量名，不填写变量值。
- `pinned_models`：键为本地服务名称，值为完整模型 ID 的数组；为空时不添加固定候选。按完整 ID 匹配，上游未提供的模型不添加，重复候选只保留一次。
- `filters`：可选的 `non_chat`、`excluded_prefix`、`variant_suffix`、`family_variant` 正则，以及 `variant_priority` 后缀到整数优先级的映射。未配置私有规则时不使用任何私有前缀或后缀。

`embedded` 来源还可配置：

- `binary_path`：原生二进制的直接路径；或者 `binary` 对象中的 `wrapper`、`namespace`、`package_prefix`、`filename`，用于按当前平台与架构定位安装包。
- `cache_path`：可选缓存文件路径，支持 `~`；旧快照中的显示名映射用于还原模型 ID。

`balance: true` 可启用现有余额辅助工具；仅应为与该工具兼容的本地服务设置。

没有服务配置或缺少必需环境变量时，脚本会中止，不猜测服务名称、地址或凭据。

## 私有数据与日志

- 新快照及原子写入临时文件位于 `~/.local/state/model-switcher/`，不写入 dotfiles 工作树。
- 旧的 `model_snapshots.json` 仅作为只读兼容来源；首次成功写入新状态时保留其中的模型与窗口记录。
- `.gitignore` 同时排除本地配置、旧快照和脚本目录中的 `.tmp` 中间文件。
- 日志只报告通用状态与数量，不输出地址、凭据、模型 ID、服务名称或原始异常文本。
- 交互选择器及 Claude Code 用户配置仍包含本机服务与模型名称；不要把其内容或截图当作可公开资料。
- 脱敏只影响当前版本，不会移除已经存在于旧提交中的信息。

## 离线验证

```sh
python3 -I -B zsh/fzf/claude/test_switch_model.py
```

测试使用合成标识、模拟依赖和临时目录，不读取真实凭据或用户配置，不请求模型接口，也不写入本机 Claude Code 配置。
