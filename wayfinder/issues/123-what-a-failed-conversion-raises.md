# 123 — What does `Int.FromString("1x")` raise?

Type: grilling
Status: resolved 2026-12-03 — [ENG-1120](https://linear.app/davewil/issue/ENG-1120). Raised
2026-12-03 ahead of building `Int.FromString`
([ENG-462](https://linear.app/davewil/issue/ENG-462), in part); one round, one question

## Why this is raised

[97](97-conversions.md) Q2 decided that a conversion that can fail is a pair, and that the plain
form *"crashes, naming the text"*. [96](96-standard-environment-breadth.md) Q3 and
[108](108-the-second-forms-spelling.md) both write a pair's crash as happening *"via `raise`"*.
ENG-462 gives the row as `binary_to_integer/1`, which raises a bare `badarg`, and 97's own words
for that are that it *"names nothing about the text"*. So the row catches `badarg` and raises
something that carries the text.

No ticket says what (grepped 2026-12-03: 12 §5, 15 §3, 48 Q8, 96 Q3, 97, 108), and two recorded
lines point at different terms. [15](15-error-model.md) §3 recommends *"an atom or a tagged
tuple"* for a raised reason. The same section makes a raised reason and a carried reason one
vocabulary, `Unwrap((:error, e)) -> raise e`, and the reason `Int.?FromString` carries is the
text alone (97 Q2). A build that picked would be making the decision, so `Int.FromString` is not
built. `Float.FromString`'s plain form meets the same question.

Measured on F76's build, OTP 28: `Int.FromString(f)` is refused, *"Int is called but never
imported"*.

## Round 1

**Q1. Does `Int.FromString("1x")` raise the tagged pair `(:badarg, "1x")`?**

```csharp
module Basket

public int Quantity(string field)
Quantity(f) -> Int.FromString(f)
```

Under yes, `bsc Basket Quantity '"1x"'` prints `crashed: badarg "1x"` and exits 1. The reason is
`(:badarg, "1x")`: 15 §3's tagged tuple, shaped as the platform shapes `{badkey, K}`, and `bsc`
already prints a two-element reason as its tag and its detail.

Under no, the reason is the text alone, the value `Int.?FromString("1x")` carries in its
`:error`, so the plain form is `Unwrap` of the marked one. `bsc` prints
`crashed: error:<<"1x">>`, which is Erlang's spelling of the string.

Both lines are measured: they are what `raise (:badarg, s)` and `raise s` print today.

Compiler delta, the same either way but for the raised term: `'Int'` joins
`bs_check:reserved_qualifiers/0`, so a user's module called `Int` stops compiling (96 Q6); one
row in `bs_check:declared_rows/0`, `{'Int', 'FromString', 1}`, with the signature
`int FromString(string s)`; and one `bs_emit:reserved_form/1` clause, a function written into
the module that calls it:

```erlang
'bs@Int@FromString@1'(S) ->
    try binary_to_integer(S)
    catch error:badarg -> erlang:error({badarg, S})    %% under no: erlang:error(S)
    end.
```

`check-reserved-qualifiers.sh` gains one line for `Int`, reading the beam's imports for
`erlang:binary_to_integer/1`.

**Answered 2026-12-03 (David): Q1 yes.** The lean put to him that day was `(:badarg, "1x")`. It
was given in the session, as one row of a table with no reasons beside it, and was not in this
file. His words were *"Accept recommendations"*, given once to this ticket, to
[120](120-reading-a-file.md), [122](122-string-replace-every-occurrence.md) and
[124](124-where-sort-by-lives.md), and to [ENG-1122](https://linear.app/davewil/issue/ENG-1122).
So `Int.FromString("1x")` raises `(:badarg, "1x")`, and `bsc` prints `crashed: badarg "1x"`.

Two things follow from the yes. The plain form is not `Unwrap` of `Int.?FromString`: the marked
form still carries the text alone in its `:error` (97 Q2), and the plain form raises the tagged
pair. And the question was asked of `Int.FromString` only. *Why this is raised* says
`Float.FromString`'s plain form meets the same question; it was not asked, so it is not answered
here.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [What does `Int.FromString("1x")` raise?](issues/123-what-a-failed-conversion-raises.md)
  — **`Int.FromString("1x")` raises the tagged pair `(:badarg, "1x")`: the row catches
  `binary_to_integer/1`'s bare `badarg` and raises one that carries the text, and `bsc` prints
  `crashed: badarg "1x"`.** It is ticket [15](issues/15-error-model.md) §3's tagged tuple,
  shaped as the platform shapes `{badkey, K}`. So the plain form is not `Unwrap` of
  `Int.?FromString`, whose `:error` still carries the text alone
  ([97](issues/97-conversions.md) Q2). Raised 2026-12-03 ahead of building the row; resolved
  the same day by David in one round of one question. Asked of `Int.FromString` only:
  `Float.FromString`'s plain form meets the same question and was not asked. Built — F77
  ([ENG-462](https://linear.app/davewil/issue/ENG-462), in part), 2026-12-03.
```
