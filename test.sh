#!/bin/bash
# Runs all tests. Without Xcode, Swift needs to be told where Apple's Testing framework lives.
# Meanwhile the compiler lists every text the code shows, and Languages/check.py says which are missing in one of the languages.
set -e
cd "$(dirname "$0")"
mkdir -p .build/strings
# With Xcode (as at GitHub) Swift finds the framework by itself.
WHERE=()
if [[ "$(xcode-select -p 2>/dev/null)" != *.app/* ]]; then
  F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
  L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
  WHERE=(-Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L)
fi
swift test -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$PWD/.build/strings" ${WHERE[@]+"${WHERE[@]}"} "$@"
python3 Languages/check.py .build/strings
