#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
build="$root/build/arm64"
mkdir -p "$build"
# Last revision with Max's original patched codec sources.
revision=1e9a29d8f47ba3c5d2c1bb7b2a80669aa45543b4
git archive "$revision" Frameworks | tar -x -C "$build"
sources="$build/Frameworks"
products="$build/products"
mkdir -p "$products"
settings=(-configuration Release -sdk macosx ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
          MACOSX_DEPLOYMENT_TARGET=11.0 GCC_VERSION=com.apple.compilers.llvm.clang.1_0
          CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$products"
          FRAMEWORK_SEARCH_PATHS="$products")

failed=()
for codec in ogg flac vorbis speex wavpack lame MAD mpcdec sndfile mac mp4v2 taglib cuetools discid shorten cdparanoia; do
    flags=()
    if [[ "$codec" == lame ]]; then
        flags+=("OTHER_CFLAGS=\$(inherited) -include stdlib.h -include string.h")
    fi
    if ! xcodebuild -project "$sources/$codec/$codec.xcodeproj" "${settings[@]}" ${flags[@]+"${flags[@]}"} build; then
        failed+=("$codec")
    fi
done
if (( ${#failed[@]} )); then
    echo "Framework builds failed: ${failed[*]}" >&2
    exit 1
fi

# Sparkle 1 retains the SUUpdater class used by the existing nibs.
if [[ ! -d "$products/Sparkle.framework" ]]; then
    git clone --branch 1.27.1 --depth 1 https://github.com/sparkle-project/Sparkle.git "$build/Sparkle"
    xcodebuild -project "$build/Sparkle/Sparkle.xcodeproj" -scheme Sparkle "${settings[@]}" build
fi

# The app's copy phase references the frameworks relative to the project.
# Build from a clean source snapshot to avoid altering a developer's frameworks.
appsrc=$(mktemp -d "$build/app-source.XXXXXX")
trap 'rm -rf "$appsrc"' EXIT
git archive HEAD | tar -x -C "$appsrc"
ln -s "$products" "$appsrc/Frameworks"
xcodebuild -project "$appsrc/Max.xcodeproj" -target Max "${settings[@]}" build
lipo -verify_arch arm64 "$products/Max.app/Contents/MacOS/Max"
