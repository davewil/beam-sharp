#!/usr/bin/env bash
#
# Tests for the Advent of Code tooling: aoc/bin/day.sh, aoc/bin/fetch.sh, and
# the B# modules they run (Check, Input, PuzzleText).
#
#   aoc/bin/test-tooling.sh
#
# Every test drives a script or a module the way a person does: a command line
# in, output and an exit status out. Those hold while a script is rewritten
# and its behaviour kept.
#
# fetch.sh has a second way out, the curl call it makes, so some of its tests
# read the arguments and the config that curl was given. Those are the tests
# here that know how a script is written: how a config line is spelled, that
# `-q` comes first, and two lists of what curl may be given, which fail on
# anything else. A rewrite of fetch.sh that spells an option another way, `-s`
# for `--silent`, has to change them. That is the price of a test that no
# spelling of "follow redirects" gets past.
#
# Three things get past them, and ENG-1127 says what each would take. They do
# not read the environment curl is run in, so a proxy named there passes. They
# look for the session as it is written, so one cut in two or encoded before
# it went into an argument passes. And they read curl's arguments only, so the
# session in the arguments of some other program fetch.sh ran passes.
#
# EVERY FIXTURE IS MADE UP. No puzzle text, input, worked example or answer is
# in this file. The days are in a year with no puzzles, and the page
# PuzzleText converts was written for this test.
#
# NOTHING LEAVES THE MACHINE. fetch.sh runs with a `curl` of this file's own
# first on PATH. That one records how it was called and answers from files, so
# no request is made. The session it is handed is a made-up value in a made-up
# config directory, and yours is never read.
#
# This is not one of the repository's gates and bin/verify.sh does not run it:
# it needs a built compiler and about fifteen seconds. Exits 1 if any test
# failed.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BSC="$ROOT/compiler/_build/default/bin/bsc"

if [ ! -x "$BSC" ]; then
  echo "No compiler at compiler/_build/default/bin/bsc." >&2
  echo "Build it: (cd compiler && rebar3 escriptize)" >&2
  exit 1
fi

# A copy of the tooling in a tree of its own. Both scripts find the repository
# from where they are, so the copies run unchanged and write only here.
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
YEAR="$T/aoc/2099"
SHIM="$T/shim"
mkdir -p "$T/aoc/bin" "$YEAR" "$SHIM" "$T/conf/adventofcode" "$T/home" "$T/beam"
ln -s "$ROOT/compiler" "$T/compiler"
ln -s "$ROOT/aoc/tools" "$T/aoc/tools"
cp "$ROOT/aoc/bin/day.sh" "$ROOT/aoc/bin/fetch.sh" "$T/aoc/bin/"
cp -R "$ROOT/aoc/2026/Check" "$ROOT/aoc/2026/Input" "$YEAR/"

failures=0
out=""
status=0

# The session fetch.sh is handed. A failure prints what a script printed and
# what curl was given, and this value is taken out of all of it, wherever it
# turned up.
SESSION="madeUpSession0123456789"

ok() { echo "  ok    $1"; }
bad() {
  echo "  FAIL  $1"
  shift
  printf '%s\n' "$@" | sed -e "s/$SESSION/(the session)/g" -e 's/^/          /'
  failures=$((failures + 1))
}

# run COMMAND... — run it, keeping what it printed in `out` and how it ended
# in `status`.
run() {
  set +e
  out="$("$@" 2>&1)"
  status=$?
  set -e
}

status_is() { # NAME WANT
  if [ "$status" = "$2" ]; then ok "$1"; else bad "$1" "exit status $status, wanted $2" "$out"; fi
}
has() { # NAME TEXT
  if grep -qF -- "$2" <<<"$out"; then ok "$1"; else bad "$1" "the output lacks: $2" "$out"; fi
}
lacks() { # NAME TEXT
  if grep -qF -- "$2" <<<"$out"; then bad "$1" "the output holds: $2" "$out"; else ok "$1"; fi
}
file_has() { # NAME FILE TEXT
  if grep -qF -- "$3" "$2" 2>/dev/null; then ok "$1"; else bad "$1" "${2#"$T"/} lacks: $3"; fi
}
# A file that is not there fails this: it would otherwise pass for the wrong
# reason.
file_lacks() { # NAME FILE TEXT
  if [ ! -e "$2" ]; then
    bad "$1" "${2#"$T"/} is not there"
  elif grep -qF -- "$3" "$2"; then
    bad "$1" "${2#"$T"/} holds: $3"
  else
    ok "$1"
  fi
}
same() { # NAME GOT WANT
  if cmp -s "$2" "$3"; then ok "$1"; else bad "$1" "$(diff "$3" "$2" || true)"; fi
}
none() { # NAME FOUND
  if [ -z "$2" ]; then ok "$1"; else bad "$1" "$2"; fi
}

