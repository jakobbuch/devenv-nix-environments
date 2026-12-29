#!/usr/bin/env bash
# Enforce no `*` wildcard before more command text in Claude Code permissions.allow Bash rules.
# Usage: check-claude-permissions.sh [FILE...] (default: $CLAUDE_SETTINGS_FILES, space-separated repo-relative
# paths, else .claude/settings.json)
set -uo pipefail

# --self-test: settings files with a bad rule, broken JSON and a path that is not there.
if [ "${1:-}" = --self-test ] && [ "$#" -eq 1 ]; then
  self="$(realpath "${BASH_SOURCE[0]}")"
  dir=$(mktemp -d) || exit 2
  trap 'rm -rf "$dir"' EXIT
  cd "$dir" || exit 2
  fails=0
  # expect <exit> <file> <output pattern>
  expect() {
    local out rc
    out=$(bash "$self" "$2" 2>&1)
    rc=$?
    if [ "$rc" -ne "$1" ] || ! [[ $out == *"$3"* ]]; then
      echo "FAIL $2: want exit $1 with '$3', got exit $rc: $out"
      fails=$((fails + 1))
    fi
  }
  echo '{"permissions":{"allow":["Bash(git * push)"]}}' > bad.json
  echo '{"permissions":{"allow":["Bash(git * push)"],}}' > invalid.json
  echo '{"permissions":{"allow":["Bash(git status *)"]}}' > good.json
  expect 1 bad.json 'wildcard before'
  expect 1 invalid.json 'invalid.json: not readable as settings JSON'
  expect 0 good.json ''
  expect 0 missing.json 'warning: missing.json'
  expect 0 "$dir/.claude/settings.json" ''
  if [ "$fails" -ne 0 ]; then
    echo "self-test FAILED ($fails failures)"
    exit 1
  fi
  echo "self-test PASSED"
  exit 0
fi

if [ "$#" -eq 0 ]; then
  root="$(git rev-parse --show-toplevel)" || exit 2
  set --
  # shellcheck disable=SC2086 # intentional word splitting of the path list
  for p in ${CLAUDE_SETTINGS_FILES:-.claude/settings.json}; do set -- "$@" "$root/$p"; done
fi

status=0
for f in "$@"; do
  if [ ! -f "$f" ]; then
    # The default file is optional; any other path was configured, so a typo must not stay silent.
    [[ $f == .claude/settings.json || $f == */.claude/settings.json ]] ||
      echo "warning: $f: settings file not found, nothing checked" >&2
    continue
  fi
  if ! rules=$(jq -r '.permissions.allow[]? | strings | select(test("^Bash\\("))' "$f"); then
    echo "$f: not readable as settings JSON, its allow rules were not checked"
    status=1
    continue
  fi
  while IFS= read -r rule; do
    inner="${rule#Bash(}"
    inner="${inner%)}"
    inner="${inner%"${inner##*[![:space:]]}"}" # drop trailing spaces
    head="${inner%\*}"                         # drop one trailing *
    case "$head" in
      *'*'*)
        echo "$f: $rule: wildcard before the rest of the command; replace * with the exact value or move it to the end"
        status=1
        ;;
    esac
  done <<<"$rules"
done
exit "$status"
