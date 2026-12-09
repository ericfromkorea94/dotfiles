#!/bin/zsh
# 원본 Bash 설정과 macOS 설정의 동작을 비교한다. 외부 CLI는 실행하지 않는다.
setopt ERR_EXIT NO_UNSET PIPE_FAIL
repo_dir=${0:A:h:h}
fixture_dir=$(mktemp -d)
trap 'rm -rf "$fixture_dir"' EXIT
mkdir -p "$fixture_dir/.config/dotfiles" "$fixture_dir/.acme.sh" "$fixture_dir/bin"
mkdir -p "$fixture_dir/miniconda3/bin" "$fixture_dir/miniconda3/etc/profile.d"
printf '#!/bin/sh\nexit 1\n' > "$fixture_dir/miniconda3/bin/conda"
chmod +x "$fixture_dir/miniconda3/bin/conda"
print 'export DOTFILES_TEST_CONDA_FALLBACK=loaded' > "$fixture_dir/miniconda3/etc/profile.d/conda.sh"
cp "$repo_dir"/mac/*.zsh "$fixture_dir/.config/dotfiles/"
print 'export DOTFILES_TEST_ACME=loaded' > "$fixture_dir/.acme.sh/acme.sh.env"
print 'alias ll="ls -l"; export DOTFILES_TEST_ALIASES=loaded' > "$fixture_dir/.bash_aliases"
print 'export DOTFILES_TEST_LOCAL=loaded; alias codex2="wrong"' > "$fixture_dir/.bashrc.local"
print 'export DOTFILES_TEST_ZSH_LOCAL=loaded' > "$fixture_dir/.zshrc.local"
print 'DOTFILES_TEST_GLOBAL=exported' > "$fixture_dir/.env.global"
# 계정 정보나 사용자 비밀을 읽지 않고 초기화 순서와 자동 export를 검사한다.
HOME="$fixture_dir" ZDOTDIR="$fixture_dir" TERM=xterm-256color /bin/zsh -f <<'ZSH'
setopt ERR_EXIT
pyenv() { print ':'; }
source "$HOME/.config/dotfiles/interactive.zsh"
[[ $HISTSIZE == 1000 && $SAVEHIST == 2000 ]]
[[ -o APPEND_HISTORY && -o HIST_IGNORE_DUPS && -o HIST_IGNORE_SPACE ]]
[[ $DOTFILES_TEST_ACME == loaded && $DOTFILES_TEST_LOCAL == loaded ]]
[[ $DOTFILES_TEST_ZSH_LOCAL == loaded && $DOTFILES_TEST_ALIASES == loaded ]]
[[ $DOTFILES_TEST_CONDA_FALLBACK == loaded ]]
[[ $(/bin/zsh -fc 'print -r -- "$DOTFILES_TEST_GLOBAL"') == exported ]]
[[ $aliases[ll] == 'ls -l' && $aliases[codex2] == 'codex --yolo' ]]
[[ $P4PORT == localhost:1666 && $P4USER == seungwoo.son ]]
[[ $BUN_INSTALL == "$HOME/.bun" && $UE4_ROOT == "$HOME/UnrealEngine_4.26" ]]
[[ $EDITOR == vim && $VISUAL == vim ]]
[[ $ANDROID_HOME == "$HOME/Library/Android/sdk" && $ANDROID_SDK_ROOT == $ANDROID_HOME ]]
[[ $ANDROID_AVD_HOME == "$ANDROID_USER_HOME/avd" ]]
[[ ":$PATH:" == *":$HOME/bin:"* && ":$PATH:" == *":$BUN_INSTALL/bin:"* ]]
[[ ":$PATH:" == *":$ANDROID_HOME/platform-tools:"* ]]
(( $+functions[alert] && $+functions[compdef] && $+functions[complete] ))
[[ $PROMPT == '%B%F{green}%n@%m%f%b:%B%F{blue}%~%f%b%(!.#.$) ' ]]
if (( $+commands[gls] && $+commands[gdircolors] )); then
    [[ $aliases[ls] == 'gls --color=auto' ]]
    [[ :$LS_COLORS: == *':di=01;34:'* ]]
else
    [[ $aliases[ls] == 'ls -G' && $LSCOLORS == Ex* ]]
fi
# 반복 source가 PATH/프롬프트 훅을 중복 추가하지 않아야 한다.
source "$HOME/.config/dotfiles/interactive.zsh"
[[ ${#precmd_functions} == 1 ]]
[[ ${#path} == ${#${(u)path}} ]]
print 'Optional sources, environment, aliases, history, completion, prompt: OK'
ZSH
print 'source "$HOME/.config/dotfiles/environment.zsh"' > "$fixture_dir/.zshenv"
print 'source "$HOME/.config/dotfiles/login.zsh"' > "$fixture_dir/.zprofile"
env -i HOME="$fixture_dir" ZDOTDIR="$fixture_dir" PATH=/usr/bin:/bin /bin/zsh -c \
    '[[ ":$PATH:" == *":$HOME/.local/bin:"* ]]'
env -i HOME="$fixture_dir" ZDOTDIR="$fixture_dir" PATH=/usr/bin:/bin /bin/zsh -lc \
    '[[ $ANDROID_AVD_HOME == "$HOME/.android/avd" && ":$PATH:" == *":$HOME/bin:"* ]]'
print 'Non-interactive PATH and login environment: OK'
# 원본의 모든 활성 alias 이름이 존재하며 OS와 무관한 정의가 동일한지 검사한다.
python3 - "$repo_dir" <<'PY'
import pathlib, re, sys
repo = pathlib.Path(sys.argv[1])
def aliases(path):
    return dict(re.findall(r'^\s*alias\s+(\w+)=[\'"]([^\n]*)[\'"]\s*$', path.read_text(), re.M))
original = aliases(repo / 'bash/.bashrc')
mac_text = (repo / 'mac/interactive.zsh').read_text()
# 값이 인용되지 않은 단일 단어 alias도 비교한다.
mac = aliases(repo / 'mac/interactive.zsh')
mac.update(re.findall(r'^alias (\w+)=(\w+)\s*$', mac_text, re.M))
for name, value in original.items():
    if name == 'alert':
        assert 'alert() {' in mac_text
    elif name == 'ls':
        assert mac[name] == 'ls -G'
    else:
        assert mac.get(name) == value, (name, value, mac.get(name))
print(f'All {len(original)} original aliases accounted for: OK')
installer = (repo / 'install-mac.sh').read_text()
# Linux 패키지를 무심코 삭제하면 실패하도록 macOS 대응 목록을 명시한다.
mapping = {
    'build-essential': 'xcode-select', 'curl': 'curl', 'gh': 'cli/cli/releases',
    'git': 'git', 'libbz2-dev': 'bzip2', 'libffi-dev': 'libffi',
    'liblzma-dev': 'xz', 'libncursesw5-dev': 'ncurses', 'libreadline-dev': 'readline',
    'libsqlite3-dev': 'sqlite', 'libssl-dev': 'openssl@3', 'libxml2-dev': 'libxml2',
    'libxmlsec1-dev': 'libxmlsec1', 'neovim': 'neovim/neovim/releases',
    'stow': 'stow', 'tk-dev': 'tcl-tk@8', 'tmux': 'tmux', 'vim': 'vim',
    'xclip': 'pbcopy/pbpaste', 'xz-utils': 'xz', 'zlib1g-dev': 'zlib',
}
for package in (repo / 'packages.txt').read_text().split():
    assert package in mapping and mapping[package] in installer, package
print(f'All {len(mapping)} Linux packages have macOS equivalents: OK')
PY
