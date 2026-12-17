%%% Scenarios: compiler/features/F92-an-opposite-guard-pair.md
%%% F92 — two clauses with identical heads whose guards are one comparison and its
%%% exact opposite over the same two operands count as one clause with no guard
%%% (ticket 137).

-module(guard_pair_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [errors/1, check_only/1, build_and_load/2]).

%%% Programs

%% Ticket 137's ledger: a balance against its limit.
standing_src() ->
    "module Ledger\n"
    "public string Standing(int balance, int limit)\n"
    "Standing(balance, limit) when balance >= limit -> \"over\"\n"
    "Standing(balance, limit) when balance < limit  -> \"ok\"\n".

%% Ticket 131's agents wrote these three.
maxmin_src() ->
    "module Pick\n"
    "public int Max(int a, int b)\n"
    "Max(a, b) when a >= b -> a\n"
    "Max(a, b) when a < b  -> b\n"
    "public int Min(int a, int b)\n"
    "Min(a, b) when a <= b -> a\n"
    "Min(a, b) when a > b  -> b\n".

digits_src() ->
    "module Digits\n"
    "public list<int> Of(int n)\n"
    "Of(n) -> ToDigits(n, 10, [])\n"
    "private list<int> ToDigits(int n, int b, list<int> acc)\n"
    "ToDigits(n, b, acc) when n < b  -> [n, ..acc]\n"
    "ToDigits(n, b, acc) when n >= b -> ToDigits(n / b, b, [n % b, ..acc])\n".

%% `==` with `!=` over two names, on a value no interval describes.
same_src() ->
    "module Match\n"
    "public atom Same(string a, string b)\n"
    "Same(a, b) when a == b -> :same\n"
    "Same(a, b) when a != b -> :differ\n".

%% A name against a float literal: no interval credits it today.
float_src() ->
    "module Grade\n"
    "public atom Of(float score)\n"
    "Of(score) when score >= 0.5 -> :pass\n"
    "Of(score) when score < 0.5  -> :fail\n".

%% A clause between the pair is still reached.
between_src() ->
    "module Exam\n"
    "public atom Grade(int score, int pass)\n"
    "Grade(score, pass) when score >= pass -> :pass\n"
    "Grade(0, _) -> :absent\n"
    "Grade(score, pass) when score < pass -> :fail\n".

%% A clause after the pair can never be reached.
after_src() ->
    standing_src() ++
    "Standing(_, _) -> \"unknown\"\n".

%%% Still refused

%% Three comparisons that cover every case, but no two are opposites.
three_way_src() ->
    "module Cmp\n"
    "public atom Order(int a, int b)\n"
    "Order(a, b) when a < b  -> :lt\n"
    "Order(a, b) when a == b -> :eq\n"
    "Order(a, b) when a > b  -> :gt\n".

%% The opposite written with its operands swapped.
swapped_src() ->
    "module Swap\n"
    "public int Max(int a, int b)\n"
    "Max(a, b) when a >= b -> a\n"
    "Max(a, b) when b > a  -> b\n".

%% An operand that can fail: with b = 0 both guards fail.
arith_src() ->
    "module Div\n"
    "public atom Even(int a, int b)\n"
    "Even(a, b) when a % b == 0 -> :yes\n"
    "Even(a, b) when a % b != 0 -> :no\n".

%% One guard of the pair is a conjunction, so they are not opposites.
compound_src() ->
    "module Both\n"
    "public atom Pick(int a, int b, int c)\n"
    "Pick(a, b, c) when a >= b and c > 0 -> :first\n"
    "Pick(a, b, c) when a < b            -> :second\n".

%% The heads differ, so the guards are not over the same values.
heads_src() ->
    "module Heads\n"
    "public atom Pick(int a, int b)\n"
    "Pick(0, b) when 0 >= b -> :first\n"
    "Pick(a, b) when a < b  -> :second\n".

%% The same pair in a switch: arms are not clause heads (ticket 137 Q2).
arm_src() ->
    "module Arm\n"
    "public string Standing(int balance, int limit)\n"
    "Standing(balance, limit) -> balance switch {\n"
    "    b when b >= limit => \"over\",\n"
    "    b when b < limit  => \"ok\"\n"
    "}\n".

%% List elements share one path: the heads match the same values, but `x` is
%% the first element in one and the second in the other. `[-1, 5]` reaches no
%% clause.
list_swap_src() ->
    "module Lst\n"
    "public atom Go(list<int> xs)\n"
    "Go([])  -> :empty\n"
    "Go([_]) -> :one\n"
    "Go([x, y, ..r]) when x > 0  -> :first\n"
    "Go([y, x, ..r]) when x <= 0 -> :second\n".

