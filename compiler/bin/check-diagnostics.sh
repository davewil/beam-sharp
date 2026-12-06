#!/usr/bin/env bash
#
# The diagnostic is a term, and prose is a pure function of it (ticket 23 §1).
#
# WHY THIS EXISTS
# F16 moved 56 `io:format` calls out of `bsc.erl` and into `bs_diag`, so that
# every message the compiler can print is derived from a descriptor rather than
# written beside one. The drift that closes REOPENS SILENTLY: the next person to
# add a diagnostic can write `io:format(standard_error, "~s:~p: error: ...")` at
# the site that found the problem, and every test in the suite will still pass,
# because the prose will be right. There is no failing assertion to notice —
# only a term that no longer describes what the compiler said.
#
# That is the failure this repo has now found four times in four features (F11,
# F12, F14, F15) in its other form: a gate that reports something without
# looking at the thing. This one is pointed at the thing.
#
# WHAT IT CHECKS
#   1. NO DIAGNOSTIC-SHAPED MESSAGE OUTSIDE `bs_diag.erl`. The test is the shape
#      of the format string, not the call: a diagnostic names a source location,
#      so `~s:~p:~p: error:` and `~s:~p:~p: warning:` are its signature. The
#      middle `~p:` is optional in the pattern because F35 added the column and
#      the two-part spelling is still what a stray copied from an older file
#      would carry — both are the defect. This is deliberately narrower than
#      "no `io:format(standard_error, ...)` outside bs_diag", which would be
#      wrong — see the allowlist below.
#   2. EVERY TAG `descriptor/2` MINTS HAS A `message/1` CLAUSE. A tag with none
#      crashes at the moment it is reported. That is intended and is why
#      `message/1` has no generic catch-all: a renderer that could always print
#      *something* would let a new diagnostic ship looking like it had a message.
#   3. THE TWO CALL SITES STILL DELEGATE. `bsc:publish/2` must reach `bs_diag`.
#   4. A DIAGNOSTIC THAT NAMES A LINE NAMES A COLUMN. A position is both halves
#      (F35, ENG-297): an editor cannot underline a line number. The test is on
#      the format string because that is where the halves drift apart — a new
#      clause copied from a neighbour written before F35 renders `~s:~p:` and
#      prints half a position, while the term beside it still carries the
#      column and every test still passes.
#   5. THE JSON CHANNEL ROUND-TRIPS THE TERM (F47, ticket 23 §5). The built
#      `bsc` publishes the term for every module in `bin/fixtures/residual`
#      and `bin/fixtures/wire` — the second holds the programs whose
#      descriptor carries a list of integers that is NOT text, which the
#      first cut sent as control characters — the tree's own `bs_diag.erl`
#      encodes each one, and `json:decode` of
#      the result must equal the term normalised by a function written HERE,
#      not borrowed from `bs_diag` — a gate that asked the encoder to check
#      the encoder would agree with any encoder. This is the one check that
#      runs code rather than reading it, because the defect it names cannot
#      be read: an encoder that drops a key, or leaves a string as an array of
#      integers, compiles and prints something JSON-shaped.
#
# WHAT IS DELIBERATELY ALLOWED, AND WHY
# These write to stderr and are NOT diagnostics. Every one of them is about the
# invocation or the runtime, never about the source being compiled, and none can
# name a file and a line:
#
#   bsc.erl    usage text; `--diagnostics` given a bad value; `is a namespace,
#              not a module`; `cannot run more than one file`; `which function?`
#              and its neighbours — all about what you TYPED, and what they hand
#              back is a different command rather than a clause to write, which
#              is ticket 23 §4's own membership test.
#   bsc.erl    `crashed: ...` — a RUNNING program died. Ticket 23 §6 puts the
#              structured form of that on `error_info` in emitted code, which is
#              a separate decision with a size cost, and F16 does not build it.
#   bsc.erl    `compile: ...` — the Erlang compiler's own report, passed through
#              verbatim (it read `erlc: ...` while erlc was a subprocess; since
#              ENG-314 the same OTP `compile` module runs in-process). Wrapping
#              it would be claiming authorship of a message we did not write.
#              It is the LAST RESORT, not a channel: a program that reaches it
#              cleared `bs_check` and was refused by Erlang anyway, and that is
#              a defect in the checker (ENG-256, F41 — a call in a guard was
#              the first found; `check-guard-calls.sh` holds the class).
#   bs_repl.erl  the REPL's own echo. It renders messages the compiler already
#              produced; it does not produce any.
#
# An exclusion carries its reason, per the rule in `.github/workflows/ci.yml`.

