%%% Scenarios: compiler/features/F88-list-first-and-last.md
%%% `List.First` and `List.Last` are pairs (ticket 96 Q3, spelled by ticket
%%% 108): the plain name crashes on an empty list and the `?` form answers
%%% `:nothing`, so its type is `option<T>`. Each scenario is read at the
%%% boundary, as what `bsc` prints for a program or refuses about it. The lists
%%% the tests read have different first and last elements, so a `Last` lowered
%%% as `First` cannot pass, and the empty list arrives as an argument, so the
%%% checker never sees it as a literal.
-module(list_first_last_tests).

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
%% Read from the `.abstr` forms, since erlc may compile `hd/1` to an
%% instruction and leave no import behind.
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

%% The four calls over one list of `int`.
first()  -> "public int Go(list<int> xs)\nGo(xs) -> List.First(xs)\n".
last()   -> "public int Go(list<int> xs)\nGo(xs) -> List.Last(xs)\n".
qfirst() -> "public option<int> Go(list<int> xs)\nGo(xs) -> List.?First(xs)\n".
qlast()  -> "public option<int> Go(list<int> xs)\nGo(xs) -> List.?Last(xs)\n".

%% An order desk: the list is newest order first, each order its id and its
%% customer. Records cannot be handed in from the command line, so an order
%% is a tuple here.
desk() ->
    "module Desk\n"
    "\n"
    "type Order = (int, string)\n"
    "\n"
    "public string LatestCustomer(list<Order> orders)\n"
    "LatestCustomer(orders) -> Customer(List.First(orders))\n"
    "\n"
    "public int OldestId(list<Order> orders)\n"
    "OldestId(orders) -> Id(List.Last(orders))\n"
    "\n"
    "public string Banner(list<Order> orders)\n"
    "Banner(orders) -> List.?First(orders) switch {\n"
    "    :nothing         => \"no orders yet\",\n"
    "    (_, customer)    => customer\n"
    "}\n"
    "\n"
    "public int FirstOrderId(list<Order> orders)\n"
    "FirstOrderId(orders) -> List.?Last(orders) switch {\n"
    "    :nothing => 0,\n"
    "    (id, _)  => id\n"
    "}\n"
    "\n"
    "private string Customer(Order o)\n"
    "Customer((_, c)) -> c\n"
    "\n"
    "private int Id(Order o)\n"
    "Id((id, _)) -> id\n".

orders() -> "'[(3, \"cy\"), (2, \"bo\"), (1, \"ann\")]'".

%%% The program

%% F88.1 — the plain forms read the newest and the oldest order, and the
%% marked forms close a switch over an empty desk.
an_order_desk_reads_its_newest_and_oldest_order_test() ->
    ?assertEqual("\"cy\"", value(run_named("Desk.bs", desk(), "LatestCustomer " ++ orders()))),
    ?assertEqual("1", value(run_named("Desk.bs", desk(), "OldestId " ++ orders()))),
    ?assertEqual("\"cy\"", value(run_named("Desk.bs", desk(), "Banner " ++ orders()))),
    ?assertEqual("\"no orders yet\"", value(run_named("Desk.bs", desk(), "Banner '[]'"))),
    ?assertEqual("1", value(run_named("Desk.bs", desk(), "FirstOrderId " ++ orders()))),
    ?assertEqual("0", value(run_named("Desk.bs", desk(), "FirstOrderId '[]'"))).

%%% The pair

%% F88.2 — the plain names answer the first and the last element.
first_and_last_answer_the_ends_of_a_list_test() ->
    ?assertEqual("3", value(run(first(), "Go '[3,5,7]'"))),
    ?assertEqual("7", value(run(last(), "Go '[3,5,7]'"))).

%% F88.3 — the plain names crash on an empty list, with OTP's own crash: `hd/1`
%% raises `badarg` and `lists:last/1` has no clause for `[]`.
first_crashes_on_an_empty_list_test() ->
    Out = run(first(), "Go '[]'"),
    bad_rc(Out),
    has(Out, "crashed: error:badarg"),
    lacks(Out, ":nothing").

last_crashes_on_an_empty_list_test() ->
    Out = run(last(), "Go '[]'"),
    bad_rc(Out),
    has(Out, "crashed: error:function_clause"),
    lacks(Out, ":nothing").

%% F88.4 — the marked forms answer the element, or `:nothing` on `[]`.
the_second_forms_answer_the_ends_of_a_list_test() ->
    ?assertEqual("3", value(run(qfirst(), "Go '[3,5,7]'"))),
    ?assertEqual("7", value(run(qlast(), "Go '[3,5,7]'"))).

the_second_forms_answer_nothing_on_an_empty_list_test() ->
    F = run(qfirst(), "Go '[]'"),
    ok_rc(F),
    ?assertEqual(":nothing", value(F)),
    L = run(qlast(), "Go '[]'"),
    ok_rc(L),
    ?assertEqual(":nothing", value(L)).

