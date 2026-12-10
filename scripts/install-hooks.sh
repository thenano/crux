#!/bin/zsh
# Installs the pre-push gate.
set -euo pipefail
ROOT=${0:A:h:h}
printf '#!/bin/zsh\nexec "%s/scripts/check.sh"\n' "$ROOT" > "$ROOT/.git/hooks/pre-push"
chmod +x "$ROOT/.git/hooks/pre-push"
echo "pre-push hook installed"