# ============================================================== day.sh

# new_day NN [PART_TWO] — a made-up day whose part one sums a file of
# integers. Its part two counts the file's lines, unless PART_TWO is `none`.
new_day() {
  local d="$YEAR/Day$1"
  mkdir -p "$d"
  printf 'module Day%s\n\nusing Input\nusing Check\n' "$1" > "$d/index.bs"
  {
    echo 'public int PartOne(binary path)'
    echo 'PartOne(path) -> List.Sum(Input.Ints(path))'
    if [ "${2:-}" != "none" ]; then
      echo
      echo 'public int PartTwo(binary path)'
      echo 'PartTwo(path) -> List.Length(Input.Lines(path))'
    fi
  } > "$d/day$1.bs"
  printf '1\n2\n3\n' > "$d/example.txt"
}

# a_test NN NAME BODY — add one test to a day.
a_test() {
  printf 'public Check.Verdict %s(binary example)\n%s(example) -> %s\n\n' "$2" "$2" "$3" \
    >> "$YEAR/Day$1/day$1_test.bs"
}

day() { run "$T/aoc/bin/day.sh" 2099 "$1"; }

echo "day.sh: a day whose tests pass"
new_day 01
a_test 01 TestPartOne 'Check.Equal(PartOne(example), 6)'
a_test 01 TestPartTwo 'Check.Equal(PartTwo(example), 2)'
a_test 01 TestEach 'Check.Each(Input.Ints(example), [1, 2, 3])'
printf '10\n\n20\n' > "$YEAR/Day01/example2.txt"
printf '4\n5\n' > "$YEAR/Day01/input.txt"
day 1
status_is "exits 0" 0
has "a test is run on example.txt" "pass  TestPartOne  (example.txt)"
has "a test named ...Two is run on example2.txt, and a blank line is no line" "pass  TestPartTwo  (example2.txt)"
has "a list of answers that all match passes" "pass  TestEach  (example.txt)"
has "part one is answered from input.txt" "part one: 9"
has "part two is answered from input.txt" "part two: 2"

echo "day.sh: a day with failing tests"
new_day 02
a_test 02 TestPartOne 'Check.Equal(PartOne(example), 6)'
a_test 02 TestWrong 'Check.Equal(PartOne(example), 7)'
a_test 02 TestCount 'Check.Each(Input.Ints(example), [1, 2])'
a_test 02 TestEach 'Check.Each(Input.Ints(example), [1, 5, 3])'
day 2
status_is "exits 1" 1
has "the passing test still passes" "pass  TestPartOne"
has "a wrong answer is shown as got and wanted" "FAIL  TestWrong  (example.txt)  (:fail, 6, 7)"
has "lists of different lengths are shown as the two lengths" "FAIL  TestCount  (example.txt)  (:count, 3, 2)"
has "the first answer that differs is the one shown" "FAIL  TestEach  (example.txt)  (:fail, 2, 5)"
has "a day with no input says so" "there is no input.txt"

echo "day.sh: failing tests whose names are more than letters"
new_day 03
a_test 03 TestPartOne 'Check.Equal(PartOne(example), 6)'
a_test 03 Test_Under 'Check.Equal(PartOne(example), 7)'
printf 'public Check.Verdict TestGeneric<T>(T example)\nTestGeneric(example) -> Check.Equal(1, 2)\n\n' \
  >> "$YEAR/Day03/day03_test.bs"
day 3
status_is "exits 1" 1
has "a name with an underscore is run and reported" "FAIL  Test_Under"
has "a name with a type parameter is run and reported" "FAIL  TestGeneric"

