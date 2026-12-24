# .bashrc/.profile의 기능을 zsh 문법으로 유지한다.
source "$HOME/.config/dotfiles/environment.zsh"
source "$HOME/.config/dotfiles/login.zsh"
typeset -U path
# macOS SDK의 구형 libxml2 대신 설치한 개발 헤더/라이브러리를 찾게 한다.
if [[ -n ${HOMEBREW_PREFIX-} && -d "$HOMEBREW_PREFIX/opt/libxml2/lib/pkgconfig" ]]; then
    case ":${PKG_CONFIG_PATH-}:" in
        *":$HOMEBREW_PREFIX/opt/libxml2/lib/pkgconfig:"*) ;;
        *) export PKG_CONFIG_PATH="$HOMEBREW_PREFIX/opt/libxml2/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" ;;
    esac
fi
HISTSIZE=1000
SAVEHIST=2000
HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"
setopt APPEND_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE
# 창 크기 갱신은 zsh가 SIGWINCH를 받아 자동 처리한다.
if (( $+commands[lesspipe] )); then
    eval "$(SHELL=/bin/sh lesspipe)"
fi
if [[ $TERM == xterm-color || $TERM == *-256color ]] ||
    { [[ -n ${force_color_prompt-} ]] && tput setaf 1 >/dev/null 2>&1; }; then
    PROMPT='%B%F{39}%n@%m%f%b:%B%F{blue}%~%f%b%(!.#.$) '
else
    PROMPT='%n@%m:%~%(!.#.$) '
fi
# Bash의 프롬프트에 포함된 터미널 제목 갱신을 precmd 훅으로 옮긴다.
_dotfiles_terminal_title() {
    case "$TERM" in
        xterm*|rxvt*) print -Pn '\e]0;%n@%m: %~\a' ;;
    esac
}
autoload -Uz add-zsh-hook
add-zsh-hook -d precmd _dotfiles_terminal_title
add-zsh-hook precmd _dotfiles_terminal_title
export CLICOLOR=1
# Linux와 동일한 GNU ls/dircolors 사용 (brew install coreutils).
if (( $+commands[gls] && $+commands[gdircolors] )); then
    if [[ -r "$HOME/.dircolors" ]]; then
        eval "$(gdircolors -b "$HOME/.dircolors")"
    else
        eval "$(gdircolors -b)"
    fi
    alias ls='gls --color=auto'
else
    # GNU 도구가 없는 경우에도 디렉터리에 굵은 파랑을 사용한다.
    export LSCOLORS='ExGxFxdxCxegedabagacad'
    alias ls='ls -G'
fi
alias grep='grep --color=auto'
alias fgrep='fgrep --color=auto'
alias egrep='egrep --color=auto'

alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'

