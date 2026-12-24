#!/bin/zsh
# macOS용 패키지 설치 및 dotfiles 연결. 실행: zsh ./install-mac.sh
setopt ERR_EXIT NO_UNSET PIPE_FAIL

# Linux에서 전달된 C.UTF-8은 macOS에 없으므로 설치 도구의 로케일을 통일한다.
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
# 설치 도구의 확인 질문을 묻지 않고 각 도구의 기본(추천) 값으로 진행한다.
# Homebrew는 진행(y), Codex는 기본값 N(설치 직후 실행·기존 설치 제거 안 함)을 사용한다.
export NONINTERACTIVE=1 CODEX_NON_INTERACTIVE=1 HOMEBREW_NO_ENV_HINTS=1

repo_dir=${0:A:h}
python_versions=(3.10 3.12 3.13)
python_global=3.12
nvm_version=v0.41.0
node_version=24
# Docker로 만들 Linux 컨테이너의 이름과 이미지(install.sh와 동일).
container_name=dev
# 이미지는 Ubuntu 24.04에 git, curl, wget, sudo, gcc, make, jq, ssh 등이 설치된 Microsoft 개발 컨테이너 이미지다.
container_image=mcr.microsoft.com/devcontainers/base:ubuntu-24.04
# 컨테이너 안에 만들 사용자. 셸 설정의 docker son 명령도 같은 이름을 사용한다.
container_user=son
# 컨테이너 안에 추가로 설치할 패키지. 이미지에 이미 있는 패키지는 건너뛴다.
container_packages=(sudo git curl wget ca-certificates vim)

if [[ $(uname -s) != Darwin ]]; then
    echo '이 스크립트는 macOS 전용입니다.' >&2
    exit 1
fi
if [[ $EUID -eq 0 ]]; then
    echo 'sudo 없이 일반 사용자로 실행하세요.' >&2
    exit 1
fi
case $(uname -m) in
    arm64) brew_bin=/opt/homebrew/bin/brew; conda_arch=arm64 ;;
    x86_64)
        if [[ $(sysctl -in sysctl.proc_translated 2>/dev/null || true) == 1 ]]; then
            echo 'Rosetta 터미널 대신 기본 Apple Silicon 터미널에서 실행하세요.' >&2
            exit 1
        fi
        brew_bin=/usr/local/bin/brew
        conda_arch=x86_64
        ;;
    *) echo '지원하지 않는 CPU입니다.' >&2; exit 1 ;;
esac

# NONINTERACTIVE 모드의 Homebrew는 sudo -n을 사용하므로 필요한 경우에만 암호를 한 번 받아 둔다.
if ! xcode-select -p >/dev/null 2>&1 || { [[ ! -x $brew_bin ]] && ! command -v brew >/dev/null 2>&1; }; then
    sudo -v
    # 설치가 길어져도 sudo 인증이 만료되지 않게 갱신한다.
    while true; do sudo -n true; sleep 50; kill -0 $$ 2>/dev/null || exit; done 2>/dev/null &
    sudo_keepalive_pid=$!
fi

# Command Line Tools는 설치 창 없이 softwareupdate로 설치한다(Homebrew 설치 스크립트와 같은 방식).
if ! xcode-select -p >/dev/null 2>&1; then
    clt_placeholder=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    sudo touch "$clt_placeholder"
    clt_label=$(/usr/sbin/softwareupdate -l 2>/dev/null |
        grep -B 1 -E 'Command Line Tools' |
        awk -F'*' '/^ *\*/ {print $2}' |
        sed -e 's/^ *Label: //' -e 's/^ *//' |
        sort -V | tail -n1 || true)
    if [[ -n $clt_label ]]; then
        sudo /usr/sbin/softwareupdate -i "$clt_label"
        sudo /usr/bin/xcode-select --switch /Library/Developer/CommandLineTools
    fi
    sudo rm -f "$clt_placeholder"
    if ! xcode-select -p >/dev/null 2>&1; then
        xcode-select --install
        echo 'Command Line Tools 설치가 끝나면 이 스크립트를 다시 실행하세요.'
        exit 1
    fi
fi

