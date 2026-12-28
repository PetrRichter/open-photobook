#!/bin/bash
# Runs all tests. Without Xcode, Swift needs to be told where Apple's Testing framework lives.
# Meanwhile the compiler lists every text the code shows, and Languages/check.py says which have no German or Czech.
set -e
cd "$(dirname "$0")"
mkdir -p .build/strings
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
swift test -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$PWD/.build/strings" -Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L "$@"
python3 Languages/check.py .build/strings
