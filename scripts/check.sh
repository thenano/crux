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
"$ROOT/scripts/coverage.py" "$(swift test --show-codecov-path $FLAGS)" "$ROOT/coverage-exclusions.txt" | tee "$LOGS/coverage.txt"
