# From C# to B#: the habit, and the form that replaces it

B# reads like C# but works like Erlang. There are no loops, no `if`, and no assignment. Each section
below takes a C# habit and shows the B# form that does the same job. Every snippet compiles with
`bsc` and gives the result shown.

## Rules that catch C# writers

- **`switch` is the only branching expression.** There is no `if`, `else` or `?:`. A function can also
  branch by having several clauses, each with its own head.
- **A name is bound once.** `var x = e` introduces `x`. There is no `x = x + 1`, and `x = 1` without
  `var` is an error. Write a new name, or pass the new value to a recursive call.
- **There are no loops.** A `foreach` becomes `List.Fold`, a comprehension, or a recursive function.
- **A guard (`when …`) uses operators and comparisons only.** It cannot call a function you wrote.
  Compute the value first and pass it to a clause that matches on it.
- **Clauses are tried top to bottom.** The compiler proves that they cover every input of the declared
  type. A missing case is a compile error that names the case.
- **A name in a pattern always introduces a new binding.** To compare against a value you already hold,
  write `== name`.
- **`/` on two `int`s truncates**, and `%` is the remainder.

## `if` / `else` → clause heads

```csharp
// C#: if (n < 0) return "negative"; else if (n == 0) return "zero"; else return "positive";
public string Sign(int n)
Sign(< 0) -> "negative"
Sign(0)   -> "zero"
Sign(> 0) -> "positive"
```

## A compound condition → `switch` on a tuple

```csharp
public string FizzBuzz(int n)
FizzBuzz(n) -> (n % 3, n % 5) switch {
    (0, 0) => "FizzBuzz",
    (0, _) => "Fizz",
    (_, 0) => "Buzz",
    _      => $"{n}"
}
```

`FizzBuzz(15)` is `"FizzBuzz"` and `FizzBuzz(7)` is `"7"`. `$"…{expr}…"` builds a string, as in C#.

## A `foreach` with an accumulator → `List.Fold`

```csharp
// C#: var total = 0; foreach (var x in xs) total += x * x;
public int SumOfSquares(list<int> xs)
SumOfSquares(xs) -> List.Fold(xs, 0, (acc, x) => acc + x * x)
```

The callback takes the accumulator first: `(acc, x)`.

## A `foreach` that builds a list → a comprehension

```csharp
// C#: xs.Where(x => x % 2 == 0).Select(x => x * x)
public list<int> EvenSquares(list<int> xs)
EvenSquares(xs) -> [x * x for x in xs when x % 2 == 0]
```

## `for (var i = 1; i <= n; i++)` → `List.Seq`

```csharp
public int Triangle(int n)
Triangle(n) -> List.Sum(List.Seq(1, n))
```

## `while` / repeat until → a recursive function with an accumulator

```csharp
// C#: var steps = 0; while (n != 1) { n = n % 2 == 0 ? n / 2 : 3 * n + 1; steps++; }
public int Steps(int n)
Steps(n) -> Collatz(n, 0)

private int Collatz(int n, int steps)
Collatz(1, steps) -> steps
Collatz(n, steps) when n % 2 == 0 -> Collatz(n / 2, steps + 1)
Collatz(n, steps) -> Collatz(3 * n + 1, steps + 1)
```

Every recursive call is the whole result of its clause, so this runs in constant stack. The state
that a C# loop mutates becomes the parameters.

## `Dictionary<K, int>` counting → `Map.Update` inside a fold

```csharp
public map<string, int> Tally(list<string> words)
Tally(words) -> List.Fold(words, Map.FromList([]), (m, w) => Map.Update(m, w, 1, n => n + 1))
```

`Map.Update(map, key, default, fn)` stores `default` for a missing key and applies `fn` to the value
of a key that is present. `Tally(["a", "b", "a"])` is `{"a" = 2, "b" = 1}`.

## `HashSet<T>` → `set<T>`

```csharp
public bool Seen(list<int> xs, int x)
Seen(xs, x) -> Set.Has(Set.FromList(xs), x)
```

## Local variables → `var`, bound once

```csharp
public int Area(string line)
Area(line) ->
    var sides = [Int.FromString(p) for p in String.Split(line, "x")]
    Product(sides)

private int Product(list<int> sides)
Product([w, h]) -> w * h
Product(_)      -> raise :not_two_sides
```

`Area("3x4")` is `12`. Unpacking a list is done in a clause head. A shape you do not expect is a
`raise`; you cannot leave it out, because the clauses must cover every list.

## `xs.Max()` → a pattern for the first element, then a fold

```csharp
public int Largest(list<int> xs)
Largest([x, ..rest]) -> List.Fold(rest, x, Bigger/2)
Largest([])          -> raise :empty

private int Bigger(int a, int b)
Bigger(a, b) when a >= b -> a
Bigger(a, b)             -> b
```

`Bigger/2` names a function as a value. `[x, ..rest]` is the head and the tail of a list.

## `OrderBy` / `ThenBy` → `Enum.SortBy` with a tuple key

```csharp
public list<(string, int)> ByScore(list<(string, int)> scores)
ByScore(scores) -> Enum.SortBy(scores, ((name, score)) => (0 - score, name))
```

This sorts by highest score first, then by name. A lambda that takes a tuple apart writes its
pattern in double parentheses.

## Index and value → `Enum.WithIndex`

```csharp
// C#: items.Select((s, i) => (i + 1, s))
public list<(int, string)> Numbered(list<string> items)
Numbered(items) -> [(i + 1, s) for (s, i) in Enum.WithIndex(items)]
```

The index counts from 0 and comes second.

## `File.ReadAllLines` → `File.Read`, checked as text, then split

```csharp
public list<string> Lines(string path)
Lines(path) -> String.Split(Text(File.Read(path)), "\n") |> List.Filter(l => l != "")

private string Text(binary b)
Text(b) -> Utf8(ValidateAs<string>(b))

private string Utf8(result<string, ValidationError> r)
Utf8((:error, _)) -> raise :not_utf8
Utf8(t)           -> t
```

`File.Read` returns bytes (`binary`), and `String.Split` accepts only `string`. `ValidateAs<string>`
checks that the bytes are UTF-8, and its error case is handled by a clause. `|>` passes the value on
its left as the first argument of the call on its right.
