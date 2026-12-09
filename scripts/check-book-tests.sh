#!/usr/bin/env bash
#
# Test gate for the manuscript's Bynk snippet projects.
#
# The compile gate (scripts/check-book-snippets.sh) type-checks a project's
# tests/ along with its sources, but nothing there runs them: a case can fail
# while CI stays green, and the book prints its suite as passing. This runs
# `bynk test .` in every project that has a tests/ directory and fails if any
# case does. The deliberately rejected `fail` fixtures in
# snippets/EXPECTATIONS.tsv are skipped: they do not compile.
#
# Where a chapter quotes a run, snippets/TRANSCRIPTS.tsv names the transcript
# (kind `test`), and the output from `Running tests...` on must match it
# exactly. Anything before that line is the compile step's and is not quoted.
# A row may name the first and last lines of the part it quotes, so a chapter
# can quote one suite of a larger run.
#
# A chapter that shows a failure report quotes a run that is meant to fail
# (kind `test-fail`). That project must build, `bynk test` must exit 1 with at
# least one failed case, and the run must match its transcript, so the report
# the page prints is the one the pinned release writes.
#
# A project whose run includes a failing `property` prints the seed it drew,
# which differs on every run. Such a project keeps its seed in a file named
# SEED (one hex number, such as 0x5eed), and the gate passes it as
# `bynk test . --seed`, as the reproduce line in the report would.
#
# A project whose adapter binding is TypeScript can also test the binding as
# TypeScript, in tests/bindings/*.test.cjs, against the out/out-js/ build that
# `bynk test` leaves behind. Those run with `node --test` after the suite
# passes.
#
# Each project runs on a copy with no out/ or out-js/, so a stale runner never
# answers for the current sources and the checkout is left untouched.
#
# `bynk test` needs `tsc` and `node` on PATH.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SNIPPETS="$ROOT/snippets"
MANIFEST="$SNIPPETS/EXPECTATIONS.tsv"
TRANSCRIPTS="$SNIPPETS/TRANSCRIPTS.tsv"

BYNK="${BYNK:-$(command -v bynk || true)}"
if [ -z "$BYNK" ] || [ ! -x "$BYNK" ]; then
  echo "bynk not found on PATH. Install the Bynk toolchain (see README.md)," >&2
  echo "or set BYNK=/path/to/bynk." >&2
  exit 2
fi
printf 'Running snippet tests with %s\n\n' "$("$BYNK" --version 2>/dev/null || printf '%s' "$BYNK")"

# The `test` transcripts quoted from a project, one per line: the path, and
# the optional first and last lines of the part quoted, tab-separated.
transcripts_of() {
  awk -F'\t' -v p="$1" \
    '$0 !~ /^[[:space:]]*(#|$)/ && ($2 == "test" || $2 == "test-fail") && $3 == p { print $1 "\t" $4 "\t" $5 }' \
    "$TRANSCRIPTS"
}

# Whether the project's quoted run is one that is meant to fail.
meant_to_fail() {
  awk -F'\t' -v p="$1" \
    '$0 !~ /^[[:space:]]*(#|$)/ && $2 == "test-fail" && $3 == p { found = 1 } END { exit !found }' \
    "$TRANSCRIPTS"
}