# `bsc --api` lists a module's functions in name order, and day.sh runs them in
# that order. `TestACrash` is named to come before `TestPartOne`, so that
# "the tests after it still run" has a test after it.
echo "day.sh: a test that crashes"
new_day 08
a_test 08 TestACrash 'Check.Equal(PartOne("nowhere.txt"), 6)'
a_test 08 TestPartOne 'Check.Equal(PartOne(example), 6)'
printf '4\n5\n' > "$YEAR/Day08/input.txt"
day 8
status_is "exits 1" 1
has "the crash is a failure" "FAIL  TestACrash"
has "the tests after it still run" "pass  TestPartOne"
has "and so do the parts" "part one: 9"

echo "day.sh: a day with no tests"
new_day 09
day 9
status_is "exits 1" 1
has "says there are none" "none: the module has no public function named Test"

echo "day.sh: a part that crashes"
new_day 04
a_test 04 TestPartOne 'Check.Equal(PartOne(example), 6)'
printf '4\nnot a number\n' > "$YEAR/Day04/input.txt"
day 4
status_is "exits 1" 1
has "the crash is not printed as an answer" "part one: CRASHED"
has "the other part is still answered" "part two: 2"

echo "day.sh: a part with a type parameter, which crashes"
new_day 10 none
a_test 10 TestPartOne 'Check.Equal(PartOne(example), 6)'
printf '\npublic int PartTwo<T>(T path)\nPartTwo(path) -> raise :boom\n' >> "$YEAR/Day10/day10.bs"
printf '4\n5\n' > "$YEAR/Day10/input.txt"
day 10
status_is "exits 1" 1
has "the part is found, and its crash is reported" "part two: CRASHED"

echo "day.sh: a day with part two not written yet"
new_day 05 none
a_test 05 TestPartOne 'Check.Equal(PartOne(example), 6)'
printf '4\n5\n' > "$YEAR/Day05/input.txt"
day 5
status_is "exits 0" 0
has "part one is answered" "part one: 9"
has "part two is reported as not written" "part two: not written yet"

echo "day.sh: a day with no worked example"
new_day 06
a_test 06 TestPartOne 'Check.Equal(PartOne(example), 6)'
rm "$YEAR/Day06/example.txt"
day 6
status_is "exits 1" 1
has "says there is no example" "there is no example.txt"

echo "day.sh: a day with no input"
new_day 07
a_test 07 TestPartOne 'Check.Equal(PartOne(example), 6)'
day 7
status_is "exits 0: a missing input is not a failure" 0
has "says there is no input" "there is no input.txt"

echo "day.sh: how it is called"
run "$T/aoc/bin/day.sh"
status_is "no arguments is a usage error" 2
day 99
status_is "a day with no module exits 1" 1
has "and says which module is missing" "No module at aoc/2099/Day99"

# ============================================================== Input

echo "Input: a file that cannot be read"
run "$BSC" --src-root "$YEAR" -o "$T/beam" "$YEAR/Input" Lines "\"$T/nowhere.txt\""
status_is "crashes" 1
has "with OTP's reason" "enoent"

echo "Input: the lines of a file"
printf 'one\n\ntwo\nthree' > "$T/lines.txt"
run "$BSC" --src-root "$YEAR" -o "$T/beam" "$YEAR/Input" Lines "\"$T/lines.txt\""
status_is "exits 0" 0
has "a blank line is dropped, and the last line needs no newline" '["one", "two", "three"]'
: > "$T/empty.txt"
run "$BSC" --src-root "$YEAR" -o "$T/beam" "$YEAR/Input" Lines "\"$T/empty.txt\""
if [ "$out" = "[]" ]; then ok "an empty file has no lines"; else bad "an empty file has no lines" "$out"; fi
run "$BSC" --src-root "$YEAR" --api "$YEAR/Input"
has "each line is text" "list<string> Lines(binary)"

echo "Input: a file that is not text"
printf 'one\n\377\376\n' > "$T/not-utf8.txt"
run "$BSC" --src-root "$YEAR" -o "$T/beam" "$YEAR/Input" Lines "\"$T/not-utf8.txt\""
status_is "crashes" 1
has "and says the file is not UTF-8" "input_is_not_utf8"

# ============================================================== PuzzleText

