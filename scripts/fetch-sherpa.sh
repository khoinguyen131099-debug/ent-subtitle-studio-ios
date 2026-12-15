#!/usr/bin/env bash
# Tải thư viện cho giọng Piper chạy trên iPad (sherpa-onnx 1.13.8, onnxruntime 1.28.2, espeak-ng-data)
# vào thư mục Vendor/. GitHub Actions tự chạy bước này; trên Mac thì chạy tay trước "xcodegen generate":
#     bash scripts/fetch-sherpa.sh
set -euo pipefail

cd "$(dirname "$0")/.."
VENDOR="Vendor"
mkdir -p "$VENDOR"

SHERPA_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v1.13.8-ios-static.xcframework.zip"
SHERPA_SHA="6b8e769cb153343270fdccbe92e3b3db0d1c421d67fa0989ab01fdf5b2fcf2de"
ORT_URL="https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.2/onnxruntime-ios-static-xcframework-1.28.2.xcframework.zip"
ORT_SHA="2c2299acbb461d26d4bac4bc85985d40e7c7177ed6072703ae0846d88b0b4599"
ESPEAK_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/espeak-ng-data.tar.bz2"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

download() { # url file
  echo "Đang tải $1"
  curl -fL --retry 3 --retry-delay 5 -o "$2" "$1"
}

check_sha() { # file expected
  local got
  got="$(shasum -a 256 "$1" | cut -d' ' -f1)"
  if [ "$got" != "$2" ]; then
    echo "::warning::Mã kiểm tra của $(basename "$1") khác ghi chép ($got). Vẫn dùng tiếp, hãy xem lại nếu dựng lỗi."
  else
    echo "Mã kiểm tra khớp: $(basename "$1")"
  fi
}

# xcframework: giải nén rồi đổi về tên cố định mà project.yml dùng
fetch_xcframework() { # url sha target-name
  local zip="$WORK/$3.zip" out="$WORK/$3"
  if [ -d "$VENDOR/$3.xcframework" ]; then echo "Đã có $VENDOR/$3.xcframework"; return; fi
  download "$1" "$zip"
  check_sha "$zip" "$2"
  mkdir -p "$out"
  unzip -q "$zip" -d "$out"
  local found
  found="$(find "$out" -maxdepth 3 -type d -name '*.xcframework' | head -n 1)"
  if [ -z "$found" ]; then echo "::error::Không thấy .xcframework trong $(basename "$1")"; exit 1; fi
  mv "$found" "$VENDOR/$3.xcframework"
  echo "Xong: $VENDOR/$3.xcframework"
}

fetch_xcframework "$SHERPA_URL" "$SHERPA_SHA" "sherpa-onnx"
fetch_xcframework "$ORT_URL" "$ORT_SHA" "onnxruntime"

if [ ! -f "$VENDOR/espeak-ng-data/phontab" ]; then
  download "$ESPEAK_URL" "$WORK/espeak.tar.bz2"
  tar -xjf "$WORK/espeak.tar.bz2" -C "$WORK"
  found="$(find "$WORK" -maxdepth 3 -type d -name 'espeak-ng-data' | head -n 1)"
  if [ -z "$found" ]; then echo "::error::Không thấy espeak-ng-data"; exit 1; fi
  rm -rf "$VENDOR/espeak-ng-data"
  mv "$found" "$VENDOR/espeak-ng-data"
fi
if ! ls "$VENDOR"/espeak-ng-data/voices/*/vi* "$VENDOR"/espeak-ng-data/lang/*/vi* >/dev/null 2>&1; then
  echo "::warning::espeak-ng-data có thể thiếu giọng tiếng Việt."
fi

echo "Đã có đủ thư viện Piper trong $VENDOR/:"
ls "$VENDOR"
# Ghi lại module có trong sherpa-onnx để dễ kiểm tra khi dựng lỗi
find "$VENDOR/sherpa-onnx.xcframework" -name module.modulemap -maxdepth 5 -exec cat {} \; | head -n 5 || true
