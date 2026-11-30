#!/bin/zsh
# Runs `swift test`. Without Xcode (Command Line Tools only), SwiftPM does not find the
# Swift Testing macro plugin, so point the compiler at it explicitly.
set -e
cd "${0:A:h}/.."
CLT_PLUGINS=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [[ "$(xcode-select -p)" == /Library/Developer/CommandLineTools* && -d $CLT_PLUGINS ]]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc $CLT_PLUGINS "$@"
fi
exec swift test "$@"
