# 122 — Does `String.Replace` replace every occurrence?

Type: grilling
Status: open — [ENG-1119](https://linear.app/davewil/issue/ENG-1119). Raised 2026-12-03 by the
F76 build ([ENG-455](https://linear.app/davewil/issue/ENG-455), in part); round 1 asked, one
question
Blocked by: —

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
is. `string:replace/4` answers the pieces around each replacement as a list,
`[<<"a">>, <<"-">>, <<"b c">>]`, and ENG-455 has every `String` row return a `string`, so the
function joins them with `unicode:characters_to_binary/1`. That is a form the compiler writes
where 96 Q1 preferred the OTP function alone. 118 Q3 took a generated row for `List.Insert`
because no OTP function inserts at an index; here one does everything but the join. The beam
still imports `string:replace/4`, and `check-reserved-qualifiers.sh` gains that function in
`String`'s line.

The yes build exists. It is the `Replace` half of commit `f6b105f`, with eight tests, taken out
again by the commit after it.

## Decisions entry

<!-- Written when the ticket resolves. -->
