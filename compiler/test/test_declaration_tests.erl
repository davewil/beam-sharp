%%% Scenarios: compiler/features/F86-a-test-is-a-declaration.md
%%% A test declaration is run here as EUnit would: its emitted '<name>_test'/0
%%% is called, and a failure is read as the EUnit term it raises.

-module(test_declaration_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [build_and_load/2, errors/1, with_src/3, run_cli/1]).

%%% ---------------------------------------------------------------------------
%%% Fixtures
%%% ---------------------------------------------------------------------------

%% Two functions under test, one returning and one raising, so each assert
%% form has a passing and a failing case against code that is not the test.
sums_src(Tests) ->
    "module Sums\n"
    "public int Total(list<int> xs)\n"
    "Total(xs) -> List.Sum(xs)\n"
    "public int Halve(int n)\n"
    "Halve(n) when n % 2 == 0 -> n / 2\n"
    "Halve(n) -> raise (:odd, n)\n"
    ++ Tests.

outcome(M, Test) ->
    try M:Test() of
        V -> {returned, V}
    catch
        Class:Reason -> {Class, Reason}
    end.

%% EUnit's report is a list of pairs; read one by its key.
part(Key, {error, {_Kind, Info}}) -> proplists:get_value(Key, Info).

kind({error, {Kind, _}}) -> Kind.

%%% ---------------------------------------------------------------------------
%%% F86.1 — a test is an exported '<name>_test'/0 that EUnit finds
%%% ---------------------------------------------------------------------------

a_test_is_an_exported_function_named_for_eunit_test() ->
    M = build_and_load(sums_src("test \"adds\" ->\n"
                                "    assert Total([1, 2]) == 3\n"), 'Sums'),
    ?assert(lists:member({'adds_test', 0}, M:module_info(exports))),
    ?assertMatch({returned, _}, outcome(M, 'adds_test')).

%% EUnit itself, not a stand-in for it: the name with spaces is found and run.
eunit_finds_and_passes_a_named_test_test() ->
    M = build_and_load(sums_src("test \"a list of two adds up\" ->\n"
                                "    assert Total([1, 2]) == 3\n"), 'Sums'),
    ?assertEqual(ok, eunit:test(M, [no_tty])),
    ?assert(lists:member({'a list of two adds up_test', 0}, M:module_info(exports))).

%%% ---------------------------------------------------------------------------
%%% F86.2 — a failing `assert a == b` is EUnit's assertEqual
%%% ---------------------------------------------------------------------------

a_failing_equality_reports_both_sides_and_the_source_test() ->
    M = build_and_load(sums_src("test \"adds\" ->\n"
                                "    assert Total([1, 2]) == 4\n"), 'Sums'),
    R = outcome(M, 'adds_test'),
    ?assertEqual(assertEqual, kind(R)),
    ?assertEqual('Sums', part(module, R)),
    ?assertEqual(8, part(line, R)),
    ?assertEqual("Total([1, 2])", part(expression, R)),
    ?assertEqual(4, part(expected, R)),
    ?assertEqual(3, part(value, R)).

%%% ---------------------------------------------------------------------------
%%% F86.3 — a failing `assert e` is EUnit's assert
%%% ---------------------------------------------------------------------------

a_failing_bool_assert_reports_the_expression_test() ->
    M = build_and_load(sums_src("test \"is big\" ->\n"
                                "    assert Total([1, 2]) > 10\n"), 'Sums'),
    R = outcome(M, 'is big_test'),
    ?assertEqual(assert, kind(R)),
    ?assertEqual("Total([1, 2]) > 10", part(expression, R)),
    ?assertEqual(true, part(expected, R)),
    ?assertEqual(false, part(value, R)).

a_passing_bool_assert_returns_test() ->
    M = build_and_load(sums_src("test \"is small\" ->\n"
                                "    assert Total([1, 2]) < 10\n"), 'Sums'),
    ?assertMatch({returned, _}, outcome(M, 'is small_test')).

%%% ---------------------------------------------------------------------------
%%% F86.4–6 — `assert e raises p`
%%% ---------------------------------------------------------------------------

an_expected_raise_passes_test() ->
    M = build_and_load(sums_src("test \"odd\" ->\n"
                                "    assert Halve(3) raises (:odd, _)\n"), 'Sums'),
    ?assertMatch({returned, _}, outcome(M, 'odd_test')).

