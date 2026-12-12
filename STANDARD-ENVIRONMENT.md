# The standard environment

> **Renamed 2026-08-25 in substance, 2026-09-08 in filename.** David settled the model: one axis is
> *what ships out of the box before any external module*, called **the standard environment**
> (Miranda's term); the other is whether an entry is reachable **unqualified**. They are independent
> properties, so `Map.Get` is in the standard environment *and* requires a qualifier with no
> contradiction. `CONTEXT.md` carries both terms; **"prelude" is retired**. The filename followed on
> 2026-09-08 ([ENG-322](https://linear.app/davewil/issue/ENG-322)) — 49 citations across 17 files,
> not the ten estimated below.


**A census, not a decision.** Everything below is either already settled by a ticket — cited — or
named explicitly as a gap. Nothing here is invented to fill a hole. Written 2026-08-15 on David's
*"we need one of these"*, pointing at [Elixir's `Kernel`](https://elixir.hexdocs.pm/1.20.3/Kernel.html).

**Status vocabulary**, used on every row:

| | |
|---|---|
| **shipped** | decided *and* built — you can run it today |
| **decided** | a ticket settled it; the compiler does not have it yet |
| **owed** | decided, but a known defect in the spelling must be fixed first |
| **open** | genuinely undecided. Do not implement from this file |

---

## Why this is not Elixir's `Kernel`, and is much smaller

`Kernel` does three jobs. beam-sharp's design gives two of them away, and that is the single most
useful thing to know before reading the tables.

| `Kernel` does | beam-sharp |
|---|---|
| **Special forms and macros** — `def`, `if`, `unless`, `cond`, `case`, `\|>` | **Grammar, not prelude.** There are no macros, and `switch`, `\|>`, `\|?>` and `with` are syntax. Nothing here can be one of them |
| **Type-test guards** — `is_atom/1`, `is_integer/1`, `is_binary/1` | **Absent by design.** These exist because Elixir's runtime has no static types. Here the clause head plus the checker does that job — a prelude `is_integer` would be conceding the checker does not work |
| **Values and types** — data helpers, structs, `raise` | **This is the whole of the prelude**, and it is what the rest of this file describes |

So the closest analogue is not `Kernel` but **`Kernel.SpecialForms`**, which is what ticket 14 §6
actually modelled the stratification on.

---

## What ships today

**Four entries.** `bs_check:prelude/0` is `maps:merge(stratum_one(), stratum_two())`.
`stratum_one()` holds `option<T>`, `result<T, E>` and `foreign_error`; `stratum_two()` holds
`ValidationError`. Everything else in the tables below is decided-and-unbuilt.

> **Corrected 2026-08-26 by ENG-245.** This paragraph read *"**Two entries.** `bs_check:prelude/0`
> holds `option<T>` and `result<T, E>` and nothing else. Everything else in stratum 1 below is
> decided-and-unbuilt, and the whole of stratum 2 is unbuilt."* Every clause of that was false by
> the time it was read: F19 put `foreign_error` in `stratum_one()`, F18 put `ValidationError` in
> `stratum_two()`, and the stratum-2 table forty lines below this one marked **three** entries
> **built** — so the document contradicted itself within a single screen, and contradicted the
> compiler in both directions at once. `bin/check-status-claims.sh` now probes every row in these
> tables through `bsc` and fails on exactly this.

---

## Declared entries — stratum 1: a line the language can spell, shipped so no file has to

**The criterion, decided 2026-09-03 by [ticket 67](wayfinder/issues/67-stdlib-shape-as-a-principle.md): a `.bs` file could have said it.**
Ordinary aliases. The compiler draws no special inference from them; they win no resolution
contest; they are in the standard environment because you should not have to import them.

| Entry | Spelling | Reach | Status | Ticket |
|---|---|---|---|---|
| `option<T>` | `type option<T> = T \| :nothing` | unqualified | **shipped** | 10 §5 |
| `result<T, E>` | `type result<T, E> = T \| (:error, E)` | unqualified | **shipped** | 15 |
| `foreign_error` | the foreign failure type, `(:error, term) \| (:throw, term) \| (:exit, term)` | unqualified | **built** — F19. Moved here 2026-09-03 (67): it is alias-shaped and `stratum_one()` always held it; only generated code produces the VALUES, but that is true of a value, not of the type's kind | 15 |
| `map<K, V>` | 48's map type — `Kind` absent only, type before pattern form. A **third map member kind** beside `closed` and `open`: one uniform rule over an unbounded key domain, not a finite product keyed by atom | unqualified | **built** — F33, as a *type*: declared, passed, stored, returned. The **pattern form is deferred** (48 Q2, [ENG-323](https://linear.app/davewil/issue/ENG-323)) and destructuring one is refused with a reason. `ValidateAs` over one walks the entries — F43, 2026-09-11. Row added 2026-09-03 (67): without it `check-status-claims.sh` had no status to read and silently never probed the entry ([ENG-320](https://linear.app/davewil/issue/ENG-320)) | 48 |

**`option` and `result` are not two spellings of one idea**, and the rule is worth stating because
it decides which to reach for: *absence carries nothing, failure carries a reason*. `option<T>` is
bare, `result<T, E>` is tagged — **and the tag is a consequence of the payload, not a separate
choice**, since `atom | (:error, binary)` does not collapse where `atom | :error` does (ticket 15).

**The collection library moved strata**, which is why it is listed here and still open. Ticket 27
gave the language real type variables, so `List.Map` became a definition a user *could* have
written — stratum 1's own test — and it dropped out of the compiler-known stratum. What has not
been decided is its **names, shapes, or the module that holds it**, and it cannot be until the
module system is decided.

**One rule about it is already settled and constrains any answer**: ticket 17 §2 — *the
compiler-known prelude is inlined, user code is called, and precision follows the inlining*.
Emitting a call to a generic prelude loses precision on **both** sides of the spec; inlining
recovers `[integer()] -> [binary()]` exactly. That creates a two-tier emitted boundary the spec
must state (→ 18). *Ticket 96 (2026-09-25) found that this precision does not reach a caller,
since every function emits a declared `-spec`, and a standard operation now lowers to the OTP
function that already does it (F62).*

---

## Compiler-known entries — stratum 2: a rule in the compiler that no line can spell

**The criterion, decided 2026-09-03 by [ticket 67](wayfinder/issues/67-stdlib-shape-as-a-principle.md): no `.bs` line could define it; it exists only because the compiler has code for it.**
Wins resolution, and the compiler draws inferences from it — and, since 67, inlines it where it is
used. **A user cannot add to this kind**, by definition rather than by rule: a user's declaration is
the user's, whatever the compiler generates for it. The paragraph below is the history of that
"no" ~~— though see the gaps, because the *reason* for that "no"~~
has been withdrawn.

| Entry | What it is | Reach | Status | Ticket |
|---|---|---|---|---|
| `bool` | `builtin(bool)` — the two-atom union `true \| false` | unqualified | **shipped** — a builtin like `int` and `string`; ticket 10 corrected 2026-09-03 to say so (67) | 10 |
| `List.Sum` | the collection library — `List.Length`, `List.Reverse`, `List.Sort` beside it, **a compiler-known signature under the reserved `List` over OTP's own function** (`lists:sum/1`, `lists:sort/1`), no beam shipped. `List.Length` may stand in a guard (F85) | **qualified** | **built** — F32, lowered to OTP by F62 ([ENG-452](https://linear.app/davewil/issue/ENG-452), 2026-09-25). Breadth is in scope since 96, one row per operation; `Fold`/`FoldRight`/`Map`/`Filter` take the fun as an argument since F46 ([ENG-365](https://linear.app/davewil/issue/ENG-365), 2026-09-12) | 67, 17 §2, 75, 96 |
| `Term.Compare` | 16's universal-order escape, `(term, term) -> :lt \| :eq \| :gt`, under the reserved `Term` | **qualified** | **built** — F32 | 67, 16 |
| `Float.FromInt` | the `int` to `float` conversion under the reserved `Float`, `int -> float`, written at the site as `erlang:float/1`; not a cast. C#'s `X.FromY` convention (`TimeSpan.FromSeconds`) is the name's source | **qualified** | **built** — F51 ([ENG-378](https://linear.app/davewil/issue/ENG-378), 2026-09-16), with the `float` type beside it. A `float` argument is refused: the signature is `int -> float`, and the reverse, `Int.FromFloat`, is named and not decided (81) | 81, 80, 69 |
| `Map.Get` | the read of one value by its key under the reserved `Map`, and the first **pair**: the plain name crashes on a key the map does not hold, and `Map.?Get`, called with a `?` after the qualifier's dot, returns the value or `:nothing`. Both are compiler-known signatures over OTP's own `maps:get` | **qualified** | **built** — F81 ([ENG-324](https://linear.app/davewil/issue/ENG-324), 2026-12-05), not closed. `Map.?Get` over a `map<K, V>` is an `option<V>`, so two arms close a `switch` over it. The key is a sought value, refused when the map could not hold it (118). The crash is OTP's `{badkey, K}`, which names the key. The `?` exists only under a reserved qualifier: on a user's module it is refused by name | 48, 96, 108, 118 |
| `List.First` | a list's first element, `List.Last` its last beside it, each a **pair** as `Map.Get` is: the plain name crashes on an empty list and `List.?First`, `List.?Last` return the element or `:nothing`. The plain forms are OTP's own `hd/1` and `lists:last/1`; the second forms are written into the calling module | **qualified** | **built** — F88 ([ENG-324](https://linear.app/davewil/issue/ENG-324), 2026-12-09), not closed. Over a `list<T>` the second form is an `option<T>`, so two arms close a `switch` over it. The crash is OTP's: `badarg` for `First`, `function_clause` for `Last` | 96, 108, 138 |
| `Enum.At` | a list's element at an index, `Enum.Max`, `Min`, `MaxBy`, `MinBy` and `Find` beside it, each a **pair** as `List.First` is: the plain name crashes where there is nothing to answer and the `?` form returns the element or `:nothing`. `Max` and `Min` are OTP's own `lists:max/1` and `lists:min/1`; the rest, and every second form, are written into the calling module | **qualified** | **built** — F89 ([ENG-324](https://linear.app/davewil/issue/ENG-324), 2026-12-09), not closed. Under `Enum`, as Elixir has them, over lists only, and refused under `List` as `List.SortBy` is (138); over a map, [ENG-1200](https://linear.app/davewil/issue/ENG-1200). `Enum.At` counts from 0, and a negative index counts from the end. `MaxBy` and `MinBy` keep the first of equal keys, as Elixir's do, decided by [ticket 139](wayfinder/issues/139-which-of-equal-keys-max-by-keeps.md). Every plain form crashes with `function_clause`; what that crash should say is open in [ENG-1181](https://linear.app/davewil/issue/ENG-1181) | 96, 108, 138, 139 |
| `Map.Update/3` | a map's value replaced by a function of itself, crashing on a key the map does not hold, with `Map.?Update` beside it, a **pair** as `Map.Get` is; `Map.Find` is counted with it | **qualified** | **decided** 2026-10-21 by [ticket 118](wayfinder/issues/118-the-list-and-map-rows-that-need-a-decision.md) Q4, unbuilt: Elixir's `update!/3`, over OTP's `maps:update_with/3`, while `Map.Update/4`, which takes a default, is built (F75). Refused today as an arity `Map.Update` does not take. What `Map.Find` is beside `Map.?Get` no ticket says yet | 96, 108, 118 |
| `Map.Put` | the total map operations under `Map`, `FromList`, `ToList`, `Remove`, `Update`, `Has`, `Keys`, `Values`, `Size`, `Merge`, `Take`, `Drop` beside it, with `List.Seq`, `Concat`, `Zip`, `Flatten`, `Insert`, `Contains`, `Delete` and `Duplicate`: **a compiler-known signature over OTP's own function** (`maps:put/3`), each written as B# source and typed as a polymorphic call, so a row keeps its argument's key and value types. `Map.Has` and `Map.Size` may stand in a guard (F85) | **qualified** | **built** — F75 ([ENG-454](https://linear.app/davewil/issue/ENG-454), 2026-10-21), not closed. Behaviour is Elixir's where [ticket 118](wayfinder/issues/118-the-list-and-map-rows-that-need-a-decision.md) chose it, and a sought value the collection cannot hold is refused | 96, 118 |
| `String.Split` | the text operations under the reserved `String`, `Replace` beside it: **a compiler-known signature over OTP's own function** (`string:split/3` with `all`; `string:replace/4` with `all`, its pieces joined into one `string`), every argument a `string` and never a `binary`, the answer a `string` or a list of them | **qualified** | **built** — F76 ([ENG-455](https://linear.app/davewil/issue/ENG-455), 2026-12-03), not closed: two rows of the thirteen ENG-455 names. `Replace` replaces every occurrence ([ticket 122](wayfinder/issues/122-string-replace-every-occurrence.md)). `Length`, `Join`, `Trim`, `ToUpper`, `ToLower`, `StartsWith`, `EndsWith`, `Contains`, `Slice`, `Reverse` and `Pad` are not started; each of the eleven is refused today as an operation `String` does not have | 96, 122 |
| `Int.FromString` | the `string` to `int` conversion under the reserved `Int`: **a compiler-known signature over OTP's own function** (`binary_to_integer/1`), reached through a function written into the calling module that catches OTP's bare `badarg`, so text that is no integer raises `(:badarg, text)` and `bsc` prints `crashed: badarg "1x"` | **qualified** | **built** — F77 ([ENG-462](https://linear.app/davewil/issue/ENG-462), 2026-12-03), not closed: the plain form of one row. What it raises is [ticket 123](wayfinder/issues/123-what-a-failed-conversion-raises.md)'s answer. `Int.?FromString`, its second form, answers a `result<int, string>`: the number, or `(:error, text)` with the text it could not read ([ticket 97](wayfinder/issues/97-conversions.md) Q2); built by F81, 2026-12-05. `String.FromInt`, `String.FromFloat`, `String.FromAtom`, `String.FromBinary`, `Float.FromString` and `Int.Truncate`, `Round`, `Floor` and `Ceiling` are not started; each is refused today as an operation its qualifier does not have | 97, 123 |
| `Enum.SortBy` | a list ordered by a key, under the reserved `Enum`: **a compiler-known signature over OTP's own function** (`lists:keysort/2`), reached through a Schwartzian transform written into the calling module that evaluates the key once per element and keeps equal-key elements in the order they came in | **qualified** | **built** — F78 ([ENG-453](https://linear.app/davewil/issue/ENG-453), 2026-12-03), not closed: one row, over a list. The spelling and the stable sort are [ticket 124](wayfinder/issues/124-where-sort-by-lives.md)'s answer. An argument that may be a list or a map is refused, naming both ([ticket 96](wayfinder/issues/96-standard-environment-breadth.md) Q5). `Enum.SortBy` has no row over a `map`: what the key function receives there, and what the sort returns, were not asked | 96, 124 |
| `Enum.Map` | each item of a list, or each entry of a map, handed to a function, under the reserved `Enum`: **a compiler-known signature over OTP's own function**, `lists:map/2` for a list and, for a map, a function written into the calling module over `maps:to_list/1`. `Enum.Sum`, a list of `int` added up over `lists:sum/1`, is built beside it | **qualified** | **built** — F82 ([ENG-453](https://linear.app/davewil/issue/ENG-453), 2026-12-05), not closed. The row is picked from the first argument's type ([ticket 96](wayfinder/issues/96-standard-environment-breadth.md) Q5). Over a map the function takes the key and the value and the answer is a list, one item for each entry ([ticket 129](wayfinder/issues/129-what-enum-map-over-a-map-answers.md)). `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex` over a map were not asked | 96, 129 |
| `Enum.WithIndex` | a list's items numbered, under the reserved `Enum`: **a compiler-known signature** reached through a single-pass recursive loop written into the calling module that puts the item first and its place second, counting from 0 | **qualified** | **built** — F80 ([ENG-1133](https://linear.app/davewil/issue/ENG-1133), 2026-12-05), not closed: one row, over a list. The name, the order of the pair and the count from 0 are [ticket 126](wayfinder/issues/126-numbering-a-lists-items.md)'s answer. What it does over a `map`, and a second argument saying where the count starts, were not asked | 96, 126 |
| `set<T>` | a set of `T`: another way to write `map<T, list<none>>`, the map from each element to `[]` that OTP's `sets` builds. A prelude alias, as `option<T>` is | **type** | **built** — F83 ([ENG-1132](https://linear.app/davewil/issue/ENG-1132), 2026-12-05), not closed. Every `Map` row takes a set, and one crosses to Erlang with nothing converted ([ticket 128](wayfinder/issues/128-what-a-set-is.md)). No literal builds one | 128 |
| `Set.FromList` | a set of a list's elements, under the reserved `Set`: **a compiler-known signature over OTP's own function** (a function written into the calling module around `maps:from_keys/2`, which builds the map `sets` builds; `sets`' own functions are not called, since Dialyzer holds their opaque type against a spec that says map). `Set.Has` (`maps:is_key/2`), `Set.Size` (`erlang:map_size/1`), `Set.ToList` (`maps:keys/1`), and `Set.Union` (`maps:merge/2`) are built beside it. `Set.Has` and `Set.Size` may stand in a guard (F85) | **qualified** | **built** — F83, F84, not closed. Intersection, difference, adding and removing an element, and ranging over a set's elements were not asked ([ticket 128](wayfinder/issues/128-what-a-set-is.md), [ticket 130](wayfinder/issues/130-set-size-union-and-to-list.md)) | 96, 128, 130 |
| `heap<E, P>` | elements of type `E`, each with a priority of type `P`, smallest priority first: another way to write `(int, Tree<(P, E)>)` with `Tree<T> = :nil \| (T, Tree<T>, Tree<T>)`, the size and balanced tree OTP's `gb_sets` builds over `(priority, element)` pairs. A prelude alias over a hidden recursive alias no author can name | **type** | **built** — F90 ([ENG-1249](https://linear.app/davewil/issue/ENG-1249), 2026-12-12), not closed. A pattern opens one and one crosses to Erlang with nothing converted; a foreign function may not promise one, since only a walk decides it, so `ValidateAs<heap<E, P>>` takes it ([ticket 143](wayfinder/issues/143-is-a-heap-the-tuple-gb-sets-builds.md)). A function generic over `E` and `P` answers `term` for them | 142, 143 |
| `Heap.FromList` | a heap of `(element, priority)` pairs, under the reserved `Heap`: **a compiler-known signature over OTP's own function** (a function written into the calling module that swaps each pair and calls `gb_sets:from_list/1`). `Heap.Put` (`gb_sets:add_element/2`), `Heap.Pop` (`gb_sets:take_smallest/1`, crashing with `function_clause` on an empty heap) and `Heap.?Pop` (asking `gb_sets:is_empty/1` first, answering `:nothing`) are built beside it. Each call into `gb_sets` is written as `erlang:apply/3` with literal arguments, which `erlc` folds into the direct call: Dialyzer then reads the structural `-spec` instead of `gb_sets`' opaque one | **qualified** | **built** — F90, not closed. Ties go to the smaller element; an entry put twice is kept once. A size, a peek, a walk and the largest were not asked ([ticket 142](wayfinder/issues/142-is-there-a-priority-queue.md)) | 142 |
| `File.Read` | a file's bytes as a `binary`, under the reserved `File`: **a compiler-known signature over OTP's own function** (`file:read_file/1`), reached through a function written into the calling module that unwraps `{ok, Bytes}`, so a file that cannot be read raises `(reason, path)` and `bsc` prints `crashed: enoent "/no/such.txt"` | **qualified** | **built** — F79 ([ENG-1128](https://linear.app/davewil/issue/ENG-1128), 2026-12-03), not closed: one row. The row is [ticket 120](wayfinder/issues/120-reading-a-file.md)'s answer. What it raises, and that no `File` written in B# ships, are [ticket 127](wayfinder/issues/127-is-a-standard-operation-ever-written-in-b-sharp.md)'s. The path is a `string`. `File.?Read` and `File.Write` have not been asked; `File.Write` is refused today as an operation `File` does not have | 120, 127 |
| `ValidateAs<T>` | codegen: validates a foreign term against `T`, returns `result<T, ValidationError>` | unqualified | **built** — F18 | 11, amended by 15 |
| `ValidationError` | the reason: a path into the term, the type expected there and which of five things was wrong, the compiler-known record `{ Path: list<string>, Expected: string, Reason: :not_json \| :missing \| :unknown_key \| :duplicate_key \| :mismatch }`, tagged `:'ValidationError'` with no module | unqualified | **built** — F18; a record since F49 ([ENG-379](https://linear.app/davewil/issue/ENG-379)). The spelling of a path segment is F18's recorded assumption, not a decision. **Compiler-known** because its tag is minted by no module, which a `record` declaration cannot write, and **protected** because an obligation returns it | 15 §2, 79 |
| `ParseAtom<T>` | codegen: parses to a **finite atom union**; a cofinite `T` is an error | unqualified | **built** — F39. The argument is a `string` or a `binary`; a `term` is refused, since the match is over the members' printed names and a value of another kind could only answer `:nothing` | 10 §4 |
| `ToJson<T>` | codegen: a value of `T` as the platform's JSON, returned as a `string`; a member with no wire form — a tuple, an arrow, `binary`, `term` — is refused at the declaration, naming it | unqualified | **built** — F50 ([ENG-375](https://linear.app/davewil/issue/ENG-375)). The value is checked against `T` before it is encoded, as ticket 18 §1(c) owes generated code. *This row replaces `a serialisation encoder` — **decided** — removed 2026-09-15 when F50 built it: two rows for one entry is how a status goes unread, which ticket 48's row did for nine days* | 16 §4, 77 |
| `FromJson<T>` | codegen: JSON text as a value of `T`: the platform's decoder, then what `ValidateAs<T>` does, returning `result<T, ValidationError>`. Text that is not JSON is the failure with `Path = []`, `Expected = "JSON"` and `Reason = :not_json`; JSON with a repeated key is the failure with `Path = []`, the key in `Expected` and `Reason = :duplicate_key` (F71). An integer at a position holding floats is read as the float equal to it, the one conversion `ValidateAs<T>` does not make (F73). The argument is a `binary`, so a `string` goes in too, and bytes that are not UTF-8 are `:not_json` (F74) | unqualified | **built** — F69 ([ENG-410](https://linear.app/davewil/issue/ENG-410), 2026-10-09). A `T` holding a record is refused at the call: reading a record back is deferred (78 Q4). A tuple, an arrow, `binary` and `term` are refused as `ToJson` refuses them; an open field set is read, though `ToJson` will not write one | 78 Q10 |
| `ToExistingAtom` | the genuine interop escape — a peer node's reply, a dynamically named atom; asks the atom table and returns `result<atom, string>`, the failure carrying the name | unqualified | **built** — F54 ([ENG-294](https://linear.app/davewil/issue/ENG-294), 2026-09-21). Written bare, `ToExistingAtom(name)`, with no type argument: its result is fixed. The argument is a `string`; a `binary` is refused, since the failure's reason is the name as a `string` and invalid UTF-8 would fail as `badarg` indistinguishably | 10 §4, 15 §1, 67 |
| `string` | `binary` refined by valid UTF-8 | unqualified | **built** — F9 as a *type*; F18 generates the membership check **inside `ValidateAs<T>`** and nowhere else, so a term from outside can now establish the property that only a literal could before | 20 |
| OTP message shapes | `Down`, `Exit`: compiler-known named views of the tuples OTP sends, `Down { Ref, Type, Object, Reason }` and `Exit { Pid, Reason }` | unqualified | **built** — F60 ([ENG-416](https://linear.app/davewil/issue/ENG-416)). *`Timeout` was on this row until ticket 88 (2026-09-24): a `gen_server` timeout is the atom `:timeout`, which needs no type* | 14 §6, 88 |
| `pid`, `reference`, `port` | opaque builtin types, each decided by one guard | unqualified | **built** — F60 | 14 §1, 88 |

**`ToExistingAtom` returns `result<atom, string>`** (ticket 67, 2026-09-03). Ticket 10 §5 wrote it
as `atom | :nothing`, and ticket 15 §1 later made exactly that shape **an error at the declaration**
— a singleton absorbed into a cofinite top, so the failure channel collapses and `atom | :nothing`
*is* `atom`. That refusal is the compiler's as well (F31 / ENG-272, 2026-08-28). Of the two
known-good answers, a success type narrower than `atom` does not exist, so 67 chose the tagged
failure. Built as F54 ([ENG-294](https://linear.app/davewil/issue/ENG-294), 2026-09-21): written
bare, `ToExistingAtom(name)`, lowered to the platform's `binary_to_existing_atom` with its `badarg`
caught. A member that appears only in a type is a name the VM has: ticket 10 §6.2's chunk
obligation, decided as ticket 87 and built as F55 on 2026-09-21
([ENG-397](https://linear.app/davewil/issue/ENG-397)), puts every type-position atom into an
exported `'bs@type_atoms'/0` on every module.

**One hard rule stratum 2 has and stratum 1 does not**: ticket 27 §8 — *a codegen obligation
requires a ground type argument*. So `ValidateAs<TSource>` inside a polymorphic function is
rejected.

---

> **Scope corrected 2026-08-25.** This file is the **prelude** — what is reachable *without a
> qualifier*, B#'s `Kernel`-equivalent. The **standard library** is the separate layer reached
> *through* a qualifier (`Map.Get`), and B# has none of it yet. Entries below about a collection
> library are parked here for want of a home and belong to that layer, not this one; ticket 48
> decided its first module. See `CONTEXT.md` for both terms.

## Not in the standard environment, and a `Kernel` reader will look for them here

| | Where it actually lives |
|---|---|
| `if`, `unless`, `cond`, `case` | nowhere — `switch` is the only branching construct (17 §6) |
| `\|>`, `\| unqualified |?>` | **grammar** (17 §3, §4) |
| `==`, `!=`, `<`, `<=`, `+`, `-`, `*` | **operators** (8, 16). `==` means `=:=` |
| `&&`, `\|\| unqualified |` | **do not exist.** The conjunction is `and` / `or`, in every position (44 amending 8) |
| `is_atom/1` and friends | absent by design — the clause head and the checker do this |
| `hd`, `tl`, `length`, `elem` | **do not exist** (67, 2026-09-03) — the pattern does three of them, `List.Length` the fourth, and the grammar has no call form for a lowercase name |
| `raise` | **grammar** — a keyword, `raise expr`, of type `none`, lowered to `:erlang.error/1`. Decided 2026-09-03 by 67, correcting 15's *"a prelude function"*; 12 §5's own example had no parentheses. Unbuilt — [ENG-293](https://linear.app/davewil/issue/ENG-293) |
| `try` | absent — `monitor` + `receive` replaces it for remote failure (15); in a test, `assert e raises p` checks a raise (133, F86) |

**`<` carries an owed prelude entry.** Ticket 16 restricts `<` to **same-type operands**, and keeps
the BEAM's universal term order — which is total across every type, `1 < :ok` is `true` — as *"a
named prelude escape"* for `ordered_set` and mixed-key sorting. **That name has never been
chosen.** It is a gap, listed below.

---

## Is a prelude even required? — reviewed 2026-08-25

David, on reading [`Kernel.SpecialForms`](https://elixir.hexdocs.pm/1.20.3/Kernel.SpecialForms.html):
*"I think we need to review what goes in the prelude as well. Or whether one is even required given
in Elixir they're macros we don't support (yet)."*

**The observation is right and it shrinks this file's claim considerably.** Elixir needs `Kernel`
and `Kernel.SpecialForms` to be *modules* because Elixir's syntax **is** macros — *"special forms
are the basic building blocks of Elixir, and therefore cannot be overridden by the developer"*, and
all 31 of them are macros auto-imported without a prefix. B# has no macros, so the same constructs
land somewhere else. Sorting all 31 against B#:

| Elixir special form | Where it lives in B# |
|---|---|
| `%{}`, `%struct{}`, `{args}`, `<<args>>` | **grammar** — brace forms, record construction, tuples, binary patterns (F13) |
| `left = right`, `^var` | **grammar** — `=` is match (F8), the pin is `== name` (45) |
| `left . right`, `left :: right`, `__block__` | **grammar** — field access, declaration syntax, blocks |
| `case/2`, `cond/1` | **grammar** — `switch`, the only branching construct (17 §6) |
| `alias/2`, `import/2` | **grammar** — `using` (40, 41) |
| `quote`, `unquote`, `unquote_splicing`, `require/2`, `super/1`, `__CALLER__`, `__aliases__/1`, `__cursor__/1` | **nothing — B# has no macros.** Eight of the thirty-one, and the largest single group |
| `try/1` | **absent by design** — `monitor` + `receive` replaces it (15); a test's `assert e raises p` is the one catch (133) |
| `for/1` | absent |
| `__MODULE__`, `__DIR__`, `__ENV__`, `__STACKTRACE__` | absent — reflection is undecided, and nobody has asked |

**Not one of them needs a prelude.** They are grammar, or they are macro machinery B# does not have.
The same holds for `Kernel` proper: `+`, `==`, `<` are **operators** (8, 16), `|>` is **grammar**
(17 §3), and `is_atom/1` and friends are *"absent by design — the clause head and the checker do
this"*.

**So what is actually left?** The inventory above, read honestly, is:

- **type names** — `option`, `result`, `list`, `bool`, `string`, and now `map`;
- **codegen obligations** — `ValidateAs<T>`, `ParseAtom<T>`, the serialisation encoder `ToJson<T>`,
  its decoder `FromJson<T>`, `ToExistingAtom`, plus the types they return;
- **`raise`** — and it is the *only* function anywhere in this file;
- one **unnamed gap**: `<`'s "named prelude escape" for the BEAM's universal term order.

**Four entries ship today** — `option<T>`, `result<T, E>`, `foreign_error` and `ValidationError` —
and all four are types. <!-- corrected 2026-08-26, ENG-245; said "Two entries ship today" -->

That the count is four rather than two does not soften the point this section is making, and it
is worth saying why: all four are **types**, so the prelude still ships no function at all.

### The consequence, and it reaches back into ticket 48

**B# may need no prelude *functions* at all.** `raise` is the only candidate, and `raise` is not a
keyword today — the lexer's entire reserved vocabulary is fifteen words: `_ and behaviour module or
private public record switch type using var when where with`. So `raise` is unbuilt in both senses,
and it could as easily be **grammar**, the way `switch` is, as a function.

If `raise` is grammar, **the prelude contains zero functions**, and it is exactly two things that
already have names of their own: *the builtin type names*, and *the codegen obligations*.

That matters for [ticket 48](wayfinder/issues/48-a-map-type-in-the-prelude.md)'s Q9, which asked
what namespace a prelude *function* lives in and measured that neither `Get` nor `Map` is free.
**That problem only exists if prelude functions exist.** Ticket 48 put the map operations in the
**standard library**, reached through a qualifier, so the unqualified-collision worry was created by
calling that layer "a function prelude" in the first place. Q9's answer — reserve the `Map`
qualifier — is still needed, because it is a *standard-library module name*. The rest of Q9's
framing was solving a problem that may not arise.

### Two questions this opened — both answered

1. **Is `raise` grammar or a prelude function?** ~~Grammar makes the prelude function-free and keeps
   the fifteen-keyword surface honest about what it costs. A function keeps the keyword count down
   but reintroduces the one thing Q9 was worried about.~~ **Grammar — David, 2026-09-03, ticket 67.**
   The grammar has no call form for a lowercase name, so the function reading would have cost a
   production anyway, plus the shadowing rule 65 has not written. The unqualified column holds zero
   functions.
2. **Does the term "prelude" survive?** ~~Retired 2026-08-25, below.~~ It names a real set — *what is reachable without a
   qualifier* — and the lowercase/PascalCase rule at `bs_check.erl:710-712` needs that set to have a
   subject. But if the set is only types and codegen obligations, both already named in
   `CONTEXT.md`, the term may be carrying less than its own file implies.

### Where the word came from — surveyed 2026-08-25

Full survey, primary sources only:
[`research/prelude-the-word-across-languages.md`](wayfinder/research/prelude-the-word-across-languages.md).
The four findings that bear on the two questions above:

1. **No primary source says why Haskell chose the word.** Not the 2010 Report, not *A History of
   Haskell* (8 occurrences, none etymological), not the 1.0 preface, which explains *"Haskell"* and
   is silent on *"Prelude"*. One lead only: LML had one first. Miranda, Haskell's closest ancestor,
   called it *"the standard environment"*.
2. **The word connotes almost nothing.** Not implicitness — PureScript's must be imported by hand.
   Not one thing — Rust has five. Not a module — Rust's is *"a collection of names"*. Not functions
   — Gleam's has none.
3. **Haskell 1.0 tried exactly this split and abolished it in 1.3.** `PreludeCore` was types,
   classes and instances, always implicit and non-shadowable, with no free functions — killed
   because users could not redefine `+`, `==`, `>`. **The failure mechanism was the classes**, whose
   methods came in with them. Ticket 16 killed type classes for B#, so it cannot recur here.
4. **Gleam's prelude is types and data constructors with zero function values**, on this platform —
   shape-identical to B#'s. But Rust names its types-only layer the ***language*** prelude,
   distinguished by a qualifier from the library one; and only Rust's trait/function prelude ever
   needed versioning (2021, 2024). The types-only one never has.

**And the C#-family answer is not a prelude at all**: `predefined_type` is a grammar nonterminal,
`int`/`bool`/`string` are keywords aliasing `System` types. This file's own Drift section already
records B# leaning that way without deciding to — `bool` is *"decided one way and built the other"*,
a prelude alias in ticket 10 and `builtin(bool)` in `bs_check.erl`.

**So the live options for question 2 are three, not two:** keep *prelude* as Gleam does; qualify it
as Rust does (*language prelude* vs the standard library); or dissolve it C#-style into **builtin
types** plus **codegen obligations**, both of which `CONTEXT.md` already names — in which case the
word names nothing that is not already named. Renaming is not free: OCaml took **4.5 years** to go
`Pervasives` → `Stdlib`.

## The two areas — proposed 2026-08-25, and they are axes rather than categories

David, after the survey: *"The way I see it is split into 2 areas. The out of the box environment —
'the standard environment' — before any other external modules are included, and the names and
functions that are available without qualification. We're still in the design phase through
prototyping, so B# has the freedom to pivot to a cleaner distinction."*

**This is cleaner than anything proposed above it, and the reason is structural: those are two
independent properties, not two buckets.** Everything written earlier — including this file's own
framing, and ticket 48's Q5 — treated *"prelude"* as naming both at once, which is why `Map.Get`
kept looking anomalous. It is not anomalous. It ships out of the box **and** requires a qualifier;
those facts simply do not conflict.

Sorting the actual inventory against both axes:

| Entry | ships out of the box | reachable unqualified |
|---|---|---|
| `int`, `float`, `bool`, `string`, `atom`, `term` | yes | yes — builtin |
| `list<T>`, `option<T>`, `result<T, E>`, `map<K, V>` | yes | yes |
| `ValidateAs<T>`, `ParseAtom<T>`, `ToJson<T>`, `FromJson<T>` | yes | yes — codegen obligations |
| `Map.Get`, `List.Map` | yes | **no** — qualified, and lowered to OTP's own function (96) |
| `raise` | yes | **grammar — a keyword, not a name** (67) |
| the 47 terminals below | yes | **grammar — not names at all** |
| a user's own module | no | — |
| an external dependency | no | — |

**One inventory, two properties.** This file is already a census with status columns; it needs a
**qualification column**, not a restructure.

**The grammar row is a complete list, not a sample — swept 2026-08-25.** B#'s entire terminal
alphabet is **47 tokens**. None of them is a name in the sense the second axis means, so none can
collide with anything a user writes:

    keywords (14)   and behaviour module or private public record switch type using var when where with
    wildcard        _
    arithmetic      + - *
    comparison      == != < <= > >=
    pipes           |>  |?>
    union           |
    match           =
    arrows          ->  (clause head)      =>  (switch arm)
    brackets        ( ) [ ] { }
    binary open     <<                     (the close is two `>` tokens, not `>>`)
    separators      , : . ..
    optional        ?
    name classes    uident lident atom_lit integer string_lit

Three things the sweep turned up that are worth having written down:

> **Corrected 2026-08-25, same day, by David: *"I thought we tackled div mod / % previously."*** He
> is right and the claim below was wrong before it was rewritten. `/` and `%` are **decided** —
> [ticket 38](wayfinder/issues/38-division-and-modulo.md): *"`/` on two `int`s is truncated integer
> division and `%` is the remainder it leaves, signed by the dividend"* (`-7 / 2` is `-3`), with
> emission mapping `/` to Erlang's **`div`** and never its `/`, which is float division. The
> original text asserted the absence was *"not recorded anywhere"* and *"a gap rather than a
> decision"* — asserted, not searched. It is a decision, and only the **implementation** is missing.

- ~~**`/` and `%` are decided and unbuilt.** Neither is a token~~ — **stale by 2026-09-03 (67): both are
  terminals now (`bs_parser.yrl:27`) and `check-division.sh` gates them.** The sentence stood for nine
  days after the feature landed, which is this file's own failure mode again.
- **`not` is missing outright, and this one *is* a gap.** There is no `not` token and no production
  for it. [Ticket 44, amending 08](wayfinder/issues/44-conjunction-spelling.md), settled `and`
  and `or` — *"one spelling now, in every position … `&&`/`||` are removed rather than kept as
  synonyms"* — and **says nothing about negation**. So B# can spell conjunction and disjunction and
  cannot spell negation. Searched before being claimed this time, unlike the division entry above.
- **The pin operator is present; the grouping above hid it.** `bs_parser.yrl:355` is
  `pattern -> '==' lident : {p_eqvar, ...}`, so ticket 45's pin **reuses the existing `==` token**
  rather than adding one. The token list was right and the *classification* was not: `==` belongs
  under comparison **and** under patterns.
- **`?` is recognised only in order to be refused.** `bs_parser.yrl:103` is
  `field_decl -> uident '?' ':' type_expr`, whose action is a `return_error` — so the optional-field
  spelling is lexed, parsed, and then rejected with a diagnostic. It has **no accepted use**, which
  is what "reserved" means here.
- **`behavior` and `behaviour` both lex**, to the same `'behaviour'` token. The US spelling is
  accepted silently; no ticket records choosing that.
- **`string_lit` is built inside a helper** (`str_token/2`) rather than inline in its rule, so a
  naive sweep of the lexer under-reports the alphabet by one. Anyone re-deriving this list must read
  the `Erlang code.` section too — which is the repo's own *"sweep the lexer and the parser
  separately"* trap, met again.

### What the split buys, concretely

1. **`Map.Get` stops needing a category of its own.** It is in the standard environment and it is
   qualified. Neither *"prelude"* nor *"standard library"* has to be stretched to cover it, and
   ticket 48's Q5 — corrected once already — needs no third answer.
2. **The recorded boundary reads correctly again.** *BOUNDARY — Standard library breadth* rules out
   *"a library designed module-by-module"*. Shipping qualified compiler-known operations is not
   designing a library, so `Map.Get` never crossed it.
3. **The shadowing question becomes precise, and mostly answers itself.** The *"user names win"*
   lesson five languages learned applies **only to the unqualified column, and only to entries that
   are not keywords**. Today that is the codegen obligations and possibly `raise` — a closed,
   compiler-owned set. A closed set needs no shadowing rule. The rule is owed only if that column
   is ever opened to accretion.

### The naming that follows

- **Axis 1 — "the standard environment".** Miranda's own term, from `stdenv.m`: *"all the
  identifiers in the Miranda standard environment"*. Miranda is Haskell's closest ancestor, so this
  is the term Haskell **replaced** with *"prelude"* — and the survey found no primary source for why
  it did. Borrowing it back is accurate on its face: it is an environment you are given, not a
  library you import.
- **Axis 2 — a property, not a category.** *"Unqualified"* describes it exactly, and needs no
  coinage.

**Which retires "prelude" entirely**, because with the axes separated, neither area needs it. That
is a real loss of a familiar word — but the survey established the word reliably connotes almost
nothing: not implicitness (PureScript), not one thing (Rust's five), not a module (Rust's is *"a
collection of names"*), not functions (Gleam's has none). Little is given up.

**Cost, measured.** Renaming the *concept* is cheap — `CONTEXT.md` and prose. Renaming this *file*
was estimated at ten citations including the `check-links` gate and three compiler modules
(`bs_check.erl`, `bs_emit.erl`, `bs_diag.erl`), plus F18, F19 and a test. *Measured 2026-09-08 when
ENG-322 did it: 49 citations across 17 files, and `bs_emit.erl` had none.* The two were done
separately, and the concept did not wait for the file.
---

## What was not decided — all seven resolved 2026-09-03 by ticket 67

~~Read this section before proposing anything. These are open, and three of them are the *same*
question wearing different clothes.~~ Every item below has an answer now; the list is kept as the
record of what was asked. The answers, in the order of the items:

| item | answer |
|---|---|
| 1 | **a `.bs` file could have said it** — declared entry versus compiler-known entry; the criterion `bs_check` applied since F1 |
| 2 | **no** — a user's declaration is the user's, whatever the compiler generates for it; the kinds are about how a thing *ships* |
| 3 | this file: two headings, two tables, the criterion under each |
| 4 | **compiler-known, under the reserved `List`, lowered to OTP's own function** — no B# module holds it because no B# beam ships; ENG-321, ENG-452 |
| 5 | **`Term.Compare(a, b)` → `:lt \| :eq \| :gt`**, under the reserved `Term` |
| 6 | **`result<atom, string>`** — ENG-294 |
| 7 | **no** — the pattern does three, `List.Length` the fourth |

1. **What actually distinguishes stratum 1 from stratum 2.** Three candidate criteria have each
   been falsified by an existing member:
   - *"could a user have written it"* — fails, since ticket 27 moved the collection library into
     stratum 1 while `string` stayed in stratum 2;
   - *"requires a ground type argument"* — fails on `foreign_error`, which takes none and is
     stratum 2 anyway;
   - *"what the compiler draws inferences from"* — the surviving candidate, and it is not yet a
     definition.
2. **Whether *prelude membership* and *compiler-generated* are the same thing at all.** They were
   shown to come apart on 2026-08-13: a user-declared **opaque refinement** is something the
   compiler generates a check for, while plainly not being in the prelude. That withdrew the
   justification for "a user may not add to stratum 2", and the "no" now stands without its reason.
3. **How the two strata are documented differently**, and what *"in the prelude versus in a module
   you import"* means once the answer is a compiler guarantee rather than a definition.
4. **The collection library** — names, shapes, and which module holds it. ~~Blocked on the module
   system, which is the map's most load-bearing fog patch.~~ **Corrected 2026-08-31 (ENG-281): that
   blocker has been gone since 2026-08-17.** F11, F15 and F12 landed that day and tickets 40 and 41
   resolved; F11's own row in `compiler/features/README.md` reads *"Unblocks: the collection
   library"*. The sentence above dates from 2026-08-15 and outlived what it named by two weeks,
   which is this file's own failure mode — a document falsified at a distance by a commit with no
   reason to open it. What is actually in the way now is ticket 65's reserved-names policy
   (ENG-255), which decides whether `List` may be the module's name at all.
5. **The name of the universal-order escape** (see `<` above).
6. ~~**`ToExistingAtom`'s respelling** — owed, two known-good answers, neither chosen.~~ **Chosen
   2026-09-03 by ticket 67** (`result<atom, string>`) and **built 2026-09-21 as F54**; this line
   outlived the decision by eighteen days, which is this file's own failure mode again. What was
   left of it, ticket 10 §6.2's chunk obligation, was decided as ticket 87 and built as F55 the
   same day it was found, 2026-09-21 ([ENG-397](https://linear.app/davewil/issue/ENG-397)).
7. **Whether `hd`, `tl`, `length`, `elem` exist at all.** No decision was found for or against.
   Stated as absent evidence rather than as a "no".

---

## Drift found while writing this

**`bool` is decided one way and built the other.** Ticket 10 says *"`bool` is a prelude alias not a
builtin"*; `bs_check.erl` has `builtin(bool) -> union(atom_lit(true), atom_lit(false))`. Same family
as the bare-`true` defect F7 found — a decision recorded in prose, implemented differently, with
nothing comparing the two.

It is behaviourally invisible today (both spellings produce the same type), which is exactly why it
survived. It stops being invisible the moment a user writes `type bool = ...` themselves, or the
prelude gains a shadowing rule.

**Resolved 2026-09-03 — the decision moved, not the compiler** ([ticket 67](wayfinder/issues/67-stdlib-shape-as-a-principle.md),
David: *"on bool correct ticket 10"*). Ticket 10 §2 is corrected in place to say builtin; the row
above says **shipped**; and `check-status-claims.sh` now probes `bool` like every other type name
instead of carving it out as the one row whose text and resolution disagreed.

---

## What gates this file

~~**Nothing yet, and that is a known hole.**~~ **Half of it was built on 2026-08-26 and this
paragraph did not hear — corrected 2026-08-31 (ENG-281).** `bin/check-status-claims.sh` section A,
added by ENG-245, probes **every row in the stratum tables below** through the public `bsc` CLI: a
row marked shipped whose entry does not resolve is red, and so is a row marked `decided` or `open`
whose entry does. So this file can no longer lie about what is BUILT. What is still unbuilt is the
other direction the paragraph goes on to ask for — a `not-yet`-style bidirectional gate over the
prose — and that half of the hole is real. `LANGUAGE.md`'s blocks are compiled bidirectionally by
`bin/check-language.sh` — must-compile blocks must compile, `not-yet` blocks must **not** — so it
cannot drift silently. This file has no such gate, and most of its entries are `decided`-but-unbuilt,
which is precisely the shape the `not-yet` tag exists for. Extending the gate here would mean that
when `ParseAtom<T>` lands, CI names this paragraph instead of waiting for a reader to trip over it.
