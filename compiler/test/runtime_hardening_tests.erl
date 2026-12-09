-module(runtime_hardening_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [with_src/3]).

%%% ---------------------------------------------------------------------------
%%% bs_run: quote-aware splitting, string escaping, delimiter checks, errors
%%% ---------------------------------------------------------------------------

split_top_level_preserves_commas_and_brackets_in_strings_and_atoms_test() ->
    ?assertEqual(["\"a, b\"", "\"(\"", ":'x, y'", "(1, 2)"],
                 bs_run:split_top_level("\"a, b\", \"(\", :'x, y', (1, 2)")),
    ?assertEqual(["\"a\\\"b,c\"", "1"],
                 bs_run:split_top_level("\"a\\\"b,c\", 1")).

read_arg_handles_commas_and_brackets_inside_compound_strings_test() ->
    ?assertEqual({ok, {<<"a, b">>, <<"(">>}},
                 bs_run:read_arg("(\"a, b\", \"(\")")),
    ?assertEqual({ok, [<<"a, b">>, <<"[1, 2]">>]},
                 bs_run:read_arg("[\"a, b\", \"[1, 2]\"]")).

parse_compound_rejects_mismatched_outer_delimiters_test() ->
    ?assertMatch({error, _}, bs_run:read_arg("(1), (2)")),
    ?assertMatch({error, _}, bs_run:read_arg("[1], [2]")).

parse_bare_rejects_unterminated_quoted_atom_and_bare_colon_test() ->
    ?assertMatch({error, _}, bs_run:read_arg(":'foo")),
    ?assertMatch({error, _}, bs_run:read_arg(":'")),
    ?assertMatch({error, _}, bs_run:read_arg(":")).

%% The empty atom prints as `:''`, so it reads back as one, at the CLI and in
%% the REPL.
the_empty_atom_reads_back_as_it_prints_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            with_src("repl_h.bs", repl_src(),
                     fun(Path, Out) ->
                             {Rc, Got} = bs_test_support:run_cli_result(
                                           "-o " ++ Out ++ " " ++ Path ++ " Echo \":''\""),
                             ?assertEqual(0, Rc),
                             ?assertNotEqual(nomatch, string:find(Got, ":''")),
                             ?assertEqual(nomatch, string:find(Got, "cannot read"))
                     end),
            Repl = run_repl(["Echo(:'')"]),
            ?assertNotEqual(nomatch, string:find(Repl, ":''")),
            ?assertEqual(nomatch, string:find(Repl, "cannot read"))
    end.

run_reports_first_unreadable_argument_test() ->
    Src = "module RuntimeHardeningPair\n"
          "public int Add(int a, int b)\n"
          "Add(a, b) -> a + b\n",
    with_src("runtime_hardening_pair.bs", Src,
             fun(Path, Out) ->
                     {ok, _} = bsc:file_to_dir(Path, Out),
                     {error, {unreadable_argument, Msg}} =
                         bs_run:run(Out, 'RuntimeHardeningPair',
                                    ["Add", "{bad_first}", "{bad_second}"]),
                     Flat = lists:flatten(Msg),
                     ?assertNotEqual(nomatch, string:find(Flat, "bad_first")),
                     ?assertEqual(nomatch, string:find(Flat, "bad_second"))
             end).

%%% ---------------------------------------------------------------------------
%%% bs_repl: values with `=`, empty sub-patterns, duplicate binders, parse_call,
%%%          and `:reload` with `--src-root` + modified dependencies
%%% ---------------------------------------------------------------------------

repl_src() ->
    "module ReplH\n"
    "public term Echo(term t)\n"
    "Echo(t) -> t\n".

run_repl(Lines) ->
    with_src("repl_h.bs", repl_src(),
             fun(Path, Out) ->
                     In = Out ++ "/repl.in",
                     ok = file:write_file(
                            In, string:join(Lines ++ [":quit"], "\n") ++ "\n"),
                     {_, Output} = bs_test_support:run_cli_with_stdin_file_result(
                                     "--repl -o " ++ Out ++ " " ++ Path, In),
                     Output
             end).

repl_evaluates_record_and_string_literals_containing_equals_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Out = run_repl(["{Id = 1, Total = 500}", "\"a=b\""]),
            ?assertNotEqual(nomatch, string:find(Out, "{Id = 1, Total = 500}")),
            ?assertNotEqual(nomatch, string:find(Out, "\"a=b\"")),
            ?assertEqual(nomatch, string:find(Out, "does not match")),
            ?assertEqual(nomatch, string:find(Out, "cannot read"))
    end.

