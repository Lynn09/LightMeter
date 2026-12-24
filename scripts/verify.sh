#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

run_ios=false
for arg in "$@"; do
    case "$arg" in
        --ios) run_ios=true ;;
        *) echo "Usage: $0 [--ios]" >&2; exit 2 ;;
    esac
done

bash scripts/lint-repo.sh
bash scripts/test-invariants.sh
bash scripts/test-exposure.sh
bash scripts/test-rangefinder.sh
bash scripts/test-reading-stress.sh

if [[ "$run_ios" == true ]]; then
    bash scripts/check-ios27-compatibility.sh
fi
