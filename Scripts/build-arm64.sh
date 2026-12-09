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
settings=(-quiet -configuration Release -sdk macosx ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
          MACOSX_DEPLOYMENT_TARGET=11.0 GCC_VERSION=com.apple.compilers.llvm.clang.1_0
          CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$products"
          FRAMEWORK_SEARCH_PATHS="$products")

# These changes apply only to the extracted, pinned dependency sources.
sed -i '' -e 's/0 < i <= cd->ntrack/0 < i \&\& i <= cd->ntrack/' \
    -e 's/0 <= i < track->nindex/0 <= i \&\& i < track->nindex/' \
    "$sources/cuetools/cuetools/src/lib/cd.c"

for codec in lame cdparanoia; do
    printf '\n#include <stdlib.h>\n#include <string.h>\n' >> "$sources/$codec/${codec}_Prefix.pch"
done
for header in fixed.h mad.h; do
    sed -i '' 's/^# define FPM_INTEL$/# define FPM_64BIT/' "$sources/MAD/libmad-0.15.1b/$header"
done
printf '\n#include <math.h>\n' >> "$sources/shorten/shorten_Prefix.pch"
for file in include/shn.h src/wave.c; do
    sed -i '' -E 's/(^|[^[:alnum:]_])uint([^[:alnum:]_]|$)/\1unsigned int\2/g' "$sources/shorten/shorten/$file"
done

# The legacy MP4 sources already have a global-scope template definition.
for file in bmff/typebmff.cpp itmf/type.cpp; do
    sed -i '' 's/^#if defined( _MSC_VER )$/#if defined( _MSC_VER ) || defined(__clang__)/' "$sources/mp4v2/mp4v2-src/src/$file"
done

sed -i '' "s/if (pSlash != '/if (*pSlash != '/" "$sources/mp4v2/mp4v2-src/src/rtphint.cpp"

sed -i '' '/mp4v2_ismacrypParams \*MP4DefaultISMACrypParams/,/MP4TrackId MP4AddAC3AudioTrack/s/return MP4_INVALID_TRACK_ID;/return NULL;/' "$sources/mp4v2/mp4v2-src/src/mp4.cpp"

sed -i '' 's/switch( code )/switch( static_cast<unsigned>(code) )/' "$sources/mp4v2/mp4v2-src/libutil/Utility.cpp"

sdk="$build/AudioXCFrameworks"
if [[ ! -d "$sdk/.git" ]]; then
    git clone https://github.com/sbooth/AudioXCFrameworks.git "$sdk"
fi
git -C "$sdk" checkout --detach 03caaf2617f2eed0c705faf36e4206b59162456b
xcodebuild -project "$sdk/mac/mac.xcodeproj" -target MAC "${settings[@]}" PRODUCT_NAME=mac build
xcodebuild -project "$sdk/mpc/mpc.xcodeproj" -target mpc "${settings[@]}" build

failed=()
for codec in ogg flac vorbis speex wavpack lame MAD sndfile mp4v2 taglib cuetools discid shorten cdparanoia; do
    if ! xcodebuild -project "$sources/$codec/$codec.xcodeproj" "${settings[@]}" build; then
        failed+=("$codec")
    fi
done
if (( ${#failed[@]} )); then
    echo "Framework builds failed: ${failed[*]}" >&2
    exit 1
fi

# Sparkle 1 retains the SUUpdater class used by the existing nibs.
if [[ ! -d "$products/Sparkle.framework" ]]; then
    archive="$build/Sparkle-1.27.1.tar.xz"
    curl -fL --retry 3 https://github.com/sparkle-project/Sparkle/releases/download/1.27.1/Sparkle-1.27.1.tar.xz -o "$archive"
    echo "20d729f8ca4d07911da31fe0296880cd3176b71738deaf2b7f8de2d96cf63f4e  $archive" | shasum -a 256 -c -
    tar -xf "$archive" -C "$products" ./Sparkle.framework
fi

# The app's copy phase references the frameworks relative to the project.
# Build from a clean source snapshot to avoid altering a developer's frameworks.
appsrc=$(mktemp -d "$build/app-source.XXXXXX")
trap 'rm -rf "$appsrc"' EXIT
git archive HEAD | tar -x -C "$appsrc"
ln -s "$products" "$appsrc/Frameworks"
xcodebuild -project "$appsrc/Max.xcodeproj" -target Max "${settings[@]}" \
    "HEADER_SEARCH_PATHS=\$(inherited) \"$products/taglib.framework/Headers\"" \
    'GCC_PREPROCESSOR_DEFINITIONS=$(inherited) PLATFORM_APPLE' build
lipo -verify_arch arm64 "$products/Max.app/Contents/MacOS/Max"
