%%% Scenarios: compiler/features/F89-enum-pairs.md
%%% `Enum.At`, `Enum.Max`, `Enum.Min`, `Enum.MaxBy`, `Enum.MinBy` and
%%% `Enum.Find` are pairs (ticket 96 Q3, spelled by ticket 108, under `Enum` by
%%% ticket 138): the plain name crashes where there is nothing to answer and
%%% the `?` form answers `:nothing`, so its type is `option<T>`. Each scenario
%%% is read at the boundary, as what `bsc` prints for a program or refuses
%%% about it. The lists put the largest element in the middle, the keys in the
%%% opposite order to the elements, and two elements a predicate accepts, so a
%%% form that reads the wrong end, the element instead of its key, or the last
%%% match cannot pass. An empty list arrives as an argument, so the checker
%%% never sees it as a literal.
-module(enum_pairs_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

in_dir(Files) ->
    Root = bs_test_support:fixture_root(),
    Paths = [bs_test_support:place(Root, N, S) || {N, S} <- Files],
    {Root, hd(Paths)}.

compile_at(Body) ->
    {Root, Main} = in_dir([caller(Body)]),
    {Root, bs_test_support:run_cli("--src-root " ++ Root ++ " -o " ++ Root
                                   ++ "/out " ++ Main)}.

compile(Body) ->
    {_Root, Out} = compile_at(Body),
    Out.

run_named(Name, Src, Call) ->
    {Root, Main} = in_dir([{Name, Src}]),
    bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " " ++ Call).

run(Body, Call) -> run_named("P.bs", "module P\n" ++ Body, Call).

ok_rc(Out)    -> ?assert(string:find(Out, "rc:0") =/= nomatch).
bad_rc(Out)   -> ?assert(string:find(Out, "rc:1") =/= nomatch).
has(Out, S)   -> ?assert(string:find(Out, S) =/= nomatch).
lacks(Out, S) -> ?assertEqual(nomatch, string:find(Out, S)).
value(Out)    -> string:trim(hd(string:split(Out, "\n"))).

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

%% Every remote call the emitted module writes, as `{Module, Function, Arity}`.
remote_calls(Root, Mod) ->
    {ok, Forms} = file:consult(filename:join([Root, "out", Mod ++ ".abstr"])),
    calls_in(Forms).

calls_in({call, _, {remote, _, {atom, _, M}, {atom, _, F}}, As}) ->
    [{M, F, length(As)} | calls_in(As)];
calls_in(T) when is_tuple(T) -> calls_in(tuple_to_list(T));
calls_in(L) when is_list(L)  -> lists:append([calls_in(X) || X <- L]);
calls_in(_)                  -> [].

imports(Root, Beam) ->
    {ok, {_, [{imports, Is}]}} =
        beam_lib:chunks(Root ++ "/out/" ++ Beam ++ ".beam", [imports]),
    Is.

%% One call over a list of `int`, as `Go(xs)`; `Ret` is the declared return.
one(Ret, Call) ->
    "public " ++ Ret ++ " Go(list<int> xs)\nGo(xs) -> " ++ Call ++ "\n".

%% One call over a list of `int` and an index.
at(Ret, Call) ->
    "public " ++ Ret ++ " Go(list<int> xs, int i)\nGo(xs, i) -> " ++ Call ++ "\n".

%% A list of orders, each its id and its total. The largest id is the
%% smallest total, so a `MaxBy` that compares the elements and not the keys
%% answers the wrong order.
desk() ->
    "module Desk\n"
    "\n"
    "type Order = (int, int)\n"
    "\n"
    "public int Biggest(list<Order> orders)\n"
    "Biggest(orders) -> Id(Enum.MaxBy(orders, o => Total(o)))\n"
    "\n"
    "public int Smallest(list<Order> orders)\n"
    "Smallest(orders) -> Id(Enum.MinBy(orders, o => Total(o)))\n"
    "\n"
    "public int FirstUnder(list<Order> orders, int limit)\n"
    "FirstUnder(orders, limit) -> Enum.?Find(orders, o => Total(o) < limit) switch {\n"
    "    :nothing => 0,\n"
    "    o        => Id(o)\n"
    "}\n"
    "\n"
    "public int Third(list<Order> orders)\n"
    "Third(orders) -> Id(Enum.At(orders, 2))\n"
    "\n"
    "private int Id(Order o)\n"
    "Id((id, _)) -> id\n"
    "\n"
    "private int Total(Order o)\n"
    "Total((_, t)) -> t\n".