repl_rejects_empty_sub_pattern_without_crashing_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Out = run_repl(["var (a, ) = (1, 2)", "Echo(:after_the_refusal)"]),
            ?assertNotEqual(nomatch, string:find(Out, ":after_the_refusal")),
            ?assertEqual(nomatch, string:find(Out, "badarg"))
    end.

repl_rejects_duplicate_binder_in_pattern_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Out = run_repl(["var (x, x) = (1, 2)", ":env"]),
            ?assertNotEqual(nomatch, string:find(Out, "more than once")),
            %% The advice is the one a file gives; `== x` reads only names
            %% bound before the pattern, so it cannot match a sibling here.
            ?assertNotEqual(nomatch, string:find(Out, "rename the second one")),
            ?assertEqual(nomatch, string:find(Out, "== x")),
            ?assertNotEqual(nomatch, string:find(Out, "(no bindings)"))
    end.

repl_does_not_misparse_record_with_tuple_or_compound_expr_as_call_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Out = run_repl(["Order { Id = (1, 2) }", "Echo(1) + Echo(2)"]),
            ?assertNotEqual(nomatch, string:find(Out, "constructs a record")),
            ?assertNotEqual(nomatch, string:find(Out, "as a single call"))
    end.

repl_reload_preserves_src_root_and_reloads_dependency_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Root = bs_test_support:fixture_root(),
            DepDir = filename:join(Root, "RhDep"),
            SubDir = filename:join([Root, "RhApp", "Sub"]),
            Out = filename:join(Root, "out"),
            ok = filelib:ensure_dir(filename:join(DepDir, "x")),
            ok = filelib:ensure_dir(filename:join(SubDir, "x")),
            ok = filelib:ensure_dir(filename:join(Out, "x")),
            DepFile = filename:join(DepDir, "dep.bs"),
            SubFile = filename:join(SubDir, "sub.bs"),
            ok = file:write_file(DepFile,
                                 "module RhDep\n"
                                 "public int Num()\n"
                                 "Num() -> 10\n"),
            ok = file:write_file(SubFile,
                                 "module RhApp.Sub\n"
                                 "using RhDep\n"
                                 "public int Val()\n"
                                 "Val() -> RhDep.Num()\n"),
            {ok, Beams} = bsc:reload_to_dir(SubFile, Out, Root),
            ?assertEqual(2, length(Beams)),
            %% Drive bs_repl:start/4 directly in-process with a scripted group
            %% leader so we can edit RhDep between Val() and :reload cleanly.
            true = code:add_patha(Out),
            {module, 'RhApp.Sub'} = code:ensure_loaded('RhApp.Sub'),
            Self = self(),
            GL = spawn_link(fun() ->
                                    scripted_gl(
                                      ["Val()\n",
                                       {edit, DepFile,
                                        "module RhDep\n"
                                        "public int Num()\n"
                                        "Num() -> 20\n"},
                                       ":reload\n",
                                       "Val()\n",
                                       ":quit\n"],
                                      [], Self)
                            end),
            PrevGL = group_leader(),
            group_leader(GL, self()),
            try
                ok = bs_repl:start(SubFile, Out, 'RhApp.Sub', Root)
            after
                group_leader(PrevGL, self())
            end,
            GL ! {flush, self()},
            Captured = receive {flushed, GL, Text} -> Text end,
            ?assertNotEqual(nomatch, string:find(Captured, "10\n")),
            ?assertNotEqual(nomatch, string:find(Captured, "reloaded ")),
            ?assertNotEqual(nomatch, string:find(Captured, "20\n"))
    end.

scripted_gl(Steps, Out, Parent) ->
    receive
        {io_request, From, ReplyAs, {get_line, _Enc, _Prompt}} ->
            {Reply, Rest} = next_line(Steps),
            From ! {io_reply, ReplyAs, Reply},
            scripted_gl(Rest, Out, Parent);
        {io_request, From, ReplyAs, {put_chars, _Enc, M, F, A}} ->
            Chars = apply(M, F, A),
            From ! {io_reply, ReplyAs, ok},
            scripted_gl(Steps, [Chars | Out], Parent);
        {io_request, From, ReplyAs, {put_chars, _Enc, Chars}} ->
            From ! {io_reply, ReplyAs, ok},
            scripted_gl(Steps, [Chars | Out], Parent);
        {io_request, From, ReplyAs, getopts} ->
            From ! {io_reply, ReplyAs, [{encoding, unicode}]},
            scripted_gl(Steps, Out, Parent);
        {io_request, From, ReplyAs, _} ->
            From ! {io_reply, ReplyAs, ok},
            scripted_gl(Steps, Out, Parent);
        {flush, Who} ->
            Who ! {flushed, self(),
                   unicode:characters_to_list(lists:reverse(Out))}
    end.

next_line([{edit, Path, Content} | Rest]) ->
    ok = file:write_file(Path, Content),
    next_line(Rest);
