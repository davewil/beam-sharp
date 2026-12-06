%%% Scenarios: compiler/features/F79-file-read.md
%%% The row is read at the boundary: what the call returns for a file on
%%% disk, what `bsc` prints when the file cannot be read, what types the site
%%% keeps, and which OTP function the compiled module calls. The crash is the
%%% decided half (ticket 127 Q2), so its tests assert the whole line and the
%%% exit status.
-module(file_rows_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

in_dir(Files) ->
    Root = filename:absname(bs_test_support:fixture_root()),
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

%% Runs `Fn` of the module `Body` makes on a path under the fixture root.
%% `Made` is what is on disk there: `{file, Bytes}`, `dir` or `nothing`.
run_on(Body, Fn, Made) ->
    {Root, Main} = in_dir([caller(Body)]),
    Path = Root ++ "/data/in.txt",
    ok = filelib:ensure_dir(Path),
    make(Path, Made),
    {Path, bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " "
                                   ++ Fn ++ " '\"" ++ Path ++ "\"'")}.

make(Path, {file, Bytes}) -> ok = file:write_file(Path, Bytes);
make(Path, dir)           -> ok = file:make_dir(Path);
make(_Path, nothing)      -> ok.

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

slurp() ->
    "public binary Read(string path)\n"
    "Read(path) -> File.Read(path)\n".

%%% The read

%% F79.1 — a file that can be read is its bytes.
read_is_the_files_bytes_test() ->
    {_, Out} = run_on(slurp(), "Read", {file, "hello"}),
    ?assertEqual("\"hello\"", value(Out)),
    ok_rc(Out).

read_of_an_empty_file_is_no_bytes_test() ->
    {_, Out} = run_on(slurp(), "Read", {file, ""}),
    ?assertEqual("\"\"", value(Out)),
    ok_rc(Out).

%% F79.2 — a file that cannot be read crashes with the pair of OTP's reason
%% and the path (ticket 127 Q2), which `bsc` prints as its tag and its detail.
%% `{ok, Bytes}` matched alone prints `crashed: badmatch (:error, :enoent)`,
%% and the reason raised alone prints `crashed: error:enoent`.
read_of_a_path_that_is_not_there_crashes_naming_it_test() ->
    {Path, Out} = run_on(slurp(), "Read", nothing),
    ?assertEqual("crashed: enoent \"" ++ Path ++ "\"", value(Out)),
    bad_rc(Out).

read_of_a_directory_crashes_with_otps_reason_for_it_test() ->
    {Path, Out} = run_on(slurp(), "Read", dir),
    ?assertEqual("crashed: eisdir \"" ++ Path ++ "\"", value(Out)),
    bad_rc(Out).

%% F79.2 — a path beyond ASCII is named too. The locale is set here and the
%% argument is written as octal bytes for the shell's `printf`, as F77.2 does.
read_names_a_path_beyond_ascii_test() ->
    {Root, Main} = in_dir([caller(slurp())]),
    {Rc, Out} = bs_test_support:run_command_result(
                  "env LC_ALL=" ++ bs_test_support:utf8_locale() ++ " "
                  ++ bs_test_support:escript()
                  ++ " --src-root " ++ Root ++ " " ++ Main
                  ++ " Read \"$(printf '\"/no/such/caf\\303\\251.txt\"')\""),
    ?assertEqual(<<"crashed: enoent \"/no/such/café.txt\""/utf8>>,
                 iolist_to_binary(value(Out))),
    ?assertEqual(1, Rc).

%% F79.3 — the answer is a `binary`, and the path is a `string`.
read_is_a_binary_test() ->
    ok_rc(compile(slurp())),
    Out = compile("public string Read(string path)\n"
                  "Read(path) -> File.Read(path)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare").

read_refuses_a_path_that_is_not_a_string_test() ->
    Bin = compile("public binary Read(binary path)\n"
                  "Read(path) -> File.Read(path)\n"),
    bad_rc(Bin),
    has(Bin, "hands File.Read an argument it does not accept"),
    has(Bin, "argument 1"),
    Int = compile("public binary Read(int n)\n"
                  "Read(n) -> File.Read(n)\n"),
    bad_rc(Int),
    has(Int, "hands File.Read an argument it does not accept").

%% F79.4 — the path comes first, so a pipe feeds it.
read_takes_its_path_from_a_pipe_test() ->
    {_, Out} = run_on("public binary Read(string path)\n"
                      "Read(path) -> path |> File.Read()\n",
                      "Read", {file, "hello"}),
    ?assertEqual("\"hello\"", value(Out)).

