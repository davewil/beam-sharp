# Features — how `bsc` gets built out

A **feature-driven** working style, influenced by
[magic-lisp](https://github.com/andrealaforgia/magic-lisp/tree/main/features): numbered capability
files, the walking skeleton as F1, concrete scenarios that assert on **exact output and exit
codes**, and a traceability id per scenario.

**Not Gherkin.** No `Given`/`When`/`Then`, no step definitions, no runner to install. The value
being borrowed is the *shape* — one file per capability, ordered, each naming what "done" means
before the work starts — not the syntax. A scenario here is a command, an input and an expected
result, in a table an agent can read and a human can check.

## Why this rather than a ticket

The wayfinder map produces **decisions**; it is explicitly plan-only except for the walking
skeleton. Features are the other half: they say *what the compiler does next*, in terms of
observable behaviour, against decisions the map has already closed. A feature file cites the
tickets it implements and never re-opens them — if a feature needs a decision, that is a ticket,
not a feature.

## The ordering rule

**Build what unblocks the most exemplars first.** `examples/exemplars/` holds ticket 25's three
exemplars, none of which parse today, and its README carries the table of what each is waiting for.
That table is the backlog; these files are its front end.

One rule learned the hard way and recorded in 25c: **interval patterns and interval refinements
must land in the same feature.** A capability that closes a residual without supplying a way to
name the cases makes previously-valid programs invalid.

## The harness the features are driven through

**Not a numbered feature** — it decides nothing and implements no ticket — but every feature below
is verified through it: `bsc FILE.bs [FUNCTION] [ARG...]` compiles and runs a program, and
`ibs -S FILE.bs` opens a REPL over it with `:reload`. Added 2026-08-14 on David's *"I want to drive
this compiler development by actually runnable code."* See the compiler README. A feature is done
when you can see it run, not only when its scenarios pass.

**And that is now enforced rather than intended.** `examples/` is the *must run* surface, and
`every_shipped_surface_form_has_an_example_test` fails by **name** when a shipped surface form has
nothing to look at. Added 2026-08-14 after David asked whether the examples showed every capability
as it was built: they did not, and four forms had shipped with tests and no example — record
**construction** sharpest among them, since `shop.bs` demonstrated every record operation except
building one. The list of forms is hand-maintained on purpose; a capability is a sentence and a probe
is a token, and only a person can say which token demonstrates which sentence. One row per feature is
the price of a capability never shipping invisible.

**It cannot cover everything, and the boundary is worth knowing.** Every example must compile, so no
capability whose whole behaviour is a *rejection* can be demonstrated there — the call-site check,
the projection error, exact field sets. Those live in the suite. Three surfaces, gated separately:
`examples/` must run, `LANGUAGE.md`'s blocks must compile or must not, and the tests carry what only
a rejection can show.

**A fourth surface was added 2026-08-15, and it is the one the clean-room handoff runs on.** The
three above all gate against the **compiler**, and there is a class of defect none of them can see:
unbuilt syntax does not compile, so a `not-yet` block in `LANGUAGE.md` holding the **decided** form
and one holding a **superseded** form fail identically. Ticket 44 changed the conjunction and left a
stale block with every gate green; ticket 42 added relational patterns the doc never mentioned.
`bin/check-surface.sh` closed it from 2026-08-18 to 2026-09-05 by requiring every decision the map
tagged `syntax` or `patterns` to cite its ticket in `LANGUAGE.md`. It was removed with the rest of
the tracking-layer gates; the convention it enforced — a `<!-- decided by ticket NN -->` comment on
the paragraph — stays, unenforced. **The gap is real**: a `not-yet` block *is* the handoff's spec,
so the one place the compiler-facing gates cannot reach is the place a clean-room implementer
depends on most.

## Anatomy of a feature file

```
# F<n> — <capability>

**Status**        not started | in progress | done
**Implements**    tickets it draws on — never decides
**Unblocks**      which exemplars/files stop failing
**Depends on**    other features

## Why this one now
## Scenarios          — F<n>.<m>, each with input, command, expected output, exit code
## Out of scope       — what this feature deliberately does not do
## Done when          — the observable condition
```

Scenario ids are stable and are what a commit message cites (`F2.3`), so the trail from a line of
Erlang back to the decision that required it is one grep.

## The files

| Feature | Status | Unblocks |
|---|---|---|
| [F1 — walking skeleton](F1-walking-skeleton.md) | **done** | the baseline; `examples/*.bs` |
| [F2 — interval refinements and interval patterns](F2-interval-refinements.md) | **done 2026-08-16** | 25b, 25c wire dispatch; it also ran 44's migration and repaired `25c_residual_probe.sh` |
| [F3 — records](F3-records.md) | **done 2026-08-14** | the record half of all three; `examples/Shop/shop.bs` |
| [F4 — local bindings](F4-local-bindings.md) | **done 2026-08-14** | nothing — it removes a papercut |
| [F5 — the body check site](F5-body-check-site.md) | **done 2026-08-14** | F3.3, F3.8, F3.10; 34's destructuring binds |
| [F6 — angle brackets and parametric types](F6-angle-brackets.md) | **done 2026-08-14** | the *bracket* in all three; `examples/Parcel/parcel.bs` |
| [F7 — `switch`](F7-switch.md) | **done 2026-08-15** | the *branching* in all three; `examples/Queue/queue.bs` |
| [F8 — `var` binds, `=` matches](F8-bind-and-match.md) | **done 2026-08-16** | nothing; it went first to avoid rewriting later features' files — and closed a soundness hole nobody knew was there |
| [F9 — `string` and `binary` as values](F9-strings-and-binaries.md) | **done 2026-08-15** | the `string` **fields** in all three, `list<string>`; **not** I/O |
| [F10 — OTP callbacks](F10-otp-callbacks.md) | **done 2026-08-15** | **`bin/spec-check.sh`**; the `behaviour` half of 25b, 25c |
| [F11 — the module system](F11-module-system.md) | **done 2026-08-17** | the collection library; the **imports** row that blocks all three exemplars. It also turned `check-corpus.sh` green for the first time since F9 |
| [F12 — `public` / `private`](F12-public-and-private.md) | **done 2026-08-17** · [ENG-222](https://linear.app/davewil/issue/ENG-222) | nothing — it closed 40 §3, and it was the last whole-corpus rewrite the language had queued |
| [F13 — binary patterns](F13-binary-patterns.md) | **done 2026-08-20** | 25b and 25c — the two exemplars that parse a wire format. It was the last row in this table |
| [F16 — the diagnostic is a term](F16-diagnostic-as-a-term.md) | **done 2026-08-18** · [ENG-224](https://linear.app/davewil/issue/ENG-224) | 23 §10 (`bsc --api`), which is specified *on this channel* and had no output shape until it existed |
| [F14 — the pipe and the valve](F14-pipe-and-valve.md) | **done 2026-08-18** · [ENG-223](https://linear.app/davewil/issue/ENG-223) | 25a's admission chain and the decode pipelines in 25b and 25c — and **ticket 31** now has a running operator to measure rather than argue about |
| [F17 — the compiler query mode](F17-compiler-query-mode.md) | **done 2026-08-18** | nothing with a file — it is 23 §10, the other half of what an agent can ask the compiler, and the first consumer of F16's channel that is not a diagnostic |
| [F15 — a module is a directory](F15-module-is-a-directory.md) | **done 2026-08-17** · **amended 2026-10-03** by [ENG-576](https://linear.app/davewil/issue/ENG-576): what the checker decides about a node reached the same position in a sibling file, so `int Boxes(7, 2)` answered `3.5` beside a float division; every note is keyed by its file now, F15.15 to F15.19, in `sibling_notes_tests` | the *other* half of the module system; `index.bs`, and 41 §4/§5's two checks — both now built |
| [F18 — `ValidateAs<T>`, the generated deep validator](F18-validate-as.md) | **done 2026-08-18** · **amended 2026-10-03** by [ENG-369](https://linear.app/davewil/issue/ENG-369): the indiscriminable-target refusal names both repairs, tag on the wire or validate each member in turn and tag in the arm; the second runs as F18.23 and the gate's V8 | 18 §6's decode step, which 18 §7 writes and nothing could compile; the `list<term>` **plus `ValidateAs<T>`** half of LANGUAGE.md §11 — and it makes ticket 28's closed set non-empty for the first time |
| [F19 — the foreign `try` wrapper](F19-foreign-try-wrapper.md) | **done 2026-08-18** | the first half of `LANGUAGE.md` §11's standing **Owed** paragraph, and `foreign_error` — the first stratum-2 prelude entry that is built rather than decided |
| [F20 — list length: the cons cell decomposes](F20-list-length.md) | **done 2026-08-21** · [ENG-236](https://linear.app/davewil/issue/ENG-236) | the first **soundness** defect any feature has closed — `[]` beside `[a, b, ..t]` was proved exhaustive and crashed on `[7]`; it also amends ticket 08 (the rest becomes a marker) and answers ticket 53 (the route table's spelling) |
| [F21 — a field assignment is checked](F21-field-value-obligations.md) | **done 2026-08-21** · [ENG-203](https://linear.app/davewil/issue/ENG-203) | nothing that was waiting — the **second** soundness defect a feature has closed. `Order{ Id = :oops }` and `o with { Total = :oops }` both reached a `.beam`, and `o with { Nope = 1 }` reached one and then raised `{badkey,'Nope'}`, so ticket 26 §2 was being enforced by the BEAM. Site 2 is **field assignment**, not construction, so `with` opens no sixth site. *Corrected 2026-09-03 (ENG-249): the **subject** of a `with` was never asked what it was — `int with { Total = 1 }` compiled — and is now refused by site 3's residual* |
| [F22 — a record pattern names its type, and any pattern takes a trailing binder](F22-record-pattern-and-binder.md) | **done 2026-08-22** · [ENG-237](https://linear.app/davewil/issue/ENG-237) | exemplar **25c**'s front wall (`consume.bs:20`) — the last of ticket 25's three walls that was a language gap rather than a decision still open. Resolves ticket 55 |
| [F23 — a foreign error that arrives as a value](F23-value-returned-foreign-error.md) | **done 2026-08-22** · [ENG-228](https://linear.app/davewil/issue/ENG-228) | most of OTP's IO surface as a declarable FFI target — `file`, `inet`, `gen_tcp`, `erl_tar`. Resolves ticket 56 by **reversing F19 §2**: the wrapper keys on the payload `foreign_error`, not the tag `:error`. The first feature that REMOVES a diagnostic, and it extends the FFI declaration by nothing, which defuses ticket 52's 50/52/56 sequencing warning |
| [F24 — an `int` parameter is an integer, at the boundary](F24-boundary-kind.md) | **done 2026-08-23** · [ENG-240](https://linear.app/davewil/issue/ENG-240) | nothing — it CLOSES ticket 18's outcome 3 on the one type the corpus refines. `Classify(100.5)` returned `:reserved` from a parameter published as `0..255`. Resolves ticket 58, which is the first ticket that was a **defect** rather than a question: 18 §1(b) decided it on 2026-08-13 and the rule was never in the emitter. The kind half only — ticket 46's range half is still unbuilt |
| [F25 — the return-mismatch diagnostic carries the signature to paste](F25-corrected-signature.md) | **done 2026-08-23** · **amended 2026-09-10** by [ENG-346](https://linear.app/davewil/issue/ENG-346): the line is pasted back through the parser and the declaration check before it is printed. `map<string, int>` widened by a `map<string, binary>` residual was offered as the line to paste and refused when pasted, at a compile and at `--api`; now the diagnostic names the pair and says to tag the members. The review of the first fix found two more printed lines the compiler refused, an absorbed member and a syntax error, which is why the line meets the whole check rather than one refusal of it. David's review round then added three things (R2, R3, R5): a withheld line says why, and a failure the paste-back does not name is reported as a compiler defect; a line that drops the declared type says so; and the tag advice shows the tagged shape. Its review found three reasons printed falsely, each fixed with a test. Then, rewritten in realistic code, the clause was the likelier fix in four of six cases, and David decided (Round 3, *"all"*) that every return mismatch leads with *"If `D` is what you meant, fix the clause, not the signature."*, the widened line following as the alternative. Round 4 surveyed how rustc, TypeScript, Gleam, Elm and GHC print a type in a suggestion ([research](../../wayfinder/research/f25-types-in-suggestions-prior-art.md)): the whole type, and the author's name with its structure beside it. Round 5, David (*"1, records"*): the tag advice is two records under a named type, whose tag the compiler mints, with the whole return type using the name, e.g. `result<Name, atom>`; no `(:tag1, …)` is written. `corrected_signature_tests.erl` holds 35 tests, and `check-corrected-signature.sh` 12 probes and 25 `--self-test` stubs; two refused functions in one module print the same placeholders, which collide silently until [ENG-352](https://linear.app/davewil/issue/ENG-352); [ENG-353](https://linear.app/davewil/issue/ENG-353) is the declaration check's own absorbed-member message, which still prints the expansion; [ENG-350](https://linear.app/davewil/issue/ENG-350) is the withheld-but-spellable remainder | nothing. It is the only item on ticket 23 that was buildable without another ticket first, and it is what earns `return_not_declared` a place in `contractual/0` — until now it printed the uncovered residual and stopped, which answers what is WRONG and not what to WRITE. **It refuses more than it prints**: a record in the residual renders as ticket 26 §1's minted tag, so no signature is offered rather than one that looks pasteable and is not |
| [F27 — there is no `not`, and the absence teaches](F27-no-negation.md) | **done 2026-08-26** | nothing, and it is the only row here that never will: this is a feature that ships a **refusal**. Ticket 63 answered *no negation* on redundancy — the guard fragment is already closed under complement — and David took the option that pairs the refusal with a diagnostic naming the comparison to write instead, which is what makes it a build rather than a document edit. **`not` is NOT reserved**: it is a legal identifier today, and taking a name out of the language is ticket 65's decision, so the hint is raised at the parse failure where it cannot reach a program that parses. The two positions the answer covers **fail at different tokens** (`'('` in a guard, `'>'` in a refinement), so the rule is a shape in the token stream and the refinement case is asserted rather than inherited from the guard one |
| [F26 — `/` and `%`, and the one divisor the compiler refuses](F26-division-and-remainder.md) | **done 2026-08-25** | the AoC 2019 Day 1 workload that raised ticket 38, whose `Fuel(mass) -> mass / 3 - 2` had sat behind a `not-yet` fence in `LANGUAGE.md` since. `/` lowers to Erlang's **`div`** and never its `/`, which returns a float where the signature promised `int` — a defect the checker cannot see, since the emitter runs after it, so the tests assert the VALUE and get the emission for free. **The precondition rule fails two ways** and the gate's self-test builds both plus a cry-wolf: a divisor that might be zero compiles and crashes at run time, and only one the compiler proves IS zero is refused. `int` stays a bignum through it, now tested at 2^100 |
| [F28 — recursive types](F28-recursive-types.md) | **done 2026-08-30** · [ENG-260](https://linear.app/davewil/issue/ENG-260) — 562 tests and a new gate whose `--self-test` carries seven stubbed defects **and one real hang** from a memo-disabled build. Two of its own probes were found asserting nothing: `Iodata` declared as a return type only (a recursive type in a return position is built, in a parameter it is *matched*, and matching drives the subtraction that has to terminate) and a `ValidateAs` probe that never called `ValidateAs`. Both hid real breakage. The bug they hid: `is_none/2` dropped the coinductive hypothesis for a bound variable and demanded a literally empty spine list, so `is_subtype(Iodata, term)` was **false**. A third refusal was added — a parametric alias recurring at a *different* argument is contractive but not a regular tree, which ticket 09 did not reach | exemplar **25e**, whose front wall *is* this; `iodata` as a declarable type; and F18's owed validator obligation. Ticket 09 decided recursion on 2026-08-12 — equirecursive, contractive, subtyping coinductive — and **nothing has ever tracked building it**: no F-file, no Linear issue, no map entry, while `LANGUAGE.md`, F6, F18 and `bs_check.erl` each wrote "when it lands" and routed to nobody. Its gate is a **stopwatch rather than a rejection test**, because the characteristic failure produces no output at all — F6 shipped a timing guard for exactly this after a cyclic alias *hung* on master |
| [F30 — the valve stops on a fixed pair](F30-valve-short-circuit-set.md) | **done 2026-09-09** — 10 scenarios, `check-valve.sh`, 723 tests · [ENG-279](https://linear.app/davewil/issue/ENG-279). Held from 2026-08-30 until David reaffirmed it on the corrected price | the `option<T>` chain, which is refused today and is the shape `?.` was borrowed for. Ticket 49 resolved it 2026-08-28: the valve keys on the fixed pair `(:error, _) \| :nothing`, shape B refused **on the measurement** (`binary \ string` is a non-empty residual with no head and no BEAM guard, so 09's *"one guard in O(1)"* does not hold), and 17 §4 overruled — `:nothing` is null's analogue, because a reason is the one thing null never has. Both new arms stay **literals**, so nothing reaches `bs_emit` and no signature reaches `bs_lower`; that is the whole reason the fixed pair is cheap where shape B is not. Two things the ticket did not have, both measured 2026-08-30 while writing the spec: the **return type of existing correct programs widens** (a short-circuited `:nothing` is returned unchanged, so a program that compiles today stops compiling until its signature is widened — F25 prints the repair), and the accepted `:nothing`-as-value exposure is **worse than recorded** — 49 calls it *"skipped silently"*, but that shape is refused **loudly** today, so F30 replaces a working diagnostic rather than leaving a gap |
| [F31 — a declared failure channel survives normalisation](F31-collapse-at-the-declaration.md) | **done 2026-08-28** · [ENG-272](https://linear.app/davewil/issue/ENG-272) | **F30**, the valve's fixed short-circuit set, which ticket 49 accepted *on the grounds that this refusal existed*. It did not: ticket 15 §1 decided it on 2026-08-12, F18 built the predicate at the `ValidateAs<T>` obligation site alone, and the comment on the `validate_collapses` clause of `bs_diag`'s `built/2` (removed 2026-09-23 by ENG-277) recorded the gap — "met at an instantiation rather than at a declaration" — where it sat while `STANDARD-ENVIRONMENT.md:108` and ticket 49 both leaned on it. The second feature after F27 to ship a **refusal**. 15 §1 names its own wrong implementation ("an implementer would write the cofinite check alone"), so the roster carries `option<option<int>>` and `result<(atom, binary), binary>` — neither has an atom top and both defeat it. Two things the plan missed and the build found: **`--api` is a second declaration pass** that never reaches `check/2`, so the first working version refused at a compile and printed the collapsed signature as fact to `bsc --api`; and the walk needs `resolve/3`'s `Seen` chain, whose absence did not go red but **timed out**, cancelling every eunit module after it under a `Failed: 0` summary |
| [F32 — `List` is an operation set the compiler knows](F32-reserved-qualifiers.md) | **done 2026-09-04** · [ENG-321](https://linear.app/davewil/issue/ENG-321) — 28 tests, one new gate (`check-reserved-qualifiers.sh`), 601 in the suite, up from 573 | `Map.Get` and `map<K, V>` ([ENG-319](https://linear.app/davewil/issue/ENG-319)), which land on the same lowering table this builds — `Map` is reserved here, its operations are not. **The feature is invisible to any test that asks what a program prints**: 67's (a), a shipped `List.beam` resolved through the module table, gives `6` for `List.Sum([2,2,2])` exactly as its (b) does, so the gate reads the compiled beam's **import chunk** and its self-test's over-informed stub is the one that gets the value right and the design wrong. Two of the issue's own mechanism premises were false when measured first — the live refusal was `List is called but never imported` rather than `unknown module`, and 48's reservation of `module Map` had never been built, making clause 2 a build rather than an extension. The build then found two more: `List.Length`'s generated head raised an `erlc` unused-variable warning **against the author's own `.bs`**, and `check-status-claims.sh` could evaluate only one of the three probe forms its own legend documented, so these entries would have been reported unbuilt forever |
| [F33 — `map<K, V>` is a third map member kind](F33-map-type.md) | **done 2026-09-04** · [ENG-319](https://linear.app/davewil/issue/ENG-319) — 20 tests, 621 in the suite, up from 601; no new gate, because `check-status-claims.sh` already carried the entry and this is what turns its row green | the **pattern form** ([ENG-323](https://linear.app/davewil/issue/ENG-323)) and **`Map.Get`** ([ENG-324](https://linear.app/davewil/issue/ENG-324)) — 48 Q2 shipped the type before matchability on the recorded grounds that *the expensive half is matchability, not existence*, and 48 Q8's preferred assertive operation has neither a spelling (`!` was settled out of B# identifiers) nor a mechanism (`raise`, [ENG-293](https://linear.app/davewil/issue/ENG-293)). **Both of this feature's hazards fail silent**: `m_empty/2`'s named-field rule would make `map<atom, none>` uninhabited when `#{}` inhabits it, and `bs_emit`'s `map_cases/1` builds its worklist from two comprehensions that *filter*, so a third kind was dropped rather than crashing and `ValidateAs<map<atom, term>>` compiled to a validator that certified every term it was handed. The issue's own premise — that `STANDARD-ENVIRONMENT.md` had no `map<K, V>` row — had gone stale the same evening it was filed, and the probe count staying at 11 is the only thing that said so |
| [F35 — columns: a diagnostic names a position](F35-columns.md) | **done 2026-09-05** · [ENG-297](https://linear.app/davewil/issue/ENG-297) — 5 tests, 638 in the suite, up from 633; no new gate, because `check-diagnostics.sh` already owned the shape of a diagnostic's header and gained one check and two controls | the **type's own span** — a resolve-time error names the DECLARATION it was found in, not the type that is wrong, because `type_prim -> uident : {t_ref, value('$1')}` drops the token's location and narrowing it means a position on every type node; and **`editor/README.md`'s prerequisite 3**, first-error-wins, untouched. **The lexer swap was the cheap half and the silent failures were the rest**: leex governs its ERROR tuples separately from its rule actions, so a lex error reached `bs_diag` with a line and no column and `message/1`, which has no catch-all, printed a stack trace rather than half a position — `{xrl_opts, [{error_location, column}]}` is the whole fix. The suite then caught two regressions no gate would have: ticket 63's `not` hint compares where `not` sits with where yecc stopped, two different positions on one line, so an equality that held between integers matched nothing between pairs and the taught diagnostic silently degraded to `syntax error before: '('`; and two sites minted a bare `1` as the position of a file with no `module` line, crashing `bsc --api`. A position's fallback is `{1, 1}`, because the top of a file is a position and not a line |
| [F34 — `raise`, the producing half of the error model](F34-raise.md) | **done 2026-09-05** · [ENG-293](https://linear.app/davewil/issue/ENG-293) — 11 tests, 633 in the suite, up from 622, plus `examples/Escalate/`; no new gate, because `check-language.sh` already compiles every block and already judges a `diagnoses:` claim | ~~`none` **still unwritable in a signature** ([ENG-328](https://linear.app/davewil/issue/ENG-328))~~ — **discharged 2026-09-08 by F38** — ticket 12 §4 decided the bottom is first-class and `builtin/1` does not carry it, so `public none Reject(term r)` is refused; `raise` does not need it, because `is_subtype/2` is `is_none(subtract(A, B))` and the containment holds by the algebra with no rule added. **The build's finding was that adding an expression form is not two edits**: `bs_emit:used_vars/2` and `bs_check:expr_vars/1` both enumerate the grammar and end in a silent catch-all, so `Unwrap((:error, e)) -> raise e` emitted `_E` in the head and `E` in the body and `erlc` said `variable 'E' is unbound` — a name the author never wrote. Both files already carry that warning in prose for `e_valve`; `e_raise` is the third node to walk into it. The issue's own premise was false: §7 had no `not-yet` block to promote, its blocks being the lowercase prelude aliases, so the failing test was a new gated block |
| [F36 — an absorbed member, and a union no clause head can take apart](F36-an-absorbed-member.md) | **done 2026-09-07** · [ENG-332](https://linear.app/davewil/issue/ENG-332) — 20 tests, 677 in the suite, up from 657; no new gate, because `check-language.sh` already judges a `diagnoses:` claim and gained two, and `check-collapse.sh` covers the widened rule unchanged | the **`bins` bucket's missing sizes** — `CONTEXT.md` claimed two binary types overlapping without containment are rejected and the checker cannot represent it, since `bin_part()` carries UTF-8-ness and not `M`/`N`, so the entry is corrected rather than the checker. **The build's finding was a non-termination nobody had reached**: `unfold/1` substitutes the whole `mu` back into its own body, so `hd_parts/3` met the same `mu` one level down and unfolded forever — the header had promised "one unfolding" since F28 and nothing enforced it, because no caller ever asked a recursive type for a head until the matchability oracle did. **The ticket's blast radius was one test and there were two**: its sweep read top-level unions, and F3.2's `type Either = Order | Spelled` unions two *spellings of one type*, so each absorbs the other — the refusal now proves the mint is not nominal more directly than the exhaustiveness route it replaced. `collapsed_failure_channel` is gone as a tag, per 68 Q3 |
| [F37 — a refined `int` parameter is inside its refinement, at the exported boundary](F37-boundary-range.md) | **done 2026-09-08** · [ENG-292](https://linear.app/davewil/issue/ENG-292) — 10 tests, 689 in the suite, up from 679; one new gate, `check-boundary-range.sh`, seen red first, with four stubs in its `--self-test` | the **projection cases**, 46 §4's tuple element and record field, which stay owed with the decision already attached — this builds the whole parameter only, which is what closes all three measured escapes. **The build's finding was that its own stated reason was wrong, and measuring said so**: F37.4 first argued that subtracting from the checker's `Certain` bound rather than `Possible` would leave `Foo(n, m) when n > m` unguarded at a parameter declared `0..255`. Swapping the two and rebuilding leaves all ten tests and all six gate probes green — `apply_guard/3` makes `Certain` either `none` or *identical* to `Possible`, never narrower, and `positions/2` answers `term` for an uninhabited type. So the safety is carried by that fallback and not by the choice of bound; the fallback is now commented as a decision rather than left looking incidental, and the gate's `CERTAIN` stub is documented as checking an emitter this compiler does not have but is one tidy-up away from. **Ticket 46's own framing was half the escapes**: it argued entirely about values above the domain, and `Band(-5)` returning `:low` is below it. A refinement with two ranges lowers to a disjunction and not to its hull |
| [F38 — the bottom is writable: `none` in a signature](F38-writable-bottom.md) | **done 2026-09-08** · [ENG-328](https://linear.app/davewil/issue/ENG-328) — 6 tests, 695 in the suite, up from 689; no new gate, a fifth probe and a fifth `--self-test` stub on `check-corrected-signature.sh`, seen red on the live tree first; verify.sh green twice from a clean clone | the roster question, open and David's: `none` is NOT in `corpus_tests:demonstrated_surface/0`, because that roster names capabilities owing a corpus example and no builtin **type name** has a row — adding one forces both an example and a `TOUR.md` row. **The build's finding was that a writable bottom breaks F25's corrected-signature printer, through F36**: the line to paste is built by concatenating the declared return's source text with the residual, which is safe for every other type only because a residual is the COMPLEMENT of what was declared and so cannot absorb it. `none`'s complement is everything, so the line read `public none | term Reject(term r)` — a program F36 refuses, offered as the fix. Nothing in the checker, the emitter or the grammar would have caught it and the suite stayed green; what found it was pasting the compiler's own recommendation back into the compiler. Full argument in F38 §F38.3, with the other type positions measured in §F38.5 |
| [F40 — a foreign return may promise only what one guard decides](F40-foreign-return-rule.md) | **done 2026-09-11** · [ENG-354](https://linear.app/davewil/issue/ENG-354), absorbing [ENG-355](https://linear.app/davewil/issue/ENG-355) — 14 tests in `foreign_return_tests`, ten F9.11 assertions moved, 772 in the suite, up from 758; no new gate, two `diagnoses:` blocks in `LANGUAGE.md` seen red on the tree first, and `examples/Interop` rewritten to 18 §2's own `:ets.lookup` example; verify.sh green twice from a clean clone | the boundary **guard** that checks the claim this rule narrows — [ENG-357](https://linear.app/davewil/issue/ENG-357), which this unblocks — and the key walk that gives a `map<K, V>` return its route — [ENG-356](https://linear.app/davewil/issue/ENG-356). **The build's finding was that "whole" is not "at the top"**: `result<list<Order>, atom>` flattens into one type whose list part IS the `list<Order>`, so the first cut offered *declare it `list<term>`* for a union; whole is now measured as containment in the offending part alone. And the record's recommended route was run before it was recommended — `ValidateAs<Order>` compiles over a `term` and then refuses every map Erlang could hand back, because the validator demands the compiler-minted `Kind`, so the refusal recommends the inline field form instead |
| [F41 — a call in a guard is refused in B#'s voice](F41-call-in-guard.md) | **done 2026-09-11** · [ENG-256](https://linear.app/davewil/issue/ENG-256) — 13 tests in `guard_call_tests`, six existing tests moved off a call-in-guard as their unreadable guard, 785 in the suite, up from 772; new gate `check-guard-calls.sh` (eight probes, six self-test defects) seen red on the tree before the build; one `diagnoses:` block in `LANGUAGE.md` §2 and §5's `arg_not_accepted` example corrected, packet rebuilt, audition cases c09 and h08 corrected the same way | nothing on the map — a compiler defect, the third found by a probe written for another ticket (63b). `Check(u) when IsAdmin(u) == :yes` reached the author as the Erlang compiler's own report under a `compile:` prefix: no term, no tag, `'IsAdmin'/1`, and for `ValidateAs<T>` the emitter's mangled symbol. 63d measured the class as **every call form the grammar admits into a guard** — local, switch-arm, qualified, foreign non-BIF, pipe, instantiation — and all six are refused in `bs_check` beside `_`, `switch` and `raise`, with the callee spelled as written. A foreign call to a BEAM **guard BIF** stays legal, asked of `erl_internal:guard_bif/2`. The one leak filed rather than fixed is an uncalled `private` function's warning at line 0, [ENG-359](https://linear.app/davewil/issue/ENG-359), because whether B# warns on dead private functions is undecided |
| [F42 — the boundary guard on a foreign return](F42-foreign-return-guard.md) | **done 2026-09-11** · [ENG-357](https://linear.app/davewil/issue/ENG-357) — 13 tests in `foreign_guard_tests`, four abstract-code assertions in `foreign_wrapper_tests` and `ffi_tests` moved off the bare-call shape, 798 in the suite, up from 785; no new gate, because no gate reads a program's runtime output — the crash is asserted at the loaded module and through the CLI, the way F19.5's is — and `check-language.sh` compiles the `Guard` block §11 gained; verify.sh green twice from a clean clone | the guard on a **channelled** return — [ticket 74](../../wayfinder/issues/74-a-failed-guard-under-a-declared-channel.md) / [ENG-362](https://linear.app/davewil/issue/ENG-362), raised rather than decided, because `foreign_error` is three exception classes and a wrong-typed value is not one — and the key walk, [ENG-356](https://linear.app/davewil/issue/ENG-356), now unblocked. **The build's finding is that the guard is the type read part by part**: every kind F40 admits is one BIF plus what its part owes, and the one shape that needed care is the fixed field set, which emits presence-and-value per field and never `map_size` (26 §1), so a request map with a dozen extra keys passes |
| [F43 — the key walk over `map<K, V>`](F43-map-key-walk.md) | **done 2026-09-11** · [ENG-356](https://linear.app/davewil/issue/ENG-356) — 18 tests in `map_validate_tests`, 816 in the suite, up from 798; F33's refusal test flipped to a compiles assertion; no new gate, because the ticket's program is a must-compile block `LANGUAGE.md` §4 gained, seen red before the build; verify.sh green twice from a clean clone | nothing new: the pattern form ([ENG-323](https://linear.app/davewil/issue/ENG-323)) and `Map.Get` ([ENG-324](https://linear.app/davewil/issue/ENG-324)) named this walk as their prerequisite and are now unblocked. **The one decision the ticket delegated is the path segment for a map entry**: the key in brackets, spelled as the language writes it — `["views"]`, `[:views]`, `[7]` — and nothing else, because rendering an arbitrary term inside generated code is ticket 16 §4's unwritten mapping (F18 (b)); an entry under a tuple key that fails blames the map. **The build's finding was that a brace map beside a domain is not decided by shape**: a brace clause selects by key set and a domain admits every key set, so `#{X => 1}` fits `{ X: string }`'s pattern while belonging to `map<atom, int>`, and a pattern-first walk would refuse it at `.X`; the two become alternatives blamed at the node under F18's rule, while a record is told apart by `Kind` and keeps its own blame. Taken even where the key types make the pair disjoint, which a compile-time check of the brace keys against `K` could refine — recorded, not done |
| [F44 — a record or type name crosses `using`](F44-type-names-cross-using.md) | **done 2026-09-12** · [ENG-361](https://linear.app/davewil/issue/ENG-361) — 21 tests in `type_import_tests`, 837 in the suite, up from 816; F25.23 flipped from unspellable-across-a-boundary to spells-the-imported-name; no new gate: the ticket's program is `examples/Shop/Billing/`, refused by `check-examples.sh` and marked ERROR by `check-corpus.sh` before the build, green after; verify.sh green twice from a clean clone | a consumer module names a producer's record without the minted-tag hatch, which ticket 73 §Q1 had made the only route. **The build's finding is that no new type node was needed**: the qualified spelling is the ordinary `t_ref` carrying the dotted atom, the environment holds every reachable module's names under `'Mod.Name'`, and every walker over type nodes is untouched. The world gains `types`, `--api` gains a read-only world through `bsc:type_world/2` (the second site, ENG-320), and the unknown-type refusal names the `using` that would supply the name. Left: the qualified spelling in **pattern** position, two grammar productions and no checker change — [ENG-363](https://linear.app/davewil/issue/ENG-363) |
| [F46 — a function as a value](F46-function-as-a-value.md) | **done 2026-09-12** · [ENG-365](https://linear.app/davewil/issue/ENG-365) — 31 tests in `function_value_tests` and one roster pin, 891 in the suite, up from 859; no new gate: the ticket's program is `examples/Shop/Pricing/`, refused by `check-examples.sh` at the `fn(` and marked ERROR by `check-corpus.sh` before the build, green after; five `diagnoses:` blocks and two must-compile blocks in `LANGUAGE.md` §9 seen red on the tree first; verify.sh green twice from a clean clone | ticket 75 — the arrow `fn(T) -> U` as a seventh part of the type algebra, the lambda in C#'s spelling, a name in value position and a call through a bound name, with `List.Map`, `List.Filter` and `List.Fold` taking the fun as an argument. **Two findings the ticket's measurement missed**: the bare-name lambda `n => e` is an ARGUMENT, not an expression, because as an expression it turns every switch-arm guard ending in a name — `x when x > m => 0`, F7's own test — into a lambda; and the maximal extent a polymorphic callee is checked against is variance-aware, since `fn(T) -> U` erased to `fn(term) -> term` refused `Map`'s own recursive call. **Ticket 76 (2026-09-13) reversed the first and found the second unsound alone**: `n => e` is an expression everywhere with the guard parsed below the lambda, and arguments are re-checked under a return-variance solution — **both built 2026-09-13** ([ENG-368](https://linear.app/davewil/issue/ENG-368)): `expr` over `expr_low` at 5 yecc conflicts, two bounds per variable solved by the declared return's variance, and `instantiation_conflict` naming both arguments where a lower bound escapes an upper one, the arguments that need an expectation typed in rounds so a literal beside a lambda still compiles; 18 tests added, 909 in the suite, and `examples/Shop/Discounts/` carrying the new forms through both grammars. Two refusals beyond the four the ticket owes: `ValidateAs<T>` over an arrow (ticket 11) and a lambda in a guard. Left: the arrow in a foreign return is refused, not guarded (18 §2), and two same-arity arrows in a bare union are refused as indiscriminable (ticket 70) |
| [F45 — a polymorphic function signature](F45-polymorphic-signatures.md) | **done 2026-09-12** · [ENG-295](https://linear.app/davewil/issue/ENG-295) — 22 tests in `poly_signature_tests`, 859 in the suite, up from 837; no new gate: the ticket's program is `examples/Shop/Rows/`, refused by `check-examples.sh` and marked ERROR by `check-corpus.sh` before the build, green after; three `diagnoses:` blocks in `LANGUAGE.md` §9 seen red on the tree first; verify.sh green twice from a clean clone | ticket 27 §(c) with ticket 37's algorithm — a variable declared after the function name, solved least per occurrence from the arguments, joined, and substituted into the return, which is what lets 25d's `Prepend` serve every element type. **The build's finding is that the definition site is where opacity earns its keep**: a variable is bound to an atom no source spells bare while the declaration is checked, so `T Id<T>(T x)` cannot return `5`, and to `term` everywhere a caller or the emitter looks, which ticket 37 measured as exact for accept/refuse. Three refusals the owning tickets had already written ship with it — a pattern on a bare variable (27 §2), a variable in no parameter (28 §6), and a codegen obligation over a variable — past ENG-295's priced *no new diagnostic* line. Left: the guard half of 27 §2 — [ENG-366](https://linear.app/davewil/issue/ENG-366) — and the arrow, [ENG-365](https://linear.app/davewil/issue/ENG-365), now unblocked |
| [F47 — the diagnostic term on the wire: `--diagnostics json`](F47-diagnostic-json.md) | **done 2026-09-15** · [ENG-298](https://linear.app/davewil/issue/ENG-298) — 14 tests in `diagnostic_json_tests`, a `json` entry in the batch manifest test and one pin in `api_tests`, 945 in the suite, up from 931; `check-diagnostics.sh` gained check 5, the round trip, and controls 6, 7 and 8 — an encoder that drops a key, one that sends the declared arities as text, one that leaves a string as integers — each seen red first; verify.sh green twice from a clean clone | ticket 23 §5 under the mapping ticket 77 wrote: `bs_diag:json/1` is `json:encode` of the term with its charlists as binaries, published by `bsc --diagnostics json` one object per line, the `--api` answer with it. **The build's finding is an F35 regression the term channel had carried since 2026-09-05**: `bs_api`'s operation map took the lexer's `{Line, Column}` pair whole under `line`, because F35's split lives at `descriptor/2`'s exit and the query mode builds its maps itself. Every `~0p` reader tolerated it and F17's test matched neither key; `json:encode` refused the tuple, which is the first consumer that could. Split now, both halves pinned. **The review's finding was the first cut's list rule**: "a non-empty list of integers is text" sent `declared => [2, 3]` as two control characters, under two tags no residual fixture reaches; the JSON channel needs one fact the term does not carry, which lists are text, and it is a per-tag roster in `bs_diag` now, with `bin/fixtures/wire/` reaching both tags. Left: `ToJson<T>` over a B# value, [ENG-375](https://linear.app/davewil/issue/ENG-375) |
| [F48 — the AST as a B# value: `bs_front` and the syntax module](F48-ast-as-a-value.md) | **not started** · [ENG-376](https://linear.app/davewil/issue/ENG-376) — raised 2026-09-15 by ticket 100's resolution | ticket 100: the AST is a B# value obtained from the Erlang front end through a `using :bs_front` declaration (F41) and established with `ValidateAs<Expr>` at the boundary; no parser in B# is owed, and the checker, lowering and emit stay Erlang. `bs_front` converts the parser's node kinds (53 at 057fec6) to the tuple shapes a B# `Syntax` module declares, shipped as an example with an analyzer beside it, and `check-syntax.sh` keeps the grammar and the declaration in agreement. The formatter waits on binary construction in expression position, 25e's wall |
| [F49 — `ValidationError` as a record](F49-validation-error-record.md) | **done 2026-09-15** · [ENG-379](https://linear.app/davewil/issue/ENG-379) — 6 tests in `validation_error_record_tests`, 36 assertions in `validate_as_tests` and `map_validate_tests` moved to the record; new gate `check-validation-error-record.sh`, seen red on the tree first, with three stubs in its `--self-test` | ticket 79: the compiler-known record `{ Path: list<string>, Expected: string }`, tagged with no module, at the three sites the ticket named — the stratum entry, the validator's `error_expr/1`, and construction reading its tag through `record_tag/2`. **The build's findings**: the ticket wrote the tag `:ValidationError`, which does not lex, because the bare atom sigil takes a lowercase name — source and output write `:'ValidationError'`, the atom the ticket decided; and construction of a record imported through `using` had minted the consuming module's tag since F44, which reading the tag from the resolved type repairs (F49.8). Left: `found` (fog); construction over an untagged map alias, accepted and minting a tag the type does not declare, [ENG-381](https://linear.app/davewil/issue/ENG-381); and `ToJson<T>`, [ENG-375](https://linear.app/davewil/issue/ENG-375), now unblocked |
| [F50 — `ToJson<T>`, a value on the wire](F50-to-json.md) | **done 2026-09-15** · [ENG-375](https://linear.app/davewil/issue/ENG-375) — 18 tests in `to_json_tests` and one in `api_tests`, 972 in the suite, up from 953; new gate `check-to-json.sh`, seen red on the tree first, with four stubs in its `--self-test`; verify.sh 43/43 twice from a clean clone | ticket 77: the wire form is the platform's, and the obligation refuses at the declaration what `json:encode` refuses at run time — a tuple at any depth, an arrow, `binary` whole, `term` — naming the member and the path to it. **The build's findings**: `--api` answered for a module whose body a compile refuses, measured on `ValidateAs<fn(int) -> int>` before the build, so the walk runs from the declaration pass and `exports_of/2` calls it too — the two older refusals with that gap stay [ENG-371](https://linear.app/davewil/issue/ENG-371); and an object's key order is the VM's atom-creation order, not the declaration's, so ticket 77's mapping row carries a dated correction and every test compares the decoded value. The guard the site owes (18 §1(c), 26 §4) is the validator `ValidateAs<T>` generates, so an undeclared field crashes rather than going out. Left: the decode direction, [ENG-373](https://linear.app/davewil/issue/ENG-373); exemplar 25a, whose `Response` body is `(int, term)` and which the mapping does not admit |
| [F51 — `float`, the eighth part](F51-float.md) | **done 2026-09-16** · [ENG-378](https://linear.app/davewil/issue/ENG-378) — 36 tests in `float_tests`, 1008 in the suite, up from 972; new gate `check-float.sh`, seen red on the tree first, with four stubs in its `--self-test`; `examples/Stats` and two roster rows; verify.sh green twice from a clean clone, the evidence dated at the end of the F-file | tickets 69, 80 and 81: `float` is the BEAM's float, a part beside `int` and not inside it, written as C# writes it; nothing flows between the parts, so `0` under a `float` signature and a `float` beside an `int` at an operator are refused, the second naming the conversion `Float.FromInt(n)`, a reserved entry written at the site as `erlang:float/1`; `/` lowers to `div` between two ints and to the BEAM's `/` between two floats, decided per site by the checker. **The build's findings**: the atom part's set operations compare with `==`, under which `0.0` and `-0.0` are one value while a head tells them apart, so the float part has its own; unary minus can no longer desugar to `0 - e`, which is a mixed pair, so it is a node; a guard is never typed, so the mixed pair in one is asked separately and against the domain BEFORE the guard narrows it, where an int reading had already emptied the float; and the zero head lowers to `+0.0`, which is what the platform matches and what `erl_lint` does not warn on. **The review's finding was `%` over two floats**: the first cut typed it `int` and let `rem` crash; it is refused now and the remainder over floats is [ENG-385](https://linear.app/davewil/issue/ENG-385). Left: `Int.FromFloat` (81, undecided); float intervals in the algebra, so a float guard credits nothing; a float refinement, refused as opaque; the runner still says `function_clause` for a float reaching an `int` parameter |
| [F52 — the boundary guard on a channelled foreign return](F52-channelled-foreign-return-guard.md) | **done 2026-09-19** · [ENG-390](https://linear.app/davewil/issue/ENG-390) — 3 tests in `foreign_guard_tests` (F52.1–F52.3), 1011 in the suite, up from 1008; no new gate, because no gate reads a program's runtime output — the limit F42 recorded — so the crash is asserted at the loaded module and through the CLI, and `check-language.sh` compiles the `Reader` block §11 gained; verify.sh green twice from a clean clone | ticket 74: a refused boundary guard **crashes, channel or no channel**. F42 shipped the unchannelled guard and left this arm unbuilt because 18 §1 rule C does not reach it — rule C guarantees *"outcome 1-or-2, never outcome 3"* and a channelled value is visible either way — so the answer came from prior art, and both tiers gave the same one: OTP's `erpc` separates a mechanism's own failure from the callee's by the reason's shape, .NET by subtyping (`catch (ExternalException)` takes `SEHException` and not `MarshalDirectiveException`, measured on SDK 9.0.306). In B# the F19 wrapper **is** that catch, so the guard wraps the wrapper and the refusal never enters the channel. Delta: one clause in `bs_emit`, reusing `return_guard/3` unchanged. **The build's findings**: three abstract-code assertions in `foreign_wrapper_tests` read the wrapper off the body's outermost node, which is now the guard's `case` for a channelled call too — so that read no longer separates a channelled call from an unchannelled one, and the header now names the behavioural tests that do; and the suite could not run on macOS at all until a stray gitignored `Json.beam` was removed from `compiler/`, [ENG-391](https://linear.app/davewil/issue/ENG-391) |
| [F53 — the numeric-union mixed pair, and the type prefix that takes it apart](F53-numeric-union-dispatch.md) | **done 2026-09-19** · [ENG-394](https://linear.app/davewil/issue/ENG-394) — 21 tests in `type_prefix_tests`, 1033 in the suite, up from 1011; new gate `check-advice-compiles.sh`, seen red on the tree first, with six fabricated advices in its `--self-test`; `examples/Ledger`, one roster row and the tour section it obliges; verify.sh green twice from a clean clone, the evidence dated at the end of the F-file | tickets 83 and 84, which **ship together because neither is usable alone**: a union whose parts are all numeric is the mixed pair wherever one part would be, so `a * 100` over an `int | float` is refused — it used to compile, type as `int`, publish `int Owed(int | float)` through `--api` and return `-250.0` — and the only advice that refusal can give is "dispatch the parts", a form that did not parse. So the clause head gained ticket 55's type prefix over a **part**: `Post(float a)`, a pattern and not a guard, credited for exhaustiveness, closing `int \| float` with no catch-all. The reach is ticket 09 §4's criterion read at its *separating* half — one BEAM test must decide the type — so `atom \| int` dispatches and `list<int> \| list<binary>` is refused in `map<K, V>`'s own words. Measured at **zero yecc conflicts added over a baseline of 5**, 55f's zero being stale since F46. **The build's findings**: the refusal is raised inside `pattern_type/3`, which is where a clause head and a switch arm both ask, so F51's dead-arm trap is closed by construction rather than by a second call site; `mixed_pair/1` had to learn the new tag or the body would refuse while the guard compiled, which is the defect ticket 83 named, surviving its own fix; and the open question ticket 84 left **cannot be spelled** — a refinement is a named type, type names are PascalCase, and the part prefix is lowercase-only — which sharpened it into [ticket 85](../../wayfinder/issues/85-which-names-may-wear-the-type-prefix.md) / [ENG-395](https://linear.app/davewil/issue/ENG-395). Left: which names may wear the prefix; `term x`, refused for spanning every part; a numeric union with a non-numeric part, scoped out by 83 |
| [F54 — `ToExistingAtom`: a string to an atom the VM already has](F54-to-existing-atom.md) | **done 2026-09-21** · [ENG-294](https://linear.app/davewil/issue/ENG-294), closing it — 19 tests in `to_existing_atom_tests`, 1050 in the suite, up from 1033; no new gate: `check-status-claims.sh` gained the ledger row and `check-language.sh` a must-compile block and a `diagnoses:` block, seen red on the tree first; `examples/Names`, one roster row and the tour section it obliges; verify.sh green twice from a clean clone, the evidence dated at the end of the F-file | tickets 10 §4 and 67: the interop escape, the one obligation that **asks the atom table** — Erlang's long, safe spelling with its `badarg` caught, so a run-time string still cannot grow the table — returning `result<atom, string>` because `option<atom>` collapses (15 §1) and the failure has to carry which name. Written **bare**, `ToExistingAtom(name)`, as tickets 10, 18 and 67's own programs spell it: the result is fixed, so there is no `T`; the name stays in 28's closed set and the bracket is refused as the construct's wrong shape, with a sentence of its own since the shared one advises the refused form. The argument is a `string`, not a `binary`, because the name comes back as the reason and invalid UTF-8 would fail as `badarg` indistinguishably. A user function under the name is refused at both declaration passes. **The build's findings**: an in-process test cannot see whether the emitted module carries an atom, because the compiler interns everything the source spells, so one test spawns a VM that only loads the beam — and that VM found ticket 10 §6.2's chunk obligation unbuilt: an atom only a type names is absent, `ToExistingAtom` refuses a member the type declares, and the two mechanisms that would discharge it each change the module's surface, [ENG-397](https://linear.app/davewil/issue/ENG-397); `bs_diag`'s hand-written obligation roster named three names for six days after F50 made it four; and a test module named `Peer` killed the spawned VM at boot by shadowing OTP's `peer` on a case-insensitive disk. Left: ~~ENG-397~~ built as F55 the same day; `obligation_unbuilt`, dead until a fifth obligation; ticket 65 for module names that shadow OTP's |
| [F55 — every type-position atom in the chunk](F55-type-atoms-in-the-chunk.md) | **done 2026-09-21** · [ENG-397](https://linear.app/davewil/issue/ENG-397), closing it — 4 tests in `to_existing_atom_tests`, one in `repl_tests`, one in `cli_tests`; the first seen red on the tree before the emitter changed, the withdrawn F54 test put back; five older tests re-pointed; no new gate, since only a fresh VM can see the property and the suite spawns one; verify.sh green twice from a clean clone of `35dccac`, the evidence dated at the end of the F-file | ticket 10 §6.2's obligation, decided 2026-08-12 and undischarged until [ticket 87](../../wayfinder/issues/87-an-export-the-author-did-not-write.md) chose the mechanism: every emitted module exports `'bs@type_atoms'/0`, a sorted literal of the atoms its type positions name — every parameter and return after expansion, so an imported type's members reach the importing module's chunk, plus every type it declares, keys included and a parametric alias walked under the opaque binding — and an exported body is always emitted, so the loader interns them. Not `-on_load`: `code:atomic_load` refuses it, and it kept the atoms only while the optimizer declined to fold the touching call. **The build's findings**: `beam_lib`'s atom chunk, the inspector ticket 10 and ENG-397 both used, reports *absent* for every mechanism including the two that work, so the only honest test is a VM that never compiled the module; two readers of `module_info(exports)`, the runner and the REPL banner, had to learn that `bs@` is the compiler's; and `/code-review` found the first walk skipping map keys and parametric aliases, where erasing a variable to `term` absorbs the alias's own literals and the opaque binding does not. Left: ticket 65, which gains the `bs@` export prefix as one entry |
| [F56 — a string pattern's tail after string-literal segments is a `string`](F56-string-tail-after-literals.md) | **done 2026-09-24** · [ENG-403](https://linear.app/davewil/issue/ENG-403), closing it — 8 tests in `binary_tests`, 1064 in the suite; `check-language.sh` gained a must-compile block, seen red on the tree first | exemplar **25f**, whose only error this was: the first of ticket 25's exemplars the compiler builds and runs unmodified. Tickets 30 and 20 §4 already had the fact — a literal is whole UTF-8 characters, so the rest of a valid string is valid — and `seg_type(rest)` never asked the subject |
| [F57 — the brace expression `{ Key = value }` builds a field set](F57-brace-expression.md) | **done 2026-10-04** · [ENG-408](https://linear.app/davewil/issue/ENG-408) — 10 tests in `map_construction_tests`, 1074 in the suite; two LANGUAGE.md blocks seen red first; tree-sitter `map_construction` | exemplar **25a**'s front wall: its five files parse for the first time, and the wall moves to the missing `module` line. Ticket 48 found bare braces at two of three levels and ticket 78 Q7 decided the third. The value is a plain map with no `Kind`, typed as the exact field set its values give, so the existing check sites do the rest; a repeated key is `duplicate_field`. The string-key half waits on ENG-405 |
| [F58 — a field-set key may be a string literal: `{ "input_tokens": int }`](F58-string-keys.md) | **done 2026-10-04** · [ENG-405](https://linear.app/davewil/issue/ENG-405) — 12 tests in `string_key_tests`, 1086 in the suite; a LANGUAGE.md §10 block seen red first; tree-sitter takes string keys | ticket 78 Q2: a field's wire name lives in a structural type whose keys are the wire's strings, so `json:decode`'s output validates as it stands. A string key is a binary in term and type and never meets a name key; records keep name fields and refuse a string one at the parse. Also finishes ENG-408's string-key brace. Specs widen string keys to `binary() => any()`. 25f's decoder still waits on ENG-406 and ENG-407 |
| [F59 — a trailing `..` makes a field-set type open](F59-open-field-sets.md) | **done 2026-10-04** · [ENG-406](https://linear.app/davewil/issue/ENG-406) — 9 tests in `open_field_set_tests`, 1095 in the suite; a LANGUAGE.md §10 block seen red first; tree-sitter takes the marker | ticket 78 Q3: a wire type names the keys it needs and admits others, so OpenRouter's reply validates unchanged. Exact by default; exact is a subtype of open; `ToJson` refuses an open member (`open_map`). The algebra, validator and spec already had open members, so the change is the surface, two walkers and a message. Also fixes F58's `W.<<"a">>` path. 25f's decoder now waits only on ENG-407 |
| [F60 — `Down` and `Exit` as named views of their tuples; `pid`, `reference`, `port` as types](F60-down-and-exit.md) | **done 2026-10-04** · [ENG-416](https://linear.app/davewil/issue/ENG-416) — 14 tests in `down_view_tests`, 1118 in the suite; a LANGUAGE.md §13 block seen red first | exemplar **25g**'s only wall: it compiles and runs as written, the second exemplar to. Ticket 88 decided `Down { Ref, Type, Object, Reason }` as a named view of the BEAM tuple, `Exit { Pid, Reason }` beside it, and three opaque types. The algebra gained one part, `opaques`, and no view kind: a view is its tuple, and the names live in the pattern walk, the projection (a `vproj` note, as `fdiv`), and the printers. A four-element DOWN clause is a `vacuous_clause` warning, as any such clause is |
| [F61 — `ValidateAs` reads an absent key at an `option<T>` field as `:nothing`](F61-absent-option-key.md) | **done 2026-10-04** · [ENG-409](https://linear.app/davewil/issue/ENG-409) — 19 tests in `absent_option_tests`, 1146 in the suite; `check-absent-option.sh` seen red on master | 26 §4's boundary half, reaching wire types by ticket 78 Q8: TypeSafe's reply with no `id` validates as `"id" => :nothing`, at any depth; `null` stays `:null`, and an `atom` field is not an option. Validators return their children's values, rebuilt, only where a fill can be reached; `ToJson` converts nothing |
| [F62 — A standard operation is a row over OTP's own function](F62-standard-signature-table.md) | **done 2026-10-04** · [ENG-452](https://linear.app/davewil/issue/ENG-452) — 13 tests in `reserved_qualifier_tests`; `check-reserved-qualifiers.sh` P2 rewritten and seen red on master | Ticket 96 Q1: `{Qualifier, Name, Arity}` → signature → OTP target, in `bs_check:standard_table/0`. F32's six (`Sum`, `Length`, `Reverse`, `Map`, `Filter`, `Fold`) lower to `lists`/`erlang` at the site, and `List.Sort` and `List.FoldRight` (`lists:foldr`) are the first new rows. `lists:foldl` calls its fun `(elem, acc)`, the reverse of B#'s, so `Fold` goes through a generated flip. `Term.Compare` stays generated. The gate now wants `lists` and refuses any reserved qualifier's module |
| [F63 — The clause block: a function's clauses in braces after its signature](F63-clause-block.md) | **done 2026-09-29** · [ENG-550](https://linear.app/davewil/issue/ENG-550) — 13 tests in `clause_block_tests`, all through `bsc`; two `check-language.sh` blocks in §2 seen red first | Ticket 110: `public atom Direction(Message m) { (Hello h) -> :hands, (Task t) -> :brain }` is the named form with the name written once, comma-separated as `switch` arms are. The parser expands it into the same declarations, so BEAM, exhaustiveness and `--api` match the named form; a named clause beside a block is `clause_outside_block`, and head-printing diagnostics print arms, `(Stop s) -> ...` |
| [F64 — `implements Enumerable<int> for Node { … }`: a record's own module implements a protocol](F64-implements.md) | **done 2026-09-28** · [ENG-458](https://linear.app/davewil/issue/ENG-458) — 27 tests in `implements_tests`, all through `bsc`; two `check-language.sh` blocks in §6 seen red first | Tickets 99 and 91 Q2: an `implements` block holds an operation's clauses and the compiler-known protocol supplies the signature; it lives in the record's own module, is exported as `'bs@Enumerable@Reduce@Node'/3`, and `Enumerable.Reduce(v, …)` calls it directly, or by the tag over a union. Also fixes a recursive record naming a type-prefix pattern. `Enum` over it is ENG-566 |
| [F65 — list comprehensions: `[r for Receipt r in cs]`](F65-comprehensions.md) | **done 2026-09-29** · [ENG-571](https://linear.app/davewil/issue/ENG-571) — 21 tests in `comprehension_tests`, all through `bsc`; two `check-language.sh` blocks in §8, one PROMOTED from `not-yet` and one seen red. **Amended 2026-09-29** ([ENG-572](https://linear.app/davewil/issue/ENG-572)): a `when` narrows the generator before it — 28 tests, and a third §8 block seen red first | Ticket 114: a comprehension builds a list, each generator's pattern narrowing the element type and skipping what it refuses, so collecting one member of a union from a list is one line, not a fold with a `switch` |
| [F66 — template strings: `$"Order {o.Id} for {o.Customer}"`](F66-template-strings.md) | **done 2026-10-04** · [ENG-562](https://linear.app/davewil/issue/ENG-562) — 22 tests in `template_tests`, all through `bsc`; four `check-language.sh` blocks in §4, all seen red first | Ticket 112 A2 and A3: a template is one binary construction, each hole printed by the part its type names — `string`, `int`, `float` or an atom type — and anything else refused, so B# builds a string where the reader sees its shape. Unblocks ENG-551's `+` refusal and ENG-565's `Formattable` hole |
| [F67 — an arithmetic operand with no numeric part is refused](F67-non-numeric-operand.md) | **done 2026-09-30** · [ENG-551](https://linear.app/davewil/issue/ENG-551), closing it — 25 tests in `non_numeric_operand_tests`, all through `bsc`; `check-advice-compiles.sh` gained a template half and a `diagnoses:` block went into LANGUAGE.md §4, both seen red first | Ticket 112 A4: `+ - * / %` refuse an operand that meets neither `int` nor `float` (`non_numeric_operand`), in bodies and at all three guard sites, where the BEAM would raise `badarith` or a guard would be silently false. Signalbox's `id.Lab + "/" + id.Model` is refused at its first `+`, and the advice is the whole chain as one template, `$"{id.Lab}/{id.Model}/{id.Harness}"`, which the gate pastes back and runs. Arithmetic over an uninhabited operand is now uninhabited, so a refusal below an operator no longer reappears as a return mismatch |
| [F68 — a string literal is a type: `{ "type": "ping", .. }`](F68-string-literal-types.md) | **done** — built 2026-10-08 and 2026-10-09, closed by David 2026-10-21 · [ENG-407](https://linear.app/davewil/issue/ENG-407) — 17 tests in `string_literal_type_tests`; four `check-language.sh` blocks in §10; tree-sitter takes a string in type position; runs as `examples/Stream` | ticket 78 Q5: a string literal is the one string it spells, so a union of wire types tagged by `"type"` is covered without `_`, `ValidateAs` compares the value with the literal, and a brace builds a tagged member. `string` stays open. [Ticket 117](../../wayfinder/issues/117-a-literal-tagged-field-set-and-the-catch-all.md): a field set closes on its literal tag, so `_` over leftover tagged members is refused naming them |
| [F69 — `FromJson<T>`: JSON text to a wire value](F69-from-json.md) | **done** — built 2026-10-09, closed by David the same day on three of four clauses (ticket 78 Q14; the fourth is [ENG-612](https://linear.app/davewil/issue/ENG-612)) · [ENG-410](https://linear.app/davewil/issue/ENG-410) — 20 tests in `from_json_tests`; `check-from-json.sh` seen red on master; two `check-language.sh` blocks in §10; runs as `examples/Stream` | ticket 78 Q10: the platform's decoder, then `ValidateAs<T>`, with text that is not JSON a `ValidationError` expecting `"JSON"` and a type holding a record refused. The reply side of exemplar 25f is rewritten on it: `decode.bs` is 20 lines where it was 101. The request side is not, and `Json` and `using :json` stay for it ([ENG-609](https://linear.app/davewil/issue/ENG-609), [ENG-454](https://linear.app/davewil/issue/ENG-454)) |
| [F70 — `ValidationError` says why: `Reason`, and a key blamed at its own path](F70-validation-reason.md) | **done** — built 2026-10-09, closed by David 2026-10-11 · [ENG-615](https://linear.app/davewil/issue/ENG-615) — 30 tests in `validation_reason_tests`; `check-validation-reason.sh` seen red on master | ticket 78 Q16, Q12, Q21 and Q24: the record gains `Reason`, one of five atoms a clause head covers; an absent required key is `:missing` at that key and a key an exact type does not name is `:unknown_key` at that key, under `ValidateAs`, `FromJson` and `ToJson`'s guard alike. Exemplar 25f's malformed reply now names `"model"`. Key order stands in for Q12's declaration order, which a type does not carry |
| [F71 — `FromJson` refuses a repeated key, and text after the value](F71-duplicate-key.md) | **done** — built 2026-10-09, closed by David 2026-10-11 · [ENG-617](https://linear.app/davewil/issue/ENG-617) — 18 tests in `duplicate_key_tests`; `check-duplicate-key.sh` seen red on master | ticket 78 Q15 and Q20: `{"a":1,"a":"x"}` returned `{ "a" = 1 }` with the second value never validated; it is now `Path = []`, `Expected = "\"a\" once"`, `Reason = :duplicate_key`, at any depth, with no way to accept it. The decode is `json:decode/3` with a finish that refuses an object whose map is smaller than its pairs. Exemplar 25f refuses a reply naming `"model"` twice |
| [F72 — a union tagged by a string-literal key is validated by that key first](F72-tagged-union.md) | **done** — built 2026-10-10, closed by David 2026-10-11 · [ENG-618](https://linear.app/davewil/issue/ENG-618) — 21 tests in `tagged_union_tests`; `check-tagged-union.sh` seen red on master | ticket 78 Q19 and Q22: where a union's map members share a key of string literals no two of them hold, a map is handed to the member its tag names, so a wrong value is blamed at its own path where it was the whole union at the union's. An unknown tag is `:mismatch` at the tag expecting the tags, and an absent one `:missing` there. Exemplar 25f names the answer and its `"type"` when a reply's answer is of a kind it does not know |
| [F73 — under `FromJson`, a `float` position reads a JSON integer](F73-float-reads-integer.md) | **done** — built 2026-10-10, closed by David 2026-10-11 · [ENG-616](https://linear.app/davewil/issue/ENG-616) — 16 tests in `float_reads_integer_tests`; `check-float-reads-integer.sh` seen red on master | ticket 78 Q18: JavaScript writes `1.0` as `1`, so a `float` field read `0.5` and refused `1`. Under `FromJson` an integer at a position holding floats is now the float equal to it, at any depth; one no float equals is refused, an `int` position still refuses `1.0`, `int \| float` still returns the integer, and `ValidateAs` over a term is unchanged. Exemplar 25f's answers say `float` and its `Widen` is deleted |
| [F74 — `FromJson<T>` takes a `binary`](F74-from-json-binary.md) | **done** — built 2026-10-11, closed by David 2026-10-11 · [ENG-611](https://linear.app/davewil/issue/ENG-611) — 14 tests in `from_json_binary_tests`; `check-from-json-binary.sh` seen red on master | ticket 78 Q13 and Q23: an HTTP body is a `binary`, and `FromJson` took a `string`, so a body was validated as a string and then decoded. The argument is now a `binary`; a `string` still goes in, and bytes that are not UTF-8 are `:not_json` like any text that is not JSON. Exemplar 25f's `Parse` drops its `ValidateAs<string>` stage |
| [F75 — `List` and `Map` rows over `lists` and `maps`](F75-list-and-map-rows.md) | **closed 2026-10-25** · [ENG-454](https://linear.app/davewil/issue/ENG-454) **in part** — 44 tests in `standard_rows_tests`; `check-reserved-qualifiers.sh` P8 seen red on master | ticket 96 Q1, Q2, Q5 and ticket 118: twenty rows (`List.Seq`, `Concat`, `Zip`, `Flatten`, `Insert`, `Contains`, `Delete`, `Duplicate`; `Map.FromList`, `ToList`, `Put`, `Remove`, `Update`, `Has`, `Keys`, `Values`, `Size`, `Merge`, `Take`, `Drop`), Elixir's behaviour each time, collection first. A signature is B# source typed as a polymorphic call, `Flatten`'s return computed by opening every list member. A variable under `map<K, V>` is solved rather than erased, for a user's signature too. A sought value the collection cannot hold is refused. 25f's `using :maps` block is gone and 25g's keeps `find`. Left: the pairs (ENG-324) |
| [F76 — `String.Split` and `String.Replace`, over OTP's `string`](F76-string-rows.md) | **built 2026-12-03**, not closed · [ENG-455](https://linear.app/davewil/issue/ENG-455) **in part** — 24 tests in `string_rows_tests`; `check-reserved-qualifiers.sh`'s per-qualifier probes seen red on master, and red again on `5011d33` before `Replace` went in | ticket 96 Q1, Q2 and Q6: two rows of ENG-455's thirteen. `Split` is `string:split/3` with `all` as Q1 wrote it. `Replace` is a generated function over `string:replace/4` with `all`, joining the pieces OTP answers into one `string`; it was held back until [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md) decided that it replaces every occurrence. Every argument is a `string`, and the answer is one or a list of them. `String` is reserved on `List`'s terms. Left: the other eleven rows |
| [F77 — `Int.FromString`, the plain form](F77-int-from-string.md) | **built 2026-12-03**, not closed · [ENG-462](https://linear.app/davewil/issue/ENG-462) **in part** — 17 tests in `int_rows_tests`, 14 of the first 16 red on `03fddb6`; `check-reserved-qualifiers.sh` judges `Int` and reads what a failed conversion prints, seen red on `03fddb6` | ticket 97 Q1 and Q2, ticket 123, ticket 96 Q6: one form of one of ENG-462's rows. `Int.FromString` is a generated function over `binary_to_integer/1` that catches OTP's bare `badarg` and raises `(:badarg, text)`, so `bsc` prints `crashed: badarg "1x"`. Its text is a `string`. `Int` is reserved on `List`'s terms. Left: `Int.?FromString`, which waits on the `?` marker, and the other conversion rows |
| [F78 — `Enum.SortBy` over a list](F78-enum-sort-by.md) | **built 2026-12-03**, not closed · [ENG-453](https://linear.app/davewil/issue/ENG-453) **in part** — 24 tests in `enum_rows_tests`, 20 red on `2528d7d`; `check-reserved-qualifiers.sh` judges `Enum` and reads what an argument of two kinds prints, seen red on `2528d7d` | ticket 124, ticket 96 Q5 and Q6: one row of ENG-453's roster. `Enum.SortBy` is a generated Schwartzian transform over `lists:keysort/2`, evaluating the key once per element while keeping equal keys in order. An argument that may be a list or a map is refused, naming both. `Enum` is reserved on `List`'s terms. Left: every row over a `map`, with the kind in the table's key that the second kind needs, and the rest of the roster |
| [F79 — `File.Read`](F79-file-read.md) | **built 2026-12-03**, not closed · [ENG-1128](https://linear.app/davewil/issue/ENG-1128) — 18 tests in `file_rows_tests`, 16 red on `28182d1`; `check-reserved-qualifiers.sh` judges `File` and reads what a file that is not there prints, seen red on `28182d1` | ticket 120, ticket 127, ticket 96 Q6: `File.Read(string path)` is a generated function over `file:read_file/1` that answers the file's bytes as a `binary`. A file that cannot be read raises `(reason, path)`, so `bsc` prints `crashed: enoent "/no/such.txt"`. No `File` written in B# ships. `File` is reserved on `List`'s terms. Not asked: `File.?Read` and `File.Write` |
| [F83 — `set<T>`, `Set.FromList` and `Set.Has`](F83-a-set.md) | **built 2026-12-05**, not closed · [ENG-1132](https://linear.app/davewil/issue/ENG-1132) — 18 tests in `set_tests`, 17 red on `e031564`; `check-reserved-qualifiers.sh` judges `Set` and reads what a set is called in a diagnostic | ticket 128: `set<T>` is a prelude alias for `map<T, list<none>>`, the map OTP's `sets` builds. `Set.FromList` is a function written into the calling module around `maps:from_keys/2`, and `Set.Has` is `maps:is_key/2`, since Dialyzer refuses a spec that says map beside a call into `sets`; `Set` is reserved. A diagnostic names the type `set<T>`. Left: the rest of the roster, a literal, and ranging over a set's elements |
| [F84 — `Set.Size`, `Set.ToList`, and `Set.Union`](F84-set-size-union-and-to-list.md) | **built 2026-12-06**, not closed · [ENG-1145](https://linear.app/davewil/issue/ENG-1145) — 6 tests added to `set_tests` (all 6 red before implementation); `check-reserved-qualifiers.sh` exercises `Set.Size`, `Set.ToList`, and `Set.Union` in `judge_set` | ticket 130: `Set.Size` (`erlang:map_size/1`), `Set.ToList` (`maps:keys/1`), and `Set.Union` (`maps:merge/2`) over `set<T>`, refusing a general map and staying off OTP's opaque `sets` module for Dialyzer. Left: intersection, difference, add/remove one element, a literal, and ranging over a set's elements |
| [F85 — a guard may use `Set.Has`, `Map.Has`, `Set.Size`, `Map.Size` and `List.Length`](F85-a-standard-operation-in-a-guard.md) | **built 2026-12-06**, not closed · [ENG-1153](https://linear.app/davewil/issue/ENG-1153) — `guard_row_tests`: 11 tests and 6 tables (7 red before implementation; the nested refusals, arities, guard-BIF, never-found and reported-once cases red before their fixes); `check-guard-calls.sh` gains P9–P18 and ten self-test defects | ticket 132: the five standard operations that compile to a BEAM guard function are admitted in a clause guard, a switch-arm guard and a comprehension's `when`, typed there, and their arguments are walked as guards; `Has` emits `erlang:is_map_key/2`. Left: `Map.Get` in a guard |
| [F86 — a test is a declaration, and `assert` is its one assertion](F86-a-test-is-a-declaration.md) | **built 2026-12-07**, not closed · [ENG-1159](https://linear.app/davewil/issue/ENG-1159) — `test_declaration_tests`: 34 tests (33 seen red, one control); `check-test-declarations.sh` P1–P8 and six self-test defects | ticket 133: `test "name" ->` emits an exported `'name_test'/0`; `assert a == b`, `assert e` and `assert e raises p`, legal only in a test, raise EUnit's own terms with the B# source as the expression. Left: an `assert var` bind that may fail, `bsc test` |
| [F87 — a signature that carries its body](F87-a-signature-that-carries-its-body.md) | **built 2026-12-08**, not closed · [ENG-1161](https://linear.app/davewil/issue/ENG-1161) — 27 tests in `signature_body_tests`, 11 red before the build, 3 more before the cold review's fixes, 4 written green at the landing review to pin what it found unpinned, and 2 red and 1 written green at the review after the rebase; 24 are red against the compiler without the feature and 3 are controls; `check-language.sh` gained a must-compile block and two `diagnoses:` blocks in §2, all three seen red first; the tree-sitter grammar takes the form; `examples/Signalbox/signalbox.bs` carries it, with its roster and tour rows | ticket 134: a signature followed by `->` and a body is the whole of a one-clause function, its parameter names the clause's bindings; a named clause beside it and a parameter with no name are refused. Left: whether a block becomes the preferred form for two or more clauses |
| [F88 — `List.First` and `List.Last`, each a pair](F88-list-first-and-last.md) | **built 2026-12-09**, not closed · [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part** — 15 tests in `list_first_last_tests`, all 15 red before the rows; `check-reserved-qualifiers.sh` P13 to P15, with six red cases in its self-test | tickets 96 Q3, 108 and 138: `List.First` is `erlang:hd/1` and `List.Last` is `lists:last/1`, each crashing on `[]` with OTP's own crash; `List.?First` and `List.?Last` are written into the calling module and are an `option<T>`, so two arms close a switch over either. Left: `At`, `Max`, `Min` and `Find`, whose qualifier is ticket 138's open question, and `Map.Find`, `Map.Update/3` |
| [F89 — `Enum.At`, `Max`, `Min`, `MaxBy`, `MinBy` and `Find`, each a pair](F89-enum-pairs.md) | **built 2026-12-09**, not closed · [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part** — 16 tests in `enum_pairs_tests`; `check-reserved-qualifiers.sh` P16 to P18, with six red cases in its self-test | tickets 96 Q3, 108 and 138: twelve rows under `Enum`, over lists. `Max` and `Min` are `lists:max/1` and `lists:min/1`; the rest and every `?` form are written into the calling module. Each plain form crashes with `function_clause` where nothing answers, and each `?` form is an `option<T>`. `At` counts from 0 and a negative index from the end; `MaxBy` and `MinBy` keep the first of equal keys. Each is refused under `List`. `check-status-claims.sh`'s control moves to `Map.Update/3`. Left: `Map.Find`, `Map.Update/3`, the six over a map; ticket 139 decided the first of equal keys wins, as built |
| [F90 — `heap<E, P>`, `Heap.FromList`, `Heap.Put` and the `Pop` pair](F90-a-heap.md) | **built 2026-12-12**, not closed · [ENG-1249](https://linear.app/davewil/issue/ENG-1249) — tests in `heap_tests`, red before implementation; `check-reserved-qualifiers.sh` judges `Heap`; `spec-check.sh` reads `examples/Retries` under Dialyzer | tickets 142 and 143: `heap<E, P>` is a prelude alias for `(int, Tree<(P, E)>)`, the tuple OTP's `gb_sets` builds over `(priority, element)` pairs, its tree a hidden recursive alias. Four rows written into the calling module, each reaching `gb_sets` through a literal `erlang:apply/3` that `erlc` folds into the direct call, so Dialyzer never meets the opaque `gb_sets:set()`. The rows are typed by hand, because F45 erases a type variable under a recursive alias. A diagnostic, a proposed clause and the foreign-return refusal name `heap<E, P>`. AoC Day 12 moved onto it. Left: a size, a peek, a walk, the largest; a function generic over a heap's types |
| [F92 — a guard and its exact opposite cover every case](F92-an-opposite-guard-pair.md) | **built 2026-12-17**, not closed · [ENG-1179](https://linear.app/davewil/issue/ENG-1179) — 15 tests in `guard_pair_tests` and one in `body_check_tests`; new gate `check-guard-pair.sh`, seen red on the tree first, with eight defects in its `--self-test` | ticket 137: two clauses with the same head whose guards are one comparison and its opposite over the same two operands, each a bound name or a literal, and an int name wherever one is ordered against an int literal, count as one clause with no guard. The credit lands on the later clause and only on its certain set, so no emitted code changes. Two older tests that pinned "a guard credits nothing" over this exact shape were rewritten to keep what is still true. The cold review found two holes in the first cut, a list head written differently and an ordering the emitter kind-tests; both are refused now. Left: switch arms (ticket 137 Q2) and swapped operands (Q3) |
| [F82 — `Enum.Map` over a list and over a map, and `Enum.Sum`](F82-enum-map-over-a-list-and-a-map.md) | **built 2026-12-05**, not closed · [ENG-453](https://linear.app/davewil/issue/ENG-453) **in part** — 26 tests in `enum_map_tests`, 22 of the first 23 red on `52b6e81`; `check-reserved-qualifiers.sh` reads what one `Enum.Map` over a map and then a list prints | tickets 129 and 96 Q5: `Enum`'s rows are keyed by the kind of collection, and the checker picks the row from the first argument's type and tells the emitter. `Enum.Map` over a list is `lists:map/2`; over a map its function takes the key and the value and the answer is a list. `Enum.Sum` is `lists:sum/1`. Left: `Sum`, `SortBy` and `WithIndex` over a map, and the rest of the roster |
| [F80 — `Enum.WithIndex` over a list](F80-enum-with-index.md) | **built 2026-12-05**, not closed · [ENG-1133](https://linear.app/davewil/issue/ENG-1133) — 11 tests in `enum_with_index_tests`, 9 red on `1dd8496`; `check-reserved-qualifiers.sh` reads what numbering `["a", "b"]` prints, seen red on `1dd8496` | ticket 126: numbering a list's items. `Enum.WithIndex` is a generated single-pass loop that puts the item first and its place second, counting from 0. Left: the row over a `map`, and a second argument for where the count starts |
| [F81 — the second form: `Map.Get` and `Map.?Get`](F81-the-second-form.md) | **built 2026-12-05**, not closed · [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part**, and [ENG-462](https://linear.app/davewil/issue/ENG-462) **in part** — 37 tests in `second_form_tests`; `check-reserved-qualifiers.sh` P9 to P12 and the conversion's second output, each with red cases in its self-test | tickets 108, 48 Q8, 96 Q3 and 118 Q5: a `?` after a qualifier's dot calls the form that answers where the plain call would crash. `Map.Get(m, k)` is `maps:get/2` and crashes on a missing key with OTP's `{badkey, K}`; `Map.?Get(m, k)` is `maps:get/3` with `:nothing` and is an `option<V>`, so two arms close a switch over it. The marker rides in the operation's name inside the compiler, so no pass that walks a qualified call changed; `yecc` is at 6 shift/reduce before and after. Refused by name on a user's module, on a protocol and on an operation with one form. `Int.?FromString` is the second pair: the number, or `(:error, text)` with the text it could not read (ticket 97 Q2). A row's signature may now name `option` and `result`. New example: `examples/Tally`. Left: `Map.Find`, `Map.Update/3`, `List.First`, `Last`, `At` (ENG-324) |
| [F39 — `ParseAtom<T>`: a string to a member of a named set](F39-parse-atom.md) | **done 2026-09-09** · [ENG-294](https://linear.app/davewil/issue/ENG-294) **in part** — 19 tests, 713 in the suite, up from 695; no new gate, one must-compile block in `LANGUAGE.md` and a repaired probe in `check-status-claims.sh`, both seen red on the live tree first | `ToExistingAtom`, the other half of that issue, ~~which is **owed and not unbuilt** — 10 §5 spelled it `atom \| :nothing` and 15 §1 later made that shape an error at the declaration, so it needs a decision and not an implementation~~ *(corrected 2026-09-21: ticket 67 had chosen `result<atom, string>` six days before this row was written; built as F54)*. **The build's finding was a gate that had never looked at the row it was written for**: `ParseAtom<T>`'s ledger entry was probed as a *parameter type*, which is the mistake the gate's own legend warns about, and it read green because an obligation never resolves as a type and the row said `decided` — the wrong question and the wrong answer cancelling out. Repairing it took three edits, each silent alone: the entry's form, a `codegen` branch `probe_entry` never had though the legend described one, and a form whitelist that dropped the row **before** the counter, so `probed: 10 of 10` read like a full sweep. That last is `ENG-320`'s and `ENG-325`'s sentence a third time. The feature also decided one thing 10 §4 left open — the argument must be a `string` or a `binary`, since a `term` could only ever answer `:nothing` and call that a parse |
| [F29 — the residual prints a pattern](F29-residual-prints-a-pattern.md) | **shipped 2026-08-27** — spec written 2026-08-27 · [ENG-266](https://linear.app/davewil/issue/ENG-266). §1's grammar production and §2's rule were **not built and not needed**: F29.2 made a residual N heads, and the folded `list<T>` case then decomposes into two heads the grammar already had. | [ENG-263](https://linear.app/davewil/issue/ENG-263)'s gate going green, and six documented diagnostics becoming replayable. It is **the printer half of two features that already shipped**: ticket 42 settled `Classify(<= -1)` on 2026-08-15 and `bs_parser.yrl`'s `rel_test` productions were written to accept it back, while F22 gave a record pattern its type name on 2026-08-22 — and neither delta list named `bs_types:to_pattern/1`, so neither reached the printer. The symptom was then filed as a discovery three times. **That is this row's warning to the next F-file**: a printer is not part of the surface being added, so nothing greps for it. It also takes two surface decisions — a narrow generic-binder production, measured at 0 conflicts where the obvious wide form is 6 reduce/reduce and does not build; and an extension of ticket 12 §2 to the type-annotated binder |


<!-- 2026-08-22: F22 shipped on 2026-08-21 and was NEVER GIVEN A ROW HERE, and the board line
     still read "twenty-one" while twenty-two F-files existed. Both fixed above, by F23's session.
     NOTHING GATES THIS. `check-map.sh` (deleted 2026-09-05) enforced that every wayfinder body entry had an index
     entry; there is no equivalent asserting that every `F*.md` has a row in this table and that
     the board line's count matches the file count. That is a real owed check — it is the
     "a passing gate may never have looked" shape, one namespace along — and it is left as a
     recommendation rather than built by a session that was resolving a different ticket.

     2026-08-27: HALF OF THIS WAS BUILT AND THE COMMENT WAS NEVER UPDATED. `bin/check-status-
     claims.sh` section B (`check_features`, :312-332) walks `compiler/features/F*.md` and
     requires a `| [FNN ` row in this table for each, with a `-lt 1` floor so it cannot pass by
     enumerating nothing. It reported `feature files checked: 29` on the run that added F29.
     What is STILL unbuilt is the second half: nothing compares the board line's spelled-out
     count to the file count, so "Twenty-seven of twenty-nine" below is prose no gate reads. -->
**STATE OF THE BOARD — 2026-08-30, second entry today. Thirty of thirty-one are done and the queue
has one: F30, spec'd this afternoon and not started.** <!-- corrected 2026-09-09: F30 was built
that day after David reaffirmed it; the queue this sentence describes is empty again. --> It is ticket 49's resolution — the valve
keys on the fixed pair `(:error, _) | :nothing` — and it is worth a board entry for what writing
the spec turned up rather than for the feature, which is small: **two of the ticket's own
statements moved under measurement.** The declared return type of existing correct programs widens,
which 49's *"what the build owes"* does not list; and the accepted `:nothing`-as-value exposure is
described there as *"skipped silently"* when that shape is **refused loudly today**, so the feature
replaces a working diagnostic instead of leaving a gap. Both are in the F-file, in front of the
build. F30's precondition (F31) is met, and measured met.

**~~STATE OF THE BOARD — 2026-08-30. Thirty of thirty are done and the queue is EMPTY.~~** — struck
the same day it was written; F30 got an F-file that afternoon. F28 landed today (ENG-260), and its
build turned up one finding worth carrying: a parametric alias that recurs at a **different** type
argument is contractive and yet not a regular tree, which ticket 09 did not reach, so it is refused
by name and recorded in the F-file rather than decided here.

**~~STATE OF THE BOARD — 2026-08-27. Twenty-seven of twenty-nine are done, and the queue has two:
F28 and F29, both spec'd, neither started.~~** — F29 shipped 2026-08-27 and F28 on 2026-08-30; struck
2026-08-30. F29 was added by a grilling session on ENG-263, and
what it records is the same failure as F28's entry below, one layer in. F28 was a *decision* that
four files wrote "when it lands" about and no ticket tracked. F29 is two decisions that **did**
get F-files, got built, and left their printer behind: ticket 42's `Classify(<= -1)` and F22's
record type-prefix both shipped, and `bs_types:to_pattern/1` appears in neither delta list. The
symptom — a residual that does not paste — was then filed as new three times. **The owed check in
the comment above would not have caught this one**, and that is worth saying plainly: a row here
and a Linear issue both existed. What was missing was a delta list naming the printer, which is a
thing only the F-file's author can see.

**~~STATE OF THE BOARD — 2026-08-26, second entry today. Twenty-seven of twenty-eight are done, and
the queue is no longer empty: F28 is spec'd and not started.~~** It was added by the session that
wrote exemplar 25e, on David's call, and the reason it is worth a board entry rather than a row
alone is *how it was missing*. Ticket 09 decided recursive types on 2026-08-12. Four places then
wrote "when it lands" — `LANGUAGE.md`, F6's out-of-scope, F18's out-of-scope (which had already
worked out the memo-table obligation), and the comment on `resolve/3` in `bs_check`, as it stood on 2026-08-26 (which calls the contractive case
*"a feature, not a defect"*) — and **not one of them was a ticket**. No F-file, no Linear issue, no
map entry. A decision two weeks old, documented in four files, tracked in none, and it took an
exemplar walking into it to notice. That is the same shape as the missing map entries for 37, 25
and 60 found the day before, one namespace along, and it is the *second* time in two days that the
owed check named in the comment above would have caught something.

**~~STATE OF THE BOARD — 2026-08-26. All twenty-seven features are done, and no row owes a file.~~**
F27 is the first feature in this file that unblocks nothing, and the reason is worth keeping: it
ships a **refusal**. Ticket 63 decided the language has no `not`, and the answer came with an
obligation attached — the absence must *teach* — so a decision that looked like a documentation
edit turned out to have a compiler delta. The estimate put to David beforehand said *"compiler
delta: none"*, and that was wrong for a reason worth naming: unlike `;`, `not` lexes perfectly
well, so nothing was going to notice it without a rule. **The queue is empty for the seventh
time**, and ~~the decided-unbuilt table below now has no live row either~~ — **corrected 2026-09-03 by
ticket 67: it has one, 48's `map<K, V>`, decided 2026-08-25 and refused by the compiler today
([ENG-319](https://linear.app/davewil/issue/ENG-319)); the row is in the table** — its one entry at the time, 23 §10,
was built as F17 on 2026-08-18 and the row was never updated.

<!-- The struck-through count below is kept rather than corrected in place, per this file's own
     rule two paragraphs down: a dated entry is read as a dated entry. -->

**~~STATE OF THE BOARD — 2026-08-23, second entry today. All twenty-five features are done, and no
row owes a file.~~** F25 came off ticket 23 after its build state was measured for the first time:
six of its twelve sections were built and nothing had ever said which. F25 was the only unbuilt one
whose precondition was met — §5 waits on ticket 16 §4, §7 on ticket 22's spelling, §3 and §6 are
unbuilt outright, and §8a/§9 are unreachable because beam-sharp has no generator at all. The
table above is the answer to *"what is built"*; the entries below it are a reverse-chronological
log of what each build **revealed**, and several of them state the queue's condition **as it was on
the day they were written**. Those sentences were true then and are not now — read the table for
state, and read a dated entry as a dated entry. Superseded claims below are struck through where
they were found, rather than deleted, because what a build got wrong about its own backlog is part
of what the log is for.

**This is not a filing convention, it is the defect this file keeps producing.** On 2026-08-21 two
paragraphs here disagreed about F13 — one saying it was unblocked and owed a file, one saying it was
blocked on a ticket that had already resolved — while `F13-binary-patterns.md` had read
`**Status** **done 2026-08-20**` for a day. A session took the prose at its word and reported the
wrong next move twice. The rule that falls out: **feature status comes from the F-file's own
`**Status**` line**, never from this narrative.

**F16 IS BUILT, AND WHAT IT REVEALED IS THAT A REQUIREMENT CAN BE WRITTEN WHERE NOBODY WILL BUILD
IT — 2026-08-18.** The diagnostic is a term: `bsc --diagnostics term` publishes a descriptor for
every message the compiler can produce, returned and raised, and the prose is a pure function of it
at all 56 sites. 332 tests, nine gates, and `bsc.erl` down from 1,406 lines to 788.

**The constraint that decided the whole design was already specified — in a comment, on the function
it constrains, with nothing pointing at it.** Ticket 43 capped the printed residual at three cases
and recorded what the unbuilt half owed: *"the descriptor keeps all forty-one."* That single line is
the difference between a design that works and one that cannot, because it means **the prose is a
LOSSY function of the term** — so the descriptor has to carry the residual's *parts*, and a
descriptor holding the finished display string, which is the obvious first design, can never
re-derive the prose it is supposed to produce. §1 would have been satisfied in name and broken in
fact.

It was found by reading the code about to be moved, which is luck. The general form is this file's
own recurring subject one level in: F15 recorded that **a prose-only blocker is an invisible one**,
and this is the same failure for a REQUIREMENT. Written where the constraint applies rather than
where the work will happen, it is invisible to whoever builds the other side — no ticket named it,
the map's index could not have surfaced it, and `grep` found it only because the line sat inside
the region being cut.

**And the gate had to be pointed at a SHAPE rather than at a call.** The obvious rule — no
`io:format(standard_error, …)` outside `bs_diag` — is wrong, and wrong in the direction that makes
a gate a nuisance: the CLI legitimately prints `bsc: which function?` and the REPL echoes, and
neither is a diagnostic. What separates them is that a diagnostic **names a source location**, so
the gate greps for `~s:~p: error:` and lets usage errors alone. An exclusion that had to be argued
for every new CLI message would have been removed within two features, which is exactly how the
`examples/*.bs` exclusion rotted.

**A second cause was found for a symptom that already had one.** A "cancelled" eunit run with a
partial count means `/tmp/bsc_eunit` has filled up — and now also means
`every_example_still_compiles_test` blew eunit's **5s default**, since it shells out once per module
directory at 3.8s warm. On this feature's own fresh worktree the suite stopped at 67 of 332 before a
line had been changed. It has a timeout fixture now. CI never sees it because the workflow builds
the escript first, which is the blind spot that let `cli_tests` never once execute in CI.

**F14 IS BUILT, AND WHAT IT REVEALED IS THAT A CHECKER MUST KNOW WHAT IT WROTE ITSELF — 2026-08-18.**
Both operators run, ten gates are green and the suite is **319** tests. The pipe cost almost nothing
and that was the prediction: it is a parser rewrite, so `bs_check` and `bs_emit` never learned the
operator exists. The valve cost the whole feature, and every one of its costs came from the same
place — **the lowered `switch` is code the author did not write, and a compiler that cannot tell the
difference gives advice about it.** A bare `e_switch` would have earned `vacuous_arm` on the
generated error arm (the exact message F14 §4 exists to replace) and ticket 12 §2's catch-all rule
against the value arm, which is a catch-all *every single time*. So the node stays marked to the
checker and is unwrapped only at emission. (That tag read `unreachable_arm` in this paragraph until
2026-08-28: ENG-269 split it three ways, and a subject that cannot fail has no `(:error, _)` member,
so the generated arm's fault is the vacuous one. The valve itself did not move.)

**The second thing it revealed is that two gates were lying by omission, which is the shape F11 and
F15 also found.** `bs_test_support:check_only/1` called `bs_parser:parse` directly and skipped the
new lowering pass — and an unlowered node falls through `type_of/3`'s catch-all to `term()` with no
diagnostics, so every valve assertion about clean source would have passed while **nothing was
checked at all**. A test helper that does not walk the compiler's own path is not testing the
compiler. And `editor/bin/check-tokens.sh` checked *"keywords and the two arrows"* — a hardcoded
pair — so it could not see `|>` or `|?>` at all; it now checks a named list of multi-character
operators, and was measured failing before it was believed. Both are the F12 lesson again: a gate
is only as good as what it was told to look at.

**F13 IS BUILT, AND WHAT IT REVEALED IS THAT A DECISION'S COST ESTIMATE ROTS THE SAME WAY ITS
PREMISES DO — 2026-08-20.** Ticket 30's table named seven things F13 must build and called two of
them the real cost: nested interval patterns, and a residual renderer that carries sub-position
facts. **Neither was built and neither was needed**, and the argument is the answer's own rule
read one step further: *the binary pattern does shape; a function head does value* puts every
residual F13 can produce at **whole-argument position**, which is where the renderer already prints
legibly and where relational patterns have worked since F2.

**The 25c coupling that three documents carry forward had already been satisfied for four days.**
*"Interval patterns and interval refinements must land together or the increment breaks wire
parsing"* was written when there was no way to name a span, and 25b priced saying "reserved" over a
4-bit opcode at eleven clauses. Measured before this file was written: `Classify(>= 4)` closes it in
**one**. The estimate was repeated by ticket 30's answer, by this file and by the map without anyone
running it. **A premise and a price both go stale, and only the premise has a habit that catches it.**

**Two lexer collisions, neither in ticket 30's table, and the second is the sharper.** The table
named `<<` as the missing token and said nothing about the closing bracket — but `list<list<int>>`
parses and runs, so a `>>` token would swallow it. And `payload:size` **does not lex as three
tokens**: the atom sigil is `:name`, maximal munch prefers it, so it is the variable `payload`
followed by the atom `:size` while `payload:8` is three tokens. Every `sized_by` test failed while
every width test passed, which is the shape that made it visible at all. **Both were fixed in the
grammar rather than the lexer**, and that is one decision rather than two: a lexer made
context-sensitive to protect one construct puts the collision everywhere else instead.

**And a probe caught its own author.** The new segment-size row was first written `:[a-z]+,`, which
matches `(:error, :unknown)` — an ordinary atom. The pin beside it failed on the first run. That is
F8's lesson and F2's arriving a third time, and it is worth noting *why* the near-miss was
inevitable: the probe was trying to tell apart the same two characters the LEXER cannot tell apart
either, and it had to make the distinction the grammar makes — a name immediately to the left.

**What F13 leaves owed.** The two rows it did not need are still real, still general, and now have
no feature waiting on them: nested interval patterns, and a residual renderer that carries
sub-position facts (a defect against ticket 23). Neither is binary work; closing them improves
records and tuples.

**AND THE STARVATION ENDED THE WAY IT WAS SUPPOSED TO — 2026-08-20.** Ticket 30 is resolved, so
**F13 was unblocked and owed a file**. *Written earlier the same day; F13 was built within it, and
the entry above is what building it found.* The answer is small and its shape is the surprising part: a
binary gets **no** structure in the type language, and a segment's **width** refines the value it
binds — `t:8` is an `Octet`, so the tag dispatch is an ordinary function head where exhaustiveness
already works. Three refusals and one inference; nothing enters the type lattice.

**Two of F13's line items are not binary work**, and this is the thing to plan around: *interval
patterns in nested position* (already diagnosed as unbuilt) and *a residual renderer that keeps
sub-position facts* (it currently discards them — measured over records, where two-of-three atom
cases is red and three-of-three green, both printing `{ Kind: :'Hdr' }`). Closing them improves
records and tuples too. 25c's coupling binds here: **interval patterns and interval refinements must
land in the same increment**, or wire parsing gets harder rather than easier.

**And F13 carries a flag.** The answer proves coverage over a **sub-byte** field, which no language
surveyed does — Erlang, Elixir, Gleam and C# were all measured. If it turns out unsound or
unaffordable, ticket 30 is the decision to revisit first, and backing out is cheap because nothing
was added to the type lattice.

**AND THE QUEUE IS EMPTY FOR THE FOURTH TIME.** ~~Every feature with a file is done. The only row
left is **F13 — binary patterns**, which has no file because it is blocked on **ticket 30**, still
open.~~ **SUPERSEDED 2026-08-20**: ticket 30 resolved and F13 was written and built the same day.
The cycle this entry describes still holds — *starve → resolve a decision → build → find what the
building reveals* — and F13 is the fourth turn of it, completed.

**THE FOURTH STARVATION BROKE THE CYCLE INSTEAD OF COMPLETING IT — 2026-08-18.** F16 was built
without resolving anything, because the queue was never the whole backlog: the *decided, unbuilt*
table further down this file has been carrying takeable work the whole time, and 23 §1 had sat in it
since the LSP question was answered. So the rule the three previous starvations taught — *resolve a
decision next* — is a rule about the FEATURE ROWS, not about the repo. **Read the decided-unbuilt
table before concluding there is nothing to build**; a decision that is closed and unbuilt is a
feature that has not been given a number yet. ~~Ticket 30 is still the decision F13 needs, and that is
unchanged.~~ **Resolved 2026-08-20, and F13 built on it.**

**F12 IS BUILT, AND WHAT IT REVEALED IS THAT A GATE IS ONLY AS GOOD AS ITS TAGGING — 2026-08-17.**
`public`/`private` sits on every signature in the repo, `'Fib'.beam` exports `Fib/1` and nothing
else, and ticket 40 is closed. Ten gates, 302 tests, 66 corpus signatures of which **18 are
private**.

**The finding is a tag, and it is worth more than the feature.** Ticket 40 was tagged `modules`
`codegen`. `check-surface.sh` selected on `syntax` or `patterns` — so **the one decision that puts a
keyword on every signature in the language was never asked for a `LANGUAGE.md` paragraph**, and this
feature could have rewritten all 32 `.bs` files with the reference silent and every gate green. That
is this file's own recurring subject arriving by a new route: not a gate that stopped looking (F11,
F15) but one that was never pointed at the thing. **A tag is applied when a decision is made** —
before anyone has built what would show which surfaces it touches — so the question at tagging time
is not *what is this decision about* but *would a reader of `LANGUAGE.md` see a difference*. Three
sections in 40, only §3 changes the surface: that is how a multi-section ticket gets tagged by its
majority.

**A whole-corpus rewrite is where an anchored probe dies quietly.** `corpus_tests.erl`'s
`{"bool as a declared type", "^bool "}` had **exactly one match in the corpus**, on a signature line,
and the marker moved it. The probe would have gone on asking the right question and matching
nothing. Every `^`-anchored probe in that roster is a hostage to any change at the start of a line,
and this is the second time the roster has needed attention in two features.

**Erlang will not tell you a tuple grew.** Seven `{signature, …}` pattern sites were widened and one
was missed; an unmatched comprehension pattern is not a compile error, so the checker collected *no
local callees at all* and every call became `unknown_callee`. 273 tests found it and the compiler
found none of it.

**And `erlc` deletes an unexported function nothing calls** — so a *dead* private function is not in
the beam and `module_info(functions)` cannot report it. The first REPL fixture written for that
diagnosis did not call its private function, and therefore tested the fallback while looking like it
tested the feature. Sixth feature running to find something at the `ibs` prompt, and the first to
arrive there with tests rather than fix it without them.

**F15 IS BUILT, AND WHAT IT REVEALED IS A GATE THAT HAD STOPPED LOOKING — 2026-08-17.** A module is
a directory: `bsc --src-root examples examples/Shop/Reports Restate 3` prints `9`, both owed checks
fire, and a crash in an aggregate names the file its clause is written in. 286 tests, nine gates.

**Three gates were pointed at `examples/*.bs`, which after the corpus rewrite matches nothing — and
an unmatched glob in bash is passed through unexpanded rather than vanishing.** So
`editor/bin/check-corpus.sh` ran its loop **exactly once, on a filename with a `*` in it**, reporting
one ERROR for a file that does not exist while checking none of the ones that do. That is the second
time in two features that this same script was found silently not checking, after F11 fixed its
SIGPIPE abort — and the lesson is the one that outlives both: *a gate that reports something is not a
gate that is looking*.

**Fixing it found a real grammar bug on the first honest run**, which is the argument for gates in one
line. `Shop.Collections.List.Sum(…)` was an ERROR node: `prec.left` on `module_path` made the path
swallow the function name. That is **F11's yecc finding in the other parser**, hidden by two things at
once — the glob had never reached the only file in the repo with a three-segment qualified call, and
one dot needs no decision, so `List.Map(x)` parsed correctly under the broken rule.

**And the `ibs` prompt found a wrong-file diagnostic that 285 passing tests did not.** Returned
diagnostics were per-file and right; raised ones still named the module's first file, so an error in
`Go.bs:6` printed as `index.bs:6` against a three-line file. Same failure, one code path along.

**F15 EXISTS AS A ROW BECAUSE F11 LEFT IT, AND A PROSE-ONLY BLOCKER IS AN INVISIBLE ONE.** The
module system has two halves and F11 built one: how modules *see each other*. The other is what a
module is *made of* — ticket 13's aggregate rule, where a directory is the module and every `.bs`
file in it compiles into one `.beam`, with `index.bs` holding the shared declarations and never a
function. Today one file is one module, and `examples/Counter/counter.bs` sits in `examples`.

**Two of ticket 41's four specified checks wait here rather than in F11**, and that is why this row
is not optional: `{module_path_mismatch, …}` (§5) tests a declaration against its *directory* path,
and `{function_in_index, …}` (§4) guards a file nothing can currently produce. Written against
today's layout, the first would fail every file in the repo. They are specified, they are owed, and
before this row they were recorded only in prose — which is exactly how F2 sat takeable-looking for
a day. `13b` already measured the mechanism working, so what is missing is plumbing, not technique.

**F11 IS BUILT, AND THE TWO THINGS IT REVEALED ARE WORTH MORE THAN THE FEATURE — 2026-08-17.**
Modules can see each other: `bsc examples/Shop/Reports/Totals.bs Restate 3` prints `9` across two
modules, resolved, ordered and checked without anybody naming a path or a build order. 268 tests.

**A RESOLVED DECISION WITH NOTHING IMPLEMENTING IT.** Ticket 40 §2 permitted arity overloading on
2026-08-15 and the compiler could not represent it — `callees` keyed by name alone, so
`maps:from_list/1` kept the last arity written, and `collect/1` gave `Length/1` the clauses of
`Length/2`. **This file had already written up that exact mechanism** for duplicate *type*
declarations, and nobody noticed it applied one namespace along. A decision is not built because it
is resolved, and the gap is invisible to a suite whose corpus never exercises the new rule — no `.bs`
file had ever overloaded an arity. It was found by *writing the example*.

**A GATE THAT REPORTS ONE FAILURE AND HOLDS FOUR.** `editor/bin/check-corpus.sh` aborts at its first
failing file: `… | grep -F ERROR | head -3` under `set -e` and `pipefail` gives `grep` a SIGPIPE and
kills the script. The single red file that was reported on 2026-08-16 was masking **four more**, and
every one was a shipped feature the tree-sitter grammar had never gained — strings (F9), `and`/`or`
where it still carried the *removed* `&&`/`||` (ticket 44), `var` (F8), `== name` (45), and `where`
(F2). `check-tokens.sh` passed the whole time, exactly as its own header warns it would: it proves a
keyword is present, never that a rule uses it. All five are fixed, the abort is fixed, and the gate is
green for the first time since F9 — **and neither editor gate is in CI, which is why five features'
worth of drift could accumulate unseen.** That is the finding that outlives this feature.

**THE PLACEHOLDERS RENUMBERED — 2026-08-17.** The module system took the **F11** slot and
`public`/`private` took **F12**, so binary patterns moved to F13 and pipe-and-valve to F14. This is
the F4/F5/F8 precedent exactly: a placeholder with **no file** may shift, and neither had one.
**Every paragraph below this line predates the shift** — where they say `F11` they mean binary
patterns and where they say `F12` they mean pipe and valve. Nothing below was rewritten, because
this file keeps its history rather than editing it.

**F2 IS BUILT, AND THE QUEUE IS EMPTY FOR THE THIRD TIME — 2026-08-16.** Every feature with a file
is done; F11 still waits on ticket 30 and F12 still has no file. The cycle ran exactly as the
paragraphs below predict — *starve → resolve a decision → build → find what the building reveals* —
and what F2's building revealed is worth naming here rather than only in its own file:

**Ticket 12 §2 was reachable before F2 and nobody had asked.** Its own examples are declared unions
of atoms, and F2 was written expecting to *create* the closed-residual case with `type Octet`. It
did not create it: after two guards over a bare `int` the residual can be `0..0`, which has no
unbounded top and is therefore closed by 12 §2's operative definition. Two switch tests had been
asserting the old behaviour since F7. **A rule whose trigger is computed rather than declared is
reachable from places its ticket never listed**, and the only way to find out is to build the
check and run the suite.

**And the third gate in a row was already red before the feature touched it.** F10 was chosen by a
red `spec-check.sh`; F2 found `editor/bin/check-tokens.sh` red on `var` — shipped by F8 with no
rule in either editor grammar — and `check-corpus.sh` red on `label.bs`, because the tree-sitter
grammar has no string-literal rule and F9 shipped strings. **Neither editor gate is in CI**, which
is the whole reason both could rot. That is the exclusion pattern this file has already written
about twice, in a directory the CI file does not mention at all.

**The next session belongs on the map**: ticket 30 unblocks F11, and F2 raised
[ticket 46](../../wayfinder/issues/46-refined-parameter-at-the-boundary.md).

**IT WENT THERE, AND THE QUEUE HAS AN ITEM AGAIN — 2026-08-16.**
[Ticket 41](../../wayfinder/issues/41-imports-and-cross-module-scope.md) resolved, which was the
*claimed* ticket rather than a fresh one: §2 and §5 had been answered on 08-15 and were
**unverifiable** until §3 closed, because neither unqualified names nor namespace resolution can be
checked without knowing where the checker gets another module's types. With
[40](../../wayfinder/issues/40-module-and-namespace-system.md) already resolved, **the module system
is now fully decided and entirely unbuilt** — which makes it the takeable feature, and it has no
file yet. It unblocks more than any remaining candidate: the collection library, and therefore
`list<string>` operations, AoC input, and three of the four fog patches that wait on the module
patch. F11 still waits on ticket 30 and F12 still has no file.

**Four checks and one delta are specified for it, so it has nothing to design**:
`{name_redeclared, Name, Arity, Line}` (40 §2), `{module_path_mismatch, Declared, Path, Line}`
(41 §5), `{function_in_index, Name, Line}` (41 §4), §2's ambiguity rule — plus the §3 delta, which
is smaller than its ticket claimed. **`bsc` is already multi-file**: `compile_only/2` is a map over
a file list and `bsc Alpha.bs Beta.bs` emits both beams, so what is missing is one shared
environment threaded through a loop that exists, not a new CLI or artefact. Measured in
[`41a`](../../wayfinder/prototypes/41a_multifile_probe.sh) — and the ticket's own opening premise
(*"the compiler is single-file"*) was **false**, which is the third time now that measuring a
ticket's premises changed what the work was.

**Two grammar rules gate all of it**: `using` over a modpath and `Module.Fn(…)` at a call site both
still fail to parse (`syntax error before: 'Alpha'`, `before: '.'`). They are owed by 41 §1/§2 and
are where the feature starts.

**And F8 is the reason this file should stop calling the empty queue a stall.** The feature was
built because a decision was resolved; it then closed a **soundness hole that no ticket, no
feature and no gate had ever noticed** — `F(acc, acc)` accepted as exhaustive over `(int, int)`
while `F(1, 2)` crashed. That was found by writing three lines of B# to check a sentence in
`LANGUAGE.md`, not by any of the six gates. The cycle *starve → resolve a decision → build → find
what the building reveals* is the working state, and its yield is not measurable from the queue's
length.

**The paragraph below is kept as written**, because its prescription was right and was followed.

**THE QUEUE HAD ONE ITEM AGAIN, AND IT WAS F8 — 2026-08-16.** It was empty for a day, which was the
table's most important fact at the time and is worth keeping in view: every feature file that
existed was done or blocked, F2 owed two decisions, F8 owed one token, F11 waited on ticket 30, and
F11 and F12 had no files. That was not a stall but the seam at the top of this file working exactly
as written — *a feature that needs a decision raises a ticket rather than making one*, and features
that keep that rule must eventually starve. **The prescription that followed was right and was
followed**: the next session went to the map, resolved [ticket 45](../../wayfinder/issues/45-match-token.md),
and handed the compiler back a buildable feature. **The cycle then ran a second time and closed:**
[43](../../wayfinder/issues/43-residual-summarised-form.md) was resolved 2026-08-16 and F2 is
takeable, so the queue is not starved. Worth recording that 43 was resolved *by measuring rather
than by choosing* — two of its own premises turned out to be false against
[`43a`](../../wayfinder/prototypes/43a_residual_at_width.escript), and the corrections, not the
option menu it framed, are what answered it.

**The starve-and-refill cycle is the working state, not a fault to design out.** A day of it cost
one ticket's work and returned a feature whose file is now *more* correct than it was — 45 found two
things F8 had wrong. Read a full table as a signal to go to the map, and an empty one as the same
signal shouted.

**A status in this table outranks the header of the file it links to.** F2's header read
`not started` while this row read `blocked`; a session took the header at its word, claimed the
feature and had to be turned round. Both are now `blocked` and both name the tickets — but the
general rule is worth more than the fix: **this table is the queue, so it is the queue's state.**
A feature file's header is a copy, and copies drift.

**And the root cause was neither file.** The map's canonicality contract puts *state* in Linear and
*content* in the repo — and F2 had **no Linear issue at all**, so its blocked-ness lived only in
prose, in two places, with nothing to reconcile them. F2 is now
[ENG-214](https://linear.app/davewil/issue/ENG-214) with native blocking edges to
[ENG-212](https://linear.app/davewil/issue/ENG-212) and
[ENG-213](https://linear.app/davewil/issue/ENG-213).

**The same gap was then found on F8, and closed before it cost anything.** F8's *The token* section
named a decision the file *"must not make"* and no ticket existed for it — identical to F2, one
feature along. It is now [ticket 45](../../wayfinder/issues/45-match-token.md) ·
[ENG-216](https://linear.app/davewil/issue/ENG-216), and F8 is
[ENG-217](https://linear.app/davewil/issue/ENG-217), blocked by it.

**So the rule, stated once here rather than rediscovered a third time:** *a feature file naming a
decision it needs **is** raising a ticket, and it does not count as raised until the repo file and
the Linear issue both exist.* Naming a blocker in prose feels like recording it and is not — a
blocker no query can find does not exist as far as the frontier is concerned, which is precisely
how F2 sat takeable-looking for a day. **F11 and F12 still have no issues**, deliberately: F11's
blocker is ticket 30, which is already on the map, and F12 has no file to state blockers from.

**F4 was built out of order and the rule was not bent quietly.** No exemplar is blocked on
bindings — the three that exist contain zero. It was built because David reached for one in the
first minute of using the compiler, which is a different ground from the ordering rule and is
stated as such in the file: *the first thing a fluent reader reaches for should not be absent by
accident.* The placeholders below it shifted by one; none had a file.

**F3 raised the map's first ticket from a feature**:
[ticket 33](../../wayfinder/issues/33-body-check-site.md) — *is a function body typed at all, and
where does the check run?* F2 and F3 hit the missing seam from opposite directions, and three of
F3's scenarios were deferred on it with their ids reserved. **RESOLVED 2026-08-14**, and F5 is now
what implements it: a body is typed, checking is containment at five sites (call argument,
construction, projection, clause return, destructuring bind), and the residual survives at four of
them — `subtract/2` + `to_pattern/1` hand a call site the clause head the *caller* must write, and
hand a projection the union member that lacks the field. **It takes the F5 slot ahead of angle
brackets**, since `option<T>` fields multiply construction sites and F3.10 is the hole F3 shipped
with; the placeholders below it shifted by one, and none had a file. The ticket carries the
compiler delta stated against the shipped source, so F5 has nothing to design.

**Two things the ticket found that F5 must not get backwards.** A body variable's type is read off
the clause's **refined domain** at the path `pattern_type/3` already records — a bare `p_var` is
`term`, so typing a body from its patterns fails every call site — and the intersection must use
**`Possible`, never `Certain`**, since an untranslatable guard makes `Certain` `none` and would
type a running body's variable as a value that cannot exist. `walk/5` already computes the right
domain and discards it, so the check is not a second pass.

**And a lesson about this seam rather than about this ticket.** Two of 33's premises went stale in
the three hours between raising it and resolving it — F4's scope pass made *"`bs_check` never
visits a function body"* false, and the Question's expression inventory was short by eight forms.
A ticket raised out of a feature is a **timestamped claim about the compiler**, so re-measuring its
Question is the first step of resolving it, not the last.

**F5 built it, and the corpus gate is what earned its keep.** All thirteen scenarios pass and the
three F3 deferred with their ids reserved are asserted rather than reserved; 106 tests, up from 79.
Ticket 33's compiler delta was accurate and its site enumeration complete — **and it missed the one
thing that would have broken the build**, because that thing is not about where a check runs but
about whether the checker can *address* the value it is checking. A list element had no path, so
`Reverse([x, ..rest], acc) -> Reverse(rest, …)` typed `rest` as `term` and a shipped example was
rejected by a checker working correctly on wrong information. Reverting the fix turns **7 of 106
tests red**, which is the rule at the top of this file arriving through the back door: *a capability
that closes a residual without supplying a way to name the cases makes previously-valid programs
invalid.* **Run the corpus gate before writing a single rejection test** — a regression otherwise
hides behind a green new test.

**And the trap that does not fail loudly.** Ticket 33 §5 warned the domain must use `Possible`,
never `Certain`. Built with `Certain`, the suite goes **1 test red** and the compiler is *quieter*,
not broken: `Certain` is `none` under an untranslatable guard, and every containment over `none`
passes vacuously. A check that fails by going silent cannot be tested by a passing test — it needs a
scenario asserting an error the wrong build **omits**, and both traps were confirmed by mutating the
source rather than by the suite being green.

**Two things F3 found that the next feature inherits.** The **benchmark had been broken on
master** since the `;` terminator was dropped, so the skeleton's recorded numbers were not
re-measurable — fixed, and the atom ladder reproduces them. And **`bin/spec-check.sh` is red**
independently of F3: `counter.bs` declares `behaviour GenServer` without defining its callbacks,
so Dialyzer reports three undefined callbacks. Whoever owns the OTP callbacks should close it; it
is a gate nobody can currently pass.

**A third thing no feature owns: a type name may be declared twice, silently.** Measured on master
2026-08-15 — four probes, all four compile clean and exit 0: `record Order` twice, `type Doc` twice,
and `type Order` / `record Order` in either order. `type_env/1` builds the environment with
`maps:from_list(Aliases ++ Records)` and `maps:from_list/1` keeps the **rightmost** duplicate, so the
rule is not source order — which is what makes it worth writing down rather than assuming. **A record
beats an alias of the same name whichever was written first**, because records are the right operand
of that `++`; between two records, or between two aliases, the later one in the file wins. The losing
declaration's fields simply vanish, and the function declared over the name is then checked for
exhaustiveness against a type its author did not write, which is the one guarantee the whole project
rests on. Found while answering why `shop.bs` may declare two records where Elixir allows one struct
per module: qualification (`Shop.Order`) is what makes the *two-record* case sound, and qualification
does nothing at all about the *same* name twice.

**It should be an error at the second declaration, and three shipped precedents settle that rather
than taste.** `kind_field_is_minted` already errors at a *declaration*, and its comment names ticket
15's collapse rule as the reason; rebinding is an error because *"a name means one thing in a
clause"* (34, F4); a cyclic alias is refused by name rather than expanded (F6.8). A warning would
leave a program whose meaning depends on which declaration the compiler happened to keep. And
`record Order` against `type Order` is the **same** error, not a second one — ticket 26 §1 makes a
record an alias for a tagged map and F3.2 asserts the two spellings are the same type, so there is
one namespace for them to collide in.

**The delta, so nothing needs designing.** `type_env/1`'s alias arm drops the line
(`{type_alias, _, N, …}`) — keep it, check `Aliases ++ Records` for a repeated key before
`maps:from_list/1`, and raise `{type_redeclared, Name, Line}` into the path `bsc:resolve_error/2`
already catches, which is the route `kind_field_is_minted` takes and the reason it can report a line.
One new `resolve_error/2` clause carries the message. This is a **sibling of, not the same as**, F6's
*"a type parameter shadows a type of the same name"*: that one is inside a single declaration, this
one is across two.

**BUILT 2026-09-15 as [F3.13](F3-records.md#f313--a-type-name-is-declared-once-whatever-spells-it)
([ENG-352](https://linear.app/davewil/issue/ENG-352)), a month after it was written down.** As
specified, with one addition: the term is `{type_redeclared, Name, Line, FirstLine}`, so the error
at the second declaration names the first. Refinements are the third spelling and are checked with
the other two. The check sits inside `type_env/3` itself, which is what makes `bsc --api` refuse
the module as well — the declaration pass has four callers and the environment is the one thing
they share.

**F6 took ticket 27's own cut, and the ticket wrote it before the feature did.** Generics is three
questions wearing one coat; F6 built parameterised constructors and parametric aliases — both
**substitution with ground arguments** — and left polymorphic function *signatures*, which are
**matching**, to [ticket 37](../../wayfinder/issues/37-instantiation-by-matching.md). 27's line
*"the costs are asymmetric and they do not chain"* is the licence, and three measurements back it:
`Map` cannot be written at all (no arrow in the algebra, no lambda — true until F46 built both on
2026-09-12), no exemplar declares a polymorphic function, and matching a variable **inside a
union** — `option<T>` against `int | :nothing` — is a question about subtraction that nothing
has decided.

**The gate F6 owed was not a rejection test, it was a stopwatch.** A cyclic alias did not error on
master — it **hung**, and `type_env/1`'s own comment said why (*"this slice has no recursive aliases
yet"*). Parameters make `type Tree<T> = (T, list<Tree<T>>)` the first thing anyone tries, so the
guard shipped with the feature that made the hazard reachable rather than with the one that finally
implements recursion. **A hang is invisible to a green suite**, which is F5.7's lesson in a second
costume: the mutation had to be measured by a clock, not by a red test.

**And it is a shared-function change.** F6 edits `resolve/2` — the single funnel the checker and the
emitter both go through, which F5 exported precisely so there would not be two. The corpus gate ran
first for that reason and not by ritual, and it passed — but **not because F6 adds no rejection
path.** It adds four. It passed because expansion happens strictly before the algebra, so no
existing program's type changed, and because all four new rejections target source that previously
failed to parse or failed to terminate. The narrower sentence is the true one.

**F7 found a defect that was never about `switch`, and it is the worst shape one can take here.**
`LANGUAGE.md` §4 said `true` and `false` are the language's only keyword atoms and marked it
**shipped**; the lexer had `:true` and `:false` and no bare rule, so a bare `true` lexed as an
ordinary lowercase identifier — which in pattern position is a **variable**. `Decide(true, p)`
bound a name, matched everything, and returned `:ack` for `false`. The program **compiled and meant
something else**, and the only trace was an unreachable-clause warning that reads like a remark
about the code rather than a report of a misparse.

Two things follow that are worth more than the fix. **`bin/check-language.sh` could not have caught
it**: the claim is prose, not a fenced block, and the gate distinguishes compiles from does-not, not
means-what-it-says. And **it was reachable only by running ticket 17 §6's own example** — every
tuple-subject switch in `examples/exemplars/` is written in bare `true`/`false`, so the defect sat
directly under the feature nobody had built yet. A capability's own motivating example is a probe,
and running it before writing the feature is cheaper than trusting the reference's own status column.

**And F7 is the third feature in a row to find a hole at the `ibs` prompt** — F4 a stale diagnostic,
F5 a destructuring bind that did not work there, F7 the keyword atoms reported as unbound names. The
REPL has **no tests at all**: `bs_repl` appears zero times in the suite. Each feature has fixed what
it tripped over and none has closed the gap, which is now a pattern rather than three incidents.

**F8 takes the slot ahead of binaries, and the argument is cost rather than capability.** It
unblocks no exemplar. It goes first because it **rewrites every `.bs` file in the repo**, and every
later feature adds more of them — doing it after binaries and the pipe means rewriting their files
too. Same precedent as F5 taking the slot ahead of angle brackets: the features below had no file,
so binaries and pipe shift to F9 and F10 and nothing is lost.

**It is drafted and BLOCKED, which is F2's status for the same kind of reason.** The feature needs
one token — how to mark a name in a pattern that means *the value it holds* rather than a new
binding — and that is a spelling every future `.bs` file will carry, so it is a decision and not a
feature's to make. The file names the candidates, their collisions and a recommendation (`==acc`,
the only one reusing a spelling the language already has), and stops there.

**The capability behind it is the one Elixir spends `^` on**, and David named the reason: *"Elixir's
bind and ^ pin is for a reason, it's to bypass matching/binding."* Measured — beam-sharp cannot
match against a value computed at run time at all, so a reduce whose accumulator is *tested* rather
than rebound has no spelling, and the guard workaround costs the exhaustiveness credit because the
checker translates `var == literal` and not `var == var`.

**F9 split what was one row, and the cut is between decided and open rather than between big and
small.** *Binaries* was a single line here; it is two capabilities with opposite statuses. Binaries
**as values** — the type, the literal, the refinement, the boundary rule — is ticket 20 §§2–5,
resolved, and F9 built it. Binaries **as a parsing grammar** is ticket 30, which is **open** and
whose two questions are both unanswered: a segment sized by a bound variable is not expressible in
`<<_:M, _:_*N>>` at all, and a union discriminated by a *value* inside the binary has no story. F10
therefore ships blocked in the same way F2 and F8 are, and for the same reason — a feature may not
decide.

**F9 also declines a spelling rather than inventing one.** A sized binary type has none: 20 §2
published the algebra in Erlang's `<<_:M, _:_*N>>` notation, and this surface writes `list<T>` where
Erlang writes `[T]`. Borrowing it unexamined would be the first place the language does the
opposite. It is owed, ticket 30 is the closest owner since it needs a spelling for the pattern form
anyway, and *a pattern and a type that cannot be written in the same notation is a worse outcome
than either choice*.

**And the honest version of the AoC report's headline.** That report named `string` as the one thing
to build next and said it *"unblocks I/O for AoC"*. It does not, and F9's file says so before its
scenarios rather than after: reading a file needs the FFI plus the UTF-8 entry check, and splitting
lines needs the collection library, which is blocked on the module system. F9 removes **one of
three** blockers. What it does unblock is the other half of that sentence — `list<string>` and
`Id: string` failed on the identical `unknown_builtin`, and every record in `LANGUAGE.md` §6 and in
all three exemplars has a `string` field.

**The defect F9 found was in the emitter and only a string could reach it.** `to_abstr/1` wrote
forms with `~p` — bytes — and `erlc` read them back as UTF-8, so `"héllo"` became five bytes instead
of six. It compiled, ran, and returned a good binary that was the wrong one; only a byte count
showed it. Third in the series after F5's vacuous containment and F6's hang, and the same lesson
each time: **a defect that fails by going quiet cannot be found by a passing test.** The fix is one
line at the boundary rather than at the caller, because emitting per-byte integers would have fixed
strings and left the trap set for the next non-ASCII thing to reach a form.

**F10 was chosen by a red gate rather than by the ordering rule, and that is a third criterion this
file did not have.** F4 was built because David reached for a binding in the first minute; F8 took
its slot on rewrite cost. F10 unblocks no exemplar outright — it was built because
`bin/spec-check.sh` had failed on `master` since the day CI was added, and the cause was a decision
nobody had taken rather than a defect in the script. **A gate that cannot pass is not a backlog
item**, because every other gate's credibility rests on the set being green.

**The decision it needed turned out to be smaller than it looked, and mechanism is why.** Ticket 35
asked what name a callback lowers to and offered "a compiler-known table, or something the user
writes". The second **cannot be written down**: `signature -> type_prim uident '(' params ')'` and
`uident` is `[A-Z]{ALNUM}*`, so a beam-sharp function name is PascalCase by construction and
`handle_call` is not a spellable function name. That is a grammar fact, not a preference, and it
collapsed the sub-question — which is worth repeating as a habit: **check whether the alternative
can be expressed before weighing it.**

**And the answer is a table rather than a rule because it is contract-scoped.** A row fires only for
a name *and arity* that is a callback of a behaviour the module *declares*, so `HandleCall/3` in a
module with no `behaviour` line, or one declaring `Supervisor`, keeps its spelling. That is the
sentence answering 35's own worry that renaming would be "a naming rule by another route".

**Two CI exclusions came out, and only one of them was this feature's.** `extract-exemplars.sh
--check` had been excluded for a reason that stopped being true when an earlier session unified the
exemplar dialect, and nothing came back to re-enable it. **An exclusion that outlives its reason is
the same failure the CI file was written about** — so the block is gone and the rule is now that a
removed gate goes back with its reason, and the reason gets re-checked rather than inherited.

F11 onward are named but not written — deliberately. The map's own fog-of-war rule applies: don't
chart what you can't yet see.

**Editor support landed outside the compiler, and asked a question this file can answer.** `editor/`
now holds a Tree-sitter grammar plus TextMate and vim ones, with two gates
(`editor/bin/check-tokens.sh`, `check-corpus.sh`). David asked whether an LSP should be **ticketed**
to come back to. It is: **[ENG-205](https://linear.app/davewil/issue/ENG-205)**, and it is
deliberately **not a map ticket** — no `wayfinder/issues/NN-*.md`, following the convention ENG-199
already set with *"F3 (feature, not a map ticket)"*.

The distinction matters and the first answer got it wrong. *Tooling and ecosystem — … LSP …* sits
under the map's **Out of scope**, marked *"closed, never graduates"*, so the **map** must not acquire
a ticket for it. That is a statement about the design effort, not about what may be tracked — and
conflating the two is what produced the wrong answer (David: *"it's clearly a required thing I've
literally just asked for. So a Linear ticket for it is surely fine, doesn't have to be on the
/wayfinder map"*). Linear owns state for the whole of the work; the map owns the decisions. A thing
that has been asked for needs somewhere to live even when the map is not that place.

What the question does surface is that **three of an LSP's four prerequisites are already decided and
simply unbuilt**, which makes them features. Ticket 23's clarification is the test — *"is this the
multi-year track, or one capability the language owes its author"*:

| | Where it stands |
|---|---|
| 23 §1 — the diagnostic is a **term**, prose a pure function of it | **BUILT — F16, 2026-08-18.** `bs_diag` owns the descriptor and every format string; `bsc --diagnostics term` publishes it, and `bin/check-diagnostics.sh` is what stops the drift reopening |
| 23 §10 — `bsc --api <Module>` | **BUILT — F17, 2026-08-18** ([ENG-225](https://linear.app/davewil/issue/ENG-225)). *Corrected 2026-08-26: this row read "decided, unbuilt" for eight days after the thing was built, and it is the only row in this table, so a session reading it for takeable work is told there is some when there is none. The map still cites this by name as the example of what is* in *scope, which remains true* |
| 48 — `map<K, V>`, and `Map.Get` under a reserved `Map` | **BUILT — F33, 2026-09-04** ([ENG-319](https://linear.app/davewil/issue/ENG-319)), as far as 48 Q2 scoped it: the TYPE ships — declared, passed, stored, returned — and the pattern form ([ENG-323](https://linear.app/davewil/issue/ENG-323)) and `Map.Get` ([ENG-324](https://linear.app/davewil/issue/ENG-324)) are deferrals with reasons, each refused today by a diagnostic that says which half shipped. *Corrected 2026-09-04 from "decided 2026-08-25, unbuilt": it was found 2026-09-03 by ticket 67, when `map<atom, term>` was still refused, no feature file had it, and `check-status-claims.sh`'s entry had no `STANDARD-ENVIRONMENT.md` row to read a status from so the gate never probed it ([ENG-320](https://linear.app/davewil/issue/ENG-320)) — nine days decided with no row anywhere. The missing row was added the same evening, which is why F33's first edit added a duplicate one. Corrected 2026-12-05: `Map.Get` is built, with `Map.?Get` beside it — F81* |
| 67 — reserved qualifiers `List` and `Term` beside `Map`, the lowering table, the call-site collision check | **BUILT — F32, 2026-09-04** ([ENG-321](https://linear.app/davewil/issue/ENG-321)). Every collection operation is compiler-known and inlined at its site; no `List.beam` ships. F11's own `Shop.Collections.List` example did go red on the day and was renamed to `Shop.Collections.Ints` in the same commit — along with `pipeline.bs`, two doc blocks and two test assertions, seven sites rather than the two the issue predicted. Two of the issue's three mechanism premises were false when measured, both recorded in F32: the live refusal was `List is called but never imported`, not `unknown module`, and 48's reservation of `module Map` **did not exist**, so clause 2 was a build rather than an extension |
| Columns | **no decision owed.** Measured in parsetools 2.7.1: leex predefines `TokenCol` and `TokenLoc`, and yecc's `error_location` already defaults to `column`. `bs_lexer.xrl` writes `TokenLine` by choice. Since `line/1` is `element(2, T)`, the lexer's actions are the whole change in the parser; the cost is downstream, in the `~s:~p:` format strings and the Abstract Format annotations |
| 23 §5 — a JSON **encoding** of the term | **shipped 2026-09-15** — [F47](F47-diagnostic-json.md), `bsc --diagnostics json`, under the mapping ticket 77 ([ENG-372](https://linear.app/davewil/issue/ENG-372)) wrote the same day: the wire form is the platform's. The `ToJson<T>` obligation itself is [F50](F50-to-json.md), built 2026-09-15 ([ENG-375](https://linear.app/davewil/issue/ENG-375)). *Until 2026-09-15 this row read "blocked … owed and unwritten"* |

**And the thing worth not losing**: the residual *is* pasteable source. `heads/2` prints
the clause to add, `caller_head/3` the one the caller must write, F7 the missing arm.
**Corrected 2026-08-27: the opening sentence was measured false the day it was written** — of
eight residual shapes round-tripped, three were syntax errors, one raised `repeated_in_head`, and
one compiled in a spelling F22 exists to replace. **Corrected again 2026-09-03: F29 shipped later
on 2026-08-27 and made the sentence true, and this note then stood for a week saying the residual
was not yet pasteable while a green gate refuted it on every run.**
`compiler/bin/check-residual-pasteable.sh` round-trips eleven residual shapes — atoms, intervals,
records, lists, tuples, binaries, a many-headed residual — and records each one's verdict; every
entry in its `expected` table reads `clean`, which is F29's own done-when. So the claim below
holds for every shape the corpus has, not for atoms and products alone. 17c measured Gleam
printing *"The missing patterns are: False"* — prose, which a human reads and a tool cannot act on.
An editor action that inserts a clause derived from the residual **cannot be wrong**, because the
residual *is* the missing case. That is a reason to build 23 §1 for its own sake, and it holds
whether or not a server is ever written.

Nothing above was needed for the highlighting that shipped, which is itself evidence the map's
boundary is drawn in the right place.

**F3 was written ahead of F2, and F2 is why.** F2's own file says in bold that it must not be
implemented until the spelling of an interval pattern and the summarised form of a wide residual are
answered, and both are *"a decision, not a feature"*. The ordering rule then decides the rest:
records block all three exemplars where refinements block two, and ticket 26 closed on 2026-08-13
with four sections settled. The claim that *"F2's outcome will change what F3 should say"* was an
expectation with no probe behind it; F3 records it as an assumption and states where it would break.
