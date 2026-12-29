#!/usr/bin/env bash
# Refuse to commit credentials into the repo (all tracked text files).
#
# Why this exists: it scans every tracked text file, not only filesystem/dot/.
# Home-managed files under filesystem/dot/ are the sharpest case: Home Manager
# links them into $HOME, so applications can write straight into the worktree.
# That is deliberate (the configs stay git-tracked), but it means any app that
# stores a credential in its config file commits it on the next `git add`.
# Copilot CLI did exactly that with an OAuth token. Docs, Nix files and scripts
# can leak a pasted key the same way.
#
# Placeholder values (SECRET_TOKEN_*, PLACEHOLDER_*) are expected: activation
# scripts substitute the real secret at rebuild time. Only the value is tested,
# never the key name: the default pattern must cover the whole value, a pattern
# from SECRETS_PLACEHOLDER_RE (ERE) may match anywhere inside it.
#
# Usage: check-no-tracked-secrets.sh FILE... | check-no-tracked-secrets.sh --all (every tracked file)    (pre-commit passes staged files)
#        check-no-tracked-secrets.sh --self-test (proves each credential shape is caught and clean text is not)
set -uo pipefail
# Paths never checked (ERE, repo-relative): single source, applies to FILE... and --all.
# Override with SECRETS_EXCLUDE_RE; the default matches nothing.
readonly EXCLUDE_RE="${SECRETS_EXCLUDE_RE:-^\$}"

# --all: check every tracked file (run by hand; the hook passes file names).
if [ "${1:-}" = --all ] && [ "$#" -eq 1 ]; then
  cd "$(git rev-parse --show-toplevel)" || exit 2
  all=()
  while IFS= read -r -d '' f; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    [[ $f =~ $EXCLUDE_RE ]] && continue
    all+=("$f")  # binaries are skipped by the scan's grep -I
  done < <(git ls-files -z)
  set -- "${all[@]}"
fi

# Credential shapes: GitHub and GitLab tokens, OpenAI-style keys, Slack tokens, AWS key ids, JWTs, PEM private-key
# headers, age identities, Telegram bot, ntfy and PyPI tokens, and credential-bearing URLs
# (scheme://[user]:password@host).
readonly TOKEN_RE='(gh[opsur]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,}|\bsk-[A-Za-z0-9_-]{20,}|xox[bap]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.|glpat-[A-Za-z0-9_-]{20,}|-{5}BEGIN ([A-Z0-9]+ )*PRIVATE KEY-{5}|AGE-SECRET-KEY-1[0-9A-Z]{50,}|\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}|\btk_[A-Za-z0-9]{29}\b|pypi-Ag[A-Za-z0-9_-]{50,}|://[^/[:space:]:@]*:[^/[:space:]@]+@)'
# Credential-bearing URL whose password is a placeholder word or a shell/template reference.
# Kept apart from PLACEHOLDER_RE so a module-supplied placeholderRegex cannot drop it.
# {name}, a format field as in an f-string, counts when it is the whole password; letters and _ only, so a random
# string in braces is still caught.
# shortcut: the placeholder words are a fixed list (pass, password, secret), upgrade when a real dummy word gets flagged
readonly URL_PLACEHOLDER_RE='://[^/[:space:]:@]*:(pass|password|secret|PASSWORD|SECRET|[$][{]?[A-Za-z_]+[}]?|[{][A-Za-z_]+[}])@'
# Long values under a credential-ish key, e.g. "api_key": "....".
readonly KEYED_RE='"(api[-_]?key|apikey|token|secret|client[-_]?secret|password|access_token|refresh_token)"[[:space:]]*:[[:space:]]*"[^"]{16,}"'
# <ApiKey>....</ApiKey> in XML config files.
readonly XML_RE='<ApiKey>[A-Za-z0-9]{20,}</ApiKey>'
# key = "...", KEY=..., "x-api-key": "..." with a 20+ char value (letters+digits, no
# dots or slashes, so paths and attribute references do not match). Case-insensitive.
readonly ASSIGN_RE='[A-Za-z0-9_-]*(key|token|secret|passw(or)?d|pwd)[A-Za-z0-9_-]*["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?[A-Za-z0-9+_=-]{20,}["'"'"']?'
# AWS secret access keys may hold a slash, which ASSIGN_RE leaves out. Case-insensitive.
readonly AWS_RE='aws_?secret_?access_?key["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?[A-Za-z0-9/+=]{40}'
# Not a real secret: substituted at activation time from agenix, or a public SSH key blob.
# The default is single-quoted: a `}` inside a ${VAR:-...} default closes the expansion early.
readonly PLACEHOLDER_DEFAULT_RE='(AAAAC3[A-Za-z0-9+]{20,}|SECRET_TOKEN_[A-Z0-9_]+|PLACEHOLDER_[A-Z0-9_]+|\$\{[A-Za-z_]+\}|<[A-Za-z-]+>)'
readonly PLACEHOLDER_RE="${SECRETS_PLACEHOLDER_RE:-$PLACEHOLDER_DEFAULT_RE}"