%% An ordering against an int literal gains `is_integer/1` when emitted, so
%% `:none` fails both guards.
kinded_src() ->
    "module Opt\n"
    "type N = int | :none\n"
    "public atom Go(N n)\n"
    "Go(n) when n >= 5 -> :big\n"
    "Go(n) when n < 5  -> :small\n".

refused(Fn, Src) ->
    ?assertMatch([{error, _, Fn, {inexhaustive, _, _}} | _], errors(Src)).

%%% F92.1–F92.6 — an opposite pair compiles and runs.

%% F92.1
the_ledger_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(standing_src())),
    Mod = build_and_load(standing_src(), 'Ledger'),
    ?assertEqual(<<"over">>, Mod:'Standing'(120, 100)),
    ?assertEqual(<<"over">>, Mod:'Standing'(100, 100)),
    ?assertEqual(<<"ok">>, Mod:'Standing'(40, 100)).

%% F92.2
max_and_min_compile_and_run_test() ->
    ?assertMatch({ok, _, []}, check_only(maxmin_src())),
    Mod = build_and_load(maxmin_src(), 'Pick'),
    ?assertEqual(7, Mod:'Max'(7, 3)),
    ?assertEqual(7, Mod:'Max'(3, 7)),
    ?assertEqual(5, Mod:'Max'(5, 5)),
    ?assertEqual(3, Mod:'Min'(7, 3)),
    ?assertEqual(3, Mod:'Min'(3, 7)),
    ?assertEqual(5, Mod:'Min'(5, 5)).

%% F92.3
to_digits_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(digits_src())),
    Mod = build_and_load(digits_src(), 'Digits'),
    ?assertEqual([1, 2, 0, 4], Mod:'Of'(1204)),
    ?assertEqual([7], Mod:'Of'(7)).

%% F92.4
equal_and_not_equal_compile_and_run_test() ->
    ?assertMatch({ok, _, []}, check_only(same_src())),
    Mod = build_and_load(same_src(), 'Match'),
    ?assertEqual(same, Mod:'Same'(<<"tea">>, <<"tea">>)),
    ?assertEqual(differ, Mod:'Same'(<<"tea">>, <<"jam">>)).

%% F92.5
a_name_against_a_float_literal_compiles_and_runs_test() ->
    ?assertMatch({ok, _, []}, check_only(float_src())),
    Mod = build_and_load(float_src(), 'Grade'),
    ?assertEqual(pass, Mod:'Of'(0.5)),
    ?assertEqual(fail, Mod:'Of'(0.25)).

%% F92.6
a_clause_between_the_pair_is_still_reached_test() ->
    ?assertMatch({ok, _, []}, check_only(between_src())),
    Mod = build_and_load(between_src(), 'Exam'),
    ?assertEqual(absent, Mod:'Grade'(0, 5)),
    ?assertEqual(fail, Mod:'Grade'(3, 5)),
    ?assertEqual(pass, Mod:'Grade'(5, 5)).

%% F92.7
a_clause_after_the_pair_is_unreachable_test() ->
    {ok, _, Warnings} = check_only(after_src()),
    ?assertMatch([{warning, _, 'Standing', {unreachable_clause, 3}}], Warnings).

%%% F92.8–F92.13 — anything that is not an exact opposite pair is refused, as before.

%% F92.8
a_three_way_split_over_two_names_is_refused_test() ->
    refused('Order', three_way_src()).

%% F92.9
swapped_operands_are_refused_test() ->
    refused('Max', swapped_src()).

%% F92.10
an_operand_that_can_fail_is_refused_test() ->
    refused('Even', arith_src()).

%% F92.11
a_conjunction_is_not_an_opposite_test() ->
    refused('Pick', compound_src()).

%% F92.12
differing_heads_are_refused_test() ->
    refused('Pick', heads_src()).

%% F92.13
the_pair_in_a_switch_is_refused_test() ->
    ?assertMatch([{error, _, 'Standing', {switch_inexhaustive, _, _}} | _],
                 errors(arm_src())).

%% F92.15
heads_written_differently_over_a_list_are_refused_test() ->
    refused('Go', list_swap_src()).

%% F92.16
an_ordering_against_an_int_literal_over_a_union_is_refused_test() ->
    refused('Go', kinded_src()).

