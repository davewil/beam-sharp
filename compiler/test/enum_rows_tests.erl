%%% Scenarios: compiler/features/F78-enum-sort-by.md
%%% The row is read at the boundary: what the call returns, the order equal
%%% keys come back in, what types the site keeps, which arguments are
%%% refused and in what words, and which OTP function the compiled module
%%% calls. Stability is the decided half that a short test would miss: every
%%% list here with distinct keys sorts the same under `<` and under `=<`.
-module(enum_rows_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

in_dir(Files) ->
    Root = bs_test_support:fixture_root(),
    Paths = [bs_test_support:place(Root, N, S) || {N, S} <- Files],
    {Root, hd(Paths)}.

compile_set_(Files) ->
    {Root, Main} = in_dir(Files),
    {Root, bs_test_support:run_cli("--src-root " ++ Root ++ " -o " ++ Root
                                   ++ "/out " ++ Main)}.

compile_set(Files) ->
    {_Root, Out} = compile_set_(Files),
    Out.

compile(Body) -> compile_set([caller(Body)]).

run_set(Files, Call) ->
    {Root, Main} = in_dir(Files),
    bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " " ++ Call).

run(Body, Call) -> run_set([caller(Body)], Call).

ok_rc(Out)    -> ?assert(string:find(Out, "rc:0") =/= nomatch).
bad_rc(Out)   -> ?assert(string:find(Out, "rc:1") =/= nomatch).
has(Out, S)   -> ?assert(string:find(Out, S) =/= nomatch).
hasnt(Out, S) -> ?assertEqual(nomatch, string:find(Out, S)).
value(Out)    -> string:trim(hd(string:split(Out, "\n"))).
errors(Out)   -> length(string:split(Out, "error:", all)) - 1.

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

imports(Root, Beam) ->
    {ok, {_, [{imports, Is}]}} =
        beam_lib:chunks(Root ++ "/out/" ++ Beam ++ ".beam", [imports]),
    Is.

%% Three orders, two of them at the same total: `a` and `c` are both 5.
orders() ->
    "record Order { Id: string, Total: int }\n"
    "public list<Order> Three(int n)\n"
    "Three(n) -> [Order { Id = \"a\", Total = 5 }, Order { Id = \"b\", Total = 3 },"
    " Order { Id = \"c\", Total = 5 }]\n"
    "public list<string> Ids(list<Order> os)\n"
    "Ids(os) -> [o.Id for Order o in os]\n".

cheapest() ->
    orders() ++
    "public list<string> Cheapest(int n)\n"
    "Cheapest(n) -> Ids(Enum.SortBy(Three(n), o => o.Total))\n".

by_square() ->
    "public list<int> Go(list<int> xs)\n"
    "Go(xs) -> Enum.SortBy(xs, x => x * x)\n".

%%% The sort

%% F78.1 — the elements come back ordered by their keys, smallest first.
sort_by_orders_by_the_key_test() ->
    ?assertEqual("[-1, 2, 3]", value(run(by_square(), "Go '[3,-1,2]'"))),
    ?assertEqual("[3, 2, 1]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.SortBy(xs, x => 0 - x)\n", "Go '[1,3,2]'"))).

sort_by_of_nothing_or_one_is_itself_test() ->
    ?assertEqual("[]", value(run(by_square(), "Go '[]'"))),
    ?assertEqual("[7]", value(run(by_square(), "Go '[7]'"))).

%% F78.2 — elements with the same key keep the order they came in (ticket
%% 124 Q2). `a` and `c` are both 5 and `a` came first. Compared with `<`
%% where the row uses OTP's stable `lists:keysort/2`, it answers b, c, a.
sort_by_keeps_equal_keys_in_the_order_they_came_test() ->
    ?assertEqual("[\"b\", \"a\", \"c\"]", value(run(cheapest(), "Cheapest 1"))).

%% Three even and three odd, interleaved: each group keeps its own order.
sort_by_is_stable_across_a_longer_list_test() ->
    ?assertEqual("[2, 6, 4, 5, 3, 1]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.SortBy(xs, x => x % 2)\n",
                           "Go '[5,3,2,6,1,4]'"))).

