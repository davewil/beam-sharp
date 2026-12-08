%%% Scenarios: compiler/features/F87-a-signature-that-carries-its-body.md
-module(signature_body_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [build_and_load/2, run_cli/1, with_src/3]).

%%% F87 — a signature followed by `->` and a body is the whole of a one-clause
%%% function (ticket 134).

%% One module, written twice: no parameter, one, two, a type variable, a body
%% of several lines with a bind, and one name at two arities.
tail() ->
    "private int Length(list<int> xs, int acc) {\n"
    "    ([], acc)          -> acc,\n"
    "    ([x, ..rest], acc) -> Length(rest, acc + 1)\n"
    "}\n".

named() ->
    "module Twin\n"
    "public int Answer()\n"
    "Answer() -> 42\n"
    "public int Double(int n)\n"
    "Double(n) -> n * 2\n"
    "public int Sub(int a, int b)\n"
    "Sub(a, b) -> a - b\n"
    "public T First<T>(T a, T b)\n"
    "First(a, b) -> a\n"
    "private int Area((int, int) sides)\n"
    "Area(sides) ->\n"
    "    var (w, h) = sides\n"
    "    w * h\n"
    "public int Floor(int w, int h)\n"
    "Floor(w, h) -> Area((w, h))\n"
    "public int Length(list<int> xs)\n"
    "Length(xs) -> Length(xs, 0)\n"
    ++ tail().

carried() ->
    "module Twin\n"
    "public int Answer() -> 42\n"
    "public int Double(int n) -> n * 2\n"
    "public int Sub(int a, int b) -> a - b\n"
    "public T First<T>(T a, T b) -> a\n"
    "private int Area((int, int) sides) ->\n"
    "    var (w, h) = sides\n"
    "    w * h\n"
    "public int Floor(int w, int h) -> Area((w, h))\n"
    "public int Length(list<int> xs) -> Length(xs, 0)\n"
    ++ tail().

%% Compile through the CLI into a fresh directory and hand back its outputs.
built(Src, Fun) ->
    with_src("twin.bs", Src,
             fun(Path, Out) ->
                     Got = run_cli("-o " ++ Out ++ " " ++ Path),
                     ?assert(string:find(Got, "rc:0") =/= nomatch),
                     Fun(Path, Out)
             end).

%% Positions differ by construction; a `file` attribute names the fixture path.
forms(Out) ->
    {ok, Forms} = file:consult(filename:join(Out, "Twin.abstr")),
    [erl_parse:map_anno(fun(_) -> 0 end, F)
     || F <- Forms, element(3, F) =/= file].

%% Compile through the CLI and hand back what it printed, with its exit code.
cli(Name, Src) -> cli(Name, Src, "").

cli(Name, Src, Flags) ->
    with_src(Name, Src,
             fun(Path, Out) -> run_cli(Flags ++ "-o " ++ Out ++ " " ++ Path) end).

errors(Got) -> length(string:split(Got, "error:", all)) - 1.

%% F87.1 — the two spellings are one module.
the_carried_form_emits_the_named_form_test() ->
    Named = built(named(), fun(_, Out) -> forms(Out) end),
    Carried = built(carried(), fun(_, Out) -> forms(Out) end),
    %% The written functions are there: an empty comparison proves nothing.
    Defined = [{N, A} || {function, _, N, A, _} <- Named],
    ?assertEqual([], [{'Answer', 0}, {'Double', 1}, {'Sub', 2}, {'First', 2},
                      {'Area', 1}, {'Floor', 2}, {'Length', 1}, {'Length', 2}]
                     -- Defined),
    ?assertEqual(Named, Carried),
    Exports = fun(Fs) -> [E || {attribute, _, export, E} <- Fs] end,
    ?assertEqual(Exports(Named), Exports(Carried)).

the_carried_form_runs_the_same_test() ->
    built(carried(),
          fun(_, Out) ->
                  code:add_patha(Out),
                  code:purge('Twin'),
                  {module, 'Twin'} = code:load_abs(filename:join(Out, "Twin")),
                  ?assertEqual(42, 'Twin':'Answer'()),
                  ?assertEqual(14, 'Twin':'Double'(7)),
                  ?assertEqual(2, 'Twin':'Sub'(5, 3)),
                  ?assertEqual(left, 'Twin':'First'(left, right)),
                  ?assertEqual(12, 'Twin':'Floor'(3, 4)),
                  ?assertEqual(3, 'Twin':'Length'([7, 8, 9])),
                  code:purge('Twin'),
                  code:delete('Twin')
          end).

