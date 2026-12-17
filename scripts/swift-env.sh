# Shared SwiftPM options. Keep build caches inside the package.
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$PWD/.build/swiftpm-cache"
swift_args=(--disable-sandbox --cache-path "$PWD/.build/swiftpm-cache")
developer_dir="$(xcode-select -p)"
if [[ -n "${FOCUSRIDE_SDK:-}" ]]; then
    swift_args+=(--sdk "$FOCUSRIDE_SDK")
elif [[ "$developer_dir" == /Library/Developer/CommandLineTools && -d "$developer_dir/SDKs/MacOSX26.5.sdk" ]]; then
    # The standalone 27.2 CLT lacks SwiftUIMacros. Its 26.5 SDK supports the deployment target.
    swift_args+=(--sdk "$developer_dir/SDKs/MacOSX26.5.sdk")
fi