orders() -> "'[(1, 900), (2, 300), (3, 700), (4, 100)]'".

%%% The program

%% F89.1 — an order desk finds its biggest and smallest order by total, the
%% first order under a limit, and its third order.
an_order_desk_finds_orders_by_their_totals_test() ->
    ?assertEqual("1", value(run_named("Desk.bs", desk(), "Biggest " ++ orders()))),
    ?assertEqual("4", value(run_named("Desk.bs", desk(), "Smallest " ++ orders()))),
    %% Two orders are under 500, and the first of them is neither end.
    ?assertEqual("2", value(run_named("Desk.bs", desk(), "FirstUnder " ++ orders() ++ " 500"))),
    ?assertEqual("0", value(run_named("Desk.bs", desk(), "FirstUnder " ++ orders() ++ " 50"))),
    ?assertEqual("0", value(run_named("Desk.bs", desk(), "FirstUnder '[]' 500"))),
    ?assertEqual("3", value(run_named("Desk.bs", desk(), "Third " ++ orders()))).

%%% Max and Min

%% F89.2 — `Max` and `Min` answer the largest and the smallest element,
%% wherever in the list it is, and their marked forms answer the same.
max_and_min_answer_the_largest_and_smallest_test() ->
    ?assertEqual("7", value(run(one("int", "Enum.Max(xs)"), "Go '[3,7,5]'"))),
    ?assertEqual("3", value(run(one("int", "Enum.Min(xs)"), "Go '[5,3,7]'"))),
    ?assertEqual("7", value(run(one("option<int>", "Enum.?Max(xs)"), "Go '[3,7,5]'"))),
    ?assertEqual("3", value(run(one("option<int>", "Enum.?Min(xs)"), "Go '[5,3,7]'"))).

%%% MaxBy and MinBy

%% F89.3 — `MaxBy` and `MinBy` compare the key the function answers, not the
%% element, and the first of two equal keys wins, as Elixir's does.
max_by_and_min_by_compare_keys_test() ->
    %% Negating: the largest key is the smallest element.
    ?assertEqual("1", value(run(one("int", "Enum.MaxBy(xs, x => 0 - x)"), "Go '[3,1,5]'"))),
    ?assertEqual("5", value(run(one("int", "Enum.MinBy(xs, x => 0 - x)"), "Go '[3,5,1]'"))),
    ?assertEqual("1", value(run(one("option<int>", "Enum.?MaxBy(xs, x => 0 - x)"), "Go '[3,1,5]'"))),
    ?assertEqual("5", value(run(one("option<int>", "Enum.?MinBy(xs, x => 0 - x)"), "Go '[3,5,1]'"))).

first_of_equal_keys_wins_test() ->
    %% `x % 2` is the key: 4 and 6 tie at 0, 3 and 5 tie at 1.
    ?assertEqual("3", value(run(one("int", "Enum.MaxBy(xs, x => x % 2)"), "Go '[4,3,6,5]'"))),
    ?assertEqual("4", value(run(one("int", "Enum.MinBy(xs, x => x % 2)"), "Go '[3,4,5,6]'"))),
    ?assertEqual("3", value(run(one("option<int>", "Enum.?MaxBy(xs, x => x % 2)"), "Go '[4,3,6,5]'"))),
    ?assertEqual("4", value(run(one("option<int>", "Enum.?MinBy(xs, x => x % 2)"), "Go '[3,4,5,6]'"))).

%%% Find

%% F89.4 — `Find` answers the first element the predicate accepts.
find_answers_the_first_match_test() ->
    ?assertEqual("6", value(run(one("int", "Enum.Find(xs, x => x > 4)"), "Go '[3,6,8]'"))),
    ?assertEqual("6", value(run(one("option<int>", "Enum.?Find(xs, x => x > 4)"), "Go '[3,6,8]'"))),
    ?assertEqual(":nothing",
                 value(run(one("option<int>", "Enum.?Find(xs, x => x > 9)"), "Go '[3,6,8]'"))).