# 임시 다운로드는 실패한 경우에도 정리한다. BSD mktemp에는 --suffix가 없다.
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"; [[ -z ${sudo_keepalive_pid:-} ]] || kill "$sudo_keepalive_pid" 2>/dev/null || true' EXIT
if [[ ! -x $brew_bin ]]; then
    if command -v brew >/dev/null 2>&1; then
        brew_bin=$(command -v brew)
    else
        curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$tmp_dir/homebrew.sh"
        /bin/bash "$tmp_dir/homebrew.sh"
    fi
fi
eval "$("$brew_bin" shellenv)"
# macOS 기본 curl/vim을 사용하고, 기존 Homebrew 패키지는 재사용한다.
# 설치만을 위해 전체 개발 도구 체인을 업그레이드하지 않는다.
packages=(coreutils git stow tmux pyenv openssl@3 readline sqlite xz zlib tcl-tk@8 libb2 zstd pkgconf bzip2 libffi ncurses libxml2 libxmlsec1)
missing_packages=()
for package in "${packages[@]}"; do
    if ! brew list --versions "$package" >/dev/null 2>&1; then
        missing_packages+=("$package")
    fi
done
if [[ ${#missing_packages[@]} -gt 0 ]]; then
    HOMEBREW_NO_INSTALL_UPGRADE=1 brew install "${missing_packages[@]}"
fi
# xclip 대신 macOS 기본 pbcopy/pbpaste 및 Neovim의 macOS clipboard provider를 사용한다.

export PATH="$HOME/.local/bin:$PATH"
mkdir -p "$HOME/.local/bin" "$HOME/.local/share"
# 구형 macOS에서 Homebrew의 대규모 소스 빌드를 피하도록 공식 배포 바이너리를 사용한다.
if ! command -v gh >/dev/null 2>&1; then
    curl -fsSL https://api.github.com/repos/cli/cli/releases/latest -o "$tmp_dir/gh-release.json"
    gh_tag=$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tag_name"])' "$tmp_dir/gh-release.json")
    gh_arch=arm64
    [[ $conda_arch != x86_64 ]] || gh_arch=amd64
    gh_archive="gh_${gh_tag#v}_macOS_${gh_arch}"
    curl -fsSL "https://github.com/cli/cli/releases/download/$gh_tag/$gh_archive.zip" -o "$tmp_dir/gh.zip"
    unzip -q "$tmp_dir/gh.zip" -d "$tmp_dir/gh"
    install -m 755 "$tmp_dir/gh/$gh_archive/bin/gh" "$HOME/.local/bin/gh"
fi
if ! command -v nvim >/dev/null 2>&1; then
    nvim_arch=arm64
    [[ $conda_arch != x86_64 ]] || nvim_arch=x86_64
    curl -fsSL "https://github.com/neovim/neovim/releases/latest/download/nvim-macos-$nvim_arch.tar.gz" -o "$tmp_dir/nvim.tar.gz"
    tar -xzf "$tmp_dir/nvim.tar.gz" -C "$tmp_dir"
    # 바이너리와 함께 runtime 파일도 보존한다.
    mkdir -p "$HOME/.local/share/nvim-macos"
    cp -R "$tmp_dir/nvim-macos-$nvim_arch/." "$HOME/.local/share/nvim-macos/"
    ln -s "$HOME/.local/share/nvim-macos/bin/nvim" "$HOME/.local/bin/nvim"
fi

export PYENV_ROOT="$HOME/.pyenv"
for version in "${python_versions[@]}"; do
    # 오래된 pyenv의 Python 3.10 정의도 설치된 OpenSSL 3을 사용하게 한다.
    PYTHON_BUILD_HOMEBREW_OPENSSL_FORMULA=openssl@3 \
        pyenv install -s "$(pyenv latest -k "$version")"
done
pyenv global "$(pyenv latest "$python_global")"

export NVM_DIR="$HOME/.nvm"
if [[ ! -s $NVM_DIR/nvm.sh ]]; then
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$nvm_version/install.sh" -o "$tmp_dir/nvm.sh"
    PROFILE=/dev/null /bin/bash "$tmp_dir/nvm.sh"
fi
unsetopt NO_UNSET
source "$NVM_DIR/nvm.sh"
nvm install "$node_version"
nvm alias default "$node_version"
setopt NO_UNSET

# Node 전환 후에도 CLI가 PATH에 있는지 확인한다.
if [[ ! -x $HOME/.local/bin/claude ]]; then
    curl -fsSL https://claude.ai/install.sh -o "$tmp_dir/claude.sh"
    /bin/bash "$tmp_dir/claude.sh"
fi
if ! command -v codex >/dev/null 2>&1; then
    curl -fsSL https://chatgpt.com/codex/install.sh -o "$tmp_dir/codex.sh"
    sh "$tmp_dir/codex.sh"
fi

conda_dir="$HOME/miniconda3"
if [[ ! -x $conda_dir/bin/conda ]]; then
    conda_installer="Miniconda3-latest-MacOSX-$conda_arch.sh"
    # Intel Mac용 마지막 릴리스. https://formulae.brew.sh/cask/miniconda
    if [[ $conda_arch == x86_64 ]]; then
        conda_installer=Miniconda3-py313_25.7.0-2-MacOSX-x86_64.sh
    fi
    curl -fsSL "https://repo.anaconda.com/miniconda/$conda_installer" -o "$tmp_dir/miniconda.sh"
    # 기존 install.sh와 동일하게 batch 설치 및 기본 채널 이용 약관 동의를 수행한다.
    /bin/bash "$tmp_dir/miniconda.sh" -b -p "$conda_dir"
fi
for channel in main r; do
    "$conda_dir/bin/conda" tos accept --override-channels --channel "https://repo.anaconda.com/pkgs/$channel"
done
"$conda_dir/bin/conda" config --set auto_activate false ||
    "$conda_dir/bin/conda" config --set auto_activate_base false

# Docker Desktop을 Homebrew cask로 설치하고 Linux 컨테이너를 하나 만든다. docker CLI도 Docker Desktop에 포함되어 있다.
if [[ ! -d /Applications/Docker.app ]]; then
    brew install --cask docker-desktop
fi
# 첫 실행 전에는 docker CLI가 PATH에 연결되어 있지 않을 수 있으므로 앱에 포함된 CLI 경로를 추가한다.
export PATH="$PATH:/Applications/Docker.app/Contents/Resources/bin"
if ! docker info >/dev/null 2>&1; then
    # Docker Desktop 창을 연다. 처음 실행할 때는 창에서 약관 동의 등 초기 설정을 직접 진행해야 한다.
    open -a Docker
    echo 'Docker Desktop이 시작될 때까지 기다립니다. 창에 초기 설정이 표시되면 진행하세요. (최대 10분)'
    for (( wait_count=0; wait_count<600; wait_count++ )); do
        ! docker info >/dev/null 2>&1 || break
        sleep 1
    done
    if ! docker info >/dev/null 2>&1; then
        echo 'Docker Desktop이 시작되지 않았습니다. 초기 설정을 마친 뒤 이 스크립트를 다시 실행하세요.' >&2
        exit 1
    fi
fi
# 같은 이름의 컨테이너가 이미 있으면 건너뛴다. sleep infinity로 컨테이너를 실행 상태로 유지한다.
if ! docker container inspect "$container_name" >/dev/null 2>&1; then
    docker run -d --name "$container_name" --hostname "$container_name" \
        --restart unless-stopped "$container_image" sleep infinity
fi
# 컨테이너 안에 사용자를 만들고 암호 없이 sudo를 사용할 수 있게 한다. 다시 실행해도 결과가 같다.
# container_packages 중 설치되지 않은 것이 있을 때만 apt를 실행한다. 컨테이너가 중지되어 있으면 먼저 시작한다.
docker start "$container_name" >/dev/null
docker exec -e CONTAINER_USER="$container_user" -e CONTAINER_PACKAGES="${container_packages[*]}" \
    -e DEBIAN_FRONTEND=noninteractive "$container_name" bash -ec '
    id "$CONTAINER_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$CONTAINER_USER"
    dpkg -s $CONTAINER_PACKAGES >/dev/null 2>&1 || { apt-get update && apt-get install -y $CONTAINER_PACKAGES; }
    echo "$CONTAINER_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$CONTAINER_USER"
    chmod 440 "/etc/sudoers.d/$CONTAINER_USER"
'

# 충돌 파일은 번호가 붙은 백업으로 보존한다. 기존 백업을 덮어쓰지 않는다.
backup_file() {
    # zsh의 path는 PATH와 연결된 예약 배열이므로 변수명으로 사용하지 않는다.
    local target_path=$1 backup index=0
    backup="$target_path.bak"
    while [[ -e $backup || -L $backup ]]; do
        index=$((index + 1))
        backup="$target_path.bak.$index"
    done
    mv "$target_path" "$backup"
    printf '백업: %s\n' "$backup"
}
for relative in .tmux.conf .vimrc .config/nvim/init.vim; do
    target="$HOME/$relative"
    if [[ -e $target || -L $target ]]; then
        # stow는 부모 디렉터리 전체를 링크할 수도 있다. 실제 파일이 같으면 보존한다.
        case "$relative" in
            .tmux.conf) source_file="$repo_dir/tmux/$relative" ;;
            .vimrc) source_file="$repo_dir/vim/$relative" ;;
            *) source_file="$repo_dir/nvim/$relative" ;;
        esac
        if [[ ! $target -ef $source_file ]]; then
            backup_file "$target"
        fi
    fi
