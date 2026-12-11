#!/usr/bin/env bash
set -euo pipefail

export CI_ENABLE_HCLI_FOR_TESTS=true

usage() {
    echo "Usage: $0 upload <lcov-path> | gate" >&2
    exit 2
}

case "${1:-}" in
    upload)
        [ "$#" -eq 2 ] || usage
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
        hcli cov wait-until --patch-gt=80 --timeout=1m
        ;;
    *)
        usage
        ;;
esac
