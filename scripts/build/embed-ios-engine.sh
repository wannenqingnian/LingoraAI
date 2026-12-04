#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v cmake >/dev/null; then
    echo "error: CMake is required to build the Lingora inference engine." >&2
    exit 1
fi
if [ ! -f "$root/third_party/llama.cpp/CMakeLists.txt" ]; then
    echo "error: Fetch the pinned llama.cpp sources before building." >&2
    exit 1
fi

archs=$(printf '%s' "$ARCHS" | tr ' ' ';')
build="$DERIVED_FILE_DIR/lingora-$PLATFORM_NAME"
cmake -S "$root/native/ai_core" -B "$build" -G Xcode \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$PLATFORM_NAME" \
    -DCMAKE_OSX_ARCHITECTURES="$archs" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$IPHONEOS_DEPLOYMENT_TARGET" \
    -DCMAKE_XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS="$PLATFORM_NAME" \
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO -DGGML_METAL=OFF
cmake --build "$build" --config Release --target lingora_ai --parallel

framework=$(find "$build" -type d -name LingoraEngine.framework -print | head -n 1)
test -n "$framework"
destination="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$destination"
ditto "$framework" "$destination/LingoraEngine.framework"
if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
    codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$destination/LingoraEngine.framework"
fi
