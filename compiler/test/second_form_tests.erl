%%% Scenarios: compiler/features/F81-the-second-form.md
%%% A `?` after a qualifier's dot calls the form of a standard operation that
%%% answers where the plain call would crash (ticket 108): `Map.Get` crashes on
%%% a missing key and `Map.?Get` returns `:nothing`. Each scenario is read at
%%% the boundary, as what `bsc` prints for a program or refuses about it. The
%%% refusals come in pairs: every one has a neighbouring program that must
%%% still be accepted, and a check missing that half passes the red test while
%%% taking a working form away.
-module(second_form_tests).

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
lacks(Out, S) -> ?assertEqual(nomatch, string:find(Out, S)).
errors(Out)   -> length(string:split(Out, "error:", all)) - 1.
value(Out)    -> string:trim(hd(string:split(Out, "\n"))).

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

imports(Root, Beam) ->
    {ok, {_, [{imports, Is}]}} =
        beam_lib:chunks(Root ++ "/out/" ++ Beam ++ ".beam", [imports]),
    Is.

%% Every remote call the emitted module writes, as `{Module, Function, Args}`.
remote_calls(Root, Mod) ->
    {ok, Forms} = file:consult(filename:join([Root, "out", Mod ++ ".abstr"])),
    calls_in(Forms).

calls_in({call, _, {remote, _, {atom, _, M}, {atom, _, F}}, As}) ->
    [{M, F, As} | calls_in(As)];
calls_in(T) when is_tuple(T) -> calls_in(tuple_to_list(T));
calls_in(L) when is_list(L)  -> lists:append([calls_in(X) || X <- L]);
calls_in(_)                  -> [].

%% One map, `{1 => n}`, read at the key the caller passes.
plain()  -> "public int Go(int n, int k)\n"
            "Go(n, k) -> Map.Get(Map.FromList([(1, n)]), k)\n".
second() -> "public option<int> Go(int n, int k)\n"
            "Go(n, k) -> Map.?Get(Map.FromList([(1, n)]), k)\n".

%%% The pair

%% F81.1 — the plain name is the assertive form (48 Q8, 96 Q3).
map_get_returns_the_value_at_a_present_key_test() ->
    ?assertEqual("7", value(run(plain(), "Go 7 1"))).

%% A missing key is OTP's own `{badkey, K}`, which names the key, and `bsc`
%% prints the key as B# spells it.
map_get_crashes_on_a_missing_key_naming_it_test() ->
    Out = run(plain(), "Go 7 2"),
    bad_rc(Out),
    has(Out, "crashed: badkey 2"),
    Text = run("public int Go(int n, string k)\n"
               "Go(n, k) -> Map.Get({ \"a\" = n }, k)\n", "Go 7 '<<\"b\">>'"),
    bad_rc(Text),
    has(Text, "crashed: badkey \"b\"").

%% F81.2 — the marked call answers instead.
the_second_form_returns_the_value_at_a_present_key_test() ->
    ?assertEqual("7", value(run(second(), "Go 7 1"))).

the_second_form_returns_nothing_at_a_missing_key_test() ->
    Out = run(second(), "Go 7 2"),
    ok_rc(Out),
    ?assertEqual(":nothing", value(Out)).

%% F81.3 — each form keeps the map's value type; a row typed at `term` would
%% pass both value tests above and fail every one of these.
map_get_returns_the_maps_value_type_test() ->
    ok_rc(compile("public int Go(map<string, int> m, string k)\n"
                  "Go(m, k) -> Map.Get(m, k)\n")),
    bad_rc(compile("public string Go(map<string, int> m, string k)\n"
                   "Go(m, k) -> Map.Get(m, k)\n")).

the_second_form_returns_an_option_of_the_value_type_test() ->
    ok_rc(compile("public option<int> Go(map<string, int> m, string k)\n"
                  "Go(m, k) -> Map.?Get(m, k)\n")),
    Out = compile("public int Go(map<string, int> m, string k)\n"
                  "Go(m, k) -> Map.?Get(m, k)\n"),
    bad_rc(Out),
    has(Out, ":nothing").

%% A field set is a map, read the same way (48 Q7).
map_get_reads_a_field_set_test() ->
    ?assertEqual("7", value(run("public int Go(int n)\n"
                                "Go(n) -> Map.Get({ \"a\" = n, \"b\" = 2 }, \"a\")\n",
                                "Go 7"))).