set -euo pipefail
# BOTH OF THESE ARE ABSOLUTE BEFORE THE `cd`, and the second one is why. This
# script changes directory to `compiler/`, so a later `"$0"` — still the
# relative path it was invoked with — resolves against the wrong directory. The
# self-test below re-invokes this script, and with a relative `$0` every control
# failed, negative control included, which reads as a broken gate rather than a
# broken harness.
SELF="$(cd "$(dirname "$0")/.." && pwd)"
SELF_SH="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$SELF"

# `CHECK_DIAGNOSTICS_SRC` exists for the self-test below and names a copy of
# `src/` with one defect introduced. Nothing else sets it; unset, this reads the
# real sources exactly as before, from the same directory it always did.
SRC="${CHECK_DIAGNOSTICS_SRC:-src}"

# ---------------------------------------------------------------------------
# --self-test
#
# EIGHT CONTROLS, because this gate makes five separate claims (two of them
# in two spellings, and the round trip with three ways to fail it) and the
# one it exists for is the one a lazy control would skip.
#
# THAT ONE IS THE STRAY. F16 moved 56 `io:format` calls into `bs_diag`, and the
# drift reopens SILENTLY: the next person to add a diagnostic writes the
# `io:format` at the site that found the problem, every test still passes,
# because the PROSE is right — there is no failing assertion anywhere, only a
# term that no longer describes what the compiler said. A control for that is
# the whole reason to have one here.
#
# The other three are the two directions of the tag/message correspondence and
# the delegation of the call sites. Each red must carry its own sentence; they
# all print `ERROR:` and would otherwise stand in for one another.
#
# The controls copy the real `src/`, because check 2 diffs the actual minted and
# rendered tag sets and a fixture module would compare two empty lists.
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--self-test" ]; then
    CTL="$(mktemp -d)"
    trap 'rm -rf "$CTL"' EXIT

    # Captured, not piped: a control run is meant to exit 1, and `pipefail`
    # would report that status even when the sentence was found.
    # stdin is closed for each run: controls 7b and 7c are read from a heredoc
    # on stdin, and a run that read it would swallow 7c's row without a word.
    control() {
        CHECK_DIAGNOSTICS_SRC="$1" "$SELF_SH" 2>&1 </dev/null || true
    }
    fresh() { rm -rf "$1"; cp -R "$SELF/src" "$1"; }

    st_fail=0
    expect() {   # expect <sentence> <dir> <what the control built>
        case "$(control "$2")" in
            *"$1"*) ;;
            *) echo "SELF-TEST FAILED: $3 was not reported"
               st_fail=1 ;;
        esac
    }

    # CONTROL 1 — a diagnostic written where the problem was found. This is the
    # exact shape F16 removed, put back in a module that is not `bs_diag`.
    #
    # SINGLE TILDES. `~` is nothing special to `printf`, so the first draft's
    # `~~s:~~p:` landed in the file literally doubled — which is not the defect
    # shape, so the gate correctly ignored it and the control reported "cannot
    # fire" against a check that works. A control that does not build the defect
    # it names tests nothing but itself.
    fresh "$CTL/stray"
    printf '\nstray_report(F, L) ->\n    io:format(standard_error, "~s:~p: error: nope~n", [F, L]).\n' \
        >> "$CTL/stray/bs_check.erl"
    expect "a diagnostic is formatted outside bs_diag.erl" "$CTL/stray" \
        "a diagnostic formatted outside bs_diag"

    # CONTROL 1b — the same defect in the CURRENT house style. Control 1 builds
    # the pre-F35 two-part prefix, which is what a stray copied from an old file
    # carries; this one is what a stray copied from `bs_diag` as it stands today
    # carries. The pattern has to catch both, and a pattern that pinned the
    # column would have passed control 1 while missing every new stray.
    fresh "$CTL/stray3"
    printf '\nstray_report(F, L, C) ->\n    io:format(standard_error, "~s:~p:~p: error: nope~n", [F, L, C]).\n' \
        >> "$CTL/stray3/bs_check.erl"
    expect "a diagnostic is formatted outside bs_diag.erl" "$CTL/stray3" \
        "a diagnostic formatted outside bs_diag in the three-part spelling"

    # CONTROL 5 — a position printed with its column dropped. This is the shape
    # a new clause copied from a neighbour written before F35 would have, and
    # the term beside it would still carry the column, so no test would see it.
    fresh "$CTL/halved"
    printf '\n%%%% self-test control\n%%%% "~s:~p: error: nope~n"\n' \
        >> "$CTL/halved/bs_diag.erl"
    expect "a diagnostic prints a line with no column" "$CTL/halved" \
        "a position rendered without its column"

    # CONTROL 2 — a tag minted with no clause to render it. Left alone this
    # crashes at the moment the diagnostic is reported, which is intended
    # behaviour and exactly why nothing else would catch it first.
    fresh "$CTL/unrendered"
    printf '\n%%%% self-test control\n%%%% tag => never_rendered\n' \
        >> "$CTL/unrendered/bs_diag.erl"
    expect "descriptor/2 mints tags that message/1 cannot render" "$CTL/unrendered" \
        "a minted tag with no message clause"

    # CONTROL 3 — the other direction: prose nothing can produce, which reads as
    # a supported diagnostic to anyone grepping for one.
    fresh "$CTL/orphan"
    printf '\n%%%% self-test control\n%%%% #{tag := never_minted\n' \
        >> "$CTL/orphan/bs_diag.erl"
    expect "message/1 renders tags descriptor/2 never mints" "$CTL/orphan" \
        "a rendered tag nothing mints"

    # CONTROL 4 — the call site stops delegating.
    fresh "$CTL/undelegated"
    sed -i.bak 's/bs_diag:emit/bs_diag_emit_removed/g' "$CTL/undelegated/bsc.erl"
    rm -f "$CTL/undelegated/bsc.erl.bak"
    expect "bsc.erl no longer reports through bs_diag" "$CTL/undelegated" \
        "a call site that stopped delegating"

    # CONTROL 6 — an encoder that drops a key (F47). The JSON it prints is
    # well formed and every other check is green; only the round trip sees
    # it. The `sed` must land, or the control tests nothing but itself, so
    # its landing is asserted before the expectation is.
    fresh "$CTL/dropped"
    sed -i.bak 's/json:encode(wire(Tag, tag, Desc))/json:encode(wire(Tag, tag, maps:remove(tag, Desc)))/' \
        "$CTL/dropped/bs_diag.erl"
    rm -f "$CTL/dropped/bs_diag.erl.bak"
    if ! grep -q 'maps:remove(tag, Desc)' "$CTL/dropped/bs_diag.erl"; then
        echo "SELF-TEST FAILED: control 6 could not build its defect — the encoder"
        echo "                  is no longer spelled \`json:encode(wire(Tag, tag, Desc))\`"
        st_fail=1
    fi

    # CONTROL 7 — the roster forgotten: an encoder that sends every integer
    # list as text. This is the first cut's defect exactly, and the residual
    # fixtures alone cannot see it; the `wire` fixtures are why it is red.
    fresh "$CTL/textual"
    sed -i.bak 's/^\(integer_list([a-z_]*, [a-z_]*)  *\)-> true;$/\1-> false;/' \
        "$CTL/textual/bs_diag.erl"
    rm -f "$CTL/textual/bs_diag.erl.bak"
    if grep -q '^integer_list(.*-> true;' "$CTL/textual/bs_diag.erl" \
       || [ "$(grep -c '^integer_list(.*-> false;' "$CTL/textual/bs_diag.erl")" -lt 4 ]; then
        echo "SELF-TEST FAILED: control 7 could not build its defect — the roster"
        echo "                  is no longer spelled \`integer_list(TAG, KEY) -> true;\`"
        st_fail=1
    fi
    expect "the JSON channel does not round-trip the term" "$CTL/textual" \
        "an encoder that sends the declared arities as text"

    # CONTROLS 7b and 7c — one of the two rows added on 2026-12-06 forgotten,
    # and every other row kept. Three fixtures still round-trip each time, so
    # 7b is red only because `Sized` is among them and 7c only because
    # `Marked` is.
    while read -r dir tag key; do
        fresh "$CTL/$dir"
        sed -i.bak "s/^\\(integer_list($tag, $key)  *\\)-> true;\$/\\1-> false;/" "$CTL/$dir/bs_diag.erl"
        rm -f "$CTL/$dir/bs_diag.erl.bak"
        if [ "$(grep -c '^integer_list(.*-> false;' "$CTL/$dir/bs_diag.erl")" -ne 1 ]; then
            echo "SELF-TEST FAILED: the control for $tag could not build its defect — the row"
            echo "                  is no longer spelled \`integer_list($tag, $key) -> true;\`"
            st_fail=1
        fi
        expect "the JSON channel does not round-trip the term" "$CTL/$dir" \
            "an encoder that sends the arities under $tag as text"
    done <<'CONTROLS'