%% F79.5 — the row beside `ValidateAs<string>` and `String.Split`: a file's
%% bytes are checked to be text once, and then split into lines.
lines() ->
    "public list<string> Lines(string path)\n"
    "Lines(path) -> Split(ValidateAs<string>(File.Read(path)))\n"
    "private list<string> Split(result<string, ValidationError> r)\n"
    "Split((:error, _)) -> raise :not_text\n"
    "Split(text)        -> String.Split(text, \"\\n\")\n".

a_files_lines_are_read_test() ->
    {_, Out} = run_on(lines(), "Lines", {file, "10\n20\n30"}),
    ?assertEqual("[\"10\", \"20\", \"30\"]", value(Out)).

a_missing_file_crashes_before_anything_is_split_test() ->
    {Path, Out} = run_on(lines(), "Lines", nothing),
    ?assertEqual("crashed: enoent \"" ++ Path ++ "\"", value(Out)),
    bad_rc(Out).

%% F79.10 — a module may still declare the same OTP function for itself, as
%% the Advent of Code programs did until they moved onto the row. The two do
%% not meet.
the_row_stands_beside_a_foreign_declaration_of_its_otp_function_test() ->
    {_, Out} = run_on("using :file {\n"
                      "    (:ok, binary) read_file(string path)\n"
                      "}\n"
                      "public (binary, binary) Twice(string path)\n"
                      "Twice(path) -> Pair(File.Read(path), :file.read_file(path))\n"
                      "private (binary, binary) Pair(binary a, (:ok, binary) b)\n"
                      "Pair(a, (:ok, b)) -> (a, b)\n",
                      "Twice", {file, "hi"}),
    ?assertEqual("(\"hi\", \"hi\")", value(Out)).

%%% The artefact

%% F79.6 — the row is a function written into the module that calls it, over
%% OTP's `file:read_file/1`, and no `File` ships (ticket 127 Q1).
the_row_calls_otps_read_file_test() ->
    {Root, Out} = compile_set_([caller(slurp())]),
    ok_rc(Out),
    Is = imports(Root, "P"),
    ?assert(lists:member({file, read_file, 1}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is, hd(atom_to_list(M)) < $a]),
    ?assertNot(filelib:is_regular(Root ++ "/out/File.beam")).

%%% The name

shop_disk_file() ->
    {"File.bs",
     "module Shop.Disk.File\n"
     "public int Read(string s)\n"
     "Read(s) -> 7\n"}.

%% F79.7 — `File` is taken as a whole module name, and only as that.
a_module_called_file_is_refused_test() ->
    Out = compile_set([{"File.bs", "module File\n"
                                   "public int Go(int n)\n"
                                   "Go(n) -> n\n"}]),
    bad_rc(Out),
    has(Out, "`File` is a reserved qualifier").

a_path_ending_in_file_is_still_a_module_test() ->
    ?assertEqual("7", value(run_set([shop_disk_file()], "Read '\"x\"'"))).

%% F79.8 — a namespace import that short-qualifies a module to `File` makes
%% the call mean two things, and the refusal hands over the full path.
a_namespace_import_shadowing_file_is_refused_at_the_call_test() ->
    Out = compile_set([{"R.bs",
                        "module Shop.Reports\n"
                        "using Shop.Disk\n"
                        "public int Go(string s)\n"
                        "Go(s) -> File.Read(s)\n"},
                       shop_disk_file()]),
    bad_rc(Out),
    has(Out, "`File` means two things here"),
    has(Out, "Shop.Disk.File.Read(").

the_full_path_reaches_the_users_module_test() ->
    ?assertEqual("7",
                 value(run_set([{"R.bs",
                                 "module Shop.Reports\n"
                                 "using Shop.Disk.File\n"
                                 "public int Go(string s)\n"
                                 "Go(s) -> Shop.Disk.File.Read(s)\n"},
                                shop_disk_file()],
                               "Go '\"x\"'"))).

%% F79.9 — an operation `File` lacks is refused by name, and never as a
%% missing import: `using File` is advice that cannot work. `File.Write` is
%% one such: nobody has asked whether it is a row (ticket 120).
an_operation_file_lacks_is_refused_by_name_test() ->
    Out = compile("public :ok Go(string path, binary bytes)\n"
                  "Go(path, bytes) -> File.Write(path, bytes)\n"),
    bad_rc(Out),
    has(Out, "`File` has no operation of that name"),
    hasnt(Out, "never imported"),
    hasnt(Out, "using File").

the_wrong_arity_of_a_file_row_is_refused_test() ->
    Out = compile("public binary Go(string path)\n"
                  "Go(path) -> File.Read(path, 16)\n"),
    bad_rc(Out),
    has(Out, "`File.Read` takes 1 argument").
