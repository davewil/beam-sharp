%%% Scenarios: compiler/features/F82-enum-map-over-a-list-and-a-map.md
%%% `Enum` picks a list's operation or a map's from the type of what it is
%%% handed (ticket 96 Q5), and `Enum.Map` is the first operation with both.
%%% Read at the boundary: what each call returns, what type the site keeps,
%%% what is refused and in what words, and which OTP functions the compiled
%%% module calls.
-module(enum_map_tests).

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

doubled() ->
    "public list<int> Go(map<string, int> counts)\n"
    "Go(counts) -> Enum.Map(counts, (sku, n) => n * 2)\n".

stock() -> "'#{<<\"nut\">> => 2, <<\"bolt\">> => 5}'".

%%% Over a map

%% F82.1 — a list of what the function gave, one item for each entry, in the
%% order `Map.ToList` gives the entries (ticket 129).
map_over_a_map_is_a_list_test() ->
    ?assertEqual("[10, 4]", value(run(doubled(), "Go " ++ stock()))),
    ?assertEqual("[]", value(run(doubled(), "Go '#{}'"))).

%% The function is handed the key and the value (ticket 96 Q5).
map_over_a_map_hands_the_key_and_the_value_test() ->
    ?assertEqual("[\"bolt\", \"nut\"]",
                 value(run("public list<string> Go(map<string, int> counts)\n"
                           "Go(counts) -> Enum.Map(counts, (sku, n) => sku)\n",
                           "Go " ++ stock()))).

%% Past 32 entries a map is no longer kept in key order; the items still come
%% as `Map.ToList` gives them.
map_over_a_large_map_keeps_to_lists_order_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(int n)\n"
                           "Go(n) -> Same(Map.FromList([(i * 7919 % 1000, i) for i in List.Seq(1, n)]))\n"
                           "bool Same(map<int, int> m)\n"
                           "Same(m) -> Enum.Map(m, (k, v) => (k, v)) == Map.ToList(m)\n",
                           "Go 200"))).

%% F82.2 — the answer is a list of what the function returns.
map_over_a_map_keeps_the_functions_type_test() ->
    ok_rc(compile(doubled())),
    Out = compile("public list<string> Go(map<string, int> counts)\n"
                  "Go(counts) -> Enum.Map(counts, (sku, n) => n)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    Map = compile("public map<string, int> Go(map<string, int> counts)\n"
                  "Go(counts) -> Enum.Map(counts, (sku, n) => n)\n"),
    bad_rc(Map),
    has(Map, "returns a value its signature does not declare").

%% The map need not be a parameter: a literal and a call's answer pick the
%% map's operation too.
map_over_a_map_that_is_no_parameter_test() ->
    ?assertEqual("[3]",
                 value(run("public list<int> Go(int n)\n"
                           "Go(n) -> Enum.Map({ \"a\" = n }, (k, v) => v + 1)\n", "Go 2"))),
    ?assertEqual("[\"a\", \"b\"]",
                 value(run("public list<string> Go(list<string> ks)\n"
                           "Go(ks) -> Enum.Map(Map.FromList([(k, 1) for k in ks]), (k, v) => k)\n",
                           "Go '[\"b\",\"a\"]'"))).

%%% Over a list

%% F82.3 — over a list it is `lists:map/2`.
map_over_a_list_test() ->
    ?assertEqual("[2, 4, 6]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.Map(xs, x => x * 2)\n", "Go '[1,2,3]'"))).

%% F82.4 — `Enum.Sum` has a list's row, and ticket 96 Q5's own program runs.
sum_over_a_list_test() ->
    ?assertEqual("6", value(run("public int Go(list<int> xs)\n"
                                "Go(xs) -> Enum.Sum(xs)\n", "Go '[1,2,3]'"))),
    ?assertEqual("7",
                 value(run("public int Go(map<string, int> cs)\n"
                           "Go(cs) -> Enum.Sum(Enum.Map(cs, (k, n) => n))\n",
                           "Go " ++ stock()))).

%%% Each call picks for itself

%% F82.5 — two calls on one line, one of each kind.
both_kinds_on_one_line_test() ->
    ?assertEqual("[6, 3]",
                 value(run("public list<int> Go(map<string, int> cs)\n"
                           "Go(cs) -> Enum.Map(Enum.Map(cs, (k, n) => n), n => n + 1)\n",
                           "Go " ++ stock()))).

%% Piped into, and inside a lambda's body.
picked_in_a_pipe_and_in_a_lambda_test() ->
    ?assertEqual("[5, 2]",
                 value(run("public list<int> Go(map<string, int> cs)\n"
                           "Go(cs) -> cs |> Enum.Map((k, n) => n)\n", "Go " ++ stock()))),
    ?assertEqual("[[5, 2], []]",
                 value(run("public list<list<int>> Go(list<map<string, int>> ms)\n"
                           "Go(ms) -> Enum.Map(ms, m => Enum.Map(m, (k, n) => n))\n",
                           "Go '[#{<<\"nut\">> => 2, <<\"bolt\">> => 5}, #{}]'"))).

