# B# — language reference

A BEAM language with C#-family syntax, Erlang-style multi-clause function heads, and a
set-theoretic type system that **proves every function covers its declared input**.

This is the reference: what the language *is*. It carries no decision history, and **the prose you
read carries no ticket numbers** — those live in `wayfinder/`, and you should not need them to read
this. That rule is load-bearing rather than tidy: the eventual clean-room handoff gives an
implementer this document and **no access to `wayfinder/`**, so a ticket number in the running text
is a pointer to something they do not have.

Traceability still exists, in HTML comments the reader never sees:

```
<!-- decided by ticket 44, amending ticket 08 -->
```

A decided construct carries one, so a paragraph can be traced to the ticket that decided it
without a ticket number appearing in the prose — the comment is the only place one may appear.
Nothing checks that every construct has one.

Every construct is marked with its status:

| | |
|---|---|
| **shipped** | the compiler in `compiler/` does this today |
| **decided** | settled, not yet built |
| **open** | not decided |

---

## 1. The shape of a program

<!-- check:
private list<int> Series(int n, int a, int b, list<int> acc)
Series(n, a, b, acc) when n <= 0 -> acc
Series(n, a, b, acc) when n > 0  -> Series(n - 1, b, a + b, [a, ..acc])
-->
```csharp
module Fib

public list<int> Fib(int n)

Fib(n) when n <= 0 -> []
Fib(n) when n > 0  -> Series(n, 0, 1, [])
```

A **signature** declares the type. **Clauses** follow it, one per case, each repeating the
function name, or sit in a braced block after it (§2). A function of one clause may put its body
on the signature (§2). The clause arrow is `->`. **There is no `;`** — a declaration ends where the next
one begins. **shipped**
<!-- decided by ticket 01 (Variant A: signature names the function once, clauses are bare) -->

**A function is private unless its signature says `public`.** A `public` function is exported from
its module; everything else can be called only from inside it. `Series` above is private — `Fib`
calls it, nothing else can — which is why the example shows a call to a function the module does not
offer anyone. A private function is otherwise ordinary: it is compiled, it carries a type, and a
crash names it. **shipped**
<!-- decided by ticket 40 §3; built by F12 -->

**`private` may be written and adds nothing**, saying explicitly what the absence already says. Use
it where a reader benefits from being told the omission was deliberate.

A module's surface is therefore the list of things somebody wrote `public` in front of. Three
consequences follow. A function that a behaviour declares as a callback **must** be `public`, since
a behaviour is dispatched through the export list and nothing else — leaving one private is refused
at the declaration rather than left to fail when the process starts. Visibility is per **name and
arity**, so `Length(list<int> xs)` may be public while `Length(list<int> xs, int acc)` beside it is
not. And a module with no `public` at all exports nothing and cannot be run, which the compiler says
in those words rather than offering an empty list of choices.

**A body is zero or more bindings followed by one expression**, and the body's value is that last
expression — so a body is still an expression, with names in front of it.
<!-- decided by ticket 34 -->

<!-- check:
record Order { Id: int, Total: int }
-->
```csharp
public int Squared(Order o)

Squared(o) ->
    var t = o.Total
    t * t
```

**A binding says it is one.** `var` introduces a name; a bare `=` **matches** and may introduce
nothing. Unmarked, `x = 1` reads to a C# eye as an assignment to an existing variable, which is the
one thing this language cannot do — and `var` is literally correct here, where every type is
inferred. **shipped**
<!-- decided by ticket 34; `var` marker added by F8, token by ticket 45 -->

So `x = 1` is an **error** — it introduces `x`, and a bare `=` may not — while `1 = x` is fine,
because it asserts and introduces nothing. The diagnostic names `var x = 1` as the fix.

**Bindings do not shadow.** A name means one thing in a clause: rebinding is an error, including
rebinding what the head bound, because there is no mutation to assign with. **shipped**

A **destructuring** bind is in the language, and only where it **cannot fail**:

<!-- check:
-->
```csharp
public int Sum((int, int) pair)

Sum(pair) ->
    var (a, b) = pair
    a + b
```

The compiler proves it by subtraction — the bind is legal exactly when nothing the right-hand side
can be is left over after the pattern — so a bind is never a branch exhaustiveness would not see.
Where it can fail, the residual comes back as the case to match in a clause head instead. `_` may
stand anywhere in the pattern and nowhere else: it is a pattern, not a value. **shipped**

`=>` is the lambda arrow and a `switch` arm, never a clause. Two arrows, two jobs.

A **module** declares a dotted path, and that path *is* its atom: `module Shop.Orders` emits
`'Shop.Orders'` and therefore `Shop.Orders.beam`. This is forced rather than chosen — a record's tag
mints from the qualified name, so a nested module lowering to its leaf would let two bounded contexts
mint the same tag. **shipped**
<!-- decided by ticket 40 §1; built by F11 -->

This block is `illustrative` rather than checked, and the reason is structural: the gate compiles
each block as **one isolated file**, and the whole subject here is what happens across two. It is
executed instead as `compiler/examples/Shop/`, which the example gate runs —
`bsc --src-root examples examples/Shop/Reports Restate 3` prints `9`.

```csharp illustrative
module Shop.Reports

using Shop.Collections.Ints
using Shop.Collections

public int Restate(int n)
Restate(n) -> Sum([n, n, n], 0)

public int Counted(int n)
Counted(n) -> Ints.Length([n, n])

public int Fully(int n)
Fully(n) -> Shop.Collections.Ints.Sum([n], 0)
```

`using Shop.Collections.Ints` brings that module's names in **unqualified** — TypeScript's
named-import semantics exactly. `using Shop.Collections` names a **namespace** and brings its modules
in short-qualified (`Ints.Length(...)`). A namespace is a path other modules sit under; it is erased
entirely, with no atom and nothing emitted. A fully qualified call is always legal regardless of what
is in scope, which is why every **diagnostic** prints that form and never has to know the call site's
scope. **shipped**
<!-- decided by ticket 41 §1/§2/§5; built by F11 -->

Resolution is by name **and arity**, and it happens at compile time: an unqualified call to an
imported name emits a *remote* call, so nothing is resolved at run time. A name reachable from two
sources is an error at the call site printing the qualified candidates. An import that brings in a
name the module **also declares** is not an error: the local wins, because resolution is *local, then
imports*, so the bare name has one meaning rather than two. A qualified call to a module with no
`using` is an error too — a file's `using` lines are its dependency list, and a call that skipped
them would make that list wrong. **shipped**

**A producer's `record` and `type` names cross `using` the same two ways its functions do.**
`using Orders` brings `Order` in unqualified, so `Due(Order o)` is a signature in the dependent;
`Orders.Order o` is legal wherever the module is reachable, and `Shop.Orders.Order` after
`using Shop` follows the namespace tier. The type is the producer's — the tag was minted where
the record was declared, and a `type` alias crosses by the same mechanism because it introduces
no new type — so the dependent's boundary guard refuses an `Invoice` handed to `Due` exactly as
the producer's would. Resolution is *local, then imports*: a name two imports supply is refused
at the use and the qualified spelling disambiguates, a local declaration wins over an import,
and a qualified name whose module has no `using` line is refused in the words the qualified
call is. An unknown type that some reachable module declares is refused naming the `using`
that would supply it. `bsc --api` prints the resolved type, never the name. Executed as
`compiler/examples/Shop/Billing/`, which the example gate runs. **shipped**
<!-- decided by ticket 73; built by F44 -->

A function name may carry **more than one arity** — the BEAM's own identity rule, unmodified — so
`Fib/1` and `Fib/2` are two functions. Two signatures of the *same* arity are one function declared
twice, and an error. **shipped**
<!-- decided by ticket 40 §2; built by F11 -->

**The compiler owns the dependency graph.** `using` is resolved to source, that source is checked
first, and its signatures are kept in the environment its dependents are checked against — so there
is no signature artefact and nothing that can go stale. A dependency need not be named on the command
line; a build tool's job is *which files* and *where the source root is*, never *in what order*. Two
modules importing each other are refused by name. **shipped**
<!-- decided by ticket 41 §3; built by F11 -->

**A module is a directory.** Every `.bs` file in it compiles into one `.beam`; `index.bs` holds the
shared declarations — `using`, `type`, `record`, `behaviour` — and never a function; a file with no
`module` line inherits the directory's; and a directory holding only directories is a **namespace**,
which is erased entirely and emits no atom, no beam and no attribute. A file's `module` declaration
must match its directory path, relative to a source root that defaults to the module directory's own
parent and is named with `--src-root` otherwise. **shipped**
<!-- decided by tickets 13 §3 and 41 §4/§5; built by F15 -->

Sub-modules are **source-only** and a crash still names the file its clause is written in, not the
aggregate — the `.beam` carries a `file` attribute per source file, so one module's stack traces
point at `Total.bs` and `Apply.bs` separately. **shipped**
<!-- decided by ticket 13 §3; built by F15 -->

---

## 2. Multi-clause heads

The one structural move the language rests on: C#'s pattern grammar moves out of `switch` arms and
into the **parameter position**, and N declarations are allowed where C# allows one.

<!-- check:
type Verdict = :positive | :zero | :negative | :unknown
-->
```csharp
type Reading = (:ok, int) | (:error, atom)

public Verdict Classify(Reading r)

Classify((:ok, n)) when n > 0 -> :positive
Classify((:ok, 0))            -> :zero
Classify((:ok, n))            -> :negative
Classify((:error, e))         -> :unknown
```

Five clauses in, five native Erlang clause heads out. **shipped**

**The signature is mandatory.** Exhaustiveness is only a well-posed question against a *declared*
input type — a language that infers the function type from its own clauses can never ask it,
because the answer is always yes. **shipped**

**The clauses may instead sit in a block** after the signature, each without the name, separated
by commas as `switch` arms are. It is the same function: the same clauses in the same order, the
same exhaustiveness, the same BEAM and the same public API. The named form stays the default. The
block pays for itself when the name would otherwise be written many times over one dispatch.
**shipped**
<!-- decided by ticket 110, amending tickets 01 and 08; built by F63 -->

<!-- check:
record Hello { Id: int }
record Demand { Id: int }
record Events { Id: int }
record ToolCall { Id: int }
record Task { Id: int }
record Ack { Id: int }
record Stop { Id: int }
record ToolResult { Id: int }
type Message = Hello | Demand | Events | ToolCall | Task | Ack | Stop | ToolResult
-->
```csharp
public atom Direction(Message message) {
    (Hello h)      -> :hands,
    (Demand d)     -> :hands,
    (Events e)     -> :hands,
    (ToolCall c)   -> :hands,
    (Task t)       -> :brain,
    (Ack a)        -> :brain,
    (Stop s)       -> :brain,
    (ToolResult r) -> :brain
}
```

The comma is not decoration. A body has no terminator, and a bound name followed by `(` is a call
of the function it holds (§9, *A function as a value*), so `(0, n) -> n` directly above `(1, n) -> 2` would read as `n(1, n)`. Leave
out a case and the diagnostic prints the arm to paste before the `}`, `(Stop s) -> ...`, rather than
a named head.

**A block is the whole of its function.** A named clause for a function written as a block is
refused, because the braces exist to tie the clauses to their signature. Another arity is another
function, and is free to take either form. **shipped**

<!-- check:
record Hello { Id: int }
record Task { Id: int }
record Stop { Id: int }
type Message = Hello | Task | Stop
-->
<!-- diagnoses: clause_outside_block -->
```csharp
public atom Direction(Message message) {
    (Hello h) -> :hands,
    (Task t)  -> :brain
}

Direction(Stop s) -> :brain
```

**A function of one clause may put its body on its signature.** The signature's parameter names
are the clause's bindings, so the function's name and each parameter are written once. It is the
same function as the signature and one named clause. **shipped**
<!-- decided by ticket 134; built by F87 -->

```csharp
public int Area(int width, int height) -> width * height

public int Fence(int width, int height) ->
    var side = width + height
    side * 2
```

The signature holds names, not patterns. A function that takes a value apart binds it in its body,
and one with a guard or a second clause is a block. A named clause for a function written this
way is refused, as it is beside a block. One written after it is also warned unreachable, since
the body's clause takes every argument:

<!-- diagnoses: clause_beside_body unreachable_clause -->
```csharp
public int Sign(int n) -> 1

Sign(0) -> 0
```

So is a parameter with no name, which the body could not reach:

<!-- diagnoses: body_needs_parameter_name -->
```csharp
public int Area(int, int height) -> height
```

**Guards** use `when`, with `and` and `or`. A guard the checker can read as a type operation
refines the clause; one it cannot read credits nothing. **shipped**
<!-- decided by ticket 44, amending ticket 08 -->

```csharp
Classify(n) when n < 10              -> :low
Classify(n) when n >= 10 and n < 100 -> :mid
Classify(n) when n >= 100            -> :high
```

That is exhaustive over `int`, with no catch-all, because the checker carries real integer
intervals.

**A guard and its exact opposite cover every case.** Two clauses with the same head, whose guards
are one comparison and its opposite over the same two operands (`<` with `>=`, `<=` with `>`,
`==` with `!=`), count as one clause with no guard. Every value either passes the first guard or
fails it and so passes the second, because the BEAM orders every pair of values. Each operand is a
name the head binds or a literal, which cannot fail, so the two guards cannot both fail. An
ordering against an int literal is not read this way: it is emitted with a test that the value is
an integer, so over `int | :none` both `n >= 5` and `n < 5` fail on `:none`. Such a pair is
credited only where the name is an `int`.
**shipped** — F92
<!-- decided by ticket 137; F92 builds it -->

```csharp
public string Standing(int balance, int limit)
Standing(balance, limit) when balance >= limit -> "over"
Standing(balance, limit) when balance < limit  -> "ok"
```

Comparisons that cover every case without two of them being opposites are still refused, as is
an opposite written with its operands swapped, `b > a` after `a >= b`:

<!-- diagnoses: inexhaustive -->
```csharp
public atom Order(int a, int b)
Order(a, b) when a < b  -> :lt
Order(a, b) when a == b -> :eq
Order(a, b) when a > b  -> :gt
```

**A guard cannot call your functions.** The BEAM admits only its own guard functions in a guard,
never a user-defined one, and this language inherits that rather than hiding it. A call to one of
your own functions, to a sibling module, or to a foreign function that is not one of the BEAM's
guard functions is refused at the guard, in this language's words and naming the callee as you
wrote it. A foreign call to a guard function, `:erlang.byte_size(b) > 2`, is legal. The repair is a
switch on the call's answer in the body, where it is typed and checked for exhaustiveness.
**shipped** — F41
<!-- decided by ticket 63 Q4, which left the restriction inherited; F41 owns the voice -->

<!-- diagnoses: call_in_guard -->
```csharp
module Access

public atom IsAdmin(int u)
IsAdmin(1) -> :yes
IsAdmin(_) -> :no

public atom Check(int u)
Check(u) when IsAdmin(u) == :yes -> :admin
Check(_)                         -> :ordinary
```

— *`Check` calls `IsAdmin` in a guard; a guard asks a question about the values a clause already
matched, it cannot call a function. Move the call into the body and switch on its answer.*

**Five standard operations may stand in a guard:** `Set.Has`, `Map.Has`, `Set.Size`, `Map.Size`
and `List.Length`. Each is one of the BEAM's own guard functions under the standard name, and none
can fail on a value of its declared type, so a guard that uses one behaves as a body would. They
are admitted in a clause guard, a switch-arm guard and a comprehension's `when`, and their
arguments are typed there. `Set.Has` over a `list<int>` is refused in a guard just as in a body.
An admitted call does not admit what it is handed: `Set.Has(s, Big(n))` is refused for `Big`, and
`Set.Has(s)` is refused for its arity, as in a body.
A guard call credits nothing toward exhaustiveness, so the clause after it is still required.
Every other call stays refused, `Map.Get` included: a missing key crashes a body, and would only
fail a guard.
**shipped** — F85
<!-- decided by ticket 132; F85 builds it -->

```csharp
module Grid

public int Stacked(list<(int, int)> spots)
Stacked(spots) -> Count(Set.FromList(spots), spots)

private int Count(set<(int, int)> trees, list<(int, int)> spots)
Count(trees, spots) -> List.Sum([Below(trees, s) for s in spots])

private int Below(set<(int, int)> trees, (int, int) spot)
Below(trees, (r, c)) when Set.Has(trees, (r + 1, c)) -> 1
Below(_, _)                                          -> 0
```

**One spelling, in every position** — guard, pattern and refinement predicate. There is no `&&` and
no `||`; they were removed rather than kept as synonyms. This language puts patterns in the
*parameter* position, so a pattern and a guard sit on the same line in every non-trivial function.
C# separates its pattern `and` from its expression `&&` deliberately, and can afford to because
patterns and expressions rarely touch there; here they always do.

**There is no `not`, and no `!`.** Negation is not an operator in this language. The comparisons a
guard admits already come in opposite pairs — `<=` against `>`, `>=` against `<`, `!=` against `==`
— so the complement of any guard the checker can read is a guard you can already write, and a `not`
would compile to exactly that. Where the checker *cannot* read a predicate, negating it buys nothing
either: such a clause credits nothing towards exhaustiveness, and a refinement that cannot be
translated is a hard error rather than a silent widening. Which case a clause takes is the head's
job, not an operator's. Typing either spelling is met by a diagnostic naming the comparison to use
instead. **shipped**
<!-- decided by ticket 63; `not` remains a legal identifier, which is ticket 65's question.
     Its two re-open triggers live in ticket 63 and in F27, NOT here: `build-packet.py`
     strips a ticket citation from the audition packet and keeps every other comment, so a
     note about this project's process would reach a clean-room reader as if it were spec. -->

A construct all four neighbouring languages have is refused here, so it is worth saying why it is
not a divergence in practice. Every negation in a guard across OTP 28's `stdlib` and `kernel` — 16
of them — wraps a type test or `is_map_key`. Type tests are absent from this language by design and
`is_map_key` is a pattern, so the category those languages reach for `not` to negate is the category
this one moved into the clause head.

**A span of integers is a relational pattern.** `4..7` was refused: C#'s `..` builds a half-open
slice over *indices*, is not enumerable, and in pattern position already means "the rest" — which
this language uses for lists. **shipped**
<!-- decided by ticket 42 -->

<!-- check:
public atom Classify(int n)
-->
```csharp
Classify(>= 4 and <= 7) -> :reserved
Classify(<= -1)         -> :negative
Classify(>= 0 and <= 3) -> :low
Classify(>= 8)          -> :high
```

Those four clauses are **exhaustive over `int`** with no catch-all, which is the property worth
looking at: a span is a set the checker subtracts, not a test it takes on trust. It goes where a
whole argument goes — inside a record pattern, a tuple or a list, write the comparison as a guard.

The rule this produced, which governs future borrowings: **borrow the construct, or don't borrow
the glyph.** Where C# has the symbol but not the construct, taking the symbol buys no familiarity
and costs a false friend.

**A list pattern is a prefix, and a rest marker is optional.** `[a, b]` is exactly two; `[a, b, ..]`
is two or more and discards the tail; `[a, b, ..t]` is two or more and binds it. The marker is a
marker and not a pattern — `..` or `..name`, nothing else — so a list pattern says how long the list
is and what is in the positions it names, and nothing about the rest. **shipped**
<!-- ticket 08 as amended by ticket 54; ticket 53 found the closed form and
     ticket 54 replaced its spelling; the four-language survey is in 54 -->

`[a, b]` means exactly two in Erlang, Elixir, C# and Gleam alike. That is the one place this
language's two reference families agree, so refusing it was the divergence rather than admitting it
— and the refusal used to advise `[a, b, ..t]`, which means something else.

<!-- check:
public atom Dispatch(list<string> path)
-->
```csharp
Dispatch(["orders"])     -> :index
Dispatch(["orders", id]) -> :show
Dispatch(_)              -> :not_found
```

That is how a route table distinguishes `/orders` from `/orders/42` without a length guard, and
`/orders/42/lines` reaches the catch-all rather than being swallowed by the second clause.

**The checker sees the length, and it does so without ever measuring one.** A non-empty list is a
product of an element and a tail, subtracted by the same rule that already subtracts tuples exactly,
so length falls out of the recursion rather than being carried beside it. The residual is then a
clause you can paste: `[]` beside `[a, b, ..]` leaves `[int]` — exactly-one — where a language with
an O(1) length would say `{ Length: 1 }` and this one has no `length` to say it with. Depth is
bounded by the longest prefix any clause writes, per nesting level, which is what makes the
recursion terminate. **shipped**
<!-- ticket 54, built as F20; the repro it deletes is four lines and is in that ticket -->

A consequence worth stating: a closed residual over a list forbids a catch-all exactly as any other
closed residual does, so a `list<bool>` missing its two length-one cases is an error naming
`[true]` and `[false]` rather than a `_`. That bites only where the element type is closed — over
`list<int>` the element is unbounded, the residual stays open, and `_` remains legal.

**To match against a value a name already holds, write `== name`.** A bare name in a pattern
introduces a name; `== name` matches the value that name is bound to. **shipped**
<!-- decided by ticket 45 -->

So a head that repeats a bare name — `F(acc, acc)` — is an **error**, not an equality constraint:
both are introductions, and the second rebinds what the first bound, which §1 forbids. `F(acc, ==
acc)` is how you ask for the constraint. This is the whole reason the marker exists; without it the
language has no way to say *the same value again*.

```csharp
public int RunLength(int head, list<int> xs)

RunLength(head, [])                -> 0
RunLength(head, [== head, ..rest]) -> 1 + RunLength(head, rest)
RunLength(head, [_, ..rest])       -> 0
```

It is the **equality member of the relational family above**, so a reader who has met `>= 4` in a
head reads `== acc` on sight. The family divides cleanly — **relational operators take a literal,
`==` takes a name** — so `>= acc` is not a span bounded by a runtime value, and `== 4` is not a
second spelling for the literal pattern `4`. Neither is admitted.

The space is not significant: `==acc` and `== acc` are one program. Written with the space, to match
`>= 4`.

This is the one capability with no C# equivalent at all — C# patterns cannot match a runtime value,
and push you to `when v == expected`. Here that workaround is worse than it looks, because it moves
a pattern concern into a guard, and the checker reads `var == literal` but not `var == var`: the
guard would credit nothing and the arm would subtract nothing from the residual. **A matched name
credits nothing to the certain set either.** Its value is unknown at compile time, so it may narrow
what is *possible* and never counts as coverage — a `switch` whose only non-catch-all arm matches a
name is inexhaustive over the whole subject type.

---

## 3. Exhaustiveness

**A function that does not cover its declared input does not compile.** No opt-out, no flag. The
**residual is the missing case**, which is why the diagnostic below hands you a clause to paste
rather than a complaint to interpret.
<!-- decided by ticket 04 -->

<!-- expect-after: delete Classify((:ok, n)) -> :negative -->
```csharp
type Verdict = :positive | :zero | :negative | :unknown
type Reading = (:ok, int) | (:error, atom)

public Verdict Classify(Reading r)

Classify((:ok, n)) when n > 0 -> :positive
Classify((:ok, 0))            -> :zero
Classify((:ok, n))            -> :negative
Classify((:error, e))         -> :unknown
```

