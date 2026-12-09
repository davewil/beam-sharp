-module(bs_process).

-export([run_merged/1, run_merged_with_pid/1]).

%% Run a shell command; return its exit status with stdout and stderr merged.
%% The shell `exec`s the command, so the status is the program's own rather
%% than a marker mixed into its output.
run_merged(Command) ->
    {Status, Output, _OsPid} = run_merged_with_pid(Command),
    {Status, Output}.

%% Also reports the pid the program sees in `os:getpid()`: shell, `env` and
%% `escript` all exec, so no intermediate pid survives. Read the pid before the
%% port closes, because `port_info/2` on a closed port is `undefined`.
run_merged_with_pid(Command) ->
    Port = open_port({spawn_executable, "/bin/sh"},
                     [binary, exit_status, stderr_to_stdout, use_stdio,
                      {args, ["-c", "exec " ++ Command]}]),
    %% A very fast child may exit before `port_info/2` runs, returning
    %% `undefined`; handle both rather than crashing on `badmatch`.
    OsPid = case erlang:port_info(Port, os_pid) of
                {os_pid, P} -> P;
                undefined   -> undefined
            end,
    {Status, Output} = collect(Port, []),
    {Status, Output, OsPid}.

collect(Port, Chunks) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, [Data | Chunks]);
        {Port, {exit_status, Status}} ->
            Output = iolist_to_binary(lists:reverse(Chunks)),
            {Status, binary_to_list(Output)}
    end.
