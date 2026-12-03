#!/usr/bin/env bash
#
# Fetch one day's puzzle text and puzzle input from adventofcode.com.
#
#   aoc/bin/fetch.sh YEAR DAY             fetch what is not here yet
#   aoc/bin/fetch.sh --refresh YEAR DAY   fetch the puzzle text again
#   aoc/bin/fetch.sh --check YEAR DAY     ask the site whether the session works
#
# It writes two files under aoc/YEAR/DayNN/, and git ignores both, because
# Advent of Code asks that a posted repository carry neither:
#
#   puzzle.md   the puzzle as plain text
#   input.txt   your input
#
# curl does the transport and nothing else. Turning the page into text is a
# B# program, aoc/tools/PuzzleText, so this script needs a built compiler.
#
# THE URL SCHEME. DAY has no leading zero.
#
#   https://adventofcode.com/YEAR/day/DAY         the puzzle page
#   https://adventofcode.com/YEAR/day/DAY/input   your input, signed in only
#
# Signed out, the page holds part one. Signed in, it adds part two once part
# one is solved, and a "Your puzzle answer was N" line under each part the
# site has accepted. Those lines are kept in puzzle.md: they are the one check
# on a solution that nobody here wrote.
#
# THE SESSION. Inputs differ by account, so the input request carries the
# `session` cookie adventofcode.com sets when you sign in. It is read from
# ~/.config/adventofcode/session, which aoc/bin/session-wizard.sh writes and
# which is outside this repository. The cookie reaches curl on stdin, so it is
# never in a process's arguments; it is sent to adventofcode.com and nowhere
# else, because the host is fixed below and redirects are not followed (curl
# is run with -q, so a ~/.curlrc cannot ask it to follow them); and this
# script never prints it.
#
# WHAT IS FETCHED WHEN. An input never changes, so input.txt is fetched once
# and never again. puzzle.md is fetched once, and again only with --refresh,
# which is what you want after solving part one. One run makes at most two
# requests. With a usable session saved, --check makes exactly one whatever
# is already here. With none saved, or with one that holds characters a
# session never does, it makes none and says so.
#
# This script only reads. It does not submit an answer.
#
# aoc/bin/test-tooling.sh tests this script, with a curl that makes no request.

set -euo pipefail

HOST="https://adventofcode.com"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/adventofcode"
WIZARD="aoc/bin/session-wizard.sh"
BSC="$ROOT/compiler/_build/default/bin/bsc"

# The cookie and the User-Agent are written into a curl config, inside double
# quotes. Neither may hold a character that could end the quote or the line.
SAFE='^[A-Za-z0-9_.=%-]+$'

usage() {
  echo "usage: aoc/bin/fetch.sh [--refresh | --check] YEAR DAY" >&2
  exit 2
}

mode="fetch"
case "${1:-}" in
  --refresh) mode="refresh"; shift ;;
  --check)   mode="check";   shift ;;
