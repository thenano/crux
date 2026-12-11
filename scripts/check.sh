#!/bin/zsh
# Gate: lint, test, 100% coverage. Full output saved to .build-logs/.
set -euo pipefail
ROOT=${0:A:h:h}
LOGS="$ROOT/.build-logs"; mkdir -p "$LOGS"
cd "$ROOT/CruxKit"

echo "→ lint"
xcrun swift-format lint --strict --recursive --configuration "$ROOT/.swift-format" Sources Tests > "$LOGS/lint.txt" 2>&1 \
  || { cat "$LOGS/lint.txt"; exit 1; }

# Command Line Tools (no Xcode) ship Swift Testing outside the default search path.
FLAGS=()
if [[ $(xcode-select -p) == *CommandLineTools* ]]; then
  FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
  LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
  FLAGS=(-Xswiftc -F$FW -Xlinker -F$FW -Xlinker -rpath -Xlinker $FW -Xlinker -rpath -Xlinker $LIB)
fi

echo "→ test"
swift test --enable-code-coverage $FLAGS > "$LOGS/test.txt" 2>&1 \
  || { grep -E "error|failed|✘" "$LOGS/test.txt" | head -40; echo "full log: $LOGS/test.txt"; exit 1; }

echo "→ coverage"
# Export from every test bundle: `--show-codecov-path` covers only one bundle with Xcode's build system.
PROF=$(dirname "$(swift test --show-codecov-path $FLAGS)")/default.profdata
BINS=()
for bundle in $(dirname "$PROF")/../*Tests.xctest; do
  name=${bundle:t:r}
  [[ -f $bundle/Contents/MacOS/$name ]] && BINS+=($bundle/Contents/MacOS/$name) || BINS+=($bundle)
done
OBJS=($BINS[1])
for bin in $BINS[2,-1]; do OBJS+=(-object $bin); done
xcrun llvm-cov export -format=text -instr-profile "$PROF" $OBJS > "$LOGS/codecov.json"
"$ROOT/scripts/coverage.py" "$LOGS/codecov.json" "$ROOT/coverage-exclusions.txt" | tee "$LOGS/coverage.txt"