%%% At

%% F89.5 — `At` counts from 0, and a negative index counts from the end.
at_counts_from_zero_and_from_the_end_test() ->
    Go = fun(I) -> value(run(at("int", "Enum.At(xs, i)"), "Go '[3,5,7]' " ++ I)) end,
    ?assertEqual("3", Go("0")),
    ?assertEqual("7", Go("2")),
    ?assertEqual("7", Go("-1")),
    ?assertEqual("3", Go("-3")).

%% ... and its marked form answers `:nothing` past either end.
the_marked_at_answers_nothing_past_either_end_test() ->
    Go = fun(I) -> value(run(at("option<int>", "Enum.?At(xs, i)"), "Go '[3,5,7]' " ++ I)) end,
    ?assertEqual("3", Go("0")),
    ?assertEqual("7", Go("-1")),
    ?assertEqual(":nothing", Go("3")),
    ?assertEqual(":nothing", Go("-4")),
    ?assertEqual(":nothing", value(run(at("option<int>", "Enum.?At(xs, i)"), "Go '[]' 0"))).

%%% The plain forms crash

%% F89.6 — where there is nothing to answer the plain form crashes, and the
%% marked form answers `:nothing`. What the crash says is OTP's for `Max` and
%% `Min`, and an open question for the rest, so only `crashed:` is read.
the_plain_forms_crash_where_nothing_answers_test() ->
    Crash = fun(Body, Call) ->
                Out = run(Body, Call),
                bad_rc(Out),
                has(Out, "crashed:"),
                lacks(Out, ":nothing")
            end,
    Crash(one("int", "Enum.Max(xs)"), "Go '[]'"),
    Crash(one("int", "Enum.Min(xs)"), "Go '[]'"),
    Crash(one("int", "Enum.MaxBy(xs, x => x)"), "Go '[]'"),
    Crash(one("int", "Enum.MinBy(xs, x => x)"), "Go '[]'"),
    Crash(one("int", "Enum.Find(xs, x => x > 9)"), "Go '[3,6,8]'"),
    Crash(at("int", "Enum.At(xs, i)"), "Go '[3,5,7]' 3"),
    Crash(at("int", "Enum.At(xs, i)"), "Go '[3,5,7]' -4").

the_marked_forms_answer_nothing_on_an_empty_list_test() ->
    Nothing = fun(Call) ->
                  Out = run(one("option<int>", Call), "Go '[]'"),
                  ok_rc(Out),
                  ?assertEqual(":nothing", value(Out))
              end,
    Nothing("Enum.?Max(xs)"),
    Nothing("Enum.?Min(xs)"),
    Nothing("Enum.?MaxBy(xs, x => x)"),
    Nothing("Enum.?MinBy(xs, x => x)"),
    Nothing("Enum.?Find(xs, x => x > 0)").

%%% The types

%% F89.7 — the element's type flows through the plain forms, and a marked
%% form is `option<T>`, refused where `T` is declared, naming `:nothing`.
the_types_follow_the_element_test() ->
    Str = fun(Call) -> "public string Go(list<string> s)\nGo(s) -> " ++ Call ++ "\n" end,
    Int = fun(Call) -> "public int Go(list<string> s)\nGo(s) -> " ++ Call ++ "\n" end,
    Calls = ["Enum.Max(s)", "Enum.Min(s)", "Enum.At(s, 0)",
             "Enum.MaxBy(s, x => x)", "Enum.MinBy(s, x => x)", "Enum.Find(s, x => x == \"a\")"],
    [ok_rc(compile(Str(C))) || C <- Calls],
    [bad_rc(compile(Int(C))) || C <- Calls],
    Marked = ["Enum.?Max(xs)", "Enum.?Min(xs)", "Enum.?At(xs, 0)",
              "Enum.?MaxBy(xs, x => x)", "Enum.?MinBy(xs, x => x)",
              "Enum.?Find(xs, x => x > 0)"],
    [begin
         Out = compile(one("int", C)),
         bad_rc(Out),
         has(Out, ":nothing")
     end || C <- Marked].