%% F81.4 — the two arms close the switch with no catch-all, which is what the
%% `using :maps` route could not offer: its read came back as `term`.
a_switch_over_the_second_form_is_exhaustive_in_two_arms_test() ->
    Body = "public int Go(int n, int k)\n"
           "Go(n, k) -> Map.?Get(Map.FromList([(1, n)]), k) switch {\n"
           "    :nothing => 0,\n"
           "    v => v\n"
           "}\n",
    ?assertEqual("7", value(run(Body, "Go 7 1"))),
    ?assertEqual("0", value(run(Body, "Go 7 2"))).

%% F81.5 — the key is a sought value (ticket 118 Q5): one no key could equal is
%% refused, and it does not widen the map's key type to make the call fit.
a_key_the_map_cannot_hold_is_refused_test() ->
    Plain = compile("public int Go(map<string, int> m)\n"
                    "Go(m) -> Map.Get(m, 5)\n"),
    bad_rc(Plain),
    has(Plain, "Map.Get"),
    has(Plain, "string"),
    Second = compile("public option<int> Go(map<string, int> m)\n"
                     "Go(m) -> Map.?Get(m, :k)\n"),
    bad_rc(Second),
    has(Second, "Map.?Get").

%% The control: a key that could be present is accepted, `term` included.
a_key_that_could_be_present_is_accepted_test() ->
    [ok_rc(compile(B)) || B <-
        ["public int Go(map<string, int> m, term k)\nGo(m, k) -> Map.Get(m, k)\n",
         "public option<int> Go(map<string | int, int> m)\nGo(m) -> Map.?Get(m, 5)\n"]].

%% F81.6 — the marked call is a call, so a pipe feeds it its first argument.
a_pipe_feeds_the_second_form_test() ->
    Body = "public option<int> Go(int n, int k)\n"
           "Go(n, k) -> Map.FromList([(1, n)]) |> Map.?Get(k)\n",
    ?assertEqual("7", value(run(Body, "Go 7 1"))),
    ?assertEqual(":nothing", value(run(Body, "Go 7 2"))).

a_pipe_feeds_the_plain_form_test() ->
    ?assertEqual("7", value(run("public int Go(int n, int k)\n"
                                "Go(n, k) -> Map.FromList([(1, n)]) |> Map.Get(k)\n",
                                "Go 7 1"))).

%%% The marker is the standard environment's alone

orders() ->
    {"Orders.bs", "module Shop.Orders\n"
                  "public list<int> All(int n)\n"
                  "All(n) -> [n]\n"}.

%% F81.7 — a user's module cannot declare a second form, so calling one is
%% refused, and not as a missing function or a missing import.
a_second_form_on_a_users_module_is_refused_test() ->
    Out = compile_set([{"P.bs", "module P\nusing Shop\n"
                                "public list<int> Go(int n)\n"
                                "Go(n) -> Orders.?All(n)\n"},
                       orders()]),
    bad_rc(Out),
    has(Out, "Orders.?All"),
    has(Out, "second form"),
    has(Out, "Orders.All("),
    lacks(Out, "never imported"),
    lacks(Out, "syntax error").

the_full_path_takes_no_second_form_either_test() ->
    Out = compile_set([{"P.bs", "module P\nusing Shop\n"
                                "public list<int> Go(int n)\n"
                                "Go(n) -> Shop.Orders.?All(n)\n"},
                       orders()]),
    bad_rc(Out),
    has(Out, "Shop.Orders.?All"),
    has(Out, "second form").

%% The control: the same call without the marker compiles and runs.
a_plain_call_on_a_users_module_is_untouched_test() ->
    ?assertEqual("[7]",
                 value(run_set([{"P.bs", "module P\nusing Shop\n"
                                         "public list<int> Go(int n)\n"
                                         "Go(n) -> Orders.All(n)\n"},
                                orders()], "Go 7"))).