Delete the third clause and the compiler answers:

```
error: Classify is not exhaustive
  no clause matches:
    Classify((:ok, n)) when n <= -1 -> ...
```

The error is the **missing clause**, not a complaint — the residual is computed exactly and printed
as a head you can paste in. Where it is wide, the **printed** form stops after three cases and says
how many it left; the residual itself is never summarised, and `--diagnostics term` carries
every head in `heads.pasteable`.
**shipped**, and the truncation **decided**

A **catch-all is legal only where the residual is open** — over a `term`, or any type with an
unbounded part. Where the compiler knows the remaining case names, `_` is an error: it would put
the language's headline guarantee one character from being switched off invisibly. **shipped** —
and the diagnostic names the discarded cases as a head to write instead.
<!-- decided by ticket 12 §2; enforced since F2 (2026-08-16). This paragraph said "decided" —
     unbuilt — until 2026-08-24, when exemplar 25d's surface probe re-measured the rule and
     found it firing; the correction trail is on ticket 25 -->

**A record closes on its tag, whatever its fields hold.** An `int` field does not make a record
member open: its name is the case, and the compiler can print it. A tuple has no tag, so
`(:ok, int)` stays open and `_` stays legal over it. **shipped**
<!-- decided by ticket 101; built by ENG-402 -->

<!-- diagnoses: catch_all_over_closed -->
```csharp
module Orders

record OrderPlaced    { Id: int }
record OrderShipped   { Id: int }
record OrderCancelled { Id: int }
type Event = OrderPlaced | OrderShipped | OrderCancelled

public atom Handle(Event e)
Handle(OrderPlaced p)  -> :placed
Handle(OrderShipped s) -> :shipped
Handle(_)              -> :other
```

— *the `_` would take an `OrderCancelled` silently; the compiler names it instead:
`Handle(OrderCancelled o) -> ...`.*

A `Kind` of several atoms is shorthand for the union of one tagged member per atom:
`{ Kind: :invoice | :receipt, Id: int }` **is** `{ Kind: :invoice, Id: int } | { Kind: :receipt,
Id: int }`, so it closes the same way. **shipped**
<!-- decided by ticket 109; built by ENG-491 -->

<!-- diagnoses: catch_all_over_closed -->
```csharp
module Docs

type Doc = { Kind: :invoice | :receipt, Id: int }

public atom Which(Doc d)
Which({ Id: 0 }) -> :zero
Which(_)         -> :other
```

— *both tags are cases the compiler can name: `Which({ Kind: :invoice }) -> ...` and
`Which({ Kind: :receipt }) -> ...`.*

---

## 4. Types

**Structural, set-theoretic, open.** Two types with the same shape are the same type. There is no
nominal type and no union declaration form.

```csharp
type Verdict = :positive | :zero | :negative | :unknown
type Reading = (:ok, int) | (:error, atom)
type Band    = :low | :mid | :high
```

`type X = ...` is the **single naming construct** — for unions, tuples, scalars, records alike. The
name never enters the algebra; it is an alias. **shipped**

**Because the name is only an alias, a union can be written where it is used.** The declaration buys
a name and nothing else, so `Named` and `Inline` below are the same function: the same clause heads
discriminate them, the same exhaustiveness check proves them, and deleting a clause from either
produces the same residual. A union is writable in a **parameter**, in a **return position** and in
a **foreign signature** — every position that takes a type, rather than only the nested ones.

```csharp
type Reading = (:ok, int) | (:error, atom)

public int Named(Reading r)

Named((:ok, n))    -> n
Named((:error, _)) -> 0

public int Inline((:ok, int) | (:error, atom) r)

Inline((:ok, n))    -> n
Inline((:error, _)) -> 0

public :ok | :error Pick(int n)

Pick(n) when n > 0  -> :ok
Pick(n) when n <= 0 -> :error
```

**shipped** — ENG-331.
<!-- decided by ticket 68 Q7 -->
<!-- see compiler/examples/Aliasing/aliasing.bs -->



**An atom is `:name`, and nothing declares one.** The universe of atoms is open; a type naming some
of them is a union like any other, which is why `Verdict` above needs no special form.
<!-- decided by ticket 10 -->

| Type | Notes | Status |
|---|---|---|
| `int` | arbitrary precision; carries real intervals in the checker | **shipped** |
| `atom` | open universe, cofinite top | **shipped** |
| `:ok` | a singleton atom type | **shipped** |
| `(A, B)` | tuple | **shipped** |
| `list<T>` | `[]` and `[h, ..t]` partition it, and a longer prefix narrows it: the cons cell decomposes, so length falls out without the type carrying one | **shipped** |
| `term` | the top type — everything | **shipped** |
| `none` | the bottom type — `raise` has it, and every exhaustive function's residual is it. First-class: writable in a signature, so a function that never returns can be declared. Not to be confused with `:nothing`, which is a value, nor with C#'s `void`, which returns — see §7 | **shipped** |
| `float` | the BEAM's float, an eighth part of the lattice beside `int` and not inside it; the literal is C#'s, `0.0`; `/` lowers by its operand types. An `int` never stands where a `float` is expected: `0` against a declared `float` is refused, and so is a mixed pair at an operator; the conversion is written, `Float.FromInt(n)`, an entry under a reserved qualifier and not a cast | **shipped** — F51, 2026-09-16 |
| `binary` | the top, and it stays the top — sizes are not in the type language | **shipped** |
| `pid`, `reference`, `port` | a process, a reference, a port: opaque, each decided by one guard (`is_pid`, `is_reference`, `is_port`); `pid` carries no message type | **shipped** — F60 |
| `string` | `binary` refined by valid UTF-8; a literal is one by construction | **shipped** |
| `"ping"` | a singleton string type: the one string it spells, and a union of them closes (§10) | **shipped** — F68 |
| records | see §6 | **decided** |
<!-- float: decided by ticket 69, wayfinder/issues/69-does-the-language-have-float.md; the no-flow rule by ticket 80; the conversion's spelling, Float.FromInt, by ticket 81; built by F51, ENG-378 -->

**`float` is beside `int`, not above it.** A mean over a list of readings converts each operand
on purpose, because `/` over two `int`s truncates (below) and the compiler writes no conversion
of its own:

<!-- see compiler/examples/Stats/stats.bs -->
```csharp
module Stats

public float Mean(list<int> samples)

Mean([]) -> 0.0
Mean(xs) -> Float.FromInt(List.Sum(xs)) / Float.FromInt(List.Length(xs))

public atom Verdict(float mean)

Verdict(0.0) -> :empty
Verdict(_)   -> :some
```

`Mean([2, 4])` is `3.0` and `Verdict(Mean([]))` is `:empty`, because the value that reaches the
head is the `0.0` the author wrote. A float literal in a head is one value under `=:=` — `0.0`,
not `0`, and on OTP 27+ not `-0.0` — and the rest of the part has no head to paste, as `atom \
:ok` has none, so a dispatch over `float` closes with a catch-all. A float guard compares as the
BEAM compares and credits nothing to exhaustiveness alone: the algebra carries no float intervals.
Paired with its exact opposite, `x < 0.0` and then `x >= 0.0`, it covers every case as any such
pair does.

Drop one conversion and the program is refused at the operator, naming the one to write:

<!-- diagnoses: mixed_operands -->
```csharp
module Stats

public float Mean(list<int> samples)

Mean([]) -> 0.0
Mean(xs) -> Float.FromInt(List.Sum(xs)) / List.Length(xs)
```

— *`/` in Mean has a `float` on its left and an `int` on its right — nothing converts between the
two: write the conversion, `Float.FromInt(n)`, on the `int` side*. The same refusal meets a mixed
pair at every arithmetic and comparison operator, in a guard as in a body, since `==` is the
BEAM's exact equality and `0 == 0.0` would be a comparison that is always false. Where the `int`
side is a literal the message also offers its float spelling, `2.0` for `2`. `Float.FromInt`
takes an `int` and nothing wider; the reverse direction, `Int.FromFloat`, is named and not
decided.
<!-- the equality rule is ticket 16 §5; the reverse direction is ticket 81's deferral -->

**A union whose parts are all numeric is that same mixed pair, wherever one part would be.** An
amount off the wire is an `int` where JSON gave a whole number and a `float` where it gave a
fractional one, so `int | float` is a parameter an author really writes — and every operator
over it is refused, body and guard alike:

<!-- diagnoses: numeric_union_operand -->
```csharp
module Pence

public int Owed(int | float amount)

Owed(a) -> a * 100
```

— *`*` in Owed has `int | float` on its left … dispatch the parts in the head, and write the
operator in each clause, where the part is known*. The advice is the only one available: the
literal spelling the message above offers — `a < 0.0` — is refused here too, because the `int`
part of the union would then stand beside a float, and the no-flow rule is symmetric. **shipped**
— F53.
<!-- decided by ticket 83, which scoped the question to a union whose parts are ALL numeric:
     `int | float | :none` keeps the older behaviour and is named, not missed -->

**A clause head takes the parts apart by naming one.** It is §6's record prefix — `Which(Invoice
i)` — one member kind over, and it is a *pattern*, so the checker credits it for exhaustiveness
and the clause set closes with no catch-all:

```csharp
module Ledger

type Side = :debit | :credit

public Side Post(int | float amount)

Post(int a)   when a < 0   -> :credit
Post(int a)                -> :debit
Post(float f) when f < 0.0 -> :credit
Post(float f)              -> :debit
```

Inside the `float` clause the binding *is* a `float`, which is what makes `f < 0.0` legal there.
The BEAM's own idiom, `when is_integer(x)`, is not the same thing and could not replace it: a
guard credits nothing to exhaustiveness, so a dispatch written that way would need the `_` that
hides the next missing part. Nor is the bare spelling B#'s: `is_integer(x)` is refused in a guard,
where the test is the foreign call `:erlang.is_integer(x)` (§2).

**The prefix reaches any type one test decides**, which is §4's discriminability criterion read
at its *separating* half rather than its reaching one. `atom | int` is taken apart by
`Quantity(atom a)` beside `Quantity(int n)`; `list<int> | list<binary>` is not, although it is a
perfectly legal union:

<!-- diagnoses: type_prefix_undecidable -->
```csharp
module Counts

type Xs = list<int> | list<binary>

public int Count(Xs xs)

Count(list<int> ns)    -> 1
Count(list<binary> bs) -> 0
```

— *`is_list` is true of more values than `list<int>` holds, so one test does not decide it*. That
is the refusal `map<K, V>` carries below, and it is temporary in the same way: the day a pattern
form reaches inside a list the member becomes decidable and the refusal lifts on its own terms.
`term` is refused too, for the opposite reason — it spans every part, so there is no part to
name. **shipped** — F53.
<!-- decided by ticket 84; whether a NAMED type may wear the prefix — a refinement, or an alias
     to a part — is raised and not decided -->

At the boundary a public `float` parameter is tested with `is_float`, so an `int` from outside
goes the way an atom goes (§10); a foreign declaration returning `float` is guarded the same
way; the published spec says `float()`.
<!-- F51, ENG-378; tickets 69, 80, 81 -->

**Unions are exact.** Nothing widens: `<<_:32>> | <<_:64>>` stays two members rather than
collapsing into a range admitting 96 bits. This is the property the whole guarantee rests on — a
checker that must prove a residual empty cannot afford an optimistic join.

**`string` is not a second type beside `binary`** — it is `binary` refined by valid UTF-8, so it is
a *subset*. A `string` goes wherever a `binary` is declared and nothing converts between them.
A literal is a `string` **by construction**: the compiler sees the bytes and checks UTF-8 at compile
time, so no literal pays a runtime validation. An invalid one is a **compile-time error**, which is
a deliberate divergence — C# and TypeScript both substitute U+FFFD instead, and a silent
replacement manufactures exactly the invalid string the check exists to prevent. **shipped** — F9.

The other direction has no spelling, and that is the honest edge of what shipped. Turning a
`binary` into a `string` means establishing the property at run time — the O(n) entry check that
is the sixth of the compiler's standing codegen obligations — so a **foreign declaration may not
return `string`**,
and says so with the fix in the message. `binary` is admissible there, because the whole
`<<_:M, _:_*N>>` grammar reduces to `byte_size` and `bit_size rem N`, both O(1) guard BIFs. The
one string **operation** built is the template, below (F66). **Binary patterns** and string
literals in **pattern** position shipped with F13 and are below.

The check looks inside the declared type, so a `string` anywhere in a foreign return is refused:
a list element, a tuple member, a `map<K, V>`'s key or value. A database driver that returns a row
keyed by column name:

<!-- diagnoses: foreign_ret_beyond_one_guard -->
```csharp
module Analytics

using :analytics_db {
    map<string, term> latest_row(binary site)
}

public map<string, term> LatestRow(binary site)

LatestRow(site) -> :analytics_db.latest_row(site)
```

— *`:analytics_db.latest_row` returns `map<string, term>`, which one guard cannot decide*. The
map is what is named, before the `string` inside it: `binary` in place of the `string` would need
every key inspected too, and §11's rule refuses any `map<K, V>` narrower than `map<term, term>`.
The edit is the route — *declare it `map<term, term>`, then `ValidateAs<map<string, term>>` where
it is used*. What crosses is the map no guard has to look inside:

```csharp
module Analytics

using :analytics_db {
    map<term, term> latest_row(binary site)
}

public map<term, term> LatestRow(binary site)

LatestRow(site) -> :analytics_db.latest_row(site)
```

and the walk the guard may not do is the validator's, at the site that uses the value:

```csharp
module Analytics

type ViewCounts = map<string, int>

using :analytics_db {
    map<term, term> latest_row(binary site)
}

public result<ViewCounts, ValidationError> PageViews(binary site)

PageViews(site) -> ValidateAs<ViewCounts>(:analytics_db.latest_row(site))
```

**shipped** — F43. The validator walks the entries in key order and checks each key against
`string` and each value against `int`, stopping at the first that fails. Handed a map holding
`"views"` against `:many` it returns a `ValidationError` whose `Path` is `["["views"]"]` and whose
`Expected` is `"int"`: the path names the entry by its key, spelled as the key is written, and the
expected type is the value's. Handed `:views` against `3`, the `Path` is `["[:views]"]` and the
`Expected` is `"string"` — the key itself was wrong. A key the language has no literal for — a
tuple, a binary that is not text — is not spelled: the path stops at the map, `Path` is `[]`, and
the `Expected` is the map's, `"map<string, int>"`.

A `string` one guard reaches — a tuple member, an alias — gets the edit: *write `binary` where it
says `string`*. **shipped** — ENG-351; and since ENG-354 (F40) the `string` check is one slice of
the whole of §11's rule, under one diagnostic: a foreign `list<int>` or `map<binary, int>` is
refused the same way.

### Building a string: the template
<!-- decided by ticket 112 A2 and A3; built by F66, ENG-562 -->

`$"…{expr}…"` builds a `string`, in C#'s own spelling. It lowers to one binary construction, and
joining valid UTF-8 gives valid UTF-8, so the result is a `string` with no check at run time:

```csharp
module Evidence

record ModelIdentity { Lab: string, Model: string, Harness: string }

public string ModelKey(ModelIdentity id)
ModelKey(id) -> $"{id.Lab}/{id.Model}/{id.Harness}"
```

A hole takes a `string`, an `int`, a `float` or an atom type as it stands. Each is printed one
obvious way, chosen at compile time from the hole's type: `-5` is `"-5"`, `0.1` is `"0.1"`, `2.0`
is `"2.0"` and `:placed` is `"placed"`. `{{` and `}}` write a literal brace, and the text takes a
plain string's escapes:

```csharp
module Receipts

record Order { Id: int, Customer: string, Total: int, Status: :placed | :paid }

public string Line(Order o)
Line(o) -> $"Order {o.Id} for {o.Customer}: {o.Total} pence, {o.Status}"
```

`Line` returns `"Order 42 for Ada: 1250 pence, placed"`. Any other hole is refused at compile time:
a tuple, a list, a map, `term`, or a union spanning two of the four parts, which has no one
printing. A record will fill a hole once its module implements `Formattable`; that is not built
yet, so a record hole is refused today and the refusal says so.
<!-- decided by ticket 113; built by ENG-565 -->

<!-- diagnoses: interp_hole -->
```csharp
type Amount = int | float

public string Show(Amount a)
Show(a) -> $"{a} pence"
```

Such a union is taken apart with a `switch`, one template per arm:

```csharp
type Amount = int | float

public string Show(Amount a)
Show(a) -> a switch {
    int i   => $"{i} pence",
    float f => $"{f} pence"
}
```

A template whose holes are all `string` is a legal guard, since a guard may build a binary. Any
other hole is printed by a BIF the BEAM will not run in a guard, so it is refused there
(`interp_in_guard`). **shipped** — F66.

A hole may span lines, as C#'s may, so a `switch` inside one reads as it does anywhere else:

```csharp
record Order { Id: int, Total: int, Status: :placed | :paid | :refunded }

public string Summary(Order o)
Summary(o) -> $"Order {o.Id}: {o.Status switch {
    :placed   => "awaiting payment",
    :paid     => $"paid, {o.Total} pence",
    :refunded => "refunded"
}}"
```
<!-- decided by ticket 112 A5; built by F66, ENG-562 -->

This compiler limits the braces nested inside a hole to two deep, which is enough for a `switch` or
a record construction. That is a limit of its lexer, not a rule of the language, and a template
past it is refused as malformed.

### Arithmetic on `int`

`+`, `-` and `*` are the operator table, and they are all of it. **shipped**

```csharp
module Arith

public int Net(int gross, int tax)

Net(gross, tax) -> gross + 1 - tax * 2
```

**An operand with no numeric part is refused at the operator.** `+`, `-`, `*`, `/` and `%` take
an `int` or a `float` on each side, and unary `-` takes one, so a `string`, an atom, a record or a
list as an operand is refused at compile time, in a guard as in a body. `+` does not join
strings; a template does, and where the operands are a chain the template can print, the refusal
prints it:

<!-- diagnoses: non_numeric_operand -->
```csharp
module Evidence

record ModelIdentity { Lab: string, Model: string, Harness: string }

public string ModelKey(ModelIdentity id)
ModelKey(id) -> id.Lab + "/" + id.Model + "/" + id.Harness
```

— *`+` in ModelKey has `string` on its left — `+` takes an int or a float on each side; this
operand has neither part. Build a string with a template: `$"{id.Lab}/{id.Model}/{id.Harness}"`*.
An operand that has a numeric part beside another, `int | :none` or `term`, is not refused: the
BEAM still raises `badarith` if the other part arrives. **shipped** — F67.
<!-- decided by ticket 112 A4; built by F67, ENG-551. The numeric-part-beside-another case is
     ticket 83's leave, and not decided -->

**`/` on two `int`s is truncated integer division, and `%` is the remainder it leaves, taking the
sign of the dividend.** So `-7 / 2` is `-3` and `-7 % 2` is `-1` — C#'s meaning, TypeScript's
meaning, and exactly Erlang's `div` and `rem`. It is *not* Erlang's `/`, which is float division
and would make the same expression `-3.5`. The rule is stated over the operand types rather than
over the operator, so a later `float / float` stays available.

Call it a **remainder**, never a modulus: they differ exactly on negative operands, and Python's
`-7 % 2 = 1` is the modulus this is not.

**`/` carries no precondition.** A divisor needs no proof that it is non-zero, so `/` stays total
over its declared operand types like every other operator. The compiler refuses only a divisor it
can prove *is* zero; one that merely might be crashes at run time with `badarith`. **shipped** — F26.
<!-- decided by ticket 38; §2(b), a proof obligation on every divisor, was refused on cost to the caller -->

`int` is arbitrary precision on the BEAM — not 32- or 64-bit — and division keeps it that way:
`2^100 / 7` is exact, and the quotient and remainder still reconstruct the dividend.

```csharp
module Fuel

public int Fuel(int mass)

Fuel(mass) -> mass / 3 - 2
```

### Binary patterns
<!-- ticket 30 -->

**A binary gets no structure in the type language, and there is no sized binary type.** `binary<32>`
and `type Header = <<_:32>>` are not coming. What a segment gives you instead is a **refinement on
the value it binds**: `t:8` binds an integer known to be `0..255`, which is an `Octet` without
anyone declaring one. **shipped** — F13.

<!-- check:
type Octet = int where value >= 0 and value <= 255
type Frame = (:method, int) | (:header, int) | :heartbeat | (:error, atom)
private Frame Classify(Octet t, int ch, binary payload)
Classify(1, ch, p) -> (:method, ch)
Classify(2, ch, p) -> (:header, ch)
Classify(8, ch, p) -> :heartbeat
Classify(>= 9, ch, p) -> (:error, :unknown_frame_type)
Classify(<= 0, ch, p) -> (:error, :unknown_frame_type)
Classify(>= 3 and <= 7, ch, p) -> (:error, :unknown_frame_type)
-->
```csharp
public (Frame, binary) DecodeFrame(binary b)

DecodeFrame(<<t:8, ch:16, size:32, payload:size, 0xCE:8, rest>>)
    -> (Classify(t, ch, payload), rest)
DecodeFrame(_) -> ((:error, :incomplete), "")
```

A segment's width is written after a colon and is a number of **bits**, so sub-byte fields are
ordinary: RFC 6455's header is `<<fin:1, 0:3, op:4, 1:1, len:7>>`. A segment with **no** width is
the remainder and must come last — a divergence from Erlang, where a bare `<<A, B>>` is two *bytes*.
Integer literals may be written in hex (`0xCE`), anywhere in the language and not only here.

`payload:size` is a segment sized by a variable bound earlier in the same pattern. It runs, and the
size is **erased** — `payload` is a `binary` and nothing downstream knows its length. Relating two
fields of one pattern is not a thing this language does, and no language on the BEAM does it either.

A size read from a name counts **bytes**, where a width written as a number counts bits: a length
field on the wire counts bytes, so `<<size:8, payload:size, _>>` over `<<3, "abcXY">>` gives
`payload` the three bytes `"abc"`.

Inside a `switch` arm, a size may also be a name bound **before** the switch, so a length read in
one place sizes a body matched in another:
<!-- decided 2026-12-08, wayfinder/issues/135-a-switch-arm-sized-by-an-outer-name.md -->

```csharp
public (binary, binary) Take(int len, binary b)
Take(len, b) -> b switch {
    <<body:len, rest>> => (body, rest),
    _ => ("", b)
}
```

`Take(2, "abcd")` is `("ab", "cd")`. A function head has no such name: a parameter beside the
binary, `Take(len, <<body:len, rest>>)`, is a sibling rather than an earlier field, and is refused.
A sibling in an arm's tuple, `(len, <<payload:len, rest>>)`, is refused the same way: the two
positions are matched together, so neither is bound before the other. A size reads an earlier field
of its own binary, or a name in scope before the switch, and nothing else. A comprehension's
generator follows the arm: `[p for n in ns for <<p:n, _>> in bs]` reads `n` from the generator
before it, and `[p for (len, <<p:len, _>>) in ps]` is refused.

A `_` over a binary is **always** legal, because a binary can always be truncated. So the binary
pattern is for **shape**, and value dispatch belongs in a function head, where the residual is
computed and exhaustiveness bites:

<!-- check:
type Octet = int where value >= 0 and value <= 255
-->
<!-- expect-after: delete Classify(>= 9); delete Classify(0); delete Classify(>= 3 and <= 7) -->
```csharp
private atom Classify(Octet t)