sized unknown_reserved_operation declared
marked no_second_form takes
CONTROLS

    # CONTROL 8 — a string left as integers: the conversion that is the whole
    # of this feature's compiler delta, removed. `json:encode` on the raw
    # term succeeds and emits an integer array for every charlist, which is
    # exactly what the platform did before F47 and what check 5 must refuse.
    fresh "$CTL/unconverted"
    sed -i.bak 's/^                true  -> unicode:characters_to_binary(L);$/                true  -> L;/' \
        "$CTL/unconverted/bs_diag.erl"
    rm -f "$CTL/unconverted/bs_diag.erl.bak"
    if grep -q 'unicode:characters_to_binary(L)' "$CTL/unconverted/bs_diag.erl"; then
        echo "SELF-TEST FAILED: control 8 could not build its defect — the conversion"
        echo "                  is no longer spelled \`true  -> unicode:characters_to_binary(L);\`"
        st_fail=1
    fi
    expect "the JSON channel does not round-trip the term" "$CTL/unconverted" \
        "an encoder that leaves a string as integers"
    expect "the JSON channel does not round-trip the term" "$CTL/dropped" \
        "an encoder that drops a key"

    # NEGATIVE CONTROL — the sources as committed.
    fresh "$CTL/clean"
    if CHECK_DIAGNOSTICS_SRC="$CTL/clean" "$SELF_SH" > /dev/null 2>&1; then :; else
        echo "SELF-TEST FAILED: the sources as committed were rejected, so this gate"
        echo "                  would fail every clean tree and be removed"
        st_fail=1
    fi

    if [ "$st_fail" -eq 0 ]; then
        echo "self-test: reported the stray diagnostic, the unrenderable tag, the"
        echo "           orphaned message, the broken delegation, and the encoder"
        echo "           that drops a key, sends arities as text, or leaves a"
        echo "           string as integers; accepted the committed sources — the"
        echo "           gate discriminates"
        exit 0
    fi
    exit 1