%% F78.3 — the answer is a list of what was given, and the key function is
%% handed one element: `o => o.Total` needs no annotation.
sort_by_keeps_the_element_type_test() ->
    ok_rc(compile(cheapest())),
    Out = compile(orders() ++
                  "public list<int> Totals(int n)\n"
                  "Totals(n) -> Enum.SortBy(Three(n), o => o.Total)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

sort_by_takes_a_named_function_as_its_key_test() ->
    ?assertEqual("[3, 2, 1]",
                 value(run("public int Neg(int n)\n"
                           "Neg(n) -> 0 - n\n"
                           "public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> Enum.SortBy(xs, Neg)\n", "Go '[1,3,2]'"))).

sort_by_refuses_a_key_function_over_another_type_test() ->
    Out = compile(orders() ++
                  "public int Neg(int n)\n"
                  "Neg(n) -> 0 - n\n"
                  "public list<Order> Go(int n)\n"
                  "Go(n) -> Enum.SortBy(Three(n), Neg)\n"),
    bad_rc(Out),
    has(Out, "calls Enum.SortBy with arguments that disagree about T"),
    ?assertEqual(1, errors(Out)).

%% The call is typed wherever it is written: inside a function handed to
%% another row, and inside an author's own generic function, where the
%% elements are a type nobody has chosen yet.
sort_by_is_typed_inside_a_function_value_test() ->
    ?assertEqual("[[1, 2], [-1, 3]]",
                 value(run("public list<list<int>> Go(list<list<int>> groups)\n"
                           "Go(groups) -> List.Map(groups, g => Enum.SortBy(g, x => x * x))\n",
                           "Go '[[2,1],[3,-1]]'"))).

sort_by_sorts_a_list_of_a_type_variable_test() ->
    ?assertEqual("[3, 2, 1]",
                 value(run("public list<T> ByKey<T, K>(list<T> xs, fn(T) -> K key)\n"
                           "ByKey(xs, key) -> Enum.SortBy(xs, key)\n"
                           "public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> ByKey(xs, x => 0 - x)\n", "Go '[1,3,2]'"))).

%% Each stage of a pipe is the next call's first argument. Thirty of them
%% compile; were that argument typed twice at each, this would be 2^30.
sort_by_in_a_long_pipe_compiles_test() ->
    Stages = lists:append(lists:duplicate(30, " |> Enum.SortBy(x => x)")),
    ?assertEqual("[1, 2, 3]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> xs" ++ Stages ++ "\n", "Go '[3,1,2]'"))).

%% F78.4 — the collection comes first, so a pipe feeds it.
sort_by_takes_its_list_from_a_pipe_test() ->
    ?assertEqual("[-1, 2, 3]",
                 value(run("public list<int> Go(list<int> xs)\n"
                           "Go(xs) -> xs |> Enum.SortBy(x => x * x)\n", "Go '[3,-1,2]'"))).

%%% The argument's kind

%% F78.5 — a value that may be a list or a map is refused, naming both
%% (ticket 96 Q5): the row is chosen when the program is compiled.
sort_by_refuses_an_argument_of_two_kinds_test() ->
    Out = compile("public list<int> Go(list<int> | map<string, int> xs)\n"
                  "Go(xs) -> Enum.SortBy(xs, x => x)\n"),
    bad_rc(Out),
    has(Out, "may be a list or a map"),
    ?assertEqual(1, errors(Out)).

%% F78.6 — what is no list is refused by the row's own argument check, in
%% the words every row uses. Nothing is said about maps: no row over a map
%% exists, and what one would mean is not decided.
sort_by_refuses_a_map_as_any_row_refuses_an_argument_test() ->
    Out = compile("public list<int> Go(map<string, int> m)\n"
                  "Go(m) -> Enum.SortBy(m, x => x)\n"),
    bad_rc(Out),
    has(Out, "hands Enum.SortBy an argument it does not accept"),
    has(Out, "argument 1"),
    hasnt(Out, "may be a list or a map").

sort_by_refuses_what_is_no_collection_test() ->
    Int = compile("public list<int> Go(int n)\n"
                  "Go(n) -> Enum.SortBy(n, x => x)\n"),
    bad_rc(Int),
    has(Int, "hands Enum.SortBy an argument it does not accept"),
    has(Int, "argument 1"),
    %% `term` holds lists and maps and everything else. It is not "a list
    %% or a map", so it gets the ordinary refusal.
    Term = compile("public list<term> Go(term t)\n"
                   "Go(t) -> Enum.SortBy(t, x => x)\n"),
    bad_rc(Term),
    has(Term, "hands Enum.SortBy an argument it does not accept"),
    hasnt(Term, "may be a list or a map").

