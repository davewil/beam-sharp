# 120 — Is reading a file a standard operation?

Type: grilling
Status: **open 2026-12-02** — [ENG-1117](https://linear.app/davewil/issue/ENG-1117), Backlog. Raised 2026-12-02 by
Advent of Code 2026 ([`aoc/2026/README.md`](../../aoc/2026/README.md)); one question
Blocked by: —

## Why this is raised

Every program written for Advent of Code 2026 so far starts by reading a file. There are three,
through two modules: Day 1 and Day 2 both read through
[`aoc/2026/Input`](../../aoc/2026/Input/input.bs), and
[`aoc/tools/PuzzleText`](../../aoc/tools/PuzzleText/puzzle_text.bs) reads a page and writes a text
file. Each of the two modules declares OTP's function for itself.

[96](96-standard-environment-breadth.md) decided that a standard operation is a compiler-known
signature over the OTP function that already does it. Its roster names `List`, `Map`, `String`,
`Binary`, the conversions, `Process`, `GenServer`, `Supervisor`, `Logger` and a time row. It names
no file operation. No other ticket does either: [56](56-foreign-value-returned-error.md) and
[74](74-a-failed-guard-under-a-declared-channel.md) use `file:read_file/1` as their example of a
foreign call, and 96's own survey counts it among five foreign imports. A search of the Linear
project for `File.Read` returned no other issue on its first page; later pages were not read. So whether a B# program
reads a file through the standard environment or through a `using :file` block has not been asked.

## Round 1 — 2026-12-02

Measured at `1cca8c3`.

### The program, as it is written today

```csharp
module Slurp

using :file { (:ok, binary) read_file(binary path) }

public binary Read(binary path)
Read(path) -> Bytes(:file.read_file(path))

private binary Bytes((:ok, binary) answer)
Bytes((:ok, bytes)) -> bytes
```

This compiles and returns the file's bytes. `file:read_file/1` also answers `(:error, atom)`, and
declaring only the `:ok` half is what makes the boundary guard refuse the other: a path that cannot
be read ends

```
crashed: case_clause (:error, :enoent)
```

with exit 1. That gives the reason and not the path.

### The question

**Q1. Does this program compile?**

```csharp
module Slurp

public binary Read(string path)
Read(path) -> File.Read(path)
```

Refused today: *File is called but never imported: add `using File`*. `File` is not a reserved
qualifier, so the compiler takes it for a module of yours.

- **Compiles**: `File` is a reserved qualifier, and `File.Read` returns the file's bytes as a
  `binary`. A path that cannot be read crashes, naming the path and OTP's reason: 96 Q3 made the
  plain name the assertive form of every operation that can find nothing, and
  [ENG-462](https://linear.app/davewil/issue/ENG-462)'s `Int.FromString` crashes naming its input
  in the same way. Compiler delta: `File` joins `bs_check:reserved_qualifiers/0`, with
  `check-reserved-qualifiers.sh` covering it; one row in `declared_rows/0`, signature
  `binary Read(string path)`; and the row is `generated`, as `Term.Compare` and `List.Insert` are,
  because `file:read_file/1` answers `{ok, Bytes}` or `{error, Reason}` and never the bytes
  themselves. The generated function unwraps the first and raises on the second. The two
  modules above each lose the `read_file` line of a `using :file` block and the clause that
  unwraps `(:ok, binary)`.
- **Refused**: reading a file stays a foreign call, and nothing changes in the compiler. The two
  modules keep what they have, and a missing file keeps crashing without its path.

Two things follow only from a yes, and are not asked here: what the non-crashing form `File.?Read`
returns, and whether `File.Write` is the next row. `PuzzleText` is the one program that writes.

**Recommendation: compiles.** Reading a file is the first thing Day 1, Day 2 and `PuzzleText` each
do, and the cost is one generated row and one reserved name.
