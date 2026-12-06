%%% Scenarios: compiler/features/F77-int-from-string.md
%%% The row is read at the boundary: what the call returns, what `bsc` prints
%%% when the text is no integer, what types the site keeps, and which OTP
%%% function the compiled module calls. The crash is the decided half (ticket
%%% 123), so its tests assert the whole line and the exit status.
-module(int_rows_tests).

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

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

imports(Root, Beam) ->
    {ok, {_, [{imports, Is}]}} =
        beam_lib:chunks(Root ++ "/out/" ++ Beam ++ ".beam", [imports]),
    Is.

quantity() ->
    "public int Quantity(string field)\n"
    "Quantity(f) -> Int.FromString(f)\n".

%%% The conversion

%% F77.1 — text that is an integer is that integer.
from_string_reads_an_integer_test() ->
    ?assertEqual("42", value(run(quantity(), "Quantity '\"42\"'"))),
    ?assertEqual("-7", value(run(quantity(), "Quantity '\"-7\"'"))),
    ?assertEqual("0", value(run(quantity(), "Quantity '\"0\"'"))).

%% F77.2 — text that is no integer crashes with the tagged pair
%% `(:badarg, text)` (ticket 123), which `bsc` prints as its tag and its
%% detail. Raising the text alone prints `crashed: error:<<"1x">>`, and
%% letting OTP's own `badarg` through prints `crashed: error:badarg`.
from_string_of_text_that_is_no_integer_crashes_naming_it_test() ->
    Out = run(quantity(), "Quantity '\"1x\"'"),
    ?assertEqual("crashed: badarg \"1x\"", value(Out)),
    bad_rc(Out).

from_string_names_whichever_text_it_was_given_test() ->
    ?assertEqual("crashed: badarg \"\"", value(run(quantity(), "Quantity '\"\"'"))),
    ?assertEqual("crashed: badarg \"1.5\"", value(run(quantity(), "Quantity '\"1.5\"'"))),
    ?assertEqual("crashed: badarg \"twelve\"",
                 value(run(quantity(), "Quantity '\"twelve\"'"))).

%% F77.2 — text beyond ASCII is named too, in whichever spelling the
%% terminal's encoding has: itself under UTF-8, Erlang's escape otherwise.
%% The UTF-8 calls pass the argument as octal bytes for the shell's `printf`
%% under an installed UTF-8 locale. Under `LC_ALL=C`, Linux decodes CLI
%% arguments as Latin-1 while macOS keeps UTF-8, so the `C` check puts the
%% euro sign in the `.bs` source (always UTF-8) to pin `bsc`'s own output
%% encoding identically on both platforms.
from_string_names_text_beyond_ascii_test() ->
    Utf8Locale = bs_test_support:utf8_locale(),
    Euro = "\\342\\202\\2545",
    Utf8 = quantity_in(Utf8Locale, Euro),
    ?assertEqual(<<"crashed: badarg \"€5\""/utf8>>, first_line(Utf8)),
    bad_rc(Utf8),
    Plain = literal_in("C", <<"€5"/utf8>>),
    ?assertEqual(<<"crashed: badarg \"\\x{20AC}5\"">>, first_line(Plain)),
    bad_rc(Plain),
    %% ARABIC-INDIC DIGIT THREE: a digit `binary_to_integer/1` does not read.
    ?assertEqual(<<"crashed: badarg \"٣\""/utf8>>,
                 first_line(quantity_in(Utf8Locale, "\\331\\243"))).

%% The output's first line as the bytes the CLI wrote.
first_line(Out) -> iolist_to_binary(value(Out)).

literal_in(Locale, TextBin) ->
    Body = "public int Quantity(int n)\n"
           "Quantity(_) -> Int.FromString(\"" ++ binary_to_list(TextBin) ++ "\")\n",
    {Root, Main} = in_dir([caller(Body)]),
    {Rc, Out} = bs_test_support:run_command_result(
                  "env LC_ALL=" ++ Locale ++ " " ++ bs_test_support:escript()
                  ++ " --src-root " ++ Root ++ " " ++ Main ++ " Quantity 0"),
    Out ++ "rc:" ++ integer_to_list(Rc) ++ "\n".

quantity_in(Locale, Octal) ->
    {Root, Main} = in_dir([caller(quantity())]),
    {Rc, Out} = bs_test_support:run_command_result(
                  "env LC_ALL=" ++ Locale ++ " " ++ bs_test_support:escript()
                  ++ " --src-root " ++ Root ++ " " ++ Main
                  ++ " Quantity \"$(printf '\"" ++ Octal ++ "\"')\""),
    Out ++ "rc:" ++ integer_to_list(Rc) ++ "\n".

