#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/deps.sh
export DYLD_LIBRARY_PATH="$PWD/Vendor/onnxruntime-osx-arm64-1.22.0/lib"
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
  swift test -Xswiftc -plugin-path -Xswiftc "$plugins"
else
  swift test
fi
