#!/usr/bin/env bash
# 패키지를 설치하고 dotfiles를 홈 디렉터리에 stow로 연결한다.

# 명령 실패, 정의되지 않은 변수 사용, 파이프 중간 실패가 발생하면 즉시 종료한다.
set -euo pipefail

# 이 스크립트가 있는 디렉터리(저장소 루트)의 절대 경로. 어느 위치에서 실행해도 같은 경로를 사용한다.
repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

# pyenv로 설치할 Python 버전. 3.13처럼 마이너 버전까지만 적으면 그 계열의 최신 패치 버전을 설치한다.
python_versions=(3.10 3.12 3.13)
# 기본 Python으로 지정할 버전. python_versions에 포함된 버전이어야 한다.
python_global=3.12

# 설치할 nvm 버전(릴리스 태그)과, nvm으로 설치할 Node 메이저 버전.
nvm_version=v0.41.0
node_version=24

# Docker로 만들 Linux 컨테이너의 이름과 이미지.
container_name=dev
# 이미지는 Ubuntu 24.04에 git, curl, wget, sudo, gcc, make, jq, ssh 등이 설치된 Microsoft 개발 컨테이너 이미지다.
container_image=mcr.microsoft.com/devcontainers/base:ubuntu-24.04
# 컨테이너 안에 만들 사용자. 셸 설정의 docker son 명령도 같은 이름을 사용한다.
container_user=son
# 컨테이너 안에 추가로 설치할 패키지. 이미지에 이미 있는 패키지는 건너뛴다.
container_packages=(sudo git curl wget ca-certificates vim)

install_packages() {
    # packages.txt에 적힌 패키지를 설치한다. 목록이 비어 있으면 xargs -r이 apt-get을 실행하지 않는다.
    # Python 빌드에 필요한 라이브러리(libssl-dev 등)도 packages.txt에 포함한다.
    sudo apt-get update
    xargs -r sudo apt-get install -y < "$repo_dir/packages.txt"

    # Claude Code와 Codex의 설치 위치(~/.local/bin)를 PATH에 미리 추가한다.
    # PATH에 없으면 Codex 설치 스크립트가 셸 설정 파일에 PATH 설정을 추가하기 때문이다.
    export PATH="$HOME/.local/bin:$PATH"

    # Claude Code를 공식 설치 스크립트로 ~/.local/bin에 설치한다. 이미 설치되어 있으면 건너뛴다.
    if [[ ! -x ~/.local/bin/claude ]]; then
        curl -fsSL https://claude.ai/install.sh | bash
    fi

    # Codex를 공식 설치 스크립트로 ~/.local/bin에 설치한다. npm 없이 실행 파일만 내려받는다. 이미 설치되어 있으면 건너뛴다.
    # CODEX_NON_INTERACTIVE=1이면 "Start Codex now? [y/N]" 같은 확인 질문을 묻지 않고 기본값 N으로 진행한다.
    if [[ ! -x ~/.local/bin/codex ]]; then
        curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh
    fi
   
    # pyenv는 apt 패키지가 없으므로 공식 설치 스크립트로 ~/.pyenv에 설치한다.
    # 설치 스크립트는 ~/.pyenv가 이미 있으면 실패하므로, 디렉터리가 없을 때만 실행한다.
    export PYENV_ROOT="$HOME/.pyenv"
    if [[ ! -d $PYENV_ROOT ]]; then
        curl -fsSL https://pyenv.run | bash
    fi
    # 이 스크립트 안에서 pyenv 명령을 사용할 수 있도록 PATH에 추가한다. 새 셸에서는 .bashrc가 같은 설정을 처리한다.
    export PATH="$PYENV_ROOT/bin:$PATH"

    # python_versions의 각 버전에 해당하는 최신 패치 버전을 확인해 설치한다.
    # -s는 이미 설치된 버전이면 빌드를 건너뛴다.
    local version
    for version in "${python_versions[@]}"; do
        pyenv install -s "$(pyenv latest -k "$version")"
    done

    # python_global에 해당하는 설치된 버전 중 최신 패치 버전을 기본 Python으로 지정한다.
    pyenv global "$(pyenv latest "$python_global")"

    # nvm은 apt 패키지가 없으므로 공식 설치 스크립트로 ~/.nvm에 설치한다. 이미 설치되어 있으면 건너뛴다.
    # PROFILE=/dev/null은 설치 스크립트가 셸 설정 파일을 수정하지 않게 한다. nvm 설정은 .bashrc에 이미 있다.
    export NVM_DIR="$HOME/.nvm"
    if [[ ! -d $NVM_DIR ]]; then
        curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$nvm_version/install.sh" | PROFILE=/dev/null bash
    fi

    # nvm.sh는 정의되지 않은 변수를 사용하므로, nvm을 사용하는 동안 set -u를 해제한다.
    # nvm install은 이미 설치된 버전이면 다시 설치하지 않는다. 처음 설치한 버전은 기본 버전(default)으로 지정된다.
    set +u
    . "$NVM_DIR/nvm.sh"
    nvm install "$node_version"
    set -u

    # Miniconda를 공식 설치 스크립트로 ~/miniconda3에 설치한다. 이미 설치되어 있으면 건너뛴다.
    # -b(batch)는 질문 없이 설치하며, 라이선스에 동의한 것으로 처리한다. -p는 설치 경로다.
    # -b는 셸 설정 파일을 수정하지 않는다. conda 초기화 설정은 .bashrc에 이미 있다.
    local conda_dir="$HOME/miniconda3"
    if [[ ! -x $conda_dir/bin/conda ]]; then
        local conda_installer
        conda_installer=$(mktemp --suffix=.sh)
        curl -fsSL "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-$(uname -m).sh" -o "$conda_installer"
        bash "$conda_installer" -b -p "$conda_dir"
        rm -f "$conda_installer"
    fi

    # 기본 채널(main, r)의 이용 약관(ToS)에 동의한다. 동의하지 않으면 conda install, conda create가 실패한다.
    # 설치 스크립트의 라이선스 동의(-b)와는 별개 절차다. 이미 동의한 상태에서 다시 실행해도 문제없다.
    local channel
    for channel in main r; do
        "$conda_dir/bin/conda" tos accept --override-channels --channel "https://repo.anaconda.com/pkgs/$channel"
    done

    # 새 셸에서 base 환경을 자동으로 활성화하지 않게 한다. 프롬프트에 (base)가 표시되지 않는다.
    # 설정은 ~/.condarc에 저장된다. conda 25.3부터 설정 이름이 auto_activate이고, 그 이전 버전은 auto_activate_base다.
    "$conda_dir/bin/conda" config --set auto_activate false ||
        "$conda_dir/bin/conda" config --set auto_activate_base false
}

