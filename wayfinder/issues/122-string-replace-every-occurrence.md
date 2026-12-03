# 122 — Does `String.Replace` replace every occurrence?

Type: grilling
Status: resolved 2026-12-03 — [ENG-1119](https://linear.app/davewil/issue/ENG-1119). Raised
2026-12-03 by the F76 build ([ENG-455](https://linear.app/davewil/issue/ENG-455), in part); one
round, one question

## Why this is raised

[96](96-standard-environment-breadth.md) decided that a standard operation is the OTP function
that already does it (Q1), named as Elixir names it (Q2). It wrote `String.Split` out in full,
*"`String.Split` as `string:split(S, P, all)`"*, and named `Replace` in `String`'s roster with no
call beside it. ENG-455 gives the call as `string:replace/4`.

`string:replace/4`'s fourth argument says which occurrences are replaced: `leading`, `trailing`
or `all`. It has no default, and the three-argument `string:replace/3` replaces the first
occurrence only. No ticket says which one `String.Replace` is (grepped 2026-12-03), so a build
that picked would be making the decision, as [118](118-the-list-and-map-rows-that-need-a-decision.md)'s
five were. F76 built `String.Split` and held `Replace` back.

Measured on F76's build, OTP 28: `title |> String.Replace(" ", "-")` is refused, *"`String` has
no operation of that name"*.

## Round 1

**Q1. Does `String.Replace` replace every occurrence of the pattern?**

```csharp
module Slugs

public string Slug(string title)
Slug(title) -> title |> String.Replace(" ", "-")
```

Under yes, `Slug("a b c")` is `"a-b-c"`. The row is `string:replace(S, Pattern, Replacement,
all)`, which is what `String.Split` beside it does with its separator and what Elixir's
`String.replace/3` does by default (measured, Elixir 1.20.4). Under no, `Slug("a b c")` is
`"a-b c"`. The row is `string:replace/4` with `leading`, which is what OTP's own three-argument
form does.

Compiler delta, the same either way but for that one atom: one row in
`bs_check:declared_rows/0`, `{'String', 'Replace', 3}`, with the signature
`string Replace(string s, string pattern, string replacement)`, and one
`bs_emit:reserved_form/1` clause.

The row is `generated`, a local function written into the module that calls it, as `List.Insert`
is. Neither answer avoids that, and this question does not ask it: ENG-455 names
`string:replace/4` and has every `String` row return a `string`, and that function answers the
pieces around each replacement as a list (`[<<"a">>, <<"-">>, <<"b c">>]` under `leading`, five
pieces under `all`). So the function joins them with `unicode:characters_to_binary/1`. It is
stated here because 96 Q1 preferred the OTP function alone to a form the compiler writes, and
this row is the OTP function and one line more. The beam still imports `string:replace/4`, and
`check-reserved-qualifiers.sh` gains that function in `String`'s line and a stub for a beam
that calls only one of the two.

The yes build exists. It is the `Replace` half of commit `f6b105f` (*F76: String.Split and
String.Replace over OTP's string*), with eight tests, taken out again when this ticket was
raised.

**Answered 2026-12-03 (David): Q1 yes.** The lean put to him that day was yes. It was given in
the session, as one row of a table with no reasons beside it, and was not in this file. His
words were *"Accept recommendations"*, given once to this ticket, to
[120](120-reading-a-file.md), [123](123-what-a-failed-conversion-raises.md) and
[124](124-where-sort-by-lives.md), and to [ENG-1122](https://linear.app/davewil/issue/ENG-1122).
So `String.Replace` replaces every occurrence: `Slug("a b c")` is `"a-b-c"`, and the row is
`string:replace(S, Pattern, Replacement, all)`.

That is all the question asked. The round also says the row is a generated function that joins
OTP's pieces into a `string`, under either answer, and says *"this question does not ask it"*.
So the join is the cost the round stated, and not something this answer decided.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Does `String.Replace` replace every occurrence?](issues/122-string-replace-every-occurrence.md)
  — **`String.Replace` replaces every occurrence of the pattern: the row is
  `string:replace(S, Pattern, Replacement, all)`.** It is what `String.Split` beside it does
  with its separator and what Elixir's `String.replace/3` does by default. Ticket
  [96](issues/96-standard-environment-breadth.md) named `Replace` in `String`'s roster with no
  call beside it, and `string:replace/4`'s fourth argument has no default. The round stated one
  cost and did not ask it: under either answer the row is a generated function that joins the
  pieces OTP answers into a `string` with `unicode:characters_to_binary/1`. Raised 2026-12-03 by
  the F76 build, which held the row back; resolved the same day by David in one round of one
  question. Not built — [ENG-455](https://linear.app/davewil/issue/ENG-455). The build exists
  as the `Replace` half of commit `f6b105f`, with eight tests, taken out when this was raised.
```
