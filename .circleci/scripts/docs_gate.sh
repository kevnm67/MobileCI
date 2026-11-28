#!/usr/bin/env bash
# Halt a job when the change it would test touches only docs.
#
#   docs_gate.sh halt-if-docs-only [REPO]  # first step of a macOS job
#   docs_gate.sh --self-test               # throwaway repositories, no network
#
# WHY: about half of this repo's merges change only Markdown, docs/ or GitHub
# Actions files, and each still paid a full macOS `test` run (~700 credits).
#
# The change is merge-base(origin/main, HEAD)..HEAD on a branch, and the
# commit itself on main (HEAD is already in origin/main there).
#
# Fails OPEN: no origin/main, an empty diff or any git error runs the job.
set -euo pipefail

# Paths that cannot change what `test` builds or runs.
DOCS_ONLY='^([^/]+\.md|docs/.*|LICENSE|\.github/.*)$'

changed_files() {
    local repo="$1" base
    git -C "$repo" rev-parse --verify -q origin/main >/dev/null || return 1
    if git -C "$repo" merge-base --is-ancestor HEAD origin/main; then
        base="$(git -C "$repo" rev-parse --verify -q 'HEAD~1')" || return 1
    else
        base="$(git -C "$repo" merge-base origin/main HEAD)" || return 1
    fi
    git -C "$repo" diff --name-only "$base" HEAD
}

halt_if_docs_only() {
    local files
    if ! files="$(changed_files "$1")" || [ -z "$files" ]; then
        echo "docs_gate: cannot measure the change; running the job"
    elif grep -Eqv "$DOCS_ONLY" <<<"$files"; then
        echo "docs_gate: code changed; running the job"
    else
        echo "docs_gate: HALT, only docs changed:"
        echo "$files"
        circleci-agent step halt
    fi
}

# --- self-test -------------------------------------------------------------
self_test() {
    local script tmp failures=0
    script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    tmp="$(mktemp -d)"
    mkdir -p "$tmp/bin" "$tmp/not-a-repo"
    printf '#!/bin/sh\necho "$*" >> "%s/halted"\n' "$tmp" >"$tmp/bin/circleci-agent"
    chmod +x "$tmp/bin/circleci-agent"

    g() { git -C "$tmp/repo" -c user.email=t@example.com -c user.name=t "$@"; }
    commit() { mkdir -p "$(dirname "$tmp/repo/$1")" && echo "$2" >"$tmp/repo/$1" && g add -A && g commit -qm "$1"; }
    # expect halt|run LABEL [REPO]
    expect() {
        local want="$1" label="$2" got=run
        rm -f "$tmp/halted"
        if ! PATH="$tmp/bin:$PATH" "$script" halt-if-docs-only "${3:-$tmp/repo}" >/dev/null 2>&1; then
            got=error
        elif [ -f "$tmp/halted" ]; then
            got=halt
        fi
        if [ "$got" = "$want" ]; then
            echo "  ok   $label"
        else
            echo "  FAIL $label: expected $want, got $got"
            failures=$((failures + 1))
        fi
    }

    git init -q -b main "$tmp/repo"
    commit Sources/a.swift one
    expect run "no origin/main fails open"
    g update-ref refs/remotes/origin/main HEAD
    g checkout -qb feature
    expect run "no change fails open"
    commit README.md docs
    commit docs/guide.html docs
    commit .github/workflows/ci.yml docs
    expect halt "branch with Markdown, docs/ and .github/ only"
    commit Sources/Nested/README.md code
    expect run "branch with a nested README"
    g checkout -q main
    commit LICENSE text
    g update-ref refs/remotes/origin/main HEAD
    expect halt "main commit with LICENSE only"
    commit Package.swift code
    g update-ref refs/remotes/origin/main HEAD
    expect run "main commit with code"
    expect run "not a repository fails open" "$tmp/not-a-repo"
    rm -rf "$tmp"

    if [ "$failures" -gt 0 ]; then
        echo "docs_gate self-test: $failures failure(s)"
        return 1
    fi
    echo "docs_gate self-test: ok"
}

case "${1:-}" in
halt-if-docs-only) halt_if_docs_only "${2:-.}" ;;
--self-test) self_test ;;
*)
    echo "usage: docs_gate.sh halt-if-docs-only [REPO] | --self-test" >&2
    exit 2
    ;;
esac