%% F87.2 — the public API cannot tell them apart.
api(Src) ->
    with_src("twin.bs", Src,
             fun(Path, _Out) ->
                     Root = filename:dirname(filename:dirname(Path)),
                     run_cli("--src-root " ++ Root ++ " --api " ++ Path)
             end).

the_carried_form_has_the_named_forms_api_test() ->
    Named = api(named()),
    ?assert(string:find(Named, "rc:0") =/= nomatch),
    ?assert(string:find(Named, "Double") =/= nomatch),
    ?assertEqual(Named, api(carried())).

%% F87.3 — the signature and its body are the whole of the function. The
%% refusal points at the stray clause's own line, and is the only error.
beside() ->
    "module Sign\n"
    "public int Sign(int n) -> 1\n"
    "Sign(0) -> 0\n".

a_named_clause_beside_a_carried_body_is_refused_test() ->
    Got = cli("sign.bs", beside()),
    ?assert(string:find(Got, "sign.bs:3:1: error: Sign has its body on its signature, "
                             "so this clause is outside it") =/= nomatch),
    ?assert(string:find(Got, "write them all in a block") =/= nomatch),
    ?assertEqual(1, errors(Got)),
    ?assert(string:find(Got, "rc:1") =/= nomatch).

%% Coverage is judged as written, as it is beside a block (F63): the stray
%% clause stays among the clauses, so the one that can never match says so.
a_stray_clause_is_judged_as_one_beside_a_block_is_test() ->
    Block = cli("sign.bs",
                "module Sign\n"
                "public int Sign(int n) {\n"
                "    (n) -> 1\n"
                "}\n"
                "Sign(0) -> 0\n"),
    ?assert(string:find(Block, "warning: clause 2 of Sign is unreachable") =/= nomatch),
    Below = cli("sign.bs", beside()),
    ?assert(string:find(Below, "sign.bs:3:1: warning: clause 2 of Sign is unreachable")
            =/= nomatch),
    Above = cli("sign.bs",
                "module Sign\n"
                "Sign(n) -> 0\n"
                "public int Sign(int n) -> 1\n"),
    ?assert(string:find(Above, "sign.bs:3:24: warning: clause 2 of Sign is unreachable")
            =/= nomatch).

%% The clause is refused wherever it stands, before the signature too.
a_named_clause_above_a_carried_body_is_refused_test() ->
    Got = cli("sign.bs",
              "module Sign\n"
              "Sign(0) -> 0\n"
              "public int Sign(int n) -> 1\n"),
    ?assert(string:find(Got, "sign.bs:2:1: error: Sign has its body on its signature")
            =/= nomatch),
    ?assertEqual(1, errors(Got)).

%% F87.4 — the body reaches a parameter by its name, so each has one.
unnamed() ->
    "module Plot\n"
    "public int Area(int, int height) -> height\n".

a_parameter_with_no_name_is_refused_test() ->
    Got = cli("plot.bs", unnamed()),
    ?assert(string:find(Got, "plot.bs:2:") =/= nomatch),
    ?assert(string:find(Got, "error: Area has its body on its signature, and its "
                             "parameter 1 has no name") =/= nomatch),
    ?assertEqual(1, errors(Got)),
    ?assert(string:find(Got, "rc:1") =/= nomatch).

%% What the checker collects from the clause is withheld until the parameter
%% is named. The parser stands a placeholder where the name would bind, and
%% over a closed type the placeholder once read as a `_` that "discards cases
%% the compiler can name", of a `_` nobody wrote.
no_name_is_the_only_error_over_a_closed_type_test() ->
    Got = cli("pick.bs",
              "module Pick\n"
              "type Two = :a | :b\n"
              "public int Go(Two) -> 1\n"),
    ?assert(string:find(Got, "pick.bs:3:12: error: Go has its body on its signature, "
                             "and its parameter 1 has no name") =/= nomatch),
    ?assertEqual(1, errors(Got)),
    ?assertEqual(nomatch, string:find(Got, "discards")).

%% The refusal stands at the signature wherever the arrow was written.
no_name_is_refused_at_the_signature_test() ->
    Got = cli("plot.bs",
              "module Plot\n"
              "public int Area(int, int height)\n"
              "    -> height\n"),
    ?assert(string:find(Got, "plot.bs:2:12: error: Area has its body on its signature")
            =/= nomatch),
    ?assertEqual(1, errors(Got)).