Classify(1) -> :method
Classify(2) -> :header
Classify(8) -> :heartbeat
Classify(>= 9) -> :reserved
Classify(0) -> :reserved
Classify(>= 3 and <= 7) -> :reserved

public atom Read(binary b)
Read(<<t:8, rest>>) -> Classify(t)
Read(_) -> :incomplete
```

Omit the three `:reserved` clauses and the compiler answers:

```
error: Classify is not exhaustive
  no clause matches:
    Classify(0) -> ...
    Classify(>= 3 and <= 7) -> ...
    Classify(>= 9 and <= 255) -> ...
```

**Write the tag dispatch inline in the binary patterns instead and the checking is silently lost** —
the catch-all you needed for truncation also swallows every wire value you forgot, and no diagnostic
will tell you. That is the one sharp edge of this design, and it is deliberate: seeing through it
would mean splitting the residual per segment.

### String literals in pattern position
<!-- ticket 30 -->

Admitted. A `string`'s residual is **always open**, so a catch-all is required and legal, and a set
of string literals is never exhaustive over `string`. **shipped** — F13. A literal takes exactly its
own string, so over a type that is itself a set of literals the clauses can close it; that is
[a string literal as a type](#a-string-literal-is-a-type), F68.

```csharp
public atom Greet(string s)

Greet("hello") -> :hi
Greet(s)       -> :other
```

**A string literal may lead a binary pattern, and what follows it is still a `string`.** A literal
is whole UTF-8 characters, and UTF-8 resynchronises at every character boundary, so the rest of a
valid string after literal segments is valid too. The tail is typed `string` when the subject is a
`string` and every segment before the tail is a string literal; an integer or `_` segment before it
can split a character, and the tail is then a `binary`. **shipped** — F56.
<!-- built by F56, from exemplar 25f's one wall; ticket 30 admitted the literal segment -->

```csharp
module Spec

type Provider = :typesafe | :openrouter

record Model { Provider: Provider, Id: string }

public option<Model> Parse(string spec)

Parse(<<"typesafe:", id>>)   -> Model { Provider = :typesafe, Id = id }
Parse(<<"openrouter:", id>>) -> Model { Provider = :openrouter, Id = id }
Parse(_)                     -> :nothing
```

**Atoms:** the universe is open, nothing declares an atom, `:foo` mints one by writing it.
`true` and `false` are the only keyword atoms, `bool` is an ordinary alias, and **there is no
truthiness**. **shipped**

> **CORRECTED 2026-08-15, F7.** This paragraph said **shipped** and the keyword-atom half was not.
> The lexer had `:true` and `:false` and no bare rule, so `true` in a pattern was an ordinary
> lowercase identifier — a **variable**, matching everything. `Decide(true, p) -> :ack` /
> `Decide(false, p) -> :requeue` compiled, and returned `:ack` for `false`. Found by running the
> tuple-subject `switch` example in §5. `bin/check-language.sh` could not have caught it: the claim is
> prose, not a fenced block, and the defect is a program that compiles and means something else
> rather than one that fails.

---

## 5. Control flow

**`switch` is the only branching construct.** There is no `if`, no `else`, no ternary.
<!-- decided by ticket 17, which also settled `|>` and `|?>` -->

<!-- check:
type Verdict = :new | :gone | :unknown
record Order { Id: int, Status: atom }
-->
```csharp
public Verdict Describe(Order o)

Describe(o) -> o.Status switch {
    :placed  => :new,
    :shipped => :gone,
    _        => :unknown
}
```

The `_` here is legal because `Status` is an `atom` and the atom universe is open, so the residual
cannot be enumerated — which is the only shape a catch-all is admitted over. Over a *closed*
residual, where the compiler knows the missing case by name, §2 makes `_` an error telling you to
name it — **shipped**, at a switch arm and at a clause head alike.
<!-- enforced by F2 (2026-08-16). This sentence read "decided and is not yet enforced" for eight
     days after F2 landed; corrected 2026-08-24 when exemplar 25d's probe re-measured it -->

For compound conditions, the subject is a **tuple** — which is the clause head's own shape, one
level down:

<!-- check:
type Disposition = :ack | :dead_letter | :requeue
-->
```csharp
public Disposition Decide(bool ok, bool permanent, bool redelivered)

Decide(o, p, r) -> (o, p, r) switch {
    (true,  _,     _)     => :ack,
    (false, true,  _)     => :dead_letter,
    (false, false, false) => :requeue,
    (false, false, true)  => :requeue
}
```

Exhaustive with **no catch-all**, and the compiler agrees. An arm takes the clause head's pattern
grammar whole, so it may carry a guard, or be a relational pattern:

```csharp
public atom Classify(int n)

Classify(n) -> n switch {
    m when m < 5 => :retried,
    >= 5         => :exhausted
}
```

**The name a guarded arm introduces must be fresh** — `m` above, not `n`. §2's rule reaches here:
a bare name in a pattern *introduces* a name, so an arm written `n when n < 5` where `n` is already
the parameter is `rebinding`, not a match against it. **The guard is not what makes it an error.**
A bare `n` as an arm pattern is rejected with no guard present at all; `m when m < 5` and a plain
`< 5` are both accepted. To match the value `n` already holds, §2's spelling is `== n`.
<!-- ticket 45 owns `== name`; ticket 34 owns rebinding. This paragraph exists because §5 used to
     illustrate the guard with `n when n < 5` beside a parameter named `n` — a program the compiler
     rejects — in loose prose that no fence gated. Three clean-room candidates read the packet, had
     §2's rule in front of them, and all three reproduced the illustration rather than the rule:
     handoff/audition-switch, round 1, 2026-08-22. An example outranks a stated rule when the two
     disagree. -->

Nested inside a record pattern, `{ Deliveries: > 5 }` is not
built: a relational pattern goes where a whole argument goes.

**shipped** — F7.

`else` is absent because it is what a *binary unnamed* conditional needs; every fall-through here is
a pattern. `cond` is **open** — deliberately unpaid-for until the shape is shown to occur. Measured
so far: a four-wide tuple reads fine.

### What the compiler says about a switch

A `switch` is **checked**, not merely compiled, and there are nine things it can be told. Every
one names the file, the line and the enclosing function, and hands back the material needed to fix
it rather than only reporting that something was wrong.

Five of these are about the arms as a set, three are about what an arm's body does, and one is
about where a `switch` may appear at all.

**A switch must cover its subject.** If some value of the subject's type matches no arm, that is
`switch_inexhaustive`, and the message hands back the arm you have not written:

<!-- diagnoses: switch_inexhaustive -->
```csharp
public atom Ready(bool b)

Ready(b) -> b switch {
    true => :yes
}
```

— *this switch in `Ready` is not exhaustive; no arm matches: `false => ...`*. The residual is the
missing case, so what makes the error legitimate is the same thing that answers it.

The missing case need not have a name. Over an `int` the arms are ranges, an arm may be a span,
and what no arm covers is a range too:

<!-- Added by ticket 141 (ENG-1227): round 6 of the clean-room audition showed two readers who
     could not carry §2's interval rule into a switch arm. -->
<!-- diagnoses: switch_inexhaustive -->
```csharp
public atom Family(int status)

Family(status) -> status switch {
    >= 200 and <= 299 => :success,
    >= 400 and <= 499 => :client_error,
    >= 500 and <= 599 => :server_error
}
```

— *this switch in `Family` is not exhaustive; no arm matches: `<= 199 => ...`,
`>= 300 and <= 399 => ...` and `>= 600 => ...`*. Write those three families in and it compiles
with no catch-all, because the checker subtracts each span from `int` exactly as it does at a
clause head.

**An arm every earlier arm already covers is dead.** That is `unreachable_arm`, and it is a
**warning** rather than an error: the program still compiles, because the arm changes nothing.
The message counts arms from one:

<!-- diagnoses: unreachable_arm -->
```csharp
public atom Which(atom a)

Which(a) -> a switch {
    _  => :any,
    :x => :ex
}
```

— *arm 2 of this switch in `Which` is unreachable; every value it matches is matched by an earlier
arm.* Note that the catch-all is legal here, by the rule at the top of this section: `a` is an
`atom`, so the residual is open.

**An arm may also be dead without any earlier arm covering it**, and the two are not the same
mistake. If the arm's pattern is not a member of the subject's type at all, no value can reach it
no matter what the other arms do — so it is `vacuous_arm`, and the message names the type rather
than sending you to look for an earlier arm there is no reason to expect:

<!-- diagnoses: vacuous_arm -->
```csharp
type Verdict = :pass | :fail

public int Score(Verdict v)

Score(v) -> v switch {
    (:pass, n) => n,
    :pass      => 1,
    :fail      => 0
}
```

— *arm 1 of this switch in `Score` matches no value; the subject's type is `:pass | :fail`, and
this arm's pattern is not a member of it.* This is the shape the tagged unions of other languages
teach you to write. A `Verdict` is `:pass | :fail`, so `(:pass, n)` is a two-tuple that no
`Verdict` ever is — and the same reading error is what makes `(:some, s)` the first thing most
people try on an `option<T>`, which is `T | :nothing` and **untagged**. The type is the half you
do not have when you make it, so the message is the half that hands it over.

The subject's type does not have to be one the file declares. A built-in type has members too,
and a pattern outside them is the same dead arm:

<!-- diagnoses: vacuous_arm -->
```csharp
public atom Route(string method)

Route(method) -> method switch {
    :get   => :read,
    "POST" => :write,
    _      => :reject
}
```

— *arm 1 of this switch in `Route` matches no value; the subject's type is `string`, and this
arm's pattern is not a member of it.* An HTTP method arrives as a string. `:get` is how a router
written against atoms spells it.

**And an arm can be dead because of its guard rather than its pattern.** Then the pattern is a
perfectly good member of the subject's type and the guard admits nothing, which is
`unsatisfiable_arm_guard` — a third repair, and a message that deliberately does *not* name the
type, because the type is not what is wrong:

<!-- diagnoses: unsatisfiable_arm_guard -->
```csharp
public int Grade(int n)

Grade(n) -> n switch {
    x when x > 5 and x < 3 => 0,
    x                      => 1
}
```

— *arm 1 of this switch in `Grade` has an unsatisfiable guard; the pattern is a member of the
subject's type, it is the guard that admits nothing.* A guard the compiler **cannot read** — one
comparing two variables, say — is not this, and is never reported: an arm is judged on its pattern
alone there, rather than the compiler announcing its own ignorance as your mistake.

An arm is reported for at most one of these three. The compiler asks, in order: is the pattern a
member of the subject's type; does the guard admit any value; does an earlier arm already match
everything this one matches. The first *no* is the diagnostic. An arm whose pattern is outside the
subject's type matches nothing, so every arm before it covers it trivially; it is `vacuous_arm`,
and not also `unreachable_arm`.

**A name in an arm pattern is introduced, never matched against.** An arm whose pattern is a bare
name already in scope is `rebinding` — the rule §2 states for clause heads, reaching arms
unchanged, and the paragraph above gives it in full:

<!-- diagnoses: rebinding -->
```csharp
public atom Pick(int n, term e)

Pick(n, e) -> e switch {
    n => :same,
    _ => :other
}
```

— *`Pick` binds `n` twice; a name means one thing in a clause. There is no mutation to assign
with, so rename the second one.* Renaming is one way out; the paragraph above gives the other, for
when you meant to match the value `n` already holds rather than introduce a new name: `== n`.

**An arm's bindings are its own.** A name bound by one arm's pattern is not in scope in another
arm's body; each arm is a separate branch, and only one of them runs. Reaching for a neighbour's
name is `unbound_variable`:

<!-- diagnoses: unbound_variable -->
```csharp
public term Bad(term e)

Bad(e) -> e switch {
    (:ok, v) => w,
    (:no, w) => w
}
```

— *`Bad` uses `w`, which nothing binds; a name comes from a clause head or a binding above it.*
The second arm is well-formed: `w` is bound by its own pattern and used in its own body.

**Every arm returns a value the signature declares.** The declared return type covers the whole
`switch`, not each arm separately, so a single arm returning something outside it is
`return_not_declared`:

<!-- diagnoses: return_not_declared -->
```csharp
public atom Verdict(bool b)

Verdict(b) -> b switch {
    true  => :yes,
    false => 0
}
```

— *`Verdict` returns a value its signature does not declare; not covered by the declared return
type: `0`. If `atom` is what you meant, fix the clause, not the signature.* The message leads with
the clause, because a mismatch is usually a clause that is wrong. Where what the clauses return
has a spelling, it then offers the wider signature they justify as the alternative. `0` has
none, so here it says that no signature is offered.

**An arm's body is checked against what it calls.** A value that reaches an arm still has to
satisfy the functions that arm hands it to; if it does not, that is `arg_not_accepted`, reported
against the *caller*:

<!-- diagnoses: arg_not_accepted -->
```csharp
public bool Big(int n)
Big(n) -> n > 100

public atom Tag(atom a)
Tag(a) -> :seen

public atom Check(int n)
Check(n) -> n switch {
    m when m > 100 => Tag(m),
    _             => :small
}
```

— *`Check` hands `Tag` an argument it does not accept; argument 1 is not covered by `Tag`'s
declared type: `int`.* The proposed edit is always to the function being checked, never to the
callee: the fix is `Check`'s to make.

**A guard may not branch.** A guard asks a question about values a clause has already matched, so a
`switch` inside one is `switch_in_guard` — a parse the expression grammar allows and the checker
refuses:

<!-- diagnoses: switch_in_guard -->
```csharp
public atom F(atom x)

F(x) when x switch { :a => true, _ => false } -> :yes
F(x) -> :no
```

— *`F` has a switch in a guard; a guard asks a question about the values a clause already matched,
it cannot branch. Move the switch into the body.*

<!-- Every example above is compiled by `check-language.sh`, which asserts the block provokes that
     diagnostic and no other. ENG-248: `unbound_variable`, `arg_not_accepted` and `switch_in_guard`
     were emitted by the compiler and named nowhere in this file, so a clean-room reader could not
     have known they existed. The audition report that found the first two counted six diagnostics
     and there were seven — `switch_in_guard` is asserted as a bare atom in `switch_tests.erl`,
     where a survey looking for `{tag, ...}` payloads does not see it. `check-switch-diagnostics.sh`
     re-reads that suite on every run rather than trusting a list here.

     THE COUNT IS NOT WRITTEN DOWN HERE, AND THAT IS THE POINT. It was seven on 2026-08-27 and nine
     on 2026-08-28, when `vacuous_arm` and `unsatisfiable_arm_guard` arrived with the valve work in
     `c7c99be`. The number seven then survived in this comment, in the audition README and in
     ENG-248 for eleven days, because each was re-read rather than re-measured — the same failure as
     the miscount above, one rediscovery later. Ask the gate; it has been right throughout. -->

---

## 6. Records

```csharp
record Order { Id: string, Total: int, Lines: list<Line> }
record Line  { Sku: string, Qty: int }
```

**shipped** — records with F3, and the `string` fields with F9. This block was tagged `not-yet`
after F3 shipped records, because `string` was still an `unknown_builtin` and the block therefore
still failed to compile — which is the bidirectional gate earning its keep in the direction that
rots quietly: nobody had to notice, CI named the line.

A record **erases to a map** carrying a tag minted from its qualified type name. Everything stays
structural — a hand-written `type` with the same tag *is* the same type — but the tag means
`Order` and `Invoice` over identical fields are two types, so `Update(Order o)` will not take an
`Invoice`.

Because a record and a `type` are two spellings of one declaration, they share one namespace with
each other and with refinements, and **a module declares each type name once**. A second
declaration is refused where it stands, naming the first; nothing silently replaces anything:

<!-- diagnoses: type_redeclared -->
```csharp
record Name { First: binary, Last: binary }

record Name1 { Value: map<string, int> }
record Name2 { Value: map<string, binary> }
type Name = Name1 | Name2
```

The same name in two modules is two types — `Sales.Order` and `Billing.Order` — and a function
may share its name with a type; neither is a redeclaration.

**Records exist for dispatch.** The tag is in the term, so a union of records is dispatched by an
ordinary clause head and checked exhaustive:

<!-- check:
record Circle { Radius: float }
record Rect { W: float, H: float }
-->
```csharp
type Shape = Circle | Rect

public float Area(Shape s)

Area(Circle c) -> 3.14159 * c.Radius * c.Radius
Area(Rect r)   -> r.W * r.H
```

This block was tagged `not-yet` from the day records shipped until F51 shipped `float`
(2026-09-16), the type its arithmetic is written in; the two records it dispatches on are
declared above it.

That is a protocol without a protocol construct. What it does **not** give you is *open* extension —
another module cannot add `Triangle` without editing `Shape`. It can **name** `Shape` after
`using Shapes` and hand a `Shape` back to `Area` (§1, F44); what it cannot do is widen it —
`type Wide = Shapes.Shape | Triangle` is legal to declare and is refused where it meets `Area`,
whose clause set is closed at every call that reaches it.
<!-- ticket 16, as amended 2026-09-11; measured by ENG-261 -->

**A record's own module may implement a protocol.** The compiler knows the protocol `Enumerable<T>`,
whose one operation folds a value: `TAcc Reduce<TAcc>(Self s, TAcc acc, fn(TAcc, T) -> TAcc f)`. An
`implements` block holds that operation's clauses, and the protocol supplies the signature. It lives
in the module that declares the record, and nowhere else. A call is written under the protocol's
name, `Enumerable.Reduce(v, …)`. Over one record it is a direct call to that record's module, and
over a union of implementing records it dispatches on the tag. **shipped**, F64.
<!-- decided by ticket 99 Q1 and Q4, spelled by ticket 91 Q2; built by F64 -->

```csharp
record Leaf { Value: int }
record Pair { A: int, B: int }
type Shape = Leaf | Pair

implements Enumerable<int> for Leaf {
    Reduce(Leaf l, acc, f) -> f(acc, l.Value)
}

implements Enumerable<int> for Pair {
    Reduce(Pair p, acc, f) -> f(f(acc, p.A), p.B)
}

public int Sum(Shape s)
Sum(s) -> Enumerable.Reduce(s, 0, (a, v) => a + v)
```

A record whose module does not implement the protocol is refused at the call. The refusal names
the declaration the record lacks:

<!-- diagnoses: protocol_not_implemented -->
```csharp
record Leaf { Value: int }

public int Sum(Leaf l)
Sum(l) -> Enumerable.Reduce(l, 0, (a, v) => a + v)
```



Construction names the type; the dot projects; `with` updates. **There are no local
bindings** — see §1 — so each of these is a function, and that is what the language looks
like:

```csharp not-yet
public Order Draft()
Draft() -> Order { Id = "A-1", Total = 500, Lines = [] }

public Order Pay(Order o)
Pay(o) -> o with { Total = 600 }

public int Amount(Order o)
Amount(o) -> o.Total
```

Note `:` in declarations and patterns, `=` in construction and update. **No optional fields** —
every declared field is always present, and absence is `option<T>`.

`with` is **width-preserving**: it updates fields that are already there and is an **error at
compile time** on one that is not, so a record cannot grow through it. There is no spread — a
widened record would carry a minted tag while not being that record, and no signature could be
written against it.

A field assignment is also checked against the type the record declaration wrote down, and that
holds at **both** spellings — `Order{ Total = :oops }` and `o with { Total = :oops }` are the same
error, because they meet the same declaration.

The name in front of the brace stands for **exactly one member**. A union has no single field set
to check against, and its members' tags differ, so constructing one by the union's name is refused
and the error lists the members:
<!-- decided by ticket 111; built by ENG-493 -->

<!-- diagnoses: construct_union -->
```csharp
record Invoice { Id: string, Amount: int }
record Receipt { Id: string, Amount: int, PaidAt: int }
type Doc = Invoice | Receipt

public Doc Raise(string id, int amount)
Raise(id, amount) -> Doc { Id = id, Amount = amount }
```

Construct the member you mean. A record is built by its own name, and a member with no record name
by a bare brace (below), which is checked against the type the site expects:

```csharp
record Invoice { Id: string, Amount: int }
record Receipt { Id: string, Amount: int, PaidAt: int }
type Doc = Invoice | Receipt

public Doc Raise(string id, int amount)
Raise(id, amount) -> Invoice { Id = id, Amount = amount }

type Event = { Kind: :placed, OrderId: string } | { Kind: :shipped, OrderId: string, Carrier: string }

public Event Placed(string id)
Placed(id) -> { Kind = :placed, OrderId = id }
```

The **subject** is checked before the fields are. `with` updates a record, so a value that may not
carry the field — an `int`, a bare `term`, a union with one member short of it — is refused, and
what is handed back is the member that lacks the field, the same residual the dot hands back when
it projects one:

<!-- diagnoses: field_absent -->
```csharp
public int Bump(int n)
Bump(n) -> n with { Total = 1 }
```

**shipped**, with two things worth knowing:

- **The pattern spelling is the type prefix, and the property pattern beneath it is still legal.**
  Dispatch is written `Area(Circle c)` — the form below. `Area({ Kind: :'Shapes.Circle' })` also
  compiles, because the tag is an ordinary field and no record-specific pattern form is *needed* —
  but it hand-writes a **compiler-minted, fully-qualified tag atom** to say "this is a Circle", which
  is the one place the surface makes an erasure detail load-bearing. It is the escape hatch, not the
  idiom, and nothing the language ships is written in it.
- **A construction names one member.** `Order { … }` is checked against the fields `Order`
  declares, and a name that stands for a union is refused, as shown above. Two single-member
  names are not checked yet: an open field set (`type O = { Kind: :o, Id: string, .. }`) and a
  name that is not a map at all (`type N = int`) both build a map from whatever fields are written.
  <!-- measured 2026-09-28 by the ENG-493 review; open on ENG-381 -->


**A brace with no type name in front builds a field set.** `{ Status = 200, Body = :ok }` is the
map `#{'Status' => 200, 'Body' => ok}`, with no `Kind`, so it is never a record, even one with the
same fields. Its type is the exact field set its values give, `{ Status: 200, Body: :ok }`, and it is
checked wherever it is used against the type expected there, as any value is. The brace field set
already had its type and its pattern; this is the expression. **shipped** — F57.
<!-- decided by ticket 78 Q7, the level ticket 48 measured missing; built by F57 -->

```csharp
module Replies

type Problem = { Error: string, At: { Line: int } }

public Problem Invalid(int line)
Invalid(line) -> { Error = "invalid", At = { Line = line } }

public int Where(Problem p)
Where({ At: { Line: l } }) -> l
```

A value takes the type its field has where the brace is used, so a lambda there has its arrow, as it
does in a record construction:

