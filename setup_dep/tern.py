"""Tern 终端配置初始化：将 ~/.config/tern/settings.json 软链到系统配置目录。"""

import os
import platform
import shutil
from pathlib import Path


def _tern_config_dir() -> Path:
    env_dir = os.environ.get("TERN_CONFIG_DIR")
    if env_dir:
        return Path(env_dir)
    system = platform.system()
    if system == "Darwin":
        return Path.home() / "Library" / "Application Support" / "Tern"
    if system == "Windows":
        local_appdata = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
        return Path(local_appdata) / "Tern"
    xdg_config = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(xdg_config) / "tern"


def init_tern(repo_root: Path):
    """将仓库中的 tern/settings.json 软链到 Tern 实际读取的配置目录。"""
    src = (repo_root / "tern" / "settings.json").resolve()
    if not src.exists():
        raise RuntimeError(f"Tern 配置文件未找到: {src}")

    dest_dir = _tern_config_dir()
    dest_dir.mkdir(parents=True, exist_ok=True)
    dest = dest_dir / "settings.json"

    if dest == src:
        print(f"  Tern 配置已在目标位置: {dest}")
    elif dest.is_symlink() and dest.resolve() == src:
        print(f"  Tern 配置软链已就绪: {dest} -> {src}")
    else:
        if dest.exists() or dest.is_symlink():
            backup = dest_dir / "settings.json.bak"
            if backup.exists() or backup.is_symlink():
                backup.unlink()
            dest.rename(backup)
            print(f"  已备份原有配置至: {backup}")

        dest.symlink_to(src)
        print(f"  {dest} -> {src}")

    link_plugins(repo_root, dest_dir)


def link_plugins(repo_root: Path, config_dir: Path):
    """将仓库 tern/plugins/ 下的插件目录软链到 Tern 的 plugins 目录。"""
    src_dir = (repo_root / "tern" / "plugins").resolve()
    if not src_dir.is_dir():
        return

    dest_dir = config_dir / "plugins"
    dest_dir.mkdir(parents=True, exist_ok=True)

    for pkg in sorted(src_dir.iterdir()):
        if not pkg.is_dir() or pkg.name.startswith("."):
            continue
        src = pkg.resolve()
        dest = dest_dir / pkg.name

        legacy = dest_dir / f"{pkg.name}.path"
        if legacy.exists() or legacy.is_symlink():
            legacy_backup = dest_dir / f"{pkg.name}.path.bak"
            if legacy_backup.exists() or legacy_backup.is_symlink():
                legacy_backup.unlink()
            legacy.rename(legacy_backup)
            print(f"  已备份旧插件路径文件至: {legacy_backup}")

        if dest == src:
            continue
        if dest.is_symlink() and dest.resolve() == src:
            print(f"  插件软链已就绪: {dest} -> {src}")
            continue
        if dest.exists() or dest.is_symlink():
            backup = dest_dir / f"{pkg.name}.bak"
            if backup.exists() or backup.is_symlink():
                if backup.is_dir() and not backup.is_symlink():
                    shutil.rmtree(backup)
                else:
                    backup.unlink()
            dest.rename(backup)
            print(f"  已备份原有插件至: {backup}")

        dest.symlink_to(src)
        print(f"  {dest} -> {src}")
