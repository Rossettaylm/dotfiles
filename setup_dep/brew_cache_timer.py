"""Brew 包列表缓存的定时更新。

- macOS: LaunchAgent，每天 06:00
- Linux: crontab，每天 06:00
"""

import os
import platform
import shutil
import subprocess
from pathlib import Path

BREW_CACHE_MARKER = "# brew cache"
LAUNCH_AGENT_LABEL = "com.lyman.brew-cache"


def _script_path(repo_root: Path) -> Path:
    return repo_root / "zsh" / "fzf" / "brew" / "update_brew_cache.py"


def _log_path(repo_root: Path) -> Path:
    return repo_root / ".brew_cache.log"


def _launch_agent_plist(repo_root: Path) -> str:
    script = _script_path(repo_root)
    log = _log_path(repo_root)
    home = Path.home()
    path = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    return f"""\
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>{LAUNCH_AGENT_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/python3</string>
    <string>{script}</string>
  </array>
  <key>WorkingDirectory</key>
  <string>{home}</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>{path}</string>
  </dict>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key><integer>6</integer>
    <key>Minute</key><integer>0</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>{log}</string>
  <key>StandardErrorPath</key>
  <string>{log}</string>
</dict>
</plist>
"""


def _setup_launch_agent(repo_root: Path) -> None:
    plist_path = Path.home() / "Library" / "LaunchAgents" / f"{LAUNCH_AGENT_LABEL}.plist"
    plist_path.parent.mkdir(parents=True, exist_ok=True)
    content = _launch_agent_plist(repo_root)
    domain = f"gui/{os.getuid()}"
    target = f"{domain}/{LAUNCH_AGENT_LABEL}"

    unchanged = plist_path.exists() and plist_path.read_text() == content
    loaded = subprocess.run(
        ["launchctl", "print", target],
        capture_output=True,
        check=False,
    ).returncode == 0
    if unchanged and loaded:
        print("Brew cache LaunchAgent 已存在，跳过")
        return

    if not unchanged:
        plist_path.write_text(content)
        print(f"已写入 {plist_path}")

    if loaded:
        subprocess.run(["launchctl", "bootout", target], capture_output=True, check=False)
    ret = subprocess.run(
        ["launchctl", "bootstrap", domain, str(plist_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    if ret.returncode != 0:
        raise RuntimeError(ret.stderr.strip() or "launchctl bootstrap 失败")
    print("已启用 Brew cache LaunchAgent：每天 06:00")


def _setup_crontab(repo_root: Path) -> None:
    if not shutil.which("crontab"):
        raise RuntimeError("未找到 crontab 命令，无法配置 Brew cache 定时任务")

    script = _script_path(repo_root)
    log = _log_path(repo_root)
    cron_line = f"0 6 * * * python3 {script} >> {log} 2>&1"

    ret = subprocess.run(["crontab", "-l"], capture_output=True, text=True, check=False)
    existing = ret.stdout if ret.returncode == 0 else ""
    if BREW_CACHE_MARKER in existing:
        print("crontab 中已有 Brew cache 定时任务，跳过")
        return

    entry = f"{BREW_CACHE_MARKER}\n{cron_line}"
    new_crontab = f"{existing.rstrip()}\n{entry}\n" if existing.strip() else f"{entry}\n"
    ret = subprocess.run(["crontab", "-"], input=new_crontab, text=True, check=False)
    if ret.returncode != 0:
        raise RuntimeError("设置 crontab 失败")
    print("已添加 Brew cache crontab：每天 06:00")


def setup_brew_cache_timer(repo_root: Path) -> None:
    script = _script_path(repo_root)
    if not script.exists():
        raise RuntimeError(f"Brew cache 脚本不存在: {script}")

    if platform.system() == "Darwin":
        _setup_launch_agent(repo_root)
        return
    _setup_crontab(repo_root)
