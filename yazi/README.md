# Yazi 配置与插件

## 插件分类

Yazi 从 `plugins/<name>.yazi/main.lua` 加载插件，因此三类插件共用扁平的 `plugins/` 目录，不再嵌套分类目录。

| 类型 | 来源与命名 | 同步方式 |
| --- | --- | --- |
| 第三方插件 | `package.toml` 中的上游仓库，例如 `yazi-rs/plugins:git`、`h-hg/yamb` | `ya pkg` 管理；下载的源码不进入 dotfiles |
| 自己 fork 的插件 | `package.toml` 中的 `Rossettaylm/...`，目前为 `hexyl`、`system-clipboard`、`lazygit` | 同样由 `ya pkg` 管理；源码在各自的 fork 仓库维护 |
| 本地插件 | `plugins/local-<name>.yazi/`；保留 `local-` 前缀 | 不写入 `package.toml`；源码、说明和测试直接随 dotfiles 同步 |

`.gitignore` 仅放行 `local-*.yazi`，其他插件下载目录、主题下载目录和运行时文件仍被忽略。`package.toml` 是包管理插件的来源与版本清单，不使用容易被包管理器重写的分类注释。

### 恢复与更新

恢复第三方插件、fork 插件和主题的锁定版本：

```sh
ya pkg install
```

主动升级包管理依赖并更新 `package.toml`：

```sh
ya pkg upgrade
```

修改 fork 插件时，先在对应 fork 仓库提交、发布，再更新这里的依赖；不要直接修改已下载的忽略文件，否则 dotfiles 不会保存这些改动。

新增本地插件时：

1. 新建 `plugins/local-<name>.yazi/main.lua`。
2. 需要启动初始化的插件，在 `init.lua` 中调用 `require("local-<name>"):setup()`。
3. 源码及测试保持在该插件目录中，无需添加 `package.toml` 条目或新的 Git 忽略例外。

## 本地插件：local-git-branch

在原有顶部路径后显示当前目录所属 Git 仓库的分支：

```text
~/.config/yazi [master]
```

- 仓库子目录、Git worktree 和尚无提交的分支均可显示；detached HEAD 显示短提交号。
- 非 Git 目录或无法执行 Git 时隐藏，不修改原有文件 Git 状态、书签或底部状态栏。
- 沿用原有路径、搜索与过滤提示；为分支预留宽度，长分支截断，极窄窗口隐藏分支以优先显示路径。
- Git 查询异步执行，丢弃已离开目录的过期结果。
- 启动首次绘制、切换目录或标签页时查询。其他界面重绘会检查两秒缓存，因此外部切换分支后需再次触发界面重绘；没有后台定时轮询。

验证使用的 Yazi 版本为 `26.9.1`。插件依赖该版本的 `Header.cwd` 布局字段；升级 Yazi 后应重新验证。

从 dotfiles 根目录运行回归测试：

```sh
lua yazi/plugins/local-git-branch.yazi/tests.lua
```

## 本地插件：local-terminal

在当前浏览目录打开临时浮动终端（`keymap.toml` 默认绑定 `!`）：

- 在 `tmux` 内时，以 Yazi 所在 pane 为父宿主，按其宽高的 80%（向下取整，含边框）打开临时交互 shell，并居中于该 pane，而非整个终端；定位计入状态栏和视口偏移。工作目录为 `cx.active.current.cwd`，不改动全局 `scratch` 会话及 `Alt+f` 行为。
- 不在 `tmux` 内时，回退为 Yazi 阻塞全屏交互 shell（退出 shell 后恢复 Yazi）。
- 虚拟/远程目录会弹出提示并拒绝启动；若需退出浮窗，输入 `exit` / `Ctrl+D` 或按 `Esc` / `Ctrl+C` 关闭。

从 dotfiles 根目录运行回归测试：

```sh
lua yazi/plugins/local-terminal.yazi/tests.lua
```
