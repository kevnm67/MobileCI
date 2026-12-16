#!/usr/bin/env bash
# Tell a workflow whether a pull request comes from this repository.
#
#   check_pr_origin.sh   # needs GH_TOKEN, REPO (owner/name), PR_NUMBER, GITHUB_OUTPUT
#
# Writes same_repo=true or same_repo=false to $GITHUB_OUTPUT. A fork and a
# deleted fork (head.repo is null) are both false. An API error exits non-zero,
# so the job fails and nothing downstream runs.
#
# WHY: an issue_comment event carries no head repository, so the merge
# workflow cannot read it from the event and asks the API.
set -euo pipefail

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
