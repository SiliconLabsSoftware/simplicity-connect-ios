#!/usr/bin/env bash
# List files changed between base and head for CI convention checks.
# Usage: changed-files.sh <event_name> [base_sha] [head_sha]
set -euo pipefail

EVENT_NAME="${1:-}"
BASE_SHA="${2:-}"
HEAD_SHA="${3:-}"

case "${EVENT_NAME}" in
  push)
    if [[ -z "${BASE_SHA}" || "${BASE_SHA}" == "0000000000000000000000000000000000000000" ]]; then
      # New branch / first push — no parent range; report nothing so callers can skip.
      exit 0
    fi
    if [[ -z "${HEAD_SHA}" ]]; then
      HEAD_SHA="$(git rev-parse HEAD)"
    fi
    git diff --name-only --diff-filter=ACMR "${BASE_SHA}" "${HEAD_SHA}"
    ;;
  pull_request)
    if [[ -z "${BASE_SHA}" || -z "${HEAD_SHA}" ]]; then
      echo "error: pull_request requires base_sha and head_sha" >&2
      exit 1
    fi
    git diff --name-only --diff-filter=ACMR "${BASE_SHA}" "${HEAD_SHA}"
    ;;
  workflow_dispatch)
    # Manual runs intentionally skip changed-file discovery.
    exit 0
    ;;
  *)
    echo "error: unsupported event_name '${EVENT_NAME}'" >&2
    exit 1
    ;;
esac