an_expected_raise_matches_literals_in_the_pattern_test() ->
    M = build_and_load(sums_src("test \"odd\" ->\n"
                                "    assert Halve(3) raises (:odd, 3)\n"), 'Sums'),
    ?assertMatch({returned, _}, outcome(M, 'odd_test')).

a_return_where_a_raise_was_expected_fails_test() ->
    M = build_and_load(sums_src("test \"odd\" ->\n"
                                "    assert Halve(4) raises (:odd, _)\n"), 'Sums'),
    R = outcome(M, 'odd_test'),
    ?assertEqual(assertException, kind(R)),
    ?assertEqual("Halve(4)", part(expression, R)),
    ?assertEqual("(:odd, _)", part(pattern, R)),
    ?assertEqual(2, part(unexpected_success, R)).

a_different_raise_fails_and_names_it_test() ->
    M = build_and_load(sums_src("test \"odd\" ->\n"
                                "    assert Halve(3) raises (:odd, 5)\n"), 'Sums'),
    R = outcome(M, 'odd_test'),
    ?assertEqual(assertException, kind(R)),
    ?assertMatch({error, {odd, 3}, _}, part(unexpected_exception, R)).

%%% ---------------------------------------------------------------------------
%%% F86.7–10 — what is refused
%%% ---------------------------------------------------------------------------

an_assert_outside_a_test_is_refused_test() ->
    Src = sums_src("public :ok Check()\n"
                   "Check() -> assert Total([1]) == 1\n"),
    ?assertMatch([{error, _, 'Check', assert_outside_test} | _], errors(Src)).

%% The refusal is the one report: the assert is not then also the `:ok` an
%% `int` function was not declared to return.
an_assert_outside_a_test_is_its_one_refusal_test() ->
    Src = sums_src("public int Checked(int n)\n"
                   "Checked(n) -> assert n > 0\n"),
    ?assertMatch([{error, _, 'Checked', assert_outside_test}], errors(Src)).

an_assert_over_a_non_bool_is_refused_test() ->
    Src = sums_src("test \"sum\" ->\n"
                   "    assert Total([1, 2])\n"),
    ?assertMatch([{error, _, _, {in_test, "sum", {assert_not_bool, _}}} | _], errors(Src)).

two_tests_with_one_name_are_refused_test() ->
    Src = sums_src("test \"adds\" ->\n"
                   "    assert Total([1]) == 1\n"
                   "test \"adds\" ->\n"
                   "    assert Total([2]) == 2\n"),
    ?assertMatch([{error, _, _, {duplicate_test, "adds"}} | _], errors(Src)).

a_test_body_is_type_checked_test() ->
    Src = sums_src("test \"wrong\" ->\n"
                   "    assert Total(:nope) == 1\n"),
    %% The call sits on line 8 (sums_src is six lines, the test's head
    %% the seventh), its argument at column 12; it is the only error.
    ?assertMatch([{error, {8, 12}, 'wrong_test',
                   {in_test, "wrong", {arg_not_accepted, 'Total', 1, _, _}}}],
                 errors(Src)).

%%% ---------------------------------------------------------------------------
%%% F86.11 — a test is not part of the API
%%% ---------------------------------------------------------------------------

a_test_is_not_listed_by_api_test() ->
    Src = sums_src("test \"adds\" ->\n"
                   "    assert Total([1, 2]) == 3\n"),
    Out = with_src("Sums.bs", Src,
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " --api " ++ filename:dirname(Path))
                   end),
    ?assert(string:find(Out, "Total") =/= nomatch),
    ?assertEqual(nomatch, string:find(Out, "adds")).

%%% ---------------------------------------------------------------------------
%%% F86.12 — a body of several lines
%%% ---------------------------------------------------------------------------

a_test_body_runs_each_line_with_its_bindings_test() ->
    M = build_and_load(sums_src("test \"halves\" ->\n"
                                "    var h = Halve(8)\n"
                                "    assert h == 4\n"
                                "    assert Halve(h) == 3\n"), 'Sums'),
    R = outcome(M, 'halves_test'),
    ?assertEqual(assertEqual, kind(R)),
    ?assertEqual("Halve(h)", part(expression, R)),
    ?assertEqual(2, part(value, R)).