done
mkdir -p "$HOME/.config" "$HOME/.local/share/nvim/undo" \
    "$HOME/.local/share/nvim/swap" "$HOME/.local/share/nvim/backup" \
    "$HOME/.vim/undo" "$HOME/.vim/swap" "$HOME/.vim/backup"
stow --dir="$repo_dir" --target="$HOME" --restow nvim tmux vim

# 원본 Git 설정을 include하고 Linux 전용 /usr/bin/gh 경로를 재정의한다.
# 기존 .gitconfig(링크 포함)는 내용이 다를 때만 백업한다.
git config --file "$tmp_dir/gitconfig" include.path "$repo_dir/git/.gitconfig"
for host in github.com gist.github.com; do
    git config --file "$tmp_dir/gitconfig" --add "credential.https://$host.helper" ''
    git config --file "$tmp_dir/gitconfig" --add "credential.https://$host.helper" '!gh auth git-credential'
done
if ! cmp -s "$tmp_dir/gitconfig" "$HOME/.gitconfig"; then
    if [[ -e $HOME/.gitconfig || -L $HOME/.gitconfig ]]; then
        backup_file "$HOME/.gitconfig"
    fi
    cp "$tmp_dir/gitconfig" "$HOME/.gitconfig"
fi

# Linux 전용 경로가 포함된 bash 설정 대신 zsh용 초기화 파일을 사용한다.
# 기존 .zshrc는 보존하고 source 한 줄만 추가한다.
mkdir -p "$HOME/.config/dotfiles"
{
    printf 'eval "$(%q shellenv)"\n' "$brew_bin"
    cat "$repo_dir/mac/interactive.zsh"
} > "$HOME/.config/dotfiles/mac.zsh"
# zsh는 비대화형/로그인/대화형/로그아웃 설정 파일을 구분한다.
for config in environment login logout; do
    cp "$repo_dir/mac/$config.zsh" "$HOME/.config/dotfiles/$config.zsh"
done
startup_files=(.zshenv .zprofile .zshrc .zlogout)
config_files=(environment login mac logout)
mkdir -p "${ZDOTDIR:-$HOME}"
for (( config_index=1; config_index<=${#startup_files}; config_index++ )); do
    startup_file="${ZDOTDIR:-$HOME}/${startup_files[$config_index]}"
    source_line="source \"\$HOME/.config/dotfiles/${config_files[$config_index]}.zsh\""
    if ! grep -Fqx "$source_line" "$startup_file" 2>/dev/null; then
        if [[ -e $startup_file ]]; then
            backup_path="$startup_file.bak"
            index=0
            while [[ -e $backup_path || -L $backup_path ]]; do
                index=$((index + 1))
                backup_path="$startup_file.bak.$index"
            done
            cp -p "$startup_file" "$backup_path"
        fi
        printf '\n%s\n' "$source_line" >> "$startup_file"
    fi
done

echo '설치가 끝났습니다. 새 설정을 적용하려면 exec zsh -l 을 실행하세요.'
echo '컨테이너 접속: docker son'