%% F81.13 — a namespace import that short-qualifies a user's module to a
%% reserved name is refused for the marked call as for the plain one (ticket
%% 67), and the path it hands over is the user's function, written without a
%% marker a user's module cannot carry.
a_marked_call_under_a_shadowed_qualifier_is_refused_as_the_plain_one_test() ->
    Shadow = {"Map.bs", "module Shop.Map\n"
                        "public int Get(map<int, int> m, int k)\n"
                        "Get(m, k) -> k\n"},
    Caller = fun(Call) ->
                 {"P.bs", "module P\nusing Shop\n"
                          "public term Go(map<int, int> m, int k)\n"
                          "Go(m, k) -> " ++ Call ++ "\n"}
             end,
    Marked = compile_set([Caller("Map.?Get(m, k)"), Shadow]),
    bad_rc(Marked),
    has(Marked, "`Map` means two things here"),
    has(Marked, "Shop.Map.Get(...)"),
    lacks(Marked, "Shop.Map.?Get"),
    has(Marked, "to reach `Map.?Get`"),
    Plain = compile_set([Caller("Map.Get(m, k)"), Shadow]),
    bad_rc(Plain),
    has(Plain, "`Map` means two things here").

%% F81.9 — a protocol's name qualifies its operations (F64), and it carries no
%% pair either.
a_second_form_on_a_protocol_is_refused_test() ->
    Out = compile_set(
            [{"Report.bs",
              "module Shop.Report\n"
              "using Shop.Tree\n"
              "public int Total(Node t)\n"
              "Total(t) -> Enumerable.?Reduce(t, 0, (a, v) => a + v)\n"},
             {"Tree.bs",
              "module Shop.Tree\n"
              "record Node { Value: int, Kids: list<Node> }\n"
              "implements Enumerable<int> for Node {\n"
              "    Reduce(Node n, acc, f) -> List.Fold(n.Kids, f(acc, n.Value),"
              " (a, k) => Reduce(k, a, f))\n"
              "}\n"}]),
    bad_rc(Out),
    has(Out, "Enumerable.?Reduce"),
    has(Out, "second form").

%% F81.8 — a standard operation with one form says so by its own name. It is
%% not "no operation `?Sum`", which would send the author looking for a name
%% that cannot exist, and it is not the import advice.
a_marker_on_an_operation_with_one_form_names_it_test() ->
    Out = compile("public int Go(list<int> xs)\n"
                  "Go(xs) -> List.?Sum(xs)\n"),
    bad_rc(Out),
    has(Out, "`List.Sum` has no second form"),
    lacks(Out, "no operation"),
    lacks(Out, "never imported").

%% Where the qualifier has pairs, the refusal lists them, so the author sees
%% what the marker can be put on.
a_marker_on_one_form_lists_the_qualifiers_pairs_test() ->
    Out = compile("public bool Go(map<string, int> m)\n"
                  "Go(m) -> Map.?Has(m, \"a\")\n"),
    bad_rc(Out),
    has(Out, "`Map.Has` has no second form"),
    has(Out, "The second forms under `Map`: `Map.?Get`."),
    lacks(Out, "No operation under").

%% An operation the qualifier lacks under either form is named without the
%% marker: there is no `Frobnicate` to have a second form of.
a_marker_on_an_unknown_operation_names_the_operation_test() ->
    Out = compile("public int Go(map<int, int> m)\n"
                  "Go(m) -> Map.?Frobnicate(m)\n"),
    bad_rc(Out),
    has(Out, "Map.Frobnicate/1"),
    has(Out, "no operation of that name"),
    lacks(Out, "second form").

%% F81.20 — the refusal says how many arguments the one form takes, so the
%% call it advises is one that compiles.
a_marker_on_one_form_says_what_the_form_takes_test() ->
    Out = compile("public int Go(list<int> xs)\n"
                  "Go(xs) -> List.?Sum(xs)\n"),
    bad_rc(Out),
    has(Out, "Write `List.Sum(...)`, which takes 1 argument.").

%% F81.21 — `Map.Update` with three arguments is a pair ticket 118 Q4 decided
%% and nothing builds yet. The refusal says that: it does not say the
%% operation has no second form, and it does not advise a call that would
%% want a fourth argument without saying so.
a_marker_on_a_pair_not_built_says_so_test() ->
    Out = compile("public map<string, int> Go(map<string, int> m)\n"
                  "Go(m) -> Map.?Update(m, \"a\", n => n + 1)\n"),
    bad_rc(Out),
    has(Out, "`Map.?Update` is not built yet"),
    has(Out, "`Map.Update(...)` takes 4 arguments"),
    lacks(Out, "has no second form"),
    lacks(Out, "no arrow to take its type from"),
    ?assertEqual(1, errors(Out)).

