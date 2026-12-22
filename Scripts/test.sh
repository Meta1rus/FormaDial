#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
extra=()
if [[ -d "$plugins" ]]; then
    extra=(-Xswiftc -plugin-path -Xswiftc "$plugins")
fi
exec swift test --disable-xctest "$@" ${extra[@]+"${extra[@]}"}
