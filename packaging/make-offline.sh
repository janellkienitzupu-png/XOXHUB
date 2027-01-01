#!/bin/bash
# Usage: ./packaging/make-offline.sh [directory containing the DMG] [verified component cache]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(cd "${1:-$root/dist}" && pwd)"
version="$(plutil -extract CFBundleShortVersionString raw "$root/XOXHUB/Info.plist")"
base="XOXHUB-$version-arm64"
name="$base-offline"
stage="$(mktemp -d "${TMPDIR:-/tmp}/xoxhub-offline.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
folder="$stage/$name"
mkdir -p "$folder/Components"
(cd "$out" && shasum -a 256 -c "$base.dmg.sha256")
cp "$out/$base.dmg" "$out/$base.dmg.sha256" "$folder/"
cp "$root/packaging/install-notice-model.sh" "$folder/Components/"
cp "$root/LICENSE" "$folder/LICENSE-XOXHUB.txt"

component() {
  local name="$1" url="$2"
  if [[ -n "${cache:-}" ]]; then
    cp -L "$cache/$name" "$folder/Components/$name"
  else
    curl --proto '=https' --fail --location --retry 3 --output "$folder/Components/$name" "$url"
  fi
}
cache="${2:-}"
qwen=https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/23749fefcc72300e3a2ad315e1317431b06b590a
archive=llama-b13880-bin-macos-arm64.tar.gz
component "$archive" "https://github.com/ggml-org/llama.cpp/releases/download/b13880/$archive"
component Qwen3-0.6B-Q8_0.gguf "$qwen/Qwen3-0.6B-Q8_0.gguf"
component Qwen-LICENSE "$qwen/LICENSE"
(cd "$folder/Components" && echo '5de36594c10839788a8c589443a8ef9d8b8d17c65a1b5807206ae037fc36c6bd  Qwen-LICENSE' | shasum -a 256 -c -)
# Reuse the installer's pinned checksums and test the bundled engine in isolation.
bash "$folder/Components/install-notice-model.sh" "$folder/Components" "$stage/model"
cp "$stage/model/LICENSE" "$folder/Components/llama-LICENSE"
cat > "$folder/Install-Model.command" <<'COMMAND'
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/Components"
/bin/bash ./install-notice-model.sh "$PWD"
echo '请重新打开 XOXHUB，在偏好设置中确认「公告智能复核」显示「本机 Qwen3」。'
COMMAND
chmod 755 "$folder/Install-Model.command"
cat > "$folder/README.txt" <<EOF
XOXHUB $version  ·  Apple 芯片 Mac  ·  macOS 14 或更新版本

1. 升级前请在 XOXHUB 偏好设置中退出旧版。
2. 打开 $base.dmg，把 XOXHUB 拖到应用程序或原安装位置。
3. 如需本机公告复核，请保留整个解压目录，双击 Install-Model.command。
   这一步会校验随包文件并将模型安装到当前用户的 ~/Library/Application Support/Tide/NoticeModel。
   已有同版模型时可跳过。启动 XOXHUB 后，在偏好设置中查看「公告智能复核」。
4. App 和模型安装完毕后可移除下载的压缩包和解压目录。

本包可离线安装，查询官网、X 和在线账号仍需要联网。模型仅在本机运行。
应用采用本地临时签名，未经 Apple 公证。请先核对 GitHub 发布页的 SHA-256 值。
macOS 安全提示说明 https://support.apple.com/zh-cn/102445

项目源码与使用指南 https://github.com/janellkienitzupu-png/XOXHUB/tree/v$version
XOXHUB 采用 MIT 许可，见 LICENSE-XOXHUB.txt。
Qwen3-0.6B-Q8_0.gguf 为 Qwen 发布的原始权重，见 Components/Qwen-LICENSE。
https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/tree/23749fefcc72300e3a2ad315e1317431b06b590a
llama.cpp 为 ggml 发布的原始运行包，见 Components/llama-LICENSE 和原包内的声明。
https://github.com/ggml-org/llama.cpp/releases/tag/b13880
EOF
(cd "$stage" && /usr/bin/zip -0 -X -q -r "$name.zip" "$name")
mv "$stage/$name.zip" "$out/"
(cd "$out" && shasum -a 256 "$name.zip" > "$name.zip.sha256" && shasum -a 256 -c "$name.zip.sha256")
