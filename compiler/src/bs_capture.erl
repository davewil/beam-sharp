%%% bs_capture — stdout and stderr, caught in-process, in write order. A batch
%%% entry gets stdout, stderr, and the two interleaved as `2>&1` would have
%%% delivered them.
%%%
%%% Erlang IO is a protocol: `io:format/2` sends an `io_request` to the
%%% caller's group leader, `io:format(standard_error, …)` to the process
%%% registered under that name. The capture is three processes: two faces,
%%% one as group leader and one registered as `standard_error`, each tagging
%%% requests and forwarding to one server that keeps the buffers. One server
%%% makes the merged order a guarantee: a write is not replied to until
%%% buffered, so the next write cannot overtake it.
%%%
%%% The captured bytes are what the real device would have written: each
%%% device's `encoding` option is read at capture start and applied to every
%%% write, so a `~s` over UTF-8 bytes double-encodes here as when `bsc` runs
%%% alone.
-module(bs_capture).

-export([start/0, stop/1, run/2]).

-record(capture, {server, stdout, stderr, real_stderr}).

%% Install a capture: the registered `standard_error` now writes here, and the
%% caller uses the returned handle's stdout face as a group leader.
start() ->
    Encodings = {device_encoding(standard_io), device_encoding(standard_error)},
    Server = spawn_link(fun() -> server(Encodings, [], [], []) end),
    Out = spawn_link(fun() -> face(stdout, Server) end),
    Err = spawn_link(fun() -> face(stderr, Server) end),
    Real = whereis(standard_error),
    unregister(standard_error),
    register(standard_error, Err),
    #capture{server = Server, stdout = Out, stderr = Err, real_stderr = Real}.

