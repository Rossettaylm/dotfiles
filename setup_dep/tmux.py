"""Tmux 插件初始化：通过 TPM 安装插件，链接手写配置。"""

import os
import subprocess
from pathlib import Path


def init_tmux(repo_root: Path):
    """通过 TPM 安装 tmux.conf 中声明的插件，并链接手写配置。"""
    tpm_bin = repo_root / "thirdparty" / "tpm" / "bin" / "install_plugins"
    plugins_dir = repo_root / "tmux" / "plugins"
    plugin_configs = [
        ("tmux-which-key", "config.yaml", repo_root / "tmux" / "which-key-config.yaml"),
    ]

    if not tpm_bin.exists():
        raise RuntimeError(f"TPM 未找到: {tpm_bin}，请先执行 git submodule update --init")

    generated = repo_root / "tmux" / "keybinds_generated.conf"
    if not generated.exists():
        subprocess.run(
            ["python3", str(repo_root / "tmux" / "scripts" / "gen_keybinds.py")],
            check=True,
        )

    plugins_dir.mkdir(parents=True, exist_ok=True)
    plugin_path = str(plugins_dir) + "/"

    # TPM 从 tmux 全局环境读插件目录，不读当前进程的环境变量
    subprocess.run(["tmux", "start-server"], check=True)
    subprocess.run(
        ["tmux", "set-environment", "-g", "TMUX_PLUGIN_MANAGER_PATH", plugin_path],
        check=True,
    )

    print("  通过 TPM 安装插件...")
    env = os.environ.copy()
    env["TMUX_PLUGIN_MANAGER_PATH"] = plugin_path
    subprocess.run([str(tpm_bin)], env=env, check=True)

    for plugin_name, config_name, config_src in plugin_configs:
        plugin_dir = plugins_dir / plugin_name
        if not plugin_dir.exists():
            print(f"  警告: 插件 {plugin_name} 未安装")
            continue

        if (plugin_dir / ".gitmodules").exists():
            print(f"  初始化 {plugin_name} 的 submodule...")
            subprocess.run(
                ["git", "submodule", "update", "--init", "--recursive"],
                cwd=plugin_dir, check=True,
            )

        if config_src.exists():
            config_dest = plugin_dir / config_name
            if config_dest.exists() or config_dest.is_symlink():
                config_dest.unlink()
            config_dest.symlink_to(config_src)
            print(f"  {plugin_name}/{config_name} -> {config_src}")
        else:
            print(f"  警告: 配置源文件不存在 {config_src}")
