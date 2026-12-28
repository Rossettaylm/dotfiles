#!/usr/bin/env zsh

# ======== 通用环境变量（所有 OS/设备共享） ========

export GITHUB_ACCOUNT_PREFIX="https://github.com/Rossettaylm"
export SCRIPTS_HOME="$HOME/.config/scripts"

export ZSH_HOME="$HOME/.config/zsh"
export ZSH_PLUGINS="$ZSH_HOME/plugins"
export SOFTWARES_HOME="$HOME/Softwares"
export FZF_HOME="$HOME/.config/thirdparty/fzf"

export PATH=$SCRIPTS_HOME:$PATH
export PATH=$HOME/.local/bin:$PATH
export PATH=$PATH:$HOME/.cargo/bin

export EDITOR=nvim

# omp 会话目录（读取 PI_CODING_AGENT_DIR；随 dotfiles 同步，勿删 ~/.config/pi）
export PI_CODING_AGENT_DIR="$HOME/.config/pi"

export STARSHIP_CONFIG=~/.config/starship/starship.toml

# ======== 按 OS 区分 ========
case $(uname) in
  Darwin)
    # --- macOS 通用 ---
    export PATH=$PATH:/opt/homebrew/bin
    export PATH="/opt/homebrew/opt/node@18/bin:$PATH"
    export PATH=$PATH:/opt/homebrew/opt/llvm/bin
    export HOMEBREW_NO_AUTO_UPDATE=1
    export XDG_CONFIG_HOME="$HOME/.config"
    # Homebrew 安装的补全函数
    [ -d /opt/homebrew/share/zsh/site-functions ] && fpath=(/opt/homebrew/share/zsh/site-functions $fpath)

    # 按设备区分
    case $(hostname -s) in
      LYMANYANG-MC1)
        # Java
        export JAVA_HOME="$HOME/Library/Java/JavaVirtualMachines/jbr-17.0.14/Contents/Home"
        export PATH=$JAVA_HOME/bin:$PATH

        # Android
        export ANDROID_HOME=$HOME/Library/Android/sdk
        export PATH=$PATH:$ANDROID_HOME/platform-tools

        # NDK
        export PATH=$HOME/Softwares/ndk_toolchaines_arm64/bin:$PATH

        # yazi
        export PATH=$PATH:$HOME/Softwares/yazi-aarch64-apple-darwin/

        # ohpm (HarmonyOS Package Manager)
        export PATH="$PATH:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin"
        export PATH=$PATH:/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains

        # eigen
        export CPLUS_INCLUDE_PATH=$CPLUS_INCLUDE_PATH:/opt/homebrew/Cellar/eigen/3.4.0.1/include/eigen3

        # galileo
        export PATH=$PATH:$HOME/.galileo/bin/
        ;;
      LYMANYANG-MC0)
        # Android
        export ANDROID_HOME=$HOME/Library/Android/sdk
        export PATH=$PATH:$ANDROID_HOME/platform-tools
        ;;
        # 新 macOS 设备在此添加
      *)
        ;;
    esac
    ;;
  Linux)
    # --- Linux 通用 ---
    export PATH=$PATH:/home/linuxbrew/.linuxbrew/bin
    export PATH=$PATH:/usr/local/mariadb/bin
    # 公式 API、brew 仓库走清华。portable-ruby 和 bottle 在 ghcr.io，
    # 清华的 bottles-portable-ruby 已 404，直连 ghcr.io 会停在最后一两 MB。
    # ARTIFACT_DOMAIN 会把 ghcr.io 换成南大镜像。
    export HOMEBREW_NO_AUTO_UPDATE=1
    export HOMEBREW_API_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles/api"
    export HOMEBREW_ARTIFACT_DOMAIN="https://ghcr.nju.edu.cn"
    export HOMEBREW_BREW_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/brew.git"
    export HOMEBREW_CORE_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/homebrew-core.git"
    # SSH 进来时标记本地是 tmux，让 nvim OSC52 使用 DCS 包裹穿透 tmux
    [ -n "$SSH_TTY" ] && export NVIM_FORCE_TMUX_OSC52=1

    # 按设备区分
    case $(hostname -s) in
      *)
        # 新 Linux 设备在此添加
        ;;
    esac
    ;;
esac

# ======== 可选配置 ========

# proxy
# export http_proxy="http://127.0.0.1:12639"
# export https_proxy="http://127.0.0.1:12639"
# export no_proxy="*.tencent.com|*.oa.com|localhost"
