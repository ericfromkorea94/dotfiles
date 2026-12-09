# .bash_logout의 clear_console에 대응: 최상위 로그인 터미널에서만 화면/스크롤백을 지운다.
if (( SHLVL == 1 )) && [[ -t 1 ]]; then
    printf '\033[H\033[2J\033[3J'
fi
