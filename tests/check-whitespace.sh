#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Whitespace gate: gate attempt 2 on the strict-production plan found a
# space-before-tab line inside docs/evidence/strict/02-regression-matrix.txt
# that reached a commit, because no gate ran git diff --check and `make check`
# stayed green while the committed range was dirty. The reviewer's sentence was
# "no gate script runs diff --check, so make check stays green".
#
# This gate closes that hole from the tree side rather than the commit side: it
# counts, for every tracked file, the lines that end in whitespace or that put a
# space before a tab, and compares the total against
# tests/static/whitespace-baseline.txt. Frozen historical transcripts predate
# the rule (the 0.5.9 packaging archive and the 0.6.0 runtime captures were
# produced before this gate existed), so they are pinned at their measured
# counts and may only improve. Any file that is not pinned must have zero such
# lines, and a pinned file may never grow.
#
# Optional range mode pins a committed range as well:
#   tests/check-whitespace.sh --range <base> [repo dir]
# which runs git diff --check over <base>..HEAD.
#
# The gate verifies its own classifier against planted inputs before it reads
# the tree, so it cannot pass by accident. Usage:
#   tests/check-whitespace.sh [repo dir]
#   tests/check-whitespace.sh --range 7bffbb1
set -euo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

range=
if [ "${1:-}" = --range ]; then
	range=${2:?--range needs a git revision}
	shift 2
fi
project_dir=$(CDPATH= cd -- "${1:-$(dirname -- "$0")/..}" && pwd)
baseline=$project_dir/tests/static/whitespace-baseline.txt
pattern='([ \t]+$|^ +\t)'
fail=0

complain() {
	printf 'whitespace: %s\n' "$*" >&2
	fail=1
}

# The classifier must flag a trailing space, a trailing tab and a space before
# a tab, and must leave clean lines and interior whitespace alone.
self_test() {
	local dir bad good
	dir=$(mktemp -d "${TMPDIR}/whitespace-gate.XXXXXX")
	printf 'clean line\nindented\tcell\nvalue with  spaces inside\n' >"$dir/good.txt"
	printf 'trailing space \n' >>"$dir/bad-space.txt"
	printf 'trailing tab\t\n' >>"$dir/bad-tab.txt"
	printf '    \tspace before tab\n' >>"$dir/bad-before.txt"
	bad=$(grep -cIP "$pattern" "$dir"/bad-*.txt | awk -F: '{ s += $NF } END { print s + 0 }')
	good=$(grep -cIP "$pattern" "$dir/good.txt" || true)
	if [ "$bad" -ne 3 ]; then
		complain "self-test: classifier flagged $bad of 3 planted bad lines"
	fi
	if [ "${good:-0}" -ne 0 ]; then
		complain "self-test: classifier flagged $good clean lines"
	fi
	rm -rf "$dir"
}

# Read the pinned counts: "<count><TAB><path>".
declare -A pinned=()
if [ ! -f "$baseline" ]; then
	complain "$baseline is missing"
else
	while IFS=$'\t' read -r count path; do
		case $count in '' | '#'*) continue ;; esac
		[ -n "${path:-}" ] || continue
		pinned[$path]=$count
	done <"$baseline"
fi

measure() {
	local root=$1
	git -C "$root" ls-files -z |
		xargs -0 grep -cIP "$pattern" 2>/dev/null |
		awk -F: '{ n = $NF; if (n + 0 > 0) print $0 }' || true
}

check_tree() {
	local path count allowed seen=()
	while IFS=: read -r path count; do
		[ -n "$path" ] || continue
		allowed=${pinned[$path]:-0}
		seen+=("$path")
		if [ "$count" -gt "$allowed" ]; then
			if [ "$allowed" -eq 0 ]; then
				complain "$path has $count line(s) ending in whitespace or a space before a tab; this gate is the one that would have caught the committed matrix line"
			else
				complain "$path grew from the pinned $allowed to $count offending line(s)"
			fi
		elif [ "$count" -lt "$allowed" ]; then
			printf 'whitespace: note: %s improved from %s to %s; lower the baseline\n' \
				"$path" "$allowed" "$count"
		fi
	done < <(measure "$project_dir")

	local path
	for path in "${!pinned[@]}"; do
		if ! git -C "$project_dir" ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
			complain "baseline names $path, which is not tracked"
		fi
	done
}

check_range() {
	local out
	if ! out=$(git -C "$project_dir" diff --check "$range"..HEAD 2>&1); then
		while IFS= read -r line; do
			complain "committed range $range..HEAD: $line"
		done <<<"$out"
	elif [ -n "$out" ]; then
		while IFS= read -r line; do
			complain "committed range $range..HEAD: $line"
		done <<<"$out"
	fi
}

check_worktree() {
	local out
	if out=$(git -C "$project_dir" diff --check 2>&1) && [ -z "$out" ]; then
		:
	else
		while IFS= read -r line; do
			[ -n "$line" ] || continue
			complain "working tree: $line"
		done <<<"$out"
	fi
}

self_test
check_worktree
check_tree
if [ -n "$range" ]; then
	check_range
fi

if [ "$fail" -ne 0 ]; then
	printf 'whitespace gate failed\n' >&2
	exit 1
fi
printf 'Whitespace checks passed: %s pinned file(s), working tree clean' "${#pinned[@]}"
if [ -n "$range" ]; then
	printf ', range %s..HEAD clean' "$range"
fi
printf '\n'