install_docker() {
    # Docker Engine을 공식 설치 스크립트로 설치한다. 이미 설치되어 있으면 건너뛴다.
    # 스크립트가 배포판에 맞는 apt 저장소를 등록하고 docker-ce, compose 플러그인 등을 설치한다.
    if ! command -v docker >/dev/null 2>&1; then
        curl -fsSL https://get.docker.com | sudo sh
    fi

    # sudo 없이 docker 명령을 사용할 수 있도록 현재 사용자를 docker 그룹에 추가한다.
    # 그룹 변경은 다시 로그인한 뒤에 적용되므로, 이 스크립트 안에서는 sudo docker를 사용한다.
    sudo usermod -aG docker "$USER"

    # Docker 데몬이 실행 중이 아니면 시작한다. systemd가 없는 환경(WSL 등)에서는 service 명령을 사용한다.
    if ! sudo docker info >/dev/null 2>&1; then
        sudo systemctl enable --now docker 2>/dev/null || sudo service docker start
        # 데몬이 요청을 받을 수 있을 때까지 최대 30초 기다린다.
        local i
        for i in {1..30}; do
            sudo docker info >/dev/null 2>&1 && break
            sleep 1
        done
    fi

    # Linux 컨테이너를 하나 만든다. 같은 이름의 컨테이너가 이미 있으면 건너뛴다.
    # sleep infinity로 컨테이너를 계속 실행 상태로 유지하고, --restart unless-stopped로 재부팅 후에도 다시 시작한다.
    if ! sudo docker container inspect "$container_name" >/dev/null 2>&1; then
        sudo docker run -d --name "$container_name" --hostname "$container_name" \
            --restart unless-stopped "$container_image" sleep infinity
    fi

    # 컨테이너 안에 사용자를 만들고 암호 없이 sudo를 사용할 수 있게 한다. 다시 실행해도 결과가 같다.
    # container_packages 중 설치되지 않은 것이 있을 때만 apt를 실행한다. 컨테이너가 중지되어 있으면 먼저 시작한다.
    sudo docker start "$container_name" >/dev/null
    sudo docker exec -e CONTAINER_USER="$container_user" -e CONTAINER_PACKAGES="${container_packages[*]}" \
        -e DEBIAN_FRONTEND=noninteractive "$container_name" bash -ec '
        id "$CONTAINER_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$CONTAINER_USER"
        dpkg -s $CONTAINER_PACKAGES >/dev/null 2>&1 || { apt-get update && apt-get install -y $CONTAINER_PACKAGES; }
        echo "$CONTAINER_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$CONTAINER_USER"
        chmod 440 "/etc/sudoers.d/$CONTAINER_USER"
    '
}

install_packages
# Docker 컨테이너 안에서 실행한 경우에는 Docker를 설치하지 않는다. 컨테이너 안에서는 Docker 데몬을 시작할 수 없다.
# /.dockerenv는 Docker가 모든 컨테이너에 만드는 파일이다.
in_container=false
if [[ -f /.dockerenv ]]; then
    in_container=true
else
    install_docker
fi

# 기존 bash 설정 파일이 있으면 .bak으로 백업한다. stow는 대상 위치에 일반 파일이 있으면 충돌로 처리하기 때문이다.
# 심볼릭 링크는 이전 실행에서 stow가 만든 것이므로 옮기지 않는다. 다시 실행해도 원본 백업을 덮어쓰지 않는다.
for f in .bashrc .profile .bash_logout; do
    if [[ -f ~/$f && ! -L ~/$f ]]; then
        mv ~/"$f" ~/"$f.bak"
    fi
done
#config 
mkdir -p ~/.config
# 각 패키지 디렉터리의 파일을 $HOME에 심볼릭 링크로 연결한다. --restow는 기존 링크를 지우고 다시 만든다.
stow --dir="$repo_dir" --target="$HOME" --restow bash git nvim tmux vim

# 스크립트는 실행한 셸의 설정을 바꿀 수 없으므로, 새 설정을 적용하는 명령을 안내한다.
# -l(로그인 셸)은 .profile도 다시 읽고, .profile이 .bashrc를 읽는다.
echo "설치가 끝났습니다. 새 설정을 적용하려면 exec bash -l 을 실행하세요."
if [[ $in_container == false ]]; then
    echo "컨테이너 접속: docker son (sudo 없이 사용하려면 다시 로그인하세요.)"
fi
