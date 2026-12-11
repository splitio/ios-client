#!/usr/bin/env bash
set -euo pipefail

export CI_ENABLE_HCLI_FOR_TESTS=true

usage() {
    echo "Usage: $0 upload <lcov-path> | gate" >&2
    exit 2
}

require_hcli() {
    if ! command -v hcli >/dev/null 2>&1; then
        echo "Error: hcli is required; Harness CI should provide hcli on build infrastructure." >&2
        exit 127
    fi
}

case "${1:-}" in
    upload)
        [ "$#" -eq 2 ] || usage
        require_hcli
        hcli cov upload --verbose=true --file="$2" \
            --exclude='**/.build/**' \
            --exclude='**/Tests/**' \
            --exclude='**/SplitTests/**' \
            --exclude='**/*Test.swift' \
            --exclude='**/*Tests.swift' \
            --exclude='**/*.generated.swift'
        ;;
    gate)
        [ "$#" -eq 1 ] || usage
        require_hcli
        gate_output=$(mktemp)
        trap 'rm -f "$gate_output"' EXIT
        set +e
        hcli cov wait-until --patch-gt=80 --timeout=1m 2>&1 | tee "$gate_output"
        gate_status=${PIPESTATUS[0]}
        set -e
        if [ "$gate_status" -ne 0 ]; then
            if grep -qF 'Patch Lines: 0/0 covered' "$gate_output"; then
                echo "No coverable lines; skipping aggregate coverage gate."
                exit 0
            fi
            exit "$gate_status"
        fi
        ;;
    *)
        usage
        ;;
esac
