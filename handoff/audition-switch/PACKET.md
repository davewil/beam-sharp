# Audition packet — the exhaustiveness checker

You are implementing one piece of a programming language toolchain FROM ITS
SPECIFICATION ALONE. This is a clean-room exercise: a reference implementation
exists, and you must not look at it.

## Hard rules

- **Do not read, search for, or open any file outside this packet directory.**
  A reference implementation of this language exists elsewhere on this machine,
  as does a directory of design notes. Both are off limits. If you find
  yourself looking for either, stop.
- Do not modify anything under `cases/`.
- Work only inside your own working directory.
- Work autonomously. There is nobody to answer questions.

## What you are building

A command-line program that decides whether a `switch` is well-formed and
reports the problems it finds.

Deliverable: an executable file named `switchcheck` in your working directory:

    ./switchcheck <path-to-.bs-file>

Any language available on the machine is fine, provided `./switchcheck` runs
directly via a shebang. No network access, no package installs.

## Output contract

For the file it is given, `switchcheck` prints **one lowercase tag per line** on
stdout and nothing else — no prose, no filenames, no line numbers. A well-formed
program prints **nothing at all**.

These are the only tags you may print:

    switch_inexhaustive
    unreachable_arm
    vacuous_arm
    unsatisfiable_arm_guard
    rebinding
    unbound_variable
    return_not_declared
    arg_not_accepted
    switch_in_guard

**What each of those means is for you to determine from the specification
below.** The names are listed so that your output can be compared
mechanically — they are a vocabulary, not a definition of the rules.

The specification is the language reference, not a task sheet, and it is given
to you whole rather than filtered so that nothing it says is missing a reason.
Where it describes a rule whose diagnostic is not in the list above, that rule
is still true of the language — say nothing about it. Printing a tag outside the
list fails a case exactly as a wrong tag would.

Exit code is ignored. Order does not matter and duplicates are ignored; only
the set of tags is compared.

## How you are marked

Your `switchcheck` is run over the files in `cases/` and the tags it prints are
compared against the tags the reference compiler produces for the same file.
**Every case must match exactly.**

Some of the files are well-formed and must produce no output at all. Printing a
diagnostic for a correct program fails exactly as hard as missing one, so do not
guess defensively: a checker that reports a problem whenever it is unsure fails
on the first case. Test against `cases/` before you finish.

## The specification

What follows is the relevant part of the language reference, verbatim. It is all
you get, and it is meant to be enough. Where it is not enough, prefer the
reading the text best supports rather than inventing a rule.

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

```csharp
public int Sign(int n) -> 1

Sign(0) -> 0
```

So is a parameter with no name, which the body could not reach:

```csharp
public int Area(int, int height) -> height
```

**Guards** use `when`, with `and` and `or`. A guard the checker can read as a type operation
refines the clause; one it cannot read credits nothing. **shipped**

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

```csharp
public string Standing(int balance, int limit)
Standing(balance, limit) when balance >= limit -> "over"
Standing(balance, limit) when balance < limit  -> "ok"
```

Comparisons that cover every case without two of them being opposites are still refused, as is
an opposite written with its operands swapped, `b > a` after `a >= b`:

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

A construct all four neighbouring languages have is refused here, so it is worth saying why it is
not a divergence in practice. Every negation in a guard across OTP 28's `stdlib` and `kernel` — 16
of them — wraps a type test or `is_map_key`. Type tests are absent from this language by design and
`is_map_key` is a pattern, so the category those languages reach for `not` to negate is the category
this one moved into the clause head.

**A span of integers is a relational pattern.** `4..7` was refused: C#'s `..` builds a half-open
slice over *indices*, is not enumerable, and in pattern position already means "the rest" — which
this language uses for lists. **shipped**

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

A consequence worth stating: a closed residual over a list forbids a catch-all exactly as any other
closed residual does, so a `list<bool>` missing its two length-one cases is an error naming
`[true]` and `[false]` rather than a `_`. That bites only where the element type is closed — over
`list<int>` the element is unbounded, the residual stays open, and `_` remains legal.

**To match against a value a name already holds, write `== name`.** A bare name in a pattern
introduces a name; `== name` matches the value that name is bound to. **shipped**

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

---

## 3. Exhaustiveness

**A function that does not cover its declared input does not compile.** No opt-out, no flag. The
**residual is the missing case**, which is why the diagnostic below hands you a clause to paste
rather than a complaint to interpret.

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

**A record closes on its tag, whatever its fields hold.** An `int` field does not make a record
member open: its name is the case, and the compiler can print it. A tuple has no tag, so
`(:ok, int)` stays open and `_` stays legal over it. **shipped**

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

---

## 5. Control flow

**`switch` is the only branching construct.** There is no `if`, no `else`, no ternary.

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

```csharp
public atom F(atom x)

F(x) when x switch { :a => true, _ => false } -> :yes
F(x) -> :no
```

— *`F` has a switch in a guard; a guard asks a question about the values a clause already matched,
it cannot branch. Move the switch into the body.*


---