%%% ---------------------------------------------------------------------------
%%% F86.13 — a test named for a declared function
%%% ---------------------------------------------------------------------------

%% A test named "X" is the function X_test/0; a function of that name and arity
%% beside it would become one function with the test's clause unreachable.
a_test_named_for_an_existing_function_is_refused_test() ->
    Src = sums_src("public :ok Adds_test()\n"
                   "Adds_test() -> :ok\n"
                   "test \"Adds\" ->\n"
                   "    assert Total([1]) == 1\n"),
    ?assertMatch([{error, _, 'Adds_test', {test_name_taken, "Adds"}} | _], errors(Src)).

%%% ---------------------------------------------------------------------------
%%% F86.14 — comments are not an assertion's text
%%% ---------------------------------------------------------------------------

%% The lexer skips a `//` comment, so the text cut up to the next token must
%% drop the ones it crosses, and keep a `//` inside a string.
a_comment_after_an_assert_is_not_its_text_test() ->
    M = build_and_load(sums_src("test \"big\" ->\n"
                                "    assert Total([1, 2]) > 10 // too small\n"
                                "// the next test\n"
                                "test \"odd\" ->\n"
                                "    assert Halve(4) raises (:odd, _) // even\n"
                                "// done\n"
                                "test \"slashes\" ->\n"
                                "    assert \"http://x\" == \"y\" // no\n"), 'Sums'),
    ?assertEqual("Total([1, 2]) > 10", part(expression, outcome(M, 'big_test'))),
    ?assertEqual("(:odd, _)", part(pattern, outcome(M, 'odd_test'))),
    ?assertEqual("\"http://x\"", part(expression, outcome(M, 'slashes_test'))).

%%% ---------------------------------------------------------------------------
%%% F86.15 — a diagnostic names a test by its own name
%%% ---------------------------------------------------------------------------

%% The machine channel keeps `function` the emitted name; the text says which
%% test, since `wrong_test` is nowhere in the source.
a_diagnostic_in_a_test_names_the_test_test() ->
    Src = sums_src("test \"wrong\" ->\n"
                   "    assert Total(:nope) == 1\n"),
    Out = with_src("Sums.bs", Src,
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " " ++ filename:dirname(Path))
                   end),
    ?assertNotEqual(nomatch, string:find(Out, "error: the test \"wrong\" hands Total")),
    ?assertEqual(nomatch, string:find(Out, "wrong_test")).

a_users_own_test_function_keeps_its_name_test() ->
    Src = sums_src("public :ok Old_test()\n"
                   "Old_test() -> Total(:nope)\n"),
    Out = with_src("Sums.bs", Src,
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " " ++ filename:dirname(Path))
                   end),
    ?assertNotEqual(nomatch, string:find(Out, "error: Old_test hands Total")).

a_test_in_index_is_refused_as_a_test_test() ->
    Src = "module Sums\n"
          "test \"wrong\" ->\n"
          "    assert 1 == 1\n",
    Out = with_src("index.bs", Src,
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " " ++ filename:dirname(Path))
                   end),
    ?assertNotEqual(nomatch, string:find(Out, "error: the test \"wrong\" is in index.bs")),
    ?assertEqual(nomatch, string:find(Out, "wrong_test")).

%% A test's name is any text, and a message prints the function with `~s`,
%% which refuses a character past Latin-1: the compiler crashed here.
a_diagnostic_names_a_test_past_latin1_test() ->
    Src = sums_src("test \"caf\xc3\xa9 \xe2\x80\x93 \xc4\x81\" ->\n"
                   "    assert Total(:nope) == 1\n"),
    Out = with_src("Sums.bs", Src,
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " " ++ filename:dirname(Path))
                   end),
    ?assertEqual(nomatch, string:find(Out, "exception error")),
    ?assertNotEqual(nomatch, string:find(Out, "error: the test \"caf")).

%%% ---------------------------------------------------------------------------
%%% F86.16 — a `raises` pattern is an arm's pattern
%%% ---------------------------------------------------------------------------