%% Two findings do not read the placeholder, so each is reported beside the
%% refusal: a named clause written beside the body, and an `assert` outside a
%% test.
no_name_and_a_stray_clause_are_both_refused_test() ->
    Got = cli("plot.bs", unnamed() ++ "Area(0, h) -> h\n"),
    ?assert(string:find(Got, "plot.bs:2:12: error: Area has its body on its signature, "
                             "and its parameter 1 has no name") =/= nomatch),
    ?assert(string:find(Got, "plot.bs:3:1: error: Area has its body on its signature, "
                             "so this clause is outside it") =/= nomatch),
    ?assertEqual(2, errors(Got)).

no_name_and_an_assert_are_both_refused_test() ->
    Got = cli("plot.bs",
              "module Plot\n"
              "public int Area(int) -> assert 1 == 1\n"),
    ?assert(string:find(Got, "plot.bs:2:12: error: Area has its body on its signature, "
                             "and its parameter 1 has no name") =/= nomatch),
    ?assert(string:find(Got, "plot.bs:2:25: error: Area asserts, and only a test may")
            =/= nomatch),
    ?assertEqual(2, errors(Got)).

%% Each unnamed parameter is refused, by its own position.
each_parameter_with_no_name_is_refused_test() ->
    Got = cli("plot.bs",
              "module Plot\n"
              "public int Area(int, int) -> 1\n"),
    ?assert(string:find(Got, "its parameter 1 has no name") =/= nomatch),
    ?assert(string:find(Got, "its parameter 2 has no name") =/= nomatch),
    ?assertEqual(2, errors(Got)).

%% The named form keeps the right to leave a parameter unnamed: the head binds.
an_unnamed_parameter_stays_legal_in_the_named_form_test() ->
    Got = with_src("plot.bs",
                   "module Plot\n"
                   "public int Area(int, int)\n"
                   "Area(w, h) -> w * h\n",
                   fun(Path, Out) -> run_cli("-o " ++ Out ++ " " ++ Path ++ " Area 3 4") end),
    ?assert(string:find(Got, "12\nrc:0") =/= nomatch).

%% F87.5 — another arity is another function, and each keeps its own form.
another_arity_beside_a_carried_body_compiles_test() ->
    Src = "module Count\n"
          "public int Length(list<int> xs) -> Length(xs, 0)\n"
          ++ tail() ++
          "public int Length(list<int> xs, int from, int scale)\n"
          "Length(xs, from, scale) -> Length(xs, from) * scale\n",
    with_src("count.bs", Src,
             fun(Path, Out) ->
                     One = run_cli("-o " ++ Out ++ " " ++ Path ++ " Length \"[7,8,9]\""),
                     ?assert(string:find(One, "3\nrc:0") =/= nomatch),
                     Three = run_cli("-o " ++ Out ++ " " ++ Path ++ " Length \"[7,8,9]\" 1 10"),
                     ?assert(string:find(Three, "40\nrc:0") =/= nomatch)
             end).

%% F87.6 — a diagnostic that prints a clause to add prints an arm, since a
%% second clause makes the function a block, and says so.
a_rejected_argument_offers_an_arm_and_a_block_test() ->
    Got = cli("calls.bs",
              "module Calls\n"
              "type Two = :a | :b\n"
              "type Three = :a | :b | :c\n"
              "private atom Pick(Two x) {\n"
              "    (:a) -> :one,\n"
              "    (:b) -> :two\n"
              "}\n"
              "public atom Go(Three y) -> Pick(y)\n"),
    ?assert(string:find(Got, "Go hands Pick an argument it does not accept") =/= nomatch),
    ?assert(string:find(Got, "    (:c) -> ...") =/= nomatch),
    ?assertEqual(nomatch, string:find(Got, "Go(:c)")),
    ?assert(string:find(Got, "Go has its body on its signature") =/= nomatch),
    ?assert(string:find(Got, "in a block") =/= nomatch).

a_numeric_union_advises_arms_and_a_block_test() ->
    Got = cli("pence.bs",
              "module Pence\n"
              "public int Owed(int | float amount) -> amount * 100\n"),
    ?assert(string:find(Got, "    (int amount) -> ...") =/= nomatch),
    ?assert(string:find(Got, "    (float amount) -> ...") =/= nomatch),
    ?assertEqual(nomatch, string:find(Got, "Owed(int")),
    ?assert(string:find(Got, "Owed has its body on its signature") =/= nomatch).

