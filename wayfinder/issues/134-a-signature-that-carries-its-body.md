# 134 — May a signature carry its body?

Type: grilling
Status: resolved 2026-12-07 — [ENG-1160](https://linear.app/davewil/issue/ENG-1160). Raised and
decided 2026-12-07 by David, reading AoC 2026 Day 7.
Blocked by: —

## Why this is raised

David, of `aoc/2026/Day07/day07.bs`: the function names should carry the intent, and a function
of one clause writes its name twice for nothing. His example:

```csharp
private Row Equation(list<(string, int)> terms, (int, int) right)
Equation(terms, (x, y)) -> (NonZero(Map.ToList(terms |> List.Fold(Map.FromList([]), Add/2))), x, y)
```

He asked whether the clause block ([ticket 110](110-an-optional-clause-block.md)) should be the
default, or whether another form reads better. 110 left *"whether the block becomes preferred"*
open.

Day 7 has 30 functions. 13 have more than one clause, and a block serves those: the name is
written once. 17 have one clause, and 11 of those repeat the signature's parameter names exactly
in the head. For those a block is three lines where the named form was two.

**What today's compiler already takes** for that one function, each compiled on 2026-12-07 and
each returning `({"B" = -1}, 3, 4)` from the same call:

```csharp
// the signature's parameter names left out, which the grammar allows
private Row Equation(list<(string, int)>, (int, int))
Equation(terms, (x, y)) -> (NonZero(Map.ToList(terms |> List.Fold(Map.FromList([]), Add/2))), x, y)

// a block of one arm
private Row Equation(list<(string, int)>, (int, int)) {
    (terms, (x, y)) -> (NonZero(Map.ToList(terms |> List.Fold(Map.FromList([]), Add/2))), x, y)
}
```

The first still writes the name twice. The second writes it once and spends a line on a brace.

## Q1

**May a signature be followed by `->` and a body, as the whole of a one-clause function?** The
signature's parameter names are the clause's bindings, so nothing is written twice:

```csharp
private Pinned PinEach(list<Equation> equations) ->
    equations |> List.Fold(Map.FromList([]), Absorb/2)

private Pinned Absorb(Pinned pinned, Equation equation) ->
    PinOrAgree(pinned, WithoutPinnedNames(pinned, equation))

private Equation SumOf(list<(string, int)> terms, (int, int) equals) ->
    var (x, y) = equals
    var added = terms |> List.Fold(Map.FromList([]), AddTerm/2)
    Equation { Coeffs = WithoutZeros(Map.ToList(added)), X = x, Y = y }
```

**Under yes** these compile. Measured with a prototype (the grammar rule below, in a scratch copy
of the compiler at 4c62d68): Day 7 rewritten with 16 of its functions in this form gives both
accepted answers, passes its tests, and raises the same four errors as the pushed file.

**Under no** each is refused as it is today, `syntax error before: '->'`, and a one-clause
function stays a signature and a named clause, or a block of one arm.

### What the compiler gains under yes

- **The grammar.** `decl -> signature '->' body` in `bs_parser.yrl`, expanding to the signature
  and one named clause whose patterns are the signature's parameter names, the way a clause block
  expands. `yecc` reports 6 shift/reduce conflicts before the rule and 6 after. (Measured
  2026-12-07. Ticket 133's `raises` rule has since taken the grammar beneath it to 9, and the rule
  still adds none: 9 before and 9 after.)
- **A refusal for a second clause.** The prototype accepts a named clause written after one of
  these and only warns that it is unreachable. A block refuses a named clause beside it (110), and
  this form needs the same refusal, with a marker the checker can read as `clause_block` is.
- **A refusal for a parameter with no name.** `Equation(list<(string, int)>, (int, int)) -> ...`
  has nothing to bind. The prototype treats the parameter as `_`.
- **Diagnostics in the form written**, as 110 did for a block's arms.
- **The tree-sitter grammar, `LANGUAGE.md` §1 and §2, and a suite** for the form, both refusals
  and the diagnostics.

### What the form cannot do

- **A head that destructures or has a guard.** The signature holds names, not patterns. A
  one-clause function that takes a tuple apart binds it in the body, as `SumOf` does, and a
  function with a guard is a block.
- **It does not fix this**, which is refused today in every form: a bind that ends in a name,
  followed by a line that starts with `(`, reads as a call.

  ```csharp
  var (x, y) = right
  (NonZero(terms), x, y)        // parsed as right(NonZero(terms), x, y)
  ```

## Decision

**Q1 answered 2026-12-07 (David): yes.** A signature followed by `->` and a body is the whole of
a one-clause function, and the three programs under Q1 compile as written. The build is the
compiler change listed there, with both refusals.

## Still held

- Whether a block becomes the preferred form for a function of two or more clauses, which 110
  left open. It follows this answer.
- Whether the examples and the AoC days move to either form.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [A signature that carries its body](issues/134-a-signature-that-carries-its-body.md)
  — **A signature followed by `->` and a body is the whole of a one-clause function**, `private
  Pinned PinEach(list<Equation> equations) -> equations |> List.Fold(Map.FromList([]), Absorb/2)`,
  beside the named equations and the clause block ([110](issues/110-an-optional-clause-block.md)).
  The signature's parameter names are the clause's bindings, so the name and each parameter are
  written once. It is sugar for the signature and one named clause. A named clause for the same
  function is refused, as beside a block, and so is a parameter with no name. The signature holds
  names and not patterns: a function that destructures binds in its body, and one with a guard is
  a block. Raised and decided 2026-12-07 by David from AoC 2026 Day 7, where 17 of 30 functions
  have one clause and a block costs each a line
  ([ENG-1160](https://linear.app/davewil/issue/ENG-1160)). Still held: whether a block becomes the
  preferred form for two or more clauses, and whether the examples move.
```
