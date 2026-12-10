#!/bin/zsh
# Xcode Cloud: run the same gate as local pre-push before building.
set -euo pipefail
"$CI_PRIMARY_REPOSITORY_PATH/scripts/check.sh"
