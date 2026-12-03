# 127 — Is a standard operation ever written in B#?

Type: grilling
Status: open — [ENG-1136](https://linear.app/davewil/issue/ENG-1136). Raised 2026-12-03 by David,
as `File.Read` ([ENG-1128](https://linear.app/davewil/issue/ENG-1128)) was about to be built; one
round, two questions, waiting on him
Blocked by: —

## Why this is raised

David, 2026-12-03, on sorting out [`aoc/2026/Input`](../../aoc/2026/Input/input.bs): *"standard
library also option, not necessarily built in"*.

Two tickets decided the other way, and a third built on them.

- [67](67-stdlib-shape-as-a-principle.md): *"`List` is an operation set the compiler knows, not a
  module it ships"*. It weighed a shipped B# `List.beam` against compiler-generated code and
  chose the second.
- [96](96-standard-environment-breadth.md): *"A standard operation is a compiler-known signature
  over the OTP function that already does it"*, *"and no B# beam ships"*.
- [120](120-reading-a-file.md): `File.Read` is a `generated` row, on those terms.

So a `File` written in B# amends all three, and it is David's to decide. The second question
below is the one ENG-1128 said to stop for: ticket 120 says a file that cannot be read crashes
*"naming the path and OTP's reason"*, and does not write the term.

## What was measured

On `bsc` built at `03fddb6`, OTP 28.

The author's program is the same under either answer to Q1:

```csharp
module Slurp

public binary Read(string path)
Read(path) -> File.Read(path)
```

**`File` as a B# module compiles today**, as an author's own beside the program:

```csharp
module File

using :file {
    (:ok, binary) | (:error, atom) read_file(string path)
}

public binary Read(string path)
Read(path) -> Bytes(path, :file.read_file(path))

private binary Bytes(string path, (:ok, binary) | (:error, atom) r)
Bytes(path, (:error, why)) -> raise (why, path)
Bytes(_, (:ok, bytes))     -> bytes
```

| Tried | Result |
|---|---|
| `Slurp` with `using File`, `File` under the same `--src-root`, a file that exists | the file's bytes; `File.beam` is written beside `Slurp.beam` |
| The same, a path that does not exist | crashes with the raised term |
| `File` under a different root from `Slurp` | *"`using File` names no module and no namespace"*: `bsc` reads one source root |
| A `binary` handed to a `string` parameter | refused: *"argument 1 is not covered by … `binary \ string`"*. A `string` handed to a `binary` parameter is accepted |
| `Input.Lines` today, a path that does not exist | `crashed: case_clause (:error, :enoent)`, which does not name the path |

The last-but-one row holds under either answer: `File.Read` takes `string path` (ticket 120), and
`Input` and each day take `binary path` today, so those signatures become `string` when `Input`
moves onto it.

## Round 1

The two questions are independent.

**Q1. Does the compiler ship `File` as a module written in B#?**

Under yes, `File.Read` is the B# above, carried by the compiler. `Slurp` compiles with no `File`
beside it and no `using File`, `File` is still reserved, and a `File.beam` is written beside
`Slurp.beam`.

Under no, `File.Read` is what ticket 120 said: a row, and a function written into `Slurp.beam`
itself. No `File.beam` exists.

Compiler delta under yes:

- `bsc` carries B# source, inside the escript or beside it. It carries none today.
- `bsc:source_index/2` reaches that source as a second root.
- A reserved qualifier can resolve to a carried module. Today every one resolves to rows in
  `bs_check:standard_table/0`.
- `check-reserved-qualifiers.sh` P2 refuses any beam that calls a capitalised module, in these
  words: *"a reserved qualifier names no module B# ships"*. It gains the carried modules as an
  exception.
- Tickets 67, 96 and 120 are amended.

Under no: `'File'` in `bs_check:reserved_qualifiers/0`, one row in `declared_rows/0`, and one
`bs_emit:reserved_form/1` clause of Erlang text about as long as `String.Replace`'s, which is
two lines.

**Lean (Claude, 2026-12-03): no.** Nothing `Input` needs asks for the mechanism. Its `Lines`,
`Groups` and `Ints` are B# already, in a module beside the days, and stay there under either
answer. What a yes buys is that a standard operation is a B# program the compiler has to
compile, and that the next plain one needs no Erlang. That is worth having once several
operations are plain B#. One is not several, and "fill gaps when required" (David, 2026-12-02)
points at the two lines. This lean guesses that few such operations are coming soon.

**Q2. Does a file that cannot be read raise `(:enoent, "/no/such.txt")`?**

```csharp
public binary Missing()
Missing() -> File.Read("/no/such.txt")
```

Under yes, `Missing()` raises the pair of OTP's reason and the path, and `bsc` prints
`crashed: enoent "/no/such.txt"`. It is the shape [123](123-what-a-failed-conversion-raises.md)
gave `Int.FromString("1x")`, `(:badarg, "1x")`: what went wrong, then the text that was handed in.
A directory's path gives `(:eisdir, …)`. Both were run, with the B# module above.

Under no, the term has a tag of B#'s own in front, such as `(:file_not_read, "/no/such.txt",
:enoent)`.

Compiler delta: none beyond Q1's. The term is one line of whichever body Q1 picks.

**Lean (Claude, 2026-12-03): yes.** One shape for a standard operation that fails on its
argument is easier to hold than two, and OTP's reason already says what went wrong.

**Held:**

- Under a yes to Q1, which other qualifiers move into B#. None is asked here.
- Whether reading a file's lines is a standard operation. `Input.Lines` does it for the days.
- What ticket 120 left unasked: `File.?Read`, and `File.Write`.