%% F77.3 — the answer is an `int`, and the text is a `string`.
from_string_is_an_int_test() ->
    ok_rc(compile(quantity())),
    ?assertEqual("43",
                 value(run("public int Next(string field)\n"
                           "Next(f) -> Int.FromString(f) + 1\n", "Next '\"42\"'"))),
    Out = compile("public string Quantity(string field)\n"
                  "Quantity(f) -> Int.FromString(f)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

from_string_refuses_what_is_not_a_string_test() ->
    Bin = compile("public int Quantity(binary field)\n"
                  "Quantity(f) -> Int.FromString(f)\n"),
    bad_rc(Bin),
    has(Bin, "hands Int.FromString an argument it does not accept"),
    has(Bin, "argument 1"),
    Int = compile("public int Quantity(int n)\n"
                  "Quantity(n) -> Int.FromString(n)\n"),
    bad_rc(Int),
    has(Int, "hands Int.FromString an argument it does not accept").

%% F77.4 — the text comes first, so a pipe feeds it.
from_string_takes_its_text_from_a_pipe_test() ->
    ?assertEqual("42",
                 value(run("public int Quantity(string field)\n"
                           "Quantity(f) -> f |> Int.FromString()\n",
                           "Quantity '\"42\"'"))).

%% F77.5 — the row beside `String.Split`: a line of numbers is its total,
%% and one bad field crashes naming that field.
totals() ->
    "public int Total(string line)\n"
    "Total(line) -> List.Sum([Int.FromString(f) for f in String.Split(line, \",\")])\n".

a_line_of_numbers_is_summed_test() ->
    ?assertEqual("60", value(run(totals(), "Total '\"10,20,30\"'"))).

a_bad_field_in_a_line_crashes_naming_the_field_test() ->
    Out = run(totals(), "Total '\"10,2o,30\"'"),
    ?assertEqual("crashed: badarg \"2o\"", value(Out)),
    bad_rc(Out).

%% F77.10 — the Advent of Code programs read their numbers through a foreign
%% declaration of the same OTP function. A module moving over to the row has
%% both for a while, and the two do not meet.
the_row_stands_beside_a_foreign_declaration_of_its_otp_function_test() ->
    ?assertEqual("84",
                 value(run("using :erlang {\n"
                           "    int binary_to_integer(binary b)\n"
                           "}\n"
                           "public int Twice(string field)\n"
                           "Twice(f) -> Int.FromString(f) + :erlang.binary_to_integer(f)\n",
                           "Twice '\"42\"'"))).

%%% The artefact

%% F77.6 — the row is a function written into the module that calls it, over
%% OTP's `binary_to_integer/1`, and no `Int` ships.
the_row_calls_otps_binary_to_integer_test() ->
    {Root, Out} = compile_set_([caller(quantity())]),
    ok_rc(Out),
    Is = imports(Root, "P"),
    ?assert(lists:member({erlang, binary_to_integer, 1}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is, hd(atom_to_list(M)) < $a]),
    ?assertNot(filelib:is_regular(Root ++ "/out/Int.beam")).

%%% The name

shop_numbers_int() ->
    {"Int.bs",
     "module Shop.Numbers.Int\n"
     "public int FromString(string s)\n"
     "FromString(s) -> 7\n"}.

%% F77.7 — `Int` is taken as a whole module name, and only as that.
a_module_called_int_is_refused_test() ->
    Out = compile_set([{"Int.bs", "module Int\n"
                                  "public int Go(int n)\n"
                                  "Go(n) -> n\n"}]),
    bad_rc(Out),
    has(Out, "`Int` is a reserved qualifier").

a_path_ending_in_int_is_still_a_module_test() ->
    ?assertEqual("7", value(run_set([shop_numbers_int()], "FromString '\"1\"'"))).

%% F77.8 — a namespace import that short-qualifies a module to `Int` makes
%% the call mean two things, and the refusal hands over the full path.
a_namespace_import_shadowing_int_is_refused_at_the_call_test() ->
    Out = compile_set([{"R.bs",
                        "module Shop.Reports\n"
                        "using Shop.Numbers\n"
                        "public int Go(string s)\n"
                        "Go(s) -> Int.FromString(s)\n"},
                       shop_numbers_int()]),
    bad_rc(Out),
    has(Out, "`Int` means two things here"),
    has(Out, "Shop.Numbers.Int.FromString(").

the_full_path_reaches_the_users_module_test() ->
    ?assertEqual("7",
                 value(run_set([{"R.bs",
                                 "module Shop.Reports\n"
                                 "using Shop.Numbers.Int\n"
                                 "public int Go(string s)\n"
                                 "Go(s) -> Shop.Numbers.Int.FromString(s)\n"},
                                shop_numbers_int()],
                               "Go '\"1\"'"))).

%% F77.9 — an operation `Int` lacks is refused by name, and never as a
%% missing import: `using Int` is advice that cannot work.
an_operation_int_lacks_is_refused_by_name_test() ->
    Out = compile("public int Go(string s)\n"
                  "Go(s) -> Int.Frobnicate(s)\n"),
    bad_rc(Out),
    has(Out, "`Int` has no operation of that name"),
    hasnt(Out, "never imported"),
    hasnt(Out, "using Int").

the_wrong_arity_of_an_int_row_is_refused_test() ->
    Out = compile("public int Go(string s)\n"
                  "Go(s) -> Int.FromString(s, 16)\n"),
    bad_rc(Out),
    has(Out, "`Int.FromString` takes 1 argument").