# is_placeholder VALUE: true if the value (never the key) is not a secret. The default pattern must cover the whole
# value, after an optional auth scheme, or be an SSH public key line. A caller's own pattern keeps matching anywhere.
is_placeholder() {
  local re="$PLACEHOLDER_RE"
  if [ "$re" = "$PLACEHOLDER_DEFAULT_RE" ]; then
    re="^((Bearer|Basic|Token) +)?$re\$|^ssh-ed25519 +AAAAC3[A-Za-z0-9+/]+=*( +[^ ]+)?\$"
  fi
  printf '%s' "$1" | grep -qE -- "$re"
}

# is_reference VALUE: true if the value is only ${...} references (shell, compose or Nix), after an optional auth
# scheme. A literal default, as in ${P:-text}, must not look like a secret; an error text (${P:?text}) is never one.
# shortcut: a default under 8 characters or a placeholder word is taken as a dummy, upgrade when a short real one slips by
is_reference() {
  local v="$1" op def
  local ref='\$\{[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_-]*)*'
  local inner='\$\{[A-Za-z_][A-Za-z0-9_.]*\}'
  local re="^\\\$?${ref}((:?[-=?+])(($inner|[^{}])*))?\\}"
  [[ $v =~ ^(Bearer|Basic|Token)\ +(.*)$ ]] && v="${BASH_REMATCH[2]}"
  [ -n "$v" ] || return 1
  while [ -n "$v" ]; do
    [[ $v =~ $re ]] || return 1
    v="${v:${#BASH_REMATCH[0]}}"
    op="${BASH_REMATCH[3]}"
    def="${BASH_REMATCH[4]}"
    [[ $op == *\? ]] && continue
    while [[ $def =~ $inner ]]; do def="${def/"${BASH_REMATCH[0]}"/}"; done
    [ "${#def}" -lt 8 ] || [[ $def =~ ^(password|PASSWORD|secret|SECRET)$ ]] || is_placeholder "$def" || return 1
  done
}

# value_of KIND MATCH: the secret part of a match, without its key.
value_of() {
  local v="$2"
  case "$1" in
    token)
      if [[ $v == ://* ]]; then
        # The user name may itself hold a colon inside ${...}.
        local user='^://(\$\{[^}]*\}|\$|[^:$])*:'
        [[ $v =~ $user ]] && v="${v:${#BASH_REMATCH[0]}}"
        v="${v%@}"
      fi
      ;;
    keyed)
      v="${v%\"}"
      v="${v##*\"}"
      ;;
    assign)
      v="${v#*[:=]}"
      v="${v#"${v%%[![:space:]]*}"}"
      v="${v#[\"\']}"
      v="${v%[\"\']}"
      ;;
    xml)
      v="${v#*>}"
      v="${v%<*}"
      ;;
  esac
  printf '%s' "$v"
}

# find_matches FILE GREP_ARGS...: grep -no on the file's content. No match is success, a grep or read error is not.
# The content comes in on stdin, so no file name can read as an option.
find_matches() {
  local file="$1" rc=0
  shift
  # A failed redirect exits 1, which would read as "no match".
  [ -r "$file" ] || return 1
  grep -nIo "$@" <"$file" || rc=$?
  [ "$rc" -le 1 ]
}

