%%% Scenarios: compiler/features/F76-string-rows.md
%%% Each row is read at the boundary: what the call returns, what types the
%%% site keeps, and which OTP function the compiled module calls. A row over a
%%% byte splitter would pass every ASCII test here, so the accented-letter
%%% tests and the import chunk are what hold the target.
-module(string_rows_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

%% Source is bytes on disk and `bsc`'s output is bytes read back.
utf8(S) -> binary_to_list(unicode:characters_to_binary(S)).

in_dir(Files) ->
    Root = bs_test_support:fixture_root(),
    Paths = [bs_test_support:place(Root, N, utf8(S)) || {N, S} <- Files],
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

%% An `e` carrying a combining acute accent: two codepoints, and three bytes
%% of which the first is an ASCII `e`.
accented() -> "x" ++ [$e, 16#301] ++ "y".

split_on_comma() ->
    "public list<string> Go(string s)\n"
    "Go(s) -> String.Split(s, \",\")\n".

dash_to_plus() ->
    "public string Go(string s)\n"
    "Go(s) -> String.Replace(s, \"-\", \"+\")\n".

%%% String.Split

%% F76.1 — every separator cuts, so two together leave an empty piece.
split_cuts_at_every_separator_test() ->
    ?assertEqual("[\"a\", \"b\", \"\", \"c\"]",
                 value(run(split_on_comma(), "Go '\"a,b,,c\"'"))).

split_of_text_without_the_separator_is_the_text_test() ->
    ?assertEqual("[\"abc\"]", value(run(split_on_comma(), "Go '\"abc\"'"))),
    ?assertEqual("[\"\"]", value(run(split_on_comma(), "Go '\"\"'"))).

split_takes_a_separator_of_any_length_test() ->
    ?assertEqual("[\"a\", \"b\"]",
                 value(run("public list<string> Go(string s)\n"
                           "Go(s) -> String.Split(s, \", \")\n", "Go '\"a, b\"'"))).

%% F76.2 — non-ASCII text comes back whole, and a non-ASCII separator cuts.
%% The pieces are compared inside the program: what `bsc` prints for `é`
%% depends on the terminal's locale, and this test must not.
split_keeps_non_ascii_pieces_whole_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(int n)\n"
                           "Go(n) -> String.Split(\"café;naïve\", \";\") == "
                           "[\"café\", \"naïve\"]\n", "Go 1"))),
    ?assertEqual(":false",
                 value(run("public bool Go(int n)\n"
                           "Go(n) -> String.Split(\"café;naïve\", \";\") == "
                           "[\"caf\", \"naïve\"]\n", "Go 1"))).

split_cuts_at_a_non_ascii_separator_test() ->
    ?assertEqual("[\"1\", \"2\", \"3\"]",
                 value(run("public list<string> Go(int n)\n"
                           "Go(n) -> String.Split(\"1é2é3\", \"é\")\n", "Go 1"))).

%% F76.3 — looking for `e` does not find an `e` that carries a combining
%% accent, as `string:split/3` does not. A byte splitter answers 2.
split_at_a_letter_does_not_cut_its_accented_form_test() ->
    ?assertEqual("1",
                 value(run("public int Go(int n)\n"
                           "Go(n) -> List.Length(String.Split(\"" ++ accented()
                           ++ "\", \"e\"))\n", "Go 1"))).

