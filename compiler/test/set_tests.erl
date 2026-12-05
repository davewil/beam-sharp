%%% Scenarios: compiler/features/F83-a-set.md
%%% A `set<T>` is the map OTP's `sets` builds, from each element to `[]`
%%% (ticket 128). Read at the boundary: what the two operations return, what a
%%% set is printed as in a value and in a diagnostic, what is refused, and
%%% which OTP functions the compiled module calls.
-module(set_tests).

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

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

trees() ->
    "public set<(int, int)> Go(list<(int, int)> positions)\n"
    "Go(positions) -> Set.FromList(positions)\n".

%%% Building one and asking it

%% F83.1 — a set is the map from each element to `[]`, and prints as it.
from_list_builds_otps_set_test() ->
    ?assertEqual("#{{1,2} => [],{3,4} => []}",
                 value(run(trees(), "Go '[(1,2),(3,4),(1,2)]'"))),
    ?assertEqual("{}", value(run(trees(), "Go '[]'"))).

%% F83.2 — `Set.Has` asks whether a value is in it.
has_asks_for_an_element_test() ->
    Body = "public bool Go(list<(int, int)> positions, (int, int) at)\n"
           "Go(positions, at) -> Set.Has(Set.FromList(positions), at)\n",
    ?assertEqual(":true", value(run(Body, "Go '[(1,2),(3,4)]' '(3,4)'"))),
    ?assertEqual(":false", value(run(Body, "Go '[(1,2),(3,4)]' '(9,9)'"))),
    ?assertEqual(":false", value(run(Body, "Go '[]' '(9,9)'"))).

%% Piped into, as any row is.
the_rows_take_a_pipe_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(list<string> names)\n"
                           "Go(names) -> names |> Set.FromList() |> Set.Has(\"b\")\n",
                           "Go '[\"a\",\"b\"]'"))).

%%% A set is a map

%% F83.3 — every `Map` row takes one: a repeated element is counted once.
a_map_row_takes_a_set_test() ->
    ?assertEqual("2",
                 value(run("public int Go(list<string> names)\n"
                           "Go(names) -> Map.Size(Set.FromList(names))\n",
                           "Go '[\"a\",\"b\",\"a\"]'"))),
    ?assertEqual("[\"a\", \"b\"]",
                 value(run("public list<string> Go(list<string> names)\n"
                           "Go(names) -> Map.Keys(Set.FromList(names))\n",
                           "Go '[\"b\",\"a\",\"b\"]'"))).

%% F83.4 — `set<T>` and `map<T, list<none>>` are one type, written two ways.
a_set_is_the_map_written_another_way_test() ->
    ok_rc(compile("public map<string, list<none>> Go(set<string> s)\n"
                  "Go(s) -> s\n")),
    ok_rc(compile("public set<string> Go(map<string, list<none>> m)\n"
                  "Go(m) -> m\n")),
    Out = compile("public set<string> Go(map<string, int> m)\n"
                  "Go(m) -> m\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

%% A set OTP built is taken as it comes: nothing is converted at the boundary.
a_set_from_erlang_is_a_set_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(set<int> s)\n"
                           "Go(s) -> Set.Has(s, 2)\n", "Go '#{1 => [], 2 => []}'"))).

%% F83.12 — and the other way: a set built here is a set to OTP's `sets`.
a_set_built_here_is_a_set_to_erlang_test() ->
    Body = "using :sets {\n"
           "    bool is_element(int x, set<int> s)\n"
           "    int size(set<int> s)\n"
           "    bool is_set(set<int> s)\n"
           "}\n"
           "public (bool, bool, int, bool) Go(list<int> xs)\n"
           "Go(xs) -> Asked(Set.FromList(xs))\n"
           "(bool, bool, int, bool) Asked(set<int> s)\n"
           "Asked(s) -> (:sets.is_element(2, s), :sets.is_element(9, s),"
           " :sets.size(s), :sets.is_set(s))\n",
    ?assertEqual("(:true, :false, 2, :true)", value(run(Body, "Go '[1,2,1]'"))).

%% A function over a set of anything.
a_set_of_a_type_variable_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(list<int> xs)\n"
                           "Go(xs) -> Seen(Set.FromList(xs), 3)\n"
                           "bool Seen<T>(set<T> s, T x)\n"
                           "Seen(s, x) -> Set.Has(s, x)\n", "Go '[1,2,3]'"))).

%%% What it is called in a diagnostic