# A page with what a puzzle page has: two parts, emphasis, inline code with
# emphasis inside it, a list, the five entities, a block that ends in a
# newline and one that does not, an accepted answer between the parts, and
# paragraphs outside every part.
cat > "$T/page.html" <<'EOF'
<!DOCTYPE html>
<html><head><title>A made-up page</title></head><body>
<nav><p>Dropped: a paragraph <em>outside</em> every part.</p></nav>
<main>
<article class="day-desc"><h2>--- Part A: Made Up ---</h2><p>Plain &amp; <em>marked</em>, then <code>co<em>d</em>e</code>, then &lt;angle&gt; &quot;quoted&quot; it&#39;s &amp;lt; kept.</p>
<ul>
<li>first item</li>
<li>second item</li>
</ul>
<pre><code>block one
ends in a newline
</code></pre>
<p>Between the blocks.</p>
<pre><code>block two
does not</code></pre>
<p>After the blocks.</p>
</article>
<p>Your puzzle answer was <code>42</code>.</p>
<article class="day-desc"><h2 id="part2">--- Part B ---</h2><p>The second <em class="star">part</em>.</p>
</article>
<p>Dropped: a paragraph after the parts.</p>
</main></body></html>
EOF

cat > "$T/page.md" <<'EOF'
## --- Part A: Made Up ---

Plain & **marked**, then `code`, then <angle> "quoted" it's &lt; kept.

- first item
- second item

```
block one
ends in a newline
```

Between the blocks.

```
block two
does not
```

After the blocks.

Your puzzle answer was `42`.

## --- Part B ---

The second **part**.

EOF

# The same page as the site serves it signed out: part one only.
sed -e '/Your puzzle answer was/d' -e '/Part B/,/^<\/article>/d' "$T/page.html" > "$T/page-one-part.html"

echo "PuzzleText: a page becomes text"
run "$BSC" --src-root "$ROOT/aoc/tools" -o "$T/beam" "$ROOT/aoc/tools/PuzzleText" \
    Convert "\"$T/page.html\"" "\"$T/got.md\""
status_is "exits 0" 0
same "the text is the two parts and the accepted answer, and nothing else" "$T/got.md" "$T/page.md"

# ============================================================== fetch.sh

