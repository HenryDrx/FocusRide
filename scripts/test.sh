#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/swift-env.sh
toolchain="$(dirname "$(dirname "$(xcrun --find swiftc)")")"
plugin="$toolchain/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$plugin" ]]; then
    swift_args+=(-Xswiftc -load-plugin-library -Xswiftc "$plugin")
fi
swift test "${swift_args[@]}" --disable-xctest --enable-swift-testing "$@"