esac
if [ $# -ne 2 ]; then usage; fi
if ! [[ "$1" =~ ^20[0-9][0-9]$ ]]; then usage; fi
if ! [[ "$2" =~ ^[0-9][0-9]?$ ]]; then usage; fi

year="$1"
day=$((10#$2))
dir="$ROOT/aoc/$year/$(printf 'Day%02d' "$day")"

session=""
if [ -r "$CONF/session" ]; then
  session="$(tr -d '[:space:]' < "$CONF/session")"
  if ! [[ "$session" =~ $SAFE ]]; then
    echo "The saved session holds characters a session cookie never does." >&2
    echo "Run $WIZARD to save it again." >&2
    exit 1
  fi
fi

# By convention an automated tool tells a site who runs it. What that says
# about you is yours to choose, so it is read from a file the wizard writes
# and falls back to a name that identifies nobody.
agent="aoc-fetch.sh (curl)"
if [ -r "$CONF/user-agent" ]; then
  chosen="$(head -n 1 "$CONF/user-agent" | tr -d '"\\\r')"
  if [ -n "$chosen" ]; then agent="$chosen"; fi
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# get PATH OUT — one GET, body to OUT, HTTP status on stdout. The cookie goes
# with it whenever one is saved.
get() {
  local path="$1" out="$2"
  {
    printf 'url = "%s%s"\n' "$HOST" "$path"
    printf 'user-agent = "%s"\n' "$agent"
    if [ -n "$session" ]; then
      printf 'header = "Cookie: session=%s"\n' "$session"
    fi
  } | curl -q --silent --show-error --max-time 30 --proto '=https' \
           --output "$out" --write-out '%{http_code}' --config -
}

# ----------------------------------------------------------------- --check
# The input request is the one the site refuses without a working session, so
# it is the one to ask. The body is thrown away. With a usable session saved
# this always makes its request: a check that read the files already here
# would pass on a dead session.
if [ "$mode" = "check" ]; then
  if [ -z "$session" ]; then
    echo "No session is saved; run $WIZARD." >&2
    exit 1
  fi
  status="$(get "/$year/day/$day/input" "$tmp/check.txt")"
  if [ "$status" = "200" ]; then
    echo "The site accepted the saved session."
    exit 0
  fi
  if [ "$status" = "404" ]; then
    # Measured 2026-12-03 with a working session: the site answers 404 for
    # the input of a day that is not open yet.
    echo "The input request answered HTTP 404: that day is not unlocked yet, or there is no such day." >&2
    echo "That says nothing about the session. Check against a day that is open." >&2
    exit 1
  fi
  echo "The site did not accept the saved session: the input request answered HTTP $status." >&2
  echo "Run $WIZARD to save a fresh one." >&2
  exit 1
fi

if [ ! -x "$BSC" ]; then
  echo "No compiler at compiler/_build/default/bin/bsc, and it is what turns the" >&2
  echo "page into text. Build it: (cd compiler && rebar3 escriptize)" >&2
  exit 1
fi

mkdir -p "$dir" "$tmp/beam"
failed=0

# ---------------------------------------------------------------- the puzzle
if [ "$mode" != "refresh" ] && [ -s "$dir/puzzle.md" ]; then
  echo "puzzle.md: already here. Use --refresh once part one is solved."
else
  status="$(get "/$year/day/$day" "$tmp/page.html")"
  if [ "$status" != "200" ]; then
    echo "puzzle.md: not fetched. The puzzle page answered HTTP $status." >&2
    if [ "$status" = "404" ]; then
      echo "  That day is not unlocked yet, or there is no such day." >&2
    fi
    failed=1
  else
    # The page becomes text in B#: aoc/tools/PuzzleText. bsc prints the
    # function's result, which is of no interest here; the file is the output.
    "$BSC" --src-root "$ROOT/aoc/tools" -o "$tmp/beam" "$ROOT/aoc/tools/PuzzleText" \
           Convert "\"$tmp/page.html\"" "\"$tmp/puzzle.md\"" > /dev/null
    if [ ! -s "$tmp/puzzle.md" ]; then
      echo "puzzle.md: not written. The page held no puzzle text PuzzleText could find." >&2
      exit 1
    fi
    parts="$(grep -c '^## ' "$tmp/puzzle.md" || true)"
    accepted="$(grep -c 'Your puzzle answer was' "$tmp/puzzle.md" || true)"
    had=0
    if [ -s "$dir/puzzle.md" ]; then
      had="$(grep -c '^## ' "$dir/puzzle.md" || true)"
    fi
    if [ "$parts" -lt "$had" ]; then
      # The page answers 200 signed out too, with part one only. Replacing a
      # two-part file with that would lose part two and say nothing.
      echo "puzzle.md: kept as it was. The page shows $parts part(s) and the saved file has $had," >&2
      echo "  which is how the page looks signed out. Try: aoc/bin/fetch.sh --check $year $day" >&2
      failed=1
    else
      mv "$tmp/puzzle.md" "$dir/puzzle.md"
      echo "puzzle.md: fetched. Parts shown: $parts. Answers the site has accepted: $accepted."
      if [ -z "$session" ]; then
        echo "  Signed out, so this is part one only."
      fi
    fi
  fi
fi

# ----------------------------------------------------------------- the input
if [ -s "$dir/input.txt" ]; then
  echo "input.txt: already here."
elif [ -z "$session" ]; then
  echo "input.txt: not fetched. No session is saved; run $WIZARD." >&2
  failed=1
else
  status="$(get "/$year/day/$day/input" "$tmp/input.txt")"
  case "$status" in
    200)
      mv "$tmp/input.txt" "$dir/input.txt"
      echo "input.txt: fetched, $(wc -l < "$dir/input.txt" | tr -d ' ') lines."
      ;;
    404)
      echo "input.txt: not fetched. HTTP 404: not unlocked yet, or no such day." >&2
      failed=1
      ;;
    *)
      echo "input.txt: not fetched. The input request answered HTTP $status." >&2
      echo "  If the day is unlocked, the session is the likely cause: aoc/bin/fetch.sh --check $year $day" >&2
      failed=1
      ;;
  esac
fi

exit "$failed"