# A curl that makes no request. It records each call's arguments and the
# config it is given on stdin. An argument is written as the shell would quote
# it (`%q`), so each is one line of the record even when it holds a newline:
# written plainly, such an argument would read as two, and the option after it
# as its value. It writes a canned body where
# --output says, and prints a canned status. Which body and status is chosen
# by whether the URL asks for the input or the page.
cat > "$SHIM/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
S="$(dirname "$0")"
n=$(($(cat "$S/calls") + 1))
echo "$n" > "$S/calls"
printf '%q\n' "$@" > "$S/args.$n"
cat > "$S/stdin.$n"
out=""
while [ $# -gt 0 ]; do
  if [ "$1" = "--output" ]; then out="$2"; fi
  shift
done
kind="page"
if grep -q '^url = ".*/input"$' "$S/stdin.$n"; then kind="input"; fi
if [ -n "$out" ] && [ -f "$S/$kind.body" ]; then cp "$S/$kind.body" "$out"; fi
cat "$S/$kind.status"
EOF
chmod +x "$SHIM/curl"

# put_away — move the calls made so far out of the way, keeping them. The
# tests of one fetch then read only its own calls, and the tests at the end
# read every call there was.
mkdir -p "$SHIM/every"
scene=0
put_away() {
  local f
  scene=$((scene + 1))
  for f in "$SHIM"/args.* "$SHIM"/stdin.*; do
    if [ -e "$f" ]; then mv "$f" "$SHIM/every/$scene.$(basename "$f")"; fi
  done
}

# site PAGE_STATUS INPUT_STATUS [PAGE_BODY] — what the site answers next.
site() {
  put_away
  echo 0 > "$SHIM/calls"
  printf '%s' "$1" > "$SHIM/page.status"
  printf '%s' "$2" > "$SHIM/input.status"
  cp "${3:-$T/page.html}" "$SHIM/page.body"
  printf '7\n8\n9\n' > "$SHIM/input.body"
}
signed_in() { printf '%s\n' "$SESSION" > "$T/conf/adventofcode/session"; }
signed_out() { rm -f "$T/conf/adventofcode/session"; }
fetch() {
  run env PATH="$SHIM:$PATH" XDG_CONFIG_HOME="$T/conf" HOME="$T/home" "$T/aoc/bin/fetch.sh" "$@"
}
requests_are() { # NAME WANT
  local n
  n="$(cat "$SHIM/calls")"
  if [ "$n" = "$2" ]; then ok "$1"; else bad "$1" "$n request(s) made, wanted $2"; fi
}

echo "fetch.sh: how it is called"
site 200 200
signed_in
fetch
status_is "no arguments is a usage error" 2
fetch 99 1
status_is "a year that is not a year is a usage error" 2
requests_are "and neither makes a request" 0

echo "fetch.sh: a first fetch, signed in"
site 200 200
signed_in
fetch 2099 20
status_is "exits 0" 0
has "says what the page held" "puzzle.md: fetched. Parts shown: 2. Answers the site has accepted: 1."
has "says how long the input is" "input.txt: fetched, 3 lines."
same "puzzle.md is the page as text" "$YEAR/Day20/puzzle.md" "$T/page.md"
same "input.txt is what the site sent" "$YEAR/Day20/input.txt" "$SHIM/input.body"
requests_are "makes two requests" 2
file_has "the page is asked for by its URL" "$SHIM/stdin.1" 'url = "https://adventofcode.com/2099/day/20"'
file_has "the input is asked for by its URL" "$SHIM/stdin.2" 'url = "https://adventofcode.com/2099/day/20/input"'
file_has "the session reaches curl on stdin" "$SHIM/stdin.2" "Cookie: session=$SESSION"
lacks "the session is not printed" "$SESSION"

echo "fetch.sh: a second fetch"
site 200 200
fetch 2099 20
status_is "exits 0" 0
has "the puzzle is not fetched again" "puzzle.md: already here"
has "the input is not fetched again" "input.txt: already here."
requests_are "makes no request" 0

echo "fetch.sh: --refresh when the site shows fewer parts than are saved"
site 200 200 "$T/page-one-part.html"
fetch --refresh 2099 20
status_is "exits 1" 1
has "says the file was kept" "puzzle.md: kept as it was"
same "puzzle.md still has both parts" "$YEAR/Day20/puzzle.md" "$T/page.md"
requests_are "makes one request: the input is not fetched again" 1

echo "fetch.sh: the input is not there yet"
site 200 404
fetch 2099 21
status_is "exits 1" 1
has "says the day is not unlocked" "input.txt: not fetched. HTTP 404"
if [ -e "$YEAR/Day21/input.txt" ]; then bad "no input.txt is written"; else ok "no input.txt is written"; fi
requests_are "makes two requests, and does not ask again" 2

echo "fetch.sh: a fetch, signed out"
site 200 200 "$T/page-one-part.html"
signed_out
fetch 2099 22
status_is "exits 1: there is no input without a session" 1
has "says the page is part one only" "Signed out, so this is part one only."
has "says why there is no input" "input.txt: not fetched. No session is saved"
requests_are "makes one request" 1
file_lacks "which carries no cookie" "$SHIM/stdin.1" "Cookie"

echo "fetch.sh: --check"
site 200 200
signed_out
fetch --check 2099 20
status_is "with no session saved, exits 1" 1
has "and says so" "No session is saved"
requests_are "and makes no request" 0

site 200 200
signed_in
fetch --check 2099 20
status_is "a session the site accepts exits 0" 0
has "and says so" "The site accepted the saved session."
lacks "and does not print it" "$SESSION"
requests_are "after one request, though input.txt is already here" 1

site 200 400
fetch --check 2099 20
status_is "a session the site refuses exits 1" 1
has "and says so" "The site did not accept the saved session"
lacks "and does not print it" "$SESSION"
requests_are "after one request" 1

site 200 404
fetch --check 2099 20
status_is "a day that is not unlocked exits 1" 1
has "and says the day is the cause" "not unlocked"
lacks "and does not blame the session" "did not accept the saved session"
lacks "and does not print it" "$SESSION"
requests_are "after one request" 1

echo "fetch.sh: a saved session that is not a session"
site 200 200
printf 'made"up\n' > "$T/conf/adventofcode/session"
fetch 2099 23
status_is "exits 1" 1
has "says it must be saved again" "holds characters a session cookie never does"
lacks "and does not print it" 'made"up'
requests_are "and makes no request" 0

# ------------------------------------------------- every curl call made above
#
# These read every call the fetches above made, whichever part of fetch.sh
# made it: a plain fetch, --refresh, --check, signed in and signed out.
#
# curl can be told to follow a redirect in more ways than a list of them
# holds: `-L` alone or anywhere in a run of short options (`-s4L`, `-s#L`),
# `--location` and its longer forms, and any of those as a line of the config,
# with or without its dashes, after a space or a tab. So two of the tests say
# what curl may be given, and fail on anything else.

# known_call FILE — is this call made only of options known here? FILE holds
# one call, an argument to a line, as the stand-in wrote it. `--config` may only name stdin, since a
# file could hold anything, and `--proto` may only allow https.
known_call() {
  local arg takes=""
  [ -s "$1" ] || return 1
  while IFS= read -r arg; do
    case "$takes" in
      "") ;;
      --config) [ "$arg" = "-" ] || return 1; takes=""; continue ;;
      --proto)  [ "$arg" = "=https" ] || return 1; takes=""; continue ;;
      *)        takes=""; continue ;;
    esac
    case "$arg" in
      -q | --disable | --silent | --show-error) ;;
      --max-time | --proto | --output | --write-out | --config) takes="$arg" ;;
      *) return 1 ;;
    esac
  done < "$1"
  [ -z "$takes" ]
}
# The config: three kinds of line, each starting in the first column. The URL
# is spelled out to its end, a day's page or its input and nothing else. curl
# reads `{a,b}` and `[1-3]` in a URL as several URLs (measured with curl
# 8.7.1 on a config read from stdin), so "anything on this host" would let one
# line be two requests.
CONFIG='^(url = "https://adventofcode\.com/20[0-9][0-9]/day/[0-9][0-9]?(/input)?"|user-agent = "[^"]*"|header = "Cookie: session=[^"]*")$'

