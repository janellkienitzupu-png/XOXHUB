#!/bin/bash
# Usage: install-notice-model.sh [offline-cache-directory] [destination]
# Pass an empty first argument to download into a custom destination.
set -euo pipefail
umask 077

cache="${1:-}"
dest="${2:-$HOME/Library/Application Support/Tide/NoticeModel}"
archive=llama-b13880-bin-macos-arm64.tar.gz
model=Qwen3-0.6B-Q8_0.gguf
parent="$(dirname "$dest")"
mkdir -p "$parent"
stage="$(mktemp -d "$parent/.notice-model.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT

obtain() {
  local name="$1" url="$2" expected="$3" actual
  if [[ -n "$cache" ]]; then
    # Offline mode never falls back to a network request.
    cp -L "$cache/$name" "$stage/$name"
  else
    /usr/bin/curl --proto '=https' --proto-redir '=https' --fail --location \
      --retry 3 --connect-timeout 20 --output "$stage/$name" "$url"
  fi
  actual="$(/usr/bin/shasum -a 256 < "$stage/$name")"
  if [[ "${actual%% *}" != "$expected" ]]; then
    echo "$name 的 SHA-256 校验失败，安装已停止。" >&2
    exit 1
  fi
}

obtain "$archive" "https://github.com/ggml-org/llama.cpp/releases/download/b13880/$archive" \
  9f245b4069528caf10d583ab8a99d784d5419fbae10915ec8f6af888b120d782
obtain "$model" "https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/23749fefcc72300e3a2ad315e1317431b06b590a/$model" \
  9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031

/usr/bin/tar -xzf "$stage/$archive" -C "$stage"
files=(LICENSE libllama-completion-impl.dylib libllama{,-common}.1.dylib
       libggml{,-base,-blas,-cpu,-metal,-rpc}.1.dylib llama-completion)
for name in "${files[@]}"; do
  # Resolve versioned library symlinks before discarding the upstream tree.
  cp -L "$stage/llama-b13880/$name" "$stage/$name"
done
"$stage/llama-completion" --version

# Only publish verified files. Keep unrelated settings in an existing directory.
mkdir -p "$dest"
for name in "$model" "${files[@]}"; do
  mv -f "$stage/$name" "$dest/$name"
done
echo "已安装本地公告模型至 $dest"
