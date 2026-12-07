%%% Scenarios: compiler/features/F85-a-standard-operation-in-a-guard.md
%%% F85 — a guard may use the five standard operations the BEAM allows in one
%%% (ticket 132): Set.Has, Map.Has, Set.Size, Map.Size and List.Length.

-module(guard_row_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [errors/1, check_only/1, build_and_load/2, run_cli_split_result/1,
                          with_src/3, built/0]).

%%% Programs

%% Ticket 132's program: how many trees have another tree straight below.
below_src() ->
    "module Grid\n"
    "public int Stacked(list<(int, int)> spots)\n"
    "Stacked(spots) -> Count(Set.FromList(spots), spots)\n"
    "private int Count(set<(int, int)> trees, list<(int, int)> spots)\n"
    "Count(trees, spots) -> List.Sum([Below(trees, s) for s in spots])\n"
    "private int Below(set<(int, int)> trees, (int, int) spot)\n"
    "Below(trees, (r, c)) when Set.Has(trees, (r + 1, c)) -> 1\n"
    "Below(_, _) -> 0\n".

%% The same count with the test in a comprehension's `when`.
filtered_src() ->
    "module GridWhen\n"
    "public int Stacked(list<(int, int)> spots)\n"
    "Stacked(spots) -> Count(Set.FromList(spots), spots)\n"
    "private int Count(set<(int, int)> trees, list<(int, int)> spots)\n"
    "Count(trees, spots) -> List.Length([(r, c) for (r, c) in spots when Set.Has(trees, (r + 1, c))])\n".

%% Map.Has in a switch-arm guard: the arm is classified by a different walk.
arm_src() ->
    "module Stock\n"
    "public atom Shelf(map<string, int> stock, string item)\n"
    "Shelf(stock, item) -> item switch {\n"
    "    i when Map.Has(stock, i) => :stocked,\n"
    "    _                        => :missing\n"
    "}\n".

%% The three counting operations, each in a clause guard.
sizes_src() ->
    "module Sizes\n"
    "public atom Crowd(set<int> s)\n"
    "Crowd(s) when Set.Size(s) > 2 -> :crowd\n"
    "Crowd(_) -> :few\n"
    "public atom Busy(map<string, int> m)\n"
    "Busy(m) when Map.Size(m) > 1 -> :busy\n"
    "Busy(_) -> :quiet\n"
    "public atom Long(list<int> xs)\n"
    "Long(xs) when List.Length(xs) >= 3 -> :long\n"
    "Long(_) -> :short\n".

%% Map.Get is held (ticket 132): a missing key crashes a body and only fails a
%% guard, so the same spelling would behave two ways. It is the plausible
%% over-admission, since `map_get` is itself a BEAM guard function.
get_src() ->
    "module Held\n"
    "public atom Price(map<string, int> m)\n"
    "Price(m) when Map.Get(m, \"tea\") == 1 -> :cheap\n"
    "Price(_) -> :dear\n".

%% A standard operation that is NOT one of the five stays refused.
sum_src() ->
    "module Summed\n"
    "public atom Big(list<int> xs)\n"
    "Big(xs) when List.Sum(xs) > 10 -> :big\n"
    "Big(_) -> :small\n".

%% Set.Has handed a list: in a body this is refused; in a guard it would be
%% `is_map_key(1, [..])`, which fails the guard quietly instead of crashing.
wrong_arg_src() ->
    "module Wrong\n"
    "public atom Seen(list<int> xs)\n"
    "Seen(xs) when Set.Has(xs, 1) -> :seen\n"
    "Seen(_) -> :unseen\n".

%% No fallback: a guard call credits nothing, so this is not exhaustive.
no_fallback_src() ->
    "module Bare\n"
    "public int Below(set<(int, int)> trees, (int, int) spot)\n"
    "Below(trees, (r, c)) when Set.Has(trees, (r + 1, c)) -> 1\n".

spots() -> [{0, 0}, {1, 0}, {2, 0}, {0, 3}, {5, 5}, {6, 5}].

%% One guard expression `G`, placed in each of the three guard positions. Every
%% function takes `s` a set<int>, `m` a map<int, int> and `xs` a list<int>, and
%% the nested-call cases add a user function `Big`.
in_position(clause, G) ->
    "module Pos\n"
    "public atom Pick(set<int> s, map<int, int> m, list<int> xs, int n)\n"
    "Pick(s, m, xs, n) when " ++ G ++ " -> :yes\n"
    "Pick(_, _, _, _) -> :no\n";
in_position(arm, G) ->
    "module Pos\n"
    "public atom Pick(set<int> s, map<int, int> m, list<int> xs, int n)\n"
    "Pick(s, m, xs, n) -> n switch {\n"
    "    k when " ++ G ++ " => :yes,\n"
    "    _ => :no\n"
    "}\n";