echo "fetch.sh: every curl call made above"
put_away
calls=("$SHIM"/every/*.args.*)
configs=()
for call in "${calls[@]}"; do
  # A call's config is the file of the same scene and number.
  config="${call%.args.*}.stdin.${call##*.args.}"
  if [ -e "$call" ] && [ -e "$config" ]; then configs+=("$config"); fi
done
if [ "${#configs[@]}" = 0 ] || [ "${#configs[@]}" != "${#calls[@]}" ]; then
  # Nothing below can say "ok" about calls that were never recorded.
  bad "there are curl calls to read, and each has its config" "$(ls "$SHIM/every")"
else
  ok "there are curl calls to read, and each has its config"

  # `-q` and `--disable` are one option, and it only works as the first.
  late=""
  unknown=""
  for call in "${calls[@]}"; do
    case "$(head -n 1 "$call")" in
      -q | --disable) ;;
      *) late="$late$(tr '\n' ' ' < "$call")"$'\n' ;;
    esac
    if ! known_call "$call"; then unknown="$unknown$(tr '\n' ' ' < "$call")"$'\n'; fi
  done
  none "every curl call starts by turning ~/.curlrc off" "$late"
  none "every curl call is made only of options known here, and none of those follows a redirect" "$unknown"

  # grep exits 1 when it finds nothing, and that is the only pass: 2 is a
  # file it could not read.
  run grep -lF -- "$SESSION" "${calls[@]}"
  status_is "the session is in no curl call's arguments" 1
  run grep -hvE "$CONFIG" "${configs[@]}"
  status_is "every line of curl's config is a day's page or input on adventofcode.com, the user agent or the cookie" 1

  # Every "makes N requests" above counted curl calls. That is a count of
  # requests only while a call asks for one URL, which is one `url` line that
  # the test above has seen is one URL.
  many=""
  for config in "${configs[@]}"; do
    urls="$(grep -c '^url = ' "$config" || true)"
    if [ "$urls" != 1 ]; then
      many="$many$urls in one call: $(grep '^url = ' "$config" | tr '\n' ' ' || true)"$'\n'
    fi
  done
  none "every curl call asks for one URL, so a count of calls is a count of requests" "$many"
fi

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures test(s) failed."
  exit 1
fi
echo "All tests passed."