%% `== n` reads n, as in a switch arm; the emitter once lowered n to an unused
%% `_N`, so the pin bound fresh and the test passed whatever was raised.
a_pin_in_a_raises_pattern_compares_test() ->
    M = build_and_load(sums_src("test \"pinned, wrong\" ->\n"
                                "    var n = 3\n"
                                "    assert Halve(5) raises (:odd, == n)\n"
                                "test \"pinned, right\" ->\n"
                                "    var n = 5\n"
                                "    assert Halve(5) raises (:odd, == n)\n"), 'Sums'),
    ?assertEqual(assertException, kind(outcome(M, 'pinned, wrong_test'))),
    ?assertMatch({returned, _}, outcome(M, 'pinned, right_test')).

a_raises_pattern_may_not_rebind_a_name_test() ->
    Src = sums_src("test \"rebinds\" ->\n"
                   "    var n = 3\n"
                   "    assert Halve(5) raises (:odd, n)\n"),
    ?assertMatch([{error, _, _, {in_test, "rebinds", {rebinding, n}}} | _], errors(Src)).

%%% ---------------------------------------------------------------------------
%%% F86.17 — the cases the first build missed
%%% ---------------------------------------------------------------------------

two_tests_of_one_name_in_two_files_are_refused_test() ->
    Out = with_src("Sums.bs", sums_src(""),
                   fun(Path, Root) ->
                           Dir = filename:dirname(Path),
                           ok = file:write_file(filename:join(Dir, "a_test.bs"),
                                                "test \"same\" ->\n    assert Total([1]) == 1\n"),
                           ok = file:write_file(filename:join(Dir, "b_test.bs"),
                                                "test \"same\" ->\n    assert Total([2]) == 2\n"),
                           run_cli("--src-root " ++ Root ++ " " ++ Dir)
                   end),
    ?assertNotEqual(nomatch, string:find(Out, "two tests in this module are named \"same\"")),
    ?assertEqual(nomatch, string:find(Out, "already defined")).

%% Parentheses are not in the tree, so the text was cut at the `==` inside them.
a_parenthesised_equality_reports_its_left_side_test() ->
    M = build_and_load(sums_src("test \"paren\" ->\n"
                                "    assert (Total([1, 2]) == 4)\n"), 'Sums'),
    ?assertEqual("Total([1, 2])", part(expression, outcome(M, 'paren_test'))).

an_assert_in_a_guard_is_refused_test() ->
    Src = sums_src("public int Pos(int n)\n"
                   "Pos(n) when assert n > 0 -> n\n"
                   "Pos(n) -> 0\n"),
    ?assertMatch([{error, _, 'Pos', assert_outside_test} | _], errors(Src)).

%%% ---------------------------------------------------------------------------
%%% F86.18 — the cases the second review found
%%% ---------------------------------------------------------------------------

%% The parentheses are counted as tokens: one inside a template's hole is
%% text, and counting it would trim the wrong side or none.
a_paren_inside_a_template_is_not_counted_test() ->
    M = build_and_load(sums_src("public string Id(string s)\n"
                                "Id(s) -> s\n"
                                "test \"open\" ->\n"
                                "    assert ($\"{Id(\"(\")}\", 1) == (\"x\", 1)\n"
                                "test \"close\" ->\n"
                                "    assert ($\"{Id(\")\")}\" == \"y\")\n"), 'Sums'),
    ?assertEqual("($\"{Id(\"(\")}\", 1)", part(expression, outcome(M, 'open_test'))),
    ?assertEqual("$\"{Id(\")\")}\"", part(expression, outcome(M, 'close_test'))).

%% A raises pattern is a pattern: a type prefix nested inside it is refused as
%% it is in an arm, not handed to the emitter.
a_nested_type_prefix_in_a_raises_pattern_is_refused_test() ->
    Out = with_src("Sums.bs", sums_src("test \"typed\" ->\n"
                                       "    assert Halve(5) raises (:odd, int k)\n"),
                   fun(Path, Root) ->
                           run_cli("--src-root " ++ Root ++ " " ++ filename:dirname(Path))
                   end),
    ?assertNotEqual(nomatch, string:find(Out, "error: the test \"typed\" matches a raise")),
    ?assertNotEqual(nomatch, string:find(Out, "(:odd, == n)")),
    ?assertEqual(nomatch, string:find(Out, "exception error")).

