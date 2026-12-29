#!/usr/bin/env bash
# sync-claude-md.sh - keep every AGENTS.md readable by Claude Code.
#
# AGENTS.md is the single instruction source. Claude Code reads it natively
# since 2.1.277, but only as a fallback: a CLAUDE.md (or .claude/CLAUDE.md) at
# the repo root switches the fallback off for the whole tree, and a real
# CLAUDE.md beside an AGENTS.md hides that file unless it is a symlink to it or
# opens with the "@AGENTS.md" import. Hence the invariant:
#
#   - no root CLAUDE.md: no companion is required; one that exists must be a
#     symlink or open with @AGENTS.md (Claude-only lines may follow);
#   - a root CLAUDE.md: every AGENTS.md gets a companion, created as a symlink.
#
# Drift is repaired: a copy of AGENTS.md becomes a symlink, a diverged
# CLAUDE.md is merged into AGENTS.md first. Any change exits non-zero so the
# author re-stages and reviews.
#
# Usage: ./sync-claude-md.sh [/path/to/repo] | ./sync-claude-md.sh --self-test

set -euo pipefail

if [ "${1:-}" = --self-test ]; then
  self="$(realpath "${BASH_SOURCE[0]}")"
  # A hook exports GIT_DIR and friends; the fixtures must not touch the calling repository.
  # shellcheck disable=SC2046 # one variable name per word
  unset $(git rev-parse --local-env-vars)
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  fails=0
  check() { # $1 = label, rest = command that must succeed
    local label=$1
    shift
    "$@" >/dev/null 2>&1 || {
      echo "FAIL $label"
      fails=$((fails + 1))
    }
  }
  run() { # $1 = repo; sets rc
    rc=0
    bash "$self" "$1" >/dev/null 2>&1 || rc=$?
  }
  # shellcheck disable=SC2329 # called through check
  real() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(cat "$1")" = "$2" ]; }

  git init -q "$tmp/a"
  echo rules >"$tmp/a/CLAUDE.md"
  ln -s CLAUDE.md "$tmp/a/AGENTS.md"
  run "$tmp/a"
  check 'AGENTS.md -> CLAUDE.md: target kept' real "$tmp/a/CLAUDE.md" rules
  check 'AGENTS.md -> CLAUDE.md: exit 0' [ "$rc" = 0 ]

  git init -q "$tmp/b"
  echo rules >"$tmp/b/real.md"
  ln -s real.md "$tmp/b/CLAUDE.md"
  ln -s CLAUDE.md "$tmp/b/AGENTS.md"
  run "$tmp/b"
  check 'AGENTS.md -> CLAUDE.md -> file: still readable' [ "$(cat "$tmp/b/AGENTS.md")" = rules ]

  git init -q "$tmp/c"
  echo shared >"$tmp/shared.md"
  ln -s ../shared.md "$tmp/c/AGENTS.md"
  echo own >"$tmp/c/CLAUDE.md"
  run "$tmp/c"
  check 'symlinked AGENTS.md: its target is not written' real "$tmp/shared.md" shared
  check 'symlinked AGENTS.md: CLAUDE.md kept' real "$tmp/c/CLAUDE.md" own
  check 'symlinked AGENTS.md, diverged: exit 1' [ "$rc" = 1 ]

  git init -q "$tmp/d"
  echo '@AGENTS.md' >"$tmp/d/CLAUDE.md"
  for sub in . 'my dir' 'b\303\244r' "a'b" plain; do
    sub=$(printf '%b' "$sub")
    mkdir -p "$tmp/d/$sub"
    echo rules >"$tmp/d/$sub/AGENTS.md"
  done
  run "$tmp/d"
  for sub in 'my dir' 'b\303\244r' "a'b" plain; do
    sub=$(printf '%b' "$sub")
    check "companion in $sub" [ -L "$tmp/d/$sub/CLAUDE.md" ]
  done

  # A tracked directory swapped for a symlink to a directory outside the repository.
  git init -q "$tmp/e"
  mkdir "$tmp/e/d" "$tmp/outside"
  echo rules >"$tmp/e/d/AGENTS.md"
  git -C "$tmp/e" add d/AGENTS.md
  rm -r "$tmp/e/d"
  echo shared >"$tmp/outside/AGENTS.md"
  echo own >"$tmp/outside/CLAUDE.md"
  ln -s ../outside "$tmp/e/d"
  run "$tmp/e"
  check 'symlinked directory: outside AGENTS.md not written' real "$tmp/outside/AGENTS.md" shared
  check 'symlinked directory: outside CLAUDE.md kept' real "$tmp/outside/CLAUDE.md" own

  if [ "$fails" -ne 0 ]; then
    echo "self-test FAILED ($fails failures)"
    exit 1
  fi
  echo "self-test PASSED"
  exit 0