```csharp
module Steps

type Step = { Apply: fn(int) -> int }

public Step AddN(int n)
AddN(n) -> { Apply = (x) => x + n }
```

A key written twice is refused. An Erlang map literal would keep the last value without a word:

<!-- diagnoses: duplicate_field -->
```csharp
public { Status: int } Ok(int n)
Ok(n) -> { Status = n, Status = 200 }
```

<!-- decided by ticket 55; the grammar-opinion question the record section used to leave open -->

**A record pattern may name its type, and any pattern may take a trailing binder.** The name stands
in for the tag, so an erasure detail stops being something you type. The binder binds the whole
value beside whatever the pattern takes apart. All four forms are **shipped**:

<!-- check:
record Circle { Radius: int }
record Square { Side: int }
type Shape = Circle | Square
-->
```csharp
public atom Which(Shape)
Which(Circle { Radius: 1 } c) -> :unit_circle
Which(Circle c)               -> :circle
Which(Square { Side: 1 })     -> :unit_square
Which({ Side: 2 } s)          -> :two_square
Which(Square s)               -> :square
```

The last two lines are the halves separately: a bare property pattern with a binder is still legal,
and `Circle c` — a type and a name, no fields — is the shape a *parameter* already has in a
signature. The binder is a bare trailing name with no keyword: `as` is spoken for by the checked
conversion, and `=` introduces a binding in a body.

A named type narrows exactly as far as writing its tag by hand does, so a clause per member of a
union is exhaustive and one short of that is not. **`Kind` cannot be named beside a type prefix** —
it is minted, never written, and the prefix is what replaces writing it.

---

## 7. Errors

There is no global error-model preference: **write the honest value your return type admits**, and
`raise` only where it admits none.

```csharp not-yet
type option<T> = T | :nothing
type result<T, E> = T | (:error, E)
```

Both are **in the compiler**, and the block above stays planned surface for one reason: they are
**declared entries** and that namespace is lowercase, while `type` declares a PascalCase name.
So this is what the standard environment holds, not something you can type. What you can type is
the use:

<!-- check:
type Weighed = result<int, atom>
-->
```csharp
public atom Grade(Weighed w)
Grade((:error, e))     -> e
Grade(n) when n > 1000 -> :heavy
Grade(n)               -> :light
```

Exhaustive, and nothing in those clause heads knows about a bracket: `result<int, atom>` is
`int | (:error, atom)` before the checker sees it.

**Absence carries nothing; failure carries a reason.** The tag is a consequence of the payload, not
a style choice: `atom | :error` collapses (`:error` is absorbed into the atom top) while
`atom | (:error, binary)` does not.

### A failure channel that does not survive normalisation is refused

**Shipped.** A union is normalised before the checker sees it, so a failure member the success type
already contains simply disappears — and the declared type becomes the success type alone, with no
failure clause left for a caller to write. That is an **error at the declaration**, not a warning
and not a diagnostic at the match site, because the declaration is where the fix is:

    public option<atom> Lookup(int id)
    // error: `:nothing` is absorbed by `atom`
    //   the failure channel does not survive normalisation, so the type
    //   declared here IS `atom`. No caller can write the failure clause,
    //   because no failure member is left to match.
    //   hint: tag it - (:some, atom) | :nothing

The rule is one equation — reject when `T | <failure member>` is `T` — rather than a list of cases,
and that matters because the cases do not all involve an atom top. `option<option<int>>` is
`option<int>`, so "key absent" and "key present, value absent" would be the same value.
`result<(atom, binary), binary>` collapses on a **tuple shape**: `(:error, binary)` is already a
`(atom, binary)`. Both are refused, and neither has a cofinite atom anywhere in it.

It is keyed on the type, never on the spelling. `type M = atom | :nothing` is refused exactly as
`option<atom>` is, because §9 makes them one type rather than two that agree. The check runs at
every declaration that carries a written type: a signature's return and parameters, a `foreign`
signature's, a record field, a type alias body, a refinement's base — and inside a tuple or a
generic argument, since a dead channel one level down is just as dead.

`option<int>`, `option<bool>` and `result<int, binary>` are unaffected; so is `(:ok, T) | :absent`,
which is why a map lookup is spelled that way.

`raise` takes any term. **There is no `try`** — a foreign call that can throw gets a wrapper the
compiler writes from your declared return type, and process failure is `monitor` plus `receive`,
which yields a better reason than `try` does.

**A test is a declaration, and `assert` is its one assertion.** `test "name" ->` is followed by
steps, each a `var` binding or an `assert`, and an `assert` can stand nowhere else. It takes three
forms: `assert a == b`, `assert e` over a `bool`, and `assert e raises p`, which passes when `e`
raises a reason the pattern `p` matches. That last form is the one place your own code catches a
raise, so a test can say what a function does where it has no honest value to return. **shipped**
<!-- decided by ticket 133; built by F86 -->

<!-- check:
public int Halve(int n)
Halve(n) when n % 2 == 0 -> n / 2
Halve(n)                 -> raise (:odd, n)
-->
```csharp
test "an even number halves" ->
    var half = Halve(8)
    assert half == 4
    assert half < 8

test "an odd number has no half" ->
    assert Halve(3) raises (:odd, _)
```

A test compiles to an exported function named `'<name>_test'` of no arguments, so EUnit and
`rebar3 eunit` find and run it. A failed assertion raises the term EUnit's own assertion macros
raise, with the B# source as the expression, so the runner prints both sides. Had the first test
said `assert half == 5`, in a module `Halves` whose file holds the two tests after `Halve`, the
run would print:

```
**error:{assertEqual,[{module,'Halves'},
              {line,9},
              {expression,"half"},
              {expected,5},
              {value,4}]}
```

Outside a test, `assert` is refused, and the message says where it belongs:

<!-- diagnoses: assert_outside_test -->
```csharp
public int Checked(int n)
Checked(n) -> assert n > 0
```

**Shipped**, both halves: the producing half below, and the wrapper in §11.

### Any absorbed member is refused, not only the failure channel

**Shipped.** The rule above is one case of a general one: **a member you wrote that is not in the
type is an error where you wrote it.** Any member `M` of a union where `M` is already contained by
the union of the others is refused, because the type you declared is not the type you wrote and the
difference is invisible at every later site.

<!-- diagnoses: absorbed_member -->
```csharp
module Ledger

type Label = binary | string

public int Go(int id)
Go(id) -> id
```

`string` is `binary` refined by UTF-8, so `Label` **is** `binary` and the second member is not in
it. The repair is offered as a **fork** — delete the absorbed member, or narrow the one absorbing
it — because the compiler knows the type and cannot know the intent. Someone writing
`binary | string` wanted either-or; the mechanical repair, `type Label = binary`, is the one thing
they almost certainly did not mean.

The failure channel keeps its own hint, because *"no caller can write the failure clause"* is a
sharper sentence than the general one and its repair is specific. It is the same rule and the same
error, reported with a hint that knows more.

The cost is deliberate and worth stating: `type Envelope = term | int` is refused, so a union that
is only ever passed through can no longer be written un-named. The repair is free, because the
normalised type *is* the repair and the compiler prints it.

### A union no clause head can take apart is refused

**Shipped.** A union earns its keep by being taken apart. If two of its members can be neither
**reached** by a pattern nor **separated** by a guard, the declaration is refused where it is
written:

<!-- diagnoses: indiscriminable_union -->
```csharp
module Slots

type Slot = map<string, int> | map<string, binary>

public int Go(int id)
Go(id) -> id
```

Both members survive normalisation, so the rule above does not fire: neither contains the other.
What is missing is a way to *reach* them. `map<K, V>` ships with no pattern form (§9), and `is_map`
cannot tell a `map<string, int>` from a `map<string, binary>`, so `Slot` can be declared, passed
and returned and never matched on.

**This refusal is temporary by construction, and says so.** It names the pattern grammar as its
reason, because the day a map pattern form ships, `Slot` becomes legal with no change to this rule.

The criterion is a **clause head**, not a BEAM guard, and the difference decides a real case.
`type Xs = list<int> | list<binary>` is **legal**. A guard-only criterion would refuse it, because
no BEAM guard reaches *inside* a list — `is_list` is true of both members. A **pattern** does reach
inside: `[x, ..rest]` binds the element, and here `is_integer` on that binding decides which member
the value came from. **Reaching is the criterion, and deciding is not**: the guard settles this
example, but the rule asks only that a pattern reach the member — see the container note below,
where reaching and deciding come apart. `atom | int` is legal for the other half of the criterion: neither member has a pattern
of its own, and `is_atom` tells them apart without one.

So the two halves are asked in order — *is there a pattern that reaches this member*, and failing
that, *is there a guard that separates it from the others* — and `Slot` above is the shape that
answers no to both. The question is asked of the type **after** normalisation, so
`type C = A | B` over two unions is judged on what `C` actually is, not on the two names written.

**The check does not recur into a container, and that is decided rather than pending.**
`list<map<string, int>> | list<map<string, binary>>` is **legal**, though it holds one level in
exactly the members `Slot` is refused for: the list spine is a pattern that *reaches* both members
without *separating* them, and the criterion asks only the first.

**That is decided, and decided toward accepting.** A union of that shape
names a real set of values — every one can be built, passed and returned — so the objection belongs
to the advice given when you try to dispatch on it, not to the declaration. The repair is to tag
the two members, which is what a discriminated union looks like when its members are not
self-discriminating. The compiler's job is to say so: it does not recommend a signature it would
refuse, and it does not validate a foreign term into a union whose members it cannot report having
told apart.

<!-- ticket 70, resolved 2026-09-09: the criterion stays reachability; the two owed diagnostics
     are the F25 corrected signature and ValidateAs<T>'s target. -->

### A deliberate crash is spelled `raise`

`raise` is a **keyword**, so it cannot also be a name: a parameter called `raise` is a syntax
error, exactly as one called `and` is. A crash could have been an ordinary function returning
`none` and needing no grammar at all; the keyword was chosen on read cost, because a function is
lexically identical to a call, keeps its signature in another file, and leaves no single token
that finds every crash site.

Its type is `none`, the bottom — a type no value inhabits and therefore a subtype of every other.
That is what lets a raising clause stand beside one that returns a value without widening the
declared return type: the crash contributes nothing to the type the clauses justify.

<!-- check:
type Fetched = int | (:error, atom)
-->
```csharp
public int Unwrap(Fetched r)
Unwrap((:error, e)) -> raise e
Unwrap(v)           -> v
```

`Unwrap` returns `int` and means it. The reason travels in the argument position rather than as an
effect on the signature, so there is **no checked-exception surface**: what a function raises is
data it was handed, and nothing in a caller's type has to account for it.

A function whose every path crashes **says so by being declared `none`**, because the bottom is
first-class rather than checker-internal. The reason it is writable is an asymmetry rather than a
use case: `none` already appears in compiler output — every exhaustive function's residual is it —
so a reader meets the name whether or not the language lets them write it, and `term`, the other
end of the same lattice, has always been writable.

```csharp
public none Reject(term reason)
Reject(reason) -> raise (:rejected, reason)
```

What that buys is a **named, greppable, type-checked crash site** obtained from the lattice rather
than from a propagating constraint: `raise` is the primitive, and this is the function. A body that
*returns a value* under a `none` return is refused, since no value inhabits the empty type — which
is the whole content of the declaration.

**`none` and `:nothing` are opposites, not synonyms.** `none` is a *type* no value inhabits, so
`-> none` means **does not return**. `:nothing` is a *value* meaning absence, the one `option<T>`
carries. A function returning `:nothing` returns normally and hands back a value; a function
returning `none` never hands anything back at all. They read as near-synonyms and nothing else in
the language is as easy to swap by accident.

**And `none` is not C#'s `void`** — the same warning, read from the other side. `void` says a
method **does** return and hands back nothing worth binding; `none` says it **does not return** at
all. C# needs `void` because a method can complete without producing a value. B# never needs it,
because on the BEAM every call that returns, returns something — so "no useful result" is spelled
`:nothing` or `:ok`, as a *value*. **`:nothing` is what `void` translates to here; `none` is not.**

C#'s own way of saying never-returns is the `[DoesNotReturn]` attribute — an annotation the flow
analysis reads, sitting beside a return type rather than being one. Here it *is* the return type,
and the checker uses it as one: a raising clause contributes nothing to the type its clauses
justify, which is why `Unwrap` above can declare `int` and mean it.

That is also why escalating from
the `result` channel to a crash is an ordinary clause and needs no `?` and no `unwrap` primitive —
a raised reason and a carried reason are the same kind of thing, and share their vocabulary with
`result`'s `E`.

**The exception class is the BEAM's `error`** — the one that kills processes and that
`function_clause` belongs to. It is not `throw`. The BEAM's `throw` is the *catchable* non-local
return, so spelling this `throw` as C# does would read as recoverable where the language means
fatal. `throw` and `exit` have no producing spelling at all: clause heads and the `result` channel
replace the first, and stopping yourself is a return value under §14's `(:stop, Reason, State)`.

Any term is a legal reason; an atom or a tagged tuple is the recommendation.

A guard is not a place a program may crash on purpose, and a guard shares the whole expression
grammar — so this parses and is refused:

<!-- diagnoses: raise_in_guard -->
```csharp
public int F(int x)
F(x) when raise :boom -> x
F(_)                  -> 0
```

— *`F` raises in a guard; a guard chooses which clause runs, it cannot crash. Move the raise into
the body of the clause it should fail.*

### What a wrapped foreign call fails with

`foreign_error` is the type the compiler-written wrapper produces. It is a **declared entry** the
compiler ships rather than something you write, and it stays in the planned-surface block for the
same reason `option` and `result` do — that namespace is lowercase and `type` declares a PascalCase
name:

```csharp not-yet
type foreign_error = (:error, term) | (:throw, term) | (:exit, term)
```

**The exception class is carried, not flattened**, and that is the whole reason the type has three
members instead of one payload. `{noproc, ...}` needs its `:exit` tag to read as *the callee is
dead* rather than as a value the callee returned, and those are different repairs. So recognising a
foreign failure is an ordinary clause head, exhaustive with no catch-all over the classes:

<!-- check:
type Parsed = result<int, foreign_error>
-->
```csharp
public atom Diagnose(Parsed p)

Diagnose((:error, (:error, _))) -> :not_a_number
Diagnose((:error, (:throw, _))) -> :library_signalled
Diagnose((:error, (:exit, _)))  -> :callee_is_down
Diagnose(n)                     -> :parsed
```

The doubled `:error` is not a slip: the outer one is `result<T, E>`'s own failure tag and the inner
one is the exception class.

**Naming `foreign_error` is what asks for the wrapper**, and it is the only payload that does. It
names an exception *class*, which no other type spells, so writing it says *this function throws and
I want the throw as a value*. Write a mapping clause if you want a domain reason.

**A payload that is not `foreign_error` is an ordinary union, not an error.** Most of OTP returns its
failures as values rather than throwing — `file:read_file/1` gives back `{ok, Binary} | {error,
Reason}` and never raises — so that shape is declared by writing it, and the compiler emits no
wrapper because there is nothing to catch:

<!-- check:
type Contents = (:ok, binary) | (:error, atom)
-->
```csharp
public atom Report(Contents c)

Report((:ok, _))    -> :read
Report((:error, e)) -> e
```

The two channels compose in one declaration when a function does both — an `(:error, foreign_error)`
member beside an `(:error, atom)` member gets the wrapper for the throw while the value arm stays an
ordinary value.

<!-- ticket 56, built as F23; it reversed F19 §2, and the measurement that decided it is
     in that ticket -->
**shipped** — and it reverses the *"`E` is fixed for a foreign declaration"* rule this
section used to state.

---

## 8. Pipelines

The **pipe** `|>` passes the value on its left in as the **first argument** of the call on its
right. It is a rewrite and nothing else — `xs |> Sum(0)` *is* `Sum(xs, 0)`, so exhaustiveness, the
five check sites and the emitted `-spec` all see an ordinary call.

```csharp
public int Restated(list<int> xs)
Restated(xs) -> xs |> Sum(0)

private int Sum(list<int> xs, int acc)
Sum([], acc)          -> acc
Sum([x, ..rest], acc) -> Sum(rest, acc + x)
```

The right operand is a **call**, never a bare name: `xs |> Sum` is a *syntax* error rather than a
type error, because the pipe rewrites a call and `xs |> Sum()` is the spelling. A function's name
as a value belongs in argument position, `List.Map(xs, Sum)` (§9), and a call through a bound name
is a call the pipe rewrites too: `n |> rule()` is `rule(n)`. <!-- ticket 75, 2026-09-12; F46 -->



Names are **qualified** — `List.Sum`, not `xs.Sum(0)`. Method-call syntax would need type-directed
resolution of an unqualified name, which the language has deliberately closed off. The pipe is what
survived that argument rather than a second spelling beside it.

`|?>` is the **valve**: it stops on the first `(:error, _)` or `:nothing`, runs no further stage,
and returns that value unchanged.

```csharp
type Res = int | (:error, atom)

public Res Place(int n)
Place(n) -> Validate(n) |?> Charge()

private Res Validate(int n)
Validate(n) when n > 0  -> n
Validate(n) when n <= 0 -> (:error, :bad_request)

private Res Charge(int v)
Charge(v) -> v * 2
```

`Charge` is declared over `int` and **not** over `Res`, which is the payoff rather than an
oversight: the valve has already subtracted the error member, so what reaches a stage is the
narrowed type, and naming the whole union there would claim a case the function can never be
handed. A `|?>` over a type carrying **neither** member is an error rather than a dead
branch — the compiler says to write `|>` instead.

The second member is why the operator exists at all. `:nothing` is absence, and a chain of lookups
that may find nothing is the shape the valve was borrowed for:

```csharp
module Absent

type Maybe = int | :nothing

public Maybe Load(int id)
Load(id) -> Fetch(id) |?> Double()

private Maybe Fetch(int id)
Fetch(0) -> :nothing
Fetch(n) -> n

private Maybe Double(int v)
Double(v) -> v * 2
```

`Load(4)` is `8` and `Load(0)` is `:nothing`, with `Double` never entered. `Double` is declared over
`int`: the stage sees the subject with **both** members subtracted, so absence never reaches it.

The set is fixed at those two and is not open to a type of your own. A short-circuit on any other
member would need the stage's declared parameter type to decide where the flow stops, and a
narrowing stage would then make an infallible subject appear fallible — so `binary |?> Decode()`,
where `Decode` takes a `string`, stays an error.

The escape hatch is the operator's **absence**. Write `|>` and match `(:error, _)` in your own
clause when a stage wants to inspect the failure; that is also the only way to turn one error into
another.

**The valve is how a request pipeline composes.** A chain of stages, each free to halt by producing
a finished response, is the shape every serious web framework on this platform is built from —
routing is one stage near the end rather than the whole program.

```csharp
module Web

record Request  { Path: atom, User: atom, Hits: int }
record Response { Code: int, Body: atom }

type Conn = Request | (:error, Response)

public (:error, Response) Handle(Request req)
Handle(req) -> Auth(req) |?> Quota() |?> Dispatch()

private Conn Auth(Request r)
Auth({ User: :anonymous }) -> (:error, Response{ Code = 401, Body = :unauthorized })
Auth(r)                    -> r

private Conn Quota(Request r)
Quota(r) when r.Hits > 100 -> (:error, Response{ Code = 429, Body = :too_many })
Quota(r)                   -> r

private (:error, Response) Dispatch(Request r)
Dispatch(r) when r.Path == :orders -> (:error, Response{ Code = 200, Body = :orders })
Dispatch(r)                        -> (:error, Response{ Code = 404, Body = :not_found })

public Response Serve(Request req)
Serve(req) -> Unwrap(Handle(req))

private Response Unwrap((:error, Response) halted)
Unwrap((:error, resp)) -> resp
```

**The terminal stage never passes through**, so it is declared `(:error, Response)` — a `200 OK`
from the router is also a halt. That is what makes `Handle`'s return type say the pipeline *always*
produces a response, and it is why `Unwrap` is **one clause** the compiler proves is enough. A
signature stating that a stage always halts is something neither of the neighbouring frameworks can
express, because in both a halted value and a live value have the same type.

The cost is the word. A router that cannot fail is declared `(:error, Response)`, and that atom
reaches the emitted `-spec` and the crash report. And a stage that has to run on *both* outcomes, a
logger being the obvious one, is **not a stage**: it takes `|>` and wraps the chain from outside,
because skipping the stage is precisely what the valve is for.
<!-- decided by ticket 31, measured against Plug and ASP.NET Core; the atom is ticket 49's question -->

Both operators are built, and so are the collection operations they are usually shown with.
*Corrected 2026-09-04: this paragraph said those operations were "**not** built", which was true
when written and stopped being true when the reserved qualifiers below shipped.* What remains unbuilt is
the function
*value* that `f` and `g` stand for below, which this language was measured not to have — so the
operations that take one wait with it:

```csharp not-yet
xs |> List.Map(f) |> List.Filter(g)
```

The compiler inlines its own collection operations, which recovers precise emitted types that a
call to a generic function loses. A **comprehension** builds a list from lists. A generator's
pattern is anything a clause-head parameter accepts, and it narrows the element type, which
`List.Filter` cannot do, because a predicate answers only `bool`. An element the pattern refuses is
skipped. A `when` guard may follow any generator, under guard rules, and a later generator sees the
names bound before it:

```csharp
record Receipt { OrderId: int, Pence: int }
type Charge = Receipt | (:error, string)

public list<Receipt> Settled(list<Charge> cs)
Settled(cs) -> [r for Receipt r in cs]

public list<Receipt> Large(list<Charge> cs)
Large(cs) -> [r for Receipt r in cs when r.Pence >= 10000]
```
<!-- decided by ticket 114, overruling ticket 17's "no comprehension syntax"; built as F65 -->

A `when` narrows the generator before it, as an arm's guard narrows its pattern, so the list
below is the refined one its signature declares:

```csharp
type NonNegative = int where value >= 0

public list<NonNegative> Kept(list<int> xs)
Kept(xs) -> [n for int n in xs when n >= 0]
```
<!-- amended by David reviewing F65, recorded in ticket 114; built by ENG-572 -->

Each lowers to one Erlang comprehension. Written without one, `Settled` is a fold with a `switch`
inside it, where the arm `Receipt r` narrows:

```csharp
record Receipt { OrderId: int, Pence: int }
type Charge = Receipt | (:error, string)

public list<Receipt> Settled(list<Charge> cs)
Settled(cs) -> cs |> List.Fold([], (acc, c) => c switch {
    Receipt r   => [r, ..acc],
    (:error, _) => acc
}) |> List.Reverse()
```

A generator whose pattern no element can match is a warning, as a vacuous `switch` arm is. A
`Refund` is not a `Charge`, so this comprehension is always empty:

<!-- diagnoses: vacuous_generator -->
```csharp
record Receipt { OrderId: int, Pence: int }
record Refund { OrderId: int, Pence: int }
type Charge = Receipt | (:error, string)

public list<Refund> Refunds(list<Charge> cs)
Refunds(cs) -> [r for Refund r in cs]
```