%% A comparison nested in a raises pattern is refused in the same words: the
%% arm's advice, a `when` guard, has nowhere to go in an assert.
a_comparison_in_a_raises_pattern_is_refused_test() ->
    Src = sums_src("test \"compared\" ->\n"
                   "    assert Halve(5) raises (:odd, > 3)\n"),
    ?assertMatch([{error, _, _, {in_test, "compared", {raises_pattern_nested, _}}}],
                 errors(Src)).

%% A raises pattern's segment is sized as an arm's is (F7.18): by a name bound
%% before the assert, and never a sibling position, which used to reach the
%% author as erlc's `variable 'Len' is unbound` (ENG-1169).
a_raises_pattern_sized_by_a_sibling_is_refused_test() ->
    Src = sums_src("test \"sized\" ->\n"
                   "    assert Halve(5) raises (len, <<p:len, _>>)\n"),
    ?assertMatch([{error, _, _, {in_test, "sized", {segment_size_not_bound, len, _}}}],
                 errors(Src)),
    Outer = sums_src("test \"outer\" ->\n"
                     "    var len = 1\n"
                     "    assert Halve(5) raises (:odd, <<p:len, _>>)\n"),
    %% It compiles; (:odd, 5) carries no binary, so the assert itself fails.
    M = build_and_load(Outer, 'Sums'),
    ?assertEqual(assertException, kind(outcome(M, 'outer_test'))).

%% A raises pattern's names belong to its own assert: two asserts in one test
%% may bind the same name.
two_raises_patterns_may_bind_one_name_test() ->
    M = build_and_load(sums_src("test \"twice\" ->\n"
                                "    assert Halve(5) raises (:odd, m)\n"
                                "    assert Halve(7) raises (:odd, m)\n"), 'Sums'),
    ?assertMatch({returned, _}, outcome(M, 'twice_test')).

%% leex counts a character past ASCII by its UTF-8 width and a source file
%% arrives as bytes, so a token's column runs ahead of its byte position by
%% two for each `é`; the text is cut at the position the column names.
non_ascii_text_before_the_split_is_cut_where_it_is_test() ->
    M = build_and_load(sums_src("public string Id(string s)\n"
                                "Id(s) -> s\n"
                                "public int Say(string s)\n"
                                "Say(s) -> raise s\n"
                                "test \"eq\" ->\n"
                                "    assert Id(\"\xc3\xa9 \xe2\x80\x93\") == \"e\"\n"
                                "test \"raises\" ->\n"
                                "    assert Say(\"\xc3\xa9\") raises \"x\"\n"), 'Sums'),
    ?assertEqual("Id(\"\x{e9} \x{2013}\")", part(expression, outcome(M, 'eq_test'))),
    R = outcome(M, 'raises_test'),
    ?assertEqual("Say(\"\x{e9}\")", part(expression, R)),
    ?assertEqual("\"x\"", part(pattern, R)).

%%% ---------------------------------------------------------------------------
%%% F86.19 — a test is credited by its function's name and arity
%%% ---------------------------------------------------------------------------

%% A test is its function of no arguments: a user's function of the same name
%% at another arity is not the test, and a diagnostic in it names itself.
a_same_named_function_of_another_arity_is_not_the_test_test() ->
    Src = sums_src("public int Adds_test(int x)\n"
                   "Adds_test(x) -> Total(:nope)\n"
                   "test \"Adds\" ->\n"
                   "    assert Total([1]) == 1\n"),
    ?assertMatch([{error, _, 'Adds_test', {arg_not_accepted, 'Total', 1, _, _}}], errors(Src)).

%%% ---------------------------------------------------------------------------
%%% F86.20 — a raises pattern's pin reads the name it pins
%%% ---------------------------------------------------------------------------

%% A `raises` pattern's pin of an earlier position reads it, as an arm's does;
%% the binder once lowered to `_A`, so the pin matched anything.
a_raises_pin_of_an_earlier_position_compares_test() ->
    M = build_and_load(sums_src("public int Boom(int n)\n"
                                "Boom(n) -> raise (n, n + 1)\n"
                                "test \"pair\" ->\n"
                                "    assert Boom(1) raises (a, == a)\n"), 'Sums'),
    ?assertEqual(assertException, kind(outcome(M, 'pair_test'))).