%% Restore the real `standard_error` and hand back the three streams as
%% binaries: `{Stdout, Stderr, Merged}`.
stop(#capture{server = Server} = Capture) ->
    restore_stderr(Capture),
    Server ! {collect, self()},
    Result = receive {collected, Server, R} -> R end,
    cleanup(Capture),
    Result.

restore_stderr(#capture{stderr = Err, real_stderr = Real}) ->
    case whereis(standard_error) of
        Err ->
            unregister(standard_error),
            case is_pid(Real) andalso is_process_alive(Real) of
                true  -> register(standard_error, Real);
                false -> ok
            end;
        _ -> ok
    end.

cleanup(#capture{server = Server, stdout = Out, stderr = Err}) ->
    unlink(Out), unlink(Err), unlink(Server),
    exit(Out, kill), exit(Err, kill), exit(Server, kill),
    ok.

%% Run `Fun` in a fresh process whose group leader is the capture's stdout
%% face; return `{Outcome, {Stdout, Stderr, Merged}}` where Outcome is
%% `{ok, Value}` or `{crashed, Class, Reason}`. The caller's own streams are
%% untouched.
run(Fun, Timeout) ->
    Capture = start(),
    Parent = self(),
    try
        {Worker, Ref} =
            spawn_monitor(fun() ->
                                  group_leader(Capture#capture.stdout, self()),
                                  Parent ! {result, self(), try {ok, Fun()}
                                                            catch C:R -> {crashed, C, R}
                                                            end}
                          end),
        Outcome = await(Worker, Ref, Timeout),
        {Outcome, stop(Capture)}
    catch
        CatchClass:CatchReason:Stack ->
            restore_stderr(Capture),
            cleanup(Capture),
            erlang:raise(CatchClass, CatchReason, Stack)
    end.

%% The worker's outcome. Every branch takes its 'DOWN' last, so an exception
%% here (a bad `Timeout`) comes before it: the worker is stopped and what it
%% sent taken back, since a message from it arrives before its 'DOWN'.
await(Worker, Ref, Timeout) ->
    try
        receive
            {result, Worker, R} ->
                receive {'DOWN', Ref, process, Worker, _} -> ok end,
                R;
            {'DOWN', Ref, process, Worker, Reason} ->
                {crashed, exit, Reason}
        after Timeout ->
                exit(Worker, kill),
                receive {'DOWN', Ref, process, Worker, _} -> ok end,
                {crashed, exit, timeout}
        end
    catch
        Class:Why:Stack ->
            exit(Worker, kill),
            receive {'DOWN', Ref, process, Worker, _} -> ok end,
            receive {result, Worker, _} -> ok after 0 -> ok end,
            erlang:raise(Class, Why, Stack)
    end.

%%% ---------------------------------------------------------------------------
%%% The faces and the server
%%% ---------------------------------------------------------------------------

face(Stream, Server) ->
    receive
        {io_request, From, ReplyAs, Request} ->
            Server ! {io_request, Stream, From, ReplyAs, Request},
            face(Stream, Server)
    end.

server({OutEnc, ErrEnc} = Encs, Out, Err, Merged) ->
    receive
        {io_request, Stream, From, ReplyAs, Request} ->
            DevEnc = case Stream of stdout -> OutEnc; stderr -> ErrEnc end,
            {Reply, Bin} = answer(Request, DevEnc, <<>>),
            From ! {io_reply, ReplyAs, Reply},
            case Stream of
                stdout -> server(Encs, [Bin | Out], Err, [Bin | Merged]);
                stderr -> server(Encs, Out, [Bin | Err], [Bin | Merged])
            end;
        {collect, Who} ->
            Who ! {collected, self(),
                   {iolist_to_binary(lists:reverse(Out)),
                    iolist_to_binary(lists:reverse(Err)),
                    iolist_to_binary(lists:reverse(Merged))}}
    end.

%% Writes are buffered, option requests are answered so a caller is not hung,
%% and anything that reads is answered `eof`: a batch entry has no stdin.
answer({put_chars, Chars}, DevEnc, Acc) ->
    put_chars(Chars, latin1, DevEnc, Acc);
answer({put_chars, Enc, Chars}, DevEnc, Acc) ->
    put_chars(Chars, Enc, DevEnc, Acc);
answer({put_chars, M, F, A}, DevEnc, Acc) ->
    answer({put_chars, latin1, M, F, A}, DevEnc, Acc);
answer({put_chars, Enc, M, F, A}, DevEnc, Acc) ->
    try apply(M, F, A) of
        Chars -> put_chars(Chars, Enc, DevEnc, Acc)
    catch
        _:_ -> {{error, F}, Acc}
    end;
answer({requests, Reqs}, DevEnc, Acc) ->
    answer_requests(Reqs, DevEnc, Acc);
answer({setopts, _}, _DevEnc, Acc)       -> {ok, Acc};
answer(getopts, DevEnc, Acc)              -> {[{encoding, DevEnc}], Acc};
answer({get_geometry, _}, _DevEnc, Acc)   -> {{error, enotsup}, Acc};
answer({get_chars, _, _, _}, _DevEnc, Acc)      -> {eof, Acc};
answer({get_line, _, _}, _DevEnc, Acc)          -> {eof, Acc};
answer({get_until, _, _, _, _, _}, _DevEnc, Acc) -> {eof, Acc};
answer(_Other, _DevEnc, Acc)              -> {{error, request}, Acc}.

answer_requests([], _DevEnc, Acc) -> {ok, Acc};
answer_requests([R | Rest], DevEnc, Acc) ->
    case answer(R, DevEnc, Acc) of
        {ok, Acc1} -> answer_requests(Rest, DevEnc, Acc1);
        Err        -> Err
    end.

put_chars(Chars, Enc, DevEnc, Acc) ->
    case unicode:characters_to_binary(Chars, Enc, DevEnc) of
        Bin when is_binary(Bin) -> {ok, <<Acc/binary, Bin/binary>>};
        _ -> {{error, {no_translation, Enc, DevEnc}}, Acc}
    end.

device_encoding(Device) ->
    case io:getopts(Device) of
        Opts when is_list(Opts) -> proplists:get_value(encoding, Opts, latin1);
        _                        -> latin1
    end.
