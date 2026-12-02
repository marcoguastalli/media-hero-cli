#!/usr/bin/env bash
#
# Export the logged-in Instagram session from Chromium to a Netscape
# cookies.txt file that media-hero-cli can use with --cookies.
#
# gallery-dl decrypts Chromium's cookie store through the macOS Keychain
# ("Chromium Safe Storage"). The export is a side effect of a run, so a
# --simulate run against one real post does it and proves the session works.
#
# Usage:
#   scripts/export-cookies.sh [output-file] [test-post-url]
#
# Defaults:
#   output-file    ~/Downloads/instagram-cookies.txt
#   test-post-url  first URL in ./urls.txt
#
# Cookie values are never printed. The file is created with 600 permissions.

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

OUT="${1:-$HOME/Downloads/instagram-cookies.txt}"
TEST_URL="${2:-}"
BROWSER="chromium/.instagram.com"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
URLS_FILE="$SCRIPT_DIR/../urls.txt"

die() {
  echo "error: $*" >&2
  exit 1
}

command -v gallery-dl >/dev/null 2>&1 \
  || die "gallery-dl not found (expected in ~/.local/bin, install with pipx)"

if [[ -z "$TEST_URL" ]]; then
  [[ -f "$URLS_FILE" ]] \
    || die "no test URL given and $URLS_FILE does not exist"
  TEST_URL="$(grep -m1 -Eo 'https://www\.instagram\.com/(p|reels?)/[A-Za-z0-9_-]+' "$URLS_FILE" || true)"
  [[ -n "$TEST_URL" ]] || die "no Instagram post URL found in $URLS_FILE"
fi

mkdir -p "$(dirname "$OUT")"

# Export into a private temp file next to the target, so a failed run never
# clobbers a working cookie file.
umask 077
TMP="$(mktemp "$(dirname "$OUT")/.instagram-cookies.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

echo "Exporting Chromium cookies (test post: $TEST_URL)"
LOG="$(gallery-dl --cookies-from-browser "$BROWSER" \
  --cookies-export "$TMP" \
  --simulate "$TEST_URL" 2>&1)" || true

# Show gallery-dl's own status lines, never anything cookie-shaped.
grep -E '^\[(cookies|instagram)\]' <<<"$LOG" \
  | grep -viE 'sessionid=|csrftoken=' || true

grep -q 'Extracted [1-9][0-9]* cookies' <<<"$LOG" \
  || die "no cookies extracted. Log into instagram.com in Chromium and retry."

grep -qiE 'redirect to login|login required' <<<"$LOG" \
  && die "Instagram redirected to login. The Chromium session has expired."

# A valid file has a non-empty sessionid (column 6 = name, column 7 = value).
awk -F'\t' '!/^#/ && NF>=7 && $6=="sessionid" && length($7)>0 {found=1}
  END {exit !found}' "$TMP" \
  || die "exported file has no sessionid. Log into instagram.com in Chromium."

grep -q '^# ' <<<"$LOG" \
  || echo "warning: test post listed no media; the session may be limited" >&2

mv -f "$TMP" "$OUT"
trap - EXIT
chmod 600 "$OUT"

echo "Cookies written to $OUT"
awk -F'\t' '!/^#/ && NF>=7 {print "  " $6, (length($7)>0 ? "ok" : "EMPTY")}' "$OUT"
echo "Delete this file when done: it holds your live Instagram session."
