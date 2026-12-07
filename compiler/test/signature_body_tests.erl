%%% Scenarios: compiler/features/F87-a-signature-that-carries-its-body.md
-module(signature_body_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [run_cli/1, with_src/3]).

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
    %% The clause can never match, and the refusal has already said it cannot
    %% stand: a warning that it is unreachable would say the same thing twice.
    ?assertEqual(nomatch, string:find(Got, "unreachable")),
    ?assert(string:find(Got, "rc:1") =/= nomatch).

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
