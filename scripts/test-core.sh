#!/bin/bash
# Builds the engine and the non-UI code natively, then runs Tests/main.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/core
FLAGS="-std=c++17 -O3 -DNDEBUG -DIS_64BIT -DUSE_POPCNT -DUSE_NEON=8 -DNNUE_EMBEDDING_OFF"
find Engine -name '*.cpp' | xargs -P 6 -I{} sh -c 'clang++ '"$FLAGS"' -c "{}" -o "build/core/$(echo {} | tr / _).o"'
swiftc -O -swift-version 5 -import-objc-header Engine/sfbridge.h Sources/Core/*.swift Tests/main.swift build/core/*.o -lc++ -o build/core/test
time ./build/core/test Resources/nets Resources/book.tsv