# scan_file FILE: prints file:line for each credential-shaped match, never the value.
# Returns 1 if any match was not an exempt placeholder or the file could not be read, else 0.
scan_file() {
  local file="$1" kind lineno match value bad=0 matches
  matches=$(
    set -o pipefail
    find_matches "$file" -E -e "$TOKEN_RE" | sed 's/^/token:/' &&
      find_matches "$file" -E -e "$KEYED_RE" | sed 's/^/keyed:/' &&
      find_matches "$file" -iE -e "$XML_RE" | sed 's/^/xml:/' &&
      find_matches "$file" -iE -e "$AWS_RE" | sed 's/^/assign:/' &&
      # Assignments: only values that mix letters and digits count as high-entropy.
      find_matches "$file" -iE -e "$ASSIGN_RE" |
      { grep -E ':.*[:=][[:space:]]*["'"'"']?([A-Za-z0-9+_=-]*[0-9][A-Za-z0-9+_=-]*[A-Za-z][A-Za-z0-9+_=-]*|[A-Za-z0-9+_=-]*[A-Za-z][A-Za-z0-9+_=-]*[0-9][A-Za-z0-9+_=-]*)["'"'"']?$' || [ $? -eq 1 ]; } |
        sed 's/^/assign:/'
  ) || {
    echo "ERROR: $file could not be checked for credentials." >&2
    return 1
  }
  # Report line numbers, but never the matched value itself. -I skips binaries.
  while IFS=: read -r kind lineno match; do
    [ -n "$lineno" ] || continue
    # Over 4096 characters is not a placeholder, decided first: taking such a value apart costs quadratic time.
    if [ "${#match}" -le 4096 ]; then
      value=$(value_of "$kind" "$match")
      if is_placeholder "$value" || is_reference "$value" ||
        printf '%s' "$match" | grep -qE -- "$URL_PLACEHOLDER_RE"; then
        # A URL match can hold a real token as its user name: look again behind the `://`.
        [[ $match == ://* ]] && printf '%s' "${match#://}" | grep -qE -- "$TOKEN_RE" || continue
      fi
    fi
    echo "ERROR: $file:$lineno looks like a credential (value withheld)." >&2
    bad=1
  done <<<"$matches"
  return "$bad"
}

# self_test: every credential shape must exit 1, every placeholder and clean sample exit 0.
# Samples are assembled from parts, so this file holds no complete fake credential.
self_test() {
  local dir pass=0 fail=0 name want got tok tok2 dash='-----'
  dir="$(mktemp -d)" || exit 2
  self="$(realpath "${BASH_SOURCE[0]}")"
  trap 'rm -rf "$dir"' EXIT
  tok='a1B2c3D4e5F6g7H8i9J0k'
  tok2='a1B2c3D4e5F6g7H8i9J0k1L2'
  printf 'Rotate the key glp%s%s now\n' 'at-' "$tok" >"$dir/gitlab-bare.txt"
  printf 'x = "glp%s%s"\n' 'at-' "$tok" >"$dir/gitlab-assign.txt"
  printf '%sBEGIN RSA PRIVATE KEY%s\n' "$dash" "$dash" >"$dir/pem-rsa.txt"
  printf '%sBEGIN PRIVATE KEY%s\n' "$dash" "$dash" >"$dir/pem-bare.txt"
  printf '%sBEGIN OPENSSH PRIVATE KEY%s\n' "$dash" "$dash" >"$dir/pem-openssh.txt"
  printf 'git clone %s%s%s\n' 'https://' 'user:Hunter2Fake99' '@host/path.git' >"$dir/url-real.txt"
  # shellcheck disable=SC2016  # the ${PASSWORD} text is the sample, not an expansion
  printf 'git clone %s%s%s\n' 'https://' 'user:${PASSWORD}' '@host/' >"$dir/url-tmpl.txt"
  printf 'git clone %s%s%s\n' 'https://' 'user:PLACEHOLDER_X' '@host/' >"$dir/url-ph.txt"
  printf 'Use the gh%s%s value\n' 'p_' "$tok2" >"$dir/gh.txt"
  printf 'nothing to see here\n' >"$dir/clean.txt"

  # A real value is never exempt because its KEY name, or a part of it, looks like a placeholder.
  printf 'SECRET_%s_FOO=%s\n' TOKEN "$tok2" >"$dir/key-secret-token.txt"
  printf 'PLACEHOLDER_%s="%s"\n' TOKEN "$tok2" >"$dir/key-placeholder.txt"
  printf '"pass%s": "%s<a>realrealreal"\n' word 'Hunter2Fake99' >"$dir/json-angle.txt"
  # shellcheck disable=SC2016  # the ${X} text is the sample, not an expansion
  printf '"pass%s": "%s${X}realrealreal"\n' word 'Hunter2Fake99' >"$dir/json-tmpl-inside.txt"
  printf 'git clone %s%s<a>%s\n' 'https://' "user:$tok" '@host/' >"$dir/url-angle.txt"
  # Whole values that are placeholders stay exempt.
  printf '"api_%s": "PLACEHOLDER_OPENAI_API_KEY"\n' key >"$dir/ok-keyed.txt"
  printf '"to%s": "Bearer SECRET_TOKEN_GITHUB"\n' ken >"$dir/ok-bearer.txt"
  printf 'API_%s=SECRET_TOKEN_ABCDEF_1234567890\n' KEY >"$dir/ok-assign.txt"
  printf '"to%s": "<your-token-here>"\n' ken >"$dir/ok-angle.txt"
  printf '"%s": "ssh-ed25519 AAAAC3%s/%s me@host"\n' secret "$tok2" "$tok" >"$dir/ok-pubkey.txt"
  printf '<ApiKey>PLACEHOLDER_API_KEY</ApiKey>\n' >"$dir/ok-xml.txt"
  # Shapes.
  printf 'x gh%s%s\n' 'r_' "$tok2" >"$dir/gh-refresh.txt"
  printf 'redis%s:%s@host/0\n' '://' "$tok" >"$dir/url-nouser.txt"
  # shellcheck disable=SC2016
  printf 'redis%s:${REDIS_PASS}@host/0\n' '://' >"$dir/ok-url-nouser.txt"
  printf '"client_%s": "Ab1!%s.~x"\n' secret "$tok" >"$dir/client-secret.txt"
  printf 'AWS_SECRET_ACCESS_%s=wJalrXUtn/%s\n' KEY 'K7MDENGbPxRfiCYabcdEXAMPLEKEY12' >"$dir/aws-slash.txt"
  printf 'AGE-SECRET-%s-1%s\n' KEY 'QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7LQPZRY9X8GF2TVDW0S3JN54KHCE' >"$dir/age.txt"
  printf 'bot 123456789:AA%s%s\n' "$tok" 'abcdefghijkl' >"$dir/telegram.txt"
  printf 'Authorization: Bearer tk_%s%s\n' 'a1b2c3d4e5f6g7h8' 'i9j0k1l2m3n4o' >"$dir/ntfy.txt"
  printf 'pypi-%s%s%s%s\n' 'AgEIcHlwaS5vcmc' "$tok2" "$tok2" "$tok2" >"$dir/pypi.txt"
  printf '<Api%s>%s</ApiKey>\n' Key '0123456789abcdef0123456789abcdef' >"$dir/xml-apikey.txt"
  printf 'x gh%s%s\n' 'p_' "$tok2" >"$dir/-dash.txt"
  cp "$dir/gh.txt" "$dir/unreadable.txt"
  chmod 000 "$dir/unreadable.txt"

  # ${...} references are placeholders, unless a literal default looks like a secret.
  # shellcheck disable=SC2016  # the ${...} texts are samples, not expansions
  {
    printf 'https%s${user}:${cfg.pass}@h\n' '://' >"$dir/ok-url-nix.txt"
    printf 'https%s${U}:${P1}@h\n' '://' >"$dir/ok-url-digit.txt"
    printf 'https%s${U:-bob}:${P:-x}@h\n' '://' >"$dir/ok-url-default.txt"
    printf '"pass%s": "${DB_PASSWORD_1:-changeit_${X}}"\n' word >"$dir/default-secret-nested.txt"
    printf '"pass%s": "${config.services.db.pw}"\n' word >"$dir/ok-keyed-nix.txt"
    printf 'https%s${U}:${P:-%s}@h\n' '://' 'realsecret' >"$dir/url-default-secret.txt"
    printf '"to%s": "${TOKEN:-%s}"\n' ken "$tok" >"$dir/keyed-default-secret.txt"
  }
  # A format field that is the whole password, as in an f-string, is a placeholder; anything next to it is not.
  printf 'redis%s:{token}@h\n' '://' >"$dir/ok-url-field.txt"
  printf 'https%suser:{db_password}@h\n' '://' >"$dir/ok-url-field-user.txt"
  printf 'https%su:%s@h\n' '://' 'Hunter2Fake99' >"$dir/url-field-real.txt"
  printf 'https%su:{pw}%s@h\n' '://' "$tok" >"$dir/url-field-after.txt"
  printf 'https%su:%s{pw}@h\n' '://' "$tok" >"$dir/url-field-before.txt"
  printf 'https%su:{pw}{pw}@h\n' '://' >"$dir/url-field-twice.txt"
  printf 'https%su:{%s@h\n' '://' "$tok2" >"$dir/url-brace-open.txt"
  printf 'https%su:{%s}@h\n' '://' "$tok2" >"$dir/url-brace-random.txt"
  printf 'https%s{u}:%s@h\n' '://' "$tok" >"$dir/url-field-user-only.txt"
  # A real token as the user name is reported, whatever the password looks like.
  printf 'https%sgh%s%s:{pw}@h\n' '://' 'p_' "$tok2" >"$dir/url-token-user.txt"
  printf 'https%sglp%s%s:password@h\n' '://' 'at-' "$tok2" >"$dir/url-token-user-word.txt"
  # Long values: scanned in seconds and still reported.
  long=$(head -c 200000 /dev/zero | tr '\0' a)
  printf '"to%s": "%s1"\n' ken "$long" >"$dir/long-keyed.txt"
  printf 'API_%s=%s1\n' KEY "$long" >"$dir/long-assign.txt"

  # expect WANT_EXIT NAME: the sample $dir/NAME must exit WANT_EXIT.
  expect() {
    want="$1" name="$2"
    scan_file "$dir/$name" 2>/dev/null
    got=$?
    if [ "$got" -eq "$want" ]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      echo "FAIL: $name want exit $want got $got"
    fi
  }

  expect 1 gitlab-bare.txt
  expect 1 gitlab-assign.txt
  expect 1 pem-rsa.txt
  expect 1 pem-bare.txt
  expect 1 pem-openssh.txt
  expect 1 url-real.txt
  expect 0 url-tmpl.txt
  expect 0 url-ph.txt
  expect 1 gh.txt
  expect 0 clean.txt
  for name in key-secret-token key-placeholder json-angle json-tmpl-inside url-angle gh-refresh url-nouser \
    client-secret aws-slash age telegram ntfy pypi xml-apikey; do
    expect 1 "$name.txt"
  done
  for name in ok-keyed ok-bearer ok-assign ok-angle ok-pubkey ok-xml ok-url-nouser; do
    expect 0 "$name.txt"
  done
  for name in default-secret-nested url-default-secret keyed-default-secret; do
    expect 1 "$name.txt"
  done
  for name in ok-url-nix ok-url-digit ok-url-default ok-keyed-nix; do
    expect 0 "$name.txt"
  done
  for name in ok-url-field ok-url-field-user; do
    expect 0 "$name.txt"
  done
  for name in url-field-real url-field-after url-field-before url-field-twice url-brace-open url-brace-random \
    url-field-user-only url-token-user url-token-user-word; do
    expect 1 "$name.txt"
  done
  for name in long-keyed long-assign; do
    timeout 10 bash "$self" "$dir/$name.txt" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq 1 ]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      echo "FAIL: $name want exit 1 within 10 s, got $got"
    fi
  done
  # A file the check cannot read fails it (root reads everything: skipped there).
  [ -r "$dir/unreadable.txt" ] || expect 1 unreadable.txt
  # A file name that starts with a dash is a file, not a grep option.
  if (cd "$dir" && bash "$self" -dash.txt >/dev/null 2>&1); then
    fail=$((fail + 1))
    echo "FAIL: -dash.txt want exit 1 got 0"
  else
    pass=$((pass + 1))
  fi
  # Several files in one call: each hit is reported, whatever its name, also next to a file that cannot be read.
  cp "$dir/gh.txt" "$dir/sp ace.txt"
  cp "$dir/gh.txt" "$dir/new
line.txt"
  for extra in clean.txt unreadable.txt; do
    out=$(cd "$dir" && bash "$self" clean.txt -dash.txt "sp ace.txt" "new
line.txt" ./gh.txt "$extra" 2>&1)
    if [[ $out == *"ERROR: -dash.txt:1 "* && $out == *"ERROR: sp ace.txt:1 "* && $out == *"line.txt:1 "* &&
      $out == *"ERROR: ./gh.txt:1 "* && $out != *"ERROR: clean.txt"* ]]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      echo "FAIL: several files with $extra: $out"
    fi
  done

  # Very long lines in a call with several files: the file selection must stay fast and keep every hit.
  { head -c 2500000 /dev/zero | tr '\0' a | sed 's/a/a /g'; cat "$dir/gh.txt"; } >"$dir/long-line.txt"
  { head -c 3000000 /dev/zero | tr '\0' a; printf ' '; cat "$dir/gh.txt"; } >"$dir/long-word.txt"
  { printf 'key='; head -c 1500000 /dev/zero | tr '\0' a | sed 's/a/a1/g'; printf '\n'; } >"$dir/long-key.txt"
  out=$(cd "$dir" && timeout 30 bash "$self" long-line.txt long-word.txt long-key.txt 2>&1)
  got=$?
  if [ "$got" -eq 1 ] && [[ $out == *"long-line.txt:1 "* && $out == *"long-word.txt:1 "* && $out == *"long-key.txt:1 "* ]]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: long lines in several files: want exit 1 within 30 s, got $got"
  fi

  # A caller's own placeholder pattern still matches inside a value, and never the key.
  printf 'API_%s=%sEXAMPLE\n' KEY "$tok2" >"$dir/custom-value.txt"
  printf 'EXAMPLE_%s=%s\n' KEY "$tok2" >"$dir/custom-key.txt"
  for name in custom-value:0 custom-key:1; do
    SECRETS_PLACEHOLDER_RE=EXAMPLE bash "$self" "$dir/${name%:*}.txt" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq "${name#*:}" ]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      echo "FAIL: ${name%:*} want exit ${name#*:} got $got"
    fi
  done

  if [ "$fail" -ne 0 ]; then
    echo "self-test: $fail failed, $pass passed"
    exit 1
  fi
  echo "self-test: $pass passed"
  exit 0
}

if [ "${1:-}" = --self-test ]; then
  self_test
fi

status=0

files=()
paths=()
for file in "$@"; do
  [ -f "$file" ] || continue
  [[ $file =~ $EXCLUDE_RE ]] && continue
  files+=("$file")
  # "./" keeps a name like -x or - from reading as an option or as stdin.
  [[ $file == /* ]] && paths+=("$file") || paths+=("./$file")
done

# pick_files PASS_ARGS...: one grep -l per pattern over all files, with the flags scan_file uses (-a for -I, so a
# file is never dropped here as binary). Prints the matching names, NUL-separated. Fails on any grep error.
# shortcut: not one combined pattern, which backtracks for minutes on a line of some megabytes.
pick_files() {
  local flags re rc
  for flags in -E:"$TOKEN_RE" -E:"$KEYED_RE" -iE:"$XML_RE" -iE:"$AWS_RE" -iE:"$ASSIGN_RE"; do
    re="${flags#*:}"
    rc=0
    grep "${flags%%:*}" -la --null -e "$re" -- "$@" || rc=$?
    [ "$rc" -le 1 ] || return 1
  done
}

# Only the files some pattern matches are worth scanning. Any grep error (an unreadable file, too many names) scans all.
if [ "${#files[@]}" -gt 0 ] && list=$(mktemp); then
  if pick_files "${paths[@]}" >"$list" 2>/dev/null; then
    files=()
    while IFS= read -r -d '' file; do
      files+=("${file#./}")
    done < <(sort -zu "$list")
  fi
  rm -f "$list"
fi

for file in ${files[@]+"${files[@]}"}; do
  scan_file "$file" || status=1
done

if [ "$status" -ne 0 ]; then
  cat >&2 <<'EOF'

Refusing to commit a credential into the worktree.

Credential state does not belong in git: keep it out of tracked files, or
commit a placeholder and substitute the real value at deploy time.

If this is a false positive, widen the placeholder pattern
(SECRETS_PLACEHOLDER_RE, or the module's placeholderRegex option).
EOF
fi

exit "$status"