%% F81.24 — which lambdas an unanswered call keeps quiet about: those an
%% argument would have handed its type to, and not one in another call.
an_unanswered_call_blames_only_another_calls_lambda_test() ->
    [begin
         Out = compile("public list<int> Go(list<int> xs, bool b)\n"
                       "Go(xs, b) -> List.Frobnicate(xs, " ++ Arg ++ ")\n"),
         bad_rc(Out),
         has(Out, "no operation of that name"),
         ?assertEqual(1, errors(Out))
     end || Arg <- ["b switch { true => x => x + 1, false => x => x }",
                    "[x => x + 1]",
                    "[x => x, ..[y => y]]",
                    "(x => x + 1, 2)",
                    "{ F = x => x + 1 }"]],
    Other = compile("public int Go(list<int> xs)\n"
                    "Go(xs) -> List.?Sum(Wrap(xs, x => x + 1))\n"
                    "list<int> Wrap(list<int> xs, int n)\n"
                    "Wrap(xs, n) -> xs\n"),
    bad_rc(Other),
    has(Other, "`List.Sum` has no second form"),
    has(Other, "no arrow to take its type from").

%% F81.23 — the pair is named by its operation, whatever arity the marked
%% call was written at.
a_pair_not_built_is_told_so_at_any_arity_test() ->
    [begin
         Out = compile("public map<string, int> Go(map<string, int> m)\n"
                       "Go(m) -> Map.?Update(m, \"a\"" ++ More ++ ")\n"),
         bad_rc(Out),
         has(Out, "`Map.?Update` is not built yet"),
         lacks(Out, "has no second form")
     end || More <- ["", ", 1, n => n + 1"]].

%% F81.22 — a call the qualifier does not answer is the one complaint: a
%% lambda among its arguments is not blamed for having nothing to be typed by.
an_unanswered_call_does_not_blame_its_lambda_test() ->
    Out = compile("public list<int> Go(list<int> xs)\n"
                  "Go(xs) -> List.Frobnicate(xs, x => x + 1)\n"),
    bad_rc(Out),
    has(Out, "no operation of that name"),
    lacks(Out, "no arrow to take its type from"),
    ?assertEqual(1, errors(Out)).

%% The pair's arity is fixed, as every row's is.
the_second_form_has_the_plain_forms_arity_test() ->
    Out = compile("public option<int> Go(map<int, int> m)\n"
                  "Go(m) -> Map.?Get(m)\n"),
    bad_rc(Out),
    has(Out, "`Map.?Get` takes 2 arguments").

%% F81.10 — the marked call is a call in a guard too, spelled as written.
the_second_form_in_a_guard_is_refused_as_a_call_test() ->
    Out = compile("public int Go(map<int, int> m, int k)\n"
                  "Go(m, k) when Map.?Get(m, k) == 1 -> 1\n"
                  "Go(_, _) -> 0\n"),
    bad_rc(Out),
    has(Out, "Map.?Get").

%% F81.11 — both forms are OTP's own `maps:get`, written at the site: the
%% plain one `maps:get/2`, the marked one `maps:get/3` with `:nothing` as its
%% default. erlc compiles both to instructions, so the import chunk names
%% neither and the emitted forms are what is read; the chunk still shows that
%% no `Map` module is called.
both_forms_lower_to_maps_get_test() ->
    {Root, Out} = compile_set_(
                    [caller("public (int, option<int>) Go(map<int, int> m, int k)\n"
                            "Go(m, k) -> (Map.Get(m, k), Map.?Get(m, k))\n")]),
    ok_rc(Out),
    Gets = [As || {maps, get, As} <- remote_calls(Root, "P")],
    ?assertMatch([[{var, _, 'K'}, {var, _, 'M'}],
                  [{var, _, 'K'}, {var, _, 'M'}, {atom, _, nothing}]],
                 lists:sort(Gets)),
    ?assertEqual([], [M || {M, _, _} <- imports(Root, "P"),
                           hd(atom_to_list(M)) =< $Z]).

%% F81.12 — the lexer's lone `?` still reaches the refusal it was lexed for
%% (ticket 26 §4). The marker's productions sit after a dot, never after a name.
an_optional_field_is_still_refused_as_before_test() ->
    Out = compile("type Card = { Title: string, Notes?: string }\n"
                  "public int Go(Card c)\n"
                  "Go(c) -> 1\n"),
    bad_rc(Out),
    has(Out, "no optional fields").

