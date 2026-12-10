#!/bin/bash
#
# 在 macOS 上安装 AirPlay 接收器 UxPlay（源码编译）。
#
# 用法：
#   bash scripts/install-uxplay.sh
#
# 说明：
# * 需要输入一次登录密码（Homebrew 要写入 /opt/homebrew）。
# * 使用清华镜像下载 Homebrew 与依赖，国内网络更稳。
# * 依赖约 700 MB–1 GB，首次安装可能需要 10–30 分钟。
# * UxPlay 是 GPLv3 的开源 AirPlay 接收器，包含逆向实现的 FairPlay 解密；
#   仅供个人使用，iOS 大版本升级后可能失效。
#
set -euo pipefail

echo "==> AirPlay 接收器（UxPlay）安装脚本"
echo

ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" ]]; then
    BREW_PREFIX="/opt/homebrew"
else
    BREW_PREFIX="/usr/local"
fi
echo "    架构: $ARCH    Homebrew 前缀: $BREW_PREFIX"

# ---------------------------------------------------------------- Homebrew
if ! command -v brew >/dev/null 2>&1 && [[ ! -x "$BREW_PREFIX/bin/brew" ]]; then
    echo
    echo "==> 安装 Homebrew（清华镜像）"
    sudo mkdir -p "$BREW_PREFIX"
    sudo chown -R "$(whoami)" "$BREW_PREFIX"
    git clone --depth=1 https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/brew.git "$BREW_PREFIX"
fi

if [[ -x "$BREW_PREFIX/bin/brew" ]]; then
    eval "$("$BREW_PREFIX/bin/brew" shellenv)"
fi

if ! command -v brew >/dev/null 2>&1; then
    echo "Homebrew 安装失败，请把上面的输出发给我。" >&2
    exit 1
fi

# 国内镜像，避免 GitHub 下载超时
export HOMEBREW_API_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles/api"
export HOMEBREW_BOTTLE_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles"
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ANALYTICS=1

echo
echo "==> 安装依赖（cmake / openssl / libplist / GStreamer）"
brew install cmake pkg-config openssl@3 libplist \
    gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav

# ---------------------------------------------------------------- UxPlay
RECEIVER_DIR="$HOME/AirPlayReceiver"
SOURCE_DIR="$RECEIVER_DIR/UxPlay"
INSTALL_DIR="$RECEIVER_DIR/uxplay"

mkdir -p "$RECEIVER_DIR"

if [[ -d "$SOURCE_DIR/.git" ]]; then
    echo "==> 更新 UxPlay 源码"
    git -C "$SOURCE_DIR" fetch --depth=1 origin master
    git -C "$SOURCE_DIR" reset --hard origin/master
else
    echo "==> 下载 UxPlay 源码"
    git clone --depth=1 https://github.com/FDH2/UxPlay.git "$SOURCE_DIR"
fi

echo "==> 编译 UxPlay"
cd "$SOURCE_DIR"
rm -rf build
mkdir -p build
cd build

OPENSSL_PREFIX="$(brew --prefix openssl@3)"
LIBPLIST_PREFIX="$(brew --prefix libplist)"
GSTREAMER_PREFIX="$(brew --prefix gstreamer)"

cmake .. \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$INSTALL_DIR" \
    -DOPENSSL_ROOT_DIR="$OPENSSL_PREFIX" \
    -DCMAKE_PREFIX_PATH="$OPENSSL_PREFIX;$LIBPLIST_PREFIX;$GSTREAMER_PREFIX" \
    -DNO_MARCH_NATIVE=1

make -j"$(sysctl -n hw.ncpu)"
make install

# ---------------------------------------------------------------- 启动脚本
GST_PLUGIN_DIR="$(brew --prefix)/lib/gstreamer-1.0"
cat > "$RECEIVER_DIR/run-uxplay.sh" <<WRAPPER
#!/bin/bash
export GST_PLUGIN_PATH="$GST_PLUGIN_DIR"
export PATH="$BREW_PREFIX/bin:/usr/bin:/bin:/usr/sbin:/sbin"
exec "$INSTALL_DIR/bin/uxplay" "\$@"
WRAPPER
chmod +x "$RECEIVER_DIR/run-uxplay.sh"

echo
echo "==> 完成"
echo
echo "    UxPlay:  $INSTALL_DIR/bin/uxplay"
echo "    启动:    $RECEIVER_DIR/run-uxplay.sh"
echo
echo "下一步："
echo "  1. 运行  $RECEIVER_DIR/run-uxplay.sh"
echo "  2. iPhone 控制中心 → 屏幕镜像 → 选择这台 Mac"
echo "  3. 屏幕上会出现 UxPlay 的投屏窗口（手机照常玩，电脑照常用）"
echo