fi

fail=0
say() { printf '%s\n' "$*"; }

# --- 1. No diagnostic-shaped message outside bs_diag -------------------------

say "==> diagnostics are written in one place"
strays=$(grep -rn '~s:~p:\(~p:\)\? \(error\|warning\):' "$SRC"/ --include='*.erl' \
             | grep -v "^$SRC/bs_diag\.erl:" || true)
if [ -n "$strays" ]; then
    say "ERROR: a diagnostic is formatted outside bs_diag.erl:"
    say "$strays"
    say ""
    say "  A message that names a file and a line is a diagnostic, and a"
    say "  diagnostic is a term first (ticket 23 §1). Add a descriptor/2 clause"
    say "  and a message/1 clause in bs_diag.erl instead, so the term and the"
    say "  prose cannot drift."
    fail=1
else
    say '    ok — no file:line-shaped message outside bs_diag.erl'
fi

# --- 2. Every minted tag has a message clause --------------------------------

say "==> every tag the compiler mints can be rendered"
minted=$(grep -o 'tag => [a-z_]*' "$SRC"/bs_diag.erl | sed 's/tag => //' | sort -u)
rendered=$(grep -o '#{tag := [a-z_]*' "$SRC"/bs_diag.erl | sed 's/#{tag := //' | sort -u)

