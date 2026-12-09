# .profile의 개인 실행 파일 및 Android 환경을 macOS 경로로 옮긴다.
typeset -U path
[[ ! -d "$HOME/bin" ]] || path=("$HOME/bin" $path)
[[ ! -d "$HOME/.local/bin" ]] || path=("$HOME/.local/bin" $path)
export PATH
# 이미 지정한 SDK를 존중하고, macOS 기본 Android Studio 위치를 사용한다.
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$HOME/.android}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME:-$ANDROID_USER_HOME/avd}"