%% F76.4 — the pieces are strings, and both arguments are.
split_is_a_list_of_strings_test() ->
    ok_rc(compile(split_on_comma())),
    Out = compile("public list<int> Go(string s)\n"
                  "Go(s) -> String.Split(s, \",\")\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    %% The empty list is a `list<int>` too, so what is left over is a list
    %% holding at least one string.
    has(Out, "[string, ..]").

split_refuses_a_binary_test() ->
    Text = compile("public list<string> Go(binary b)\n"
                   "Go(b) -> String.Split(b, \",\")\n"),
    bad_rc(Text),
    has(Text, "hands String.Split an argument it does not accept"),
    has(Text, "argument 1"),
    Sep = compile("public list<string> Go(string s, binary sep)\n"
                  "Go(s, sep) -> String.Split(s, sep)\n"),
    bad_rc(Sep),
    has(Sep, "hands String.Split an argument it does not accept"),
    has(Sep, "argument 2").

%% F76.5 — the text comes first, so a pipe feeds it.
split_takes_its_text_from_a_pipe_test() ->
    ?assertEqual("[\"a\", \"b\"]",
                 value(run("public list<string> Go(string s)\n"
                           "Go(s) -> s |> String.Split(\",\")\n", "Go '\"a,b\"'"))).

%%% String.Replace

%% F76.6 — every occurrence is replaced (ticket 122), not the first alone, and
%% the answer is one string rather than the pieces `string:replace/4` hands
%% back. Lowered with `leading` the first answer is "a+b-c".
replace_changes_every_occurrence_test() ->
    ?assertEqual("\"a+b+c\"", value(run(dash_to_plus(), "Go '\"a-b-c\"'"))),
    ?assertEqual("\"a++b\"", value(run(dash_to_plus(), "Go '\"a--b\"'"))).

replace_of_text_without_the_pattern_is_the_text_test() ->
    ?assertEqual("\"abc\"", value(run(dash_to_plus(), "Go '\"abc\"'"))),
    ?assertEqual("\"\"", value(run(dash_to_plus(), "Go '\"\"'"))).

replace_with_the_empty_string_deletes_test() ->
    ?assertEqual("\"abc\"",
                 value(run("public string Go(string s)\n"
                           "Go(s) -> String.Replace(s, \"-\", \"\")\n",
                           "Go '\"a-b-c\"'"))).

%% F76.7 — non-ASCII text, pattern and replacement. Compared inside the
%% program, as F76.2 is: what `bsc` prints for `é` depends on the locale.
replace_changes_a_non_ascii_pattern_test() ->
    ?assertEqual(":true",
                 value(run("public bool Go(int n)\n"
                           "Go(n) -> String.Replace(\"naïve café\", \"é\", \"è\") == "
                           "\"naïve cafè\"\n", "Go 1"))),
    ?assertEqual(":false",
                 value(run("public bool Go(int n)\n"
                           "Go(n) -> String.Replace(\"naïve café\", \"é\", \"è\") == "
                           "\"naïve café\"\n", "Go 1"))).

%% F76.8 — as F76.3: looking for `e` does not find an `e` that carries a
%% combining accent, so the text comes back as it was. A byte replacer
%% answers `x`, `o`, U+0301, `y`.
replace_of_a_letter_leaves_its_accented_form_test() ->
    Body = "public bool Go(int n)\n"
           "Go(n) -> String.Replace(\"" ++ accented() ++ "\", \"e\", \"o\") == \""
           ++ accented() ++ "\"\n",
    ?assertEqual(":true", value(run(Body, "Go 1"))).

%% F76.9 — the answer is a string, so another row takes it.
replace_is_a_string_test() ->
    ok_rc(compile(dash_to_plus())),
    Out = compile("public int Go(string s)\n"
                  "Go(s) -> String.Replace(s, \"-\", \"+\")\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    ?assertEqual("[\"a\", \"b\", \"c\"]",
                 value(run("public list<string> Go(string s)\n"
                           "Go(s) -> String.Split(String.Replace(s, \";\", \",\"), \",\")\n",
                           "Go '\"a;b,c\"'"))).

%% All three are `string`. A `string` is accepted where a `binary` is
%% declared, so a row signed with `binary` anywhere passes every test that
%% hands it text: only a `binary` in that position tells the two apart.
replace_refuses_a_binary_test() ->
    [begin
         Out = compile("public string Go(string s, binary b)\n"
                       "Go(s, b) -> String.Replace(" ++ Args ++ ")\n"),
         bad_rc(Out),
         has(Out, "hands String.Replace an argument it does not accept"),
         has(Out, "argument " ++ N ++ " is not covered"),
         ?assertEqual({N, 1}, {N, errors(Out)})
     end || {N, Args} <- [{"1", "b, \"-\", \"+\""},
                          {"2", "s, b, \"+\""},
                          {"3", "s, \"-\", b"}]].

replace_takes_its_text_from_a_pipe_test() ->
    ?assertEqual("\"a+b\"",
                 value(run("public string Go(string s)\n"
                           "Go(s) -> s |> String.Replace(\"-\", \"+\")\n",
                           "Go '\"a-b\"'"))).

%%% The artefact

%% F76.10 — both rows are calls into OTP's `string`, and no `String` ships.
the_rows_call_otps_string_module_test() ->
    {Root, Out} = compile_set_([caller(
        "public list<string> Go(string s)\n"
        "Go(s) -> String.Split(String.Replace(s, \";\", \",\"), \",\")\n")]),
    ok_rc(Out),
    Is = imports(Root, "P"),
    ?assert(lists:member({string, split, 3}, Is)),
    ?assert(lists:member({string, replace, 4}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is, hd(atom_to_list(M)) < $a]),
    ?assertNot(filelib:is_regular(Root ++ "/out/String.beam")).

%%% The name

shop_text_string() ->
    {"String.bs",
     "module Shop.Text.String\n"
     "public int Split(string s, string sep)\n"
     "Split(s, sep) -> 7\n"}.

%% F76.11 — `String` is taken as a whole module name, and only as that.
a_module_called_string_is_refused_test() ->
    Out = compile_set([{"String.bs", "module String\n"
                                     "public int Go(int n)\n"
                                     "Go(n) -> n\n"}]),
    bad_rc(Out),
    has(Out, "`String` is a reserved qualifier").

a_path_ending_in_string_is_still_a_module_test() ->
    ?assertEqual("7", value(run_set([shop_text_string()], "Split '\"a\"' '\",\"'"))).

%% F76.12 — a namespace import that short-qualifies a module to `String`
%% makes the call mean two things, and the refusal hands over the full path.
a_namespace_import_shadowing_string_is_refused_at_the_call_test() ->
    Out = compile_set([{"R.bs",
                        "module Shop.Reports\n"
                        "using Shop.Text\n"
                        "public int Go(string s)\n"
                        "Go(s) -> String.Split(s, \",\")\n"},
                       shop_text_string()]),
    bad_rc(Out),
    has(Out, "`String` means two things here"),
    has(Out, "Shop.Text.String.Split(").

the_full_path_reaches_the_users_module_test() ->
    ?assertEqual("7",
                 value(run_set([{"R.bs",
                                 "module Shop.Reports\n"
                                 "using Shop.Text.String\n"
                                 "public int Go(string s)\n"
                                 "Go(s) -> Shop.Text.String.Split(s, \",\")\n"},
                                shop_text_string()],
                               "Go '\"a\"'"))).

%% F76.13 — an operation `String` lacks is refused by name, and never as a
%% missing import: `using String` is advice that cannot work.
an_operation_string_lacks_is_refused_by_name_test() ->
    Out = compile("public string Go(string s)\n"
                  "Go(s) -> String.Frobnicate(s)\n"),
    bad_rc(Out),
    has(Out, "`String` has no operation of that name"),
    hasnt(Out, "never imported"),
    hasnt(Out, "using String").

the_wrong_arity_of_a_string_row_is_refused_test() ->
    Out = compile("public list<string> Go(string s)\n"
                  "Go(s) -> String.Split(s)\n"),
    bad_rc(Out),
    has(Out, "`String.Split` takes 2 arguments").
