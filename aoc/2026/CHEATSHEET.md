# B# for Advent of Code 2026: what the compiler refuses, and what to write instead

For an agent, or anyone, writing a day in B# who knows C#, Elixir or Rust. The sections follow
the refusals agents actually hit when [ticket 131](../../wayfinder/issues/131-agents-writing-bsharp-head-to-head.md)
had them solve Days 1–6 cold: 49 refused versions, in four groups. Each section shows the form
`bsc` accepts. Every snippet compiles, and the results shown were run.

The layout of a day (`index.bs`, `dayNN.bs`, `dayNN_test.bs`) and the commands are in
[README.md](README.md).

## The rules that catch newcomers

- **`switch` is the only branching expression**, and it goes after its subject: `x switch { … }`,
  as in a C# switch *expression*. There is no `if`, no `?:`, and no `switch (x) { … }` statement.
- **There are no loops.** Use `List.Fold`, a comprehension `[f(x) for x in xs when p(x)]`, or a
  recursive function whose parameters carry the state.
- **A name is bound once.** `var x = e` introduces `x`; there is no reassignment.
- **Function names are PascalCase.** `pins1(…)` is a syntax error; `Pins1(…)` is not.
- **Every function has a signature line**, then one clause per line:
  `public int Max2(int a, int b)` and then `Max2(a, b) when a >= b -> a`.
- **There is no `!`.** Write the opposite comparison: `>=` for `not <`, `!=` for `not ==`.

## Exhaustiveness: the clauses must cover every input

The compiler proves that a function's clauses, or a switch's arms, cover every value of the
declared type. Three shapes trip agents.

**A guard is not counted.** Two guards that together cover every case are still refused as "not
exhaustive". Drop the second guard: the last clause takes what the first did not.

```csharp
public int Max2(int a, int b)
Max2(a, b) when a >= b -> a
Max2(a, b) -> b
```

`Max2(3, 7)` is `7`. The same for a recursion with a stopping guard:

```csharp
public list<int> ToDigits(int n, int b, list<int> acc)
ToDigits(n, b, acc) when n < b -> [n, ..acc]
ToDigits(n, b, acc) -> ToDigits(n / b, b, [n % b, ..acc])
```

`ToDigits(1234, 10, [])` is `[1, 2, 3, 4]`. (Whether a complementary pair should count is
[ticket 137](../../wayfinder/issues/137-guards-that-cover-every-case.md).)

**`_` over a type you declared is refused** when the compiler can name what it hides ("discards
cases the compiler can name"). It prints the missing clauses; write them, or narrow the `_`:

```csharp
public int Corners(bool a, bool b)
Corners(true, true) -> 1
Corners(true, false) -> 0
Corners(false, _) -> 0
```

**A list of a fixed shape needs a clause for every other shape.** Write the shape you expect and
`raise` for the rest:

```csharp
public int TopThree(list<int> sorted)
TopThree([a, b, c, .._]) -> a * b * c
TopThree(_) -> raise :fewer_than_three
```

`_` is accepted here because the shapes it covers (lists of zero, one or two items) are left to
it on purpose. When the only shape left is `[]`, the compiler names it and wants `[]` written.

## A guard cannot call your own function

`when Score(x) > 100` is refused ("calls Score in a guard"). Compute first, then dispatch on the
answer in another function's clauses:

```csharp
public int Score(int x)
Score(x) -> x * 3

private string Band(int score)
Band(s) when s > 100 -> "large"
Band(s) -> "small"

public string BandOf(int x)
BandOf(x) -> Band(Score(x))
```

`BandOf(50)` is `"large"`. A guard may use operators, comparisons, and five standard operations:
`Set.Has`, `Map.Has`, `Set.Size`, `Map.Size` and `List.Length`. `Map.Get` is not one of them: a
missing key would crash.

```csharp
public bool Seen(set<(int, int)> s, (int, int) p)
Seen(s, p) when Set.Has(s, p) -> true
Seen(s, p) -> false
```

## Syntax that another language taught you

| You wrote | B# writes |
|---|---|
| `switch a >= b { true => a, false => b }` | `(a >= b) switch { true => a, false => b }` |
| `pins1(rest)` | `Pins1(rest)` |
| `!done` | the opposite comparison, or a clause for each case |
| `x => x + 1` with no type to infer it from | pass it straight to the call that declares the type, such as `Enum.Map(xs, x => x + 1)` |
| `using Solution` for the module itself | nothing: a module sees its own functions |
| `for string l in xs` | `for l in xs`: a pattern cannot test for `string` |

**A signature that returns a tuple, after a clause ending in a bare name, reads as a call.** This
is a defect ([ENG-1164](https://linear.app/davewil/issue/ENG-1164)), refused as `syntax error
before:` the next function's name. Until it is fixed, start that signature with `public` or
`private`:

```csharp
private (int, int) Span(list<int> xs)
Span(xs) -> (List.Length(xs), List.Sum(xs))

public int UseSpan(list<int> xs)
UseSpan(xs) -> Span(xs) switch { (n, s) => n + s }
```

`UseSpan([1, 2, 3])` is `9`. A lambda takes a tuple apart in double parentheses:
`List.Fold(ps, 0, (acc, (a, b)) => acc + a * b)`.

## The operations a day usually needs

| Job | Write |
|---|---|
| Read the input | `Input.Lines(path)`, `Input.Ints(path)`, `Input.Groups(path)` (blank-line groups) |
| Split and parse | `String.Split(text, ",")`, `Int.FromString(s)` |
| Count things | `List.Fold(ids, Map.FromList([]), (m, id) => Map.Update(m, id, 1, n => n + 1))` |
| Read a count that may be missing | `Map.?Get(m, id) switch { :nothing => 0, n => n }` |
| A set of points | `Set.FromList(ps)`, `Set.Has(s, p)`, `Set.Size(s)`, `Set.Union(a, b)` |
| The cheapest next (Dijkstra) | `Heap.FromList([(start, 0)])`, `Heap.Put(h, place, cost)`; `Heap.?Pop(h) switch { (place, cost, rest) => …, :nothing => … }` takes the smallest cost first |
| Sort by a key | `Enum.SortBy(xs, ((id, n)) => (n, id))`; it is stable |
| Index and item | `[(i + 1, s) for (s, i) in Enum.WithIndex(xs)]`; the index counts from 0 |
| Largest of a list | `Enum.Max(xs)`, `Enum.Min(xs)`; by a key, `Enum.MaxBy(xs, ((id, n)) => n)` keeps the first of equal keys |
| The first match | `Enum.Find(xs, x => x > 9)`, or `Enum.?Find(…)` to get `:nothing` instead of a crash |
| The item at an index | `Enum.At(xs, 2)` counts from 0; `Enum.At(xs, -1)` is the last |
| A range | `List.Seq(1, n)` |
| The first or last item | `List.First(xs)`, `List.Last(xs)` crash on `[]`; `List.?First(xs)` and `List.?Last(xs)` answer `:nothing` |

Each of these plain forms crashes where there is nothing to answer. Its `?` form, `Enum.?Max(xs)`,
answers `:nothing` instead, and a switch over it needs a `:nothing` arm.