missing=$(comm -23 <(printf '%s\n' "$minted") <(printf '%s\n' "$rendered"))
if [ -n "$missing" ]; then
    say "ERROR: descriptor/2 mints tags that message/1 cannot render:"
    # The split is deliberate: one tag per line, each indented. Quoting would
    # print the whole list as a single argument and indent only the first line.
    # shellcheck disable=SC2086
    printf '      %s\n' $missing
    say ""
    say "  message/1 has no catch-all on purpose, so this crashes at the moment"
    say "  the diagnostic is reported rather than printing something generic."
    fail=1
fi

# The other direction is a real defect too: a message nothing can produce is
# dead prose, and it reads as a supported diagnostic to anyone grepping for one.
orphaned=$(comm -13 <(printf '%s\n' "$minted") <(printf '%s\n' "$rendered"))
if [ -n "$orphaned" ]; then
    say "ERROR: message/1 renders tags descriptor/2 never mints:"
    # Deliberate split, as above.
    # shellcheck disable=SC2086
    printf '      %s\n' $orphaned
    fail=1
fi

if [ -z "$missing" ] && [ -z "$orphaned" ]; then
    say "    ok — $(printf '%s\n' "$minted" | grep -c .) tags, minted and rendered"
fi

# --- 3. The call sites still delegate ----------------------------------------

say "==> bsc reports through bs_diag"
if grep -q 'bs_diag:emit' "$SRC"/bsc.erl && grep -q 'bs_diag:descriptor' "$SRC"/bsc.erl; then
    say "    ok — bsc:publish/2 reaches bs_diag"
else
    say "ERROR: bsc.erl no longer reports through bs_diag."
    fail=1
fi

# --- 4. A diagnostic that names a line names a column ------------------------
#
# The two halves of a position travel together. `bs_diag` is the only file that
# may render one, so the whole check is one grep over it: the two-part prefix
# is the pre-F35 spelling and nothing may still be written that way.

say "==> a diagnostic that names a line names a column"
halved=$(grep -n '"~s:~p: ' "$SRC"/bs_diag.erl || true)
if [ -n "$halved" ]; then
    say "ERROR: a diagnostic prints a line with no column:"
    say "$halved"
    say ""
    say "  A position is a line AND a column (F35). The header is"
    say "  \`~s:~p:~p: \`, and the clause head reads \`column := C\` beside"
    say "  \`line := L\`. A term that carries the column while the prose drops"
    say "  it leaves the two disagreeing about what the compiler knows."
    fail=1
else
    say "    ok — every rendered position names both halves"
fi

# --- 5. The JSON channel round-trips the term (F47) --------------------------
#
# The term comes from the BUILT escript, which is the compiler as it stands;
# the encoder comes from `$SRC/bs_diag.erl`, which is the tree under test (or
# a control's copy of it). `bs_diag` compiles alone — no include, and `json/1`
# reaches nothing outside stdlib — so one `erlc` is the whole build. One boot
# of `bsc` for every fixture, through `--batch`, rather than one each.
#
# The Erlang runs from the scratch directory and never from `compiler/`:
# `C.beam` there shadows stdlib's `c` module and the VM dies during boot.

say "==> the JSON channel round-trips the term"
BSC="$SELF/_build/default/bin/bsc"
if [ ! -x "$BSC" ]; then
    say "ERROR: no built bsc at $BSC — run rebar3 escriptize."
    say "  The round trip needs the term the compiler publishes, and grading"
    say "  nothing is not a pass."
    fail=1