%% The operations with a list's row alone still take a list after the key
%% gained the kind.
the_list_only_rows_still_run_test() ->
    ?assertEqual("[(1, 1), (2, 2), (3, 0)]",
                 value(run("public list<(int, int)> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.SortBy(Enum.WithIndex(xs), First)\n"
                           "int First((int, int) p)\n"
                           "First((x, i)) -> x\n", "Go '[3,1,2]'"))).

%%% What is refused

%% F82.6 — a value that may be a list or a map has no operation to pick, and
%% is refused once, naming both.
map_refuses_two_kinds_naming_both_test() ->
    Out = compile("public list<int> Go(list<int> | map<string, int> xs)\n"
                  "Go(xs) -> Enum.Map(xs, x => 1)\n"),
    bad_rc(Out),
    ?assertEqual(1, errors(Out)),
    has(Out, "hands Enum.Map a collection that may be a list or a map").

%% The refusal is the only one, whichever kind's function the call was
%% written with: neither row is there to type it.
two_kinds_are_refused_once_under_either_function_test() ->
    Out = compile("public list<int> Go(list<int> | map<string, int> xs)\n"
                  "Go(xs) -> Enum.Map(xs, (k, v) => 1)\n"),
    bad_rc(Out),
    ?assertEqual(1, errors(Out)),
    has(Out, "hands Enum.Map a collection that may be a list or a map").

%% A value that may be a map and cannot be a list is checked as a map: what
%% is wrong with it is the part that is no map, and its function is the map's.
a_map_or_something_else_is_checked_as_a_map_test() ->
    Out = compile("public list<int> Go(map<string, int> | :nothing xs)\n"
                  "Go(xs) -> Enum.Map(xs, (k, v) => 1)\n"),
    bad_rc(Out),
    ?assertEqual(1, errors(Out)),
    has(Out, "hands Enum.Map an argument it does not accept"),
    has(Out, ":nothing"),
    hasnt(Out, "map<string, int>").

%% An arm nothing reaches is warned about and compiles, with either kind's
%% function in it.
a_call_nothing_reaches_compiles_test() ->
    [ok_rc(compile("public list<int> Go(map<string, int> m)\n"
                   "Go(m) -> m switch {\n"
                   "  x => [1],\n"
                   "  y => Enum.Map(y, " ++ F ++ ")\n"
                   "}\n"))
     || F <- ["(k, v) => v + 2", "v => 2"]].

%% F82.8 — a first argument the compiler has already refused is the one
%% complaint: the lambda written for a map's row is not blamed as well.
a_refused_first_argument_is_the_one_error_test() ->
    Out = compile("public list<int> Go(map<string, int> m)\n"
                  "Go(m) -> Enum.Map(Nope(m), (k, v) => v)\n"),
    bad_rc(Out),
    has(Out, "Nope/1, which nothing declares"),
    ?assertEqual(1, errors(Out)).

%% F82.9 — with the first argument refused, the lambda is still read under
%% the row its parameters fit, so what its body gets wrong is reported and its
%% shape is not.
a_lambda_after_a_refused_argument_is_read_under_its_own_row_test() ->
    [begin
         Out = compile("public list<int> Go(map<string, int> m)\n"
                       "Go(m) -> Enum.Map(Nope(m), " ++ F ++ ")\n"),
         bad_rc(Out),
         has(Out, "Nope/1, which nothing declares"),
         has(Out, "Other/1, which nothing declares"),
         hasnt(Out, "no arrow to take its type from"),
         ?assertEqual(2, errors(Out))
     end || F <- ["(k, v) => Other(v)", "v => Other(v)"]].

%% F82.10 — only a lambda written as this call's own argument chooses its
%% row. One nested in its body, or inside the refused first argument, is
%% another call's.
a_lambda_that_is_not_the_calls_own_does_not_choose_the_row_test() ->
    Inner = compile("public list<list<int>> Go(map<string, list<int>> m)\n"
                    "Go(m) -> Enum.Map(Nope(m), (k, v) => List.Map(v, (a, b) => a))\n"),
    bad_rc(Inner),
    has(Inner, "P.bs:3:57: error: a lambda in Go has no arrow"),
    %% A lambda is placed at its `=>`: the outer one's is at column 35.
    hasnt(Inner, "P.bs:3:35: error: a lambda"),
    ?assertEqual(2, errors(Inner)),
    First = compile("public list<int> Go(map<string, int> m)\n"
                    "Go(m) -> Enum.Map(Nope(x => x), (k, v) => Other(v))\n"),
    bad_rc(First),
    has(First, "Other/1, which nothing declares"),
    hasnt(First, "P.bs:3:40: error: a lambda").

%% F82.11 — a lambda in a `switch` arm takes the row's arrow as a bare one
%% does, so it chooses the row too.
lambdas_in_switch_arms_choose_the_row_test() ->
    Out = compile("public list<int> Go(map<string, int> m, bool b)\n"
                  "Go(m, b) -> Enum.Map(Nope(m), b switch { true => (k, v) => Other(v),"
                  " false => (k, v) => v })\n"),
    bad_rc(Out),
    has(Out, "Nope/1, which nothing declares"),
    has(Out, "Other/1, which nothing declares"),
    ?assertEqual(2, errors(Out)).

