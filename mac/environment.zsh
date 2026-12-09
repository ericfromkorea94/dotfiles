# .bashrc의 대화형 가드 앞 PATH 설정: zsh -c / SSH 명령에도 적용한다.
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
