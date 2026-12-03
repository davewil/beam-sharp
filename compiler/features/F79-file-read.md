# F79 — `File.Read`

**Status**      **built 2026-12-03**, not closed — 18 tests in `file_rows_tests`. 16 were red on
                `28182d1` and two controls green before and after.
                `check-reserved-qualifiers.sh` judges `File` beside `String`, `Int` and `Enum`
                and reads one output more for it, what a file that is not there prints; seen
                red on `28182d1` over five of the six outputs, with seven red cases over `File`
                in its self-test and one green beside them
**Implements**  [ticket 120](../../wayfinder/issues/120-reading-a-file.md) (reading a file is a
                standard operation, and the row),
                [ticket 127](../../wayfinder/issues/127-is-a-standard-operation-ever-written-in-b-sharp.md)
                (no `File` written in B# ships, and what a failed read raises), and
                [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q6 (the
                qualifier is reserved). Decides nothing
**Closes**      [ENG-1128](https://linear.app/davewil/issue/ENG-1128)
**Depends on**  F75 (a row's signature as B# source, a `generated` row written from Erlang
                text), F62 (the row table), F32 (the reservation and its three refusals)
**Leaves**      `File.?Read`, the form that would answer without crashing, and `File.Write`.
                Neither has been asked (ticket 120). `File.Write` is refused today as an
                operation `File` does not have

## Why this one now

Every Advent of Code 2026 program starts by reading a file. Until this row they read through a
foreign declaration, `using :file { (:ok, binary) read_file(binary path) }`, and a clause that
unwraps `(:ok, binary)`.
A path that could not be read ended `crashed: case_clause (:error, :enoent)`, which gives the
reason and not the file. `File.Read(path)` was refused with *"File is called but never imported:
add `using File`"*, advice that could not work. David asked for it on 2026-12-03: *"getting the
Input stuff sorted would be a good idea"*.

## The program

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

For a file holding `10`, `20` and `30` on three lines with no newline after the last,
`bsc Slurp Lines '"n.txt"'` prints `["10", "20", "30"]`. A final newline adds an empty piece,
`""`, as `String.Split` does for any text that ends in its separator. `bsc Slurp Read '"/no/such.txt"'` prints `crashed: enoent "/no/such.txt"`
and exits 1. The program is `examples/Slurp/`.

`Read` compiles to a call to `'bs@File@Read@1'`, a function written into the module:

```erlang
'bs@File@Read@1'(Path) ->
    case file:read_file(Path) of
        {ok, Bytes}  -> Bytes;
        {error, Why} -> erlang:error({Why, Path})
    end.
```

No `File.beam` ships and no `using` line is written.

## The rule

- **One row, declared as B# source** in `bs_check:declared_rows/0`: `{'File', 'Read', 1}`,
  `generated`, with the signature `binary Read(string path)`.
- **A file that can be read is its bytes**, a `binary`. Nothing says a file is text, so a program
  that wants a `string` checks once with `ValidateAs<string>`, as `Lines` does.
- **A file that cannot be read crashes with the pair `(reason, path)`.** Ticket 127 Q2 decided
  it: OTP's reason first, as `file:read_file/1` gives it, then the path that was handed in. It
  is the shape ticket 123 gave `Int.FromString`. `bsc` prints a two-element reason whose first
  element is an atom as its tag and its detail, so the line is `crashed: enoent "/no/such.txt"`.
- **The row is `generated` because of that unwrapping.** `file:read_file/1` answers `{ok, Bytes}`
  or `{error, Reason}` and never the bytes themselves, and a row with an OTP target is a remote
  call at the site. The function is written into the module that calls it, as `List.Insert`,
  `String.Replace` and `Int.FromString` are.
- **No `File` written in B# ships** (ticket 127 Q1). The same body compiles as an author's own
  B# module; the compiler does not carry one.
- **The path is a `string`, never a `binary`** (ticket 120). A `binary` or an `int` argument is
  refused at the call as an argument the row does not accept.
- **`File` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`, and nothing else changed: `module File` is refused,
  `module Shop.Disk.File` compiles, and under `using Shop.Disk` a call written `File.Read(...)`
  is refused as meaning two things, with `Shop.Disk.File.Read(...)` printed as what to write. An
  operation `File` lacks is refused by name, never as a missing import.

## The gate

`check-reserved-qualifiers.sh` judges `File` with the function it judges `String` with,
`judge_qualifier`, over the same five outputs. The probe is `File.Read(path)` of a file the probe
writes, five ASCII bytes with no newline, and the beam must import `file:read_file/1`.

None of the five outputs can see what a failed read raises, which is the half ticket 127 Q2
decided. So `judge_file` reads a sixth: the same program run on `"/no/such/file.txt"`, which must
print `crashed: enoent "/no/such/file.txt"`. The path is fixed so that no temporary directory is
in the compared line.

Five of its seven red stubs were built as mutants of the generated function, and each printed
exactly its stub's line:

| Mutant | The gate printed | Tests red |
|---|---|---|
| the reason raised alone, `erlang:error(Why)` | `crashed: error:enoent` | F79.2's three and F79.5's second |
| a tag of B#'s own in front, `{file_not_read, Path, Why}`, the answer ticket 127 Q2 did not take | `crashed: error:{file_not_read,<<"/no/such/file.txt">>,enoent}` | the same four |
| the pair the other way round, `{Path, Why}` | `crashed: error:{<<"/no/such/file.txt">>,enoent}` | the same four |
| `{ok, Bytes}` matched and no other clause | `crashed: badmatch (:error, :enoent)` | the same four |
| the bytes from `prim_file:read_file/1` | the beam does not call `file:read_file/1` | F79.6 |

The other two were not built. `f_no_rows` is what the gate printed on `28182d1`, before the row.
`f_shipped` is ticket 127 Q1's other answer, a `File` module the beam calls: the bytes and the
crash are right, and only the import chunk shows it. Building it would mean building the carrying
the ticket declined.

## Findings

- **Reserving `File` changes what an unbuilt `File.` call prints.** On `28182d1`
  `File.Read(path)` was refused as *"File is called but never imported"*. `File.Write(path,
  bytes)` is now refused as an operation `File` does not have (F79.9), which is true.
- **What OTP's reason is for a few paths** (measured through the row, OTP 28, macOS): a path
  that is not there and the empty path are `enoent`, and a directory is `eisdir`. The tests pin
  the first and the third.
- **A program that returns a file's text beyond Latin-1 can still kill `bsc`.** A file holding
  `€ 5` is read, and then the line that prints a returned value fails in `~s`, exit 127
  ([ENG-610](https://linear.app/davewil/issue/ENG-610), open since before this row). Latin-1
  text and bytes that are not UTF-8 print. The tests and the gate read ASCII files. The crash line prints with `~ts` since F77, and F79.2 reads
  a path beyond ASCII through it.
- **`rebar3` wants the pinned OTP.** Run with Homebrew's `bin` ahead of the mise shims, it took
  Homebrew's newer `erl` and `bs_types.erl` did not compile: three warnings that the pinned OTP
  does not raise, under warnings-as-errors. The escript on disk stayed the old one, and the tests
  and the gate read it as if nothing had been built. Not touched here:
  [ENG-1138](https://linear.app/davewil/issue/ENG-1138).

## Left

- **`File.?Read`** and **`File.Write`**, each of which wants a ticket first.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F79.1 | `File.Read(path)` of a file holding `hello`; of an empty file | `"hello"`; `""` |
| F79.2 | `bsc P Read` of a path that is not there; of a directory; of `"/no/such/café.txt"` under a UTF-8 locale | prints `crashed: enoent "<the path>"` and exits 1; `crashed: eisdir "<the path>"`, exit 1; `crashed: enoent "/no/such/café.txt"`, exit 1 |
| F79.3 | the call returned as `binary`; returned as `string`; a `binary` as its path; an `int` | compiles; refused: *"returns a value its signature does not declare"*; refused as argument 1 the row does not accept; refused the same way |
| F79.4 | `path \|> File.Read()` | as the direct call |
| F79.5 | `Split(ValidateAs<string>(File.Read(path)))` of a file of three lines, no newline after the last; of a path that is not there | `["10", "20", "30"]`; `crashed: enoent "<the path>"`, exit 1 |
| F79.6 | a program calling the row | its import chunk holds `file:read_file/1` and no capitalised module; no `File.beam` is written |
| F79.7 | `module File`; `module Shop.Disk.File` with its own `Read` | refused: *"`File` is a reserved qualifier"*; compiles and runs |
| F79.8 | `File.Read(s)` under `using Shop.Disk`; `Shop.Disk.File.Read(s)` in full | refused: *"`File` means two things here"*, printing `Shop.Disk.File.Read(`; runs the user's function |
| F79.9 | `File.Write(path, bytes)`; `File.Read(path, 16)` | *"`File` has no operation of that name"*, with no import advice; *"`File.Read` takes 1 argument"* |
| F79.10 | `File.Read(path)` beside `:file.read_file(path)`, in a module that declares the foreign function | the same bytes from each |