%% F83.5 — a set is named as its author wrote it, and the signature the
%% compiler offers is one that compiles.
a_diagnostic_names_a_set_test() ->
    Out = compile("public int Go(list<string> names)\n"
                  "Go(names) -> Set.FromList(names)\n"),
    bad_rc(Out),
    has(Out, "set<string>"),
    hasnt(Out, "map<string"),
    has(Out, "public int | set<string> Go(list<string> names)").

%% A set of nothing is still named a set.
an_empty_set_is_named_a_set_test() ->
    Out = compile("public int Go(int n)\n"
                  "Go(n) -> Set.FromList([])\n"),
    bad_rc(Out),
    has(Out, "set<none>"),
    hasnt(Out, "map<").

%% The clause the compiler proposes for a set it was not given one for names
%% the set as its author did.
a_proposed_clause_names_a_set_test() ->
    Out = compile("public int Go(set<string> | int v)\n"
                  "Go(0) -> 0\n"),
    bad_rc(Out),
    has(Out, "Go(m: set<string>) -> ..."),
    hasnt(Out, "map<string").

%% A map to anything else is still a map.
a_map_is_still_named_a_map_test() ->
    Out = compile("public int Go(map<string, list<int>> m)\n"
                  "Go(m) -> m\n"),
    bad_rc(Out),
    has(Out, "map<string, list<int>>"),
    hasnt(Out, "set<").

%%% What is refused

%% F83.6 — the element type is kept: a set of one type is not a set of another.
a_set_keeps_its_element_type_test() ->
    Out = compile("public set<int> Go(list<string> names)\n"
                  "Go(names) -> Set.FromList(names)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    has(Out, "set<string>").

%% A value that could never be in the set is a mistake, as it is for
%% `Map.Has` (ticket 118 Q5).
has_refuses_a_value_never_found_test() ->
    Out = compile("public bool Go(set<string> s)\n"
                  "Go(s) -> Set.Has(s, 1)\n"),
    bad_rc(Out),
    has(Out, "has Set.Has look for 1 in a collection whose keys are string").

%% `Set.Has` takes a set, and `Set.FromList` a list.
the_rows_refuse_what_they_do_not_take_test() ->
    Has = compile("public bool Go(map<string, int> m)\n"
                  "Go(m) -> Set.Has(m, \"a\")\n"),
    bad_rc(Has),
    has(Has, "hands Set.Has an argument it does not accept"),
    From = compile("public set<int> Go(int n)\n"
                   "Go(n) -> Set.FromList(n)\n"),
    bad_rc(From),
    has(From, "hands Set.FromList an argument it does not accept").

%% F83.7 — one type argument.
a_set_takes_one_type_argument_test() ->
    Out = compile("public set<int, int> Go(int n)\n"
                  "Go(n) -> n\n"),
    bad_rc(Out),
    has(Out, "set takes 1 type argument, and got 2").

%% F83.8 — `Set` is reserved: no module takes the name, and the operations
%% ticket 128 holds are refused by name.
set_is_a_reserved_qualifier_test() ->
    {_, Main} = in_dir([{"Set.bs", "module Set\npublic int Go(int n)\nGo(n) -> n\n"}]),
    Bare = bs_test_support:run_cli(Main),
    bad_rc(Bare),
    has(Bare, "`Set` is a reserved qualifier"),
    Out = compile("public set<int> Go(set<int> s)\n"
                  "Go(s) -> Set.Union(s, s)\n"),
    bad_rc(Out),
    has(Out, "`Set` has no operation of that name"),
    hasnt(Out, "never imported").

%%% What the module calls

%% F83.9 — no `Set.beam`, and no call into `sets`: its type for the map is
%% opaque, so Dialyzer refuses a `-spec` that says map on either side of one
%% (F83.10). Each row is the `maps` function over the same value.
the_module_calls_maps_and_never_sets_test() ->
    {Root, Out} = compile_("public bool Go(list<int> xs)\n"
                           "Go(xs) -> Set.Has(Set.FromList(xs), 1)\n"),
    ok_rc(Out),
    {ok, {_, [{imports, Is}]}} = beam_lib:chunks(Root ++ "/out/P.beam", [imports]),
    %% `maps:is_key/2` is compiled to an instruction, so it imports nothing.
    ?assert(lists:member({maps, from_keys, 2}, Is)),
    ?assertEqual([], [F || {sets, F, _} <- Is]),
    ?assertEqual([], [M || {M, _, _} <- Is,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]),
    ?assertNot(filelib:is_file(Root ++ "/out/Set.beam")).
