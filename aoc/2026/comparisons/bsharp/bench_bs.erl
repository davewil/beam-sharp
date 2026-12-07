%%% In-process BEAM benchmark harness for AoC 2026 B# solutions (Days 1-7).
%%% Each timed run executes in a fresh process so heap garbage from one run
%%% never spills into the next.
-module(bench_bs).
-export([main/1]).

main([InputDirArg, RunsArg]) ->
    InputDir = to_str(InputDirArg),
    Runs = list_to_integer(to_str(RunsArg)),
    Tasks = [
        {1, 1, 'Day01', 'PartOne'},
        {1, 2, 'Day01', 'PartTwo'},
        {2, 1, 'Day02', 'PartOne'},
        {2, 2, 'Day02', 'PartTwo'},
        {3, 1, 'Day03', 'PartOne'},
        {3, 2, 'Day03', 'PartTwo'},
        {4, 1, 'Day04', 'PartOne'},
        {4, 2, 'Day04', 'PartTwo'},
        {5, 1, 'Day05', 'PartOne'},
        {5, 2, 'Day05', 'PartTwo'},
        {6, 1, 'Day06', 'PartOne'},
        {6, 2, 'Day06', 'PartTwo'},
        {7, 1, 'Day07', 'PartOne'},
        {7, 2, 'Day07', 'PartTwo'}
    ],
    Entries = [bench_one(InputDir, Day, Part, Mod, Fun, Runs)
               || {Day, Part, Mod, Fun} <- Tasks],
    io:format("{\"lang\":\"B#\",\"results\":[~s]}~n", [string:join(Entries, ",")]),
    halt().

bench_one(InputDir, Day, Part, Mod, Fun, Runs) ->
    Path = list_to_binary(io_lib:format("~s/Day~2..0B/input.txt", [InputDir, Day])),
    %% Two warmup runs (first captures the answer, second warms BEAM JIT/cache).
    Answer = call_isolated(Mod, Fun, Path),
    _ = call_isolated(Mod, Fun, Path),
    Times = [time_isolated(Mod, Fun, Path) || _ <- lists:seq(1, Runs)],
    Sorted = lists:sort(Times),
    MinMs = hd(Sorted) / 1000.0,
    MedMs = lists:nth((Runs div 2) + 1, Sorted) / 1000.0,
    AnsStr = format_answer(Answer),
    lists:flatten(io_lib:format(
        "{\"day\":~p,\"part\":~p,\"answer\":\"~s\",\"min_ms\":~.4f,\"med_ms\":~.4f}",
        [Day, Part, AnsStr, MinMs, MedMs]
    )).

call_isolated(Mod, Fun, Path) ->
    Self = self(),
    Pid = spawn(fun() -> Self ! {ok, self(), Mod:Fun(Path)} end),
    receive {ok, Pid, Res} -> Res end.

time_isolated(Mod, Fun, Path) ->
    Self = self(),
    Pid = spawn(fun() ->
        T0 = erlang:monotonic_time(microsecond),
        _ = Mod:Fun(Path),
        T1 = erlang:monotonic_time(microsecond),
        Self ! {done, self(), T1 - T0}
    end),
    receive {done, Pid, Elapsed} -> Elapsed end.

to_str(A) when is_atom(A) -> atom_to_list(A);
to_str(S) when is_list(S) -> S.

format_answer(A) when is_integer(A) -> integer_to_list(A);
format_answer(A) when is_binary(A)  -> binary_to_list(A).