%%% The types

%% F88.5 — the element's type flows through: a `list<string>`'s first element
%% is a `string`, and is refused where an `int` is declared.
the_plain_forms_return_the_element_type_test() ->
    ok_rc(compile("public string Go(list<string> names)\n"
                  "Go(names) -> List.First(names)\n")),
    ok_rc(compile("public string Go(list<string> names)\n"
                  "Go(names) -> List.Last(names)\n")),
    bad_rc(compile("public int Go(list<string> names)\n"
                   "Go(names) -> List.First(names)\n")),
    bad_rc(compile("public int Go(list<string> names)\n"
                   "Go(names) -> List.Last(names)\n")).

%% ... and the element is usable as one: handed to a `string` operation.
the_first_element_is_used_as_a_string_test() ->
    Body = "public list<string> Go(list<string> lines)\n"
           "Go(lines) -> String.Split(List.First(lines), \",\")\n",
    ?assertEqual("[\"a\", \"b\"]", value(run(Body, "Go '[\"a,b\", \"c\"]'"))).

%% The marked forms are `option<T>`: `:nothing` is in the answer, so an `int`
%% return is refused naming it.
the_second_forms_return_an_option_of_the_element_type_test() ->
    ok_rc(compile(qfirst())),
    ok_rc(compile(qlast())),
    F = compile("public int Go(list<int> xs)\nGo(xs) -> List.?First(xs)\n"),
    bad_rc(F),
    has(F, ":nothing"),
    L = compile("public int Go(list<int> xs)\nGo(xs) -> List.?Last(xs)\n"),
    bad_rc(L),
    has(L, ":nothing").

%% F88.6 — two arms close a switch over the marked form, with no catch-all.
a_switch_over_the_second_form_is_exhaustive_in_two_arms_test() ->
    Body = "public int Go(list<int> xs)\n"
           "Go(xs) -> List.?Last(xs) switch {\n"
           "    :nothing => 0,\n"
           "    v => v\n"
           "}\n",
    ?assertEqual("7", value(run(Body, "Go '[3,5,7]'"))),
    ?assertEqual("0", value(run(Body, "Go '[]'"))).

%% F88.7 — an argument that is no list is refused, naming the call as written.
a_non_list_is_refused_test() ->
    Q = compile("public option<int> Go(int n)\nGo(n) -> List.?First(n)\n"),
    bad_rc(Q),
    has(Q, "List.?First"),
    P = compile("public string Go(string s)\nGo(s) -> List.Last(s)\n"),
    bad_rc(P),
    has(P, "List.Last"),
    %% Refused for its argument, not as an operation `List` lacks: before F88
    %% the same call was refused as unknown, which also names `List.Last`.
    lacks(P, "no operation").

%% F88.8 — a pipe feeds either form as it feeds any row.
a_pipe_feeds_both_forms_test() ->
    ?assertEqual("3", value(run("public int Go(list<int> xs)\n"
                                "Go(xs) -> xs |> List.First()\n", "Go '[3,5,7]'"))),
    ?assertEqual(":nothing", value(run("public option<int> Go(list<int> xs)\n"
                                       "Go(xs) -> xs |> List.?Last()\n", "Go '[]'"))).

%%% The lowering

%% F88.9 — the plain forms are OTP's own `hd/1` and `lists:last/1`, called at
%% the site; the marked forms are written into the calling module, so no
%% capitalised module is ever called.
the_forms_lower_into_otp_and_the_calling_module_test() ->
    {Root, Out} = compile_at("public (int, int, option<int>, option<int>) Go(list<int> xs)\n"
                             "Go(xs) -> (List.First(xs), List.Last(xs), "
                             "List.?First(xs), List.?Last(xs))\n"),
    ok_rc(Out),
    Calls = remote_calls(Root, "P"),
    ?assert(lists:member({erlang, hd, 1}, Calls)),
    ?assert(lists:member({lists, last, 1}, Calls)),
    Mods = lists:usort([M || {M, _, _} <- imports(Root, "P")]),
    ?assertEqual([], [M || M <- Mods,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]).

%%% The refusals around the pair

%% F88.10 — a one-form operation under `List` now names the pairs `List` has.
a_marker_on_one_form_lists_lists_pairs_test() ->
    Out = compile("public int Go(list<int> xs)\nGo(xs) -> List.?Sum(xs)\n"),
    bad_rc(Out),
    has(Out, "`List.Sum` has no second form"),
    has(Out, "`List.?First`"),
    has(Out, "`List.?Last`").

%% F88.11 — the marked form takes the plain form's arity.
the_second_form_has_the_plain_forms_arity_test() ->
    Out = compile("public option<int> Go(list<int> xs)\nGo(xs) -> List.?First(xs, 1)\n"),
    bad_rc(Out),
    has(Out, "`List.?First` takes 1 argument").