else
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    if ! erlc -o "$WORK" "$SRC/bs_diag.erl" > "$WORK/erlc.log" 2>&1; then
        say "ERROR: $SRC/bs_diag.erl does not compile:"
        cat "$WORK/erlc.log"
        fail=1
    else
        : > "$WORK/manifest"
        for FIXTURES in "$SELF/bin/fixtures/residual" "$SELF/bin/fixtures/wire"; do
            for dir in "$FIXTURES"/*/; do
                mod="${dir%/}"
                id="$(basename "$mod")"
                printf 'entry %s\narg --diagnostics\narg term\narg --src-root\narg %s\narg -o\narg %s\narg %s\nend\n\n' \
                    "$id" "$FIXTURES" "$WORK/out-$id" "$mod" >> "$WORK/manifest"
            done
        done
        "$BSC" --batch "$WORK/manifest" "$WORK/results" > /dev/null 2>&1 || true
        cat "$WORK"/results/*.stdout > "$WORK/terms" 2>/dev/null || true

        cat > "$WORK/roundtrip.erl" <<'ERL'
-module(roundtrip).
-export([main/0]).

main() ->
    {ok, B} = file:read_file("terms"),
    Lines = [L || L <- string:split(string:trim(binary_to_list(B)), "\n", all),
                  L =/= ""],
    case Lines of
        [] -> io:format("no terms: the fixtures published no diagnostic~n"), halt(2);
        _  -> ok
    end,
    Bad = lists:filtermap(fun check/1, Lines),
    case Bad of
        [] ->
            io:format("~p terms round-trip~n", [length(Lines)]),
            halt(0);
        _ ->
            [io:format("MISMATCH~n  term: ~ts~n  json: ~ts~n", [L, J])
             || {L, J} <- Bad],
            halt(1)
    end.

check(L) ->
    {ok, Toks, _} = erl_scan:string(L ++ "."),
    {ok, Term} = erl_parse:parse_term(Toks),
    Json = iolist_to_binary(bs_diag:json(Term)),
    Tag = maps:get(tag, Term, undefined),
    case json:decode(Json) =:= wire(Tag, tag, Term) of
        true  -> false;
        false -> {true, {L, Json}}
    end.

%% The gate's own normaliser: ticket 77's mapping and F47's list rule, as a
%% consumer would write them. Not bs_diag's — except for the one fact the
%% term does not carry, which a consumer has to be told: `declared` under
%% the three arity tags, and `takes` under `no_second_form`, is a list of
%% integers, not text. That fact is stated
%% here by hand, and control 7 is the encoder forgetting it.
wire(Tag, _Key, M) when is_map(M) ->
    maps:from_list([{wire(Tag, K, K), wire(Tag, K, V)} || {K, V} <- maps:to_list(M)]);
wire(_Tag, _Key, []) ->
    [];
wire(Tag, Key, L) when is_list(L) ->
    case lists:all(fun erlang:is_integer/1, L) of
        true when Tag =:= name_arity_unfixed, Key =:= declared -> L;
        true when Tag =:= arity_not_declared, Key =:= declared -> L;
        true when Tag =:= unknown_reserved_operation, Key =:= declared -> L;
        true when Tag =:= no_second_form, Key =:= takes -> L;
        true  -> unicode:characters_to_binary(L);
        false -> [wire(Tag, Key, X) || X <- L]
    end;
wire(_Tag, _Key, A) when A =:= true; A =:= false; A =:= null ->
    A;
wire(_Tag, _Key, A) when is_atom(A) ->
    atom_to_binary(A, utf8);
wire(_Tag, _Key, X) ->
    X.
ERL
        if (cd "$WORK" && erlc roundtrip.erl > erlc2.log 2>&1 \
                && erl -noshell -pa "$WORK" -eval 'roundtrip:main()' > run.log 2>&1); then
            say "    ok — $(head -1 "$WORK/run.log")"
        else
            say "ERROR: the JSON channel does not round-trip the term:"
            cat "$WORK/erlc2.log" "$WORK/run.log" 2>/dev/null | sed 's/^/      /'
            say ""
            say "  The wire form is the platform's (ticket 77): json:encode of the"
            say "  term with its charlists as binaries, every key kept. A key the"
            say "  encoder drops, or a string it leaves as integers, is a term the"
            say "  consumer never received."
            fail=1
        fi
    fi
    rm -rf "$WORK"
fi

say ""
if [ "$fail" -eq 0 ]; then
    say "diagnostics: ok"
else
    say "diagnostics: FAILED"
fi
exit "$fail"
