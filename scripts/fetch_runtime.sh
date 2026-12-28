#!/usr/bin/env bash
# Fetch the pinned PyPI runtime wheels, extract the two dylibs the app bundle
# ships into build/runtime/lib/, and verify their SHA-256 against
# config/runtime.lock (written from the fetched wheels when absent).
#
# scripts/fetch_runtime.sh [--gpu-only]
# Pass --gpu-only on macOS 26 to skip downloading the Apple Core AI dispatch
# library (matches scripts/build_app.sh --allow-gpu-only).
set -euo pipefail
gpu_only=0
for arg in "$@"; do
  case "$arg" in
    --gpu-only) gpu_only=1 ;;
    *) echo "usage: scripts/fetch_runtime.sh [--gpu-only]" >&2; exit 2 ;;
  esac
done
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/config/app.env"
runtime="$root/build/runtime"
lock="$root/config/runtime.lock"

echo "==> pip download (pinned nightly wheels)"
# The pinned nightlies only exist on the current PyPI simple-index API, so
# the resolver must be pip >= 23; pick the first interpreter that has one.
pip_py=""
for candidate in python3.14 python3.13 python3.12 python3.11 python3; do
  command -v "$candidate" >/dev/null || continue
  version="$("$candidate" -m pip --version 2>/dev/null | awk '{print $2}')"
  [[ -n "$version" ]] || continue
  major="${version%%.*}"
  minor="${version#*.}"
  minor="${minor%%.*}"
  if (( major > 23 || (major == 23 && minor >= 10) )); then pip_py="$candidate"; break; fi
done
[[ -n "$pip_py" ]] || {
  echo "no interpreter with pip >= 23.10 found (the nightlies need the current" >&2
  echo "simple-index API); install python3.12+ or upgrade pip" >&2
  exit 1
}
echo "    using $pip_py ($("$pip_py" -m pip --version | awk '{print $2}'))"
mkdir -p "$runtime/wheels"
# litert-lm-api-nightly carries liblitert-lm.dylib; the coreai package is an
# sdist whose setup.py pins the prebuilts archive holding the dispatch dylib
# (the same pin pip would honour at install time).
pkgs=(
  "litert-lm-nightly==$LITERT_LM_VERSION"
  "litert-lm-api-nightly==$LITERT_LM_VERSION"
)
if (( ! gpu_only )); then
  pkgs+=("ai-edge-litert-sdk-apple-coreai-nightly==$COREAI_SDK_VERSION")
fi
for pkg in "${pkgs[@]}"; do
  "$pip_py" -m pip download --no-deps --quiet -d "$runtime/wheels" "$pkg"
done

echo "==> extracting dylibs"
rm -rf "$runtime/lib" "$runtime/wheels/extract" "$runtime/wheels/litert_lm" "$runtime/wheels/coreai"
mkdir -p "$runtime/lib" "$runtime/wheels/extract"
api_wheel="$(find "$runtime/wheels" -maxdepth 1 -name 'litert_lm_api_nightly-*.whl' -print -quit)"
[[ -n "$api_wheel" ]] || {
  echo "missing the litert_lm_api_nightly wheel in $runtime/wheels" >&2
  exit 1
}
unzip -o -q "$api_wheel" 'litert_lm/liblitert-lm.dylib' -d "$runtime/wheels/extract"
[[ -f "$runtime/wheels/extract/litert_lm/liblitert-lm.dylib" ]] || {
  echo "liblitert-lm.dylib not found in $api_wheel" >&2
  exit 1
}
cp "$runtime/wheels/extract/litert_lm/liblitert-lm.dylib" "$runtime/lib/liblitert-lm.dylib"
if (( ! gpu_only )); then
  sdist="$(find "$runtime/wheels" -maxdepth 1 -name 'ai_edge_litert_sdk_apple_coreai_nightly-*.tar.gz' -print -quit)"
  [[ -n "$sdist" ]] || {
    echo "missing the coreai sdist in $runtime/wheels" >&2
    exit 1
  }
  tar -xzf "$sdist" -C "$runtime/wheels/extract"
  setup_py="$(find "$runtime/wheels/extract" -name setup.py -print -quit)"
  prebuilts_url="$(sed -n "s/.*'url': '\([^']*\)'.*/\1/p" "$setup_py" | head -1)"
  [[ -n "$prebuilts_url" ]] || { echo "no prebuilts pin in $setup_py" >&2; exit 1; }
  prebuilts="$runtime/wheels/$(basename "$prebuilts_url")"
  if [[ ! -f "$prebuilts" ]]; then
    echo "    prebuilts: $prebuilts_url"
    curl -fL -o "$prebuilts" "$prebuilts_url"
  fi
  unzip -o -q "$prebuilts" 'macos_arm64/libLiteRtDispatch_AppleCoreAI.dylib' -d "$runtime/wheels/extract"
  cp "$runtime/wheels/extract/macos_arm64/libLiteRtDispatch_AppleCoreAI.dylib" \
     "$runtime/lib/libLiteRtDispatch_AppleCoreAI.dylib"