in_position(comp, G) ->
    "module Pos\n"
    "public atom Pick(set<int> s, map<int, int> m, list<int> xs, int n)\n"
    "Pick(s, m, xs, n) -> Answer([n for k in [n] when " ++ G ++ "])\n"
    "private atom Answer(list<int> hits)\n"
    "Answer([]) -> :no\n"
    "Answer(_) -> :yes\n".

big() ->
    "private int Big(int n)\n"
    "Big(n) -> n * 10\n".

positions() -> [clause, arm, comp].

%% Each of the five, true for (s = {1, 2, 3}, m = {1: 1, 2: 2}, xs = [1, 2, 3], n = 2),
%% and one `Set.Has` that is false, so a guard that always passed would show.
five() ->
    [{"Set.Has(s, n)",          yes},
     {"Map.Has(m, n)",          yes},
     {"Set.Size(s) > 2",        yes},
     {"Map.Size(m) == 2",       yes},
     {"List.Length(xs) >= 3",   yes},
     {"Set.Has(s, n + 5)",      no}].

pick_args() ->
    [#{1 => [], 2 => [], 3 => []}, #{1 => 1, 2 => 2}, [1, 2, 3], 2].

%%% F85.1–F85.4 — the five operations compile and run in every guard position.

%% F85.1
set_has_in_a_clause_guard_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(below_src())),
    Mod = build_and_load(below_src(), 'Grid'),
    ?assertEqual(3, Mod:'Stacked'(spots())).

%% F85.2
set_has_in_a_comprehension_when_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(filtered_src())),
    Mod = build_and_load(filtered_src(), 'GridWhen'),
    ?assertEqual(3, Mod:'Stacked'(spots())).

