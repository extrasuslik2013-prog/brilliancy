#!/bin/bash
# Downloads the Stockfish 17.1 source and its two networks. Network names are the start of their SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d Engine/Stockfish ]; then
  curl -fsSL --retry 3 https://github.com/official-stockfish/Stockfish/archive/refs/tags/sf_17.1.tar.gz | tar xz
  mv Stockfish-sf_17.1/src Engine/Stockfish
  cp Stockfish-sf_17.1/Copying.txt Resources/Stockfish-license.txt
  rm -rf Stockfish-sf_17.1 Engine/Stockfish/main.cpp
fi
mkdir -p Resources/nets
fetch() {
  local f="Resources/nets/$1"
  [ -f "$f" ] || curl -fsSL --retry 3 -o "$f" "https://tests.stockfishchess.org/api/nn/$1" \
    || curl -fsSL --retry 3 -o "$f" "https://github.com/official-stockfish/networks/raw/master/$1"
  local want=${1#nn-}; want=${want%.nnue}
  case "$(shasum -a 256 "$f")" in "$want"*) ;; *) echo "bad checksum: $1"; rm -f "$f"; exit 1;; esac
}
fetch nn-1c0000000000.nnue & a=$!
fetch nn-37f18f62d772.nnue & b=$!
wait $a; wait $b