**decided**

### Reserved qualifiers — `List`, `Term` and `Map`

**A collection operation is a rule in the compiler, not a module that ships.** Every operation
under a reserved qualifier is a compiler-known signature, typed at the site that uses it with that
site's ground element type, over **the OTP function that already does it**: `List.Sum` is
`lists:sum/1`, `List.Sort` is `lists:sort/1`. No `List.beam` is produced, a compiled program's only
runtime dependency is the BEAM and its standard library, and **no `using` line is ever written**
for one:

```csharp
module Totals

public int Total(list<int> xs)
Total(xs) -> List.Sum(xs)

public int Count(list<int> xs)
Count(xs) -> xs |> List.Length()

public list<int> Newest(list<int> xs)
Newest(xs) -> List.Reverse(xs)

public list<int> Ranked(list<int> xs)
Ranked(xs) -> List.Sort(xs)

public atom Before(int a, int b)
Before(a, b) -> Term.Compare(a, b)

public map<string, int> Seen(map<string, int> counts, string word)
Seen(counts, word) -> Map.Put(counts, word, 1)

public list<(string, int)> Entries(map<string, int> counts)
Entries(counts) -> Map.ToList(counts)
```

`Term.Compare` returns `:lt | :eq | :gt` — the universal-order escape, and an ordinary union a
`switch` must cover; no OTP function answers in those terms, so it is generated into the module
that uses it, as `List.Insert` and `String.Replace` are. `List.Map`, `List.Filter` and `List.Fold` take a function value
(§9), and `List.Fold`'s callback takes the accumulator first, `(acc, x)`, though `lists:foldl`
calls its fun the other way round. Standard-library breadth is in scope, one row per
operation; the rows built today are `Sum`, `Length`, `Reverse`, `Sort`, `Map`, `Filter`, `Fold`,
`FoldRight`, `Seq`, `Concat`, `Zip`, `Flatten`, `Insert`, `Contains`, `Delete` and `Duplicate` under
`List`; `FromList`, `ToList`, `Put`, `Get`, `Remove`, `Update`, `Has`, `Keys`, `Values`, `Size`, `Merge`,
`Take` and `Drop` under `Map`; `Split` and `Replace` under `String`; `Term.Compare`,
`Float.FromInt`, `Int.FromString`, `Enum.SortBy`, `Enum.WithIndex`, `Enum.Map`, `Enum.Sum`, `File.Read`, `Set.FromList`, `Set.Has`, `Set.Size`, `Set.ToList`, `Set.Union`, `Heap.FromList`, `Heap.Put`, `Heap.Pop` and `Heap.?Pop`. For `List` and `Map` the names, argument order and
behaviour are Elixir's, the collection first so a pipe feeds it: `List.Zip` stops at the shorter
list, `List.Flatten` flattens at every depth, `List.Insert` counts a negative index from the end,
and `Map.Update` takes a default for a missing key. A row keeps its argument's types: `Map.Put`
over a `map<string, int>` is a `map<string, int>`, `Map.ToList` of one is a `list<(string, int)>`,
and `List.Flatten` of a `list<int | list<int>>` is a `list<int>`.

`String` holds the text operations, over OTP's `string` module. Two are built:

```csharp
module Fields

public list<string> Of(string line)
Of(line) -> String.Split(line, ",")

public int Count(string line)
Count(line) -> line |> String.Split(",") |> List.Length()

public list<string> OfMixed(string line)
OfMixed(line) -> line |> String.Replace(";", ",") |> String.Split(",")
```

`String.Split` cuts at every separator, so `"a,,b"` is three pieces with an empty one in the
middle. `String.Replace` replaces every occurrence of its pattern and answers one `string`, so
`OfMixed` of `"a;b;c,d"` is four pieces. Every argument is a `string`, and so is the answer or
each piece of it; a `binary` is refused in any position, since nothing says its bytes are text. The names are Elixir's and the behaviour is that of OTP's
`string:split/3` and `string:replace/4`, which are not byte searches: looking for `e` does not
find an `e` that carries a combining accent.

`Int` holds the conversions to an integer. One is built:

```csharp
module Basket

public int Quantity(string field)
Quantity(f) -> Int.FromString(f)

public int Total(string line)
Total(line) -> List.Sum([Int.FromString(f) for f in String.Split(line, ",")])
```

`Int.FromString` reads text as OTP's `binary_to_integer/1` reads it, so `Quantity` of `"42"` is
`42` and `Total` of `"10,20,30"` is `60`. Text that is no integer crashes, and the crash names the
text: `Quantity` of `"1x"` raises `(:badarg, "1x")`, which `bsc` prints as `crashed: badarg "1x"`,
and `Total` of `"10,2o,30"` prints `crashed: badarg "2o"`, the field and not the line. Its text is
a `string`; a `binary` is refused.
<!-- decided by ticket 97 (the row) and ticket 123 (what the plain form raises); built by F77 -->

`Enum` holds what is the same over any collection. Four operations are built: three over a list
alone, one of them a sum, and one over a list and over a map. The first sorts:

```csharp
module Standings

public list<(string, int)> Table(list<(string, int)> results)
Table(results) -> Enum.SortBy(results, Rank)

int Rank((string, int) result)
Rank((team, points)) -> 0 - points
```

`Enum.SortBy` orders a list by the key its function gives each element, smallest first, and
answers a list of the same elements. The sort is stable: elements with the same key keep the order
they came in, so `Table` of `[("Rovers", 7), ("United", 9), ("Albion", 7), ("City", 4)]` is
`[("United", 9), ("Rovers", 7), ("Albion", 7), ("City", 4)]`, with `Rovers` still ahead of
`Albion`. Sorting by a key is written `Enum.SortBy` only; `List.SortBy` is refused as an operation
`List` does not have. `Enum.SortBy` has no operation over a `map`, so a `map` is refused as an
argument that is no list.

The second numbers a list's items:

```csharp
module Podium

public list<(string, int)> Places(list<string> finishers)
Places(finishers) -> [(name, place + 1) for (name, place) in Enum.WithIndex(finishers)]
```

`Enum.WithIndex` gives each item and then its place, counting from 0, so
`Enum.WithIndex(["a", "b"])` is `[("a", 0), ("b", 1)]`. A podium counts from 1, so `Places` adds
one: `Places` of `["Asha", "Ben"]` is `[("Asha", 1), ("Ben", 2)]`. `List.WithIndex` is refused as
an operation `List` does not have.
<!-- decided by ticket 126; built by F80 -->

`Enum.Map` is built over a list and over a map:

```csharp
module Stockroom

public int Stock(map<string, int> counts)
Stock(counts) -> Enum.Sum(Enum.Map(counts, (sku, n) => n))

public list<int> Restocked(list<int> shelves, int extra)
Restocked(shelves, extra) -> Enum.Map(shelves, n => n + extra)
```

Over a list its function takes each item. Over a map it takes each entry's key and value, and
the answer is a list of what it gave, one item for each entry, in the order `Map.ToList` gives
the entries: `Stock` of `{ "nut" = 2, "bolt" = 5 }` maps to `[5, 2]` and sums it to `7`.
`Enum.Sum` adds up a list of `int`.
<!-- decided by ticket 129 and ticket 96 Q5; built by F82 -->

A list and a map each have their own operation under `Enum`, chosen from the argument's type when
the program is compiled. A value that may be either has none, and is refused whichever of the two
have been built:

<!-- diagnoses: enum_two_kinds -->
```csharp
module Ranking

public list<int> Ordered(list<int> | map<string, int> scores)
Ordered(scores) -> Enum.SortBy(scores, s => s)
```
<!-- decided by ticket 96 Q5 (one `Enum`, chosen by the argument's type) and ticket 124
     (`Enum.SortBy`, stable); built by F78 -->

One operation is built under `File`:

```csharp
module Slurp

public binary Read(string path)
Read(path) -> File.Read(path)

public list<string> Lines(string path)
Lines(path) -> Split(ValidateAs<string>(File.Read(path)))

list<string> Split(result<string, ValidationError> checked)
Split((:error, _)) -> raise :not_text
Split(text) -> String.Split(text, "\n")
```

`File.Read` is the file's bytes, as OTP's `file:read_file/1` reads them: a `binary`, since nothing
says a file is text. `Lines` checks that once with `ValidateAs<string>` and splits what it gets. A
file that cannot be read crashes, and the crash names the file: `Read` of `"/no/such.txt"` raises
`(:enoent, "/no/such.txt")`, OTP's reason and then the path, which `bsc` prints as
`crashed: enoent "/no/such.txt"`. A directory's path gives `eisdir`. The path is a `string`; a
`binary` is refused.
<!-- decided by ticket 120 (the row) and ticket 127 (what it raises, and that no `File` written
     in B# ships); built by F79 -->

A set is written `set<T>`, and five operations are built under `Set`:

```csharp
module Grove

public set<(int, int)> Trees(list<(int, int)> positions)
Trees(positions) -> Set.FromList(positions)

public bool Blocked(set<(int, int)> trees, (int, int) at)
Blocked(trees, at) -> Set.Has(trees, at)

public int Count(set<(int, int)> trees)
Count(trees) -> Set.Size(trees)

public list<(int, int)> Listed(set<(int, int)> trees)
Listed(trees) -> Set.ToList(trees)

public set<(int, int)> Both(set<(int, int)> a, set<(int, int)> b)
Both(a, b) -> Set.Union(a, b)
```

`Set.FromList` builds a set of a list's elements, each once; `Set.Has` asks whether a value
is in one; `Set.Size` counts its elements; `Set.ToList` returns them as a list; and `Set.Union`
combines two sets. `set<T>` is another way to write `map<T, list<none>>`, the map from each element to
`[]` that OTP's `sets` builds, so every `Map` operation also takes a set. A set
handed to Erlang is OTP's own set, and one coming back is checked as any map is. No literal builds a set, and
intersection and difference are not built.
<!-- decided by ticket 128 and ticket 130; built by F83 and F84 -->

A heap is written `heap<E, P>`: elements of type `E`, each with a priority of type `P`, handed
back smallest priority first. Four operations are built under `Heap`:

```csharp
module Retries

// Webhook deliveries waiting to be retried, and when each is due.
public heap<string, int> Waiting(list<(string, int)> due)
Waiting(due) -> Heap.FromList(due)

public heap<string, int> Later(heap<string, int> waiting, string delivery, int at)
Later(waiting, delivery, at) -> Heap.Put(waiting, delivery, at)

public list<string> InOrder(heap<string, int> waiting)
InOrder(waiting) -> Heap.?Pop(waiting) switch {
    (delivery, _, rest) => [delivery, ..InOrder(rest)],
    :nothing            => []
}

public int Count(heap<string, int> waiting)
Count((n, _)) -> n
```

`Heap.FromList` builds a heap from `(element, priority)` pairs; `Heap.Put` adds one, the element
and its priority handed over apart; `Heap.Pop` hands back the element with the smallest priority,
that priority, and the rest of the heap, and crashes on an empty heap, where `Heap.?Pop` answers
`:nothing`. Of two entries with one priority the smaller element comes out first, and an entry put
twice is kept once. `heap<E, P>` is another way to write `(int, Tree<(P, E)>)`, with
`Tree<T> = :nil | (T, Tree<T>, Tree<T>)`: the size and the balanced tree OTP's `gb_sets` builds
over `(priority, element)` pairs. So a pattern takes one apart, as `Count` does, and a heap handed
to Erlang is OTP's own. The tree's order is a rule its shape does not state: its root is not the
smallest entry, and a tuple written by hand out of order is a heap that answers wrongly. A
function written over `heap<E, P>` with `E` and `P` its own type variables answers `term` for
them, as it does for a type variable inside any recursive type. Nothing reads a heap's smallest
entry without taking it, or its largest.
<!-- decided by ticket 142 and ticket 143; built by F90 -->

Looking for a value the collection cannot hold is refused, because the answer is known before the
program runs:

<!-- diagnoses: sought_never_found -->
```csharp
module Tags

public bool Tagged(list<atom> tags)
Tagged(tags) -> List.Contains(tags, "urgent")
```

**An operation that can find nothing comes as a pair.** The plain name is the assertive form: it
returns the value, and it crashes where there is none. The same call with a `?` after the
qualifier's dot is the second form, which returns the value or `:nothing`:

```csharp
module Stock

public int Held(map<string, int> counts, string sku)
Held(counts, sku) -> Map.Get(counts, sku)

public int HeldOrZero(map<string, int> counts, string sku)
HeldOrZero(counts, sku) -> Map.?Get(counts, sku) switch {
    :nothing => 0,
    n        => n
}
```

`Map.Get` is for a key the program knows is there. Its type is the map's value type, an `int`
here, and a key the map does not hold is a bug: the call crashes naming the key, `badkey "sku-9"`.
`Map.?Get` is for a key that may be missing. Its type is `option<int>`, so the two arms above
close the `switch` with no catch-all. Both are OTP's `maps:get`, and the key is a sought value
like `List.Contains`'s: one the map's key type could never hold is refused.

The `?` is the call's own token and not part of the operation's name. It is not C#'s `?.` either:
nothing here is null, and the marker tests nothing about the value on its left. It selects one of
two forms the compiler supplies, so it exists only under a reserved qualifier. A function of your
own has the one form its signature declares:

<!-- diagnoses: second_form_not_standard -->
```csharp
module Report

public list<int> Open(int n)
Open(n) -> Orders.?All(n)
```

And an operation that always has an answer has no second form to call:

<!-- diagnoses: no_second_form -->
```csharp
module Sums

public int Total(list<int> xs)
Total(xs) -> List.?Sum(xs)
```

A conversion that can fail is a pair too, and its second form carries the reason: the text it
could not read.

```csharp
module Till

public int Quantity(string field)
Quantity(field) -> Int.?FromString(field) switch {
    (:error, text) => 0,
    n              => n
}
```

`Int.?FromString` is a `result<int, string>`, which is the number or `(:error, text)`, so
`Quantity` of `"42"` is `42` and of `"1x"` is `0`. A lookup that finds nothing has no reason to
give, so `Map.?Get` answers `:nothing`; a parse has one, so `Int.?FromString` answers the text.

`Map.Get`, `Int.FromString`, `List.First` and `List.Last` are pairs, and so are `Enum.At`,
`Enum.Max`, `Enum.Min`, `Enum.MaxBy`, `Enum.MinBy` and `Enum.Find`. On an empty list
`List.First` and `List.Last` crash, and `List.?First` and `List.?Last` answer `:nothing`. The
six under `Enum` live there as Elixir's do, so `List.Max` is refused:

```csharp
type Order = (int, int)

public option<Order> FirstUnder(list<Order> orders, int limit)
FirstUnder(orders, limit) -> Enum.?Find(orders, ((_, total)) => total < limit)

public Order Biggest(list<Order> orders)
Biggest(orders) -> Enum.MaxBy(orders, ((_, total)) => total)
```

`Enum.At` counts from 0, and a negative index counts from the end, so `Enum.At(xs, -1)` is the
last element. `MaxBy` and `MinBy` keep the first of equal keys.
<!-- which of equal keys: ticket 139 -->
<!-- pairs: tickets 48 Q8 and 96 Q3; a conversion's: ticket 97 Q2; the marker: ticket 108;
     built by F81, F88 and F89; At, Max, Min and Find under Enum: ticket 138 -->

**Nine names are reserved: `List`, `Map`, `Term`, `Float`, `String`, `Int`, `Enum`, `File` and `Set`.** Every qualifier the
standard environment adds is reserved on the same terms. `Map` was reserved before it had an
operation — reserving it later would have meant taking it away from a program that had already
used it.

The reservation burns the **bare name only**. `module List` is refused; `module Shop.Collections.List`
is perfectly legal, and so is any other path with `List` as a segment. What is refused is the one
place the two could be confused — a call whose qualifier means both:

```csharp illustrative
using Shop.Collections      // this namespace holds a module called List

Counted(n) -> List.Length([n, n])   // error: `List` means two things here
```

The import itself is fine; only the call is refused, and the diagnostic names both claimants and
prints the module's full path as the fix. Nothing is burned and nothing is silent — the quiet
resolution other languages take here is exactly what is being refused. **shipped**
<!-- decided by ticket 67 (and 48 for `Map`), lowered to OTP by ticket 96 Q1; built by F32 and F62.
     Ticket 96 Q6 reserves each qualifier the standard environment adds; `String` is F76's.
     Ticket 122 decided that `String.Replace` replaces every occurrence. -->

---

---

## 9. Generics

Real parametric polymorphism, in its smallest working form. **Two halves, both built as far as a
signature goes**; the split is the generics design's own — *"the costs are asymmetric and they do
not chain"* — and what the second half still waits for is the arrow type, not the variable.

### Parametric types — shipped

Ground applications and parametric aliases. `list<T>`, `option<T>` and `result<T, E>` come from the
standard environment; your own take a parameter at the declaration and are PascalCase like any
other user type.

```csharp
type Pair<T> = (T, T)

public int Sum(Pair<int> p)
Sum((a, b)) -> a + b
```

**The variable is gone before the type algebra sees anything.** `Pair<int>` is the tuple, and
`option<int>` and a hand-written `int | :nothing` are not two types that agree — they are one type.
So a bracket costs no new node in the checker and nothing in the emitted code: what is published is
the expanded ground `-spec`.

A recursive type is **expanded, not refused**. Recursion is **equirecursive** — two spellings of the
same set are one type, with no conversion between them — and must be **contractive**. Subtyping over
one is decided coinductively, so a definition that unfolds an extra level is interchangeable with the
one it unfolds.

A definition whose recursion passes through a **constructor** — a tuple, a `list<T>`, or a record
field — describes a real set of values, and the checker sees through it well enough to prove a
two-clause function exhaustive **with no catch-all**:

```csharp
type Tree = :leaf | (:node, Tree, Tree)

public int Size(Tree t)
Size(:leaf)         -> 0
Size((:node, l, r)) -> 1 + Size(l) + Size(r)
```

**shipped** — `:leaf` and the node tuple partition `Tree`, so the pair is total and a `_` would be
refused as unreachable. Delete either clause and the residual names the shape that is missing rather
than unfolding forever. The emitted `-spec` is a recursive Erlang `-type`, not `any()`, and
`ValidateAs<Tree>` generates a validator that calls itself: handed `(:node, :leaf, 7)` it returns
`(:error, {Kind = :'ValidationError', Expected = "Tree", Path = ["(3)"], Reason = :mismatch})` —
the position inside the tree, the type expected there, and what was wrong.

A definition whose recursion passes through nothing but unions and aliases describes no value at
all, and no amount of implementation will change that. A union is a **Boolean connective, not a
constructor**, so this stays an error now that the one above is not:

```csharp not-yet
type X = X | int
```

The compiler says which of the two it has found. That distinction is the whole reason it is written
down here: an author who wrote the first should wait for a feature, and an author who wrote the
second should rewrite their type, and one diagnostic cannot tell them apart.

### Dictionaries — `map<K, V>`

A record fixes its field names in the source. A `map<K, V>` does not: the keys arrive at runtime and
there can be unboundedly many, which is what a dictionary is. Both are maps on the runtime; they are
told apart by whether the set of keys is written down.

```csharp
type Assigns = map<atom, term>

public Assigns Passthrough(Assigns a)
Passthrough(a) -> a
```

**shipped** — the type can be declared, passed, stored in a record field and returned. It is
**covariant in its value**, so a `map<atom, int>` goes where a `map<atom, term>` is asked for and not
the other way round.

A record is **not** a `map<K, V>`. A declared record carries a minted `Kind` tag, and this type
excludes exactly that — so `Order` will not pass where `map<atom, term>` is expected, and a brace map
with no tag will.

**Matching one in a clause head is not built.** That is deliberate rather than pending: a pattern
over an unbounded key set cannot be proved exhaustive, because no finite set of clauses ever closes
the residual — and cross-clause exhaustiveness is the guarantee every other head in this language
keeps. So the compiler refuses the head and says which half it has:

```csharp not-yet
public term Read(map<atom, term> a)
Read({ Status: s }) -> s
```

Reading one value out by its key is `Map.Get`, which crashes on a key the map does not hold, or
`Map.?Get`, which returns `:nothing` for one (§8's reserved qualifiers, F81). Walking all of them
is built too: `Map.ToList`, `Map.Keys` and `Map.Values` keep the map's key and value types, and
`Map.Put`, `Map.Remove` and `Map.FromList` build one (F75). Coming
**in**, it is checked: a map from outside crosses as `map<term, term>` and `ValidateAs<map<K, V>>`
walks its entries (§4, §10) — **shipped**, F43.

### Polymorphic function signatures — shipped

A variable declared after the function name, C#'s convention, and chosen by every call from its
arguments. One `Prepend` serves every element type:

```csharp
module Rows

type FetchError = (:unknown_status, atom)

public result<list<atom>, FetchError> Names(list<(int, atom)> rows)
Names([])               -> []
Names([(_, s), ..rest]) -> Prepend(s, Names(rest))

public result<list<int>, FetchError> Ids(list<(int, atom)> rows)
Ids([])                -> []
Ids([(id, _), ..rest]) -> Prepend(id, Ids(rest))

private result<list<T>, E> Prepend<T, E>(T row, result<list<T>, E> rest)
Prepend(row, (:error, e)) -> (:error, e)
Prepend(row, rows)        -> [row, ..rows]
```

**shipped** — F45. `Names` calls `Prepend` at `atom` and `Ids` at `int`, and each caller's body
checks against the return type **instantiated** — `list<int> | (:error, FetchError)` for `Ids` —
which is what lets `Ids` be declared as it is. `examples/Shop/Rows/` is the same program with a
record as the first element type. **Instantiation is matching, not solving**: each argument is
matched against its parameter's shape — a bare variable takes the whole argument, `list<T>` takes
the element, a tuple component takes the component, and inside a union a member takes what the
other members could not — a variable met twice takes the union of its occurrences, and the
argument is then contained in the parameter exactly as any argument is. `T Pick<T>(T a, T b)`
handed an `int` and an atom returns `int | :a`; `option<T> First<T>(option<T> o)` handed exactly
`:nothing` returns exactly `:nothing`, because the solution is the **least** one, and least is
what keeps the return type worth having.

The declaration is checked once, with its variables **opaque**, and holds for every
instantiation: `Prepend` short of its `(:error, e)` clause is inexhaustive at the declaration,
and a body that returns `5` where `T` was promised is refused there. The emitted `-spec` erases
the variables to `any()`. `--api` prints a polymorphic signature as written, `T Pick<T>(T, T)`,
because its resolved form says nothing a caller can rely on.

Two rules a declaration is held to, each decided before the feature was built. A bare type
variable admits exactly one clause — bind it. A pattern there tests a shape the variable does
not have until a caller chooses one, and the signature `T Pick<T>(T, T)` would stop telling a
reviewer which argument comes back:

<!-- diagnoses: pattern_on_type_variable -->
```csharp
module Pick

public T Pick<T>(T a, T b)
Pick(1, _) -> 1
Pick(_, b) -> b
```

And every variable appears in at least one parameter, or no call could recover it — which is the
condition under which *matching, not solving* is a true sentence. `list<T> Empty<T>()` is
refused; write the type the function returns:

<!-- diagnoses: unrecoverable_type_variable -->
```csharp
module Empty

public list<T> Empty<T>()
Empty() -> []
```

A codegen obligation is the same rule from the other side: `ValidateAs<T>` inside a polymorphic
function asks for a traversal of a type nobody has chosen yet, and is refused (§15):

<!-- diagnoses: obligation_over_type_variable -->
```csharp
module Obl

public result<T, ValidationError> Check<T>(T x)
Check(x) -> ValidateAs<T>(x)
```

An arrow in a polymorphic signature is solved like any other position: `T` from the list, `U`
from the lambda's own result. `Map` is written in user code, and a lambda handed to it is typed
against the arrow with `T` already chosen:

```csharp
module Mapping

public list<U> Map<T, U>(list<T> xs, fn(T) -> U f)
Map([], _)       -> []
Map([h, ..t], f) -> [f(h), ..Map(t, f)]

public list<int> Doubled(list<int> xs)
Doubled(xs) -> Map(xs, (n) => n * 2)

public list<atom> Tagged(list<int> xs)
Tagged(xs) -> Map(xs, (n) => n switch { 0 => :zero, _ => :some })
```

**shipped** — F46. `Doubled` instantiates `U` at `int` and `Tagged` at `:zero | :some`, each
from what its lambda returns. <!-- ticket 75, F46 -->

**Every argument is checked against the parameter the call instantiates.** A variable takes a
lower bound from each position that hands it a value — `T` from the list — and an upper bound from
each position under an arrow's domain, where a function must accept it. Where the declared return
holds the variable as a value, or not at all, it is the join of what the arguments supply; where the
return holds it under a domain, as `Compose` returns `fn(A) -> C`, it is the meet of what they
accept. When a value an argument supplies is not one another argument's function takes, the call is
refused, naming both arguments:

<!-- diagnoses: instantiation_conflict -->
```csharp
module Incs

public list<U> Map<T, U>(list<T> xs, fn(T) -> U f)
Map([], _)       -> []
Map([h, ..t], f) -> [f(h), ..Map(t, f)]

public int Inc(int n)
Inc(n) -> n + 1

public list<int> Incs(list<string> xs)
Incs(xs) -> Map(xs, Inc/1)
```
<!-- ticket 76 Q2 and Q3, ENG-368 -->

- **Declared**, C#'s `T` convention. Builtins are lowercase, so an implicit lowercase convention
  would be ambiguous.
- **Unbounded.** No constraints, no `where T : ...`.
- **Opaque in clause heads** — a bare type variable admits exactly one clause, so bind it. Structure
  *around* it matches freely, which is why `Map`'s `[]` / `[h, ..t]` pair is exhaustive for every
  instantiation.
- **Variance is not a concept**, there being no nominality to annotate.

Instantiation is matching, not constraint solving — which is what keeps the cost sane, and why the
three bullets above are load-bearing rather than preferences.

**User code never writes a type argument.** Only four compiler-known names take an explicit one:
`ValidateAs<T>`, `ParseAtom<T>`, `ToJson<T>`, `FromJson<T>`. The fifth name in the closed set,
`ToExistingAtom`, is written bare, since its result is fixed, and its bracket is refused. So `<`
opens a bracket after one of those five names and is comparison everywhere else — a lexer rule on a closed set, with no
lookahead and no turbofish.
<!-- decided by ticket 28, measured against four grammar variants; same ticket cleared `..` for list rest -->

**decided**

---

### A function as a value — shipped

**A function is a value.** The arrow `fn(T) -> U` is a type of the language, a lambda
`(a, b) => e` is an expression in C#'s spelling, and a name in value position is that function.
Three forms, one type. From `examples/Shop/Pricing/Pricing.bs`:

```csharp
module Pricing

public fn(int) -> int Rule(atom tier)
Rule(:standard) -> (cents) => cents
Rule(:member)   -> (cents) => cents - 100
Rule(:staff)    -> Free
Rule(_)         -> (cents) => cents

public int Charge(fn(int) -> int rule, int cents)
Charge(rule, cents) -> rule(cents)

private int Free(int cents)
Free(_) -> 0

public int Owed(list<(atom, int)> pairs)
Owed(pairs) -> pairs |> List.Fold(0, (acc, (_, n)) => acc + n)

public list<int> Doubled(list<int> xs)
Doubled(xs) -> List.Map(xs, Double/1)

public list<int> Large(list<int> xs)
Large(xs) -> xs |> List.Filter(n => n > 100)

private int Double(int n)
Double(n) -> n * 2
```

```
$ bsc --src-root examples examples/Shop/Pricing/Pricing.bs Charged :member 250
150
$ bsc --src-root examples examples/Shop/Pricing/Pricing.bs Owed "[(:a, 3), (:b, 4)]"
7
```

**shipped** — F46. `Rule` returns an arrow three ways — a lambda, a lambda, a private function's
name — and `Charge` calls whichever arrived, `rule(cents)`: a lowercase name followed by `(` is a
call through a bound value. It compiles to `fun(Cents) -> Cents end`, `fun 'Free'/1` and
`Rule(Cents)`, and the emitted `-spec` reads `fun((integer()) -> integer())`. The BEAM does the
closure: a lambda captures every name in scope, `List.Map(xs, (n) => n + by)`.
<!-- ticket 75, resolved 2026-09-12; F46 -->

**The arrow is a seventh part of the type algebra**, a union of arrows. Containment is pairwise:
the domain is contravariant and the codomain covariant, so `fn(term) -> int` is a `fn(int) -> int`
and a function over `int` is not one over `term`. Subtraction is all-or-nothing: an arrow contained
in the declared type leaves `none`, and one that is not is the residual whole — the same
over-approximation the map domain takes, and the one place the residual is coarser than the set.
One arrow per arity: a function type is `fn(A | B) -> C`, never two arrows of one arity, which a
clause head could not tell apart (§7). Two of different arity it can, by `is_function/2`.

**The codomain runs as far as the type expression does.** `fn(atom) -> int | :nothing` is an arrow
returning `option<int>`; a union of arrows is spelled through a named arrow, `type Rule = fn(int)
-> int` then `Rule | :nothing`, because a parenthesised type is a 1-tuple and the type grammar
gains no grouping bracket.

**A lambda is one clause with one expression for a body.** The switch arm's reason holds verbatim:
arguments are comma-separated and a body has no terminator, so a lambda that needs a binding names
a private function. Its parameters are **patterns**, checked irrefutable against the arrow's
domain by the rule the destructuring bind follows (§5) — `(acc, (_, n))` takes the pair apart in
the head, and a pattern the domain can refute is refused with the residual it leaves:

<!-- diagnoses: lambda_param_refuted -->
```csharp
module Oks

public int Oks(list<result<int, string>> rs)
Oks(rs) -> rs |> List.Fold(0, (acc, (:ok, n)) => acc + n)
```

A lambda with two cases is `(x) => x switch { … }`. Its parameters bind under the no-shadowing
rule: a parameter may not reuse a name already in scope.

**Both spellings are expressions.** `n => e` and `(n) => e` mean the same wherever an arrow is
expected — a clause body, a switch arm, a list or tuple component, an argument. A switch arm's guard
is read at the tier below a lambda, as C# reads a `when` clause, so the `=>` after a guard always
closes the guard: `x when x > m => :above` compares `x` with `m`, and `x when (x == m) => :at` is a
parenthesised guard. A lambda inside a guard needs a bracket of its own, and is then refused.
<!-- ticket 76, resolved 2026-09-13, reversing F46's argument-only form; ENG-368 -->

```csharp
module Bare

public fn(int) -> int Rule(atom tier)
Rule(:member) -> n => n - 100
Rule(_)       -> n => n

public list<fn(int) -> int> Steps()
Steps() -> [n => n + 1, n => n * 2]

public atom Grade(int n, int m)
Grade(n, m) -> n switch { x when x > m => :above, x when (x == m) => :at, _ => :below }
```

**A lambda's type is the arrow its site expects.** A call argument, a clause return, a switch arm
under one, a tuple or list component and a record field all expect one; a binding expects nothing,
so `var f = (n) => n * 2` is refused, and the message names the two ways out — hand the lambda to
the site that expects it, or write a private function:

<!-- diagnoses: lambda_without_expectation -->
```csharp
module Later

public int Later(int n)
Later(n) -> var twice = (k) => k * 2
            twice(n)
```

**A name in value position reads its arity from the expected arrow**; `Double/1` is legal
everywhere and required where nothing fixes it. A bare name beside two arities and no expectation
is refused, naming both arities and the spelling that picks one:

<!-- diagnoses: name_arity_unfixed -->
```csharp
module Two

public int Double(int n)
Double(n) -> n * 2

public int Double(int n, int k)
Double(n, k) -> n * k

public int Later(int n)
Later(n) -> var f = Double
            f(n)
```

**A call through a bound name needs an arrow of that arity.** Anything else is refused where the
call is written:

<!-- diagnoses: not_callable -->
```csharp
module Bad

public int Charge(int rule, int cents)
Charge(rule, cents) -> rule(cents)
```

**The pipe does not move.** `xs |> Sum` stays a syntax error, because the pipe rewrites a *call*
and a name in value position is a value; `xs |> Sum()` is the spelling, and so is `n |> rule()`
through a bound name.

**What was fixed before the arrow existed, and holds.** `ValidateAs<T>` refuses a `T` containing an
arrow (§10): a fun's type is not recoverable at run time, so the traversal would have nothing to
check.

<!-- diagnoses: validate_over_arrow -->
```csharp
module Val

public result<fn(int) -> int, ValidationError> Check(term x)
Check(x) -> ValidateAs<fn(int) -> int>(x)
```

A foreign return may not promise an arrow either — `is_function/2` decides the arity and nothing
about the types, so one guard cannot honour the declaration (§11). And a clause head dispatches
on an arrow's arity alone, so two arrows of one arity in a bare union are refused as a union no
clause head can take apart (§7).
<!-- ticket 11, ticket 18 §2, ticket 70; F46 -->

**decided**

---

## 10. The boundary

**Every value from outside is a `term` until you match it.** There is no `dynamic`, no cast, and no
second weaker subtyping relation.

The **clause head is the decoder**, and the exhaustiveness residual is the case you failed to
handle:

```csharp not-yet
public Verdict Handle(term msg)

Handle((:ok, n)) when is_int(n) -> :fine
Handle(_)                       -> :unknown
```

Patterns over a `term` may only ask what one BEAM guard decides in **O(1)**. Deep validation is an
explicit call to a generated `ValidateAs<T>`, which returns `result<T, ValidationError>` — because
a dispatch construct must not do unbounded work whose size a foreign sender chooses.

<!-- check:
record Reading { Sensor: string, Value: int }
-->
```csharp
public result<list<Reading>, ValidationError> Decode(term t)

Decode(t) -> ValidateAs<list<Reading>>(t)
```

**shipped** — `examples/Intake` runs it. Handed a list holding one reading whose `Value` is
`:warm`, `Decode` returns `(:error, {Kind = :'ValidationError', Expected = "int", Path = ["[0]",
".Value"], Reason = :mismatch})`; handed a well-formed one it returns the list unchanged.

`ValidateAs<T>` is a **codegen obligation, not a call**. The compiler reads the type argument,
generates a traversal for that one concrete type, and lowers the call site to a local call of it —
so `<T>` never becomes a runtime value and no type variable survives into the algebra. `T` must be
**ground**: a codegen obligation cannot be generated for a type nobody has chosen yet, which is why
`ValidateAs<TSource>` inside a polymorphic function is an error rather than a generic call.

**`T`'s members must be ones a clause head can tell apart.** The validator works out which member of
`T` a term belongs to and returns a `T`, so where no head can separate two members the answer is
lost. `ValidateAs<list<map<string, int>> | list<map<string, binary>>>` is an error even though that
type is legal to declare: a list pattern reaches both members and nothing at the element separates
them. Both repairs tag the members. Where you control the sender, tag them on the wire,
`(:nums, list<map<string, int>>) | (:text, list<map<string, binary>>)`, and validate against that.
Where you do not, validate against each member in turn and write the tag in the arm that succeeds:
`ValidateAs<list<map<string, int>>>(t) switch { (:error, _) => AsText(t), rows => (:nums, rows) }`,
with `AsText` doing the same for the second member. That form walks a term once for each member
tried, puts a term both members hold (`[]` here) in the first, and blames a term neither holds
against the last. `list<int> | list<atom>` is accepted, because a guard on the first element tells
the two apart.

**`ValidationError` is a path into the term, the type expected there, and a reason** — the
compiler-known record `{ Path: list<string>, Expected: string, Reason: :not_json | :missing |
:unknown_key | :duplicate_key | :mismatch }`, tagged `:'ValidationError'` with no module, so a
handler takes it apart as any record: `Rejected(ValidationError { Path: p })`, or `e.Path`. A path segment
is spelled the way you would reach that place: `".Value"` for a field, `"[0]"` for a list element,
`"(2)"` for a tuple component, `"[\"views\"]"` or `"[:views]"` or `"[7]"` for a map entry, by its
key. An empty path means the term itself was wrong. A map entry whose key has no literal — a
tuple, a binary that is not text — is not named: the blame stops at the map.

**`Reason` is a closed union, so a function with a clause for each member is total.** `:mismatch`
is a value of the wrong type, and the reason wherever the other four do not apply. `:missing` is a
key the type requires and the map lacks: the path ends at that key and `Expected` is the key's
type, so `{}` against `{ "a": int }` is `Path = ["[\"a\"]"]`, `Expected = "int"`. An `option<T>`
key is never missing. `:unknown_key` is a key an exact type does not name: the path ends at that
key and `Expected` is the keys the type does name, so `{ "a" = 1, "b" = 2 }` against the same type
is `Path = ["[\"b\"]"]`, `Expected = "\"a\""`. An absent key is reported before an unknown one,
and among several of either the first in key order; an unknown key is reported before a named
key's wrong value, and one the path cannot spell is not named, the blame stopping at the map as
`:mismatch`. A record's `Kind` is asked about first: a map without it is `:missing` at `.Kind`,
and one carrying another record's is `:mismatch` there. All of this is reported where the type at
that position has one map member, a field set or a record; a union of several, a `map<K, V>`
among them, is reported whole, at the union, as `:mismatch`, unless a key tells its members
apart, below. `:not_json` and
`:duplicate_key` are `FromJson`'s, below. A hand-built `ValidationError` names all three fields.
**shipped** — F70.
<!-- decided by ticket 78 Q16, Q12 and Q21, and ticket 79 as reopened; built by F70 -->

**A union told apart by a string-literal key is validated by that key first.** Where every map
member of a union has one key holding nothing but string literals, and no literal is in two of
them, that key is the union's tag: `"type"` in `{ "type": "choice", "choice": string, .. } |
{ "type": "score", "score": int, .. }`. A map whose tag names a member is validated against that
member alone, so `{ "type" = "score", "score" = "x" }` is `Path = ["[\"score\"]"]`,
`Expected = "int"`, and everything above about one map member applies inside it. A tag no member
names is `:mismatch` at the tag, `Path = ["[\"type\"]"]`, and `Expected` is the tags,
`"\"choice\" | \"score\""`. A map with no tag is `:missing` there, with the same `Expected`. The
tag is found from the types and written nowhere else; with two keys that would serve, the first
in key order is read. A member that is not a map, `:null` beside the two above, is accepted as
it was. Records are not told apart this way: `Kind` is their tag. **shipped** — F72.
<!-- decided by ticket 78 Q19 and Q22; built by F72 -->

The bracket is admitted after **exactly five** compiler-known names — `ValidateAs<T>`,
`ParseAtom<T>`, `ToJson<T>`, `FromJson<T>` and `ToExistingAtom` — and after nothing else, which is
what keeps `<` a comparison everywhere in the language. All five are built. `ToExistingAtom` takes no type
argument, so what is written in its bracket is refused; the name stays in the closed set so that
`<` after it is never read as a comparison.
<!-- decided by tickets 11 §2, 15 §2, 27 §8 and 28, with `ToJson` by 16 §4 and `FromJson` by 78 Q10; built as F18, F39, F50, F54 and F69 -->

### `ParseAtom<T>` — a string to a member of a named set

The second obligation reads a **finite atom union** and generates a match from each member's
printed name to that member. A string naming no member is `:nothing`, so the result is
`T | :nothing`:

```csharp
type Outcome = :ok | :error
type Parsed = :ok | :error | :nothing

public Parsed Parse(string s)

Parse(s) -> ParseAtom<Outcome>(s)
```

**shipped** — `Parse("ok")` is `:ok`, `Parse("nope")` is `:nothing`.

**It never touches the atom table**, which is the whole reason it exists rather than a
general string-to-atom function. The generated match returns compile-time-known literals:

```erlang
case S of
    <<"ok">>    -> ok;
    <<"error">> -> error;
    _           -> nothing
end
```

So a runtime-built string cannot grow the atom table through this path, and — the second
effect, and the one the ticket did not anticipate — `T`'s members are forced into value
position, which interns them by construction. A union whose members appear only in a type is
not otherwise guaranteed to be in the emitted module's atom chunk at all.

**A cofinite `T` is an error at the call**, and so is any `T` that is not exclusively atoms.
There is no finite member list to enumerate, so there is nothing to generate — the refusal is
about generation rather than about taste. `ParseAtom<atom>(s)` and `ParseAtom<:a | int>(s)` are
both refused; the second is the one worth stating, since its atom part *is* finite and only the
whole type tells you the parse could never produce the `int` half.

<!-- decided by ticket 10 §4; built as F39 -->

### `ToExistingAtom` — a string to an atom the VM already has

The fourth obligation is the interop escape: a name you could not write in advance — a peer
node's reply, a handler a request names — resolved against the atom table. It is written bare,
because its result is fixed and there is no `T` to choose:

```csharp
public result<atom, string> Resolve(string name)

Resolve(name) -> ToExistingAtom(name)

public atom Handler(string name)

Handler(name) -> Resolve(name) switch {
    (:error, _) => :unknown,
    handler     => handler
}
```

**shipped** — `Resolve("ok")` is `:ok`; `Resolve("zzz_never_seen")` is `(:error, "zzz_never_seen")`,
and the table is one atom no larger for having been asked.

**It cannot make `ParseAtom<T>`'s promise**, and the signature says so. It does not know the
permitted set, so it has to ask the table, and an atom the table does not have is a failure that
must carry *which* name: `atom | :nothing` would collapse to `atom` — the singleton is absorbed
into the cofinite top — and there would be no failure member to match. So the result is
`result<atom, string>`, the reason being the name that resolved to nothing, and a signature
promising bare `atom` is refused with the wider one offered back.

**The argument is a `string`.** The failure's reason is the name as a `string`, and a `binary`
that is not valid UTF-8 is not one; the platform agrees, since the lookup on such a binary fails
the same way a missing name does. A `term` from a boundary is matched into a string first, and a
wire binary becomes one through `ValidateAs<string>`.

**Its bracket is refused.** The name is in the closed set, so `<` after it opens a bracket rather
than reading as a comparison — and the bracket then has nothing legal to hold:

<!-- diagnoses: obligation_arity -->
```csharp
public result<atom, string> Resolve(string name)

Resolve(name) -> ToExistingAtom<atom>(name)
```

**A member the type names is a name the VM has.** An atom appearing only in a type — a union
member no clause head or expression of the module spells — would be absent from the loaded
module, since the language's types are erased, and `ToExistingAtom` would answer `(:error, name)`
for a member the declared type says is legal. So every emitted module carries one function the
author did not write, `'bs@type_atoms'/0`, returning the atoms its type positions name as a
literal; loading the module interns them, and a VM that never compiled the module still resolves
them. It is the compiler's, not the author's: `bs@` is not spellable in this language, the REPL's
banner and the runner do not offer it, and it is called only by someone reading the module from
Erlang, where it says which atoms the module's types name.
<!-- decided by tickets 10 §4, 15 §1 and 67; built as F54. The chunk obligation is 10 §6.2, decided as ticket 87, built as F55 -->

### `ToJson<T>` — a value on the wire

The third obligation puts a value of `T` on the wire as JSON and returns the text as a `string`:

```csharp
module Orders

record Order  { Id: int, Total: int }
record Parcel { Id: int, Note: option<int> }

public string OrderBody(Order o)
OrderBody(o) -> ToJson<Order>(o)

public string ParcelBody(Parcel p)
ParcelBody(p) -> ToJson<Parcel>(p)
```

**shipped** — `OrderBody` on `{ Kind = :'Orders.Order', Id = 1, Total = 5 }` returns an object
carrying `"Kind":"Orders.Order"`, `"Id":1` and `"Total":5`; `ParcelBody` with no note carries
`"Note":"nothing"` beside its own two. The keys are those, and the order they come out in is the
platform's, not this document's — see below.

**The wire form is the platform's**: OTP's `json:encode` of the value as it is erased, and nothing
the language adds. So each row below is a fact about the platform:

| B# | on the wire |
|---|---|
| `int` | a number |
| `string` | a string |
| an atom | a string of its name — `:ok` is `"ok"` — except `:null`, `:true` and `:false`, which are JSON's `null`, `true` and `false` |
| a record | an object: `Kind` carrying the tag, and each field under its declared name |
| `option<T>` at `:nothing` | `"nothing"`, with the key present |
| `list<T>` | an array |
| `map<K, V>` | an object, each key written as a string: `#{1 => 2}` is `{"1":2}` |

The order of an object's keys is not part of the form. The platform writes them in the order the
VM first met their names, so two programs can put the same record out in two orders; a consumer
reads JSON by key.

**A member with no wire form is refused at compile time, and named.** A tuple at any depth, a
function, `binary` and `term` have none. `binary` is refused whole, because the platform refuses a
binary *value* that is not UTF-8 and no type narrower than `binary` says which ones those are;
`string` is UTF-8 by refinement and goes on the wire as itself. The one an author meets first is
`result`, whose failure member is a tuple:

<!-- diagnoses: unencodable_member -->
```csharp
module Outcomes

record Order { Id: int, Total: int }

public string Outcome(result<Order, ValidationError> r)
Outcome(r) -> ToJson<result<Order, ValidationError>>(r)
```

— *`(:error, ValidationError)` is a tuple, and JSON has no encoding for one. Take the result apart
in a switch and encode what each arm holds; `ValidationError` itself is a record and encodes.*

The walk is over the type as it resolves, so a tuple behind an alias is found as surely as one
written out, and the message names the path to it — `in [_].Slot` for the `Slot` field of a list's
element.

**A value that is not a `T` is not published.** The encoder is generated code, so it guards what
it is handed: the value is checked against `T` first, exactly as `ValidateAs<T>` would check it,
and one that fails crashes instead of going out. That is what keeps an undeclared field off the
wire, since a public `Order` parameter is guarded on its tag alone and an extra key would
otherwise reach the body.
<!-- decided by ticket 77, with 16 §4, 18 §1(c) and 26 §4; built as F50 -->

### A key the wire writes

**A field-set key may be a string literal**, so a type can say what someone else's JSON calls its
fields. `{ "input_tokens": int }` is a map whose key is the binary `<<"input_tokens">>`, which is
what `json:decode` produces, so the decoded term validates as it stands and nothing is converted.
A string key and a name key are different keys: `{ "Status": int }` is not `{ Status: int }`. The
same key reads in a pattern and builds in the brace expression, and `ToJson` writes it unchanged. A
record's fields stay names; a string key belongs to a field set. **shipped** — F58.
<!-- decided by ticket 78 Q2 and Q7; built by F58 -->

```csharp
module Usage

type UsageWire = { "input_tokens": int, "output_tokens": int }

record Usage { InputTokens: int, OutputTokens: int }

public result<UsageWire, ValidationError> Read(term doc)
Read(doc) -> ValidateAs<UsageWire>(doc)

public Usage Tokens(UsageWire u)
Tokens({ "input_tokens": i, "output_tokens": o }) -> Usage { InputTokens = i, OutputTokens = o }

public UsageWire Echo(int i, int o)
Echo(i, o) -> { "input_tokens" = i, "output_tokens" = o }
```

A string-keyed field set is a dictionary wherever its keys and values fit, as a name-keyed one is:
`{ "a" = 1 }` goes where `map<string, int>` or `map<term, term>` is expected, and not where
`map<atom, int>` is, since a string key is not an atom.

```csharp
module Counts

public map<string, int> Counts(int n)
Counts(n) -> { "a" = n, "b" = 2 }
```

**A trailing `..` makes a field set open**: it names the keys it needs and admits any others.
Someone else's JSON grows keys you do not read, and an exact type would refuse the reply for them.
`ValidateAs` checks the named keys and returns the value unchanged, extra keys included; an exact
field set is a subtype of the open one with the same keys. Without `..` a field set stays exact.
`ToJson` refuses an open type, since it would publish keys no type declares, and a record is always
exact. **shipped** — F59.
<!-- decided by ticket 78 Q3; built by F59 -->

```csharp
module Reply

type UsageWire = { "input_tokens": int, "output_tokens": int, .. }
type ReplyWire = { "model": string, "usage": UsageWire, .. }

public result<ReplyWire, ValidationError> Read(term doc)
Read(doc) -> ValidateAs<ReplyWire>(doc)

public int Tokens(ReplyWire r)
Tokens({ "usage": { "input_tokens": i, "output_tokens": o } }) -> i + o
```

### A string literal is a type

**A string literal is a type: the one string it spells**, as an atom literal is the one atom. Open
wire types can carry each other's keys, so the presence of a key no longer says which member
arrived; the value at a key does. A member tagged `{ "type": "ping", .. }` is one a clause head can
name, and a union of such members is covered without `_`. `ValidateAs` compares the value with the
literal, `ToJson` writes it unchanged, and a literal expression has its own string as its type, so
the brace builds a tagged member. A field set closes on its literal tag as a record does on its
name, so a `_` over tagged members left unnamed is refused, naming them. Plain `string` stays open:
literals over it still need a catch-all. **shipped** — F68.
<!-- decided by ticket 78 Q5 and ticket 117; built by F68 -->

```csharp
module Stream

type Start = { "type": "content_block_start", "index": int, .. }
type Stop  = { "type": "message_stop", .. }
type Ping  = { "type": "ping", .. }

type Event = Start | Stop | Ping

public atom Kind(Event e)
Kind({ "type": "content_block_start" }) -> :start
Kind({ "type": "message_stop" })        -> :stop
Kind({ "type": "ping" })                -> :ping

public result<Event, ValidationError> Read(term doc)
Read(doc) -> ValidateAs<Event>(doc)

public Ping Beat()
Beat() -> { "type" = "ping" }
```

A literal is a type on its own as well, and a union of them closes the same way:

```csharp
module Levels2

type Level = "low" | "high"

public int Rank(Level l)
Rank("low")  -> 1
Rank("high") -> 2
```

Leave a member out and the residual names it by its tag:

<!-- diagnoses: inexhaustive -->
```csharp
module Stream2

type Stop  = { "type": "message_stop", .. }
type Ping  = { "type": "ping", .. }

public atom Kind(Stop | Ping e)
Kind({ "type": "message_stop" }) -> :stop
```

And a `_` in its place is refused, because what it would take is a member you declared:

<!-- diagnoses: catch_all_over_closed -->
```csharp
module Stream3

type Stop  = { "type": "message_stop", .. }
type Ping  = { "type": "ping", .. }

public atom Kind(Stop | Ping e)
Kind({ "type": "message_stop" }) -> :stop
Kind(_)                          -> :other
```

**An absent key at an `option<T>` field is `:nothing`.** It is the one conversion `ValidateAs`
makes: a record has no absent fields, so the boundary fills them. It applies to records and field
sets alike, at every depth: a record field, a tuple component, a list element, a map value. JSON
`null` is not absent. It stays `:null` and is refused at an `option<string>` field, so a field that
takes both is `option<string | :null>`. An `atom` or `term` field is not an `option`, since
`:nothing` is in it only by absorption, and an absent one is still refused. `ToJson` converts
nothing: handed a value with an option key missing, it crashes as before, blamed at the missing
key. **shipped** — F61.
<!-- decided by ticket 26 §4 and ticket 78 Q8; built by F61 -->

```csharp
module Replies

type ReplyWire = { "id": option<string>, "model": string, "refusal": string | :null, .. }

public result<ReplyWire, ValidationError> Read(term doc)
Read(doc) -> ValidateAs<ReplyWire>(doc)
```

A reply with no `id` comes back with `"id" => :nothing`, one with an `id` keeps its string, and a
`null` refusal stays `:null`.

### `FromJson<T>` — JSON text to a wire value

**`FromJson<T>(text)` is the platform's decoder, then `ValidateAs<T>`.** It takes a `binary`,
so a `string` or an HTTP body as it arrived, and
returns `result<T, ValidationError>`. Text that is not JSON is the failure too, with `Path = []`,
`Expected = "JSON"` and `Reason = :not_json`, so one arm answers a bad parse and a wrong shape,
and a clause on `Reason` tells them apart. Bytes that are not UTF-8 are text that is not JSON. It converts what
`ValidateAs` converts, an absent key at an `option<T>` field to `:nothing`, and one thing more,
below; `null` stays `:null`. **shipped** — F69.
<!-- decided by ticket 78 Q10, the `binary` argument by Q13 and Q23; built by F69 and F74 -->

**A `float` position reads a JSON integer.** JSON has one number type and JavaScript writes `1.0`
as `1`, so the same sender writes `0.5` and `1` at one key. Under `FromJson`, an integer where the
type holds floats is the float equal to it: `{"price":1}` read as `{ "price": float }` is
`{ "price" = 1.0 }`, at any depth. An integer the type holds as an integer stays one, so
`int | float` given `1` is `1`, and so is `{ "v": int } | { "v": float }` given `{"v":1}`. An integer no float equals, `9007199254740993` being the first, is
refused expecting the position's type, and an `int` position still refuses `1.0`. This is the one
conversion `FromJson` makes that `ValidateAs` does not: in a term a program built, `1` is an `int`
because the program said so, and `ValidateAs<float>` refuses it. **shipped** — F73.
<!-- decided by ticket 78 Q18; built by F73 -->

```csharp
module Quotes

type Quote = { "price": float }

public result<Quote, ValidationError> Parse(string body)
Parse(body) -> FromJson<Quote>(body)
```

**JSON with a repeated key is refused, always.** `{"a":1,"a":"x"}` is `Path = []`,
`Expected = "\"a\" once"` and `Reason = :duplicate_key`, whichever value is the wrong one, and
when the two are equal. Parsers that accept a repeat disagree about which value they keep, so a
body one service read one way would be read another way here; there is no form of the call that
accepts one. The path is `[]` however deep the object sits, because the decoder knows the key and
not where its object is, and the repeat is found before `T` is consulted, so it is reported for a
key an open type does not name too. Text after the value is `:not_json`; whitespace after it is
nothing. **shipped** — F71.
<!-- decided by ticket 78 Q15 and Q20; built by F71 -->

```csharp
module Replies2

type ReplyWire = { "id": option<string>, "model": string, "refusal": string | :null, .. }

public result<ReplyWire, ValidationError> Parse(string body)
Parse(body) -> FromJson<ReplyWire>(body)
```

`T` is a type JSON can decode to. A tuple, an arrow, `binary` and `term` are refused, as `ToJson`
refuses them. An open type is read, though `ToJson` will not write one. **A type holding a record
is refused**: reading a record back from JSON is deferred, so the wire's shape is declared as a
field set and a clause head builds the record from it.

<!-- diagnoses: undecodable_member -->
```csharp
module Replies3

record Usage { InputTokens: int, OutputTokens: int }

public result<Usage, ValidationError> Parse(string body)
Parse(body) -> FromJson<Usage>(body)
```

**Validating against `term` is an error.** `result<term, ValidationError>` normalises straight back
to `term`, so the failure channel does not survive and no caller could write the failure clause.
The rule is general — an instantiation whose union with its own failure member is the type it
started from is refused — and `term` is the only one that trips it.
<!-- the general rule is ticket 15 §1's, met at an instantiation rather than at a declaration -->


**A declared type at an entry is checked.** Where generated code consumes a value, a guard is
emitted, always, with no opt-out. The guarantee is:

> **A foreign term that breaks your types will crash — not always where it entered, but never
> silently.**

This is a deliberate divergence from *both* audiences: C#'s `extern` and Gleam's `@external` are
both unchecked, and both will hand you a `float` from a function declared to return an `Int`.

**decided**

---

## 11. Calling Erlang and Elixir

**A module is an atom, because on the BEAM a module *is* an atom.** So the call site is Elixir's,
and nothing is renamed:

```csharp
using :lists {
    int sum(list<int> xs)
}

using :ets {
    list<term> lookup(atom tab, term key)
}

using :erlang {
    int system_time(atom unit)
}

public int Total(list<int> xs)

Total(xs) -> :lists.sum(xs)
```

**shipped** — `bsc examples/Interop/interop.bs Total "[1, 2, 3, 4]"` prints `10`.
<!-- until F40 this block declared `list<int> reverse(list<int> xs)`, which the rule three bullets
     down refuses, and which `List.Reverse` does natively anyway (ENG-351 grill, Q6) -->

The declaration **attaches types to the name Erlang already has**. It does not introduce a B# name,
which is why the language needs no snake_case ⇄ PascalCase mapping anywhere — and why the parts of
OTP no mapping could reach (`'PKCS-1'`, `'OTP-PKIX'`) cost nothing.

Three dot-forms coexist, told apart by the **token class** of the left side rather than by any
casing convention:

| Form | Left side | Means |
|---|---|---|
| `o.Status` | a variable | field projection |
| `List.Map(x)` | a reserved qualifier, or a B# module | qualified call |
| `:ets.lookup(x)` | an atom | foreign call |
<!-- ticket 67: `Map`, `List` and `Term` are reserved qualifiers whose operations are compiler-known and
     inlined; a user's own module reads the same way and is called. This row said "a B# module" alone
     until 2026-09-03, while §5 above said compiler-known — the ticket was that contradiction. -->

- **Exactly one arity per declaration.** Foreign arity families are not defaults — `inet_udp:send/2`
  and `/4` exist with no `/3`.
- **Elixir is the same construct**, `using :"Elixir.Enum"`. Its *macros* are unreachable: they are
  exported as `MACRO-`-prefixed functions and are not callable from another language, so
  `use GenServer` cannot cross. **decided** — quoted atoms are not lexed yet.
- A foreign declaration may promise only what one BEAM guard decides in O(1). `list<Order>` is an
  error at the declaration; it crosses as `list<term>` plus `ValidateAs<T>`. **shipped** — F40,
  below.

### A foreign return may promise only what one guard decides

A **parameter** may be as narrow as you like: the value handed out is already established by the
signature that produced it. A **return** arrives from code this compiler never checked, and the
declared type is a claim about it. The claim may be anything one BEAM guard decides in O(1) — an
`int`, an `atom`, a `binary`, a tuple of those, a union of those, `list<term>`, `map<term, term>`,
an inline map type `{ Method: binary, Path: binary }` (one `map_get` test per field) — and nothing
a walk would be needed for: a `list<T>` or `map<K, V>` narrower than `term`, a `string`, a
recursive type, or a named record, whose `Kind` is a key this compiler mints and Erlang never
writes. The rule's own example, a table of orders:
<!-- ticket 18 §2's, verbatim but for the syntax it was written in -->

<!-- diagnoses: foreign_ret_beyond_one_guard -->
```csharp
module Orders

record Order { Id: int, Total: int }

using :ets {
    list<Order> lookup(atom tab, term key)
}

public list<Order> Find(int id)

Find(id) -> :ets.lookup(:orders, id)
```

— *`:ets.lookup` returns `list<Order>`, which one guard cannot decide; every element of this list
would need inspecting. Declare it `list<term>`, then `ValidateAs<list<Order>>` where it is used.*
The crossing is one visible line, and its type forces the failure arm:

```csharp
module Orders

record Order { Id: int, Total: int }

using :ets {
    list<term> lookup(atom tab, term key)
}

public result<list<Order>, ValidationError> Find(int id)

Find(id) -> ValidateAs<list<Order>>(:ets.lookup(:orders, id))
```

The validator wants the `Kind` a B# record carries, so this is the route for a table B# filled
itself. A row a foreign producer wrote is declared by its fields — `{ Id: int, Total: int }` is
admissible as a return, and its guard is `is_map` plus one value test per field — and that is also
what the refusal of a named record recommends. **shipped** — F40, ENG-354. One diagnostic covers
the rule; the edit line varies by what was found. What the guard itself checks at run time is §10's,
and it is emitted — **shipped**, F42, below.

### Declaring the failure channel is what emits the wrapper

A foreign call throws in **your** process — `binary_to_integer` on anything that is not a number is
the canonical case — and that is the one failure `monitor` plus `receive` cannot reach, because
there is no second process to observe it across. Declare the return type as
`result<T, foreign_error>` and the compiler wraps the call; declare anything else and it does not.
That second half is what makes a value-returned error declarable (§7).
<!-- the second half is ticket 56 / F23; before it, anything else was refused -->

```csharp
using :erlang {
    result<int, foreign_error> binary_to_integer(binary b)
    int byte_size(binary b)
}

public result<int, foreign_error> Parse(binary b)

Parse(b) -> :erlang.binary_to_integer(b)

public int Size(binary b)

Size(b) -> :erlang.byte_size(b)
```

**shipped** — `bsc examples/Foreign Parse '<<"abc">>'` prints `(:error, (:error, :badarg))`, and
`bsc examples/Foreign Size ':nope'` dies with `error:badarg`.

**The asymmetry is the decision, not an omission.** `Parse` declared a channel, so its failure is a
value. `Size` declared none, so the throw propagates and the caller dies for its supervisor to
restart. Which one you chose is readable in the type, and there is no third option: **there is no
`try` in the surface**, and the wrapper is the only one this language has.

All three exception classes are caught — `error`, `throw` and a locally raised `exit`. An exit
*signal* from another process is a different mechanism sharing a keyword and is not catchable at
all, so no supervision decision can be swallowed by a wrapper.

### The value coming back is checked against the type you declared

A foreign declaration may promise only what one guard decides, and the compiler emits that guard
at every call whose declaration names no failure channel. The type *is* the guard: `int` is
`is_integer`, `:up | :down` is one equality per member, `(:ok, int)` is the arity and one test per
component, and a fixed field set `{ Method: binary, Path: binary }` is `is_map` plus one value test
per field and **no** size test — extra keys pass, which is what a request map from another library
carries. A value the guard refuses crashes the way an unmatched `switch` does, with the BEAM's own
`case_clause` and the value in it:

```csharp
module Guard

using :erlang {
    int float(int x)
}

public int Widen(int x)

Widen(x) -> :erlang.float(x)
```

**shipped** — F42. `bsc Guard.bs Widen 3` prints `crashed: case_clause 3.0` and exits 1. Until
2026-09-11 it printed `3.0`: a float from a function declared `int`, the outcome §10's guarantee
exists to rule out, at every foreign declaration. A `term` return gets no guard at all, since nothing
it says can be false.

### Declaring a channel does not exempt the value from the check

The same guard runs where the declaration names a failure channel, and a refused value crashes
there too. `file:read_file/1` never raises — it returns `(:ok, binary)` or `(:error, atom)` — so
declaring it `result<binary, foreign_error>` is a wrong declaration like any other:

```csharp
module Reader

using :file {
    result<binary, foreign_error> read_file(binary path)
}

public result<binary, foreign_error> Slurp(binary path)

Slurp(path) -> :file.read_file(path)
```

**shipped** — F52. `bsc Reader.bs Slurp '<<"/etc/hosts">>'` prints
`crashed: case_clause (:ok, "...")` and exits 1. Until 2026-09-19 it printed the tuple and exited
0, because the wrapper caught a throw that never came and nothing inspected the value that did.

**The channel still carries what it was declared for.** The guard wraps the wrapper rather than
sitting inside it, so a real exception is caught, becomes `(:error, (Class, Reason))`, and passes
the guard — that tuple inhabits the declared type. `examples/Foreign`'s `Parse` is unchanged:
`bsc examples/Foreign Parse '<<"abc">>'` still prints `(:error, (:error, :badarg))`.

**The order is the decision.** A channel is declared for the *callee's* exceptions; a wrong-shaped
return is not one of them. Putting the refusal into the channel would make it indistinguishable
from a failure the callee actually raised — `Parse`'s own `Diagnose` would answer `:not_a_number`
for a value nothing threw. Both of this language's borrow sources keep a mechanism's own failure
out of the catch its callee's failures travel through: OTP's `erpc` separates them by the reason's
shape, and .NET by exception subtyping, where `catch (ExternalException)` takes a native `SEHException`
and not the marshaller's own `MarshalDirectiveException`.
<!-- the channelled guard is F52, ticket 74 / ENG-362, built as ENG-390 -->
<!-- the unchannelled guard is F42, ENG-357 -->

## 12. Being called from Erlang and Elixir

Section 11 is one direction. This is the other, and **the two are not symmetric: calling *into*
beam-sharp needs no declaration at all.** Erlang and Elixir are dynamic and a beam-sharp module is
an ordinary `.beam`, so there is nothing on their side to declare. The whole FFI burden sits on the
typed side.

What a caller does need is the contract below. Parts of it are load-bearing, and none of it is
guessable from the source.

### The module atom is the dotted path, with no prefix

`module Shop` emits the atom `'Shop'`; `module Shop.Reports` emits `'Shop.Reports'`. There is no
language-wide prefix. Elixir has `Elixir.` because it resolves bare capitalised aliases to atoms and
needs an encoding for that; beam-sharp has no such indirection, because the module declaration
already *is* the atom.

### Function names are exported PascalCase, exactly as written

This costs Erlang nothing and costs Elixir its call syntax:

```erlang
'Shop':'New'(1).                  %% fine — Erlang quotes atoms freely
```

```elixir
:Shop.New(1)               # SyntaxError: Elixir reads .Capitalized as an alias
apply(:Shop, :New, [1])    # the way in
```

No module naming scheme changes this — the blocker is the *function* name, and prefixing the module
does not reach it.

**The compiler's own exports wear `bs@`, and are not for calling.** Every emitted module also
exports `'bs@type_atoms'/0` (chapter 10, `ToExistingAtom`). The prefix is the compiler's: `@` is
not in this language's identifier grammar, so no author's function can be named that way and no
B# program can call one, and Erlang tooling that reads the export list sees the author's
PascalCase names beside it.

<!-- ticket 62 holds the open decision on the casing; ENG-252. The bs@ exports are ticket 87, ENG-398 -->

### What each type erases to

Read off the `-spec` the compiler emits for every function whose type is known:

| beam-sharp | Erlang |
|---|---|
| `int` | `integer()` |
| `binary`, `string` | `binary()` |
| `bool` | `false \| true` |
| `atom` | `atom()` |
| `list<T>` | `[T]` |
| `(A, B)` | `{A, B}` |
| `option<T>` | `T \| nothing` |
| `result<T, E>` | `T \| {error, E}` |
| a record | a map carrying `'Kind'` — see below |

**Two of those will surprise a BEAM caller, and both follow from the standard environment rather
than from codegen:**

- **`result<T, E>` success is the bare value.** There is no `{ok, _}` wrapper, because the type is
  `T | (:error, E)` — the tag is a consequence of carrying a reason, so only the failure arm has
  one. A caller writing `{ok, V}` will not match.
- **`option<T>` absence is the atom `nothing`.** Not `nil`, not `undefined`, and not `{error, _}`.

### The `Kind` contract

A record erases to a map carrying **exactly one key beyond its declared fields**:

- the key is the atom `'Kind'`;
- the value is the atom `'<module>.<TypeName>'` — the module's full dotted path, then the record's
  own name.

```csharp
record Point { X: int, Y: int }
```

Declared in `module Abi`, that is emitted as, and accepted as:

```erlang
#{'Kind' := 'Abi.Point', 'X' := integer(), 'Y' := integer()}
```

and in a module `Deep.Inner` a record `Thing` mints `'Deep.Inner.Thing'` — the path is the whole
path, not the last segment.

**A caller constructing a value to hand to beam-sharp must supply `Kind`, and must spell it
exactly.** It is matched, not ignored:

```elixir
apply(:Shop, :Which, [%{Kind: :"Shop.Order", Id: 9, Total: 5}])   # => :order
apply(:Shop, :Which, [%{Kind: :"MyApp.Order", Id: 9, Total: 5}])  # => FunctionClauseError
apply(:Shop, :Which, [%MyApp.Order{Id: 9, Total: 5}])             # => FunctionClauseError
```

The third line is the one worth dwelling on: an Elixir **struct** with the right fields is still
refused, because it carries `__struct__` and not `'Kind'`. The two tag conventions do not know about
each other, and neither is wrong — they simply do not meet.

**Note the asymmetry, because it is the reason this section exists.** Inside beam-sharp, `Kind` is
the one key a construction may **not** name (section 6) — minting it is what makes aggregate
identity the compiler's to guarantee rather than the author's to maintain. Outside beam-sharp, every
caller **must** name it. The tag is private and public at once, so it is part of the published
interface whether or not anyone intended that.

### Reading the contract for a module you did not write

Two spellings of the same answer:

```
bsc --api Abi          # in beam-sharp's types, tags included
```

```
{ Kind: :'Abi.Point', X: int, Y: int } MakePoint(int)
:nothing | int MaybeInt(:false | :true)
int | (:error, atom) Res(:false | :true)
```

and the emitted `-spec` in the `.beam`, which says the same thing in Erlang's types and is what
Dialyzer will read.

**shipped** — the emission is what the compiler has always done. Writing it down as an *interface*
is new, and what remains open is the function-name casing, not the tag.

---

## 13. Processes

The concurrency vocabulary is OTP's, and **nothing in it is parameterised by a message type**.

```csharp
module Counter

behaviour GenServer

type Request = :get | (:add, int)
type Reply   = (:reply, int, int)

public (:ok, int) Init(int seed)

Init(seed) -> (:ok, seed)

public Reply HandleCall(Request request, term from, int state)

HandleCall(:get, from, state)      -> (:reply, state, state)
HandleCall((:add, n), from, state) -> (:reply, state + n, state + n)

public (:noreply, int) HandleCast(term msg, int state)

HandleCast(msg, state) -> (:noreply, state)
```

**shipped** — `behaviour GenServer` emits `-behaviour(gen_server)`, and the two `HandleCall` clauses
are proved to cover `Request` with no catch-all.

**All three callbacks are here because all three are mandatory**, and declaring the behaviour
without them is now an **error at the `behaviour` line**. This block previously showed `HandleCall`
alone; the emitted module then declared a contract it could not satisfy, and `bin/spec-check.sh` was
red on `master` for a day because of it.

**A callback lowers to its OTP name** — `HandleCall` emits `handle_call`, which is what `gen_server`
actually calls. That is a **compiler-known table, not a rule**: a snake_case⇄PascalCase mapping was
measured unable to spell `'PKCS-1'` or a quarter of Elixir's function names, so the language has
none. The table is **contract-scoped and keyed by name *and* arity** — `HandleCall`
in a module declaring no behaviour, or declaring `Supervisor`, stays `'HandleCall'`.

**`uses`, not `using`.** `using GenServer` is the same three tokens as a single-segment import, and
only a symbol table could tell them apart — the type-directed resolution the language refuses
everywhere else. `uses` reads as a fact about the module and is one letter from Elixir's
`use GenServer`, which is this exact construct.

A behaviour **names a contract the compiler knows as a type**: you write a narrower signature and
the compiler checks containment. **partly shipped** — the compiler knows the callback set and
enforces **presence**, so a missing mandatory callback is an error naming what to write. The
**type** half is not the compiler's yet, and measurement says it is largely free: Dialyzer checks a
callback's spec against OTP's own `-callback` at the boundary, accepts the narrower signature this
paragraph promises, and still reports a wrong one as `Invalid type specification`.

**A monitored process's death is a `Down`, and a linked one's exit is an `Exit`.** Each is a named
view of the tuple OTP sends, `{'DOWN', Ref, Type, Object, Reason}` and `{'EXIT', Pid, Reason}`: a
clause names the parts it needs, in any order, so it cannot get the tuple's length wrong, and a bound
one reads a part with the dot. A program never builds one. **shipped** — F60.
<!-- decided by tickets 14 §6 and 88; built by F60 -->

| View | Parts |
|---|---|
| `Down` | `Ref: reference`, `Type: :process \| :port`, `Object: pid \| port \| (atom, atom)`, `Reason: term` |
| `Exit` | `Pid: pid`, `Reason: term` |

```csharp
module Pool

behaviour GenServer

record State { Workers: int, Crashes: int }

public (:ok, State) Init(int n)
Init(n) -> (:ok, State { Workers = n, Crashes = 0 })

public (:reply, int, State) HandleCall(term req, term from, State s)
HandleCall(req, from, s) -> (:reply, s.Crashes, s)

public (:noreply, State) HandleCast(term msg, State s)
HandleCast(msg, s) -> (:noreply, s)

public (:noreply, State) HandleInfo(term msg, State s)
HandleInfo(Down { Reason: :normal }, s) -> (:noreply, s with { Workers = s.Workers - 1 })
HandleInfo(Down { Reason: why }, s)     -> (:noreply, s with { Crashes = s.Crashes + 1 })
HandleInfo(msg, s)                      -> (:noreply, s)
```

A program cannot build one with `with` either, since an update builds a new value:

<!-- diagnoses: view_constructed -->
```csharp
public Down Retag(Down d)
Retag(d) -> d with { Reason = :normal }
```

There is no typed `Pid<T>` — a process identifier is a `pid`, and the message type belongs on the
client API function's signature, where you were going to write it anyway.

**No `async`, `await` or `Task`.** `async` colours functions, which is a second effect system.

`receive` is a **filter**, exempt from exhaustiveness — unmatched messages stay in the mailbox,
which is what `gen_server:call`'s own reply correlation runs on. **decided**

## 14. Refinements

```csharp
type Octet = int where value >= 0 and value <= 255
```

Where the predicate is a **single BEAM guard**, a refinement is reasoned about by the checker and
may appear in a clause head and at a foreign boundary. The predicate takes the same `and` / `or` as
guards and patterns — one conjunction everywhere. **shipped**

`value` names the value being refined. It is an ordinary name and not a keyword, so a parameter may
still be called `value`; the word means the subject only inside a `where`.

A refinement is a **subset of its base**, not a type beside it, so `Octet` is an `int` everywhere an
`int` is wanted and the emitted `-spec` says `0..255` rather than `integer()`. A predicate the
checker cannot read is an **error** rather than a silent widening — otherwise a refinement that
narrowed nothing would look exactly like one that worked.

**Refinements and interval patterns must land together.** Today a parameter
declared `int` has an **open** residual, so a dispatch over it gets its `_` for free. The moment a
refinement bounds the type, that residual **closes** — and a catch-all over a closed residual is an
error. So a refinement without a way to name a span turns working programs into rejected ones,
which is why the span pattern above is part of the same change rather than a later convenience.
<!-- decided by ticket 12 §2; the coupling is F2's -->

An **opaque** refinement — `binary where valid_utf8`, O(n) — may be declared, but is **barred from
clause heads and foreign declarations**. Inside, the caller is known and the obligation is
dischargeable; at the boundary the caller is unknown and it is unbounded cost with nothing to
discharge it against.

**shipped** — and the pairing held: interval *patterns* landed with interval *refinements*, in one
change, because either alone breaks wire parsing. A parameter declared `int` leaves every byte-wide
dispatch open; a refinement without a span pattern closes it with nothing to answer in.

---

## 15. What is deliberately absent

Most of this table is an inventory of C#'s functional surface, sorted into what ports and what is
**subsumed** by moving patterns into the parameter position. A construct is absent here because
something else already covers it, not because it was disliked.
<!-- decided by ticket 05 -->

| Absent | Because |
|---|---|
| `if` / `else` / ternary | `switch` is the only branching construct; every fall-through is a pattern |
| `;` | the grammar needs no terminator |
| macros | a large semantic surface that interacts hard with a type system; today the compiler generates code and users do not. **Absent, not refused** — see the map's amendment of 2026-08-15: out of *this map's* scope, and open should a use case arrive that nothing else serves (a DDD/resource surface of Ash's kind is the named candidate) |
| `async` / `await` | function colouring is a second effect system |
| `try` | a compiler-written wrapper and `monitor`/`receive` cover it, checked, and a test's `assert … raises` checks a raise |
| method-call syntax (`xs.Map(f)`) | needs type-directed resolution of an unqualified name |
| LINQ query syntax | same reason — its translation emits unqualified names |
| type classes | a record's own module implements a protocol instead (§6), dispatched by the tag the term carries |
| bounded type variables | both routes to discharging a bound are closed |
| nominal types | structural throughout; records tag the *term*, not the type |
| `dynamic` | outside values are `term`; the clause head is the decoder |
| spread (`{...o}`) | its defining capability is widening; `with` covers the rest |
| optional record fields | *k* optional fields denote 2^k shapes for a guard emitted everywhere |
| JS/WASM backends | doubles the codegen surface and forces semantic compromises |

### What the compiler says to each

Every row that has a spelling is shown below as a program, with the diagnostic it gets. Most are
refused where the parser stops, with no special wording: the construct is not in the grammar, and
the day one of these blocks compiles this section is out of date. Macros, type classes, nominal
types and a second backend have no single form to write, so they have no block.

`if` / `else`, and the ternary:

<!-- diagnoses: parse_error -->
```csharp
public atom Shipping(int total)
Shipping(total) -> if (total >= 50) :free else :standard
```

<!-- diagnoses: parse_error -->
```csharp
public atom Shipping(int total)
Shipping(total) -> total >= 50 ? :free : :standard
```

A `;` has a diagnostic of its own, because it is the one a C# hand types without thinking:

<!-- diagnoses: stray_semicolon -->
```csharp
public int Gross(int net, int vat)
Gross(net, vat) -> net + vat;
```

`async` and `await`, and `try`:

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Total: int }

public async Order Fetch(int id)
Fetch(id) -> Order{ Id = id, Total = 0 }
```

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Total: int }

public Order Load(int id)
Load(id) -> await Fetch(id)

private Order Fetch(int id)
Fetch(id) -> Order{ Id = id, Total = 0 }
```

<!-- diagnoses: parse_error -->
```csharp
public int Quantity(binary field)
Quantity(field) -> try { Decode(field) } catch { 0 }

private int Decode(binary field)
Decode(field) -> 1
```

Method-call syntax and LINQ query syntax, over the same list:

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Total: int }

public list<int> Totals(list<Order> orders)
Totals(orders) -> orders.Map(o => o.Total)
```

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Total: int }

public list<int> Totals(list<Order> orders)
Totals(orders) -> from o in orders select o.Total
```

A bound on a type variable:

<!-- diagnoses: parse_error -->
```csharp
public T Cheapest<T>(T a, T b) where T : Comparable
Cheapest(a, b) -> a
```

`dynamic` parses, as any lowercase type name does, and is refused as a type the language does not
have:

<!-- diagnoses: unknown_builtin -->
```csharp
public dynamic Echo(dynamic payload)
Echo(payload) -> payload
```

Spread, and an optional field. The optional field is refused by the parser like the rest, with a
message that says a record's field set is exact:

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Total: int }

public Order Refunded(Order o)
Refunded(o) -> Order{ ...o, Total = 0 }
```

<!-- diagnoses: parse_error -->
```csharp
record Order { Id: int, Note?: string }

public int Id(Order o)
Id(o) -> o.Id
```

---

## 16. How it compiles
<!-- no-gate: the compilation pipeline and its artefacts; there is no B# program here to compile -->

```
.bs → lex → parse → exhaustiveness check → Erlang abstract format → erlc +from_abstr → .beam
```

The **Erlang Abstract Format** is the target, and the reason is that the choice is a one-way door
rather than a rung on a ladder: `.abstr → Core` is free (`erlc +from_abstr +to_core`), while
`.core → abstract forms` is unrecoverable. A function *is* a clause list in the Abstract Format, so
multi-clause heads are expressed natively.

The compiler is written in **Erlang**, because `leex` and `yecc` ship with OTP and `merl`'s
quasi-quoting rides on a parse transform Elixir cannot use. Nothing requires this — the emission
contract is a sequence of abstract-format forms and `erlc +from_abstr` builds from serialised text
with no `.erl` on disk.

**A `-spec` is emitted for every function whose type is known**, widened to the nearest Erlang
spelling where a set-theoretic type has none:

```erlang
-spec 'Classify'({ok, integer()} | {error, atom()}) ->
          negative | positive | unknown | zero.
```

The **failure arm is always emitted**, so an unmatched value dies with `function_clause` naming the
offending argument rather than returning something wrong.

**shipped**

---

## 17. Using the compiler
<!-- no-gate: shell transcripts of bsc and ibs; cli_tests and repl_tests drive both -->

```
$ bsc fib.bs 5
[0, 1, 1, 2, 3]

$ ibs -S fib.bs
bs> Fib(10)
[0, 1, 1, 2, 3, 5, 8, 13, 21, 34]
bs> :reload
```

`bsc FILE.bs [FUNCTION] [ARG...]` compiles and runs. The function name is optional because under
one function per file the file names the function. Arguments and results are in B# notation, and
the parser accepts back exactly what the printer emits. **shipped**

---

## 18. What is actually built
<!-- no-gate: a status table; check-status-claims.sh scans this document for claims about the subjects it can probe, and reads no row as a row -->

| Area | State |
|---|---|
| multi-clause heads under a mandatory signature | **shipped** |
| exhaustiveness, with the residual as the missing clause | **shipped** |
| atoms, structural unions, tuples | **shipped** |
| integer intervals in the checker | **shipped** |
| `list<T>`, `[]` / `[h, ..t]`, tail calls | **shipped** |
| abstract-format emission with `-spec` and the failure arm | **shipped** |
| `bsc` run mode and the `ibs` REPL | **shipped** |
| `test "name" ->` and `assert` — `==`, a `bool`, and `raises` — run by any BEAM runner | **shipped** — F86 |
| records — declaration, construction, `with`, the dot, tag dispatch | **shipped** |
| the brace expression `{ Key = value }`, a field set with no `Kind` | **shipped** — F57, and with string keys F58 |
| `pid`, `reference`, `port`; `Down` and `Exit` as named views of the tuples OTP sends | **shipped** — F60 |
| a string key in a field-set type, pattern and brace, `{ "input_tokens": int }` | **shipped** — F58 |
| an open field set, `{ "model": string, .. }` | **shipped** — F59 |
| a string literal as a type, `{ "type": "ping", .. }` and `"low" \| "high"` | **shipped** — F68 |
| `FromJson<T>(text)`, JSON text decoded and validated into a wire type; a record refused | **shipped** — F69 |
| local bindings in a body, with rebinding and unbound names rejected | **shipped** |
| destructuring binds (`(a, b) = pair`), where they cannot fail | **shipped** |
| the boundary tag guard on an exported record parameter | **shipped** |
| the boundary guard on an exported **refined `int`** parameter — the kind test and the range bounds the clause has not already proved | **shipped** — F24, F37 |
| exact field sets at a construction site | **shipped** |
| call arguments, projections and clause returns checked in a body | **shipped** |
| refinements + interval patterns | **shipped** — F2 |
| `switch`, including a tuple subject and a guard on an arm | **shipped** |
| a guard and its exact opposite over the same two operands, credited for exhaustiveness on clause heads | **built** — F92, not closed. Not on switch arms, and not with the operands swapped |
| `string` and `binary` as values — the literal, the refinement, the boundary rule | **shipped** — F9 |
| binary patterns `<<...>>`, string literals in pattern position, hex literals | **shipped** — F13 |
| a `string` pattern's tail after string-literal segments is a `string` | **shipped** — F56 |
| the template string, `$"Order {o.Id} for {o.Customer}"` — `string`, `int`, `float` and atom holes | **shipped** — F66 |
| a spelling for a **sized binary type** | not coming — a width refines the value it binds, so no type form arises |
| the UTF-8 entry check (`binary` → `string`) | **shipped** — F18, as `ValidateAs<string>` |
| pipe and valve | **shipped** — F14 |
| list comprehensions, `[r for Receipt r in cs when …]` — generators, guards, a pattern that narrows and skips | **shipped** — F65 |
| parametric types — `result<T, E>`, `option<T>`, `type Pair<T>`, nesting | **shipped** |
| polymorphic function signatures — `Prepend<T, E>`, instantiated at the call by matching | **shipped** — F45 |
| the arrow `fn(T) -> U`, the lambda, a name in value position — `Map<T, U>`, `List.Map`, `List.Filter`, `List.Fold` | **shipped** — F46 |
<!-- ticket 75, ENG-365 -->
| modules, imports, `using` — both tiers, and arity overloading | **shipped** — F11 |
| a producer's `record` and `type` names in a dependent's type position — `Order o` after `using Orders`, and `Orders.Order o` | **shipped** — F44 |
| a module is a **directory**, `index.bs`, and the two path checks | **shipped** — F15 |
| `public` / `private` on every signature | **shipped** — F12 |
| `ValidateAs<T>` — the generated deep validator, and its pathed error | **shipped** — F18 |
| foreign calls (`using :lists {...}`) | **shipped**, with the boundary guard on every return that declares no channel — F42; a channelled return is not guarded yet, pending a decision |
| the foreign `try` wrapper and `foreign_error`, from the declared return type | **shipped** — F19 |
| the diagnostic as a term (`--diagnostics term`) | **shipped** — F16 |
| the diagnostic on the wire (`--diagnostics json`) | **shipped** — F47 |
| the query mode (`--api`) | **shipped** — F17 |
| reserved qualifiers — `List.Sum` / `Length` / `Reverse` / `Sort` / `Map` / `Filter` / `Fold` / `FoldRight` lowered to OTP's own function, and `Term.Compare` | **shipped** — F32, F62 |
| `List.Seq` / `Concat` / `Zip` / `Flatten` / `Insert` / `Contains` / `Delete` / `Duplicate`; `Map.FromList` / `ToList` / `Put` / `Remove` / `Update` / `Has` / `Keys` / `Values` / `Size` / `Merge` / `Take` / `Drop` | **built** — F75, not closed |
| `String.Split` and `String.Replace`, over OTP's `string` | **built** — F76, not closed. The rest of `String` (`Length`, `Trim`, `Join` and the others) is not started |
| `Int.FromString`, the form that crashes naming the text, over OTP's `binary_to_integer/1` | **built** — F77, not closed. `Int.?FromString`, which answers the number or `(:error, text)`, is **built** — F81. The other conversions (`String.FromInt`, `Float.FromString`, `Int.Round` and the rest) are not started |
| `Enum.SortBy` over a list, stable, Schwartzian transform over OTP's `lists:keysort/2`; an argument that may be a list or a map is refused | **built** — F78, not closed. What `Enum.SortBy` over a `map` would mean is not decided. The rest of `Enum`'s roster (`Filter`, `Count` and the others) is not started |
| `Enum.Map` over a list, over OTP's `lists:map/2`, and over a map, where its function takes the key and the value and the answer is a list; `Enum.Sum` over a list of `int` | **built** — F82, not closed. `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex` over a `map` have not been asked |
| `Enum.WithIndex` over a list: each item and then its place, counting from 0, emitted as a single-pass loop | **built** — F80, not closed. What it does over a `map`, and a second argument saying where the count starts, have not been asked |
| `set<T>`, the map OTP's `sets` builds, with `Set.FromList`, `Set.Has`, `Set.Size`, `Set.ToList` and `Set.Union` over `maps:from_keys/2`, `maps:is_key/2`, `erlang:map_size/1`, `maps:keys/1` and `maps:merge/2` | **built** — F83, F84, not closed. Intersection, difference, add/remove one element, a literal, and ranging over a set's elements have not been asked |
| `heap<E, P>`, the tuple OTP's `gb_sets` builds over `(priority, element)` pairs, with `Heap.FromList`, `Heap.Put`, `Heap.Pop` and `Heap.?Pop`, each a function written into the module that calls `gb_sets` | **built** — F90, not closed. A size, a peek, a walk and the largest have not been asked; a function generic over a heap's types answers `term` for them |
| `File.Read`, a file's bytes, over OTP's `file:read_file/1`; a file that cannot be read crashes naming OTP's reason and the path | **built** — F79, not closed. `File.?Read`, which would answer without crashing, and `File.Write` have not been asked |
| `Map.Get` and `Map.?Get` — the second form of a pair, called with a `?` after the qualifier's dot | **built** — F81, not closed. The `map<K, V>` type itself is **shipped** — F33 — and `ValidateAs` walks one — F43 |
| `List.First` and `List.Last`, each with its second form `List.?First` and `List.?Last` | **built** — F88, not closed. The plain form crashes on an empty list with OTP's own error; the second form answers `:nothing` |
| `Enum.At`, `Max`, `Min`, `MaxBy`, `MinBy` and `Find`, each with its second form | **built** — F89, not closed. Over lists only. The plain form crashes where there is nothing to answer; the second form answers `:nothing` |
| the other operations that can find nothing (`Map.Find`, `Map.Update` with three arguments) | not started — each is a pair as `Map.Get` is. `Map.Update`'s is decided; what `Map.Find` is beside `Map.?Get` is not |
| `behaviour GenServer` — the attribute, callback names, and mandatory-callback presence | **shipped** — F10 |
| behaviour contract checked as a **type** | not started — Dialyzer does it at the boundary today |

### Known inconsistencies

- ~~**Bare clause heads.** The exemplars elide the function name (`(body) -> ...`); the compiler
  requires it (`CreateOrder(body) -> ...`). One of the two is wrong and it has not been settled.~~
  **CLOSED — there was never a fork, and this bullet had it backwards.** A clause repeats its
  function name; the compiler, the decision and its own worked example always agreed. What was
  true was that the extracted exemplar files had been written in an older dialect that dropped
  the name, and the 2026-08-15 rewrite fixed them. Measured across the exemplars on 2026-08-26:
  **0 nameless clause heads, 76 named.** The exemplar write-up recorded this closed on
  2026-08-18 and this bullet went on asserting the opposite for eight days — a clean-room
  implementer following it would have built the wrong parser.
  <!-- corrected 2026-08-26 by ENG-245; the exemplar side was fixed 2026-08-18 and this side was missed -->

- ~~**Map literals.** `#{ error = "invalid" }` appears in an exemplar and is specified nowhere.~~
  **CLOSED 2026-09-24 by F57**: the brace expression `{ Error = "invalid" }` (§6), and 25a is respelled.
- **`float`** has no decided literal syntax, which matters because `1..5` only lexes as a range
  while the float rule demands digits either side of its dot.

---

## 19. Open questions
<!-- no-gate: questions not yet answered; nothing in this section is built -->

- The language's **name**. <!-- tracked by ENG-280 -->
- ~~**Module and namespace system**~~ — **built**. What remains open is only whether `using` gains
  an **alias** (`using Orders = Shop.Orders`). <!-- tracked by ENG-219 -->
- ~~**Stdlib shape**~~ — **decided and built**: the standard environment is the builtin type names,
  the declared aliases, the codegen obligations, and compiler-known operations inlined under the
  reserved qualifiers `Map`, `List`, `Term`, `Float`, `String`, `Int`, `Enum`, `File` and `Set`; nothing unqualified is a function, and `raise` is a
  keyword. *Corrected 2026-09-04: this said "Unbuilt, and the build is its own issue" until that
  build shipped.* `Map`'s own operations remain unbuilt, and ~~`raise` is still owed~~ — **`raise`
  shipped 2026-09-05 (F34)**; ~~what the error model still owes is a **writable `none`**~~ —
  **the writable bottom shipped 2026-09-08 (ENG-328)**, so `none` can now be declared as a return
  and §7 demonstrates it. *Corrected 2026-09-05: this also said `map<K, V>` remains unbuilt, which
  had shipped the day before it was written.*
  <!-- tracked by ENG-281 --> <!-- built by F32, F33, F34 and F38; ENG-324 remains -->
- **`cond`**, or whatever serves a long ladder of unrelated conditions. <!-- tracked by ENG-282 -->
- **Laziness** and `stream<T>` — deferred, not refused. <!-- tracked by ENG-283 -->
- **Bootstrapping** — ~~how much of B# is written in B#. The front end likely stays Erlang, as
  Elixir's did; the OTP layer is the valuable target.~~ **Decided 2026-09-15**: the front end
  stays Erlang and no parser in B# is owed; the AST is a B# value, obtained through the FFI and
  established with `ValidateAs<Expr>` at the boundary, so formatters, rewriters and analyzers are
  written in B# over it. Unbuilt — F48. The OTP layer remains the valuable target.
  <!-- decided by ticket 100; tracked by ENG-376 -->

---

*Rationale for every decision above, and the measurements behind them, are in `wayfinder/`. This
document is the language; that directory is why.*