# notify-send 대신 macOS 알림을 사용한다. 명령 문자열을 AppleScript 코드에 삽입하지 않는다.
alert() {
    local last_status=$? last_command notification_title
    last_command=$(fc -ln -1 2>/dev/null)
    last_command=$(print -r -- "$last_command" | sed -E 's/[;&|][[:space:]]*alert[[:space:]]*$//')
    notification_title="Command finished (exit $last_status)"
    /usr/bin/osascript - "$last_command" "$notification_title" <<'APPLESCRIPT'
on run argv
    display notification (item 1 of argv) with title (item 2 of argv)
end run
APPLESCRIPT
}
# 기존 사용자 파일도 읽고 zsh 전용 파일을 마지막에 적용한다.
[[ ! -f "$HOME/.bash_aliases" ]] || source "$HOME/.bash_aliases"
[[ ! -f "$HOME/.zsh_aliases" ]] || source "$HOME/.zsh_aliases"
autoload -Uz compinit bashcompinit
(( $+functions[compdef] )) || compinit
# nvm이 제공하는 completion 파일의 complete/compgen을 zsh에서 지원한다.
(( $+functions[complete] )) || bashcompinit
# MySQL의 OpenSSL이 pyenv/Conda의 OpenSSL을 덮어쓰지 않도록 보조 경로로 옮긴다.
if [[ ${DYLD_LIBRARY_PATH-} == */usr/local/mysql*/lib* ]]; then
    typeset -a _dotfiles_dyld_paths _dotfiles_mysql_paths
    _dotfiles_dyld_paths=( ${(@s/:/)DYLD_LIBRARY_PATH} )
    _dotfiles_mysql_paths=( ${(@M)_dotfiles_dyld_paths:#/usr/local/mysql*/lib} )
    _dotfiles_dyld_paths=( ${(@)_dotfiles_dyld_paths:#/usr/local/mysql*/lib} )
    export DYLD_FALLBACK_LIBRARY_PATH="${DYLD_FALLBACK_LIBRARY_PATH:-$HOME/lib:/usr/local/lib:/usr/lib}:${(j/:/)_dotfiles_mysql_paths}"
    if (( ${#_dotfiles_dyld_paths} )); then
        export DYLD_LIBRARY_PATH="${(j/:/)_dotfiles_dyld_paths}"
    else
        unset DYLD_LIBRARY_PATH
    fi
    unset _dotfiles_dyld_paths _dotfiles_mysql_paths
fi
if _dotfiles_conda_setup=$("$HOME/miniconda3/bin/conda" shell.zsh hook 2>/dev/null); then
    eval "$_dotfiles_conda_setup"
elif [[ -f "$HOME/miniconda3/etc/profile.d/conda.sh" ]]; then
    source "$HOME/miniconda3/etc/profile.d/conda.sh"
else
    path=("$HOME/miniconda3/bin" $path)
fi
unset _dotfiles_conda_setup
export PYENV_ROOT="$HOME/.pyenv"
[[ ! -d "$PYENV_ROOT/bin" ]] || path=("$PYENV_ROOT/bin" $path)
eval "$(pyenv init - zsh)"
[[ ! -f "$HOME/.acme.sh/acme.sh.env" ]] || source "$HOME/.acme.sh/acme.sh.env"
export BUN_INSTALL="$HOME/.bun"
path=("$BUN_INSTALL/bin" $path)
export NVM_DIR="$HOME/.nvm"
[[ -s "$NVM_DIR/nvm.sh" ]] && source "$NVM_DIR/nvm.sh"
[[ ! -s "$NVM_DIR/bash_completion" ]] || source "$NVM_DIR/bash_completion"
alias ta='tmux attach -t'
alias tls='tmux ls'
alias tn='tmux new -s'
alias tk='tmux kill-session -t'
alias tm=tmux
alias claude2='claude --dangerously-skip-permissions'
alias claude3='claude --dangerously-skip-permissions --continue'
alias cluade2='claude --dangerously-skip-permissions'
alias cluade3='claude --dangerously-skip-permissions --continue'
alias claude4='CLAUDE_CONFIG_DIR=~/.claude-soln-dee claude --dangerously-skip-permissions'

# .bashrc.local 다음에 .zshrc.local을 읽는다. Bash 전용 문법은 zsh용 파일로 옮긴다.
[[ ! -f "$HOME/.bashrc.local" ]] || source "$HOME/.bashrc.local"
[[ ! -f "$HOME/.zshrc.local" ]] || source "$HOME/.zshrc.local"
export EDITOR=vim
export VISUAL=vim
if [[ -f "$HOME/.env.global" ]]; then
    setopt ALLEXPORT
    source "$HOME/.env.global"
    unsetopt ALLEXPORT
fi
export P4PORT=localhost:1666
export P4USER=seungwoo.son
export UE4_ROOT="$HOME/UnrealEngine_4.26"
# 원본의 .profile/.bashrc에서 갈라졌던 SDK와 PATH를 동일한 macOS 경로로 맞춘다.
source "$HOME/.config/dotfiles/login.zsh"
path=("$ANDROID_HOME/cmdline-tools/latest/bin" "$ANDROID_HOME/platform-tools" $path)
export PATH

alias vi=nvim
alias hermes2='hermes --yolo'
alias codex2='codex --yolo'
alias codex3='codex --yolo resume --last'

# "docker son"을 입력하면 dev 컨테이너에 son 사용자로 접속한다. 그 밖의 docker 명령은 그대로 실행한다.
# docker exec는 TERM을 xterm으로 지정해 프롬프트 색상이 적용되지 않으므로 xterm-256color를 전달한다.
# alias 이름에는 공백을 넣을 수 없으므로 docker를 함수로 정의한다. 컨테이너와 사용자는 설치 스크립트가 만든다.
docker() {
    if [[ ${1:-} == son ]]; then
        command docker exec -it -e TERM=xterm-256color -u son -w /home/son dev bash
    else
        command docker "$@"
    fi
}
alias claude='claude --remote-control'
