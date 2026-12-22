#!/usr/bin/env bash
# Tell a workflow whether a pull request comes from this repository.
#
#   check_pr_origin.sh              # needs GH_TOKEN, REPO (owner/name), PR_NUMBER, GITHUB_OUTPUT
#   check_pr_origin.sh --self-test  # stub gh, no network
#
# Writes same_repo=true or same_repo=false to $GITHUB_OUTPUT. A fork and a
# deleted fork (head.repo is null) are both false. An API error or a missing
# variable exits non-zero and writes nothing, so the job fails and nothing
# downstream runs.
#
# WHY: an issue_comment event carries no head repository, so the merge
# workflow cannot read it from the event and asks the API.
set -euo pipefail

# --- self-test -------------------------------------------------------------
# Runs this script against a stub `gh`. Set CHECK_PR_ORIGIN_TRACE=<file> to
# collect the stderr of every run there (with SHELLOPTS=xtrace that is a line
# trace of the script); otherwise it is discarded.
self_test() {
	local script tmp failures=0
	script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
	tmp="$(mktemp -d)"
	mkdir -p "$tmp/bin"
	# Stub gh: answers only the one call the script must make, with $FAKE_HEAD;
	# FAKE_HEAD=ERROR plays an API failure.
	cat >"$tmp/bin/gh" <<'STUB'
#!/bin/sh
if [ "$*" != "api repos/octo/app/pulls/7 --jq .head.repo.full_name" ]; then
    echo "stub gh: unexpected call: $*" >&2
    exit 64
fi
if [ "$FAKE_HEAD" = "ERROR" ]; then
    echo "gh: HTTP 502" >&2
    exit 1
fi
echo "$FAKE_HEAD"
STUB
	chmod +x "$tmp/bin/gh"

	# expect LABEL WANT_RC WANT_OUTPUT HEAD [VAR_TO_UNSET]
	expect() {
		local label="$1" want_rc="$2" want_out="$3" head="$4" unset_var="${5:-NONE}" rc=0 got_out
		: >"$tmp/out"
		FAKE_HEAD="$head" PATH="$tmp/bin:$PATH" GH_TOKEN=token REPO=octo/app PR_NUMBER=7 \
			GITHUB_OUTPUT="$tmp/out" env -u "$unset_var" "$script" >/dev/null 2>>"${CHECK_PR_ORIGIN_TRACE:-/dev/null}" || rc=$?
		got_out="$(cat "$tmp/out")"
		if [ "$want_rc" = "nonzero" ] && [ "$rc" -ne 0 ] && [ "$got_out" = "$want_out" ]; then
			echo "  ok   $label"
		elif [ "$want_rc" = "0" ] && [ "$rc" -eq 0 ] && [ "$got_out" = "$want_out" ]; then
			echo "  ok   $label"
		else
			echo "  FAIL $label: want exit $want_rc and '$want_out', got exit $rc and '$got_out'"
			failures=$((failures + 1))
		fi
	}

	expect "same repository -> true" 0 "same_repo=true" "octo/app"
	expect "fork -> false" 0 "same_repo=false" "someone/app"
	expect "deleted fork (null) -> false" 0 "same_repo=false" "null"
	expect "empty answer -> false" 0 "same_repo=false" ""
	expect "API error -> non-zero, nothing written" nonzero "" "ERROR"
	local var
	for var in GH_TOKEN REPO PR_NUMBER GITHUB_OUTPUT; do
		expect "missing $var -> non-zero, nothing written" nonzero "" "octo/app" "$var"
	done
	rm -rf "$tmp"

	if [ "$failures" -gt 0 ]; then
		echo "check_pr_origin self-test: $failures failure(s)"
		return 1
	fi
	echo "check_pr_origin self-test: ok"
}

if [ "${1:-}" = "--self-test" ]; then
	self_test
	exit
fi

: "${GH_TOKEN:?GH_TOKEN is required}"
: "${REPO:?REPO is required}"
: "${PR_NUMBER:?PR_NUMBER is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

head_repo="$(gh api "repos/${REPO}/pulls/${PR_NUMBER}" --jq '.head.repo.full_name')"

if [ "${head_repo}" = "${REPO}" ]; then
	echo "same_repo=true" >>"${GITHUB_OUTPUT}"
else
	echo "same_repo=false" >>"${GITHUB_OUTPUT}"
	echo "PR #${PR_NUMBER} head repository is '${head_repo}', not '${REPO}': skipping"
fi