%% "One or many" is not a list or a map: a record is no `map<K, V>`.
sort_by_refuses_one_or_many_as_any_row_refuses_an_argument_test() ->
    Out = compile(orders() ++
                  "public list<Order> Go(list<Order> | Order os)\n"
                  "Go(os) -> Enum.SortBy(os, o => o.Total)\n"),
    bad_rc(Out),
    has(Out, "hands Enum.SortBy an argument it does not accept"),
    has(Out, "argument 1 is not covered"),
    hasnt(Out, "may be a list or a map").

%% An argument already refused is refused once.
sort_by_adds_nothing_to_an_argument_already_refused_test() ->
    Out = compile("public list<int> Go(int n)\n"
                  "Go(n) -> Enum.SortBy(Nowhere(n), x => x)\n"),
    bad_rc(Out),
    ?assertEqual(1, errors(Out)).

%%% The artefact

%% F78.7 — the row is OTP's `lists:keysort/2` (Schwartzian transform, O(N) key
%% evaluations, guaranteed stable), and no `Enum` ships.
the_row_calls_otps_lists_sort_test() ->
    {Root, Out} = compile_set_([caller(by_square())]),
    ok_rc(Out),
    Is = imports(Root, "P"),
    ?assert(lists:member({lists, keysort, 2}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is, hd(atom_to_list(M)) < $a]),
    ?assertNot(filelib:is_regular(Root ++ "/out/Enum.beam")).

%%% The name

shop_collections_enum() ->
    {"Enum.bs",
     "module Shop.Collections.Enum\n"
     "public int SortBy(list<int> xs, int by)\n"
     "SortBy(xs, by) -> 7\n"}.

%% F78.8 — `Enum` is taken as a whole module name, and only as that.
a_module_called_enum_is_refused_test() ->
    Out = compile_set([{"Enum.bs", "module Enum\n"
                                   "public int Go(int n)\n"
                                   "Go(n) -> n\n"}]),
    bad_rc(Out),
    has(Out, "`Enum` is a reserved qualifier").

a_path_ending_in_enum_is_still_a_module_test() ->
    ?assertEqual("7", value(run_set([shop_collections_enum()], "SortBy '[1]' 1"))).

%% F78.9 — a namespace import that short-qualifies a module to `Enum` makes
%% the call mean two things, and the refusal hands over the full path.
a_namespace_import_shadowing_enum_is_refused_at_the_call_test() ->
    Out = compile_set([{"R.bs",
                        "module Shop.Reports\n"
                        "using Shop.Collections\n"
                        "public int Go(list<int> xs)\n"
                        "Go(xs) -> Enum.SortBy(xs, 1)\n"},
                       shop_collections_enum()]),
    bad_rc(Out),
    has(Out, "`Enum` means two things here"),
    has(Out, "Shop.Collections.Enum.SortBy(").

the_full_path_reaches_the_users_module_test() ->
    ?assertEqual("7",
                 value(run_set([{"R.bs",
                                 "module Shop.Reports\n"
                                 "using Shop.Collections.Enum\n"
                                 "public int Go(list<int> xs)\n"
                                 "Go(xs) -> Shop.Collections.Enum.SortBy(xs, 1)\n"},
                                shop_collections_enum()],
                               "Go '[1]'"))).

%% F78.10 — an operation `Enum` lacks is refused by name, and never as a
%% missing import; the arity is the row's, whatever its key carries.
an_operation_enum_lacks_is_refused_by_name_test() ->
    Out = compile("public list<int> Go(list<int> xs)\n"
                  "Go(xs) -> Enum.Frobnicate(xs)\n"),
    bad_rc(Out),
    has(Out, "`Enum` has no operation of that name"),
    hasnt(Out, "never imported"),
    hasnt(Out, "using Enum").

the_wrong_arity_of_sort_by_is_refused_test() ->
    Out = compile("public list<int> Go(list<int> xs)\n"
                  "Go(xs) -> Enum.SortBy(xs)\n"),
    bad_rc(Out),
    has(Out, "`Enum.SortBy` takes 2 arguments").

%% F78.11 — the spelling ticket 124 refused stays refused, as an operation
%% `List` does not have.
list_sort_by_is_refused_test() ->
    Out = compile("public list<int> Go(list<int> xs)\n"
                  "Go(xs) -> List.SortBy(xs, x => x)\n"),
    bad_rc(Out),
    has(Out, "`List` has no operation of that name").