next_line([Line | Rest]) ->
    {Line, Rest};
next_line([]) ->
    {eof, []}.

%%% ---------------------------------------------------------------------------
%%% bs_process: fast-exiting child does not crash on port_info
%%% ---------------------------------------------------------------------------

process_run_merged_handles_fast_exit_test() ->
    lists:foreach(
      fun(_) ->
              {Status, Out, OsPid} = bs_process:run_merged_with_pid("true"),
              ?assertEqual(0, Status),
              ?assertEqual("", Out),
              ?assert(is_integer(OsPid) orelse OsPid =:= undefined)
      end, lists:seq(1, 25)).

%%% ---------------------------------------------------------------------------
%%% bs_capture: standard_error restoration and legacy/request IO protocol
%%% ---------------------------------------------------------------------------

capture_restores_standard_error_on_invalid_timeout_test() ->
    Real = whereis(standard_error),
    ?assert(is_pid(Real)),
    try
        ?assertError(timeout_value, bs_capture:run(fun() -> ok end, bad_timeout)),
        ?assertEqual(Real, whereis(standard_error)),
        %% The worker is stopped and its result and 'DOWN' taken back.
        ?assertEqual([], element(2, process_info(self(), messages)))
    after
        case whereis(standard_error) of
            Real -> ok;
            undefined -> register(standard_error, Real);
            Other ->
                unlink(Other),
                unregister(standard_error),
                register(standard_error, Real),
                exit(Other, kill)
        end
    end.

%% A failure in stopping the capture, after the worker's 'DOWN' was taken,
%% raises rather than waiting for a second 'DOWN' that never comes. Here the
%% Fun registers the real standard_error under another name, so putting it
%% back fails.
capture_raises_when_stopping_fails_test() ->
    Real = whereis(standard_error),
    Self = self(),
    P = spawn(fun() ->
                      Self ! {done, catch bs_capture:run(
                                          fun() -> register(bs_capture_probe, Real) end,
                                          5000)}
              end),
    Got = receive {done, R} -> R after 3000 -> exit(P, kill), hung end,
    catch unregister(bs_capture_probe),
    case whereis(standard_error) of
        Real -> ok;
        undefined -> register(standard_error, Real);
        Other ->
            unlink(Other),
            unregister(standard_error),
            register(standard_error, Real),
            exit(Other, kill)
    end,
    ?assertMatch({'EXIT', _}, Got).

capture_supports_legacy_put_chars_and_stops_on_request_error_test() ->
    {{ok, {R1, R2, R3}}, {Stdout, _Stderr, _Merged}} =
        bs_capture:run(
          fun() ->
                  GL = group_leader(),
                  A = io_req(GL, {put_chars, "hi"}),
                  B = io_req(GL, {put_chars, lists, flatten, ["!"]}),
                  C = io_req(GL, {requests, [{put_chars, unicode, "a"},
                                             bogus_request,
                                             {put_chars, unicode, "b"}]}),
                  {A, B, C}
          end, 5000),
    ?assertEqual(ok, R1),
    ?assertEqual(ok, R2),
    ?assertEqual({error, request}, R3),
    ?assertEqual(<<"hi!a">>, Stdout).

io_req(Dev, Req) ->
    Ref = make_ref(),
    Dev ! {io_request, self(), Ref, Req},
    receive {io_reply, Ref, Reply} -> Reply end.

%%% ---------------------------------------------------------------------------
%%% bsc: norm/1 path normalisation and Unicode output beyond Latin-1
%%% ---------------------------------------------------------------------------

expected_module_handles_parent_dotdot_paths_test() ->
    ?assertEqual('Shop.Orders',
                 bsc:expected_module("/tmp/root/sub/../Shop/Orders", "/tmp/root")),
    ?assertEqual('Shop.Orders',
                 bsc:expected_module("/tmp/root/Shop/Orders", "/tmp/root/sub/..")).

cli_prints_unicode_beyond_latin1_test() ->
    case bs_test_support:built() of
        false -> ok;
        true ->
            Src = "module Euro\n"
                  "public string Sym()\n"
                  "Sym() -> \"\xe2\x82\xac\"\n",
            with_src("euro.bs", Src,
                     fun(Path, Out) ->
                             {Rc, Output} = bs_test_support:run_cli_result(
                                              "-o " ++ Out ++ " " ++ Path ++ " Sym"),
                             ?assertEqual(0, Rc),
                             ?assertEqual(nomatch, string:find(Output, "badarg")),
                             %% The euro sign's UTF-8 bytes, printed as written.
                             ?assertNotEqual(nomatch,
                                             string:find(Output, [16#E2, 16#82, 16#AC]))
                     end)
    end.