%% The named form's advice is untouched: a head, and no word of a block.
the_named_form_keeps_its_own_advice_test() ->
    Got = cli("pence.bs",
              "module Pence\n"
              "public int Owed(int | float amount)\n"
              "Owed(amount) -> amount * 100\n"),
    ?assert(string:find(Got, "    Owed(int amount) -> ...") =/= nomatch),
    ?assertEqual(nomatch, string:find(Got, "body on its signature")).

%% F87.7 — a body runs to the next declaration, whatever it ends in.
a_body_ends_where_the_next_declaration_begins_test() ->
    Src = "module Bodies\n"
          "private int Apply(fn(int) -> int f, int v) -> f(v)\n"
          "public int Go(int n) ->\n"
          "    var step = n + 1\n"
          "    Apply((x) => x * step, n)\n"
          "public int Pick(int n) -> n switch { 1 => 10, _ => 20 }\n"
          "public int Last(int n) -> n\n",
    with_src("bodies.bs", Src,
             fun(Path, Out) ->
                     [?assert(string:find(run_cli("-o " ++ Out ++ " " ++ Path ++ " " ++ Call),
                                          Want ++ "\nrc:0") =/= nomatch)
                      || {Call, Want} <- [{"Go 3", "12"}, {"Pick 1", "10"}, {"Pick 5", "20"},
                                          {"Last 7", "7"}]]
             end).

a_body_ending_in_a_lambda_ends_at_the_next_declaration_test() ->
    Src = "module Adders\n"
          "private fn(int) -> int Adder(int n) -> (x) => x + n\n"
          "public int Go(int n) ->\n"
          "    var add = Adder(n)\n"
          "    add(10)\n",
    with_src("adders.bs", Src,
             fun(Path, Out) ->
                     ?assert(string:find(run_cli("-o " ++ Out ++ " " ++ Path ++ " Go 3"),
                                         "13\nrc:0") =/= nomatch)
             end).

%% F87.8 — the signature holds names, not patterns: a guard belongs to a block.
a_guard_after_the_signature_is_a_syntax_error_test() ->
    Got = cli("sign.bs",
              "module Sign\n"
              "public int Sign(int n) when n > 0 -> 1\n"),
    ?assert(string:find(Got, "sign.bs:2:") =/= nomatch),
    ?assert(string:find(Got, "syntax error before: 'when'") =/= nomatch),
    ?assert(string:find(Got, "rc:1") =/= nomatch).

%% F87.9 — each refusal carries its tag on the machine channel.
the_refusals_carry_their_tags_test() ->
    Beside = cli("sign.bs", beside(), "--diagnostics json "),
    ?assert(string:find(Beside, "\"tag\":\"clause_beside_body\"") =/= nomatch),
    Unnamed = cli("plot.bs", unnamed(), "--diagnostics json "),
    ?assert(string:find(Unnamed, "\"tag\":\"body_needs_parameter_name\"") =/= nomatch),
    ?assert(string:find(Unnamed, "\"parameter\":1") =/= nomatch).

%% A diagnostic that advises a block says why on the machine channel too, under
%% a key of its own: `form` already names a record expression's kind.
the_block_advice_is_on_the_machine_channel_test() ->
    Got = cli("pence.bs",
              "module Pence\n"
              "public int Owed(int | float amount) -> amount * 100\n",
              "--diagnostics json "),
    ?assert(string:find(Got, "\"body\":\"on_signature\"") =/= nomatch),
    ?assertEqual(nomatch, string:find(Got, "\"form\"")).

%% F87.6, the other half: the line is for a clause to add. A diagnostic that
%% prints none, here an argument no parameter of the caller reaches, says
%% nothing about a block on either channel.
no_clause_to_add_means_no_block_advice_test() ->
    Src = "module Sums\n"
          "public int Total(list<int> xs) {\n"
          "    ([]) -> 0,\n"
          "    ([x, ..r]) -> x + Total(r)\n"
          "}\n"
          "public int Wrong() -> Total(:nope)\n",
    Prose = cli("sums.bs", Src),
    ?assert(string:find(Prose, "sums.bs:6:23: error: Wrong hands Total") =/= nomatch),
    ?assertEqual(nomatch, string:find(Prose, "has its body on its signature")),
    Json = cli("sums.bs", Src, "--diagnostics json "),
    ?assert(string:find(Json, "\"caller_head\":\"none\"") =/= nomatch),
    ?assertEqual(nomatch, string:find(Json, "\"body\"")).

