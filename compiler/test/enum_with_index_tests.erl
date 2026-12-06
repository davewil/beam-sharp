%%% Scenarios: compiler/features/F80-enum-with-index.md
%%% The row is read at the boundary: what the call returns, what type the
%%% site keeps, which arguments are refused and in what words, and which OTP
%%% function the compiled module calls. The two halves ticket 126 decided
%%% that OTP's own `lists:enumerate/1` gets the other way are the item
%%% coming first and the count starting at 0.
-module(enum_with_index_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

in_dir(Files) ->
    Root = bs_test_support:fixture_root(),
    Paths = [bs_test_support:place(Root, N, S) || {N, S} <- Files],
    {Root, hd(Paths)}.

compile_(Body) ->
    {Root, Main} = in_dir([caller(Body)]),
    {Root, bs_test_support:run_cli("--src-root " ++ Root ++ " -o " ++ Root
                                   ++ "/out " ++ Main)}.

compile(Body) ->
    {_Root, Out} = compile_(Body),
    Out.

run(Body, Call) ->
    {Root, Main} = in_dir([caller(Body)]),
    bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " " ++ Call).

ok_rc(Out)    -> ?assert(string:find(Out, "rc:0") =/= nomatch).
bad_rc(Out)   -> ?assert(string:find(Out, "rc:1") =/= nomatch).
has(Out, S)   -> ?assert(string:find(Out, S) =/= nomatch).
hasnt(Out, S) -> ?assertEqual(nomatch, string:find(Out, S)).
value(Out)    -> string:trim(hd(string:split(Out, "\n"))).
errors(Out)   -> length(string:split(Out, "error:", all)) - 1.

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

numbered() ->
    "public list<(string, int)> Go(list<string> xs)\n"
    "Go(xs) -> Enum.WithIndex(xs)\n".

%%% The numbering

%% F80.1 — the item first and its place second, counting from 0 (ticket 126).
with_index_gives_the_item_then_its_place_from_zero_test() ->
    ?assertEqual("[(\"a\", 0), (\"b\", 1)]",
                 value(run(numbered(), "Go '[\"a\",\"b\"]'"))),
    ?assertEqual("[(\"x\", 0), (\"x\", 1), (\"y\", 2)]",
                 value(run(numbered(), "Go '[\"x\",\"x\",\"y\"]'"))).

with_index_of_nothing_or_one_test() ->
    ?assertEqual("[]", value(run(numbered(), "Go '[]'"))),
    ?assertEqual("[(\"a\", 0)]", value(run(numbered(), "Go '[\"a\"]'"))).

%% F80.2 — the answer is a list of pairs of what was given and an `int`.
with_index_keeps_the_element_type_test() ->
    ok_rc(compile(numbered())),
    Out = compile("public list<(int, string)> Go(list<string> xs)\n"
                  "Go(xs) -> Enum.WithIndex(xs)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

%% The pair is taken apart where it is used, with no annotation.
with_index_feeds_a_comprehension_test() ->
    ?assertEqual("[10, 21, 32]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> [x + i for (x, i) in Enum.WithIndex(xs)]\n",
                           "Go '[10,20,30]'"))).

%% F80.3 — the row is piped into as it is called.
with_index_takes_a_pipe_test() ->
    ?assertEqual("[(3, 0), (1, 1)]",
                 value(run("public list<(int, int)> Go(list<int> xs)\n"
                           "Go(xs) -> xs |> Enum.WithIndex()\n", "Go '[3,1]'"))).

%% It meets `Enum`'s other row: number the items, then sort by the item.
with_index_then_sort_by_test() ->
    ?assertEqual("[(1, 1), (2, 2), (3, 0)]",
                 value(run("public list<(int, int)> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.SortBy(Enum.WithIndex(xs), First)\n"
                           "int First((int, int) p)\n"
                           "First((x, i)) -> x\n", "Go '[3,1,2]'"))).

%%% What is refused

%% F80.4 — only a list has a row (ticket 126 asked of a list alone).
with_index_refuses_what_is_no_list_test() ->
    [begin
         Out = compile("public list<(int, int)> Go(" ++ Ty ++ " xs)\n"
                       "Go(xs) -> Enum.WithIndex(xs)\n"),
         bad_rc(Out),
         has(Out, "hands Enum.WithIndex an argument it does not accept"),
         hasnt(Out, "may be a list or a map")
     end || Ty <- ["map<string, int>", "int", "term"]].

%% An argument that may be a list or a map is refused naming both, as it is
%% for every row of `Enum` (ticket 96 Q5).
with_index_refuses_two_kinds_naming_both_test() ->
    Out = compile("public list<(int, int)> Go(list<int> | map<string, int> xs)\n"
                  "Go(xs) -> Enum.WithIndex(xs)\n"),
    bad_rc(Out),
    ?assertEqual(1, errors(Out)),
    has(Out, "hands Enum.WithIndex a collection that may be a list or a map").

%% A second argument, where the count starts, was not asked (ticket 126).
with_index_takes_one_argument_test() ->
    Out = compile("public list<(int, int)> Go(list<int> xs)\n"
                  "Go(xs) -> Enum.WithIndex(xs, 1)\n"),
    bad_rc(Out),
    has(Out, "`Enum.WithIndex` takes 1 argument").

%% F80.5 — `List.WithIndex` stays an operation `List` does not have.
list_with_index_is_refused_by_name_test() ->
    Out = compile("public list<(int, int)> Go(list<int> xs)\n"
                  "Go(xs) -> List.WithIndex(xs)\n"),
    bad_rc(Out),
    has(Out, "has no operation of that name"),
    hasnt(Out, "never imported").

%%% What the module calls

%% F80.6 — no `Enum.beam`: the function is written into the calling module,
%% over `lists:zip/2` and `lists:seq/2`. `lists:enumerate` would say it
%% shorter and exists only from OTP 25, where the emitted module is promised
%% to build from 24.
with_index_calls_otp_and_no_module_of_its_own_test() ->
    {Root, Out} = compile_(numbered()),
    ok_rc(Out),
    {ok, {_, [{imports, Is}]}} = beam_lib:chunks(Root ++ "/out/P.beam", [imports]),
    ?assert(lists:member({lists, zip, 2}, Is)),
    ?assert(lists:member({lists, seq, 2}, Is)),
    ?assertEqual([], [A || {lists, enumerate, A} <- Is]),
    ?assertEqual([], [M || {M, _, _} <- Is,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]),
    ?assertNot(filelib:is_file(Root ++ "/out/Enum.beam")).