%% F85.3
map_has_in_a_switch_arm_guard_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(arm_src())),
    Mod = build_and_load(arm_src(), 'Stock'),
    ?assertEqual(stocked, Mod:'Shelf'(#{<<"tea">> => 1}, <<"tea">>)),
    ?assertEqual(missing, Mod:'Shelf'(#{<<"tea">> => 1}, <<"jam">>)).

%% F85.4
the_counting_operations_compile_and_run_in_a_guard_test() ->
    ?assertMatch({ok, _, []}, check_only(sizes_src())),
    Mod = build_and_load(sizes_src(), 'Sizes'),
    ?assertEqual(crowd, Mod:'Crowd'(#{1 => [], 2 => [], 3 => []})),
    ?assertEqual(few, Mod:'Crowd'(#{1 => []})),
    ?assertEqual(busy, Mod:'Busy'(#{<<"a">> => 1, <<"b">> => 2})),
    ?assertEqual(quiet, Mod:'Busy'(#{})),
    ?assertEqual(long, Mod:'Long'([1, 2, 3])),
    ?assertEqual(short, Mod:'Long'([1])).

%% F85.10
each_operation_compiles_and_runs_in_each_position_test_() ->
    [{lists:flatten(io_lib:format("~s in ~p", [G, P])),
      fun() ->
          Src = in_position(P, G),
          ?assertMatch({ok, _, []}, check_only(Src)),
          Mod = build_and_load(Src, 'Pos'),
          ?assertEqual(Want, apply(Mod, 'Pick', pick_args()))
      end}
     || P <- positions(), {G, Want} <- five()].

%%% F85.5–F85.8, F85.11 — what stays refused.

%% F85.11 — an admitted call does not admit what it is handed: each refused
%% call inside one is still `call_in_guard`, in every position. Before F85's
%% fix these reached `erlc`, or in a comprehension's `when` compiled and ran.
nested() ->
    [{"Set.Has(s, Big(n))",                'Big'},
     {"Set.Has(s, Map.Get(m, 1))",         'Map.Get'},
     {"Set.Has(s, List.Sum(xs))",          'List.Sum'},
     {"Set.Has(s, Enum.Sum(xs))",          'Enum.Sum'},
     {"List.Length(Map.Keys(m)) > 1",      'Map.Keys'},
     {"Set.Size(s) > Big(n)",              'Big'},
     {":erlang.length(Map.Keys(m)) > 1",   'Map.Keys'}].

%% F85.12 — a wrong arity is the row's own arity error, in every position, and
%% never the advice to move the call into the body.
arities() ->
    [{"Set.Has(s)",          'Has', 1},
     {"Set.Size(s, m) > 1",  'Size', 2},
     {"List.Length() > 1",   'Length', 0}].

a_wrong_arity_is_the_rows_own_error_test_() ->
    [{lists:flatten(io_lib:format("~s in ~p", [G, P])),
      fun() ->
          Es = errors(in_position(P, G)),
          ?assertMatch([{error, _, 'Pick', {unknown_reserved_operation, _, Op, Got, _}}],
                       [E || E = {error, _, _, {unknown_reserved_operation, _, _, _, _}} <- Es]),
          ?assertEqual([], [E || E = {error, _, _, {call_in_guard, _}} <- Es])
      end}
     || P <- positions(), {G, Op, Got} <- arities()].

%% F85.13 — a foreign guard BIF reads the same inside an admitted call as
%% beside it: typing the admitted call keeps only the errors about a row.
foreign_bif_src(G) ->
    "module Bif\n"
    "public atom Pick(set<int> s, int n)\n"
    "Pick(s, n) when " ++ G ++ " -> :yes\n"
    "Pick(_, _) -> :no\n".

a_guard_bif_reads_the_same_inside_an_admitted_call_test() ->
    Beside = check_only(foreign_bif_src(":erlang.abs(n) == 2 and Set.Has(s, n)")),
    Inside = check_only(foreign_bif_src("Set.Has(s, :erlang.abs(n))")),
    ?assertMatch({ok, _, []}, Beside),
    ?assertMatch({ok, _, []}, Inside),
    Mod = build_and_load(foreign_bif_src("Set.Has(s, :erlang.abs(n))"), 'Bif'),
    ?assertEqual(yes, Mod:'Pick'(#{2 => []}, -2)),
    ?assertEqual(no, Mod:'Pick'(#{2 => []}, 3)).

%% F85.14 — F85.7 and F85.8 again, in the arm and the comprehension.
the_wrong_argument_is_refused_in_every_position_test_() ->
    [?_assertMatch([{error, _, 'Pick', {arg_not_accepted, 'Set.Has', 1, _, _}}],
                   errors(in_position(P, "Set.Has(xs, 1)")))
     || P <- positions()].

%% F85.15 — every error a body gives about an admitted call is kept in a
%% guard: a lookup that can never succeed is refused, not left to answer false.
a_lookup_that_never_succeeds_is_refused_in_every_position_test_() ->
    [?_assertMatch([{error, _, 'Pick', {sought_never_found, 'Set.Has', 2, _, _, _, _}}],
                   [E || E = {error, _, _, {sought_never_found, _, _, _, _, _, _}}
                             <- errors(in_position(P, "Set.Has(s, (n, n))"))])
     || P <- positions()].

%% F85.16 — a refused call inside an admitted one is reported once, as the
%% guard's refusal, even when the call has a fault of its own.
refused_once() ->
    [{"Set.Has(s, Big(n, n))",            'Big'},
     {"Set.Has(s, Map.Get(xs, n))",       'Map.Get'},
     {"Set.Has(s, :string.length(n))",    ':string.length'}].

a_refused_call_inside_an_admitted_one_is_reported_once_test_() ->
    [{lists:flatten(io_lib:format("~s in ~p", [G, P])),
      ?_assertMatch([{error, _, 'Pick', {_, Callee}}], errors(in_position(P, G) ++ big()))}
     || P <- positions(), {G, Callee} <- refused_once()].

a_guard_call_credits_nothing_in_an_arm_test() ->
    Src = "module Bare\n"
          "public atom Pick(set<int> s, int n)\n"
          "Pick(s, n) -> n switch {\n"
          "    k when Set.Has(s, k) => :yes\n"
          "}\n",
    ?assertMatch([{error, _, 'Pick', {switch_inexhaustive, _, _}}], errors(Src)).

a_refused_call_inside_an_admitted_one_is_refused_test_() ->
    [{lists:flatten(io_lib:format("~s in ~p", [G, P])),
      ?_assertMatch([{error, _, 'Pick', {call_in_guard, Callee}}],
                    [E || E = {error, _, _, {call_in_guard, _}} <- errors(in_position(P, G) ++ big())])}
     || P <- positions(), {G, Callee} <- nested()].

%% F85.5
map_get_in_a_guard_is_still_refused_test() ->
    ?assertMatch([{error, _, 'Price', {call_in_guard, 'Map.Get'}}], errors(get_src())).

%% F85.6
another_standard_operation_in_a_guard_is_still_refused_test() ->
    ?assertMatch([{error, _, 'Big', {call_in_guard, 'List.Sum'}}], errors(sum_src())).

%% F85.7
an_admitted_call_over_the_wrong_argument_is_refused_test() ->
    ?assertMatch([{error, _, 'Seen', {arg_not_accepted, _, 1, _, _}}],
                 errors(wrong_arg_src())).

%% F85.8
a_guard_call_credits_nothing_so_the_fallback_is_required_test() ->
    ?assertMatch([{error, _, 'Below', {inexhaustive, _, _}} | _],
                 errors(no_fallback_src())).

%%% F85.9 — the CLI: no Erlang relay reaches the author.

%% F85.9
the_cli_compiles_and_runs_the_guard_test() ->
    case built() of
        false -> ok;
        true ->
            with_src("in.bs", below_src(), fun(Path, Root) ->
                {Rc, Out, Err} = run_cli_split_result(
                    "--src-root " ++ Root ++ " " ++ Path ++
                    " Stacked '[(0,0),(1,0),(2,0),(0,3),(5,5),(6,5)]'"),
                ?assertEqual(0, Rc),
                ?assertEqual("3", string:trim(Out)),
                ?assertEqual(nomatch, string:find(Err, "compile:"))
            end)
    end.
