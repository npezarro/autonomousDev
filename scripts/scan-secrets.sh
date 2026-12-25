#!/usr/bin/env bash
# Fail if credentials or run logs are being added to this repository.
#   scan-secrets.sh <git-range>   scan every commit in the range, not only the net diff:
#                                 a file added and then removed stays readable in PR refs
#   scan-secrets.sh --tree        scan all tracked files
# Prints file names only, never the matched text.
set -euo pipefail

# GitHub push protection has no Discord webhook pattern, so it is covered here.
PATTERN='discord(app)?\.com/api/(v[0-9]+/)?webhooks/[0-9]{15,}/[A-Za-z0-9_-]{50,}'
PATTERN+='|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{50,}'
PATTERN+='|sk-(ant|proj)-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|xox[abprs]-[A-Za-z0-9-]{20,}'
PATTERN+='|-----BEGIN [A-Z ]*PRIVATE KEY-----'
PATTERN+='|(postgres(ql)?|mysql|mongodb(\+srv)?|redis)://[^:/@[:space:]]+:[^@[:space:]$<{]{8,}@'
LOGS='(^|/)logs?/.+|\.log$'

fail=0
report() { echo "::error::$1"; fail=1; }

if [ "${1:-}" = "--tree" ]; then
  while IFS= read -r f; do report "possible credential in $f"; done < <(git grep -lIE -e "$PATTERN" || true)
  while IFS= read -r f; do report "tracked log file $f"; done < <(git ls-files | grep -E "$LOGS" || true)
else
  range="${1:?usage: scan-secrets.sh <git-range> | --tree}"
  commits=$(git rev-list "$range")
  for c in $commits; do
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      if [[ "$f" =~ $LOGS ]]; then report "log file added in ${c:0:10}: $f"; fi
      # Count, not -q: an early exit would SIGPIPE git show and pipefail would hide the match.
      n=$(git show "$c:$f" | grep -acE -e "$PATTERN" || true)
      if [ "${n:-0}" -gt 0 ]; then report "possible credential in ${c:0:10}: $f"; fi
    done < <(git diff-tree --root -m --no-commit-id --name-only -r --diff-filter=d "$c" | sort -u)
  done
fi

[ "$fail" -eq 0 ] || { echo "Secret scan FAILED. Rotate anything real: removing the line does not remove it from history."; exit 1; }
echo "Secret scan passed."