else
  echo "    note: --gpu-only: skipping libLiteRtDispatch_AppleCoreAI.dylib (Metal GPU backend only)"
fi

echo "==> extracting the sherpa-onnx dylibs"
# The voice stack dlopen's libsherpa-onnx-c-api.dylib, which links
# @rpath/libonnxruntime.dylib; both ship in Contents/Frameworks. The tarball
# is the same file config/models.lock pins for onboarding.
sherpa_version="$SHERPA_ONNX_VERSION"
sherpa_url="https://github.com/k2-fsa/sherpa-onnx/releases/download/v${sherpa_version}/sherpa-onnx-v${sherpa_version}-osx-arm64-shared.tar.bz2"
sherpa_tar="$runtime/sherpa-onnx-v${sherpa_version}-osx-arm64-shared.tar.bz2"
if [[ ! -f "$sherpa_tar" ]]; then
	echo "    sherpa-onnx: $sherpa_url"
	curl -fL -o "$sherpa_tar" "$sherpa_url"
fi
rm -rf "$runtime/sherpa"
mkdir -p "$runtime/sherpa"
tar -xjf "$sherpa_tar" -C "$runtime/sherpa" \
	"sherpa-onnx-v${sherpa_version}-osx-arm64-shared/lib/libsherpa-onnx-c-api.dylib" \
	"sherpa-onnx-v${sherpa_version}-osx-arm64-shared/lib/libonnxruntime.dylib"
cp "$runtime/sherpa/sherpa-onnx-v${sherpa_version}-osx-arm64-shared/lib/libsherpa-onnx-c-api.dylib" \
	"$runtime/lib/libsherpa-onnx-c-api.dylib"
cp "$runtime/sherpa/sherpa-onnx-v${sherpa_version}-osx-arm64-shared/lib/libonnxruntime.dylib" \
	"$runtime/lib/libonnxruntime.dylib"

echo "==> verifying against config/runtime.lock"
if [[ ! -s "$lock" ]]; then
  if (( gpu_only )); then
    echo "config/runtime.lock missing; run without --gpu-only to generate a full lock" >&2
    exit 1
  fi
  {
    echo "# SHA-256 of the runtime dylibs scripts/build_app.sh copies into"
    echo "# Contents/Frameworks/. Written by scripts/fetch_runtime.sh from the"
    echo "# wheels pinned in config/app.env; verified on every fetch and build."
    echo "LITERT_LM_NIGHTLY_VERSION=$LITERT_LM_VERSION"
    echo "APPLE_COREAI_NIGHTLY_VERSION=$COREAI_SDK_VERSION"
    echo "LIBLITERT_LM_SHA256=$(shasum -a 256 "$runtime/lib/liblitert-lm.dylib" | awk '{print $1}')"
    echo "DISPATCH_LIB_SHA256=$(shasum -a 256 "$runtime/lib/libLiteRtDispatch_AppleCoreAI.dylib" | awk '{print $1}')"
    echo "SHERPA_ONNX_VERSION=$SHERPA_ONNX_VERSION"
    echo "LIBSHERPA_SHA256=$(shasum -a 256 "$runtime/lib/libsherpa-onnx-c-api.dylib" | awk '{print $1}')"
    echo "LIBONNXRUNTIME_SHA256=$(shasum -a 256 "$runtime/lib/libonnxruntime.dylib" | awk '{print $1}')"
  } > "$lock"
fi
verify_pair() {
  local key="$1" file="$2"
  local want got
  want="$(grep "^$key=" "$lock" | cut -d= -f2)"
  got="$(shasum -a 256 "$file" | awk '{print $1}')"
  [[ -n "$want" && "$want" == "$got" ]] || {
    echo "$file does not match config/runtime.lock ($key)" >&2
    echo "  locked: ${want:-<none>}  fetched: $got" >&2
    exit 1
  }
  echo "  $(basename "$file") OK ($got)"
}
verify_pair LIBLITERT_LM_SHA256 "$runtime/lib/liblitert-lm.dylib"
if (( ! gpu_only )); then
  verify_pair DISPATCH_LIB_SHA256 "$runtime/lib/libLiteRtDispatch_AppleCoreAI.dylib"
fi
verify_pair LIBSHERPA_SHA256 "$runtime/lib/libsherpa-onnx-c-api.dylib"
verify_pair LIBONNXRUNTIME_SHA256 "$runtime/lib/libonnxruntime.dylib"
echo "==> build/runtime ready"