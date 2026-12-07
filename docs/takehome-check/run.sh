#!/bin/zsh
# 쓰기: run.sh <TakeHome.swift> <cases.swift>
D="$(dirname "$0")"
cat "$D/stub.swift" "$1" "$2" > "$D/main.swift" && swiftc -O -o "$D/tax" "$D/main.swift" 2>&1 | grep -E "error" ; "$D/tax"