%% The function's parameter is the element: a predicate that splits an `int`
%% as a `string` is refused.
the_function_takes_the_element_test() ->
    Out = compile(one("int", "Enum.Find(xs, x => List.Length(String.Split(x, \",\")) > 2)")),
    bad_rc(Out),
    %% Refused for the predicate, not as an operation `Enum` lacks, which is
    %% what refused it before F89.
    lacks(Out, "no operation"),
    has(Out, "String.Split").

%% F89.8 — a switch over a marked form closes with a `:nothing` arm, and is
%% refused without one.
a_switch_over_a_marked_form_needs_its_nothing_arm_test() ->
    Closed = "public int Go(list<int> xs)\n"
             "Go(xs) -> Enum.?Max(xs) switch {\n"
             "    :nothing => 0,\n"
             "    v => v\n"
             "}\n",
    ?assertEqual("7", value(run(Closed, "Go '[3,7,5]'"))),
    ?assertEqual("0", value(run(Closed, "Go '[]'"))),
    Open = "public int Go(list<int> xs)\n"
           "Go(xs) -> Enum.?Max(xs) switch {\n"
           "    v when v > 0 => v,\n"
           "    0 => 0\n"
           "}\n",
    Out = compile(Open),
    bad_rc(Out),
    has(Out, ":nothing").

%%% Where they live

%% F89.9 — under `List` each is refused as an operation `List` lacks, while
%% the same call under `Enum` compiles. The refusal held before F89; the
%% `Enum` half is what was red.
under_list_they_are_refused_test() ->
    Pairs = [{"List.Max(xs)", "Enum.Max(xs)"},
             {"List.Min(xs)", "Enum.Min(xs)"},
             {"List.MaxBy(xs, x => x)", "Enum.MaxBy(xs, x => x)"},
             {"List.MinBy(xs, x => x)", "Enum.MinBy(xs, x => x)"},
             {"List.Find(xs, x => x > 0)", "Enum.Find(xs, x => x > 0)"},
             {"List.?Max(xs)", "Enum.Max(xs)"}],
    [begin
         L = compile(one("int", Under)),
         bad_rc(L),
         has(L, "has no operation of that name"),
         ok_rc(compile(one("int", Right)))
     end || {Under, Right} <- Pairs],
    A = compile(at("int", "List.At(xs, i)")),
    bad_rc(A),
    has(A, "has no operation of that name"),
    ok_rc(compile(at("int", "Enum.At(xs, i)"))).

%% F89.10 — a map is no list: the rows are over lists only.
a_map_is_refused_test() ->
    Out = compile("public int Go(map<int, int> m)\nGo(m) -> Enum.Max(m)\n"),
    bad_rc(Out),
    has(Out, "Enum.Max"),
    lacks(Out, "no operation").

%%% The lowering

%% F89.11 — `Max` and `Min` are OTP's `lists:max/1` and `lists:min/1`, called
%% at the site; the rest are written into the calling module, so no
%% capitalised module is ever called.
the_forms_lower_into_otp_and_the_calling_module_test() ->
    {Root, Out} = compile_at(
        "public (int, int, option<int>, int, option<int>) Go(list<int> xs)\n"
        "Go(xs) -> (Enum.Max(xs), Enum.Min(xs), Enum.?MaxBy(xs, x => x), "
        "Enum.At(xs, 0), Enum.?Find(xs, x => x > 0))\n"),
    ok_rc(Out),
    Calls = remote_calls(Root, "P"),
    ?assert(lists:member({lists, max, 1}, Calls)),
    ?assert(lists:member({lists, min, 1}, Calls)),
    Mods = lists:usort([M || {M, _, _} <- imports(Root, "P")]),
    ?assertEqual([], [M || M <- Mods,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]).

%%% The marker

%% F89.12 — a one-form operation under `Enum` names the pairs `Enum` now has.
a_marker_on_one_form_lists_enums_pairs_test() ->
    Out = compile(one("int", "Enum.?Sum(xs)")),
    bad_rc(Out),
    has(Out, "`Enum.Sum` has no second form"),
    has(Out, "`Enum.?Max`"),
    has(Out, "`Enum.?Find`").
