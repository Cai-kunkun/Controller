#!/usr/bin/env bash
# Controller Flutter 交互式编译脚本（macOS / Linux）
# 用法：在项目根目录执行 ./build.sh 或 bash build.sh
# 逐项询问编译目标 y/n，确认后调用 Flutter SDK 执行构建。
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || { echo "[错误] 无法进入脚本所在目录。"; exit 1; }

if [ ! -f "pubspec.yaml" ] || [ ! -d "lib" ]; then
  echo "[错误] 当前目录不是 Flutter 项目根目录，未找到 pubspec.yaml 或 lib/。"
  exit 1
fi

# ---- 查找 Flutter ----
FLUTTER=""
if [ -n "${FLUTTER_BIN:-}" ] && [ -x "${FLUTTER_BIN}" ]; then
  FLUTTER="${FLUTTER_BIN}"
elif [ -n "${FLUTTER_ROOT:-}" ] && [ -x "${FLUTTER_ROOT}/bin/flutter" ]; then
  FLUTTER="${FLUTTER_ROOT}/bin/flutter"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(command -v flutter)"
else
  echo "[错误] 未找到 Flutter。请将 flutter 加入 PATH，或设置 FLUTTER_ROOT / FLUTTER_BIN 环境变量。"
  exit 1
fi

OS="$(uname -s 2>/dev/null || echo unknown)"

# ---- 交互询问：y/n ----
ask_yes_no() {
  question="$1"
  default="${2:-n}"
  while true; do
    if [ "$default" = "y" ]; then
      printf "  %s (Y/n): " "$question"
    else
      printf "  %s (y/N): " "$question"
    fi
    if ! IFS= read -r answer; then
      echo
      if [ "$default" = "y" ]; then return 0; else return 1; fi
    fi
    answer="$(printf '%s' "$answer" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    lower="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    case "$lower" in
      y|yes|是) return 0 ;;
      n|no|否) return 1 ;;
      "")
        if [ "$default" = "y" ]; then return 0; else return 1; fi
        ;;
      *)
        echo "  请输入 y 或 n。"
        ;;
    esac
  done
}

run_flutter() {
  echo
  echo "> \"$FLUTTER\" $*"
  "$FLUTTER" "$@"
}

target_title() {
  case "$1" in
    windows) echo "Windows 桌面应用" ;;
    macos) echo "macOS 桌面应用" ;;
    ios) echo "iOS 应用（不签名）" ;;
    linux) echo "Linux 桌面应用" ;;
    web) echo "Web 版本" ;;
    apk) echo "Android APK" ;;
  esac
}

target_output() {
  case "$1" in
    windows) echo "build/windows/x64/runner/Release" ;;
    macos) echo "build/macos/Build/Products/Release" ;;
    ios) echo "build/ios/iphoneos/Runner.app" ;;
    linux) echo "build/linux/x64/release/bundle" ;;
    web) echo "build/web" ;;
    apk) echo "build/app/outputs/flutter-apk/app-release.apk" ;;
  esac
}

build_target() {
  case "$1" in
    windows) run_flutter build windows --release --no-pub ;;
    macos) run_flutter build macos --release --no-pub ;;
    ios) run_flutter build ios --release --no-codesign --no-pub ;;
    linux) run_flutter build linux --release --no-pub ;;
    web) run_flutter build web --release --no-pub ;;
    apk) run_flutter build apk --release --no-pub ;;
    *) echo "[错误] 未知的编译目标: $1"; return 1 ;;
  esac
}

echo "============================================================"
echo "  Controller Flutter 交互式编译脚本"
echo "============================================================"
echo "项目目录 : $SCRIPT_DIR"
echo "Flutter  : $FLUTTER"
echo "宿主平台 : $OS"
echo
echo "请回答下面的编译选项：输入 y 编译，n 跳过。"

SELECTED=""

# 根据宿主平台列出可编译目标
case "$OS" in
  Darwin)
    TOTAL=4
    echo
    echo "[1/$TOTAL] macOS 桌面应用"
    echo "      命令: flutter build macos --release --no-pub"
    ask_yes_no "  是否编译 macOS 桌面应用？" n && SELECTED="$SELECTED macos"
    echo
    echo "[2/$TOTAL] iOS 应用（不签名）"
    echo "      命令: flutter build ios --release --no-codesign --no-pub"
    ask_yes_no "  是否编译 iOS 应用（不签名）？" n && SELECTED="$SELECTED ios"
    echo
    echo "[3/$TOTAL] Web 版本"
    echo "      命令: flutter build web --release --no-pub"
    ask_yes_no "  是否编译 Web 版本？" n && SELECTED="$SELECTED web"
    echo
    echo "[4/$TOTAL] Android APK"
    echo "      命令: flutter build apk --release --no-pub"
    ask_yes_no "  是否编译 Android APK？" n && SELECTED="$SELECTED apk"
    ;;
  Linux)
    TOTAL=3
    echo
    echo "[1/$TOTAL] Linux 桌面应用"
    echo "      命令: flutter build linux --release --no-pub"
    ask_yes_no "  是否编译 Linux 桌面应用？" n && SELECTED="$SELECTED linux"
    echo
    echo "[2/$TOTAL] Web 版本"
    echo "      命令: flutter build web --release --no-pub"
    ask_yes_no "  是否编译 Web 版本？" n && SELECTED="$SELECTED web"
    echo
    echo "[3/$TOTAL] Android APK"
    echo "      命令: flutter build apk --release --no-pub"
    ask_yes_no "  是否编译 Android APK？" n && SELECTED="$SELECTED apk"
    ;;
  *)
    echo
    echo "[1/1] Web 版本"
    echo "      命令: flutter build web --release --no-pub"
    ask_yes_no "  是否编译 Web 版本？" n && SELECTED="$SELECTED web"
    ;;
esac

echo
if [ -z "$SELECTED" ]; then
  echo "未选择任何编译目标，已退出。"
  exit 0
fi

echo "即将编译以下目标："
for key in $SELECTED; do
  echo "  - $(target_title "$key")"
done

if ! ask_yes_no "确认开始编译？" y; then
  echo "已取消编译。"
  exit 0
fi

# ---- 同步依赖；后续构建统一带 --no-pub ----
echo
echo "同步依赖: flutter pub get"
if ! run_flutter pub get; then
  echo "[错误] flutter pub get 失败，已中止。"
  exit 1
fi

OKCOUNT=0
FAILCOUNT=0
for key in $SELECTED; do
  title="$(target_title "$key")"
  echo
  echo "------------------------------------------------------------"
  echo "开始编译: $title"
  echo "------------------------------------------------------------"
  if build_target "$key"; then
    OKCOUNT=$((OKCOUNT + 1))
    echo "[成功] $title"
    out="$(target_output "$key")"
    if [ -e "$out" ]; then
      echo "       产物位置: $SCRIPT_DIR/$out"
    fi
  else
    FAILCOUNT=$((FAILCOUNT + 1))
    echo "[失败] $title"
  fi
done

echo
echo "==================== 编译结果 ===================="
echo "共 $((OKCOUNT + FAILCOUNT)) 个目标，成功 $OKCOUNT 个，失败 $FAILCOUNT 个。"
if [ "$FAILCOUNT" -gt 0 ]; then
  exit 1
fi
exit 0