# The part of a run a transcript quotes: all of it, or from the first line
# equal to $2 through the first line after it equal to $3 (the end, if $3 is
# empty). Nothing, if $2 isn't in the run.
part_of() {
  if [ -z "$2" ]; then
    printf '%s\n' "$1"
  else
    printf '%s\n' "$1" | awk -v from="$2" -v to="$3" '
      !on && $0 == from { on = 1 }
      on { print }
      on && to != "" && $0 == to { exit }'
  fi
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fail=0
checked=0
skipped=0
quoted=0
seen=""
while IFS= read -r toml; do
  dir="$(dirname "$toml")"
  rel="${dir#"$SNIPPETS"/}"
  [ -d "$dir/tests" ] || continue

  kind="$(awk -F'\t' -v p="$rel" '$1 == p { print $2; exit }' "$MANIFEST")"
  if [ "$kind" = fail ]; then
    printf '  skip  %-42s rejected fixture\n' "$rel"
    skipped=$((skipped + 1))
    continue
  fi
  checked=$((checked + 1))
  seen="$seen$rel"$'\n'

  copy="$work/${rel//\//__}"
  mkdir -p "$copy" && cp -R "$dir/." "$copy/"
  rm -rf "$copy/out" "$copy/out-js"

  args=()
  if [ -f "$dir/SEED" ]; then
    args=(--seed "$(tr -d '[:space:]' < "$dir/SEED")")
  fi
  out="$(cd "$copy" && NO_COLOR=1 "$BYNK" test . ${args[@]+"${args[@]}"} 2>&1)"
  rc=$?
  # Node prints a two-line warning on stderr, with its process id, when a
  # `system` case reaches the local SQLite. It is not
  # the compiler's output and it differs on every run, so leave it out of what
  # the quoted transcripts are compared with.
  run="$(printf '%s\n' "$out" | sed -n '/^Running tests\.\.\.$/,$p' |
    grep -vE '^\(node:[0-9]+\) ExperimentalWarning: SQLite is an experimental feature|^\(Use `node --trace-warnings \.\.\.` to show where the warning was created\)$')"
  summary="$(printf '%s\n' "$run" | grep -E '^[0-9]+ passed, [0-9]+ failed\.$' | tail -n 1)"

  problem=""
  if meant_to_fail "$rel"; then
    if [ -z "$summary" ]; then
      problem="no test summary in the output (a run meant to fail must still build)"
    elif printf '%s' "$summary" | grep -q ' 0 failed\.$'; then
      problem="every case passed, but its quoted run is meant to fail"
    elif [ "$rc" -ne 1 ]; then
      problem="bynk test exited $rc, not 1"
    fi
  elif [ "$rc" -ne 0 ]; then
    problem="bynk test exited $rc"
  elif [ -z "$summary" ]; then
    problem="no test summary in the output"
  elif ! printf '%s' "$summary" | grep -q ' 0 failed\.$'; then
    problem="a case failed"
  fi
  if [ -z "$problem" ] && compgen -G "$copy/tests/bindings/*.test.cjs" >/dev/null; then
    if ! out="$(cd "$copy" && node --test tests/bindings/*.test.cjs 2>&1)"; then
      problem="a binding test failed"
    else
      summary="$summary $(printf '%s\n' "$out" | sed -n 's/^ℹ pass \([0-9]*\)$/\1/p') binding tests passed."
    fi
  fi
  if [ -n "$problem" ]; then
    printf 'FAIL    %-42s %s\n' "$rel" "$problem"
    printf '%s\n' "$out" | sed 's/^/          | /'
    fail=1
    continue
  fi

  stale=""
  while IFS=$'\t' read -r t from to; do
    [ -n "$t" ] || continue
    quoted=$((quoted + 1))
    if [ ! -f "$SNIPPETS/$t" ]; then
      stale="$stale$t: listed in TRANSCRIPTS.tsv but missing"$'\n'
    elif ! d="$(diff -u --label "$t (quoted)" --label "$t (bynk test)" \
      "$SNIPPETS/$t" <(part_of "$run" "$from" "$to"))"; then
      stale="$stale$t: the quoted run no longer matches"$'\n'"$d"$'\n'
    fi
  done < <(transcripts_of "$rel")
  if [ -n "$stale" ]; then
    printf 'FAIL    %-42s %s\n' "$rel" "transcript out of date"
    printf '%s' "$stale" | sed 's/^/          | /'
    fail=1
  else
    printf '  ok    %-42s %s\n' "$rel" "$summary"
  fi
done < <(find "$SNIPPETS" -name bynk.toml | sort)

# A `test` row for a project this loop never ran is checking nothing.
while IFS=$'\t' read -r t k p _; do
  case "$t" in '' | \#*) continue ;; esac
  case "$k" in test | test-fail) ;; *) continue ;; esac
  if ! printf '%s' "$seen" | grep -qxF "$p"; then
    printf 'FAIL    %-42s %s\n' "$t" "TRANSCRIPTS.tsv names $p, which has no tests/ to run"
    fail=1
  fi
done < "$TRANSCRIPTS"

echo
if [ "$fail" -eq 0 ]; then
  echo "All $checked tested snippet projects pass, and $quoted quoted runs match."
  echo "($skipped rejected fixtures skipped.)"
else
  echo "Some snippet tests failed, or a quoted run no longer matches."
  echo "Fix the case, or regenerate the transcript from \`bynk test .\`."
fi
exit "$fail"
