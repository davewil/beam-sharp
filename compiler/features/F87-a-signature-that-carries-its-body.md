# F87 — A signature that carries its body

**Status**      **built 2026-12-08**, not closed · [ENG-1161](https://linear.app/davewil/issue/ENG-1161)
                — 27 tests in `signature_body_tests` (11 red before the build; 3 more red after
                the cold review, before its fixes: the false second error on an unnamed
                parameter, the warning a stray clause keeps, and the advice's key on the machine
                channel; 4 written green at the landing review, pinning what it found
                unpinned; 2 red at the review after the rebase, before its fix: the block advice
                printed where no clause was, and 1 written green there to pin a stray catch-all's
                arms. Run against the compiler without the feature, 24
                are red and 3 pass, the controls on forms that were already there: an unnamed
                parameter in the named form, the named form's own advice, and a guard after a
                signature) and a probe test in `corpus_tests`, red against the first roster pattern;
                `check-language.sh` gains a must-compile block and two `diagnoses:` blocks in §2,
                all three seen red first
**Implements**  [ticket 134](../../wayfinder/issues/134-a-signature-that-carries-its-body.md),
                resolved 2026-12-07. Decides nothing
**Depends on**  F63 (the clause block, whose expansion in the parser and whose refusal of a
                clause beside it this follows)
**Leaves**      whether a block becomes the preferred form for two or more clauses, and whether
                the examples move (both held by ticket 134)

## The program

```csharp
public int Area(int width, int height) -> width * height

private Pinned PinEach(list<Equation> equations) ->
    equations |> List.Fold(Map.FromList([]), Absorb/2)
```

is the same pair of functions as

```csharp
public int Area(int width, int height)
Area(width, height) -> width * height

private Pinned PinEach(list<Equation> equations)
PinEach(equations) -> equations |> List.Fold(Map.FromList([]), Absorb/2)
```

## The rule

A signature may be followed by `->` and a body. That is the whole of a one-clause function: the
signature's parameter names are the clause's bindings.

**It is sugar.** The parser expands it into the signature and one named clause whose patterns are
the parameter names, and records that the function was written this way. Everything downstream
reads those declarations, so checking, emission and `--api` cannot tell the two forms apart.
"Identical output" is measured as F63 measured it, on the abstract forms with every position set
to zero.

**It is the whole of its function.** A named clause with the same name and arity is refused as
`clause_beside_body`, at the clause. Coverage is still judged as written, as it is beside a block,
so a clause after the body is also warned unreachable: the body's clause takes every argument. A
clause before it draws no warning unless it takes every argument itself, and then the warning is
the body's. A second
signature of the same arity, in any form, is refused by the rule that already refuses one.

**Every parameter has a name.** A parameter written as a type alone gives the body nothing to
reach it by, and is refused as `body_needs_parameter_name`, at the signature, once for each such
parameter. The findings the checker collects from that function's clause are withheld until the
parameter is named: a return the signature does not declare, a callee handed an argument it does
not accept, an unreachable clause. The parser stood a wildcard where the name would bind, so such a
finding may judge that wildcard and not the program, and a body with a second fault of that kind
is told of it on the next compile. Two findings do not read the wildcard and are reported beside
the refusal: a named clause written beside the body, and an `assert` outside a test.

A fault that stops the compile where it is found is reported alone, in place of the refusal, as it
is alone in any function: a call into a module never imported, a type no declaration names, a
pattern written where it may not go, a signature declared twice. The refusal is reported once that
fault is mended.

**The signature holds names, not patterns.** A function that takes a value apart binds it in the
body. A guard after the signature is a syntax error; a function with a guard is a block.

**Diagnostics speak the form written.** Where a diagnostic prints a clause to add, a function
written this way gets an arm, as a block does, and a line saying its clauses then go in a block.
On the machine channel that descriptor carries `body: on_signature`. A diagnostic of the same kind
that has no clause to print carries neither the line nor the key: an argument that is not a
parameter handed over whole, a rejected value no pattern spells, a union on no parameter.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F87.1 | one module written in both forms: no parameter, one, two, a type variable, a body of several lines with a bind, and one name at two arities | the abstract forms are equal once positions are zeroed, the exports are equal, and every function returns the same values |
| F87.2 | the same module in both forms, through `bsc --api` | the two outputs are identical |
| F87.3 | a function with its body on its signature, and a named clause of the same name and arity after it, or before it | refused as `clause_beside_body` at the clause's own line, the only error where the clause has no fault of its own; the clause that can never match is warned unreachable, as it is beside a block |
| F87.4 | a function with its body on its signature, one of whose parameters has no name; one whose only parameter is an unnamed closed type; one with the arrow on the next line | refused as `body_needs_parameter_name` at the signature, naming the parameter by its position, once for each unnamed parameter, and nothing the checker collects from the clause is reported; with a named clause beside the body, or an `assert` in it, that error is reported too |
| F87.5 | a function with its body on its signature and a block function of the same name at another arity | compiles: arity makes them two functions |
| F87.6 | a function with its body on its signature that hands a callee an argument it does not accept, and one whose operand is a numeric union | each diagnostic prints arms with no function name, and says the clauses go in a block; the same two diagnostics with no clause to print, a literal argument and a union on no parameter, say nothing of a block on either channel; a stray catch-all clause over a closed type is offered its arms and told the same |
| F87.7 | a body of several lines ending in a call that takes a lambda, and a body that is a lambda, each followed by another declaration | the body ends where the next declaration begins, and each function answers for itself |
| F87.8 | a guard written after the signature, `int Sign(int n) when n > 0 -> 1` | a syntax error at `when` |
| F87.9 | the F87.3 and F87.4 programs through `--diagnostics json`, and a diagnostic that advises a block | each descriptor carries its tag; the advice carries `body: on_signature` and no `form` key |
| F87.10 | two signatures of one name and arity, one with its body on it and the other in each of the three forms, in both orders | refused once as declared more than once |
| F87.11 | a module where `test` declarations and functions with their bodies on their signatures alternate, the bodies ending in a bare name, a call, a lambda and a `switch`, and one signature with no visibility keyword following a test | compiles; each function and each test is in the module, and EUnit passes every test |