fi

cd "${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"

changed=0
review=0

link() { # $1 = directory
  ln -s AGENTS.md "$1/CLAUDE.md"
  echo "linked $1/CLAUDE.md -> AGENTS.md"
  changed=1
}

# A root CLAUDE.md (real file or symlink) disables the native fallback, so
# every AGENTS.md below it then needs its own companion.
require_companion=0
if [ -e CLAUDE.md ] || [ -L CLAUDE.md ] || [ -e .claude/CLAUDE.md ]; then
  require_companion=1
fi

# NUL-separated: a directory name may hold a space, a quote or a non-ASCII letter.
dirs=()
while IFS= read -r -d '' dir; do
  dirs+=("$dir")
done < <(git ls-files -z --cached --others --exclude-standard 2>/dev/null |
  while IFS= read -r -d '' path; do
    [[ /$path =~ /(AGENTS|CLAUDE)\.md$ ]] || continue
    [[ /$path =~ /(node_modules|\.venv|\.git)/ ]] && continue
    case "$path" in
      */*) printf '%s\0' "./${path%/*}" ;;
      *) printf '.\0' ;;
    esac
  done | sort -zu)

root=$(pwd -P)
for dir in ${dirs[@]+"${dirs[@]}"}; do
  # A tracked directory may have been swapped for a symlink: nothing outside its own path may be touched.
  want=$root
  [ "$dir" = . ] || want=${root%/}/${dir#./}
  if [ "$(cd "$dir" 2>/dev/null && pwd -P)" != "$want" ]; then
    [ ! -d "$dir" ] || echo "skipped $dir: reached through a symlink" >&2
    continue
  fi

  agents="$dir/AGENTS.md"
  claude="$dir/CLAUDE.md"

  # A lone CLAUDE.md (no AGENTS.md beside it, .claude/CLAUDE.md included) is
  # the author's own file; nothing here may rewrite it.
  [ -f "$agents" ] || continue

  # AGENTS.md is itself a symlink that ends at the CLAUDE.md beside it: the text is already where Claude Code reads
  # it, and replacing CLAUDE.md would delete it or leave two links pointing at each other.
  [ -L "$agents" ] && [ "$claude" -ef "$agents" ] && continue

  if [ -L "$claude" ]; then
    [ "$(readlink "$claude")" = "AGENTS.md" ] && continue
    rm "$claude"
    link "$dir"
    continue
  fi

  if [ ! -e "$claude" ]; then
    [ "$require_companion" = 1 ] && link "$dir"
    continue
  fi

  # First non-blank line is the import: Claude-only rules may follow it.
  first=$(sed -n '/[^[:space:]]/{s/^[[:space:]]*//;s/[[:space:]]*$//;p;q}' "$claude")
  [ "$first" = "@AGENTS.md" ] && continue

  if [ "$(cat "$claude")" = "$(cat "$agents")" ]; then
    rm "$claude"
    link "$dir"
    continue
  fi

  # Appending would write into the symlink's target, which may be shared or outside the repository.
  if [ -L "$agents" ]; then
    echo "REVIEW: $claude differs from $agents, which is a symlink; merge them by hand" >&2
    review=1
    continue
  fi

  printf '\n## Merged from CLAUDE.md (%s)\n\n' "$(date +%F)" >>"$agents"
  cat "$claude" >>"$agents"
  rm "$claude"
  link "$dir"
  echo "REVIEW: $claude had diverged; its content was appended to $agents" >&2
  review=1
done

if [ "$changed" = 1 ] || [ "$review" = 1 ]; then
  echo "AGENTS.md/CLAUDE.md links changed. Re-stage the files and commit again." >&2
  exit 1
fi
exit 0