%% A nest of calls over a map, twenty deep, compiles and answers. Typed twice
%% at each depth it would not finish.
a_deep_nest_over_maps_compiles_test() ->
    Nest = lists:foldl(fun(_, Acc) ->
                           "Map.FromList(Enum.Map(" ++ Acc ++ ", (k, n) => (k, n + 1)))"
                       end, "m", lists:seq(1, 20)),
    ?assertEqual("{\"a\" = 21}", value(run("public map<string, int> Go(map<string, int> m)\n"
                                    "Go(m) -> " ++ Nest ++ "\n", "Go '#{<<\"a\">> => 1}'"))).

%% What is neither is refused as an argument the operation does not accept.
map_refuses_what_is_neither_test() ->
    [begin
         Out = compile("public list<int> Go(" ++ Ty ++ " xs)\n"
                       "Go(xs) -> Enum.Map(xs, x => 1)\n"),
         bad_rc(Out),
         has(Out, "hands Enum.Map an argument it does not accept"),
         hasnt(Out, "may be a list or a map")
     end || Ty <- ["int", "term"]].

%% An operation with no row over a map refuses one, as before (ticket 129
%% holds each).
no_other_row_takes_a_map_test() ->
    [begin
         Out = compile("public " ++ Ret ++ " Go(map<string, int> m)\n"
                       "Go(m) -> " ++ Call ++ "\n"),
         bad_rc(Out),
         has(Out, "hands " ++ Op ++ " an argument it does not accept")
     end || {Ret, Op, Call} <- [{"int", "Enum.Sum", "Enum.Sum(m)"},
                                {"list<int>", "Enum.SortBy", "Enum.SortBy(m, x => 1)"},
                                {"list<(int, int)>", "Enum.WithIndex", "Enum.WithIndex(m)"}]].

%% Each kind's function has its own number of parameters. A lambda with
%% another number is refused as one is at any row: no arrow of its arity is
%% expected there.
the_functions_parameters_follow_the_kind_test() ->
    [begin
         Out = compile(Body),
         bad_rc(Out),
         ?assertEqual(1, errors(Out)),
         has(Out, "a lambda in Go has no arrow to take its type from")
     end || Body <- ["public list<int> Go(map<string, int> m)\n"
                     "Go(m) -> Enum.Map(m, n => 1)\n",
                     "public list<int> Go(list<int> xs)\n"
                     "Go(xs) -> Enum.Map(xs, (k, n) => 1)\n"]].

%% The operation is named once, with one arity, however many kinds it has.
map_takes_two_arguments_test() ->
    Out = compile("public list<int> Go(list<int> xs)\n"
                  "Go(xs) -> Enum.Map(xs)\n"),
    bad_rc(Out),
    has(Out, "`Enum.Map` takes 2 arguments"),
    hasnt(Out, "2 or 2").

%% A named function serves as the map's function, taking the key and value.
a_named_function_over_a_map_test() ->
    ?assertEqual("[7, 4]",
                 value(run("public list<int> Go(map<string, int> cs)\n"
                           "Go(cs) -> Enum.Map(cs, Padded)\n"
                           "int Padded(string sku, int n)\n"
                           "Padded(sku, n) -> n + 2\n", "Go " ++ stock()))).

%% Two files of one module with a call at the same line and column, one over
%% each kind: a position names a call only within its file.
the_same_position_in_two_files_test() ->
    A = "module P\n"
        "public list<int> Go(map<string, int> cs)\n"
        "Go(cs) -> Enum.Map(cs, Value) |> List.Concat(Ot([1]))\n"
        "int Value(string sku, int n)\n"
        "Value(sku, n) -> n\n",
    B = "list<int> Ot(list<int> xs)\n"
        "Ot(xs) -> Enum.Map(xs, Twice)\n"
        "int Twice(int n)\n"
        "Twice(n) -> n * 2\n",
    {Root, Main} = in_dir([{"P.bs", A}, {"Q.bs", "module P\n" ++ B}]),
    Out = bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " Go " ++ stock()),
    ?assertEqual("[5, 2, 2]", value(Out)).

%%% What the module calls

%% F82.7 — no `Enum.beam`: a list's calls go to OTP at the site, and the map's
%% is a function written into the calling module.
the_module_calls_otp_and_no_module_of_its_own_test() ->
    {Root, Out} = compile_("public int Go(map<string, int> cs, list<int> xs)\n"
                           "Go(cs, xs) -> Enum.Sum(Enum.Map(cs, (k, n) => n))"
                           " + Enum.Sum(Enum.Map(xs, x => x))\n"),
    ok_rc(Out),
    {ok, {_, [{imports, Is}]}} = beam_lib:chunks(Root ++ "/out/P.beam", [imports]),
    ?assert(lists:member({lists, map, 2}, Is)),
    ?assert(lists:member({lists, sum, 1}, Is)),
    ?assert(lists:member({maps, to_list, 1}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]),
    ?assertNot(filelib:is_file(Root ++ "/out/Enum.beam")).