%% F81.14 — `option<V>` at `V = term` is ticket 64's question, open. The row is
%% typed as a user's own polymorphic function is, so it answers as that does
%% today and will move with it.
the_second_form_over_term_answers_as_a_users_option_does_test() ->
    User = compile("public term Go(list<term> xs)\n"
                   "Go(xs) -> F(xs)\n\n"
                   "private option<T> F<T>(list<T> xs)\n"
                   "F([]) -> :nothing\n"
                   "F([x, .._]) -> x\n"),
    Row = compile("public term Go(map<string, term> m, string k)\n"
                  "Go(m, k) -> Map.?Get(m, k)\n"),
    ?assertEqual(string:find(User, "rc:0") =/= nomatch,
                 string:find(Row, "rc:0") =/= nomatch).

%%% A conversion's pair

%% A parse's failure has a reason worth carrying, so a conversion's second
%% form is a `result` whose failure is the text (ticket 97 Q2), where a
%% lookup's is an `option`.
safe() -> "public result<int, string> Go(string s)\n"
          "Go(s) -> Int.?FromString(s)\n".

%% F81.16 — `Int.?FromString` answers the number, or `(:error, text)` with
%% the text it could not read.
int_second_form_answers_the_number_or_the_text_test() ->
    ?assertEqual("42", value(run(safe(), "Go '\"42\"'"))),
    ?assertEqual("-7", value(run(safe(), "Go '\"-7\"'"))),
    ?assertEqual("(:error, \"1x\")", value(run(safe(), "Go '\"1x\"'"))),
    ?assertEqual("(:error, \"\")", value(run(safe(), "Go '\"\"'"))).

%% The plain form beside it still crashes, naming the text (ticket 123).
int_plain_form_still_crashes_test() ->
    Out = run("public int Go(string s)\nGo(s) -> Int.FromString(s)\n", "Go '\"1x\"'"),
    bad_rc(Out),
    has(Out, "crashed: badarg \"1x\"").

%% F81.17 — its type is `result<int, string>`, which is the number or
%% `(:error, text)`: two arms close a switch over it, and it is no
%% `option<int>`.
int_second_form_is_a_result_test() ->
    ?assertEqual("0",
                 value(run("public int Go(string s)\n"
                           "Go(s) -> Int.?FromString(s) switch {\n"
                           "    (:error, text) => 0,\n"
                           "    n              => n\n"
                           "}\n", "Go '\"1x\"'"))),
    Out = compile("public option<int> Go(string s)\n"
                  "Go(s) -> Int.?FromString(s)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

%% The text that failed is what the error carries, so it can be reported.
int_second_form_hands_back_the_text_test() ->
    ?assertEqual("\"1x\"",
                 value(run("public string Go(string s)\n"
                           "Go(s) -> Int.?FromString(s) switch {\n"
                           "    (:error, text) => text,\n"
                           "    n              => \"ok\"\n"
                           "}\n", "Go '\"1x\"'"))).

%% F81.18 — the row is OTP's `binary_to_integer/1`, in a function written
%% into the calling module, as the plain form is.
int_second_form_calls_otp_test() ->
    {Root, Out} = compile_set_([caller(safe())]),
    ok_rc(Out),
    Is = imports(Root, "P"),
    ?assert(lists:member({erlang, binary_to_integer, 1}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is, hd(atom_to_list(M)) =< $Z]).

%% F81.19 — what is no `string` is refused in the plain form's words, and the
%% marker is named as written.
int_second_form_refuses_what_is_no_string_test() ->
    Out = compile("public result<int, string> Go(int n)\n"
                  "Go(n) -> Int.?FromString(n)\n"),
    bad_rc(Out),
    has(Out, "Int.?FromString").

%%% The example

%% F81.15 — `examples/Tally` counts with the pair and reads the three largest.
the_tally_example_runs_test() ->
    Examples = filename:join(bs_test_support:project_root(), "examples"),
    Run = fun(Call) ->
                  bs_test_support:run_cli("--src-root " ++ Examples ++ " "
                                          ++ filename:join(Examples, "Tally")
                                          ++ " " ++ Call)
          end,
    ?assertEqual("3", value(Run("Seen '[4,7,4,9,4]' 4"))),
    ?assertEqual("0", value(Run("Seen '[4,7,4,9,4]' 5"))),
    %% 9 four times, 4 three times, 7 twice, 1 once.
    ?assertEqual("24", value(Run("Top3 '[4,7,4,9,4,7,9,9,9,1]'"))),
    Crash = Run("Count '[4,7,4]' 5"),
    bad_rc(Crash),
    has(Crash, "crashed: badkey 5").