%% The same for a numeric union no parameter carries: the advice is to dispatch
%% where the value enters, and there is no arm to put in a block.
a_union_on_no_parameter_gets_no_block_advice_test() ->
    Src = "module Pence\n"
          "private int | float Rate() -> 2\n"
          "public int Owed() -> Rate() * 100\n",
    Prose = cli("pence.bs", Src),
    ?assert(string:find(Prose, "pence.bs:3:29: error: `*` in Owed has `int | float`")
            =/= nomatch),
    ?assert(string:find(Prose, "Dispatch the parts where the value enters") =/= nomatch),
    ?assertEqual(nomatch, string:find(Prose, "has its body on its signature")),
    Json = cli("pence.bs", Src, "--diagnostics json "),
    ?assert(string:find(Json, "\"heads\":[]") =/= nomatch),
    ?assertEqual(nomatch, string:find(Json, "\"body\"")).

%% A stray clause keeps its own faults beside the refusal. A catch-all over a
%% closed type prints the arms to write in its place, so it is told where they
%% go.
a_stray_catch_all_is_offered_its_arms_in_a_block_test() ->
    Got = cli("pick.bs",
              "module Pick\n"
              "Pick(_) -> 2\n"
              "public int Pick(:a | :b k) -> 1\n"),
    ?assert(string:find(Got, "pick.bs:2:1: error: Pick has its body on its signature, "
                             "so this clause is outside it") =/= nomatch),
    ?assert(string:find(Got, "pick.bs:2:1: error: Pick discards cases the compiler can name")
            =/= nomatch),
    ?assert(string:find(Got, "    (:a) -> ...\n    (:b) -> ...\n") =/= nomatch),
    ?assert(string:find(Got, "  Pick has its body on its signature. To add a clause, "
                             "write its clauses\n  in a block after the signature.\n")
            =/= nomatch),
    ?assertEqual(2, errors(Got)),
    ?assert(string:find(Got, "rc:1") =/= nomatch).

%% F87.10 — one signature per name and arity, whatever form each takes.
a_second_signature_is_refused_in_any_form_test() ->
    Carried = "public int Sign(int n) -> 1\n",
    Named   = "public int Sign(int n)\nSign(n) -> 1\n",
    Block   = "public int Sign(int n) {\n    (n) -> 1\n}\n",
    [begin
         Got = cli("sign.bs", "module Sign\n" ++ First ++ Second),
         ?assertEqual(1, length(string:split(Got, "Sign/1 is declared more than once", all)) - 1),
         ?assert(string:find(Got, "rc:1") =/= nomatch)
     end || {First, Second} <- [{Carried, Carried}, {Carried, Named}, {Named, Carried},
                                {Carried, Block}, {Block, Carried}]].

%%% F87.11 — beside a `test` declaration (F86). Neither form ends in a
%%% terminator, so each body here ends where the other declaration begins:
%%% after a bare name, a call, a lambda and a `switch`, and a test's last
%%% `assert a == b` before a signature with no visibility keyword. A test
%%% ending in `raises name` there is the layout F86 leaves.
among_tests() ->
    "module Meet\n"
    "public int Id(int n) -> n\n"
    "test \"after a bare name\" ->\n"
    "    assert Id(3) == 3\n"
    "public int Twice(int n) -> Id(n) + Id(n)\n"
    "test \"after a call\" ->\n"
    "    assert Twice(2) == 4\n"
    "private fn(int) -> int Adder(int n) -> (x) => x + n\n"
    "test \"after a lambda\" ->\n"
    "    var add = Adder(1)\n"
    "    assert add(2) == 3\n"
    "public int Pick(int n) -> n switch { 1 => 10, _ => 20 }\n"
    "test \"after a switch\" ->\n"
    "    assert Pick(1) == 10\n"
    "int Unmarked(int n) -> n + 1\n"
    "test \"an unmarked signature after a test\" ->\n"
    "    assert Unmarked(1) == 2\n".

a_body_on_a_signature_and_a_test_end_at_each_other_test() ->
    M = build_and_load(among_tests(), 'Meet'),
    Exports = M:module_info(exports),
    ?assertEqual([], [F || F <- [{'Id', 1}, {'Twice', 1}, {'Pick', 1},
                                 {'after a bare name_test', 0}, {'after a call_test', 0},
                                 {'after a lambda_test', 0}, {'after a switch_test', 0},
                                 {'an unmarked signature after a test_test', 0}],
                          not lists:member(F, Exports)]),
    ?assertEqual(ok, eunit:test(M, [no_tty])),
    ?assertEqual(20, M:'Pick'(7)).
