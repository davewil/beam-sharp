-module(bs_lower).

%%% ---------------------------------------------------------------------------
%%% Lowering of the pipe and the valve, run after the parse.
%%%
%%% `a |> F(b)` is a rewrite: `pipe_into/3` builds `F(a, b)` and the parser
%%% emits that node, so no later pass knows the operator exists.
%%%
%%% `a |?> F()` branches, lowering to a `switch`: the `(:error, e)` arm returns
%%% the error unchanged, the value arm applies the pipe rewrite. The value
%%% arm's type is the subject with the error member subtracted, so each stage
%%% of a chain checks against the narrowed type by the ordinary switch
%%% machinery.
%%%
%%% The valve is a pass, not a parser action: each stage needs two names unique
%%% across the whole file, and Erlang scoping is flat within a clause, so a
%%% reused name would silently match the enclosing stage's value. A yecc action
%%% cannot carry a counter, so the numbering happens here.
%%%
%%% Synthesised names start with `bs@`, which the variable grammar cannot
%%% spell, so they never collide with an author's binding.
%%% Rationale: compiler/features/F14-pipe-and-valve.md.
%%% ---------------------------------------------------------------------------

-export([pipe_into/3, valves/1, marked/1, form/1, assert_texts/3]).

%%% ---------------------------------------------------------------------------
%%% The second form's marker
%%% ---------------------------------------------------------------------------

%% `Map.?Get(m, k)` calls the form of `Map.Get` that answers where the plain
%% call would crash. The `?` is syntax, not part of the name (ticket 108), but
%% the node stays an `e_qcall` and the marker rides in its name as `'?Get'`.
%% A new node kind would fall through the catch-all of every walker that
%% enumerates expressions. No identifier can spell a `?` (ticket 50), so the
%% marked atom collides with nothing an author writes, and
%% `{Qualifier, '?Get', Arity}` is the second form's own key on the standard
%% table.
%% Rationale: compiler/features/F81-the-second-form.md.
marked(Name) -> list_to_atom([$? | atom_to_list(Name)]).

%% `{second, Plain}` for a marked name, `plain` for any other.
form(Fun) ->
    case atom_to_list(Fun) of
        [$? | Plain] -> {second, list_to_atom(Plain)};
        _            -> plain
    end.

%%% ---------------------------------------------------------------------------
%%% The pipe
%%% ---------------------------------------------------------------------------

%% The piped value becomes the first argument. The node keeps the operator's
%% line, so an error inside `x |> F(a)` reports where the pipe was written.
pipe_into(L, Value, {e_call, _, Name, Args}) ->
    {e_call, L, Name, [Value | Args]};
pipe_into(L, Value, {e_qcall, _, Mod, Fun, Args}) ->
    {e_qcall, L, Mod, Fun, [Value | Args]};
pipe_into(L, Value, {e_foreign_call, _, Mod, Fun, Args}) ->
    {e_foreign_call, L, Mod, Fun, [Value | Args]};
%% A codegen obligation such as `ValidateAs<list<Order>>()` is a call, so the
%% pipe reaches it: the piped value joins the value arguments and the type
%% bracket takes nothing.
pipe_into(L, Value, {e_inst, _, Name, TypeArgs, Args}) ->
    {e_inst, L, Name, TypeArgs, [Value | Args]};
%% A call through a bound name is a call, so the pipe rewrites it too:
%% `n |> rule()` is `rule(n)`. The bare name stays a syntax error, as it is
%% for a function's name: the pipe rewrites a call.
pipe_into(L, Value, {e_apply, _, Var, Args}) ->
    {e_apply, L, Var, [Value | Args]}.

%%% ---------------------------------------------------------------------------
%%% The valve
%%% ---------------------------------------------------------------------------

%% Rewrites every `{e_valve, L, Subject, Call}` the parser produced into
%% `{e_valve, L, Switch}`: the lowered `switch`, kept inside a marker node.
%%
%% The marker lets `bs_check` suppress the two diagnostics the generated arms
%% would otherwise raise, `vacuous_arm` on the error arm when the subject
%% cannot fail and the catch-all rule against the value arm. `bs_emit`
%% unwraps the marker and emits the `case`.
valves(T) ->
    {T1, _} = lower(T, 0),
    T1.

lower({e_valve, L, Subject, Call}, N) ->
    %% Inner valves are numbered first, so the counter stays monotonic and no
    %% two stages share a name.
    {Subject1, N1} = lower(Subject, N),
    {Call1, N2}    = lower(Call, N1),
    Err = name("bs@e", N2),
    Val = name("bs@v", N2),
    %% `(:error, e) => (:error, e)`: the error is returned unchanged.
    ErrArm = {arm, L, {p_tuple, L, [{p_atom, L, error}, {p_var, L, Err}]}, none,
              {e_tuple, L, [{e_atom, L, error}, {e_var, L, Err}]}},
    %% `v => F(v)`: the pipe rewrite over the narrowed value. `v`'s type is the
    %% subject minus the error member, so a stage declared over the narrow type
    %% (`CheckStock(Valid v)`) checks without the author restating the union.
    %% `:nothing => :nothing`: absence is returned unchanged, as the error is;
    %% the arm's job is to be the value, so it is rebuilt rather than aliased.
    %% Rationale: compiler/features/F30-valve-short-circuit-set.md.
    %%
    %% It is emitted unconditionally, over every subject. `bs_lower` runs before
    %% the checker and has no types to ask, so the arm cannot be omitted where
    %% the subject carries no `:nothing`. What keeps that from widening every
    %% existing valve is in `bs_check:arms/10`: a generated arm no value reaches
    %% contributes no type.
    NothArm = {arm, L, {p_atom, L, nothing}, none, {e_atom, L, nothing}},
    ValArm = {arm, L, {p_var, L, Val}, none,
              pipe_into(L, {e_var, L, Val}, Call1)},
    {{e_valve, L, {e_switch, L, Subject1, [ErrArm, NothArm, ValArm]}}, N2 + 1};
%% A valve can sit anywhere an expression can, so the walk is generic over
%% tuples and lists rather than a copy of the grammar to keep in step.
lower(T, N) when is_tuple(T) ->
    {L, N1} = lower(tuple_to_list(T), N),
    {list_to_tuple(L), N1};
lower([H | T], N) ->
    {H1, N1} = lower(H, N),
    {T1, N2} = lower(T, N1),
    {[H1 | T1], N2};
lower(X, N) ->
    {X, N}.

name(Prefix, N) -> list_to_atom(Prefix ++ integer_to_list(N)).

%%% ---------------------------------------------------------------------------
%%% F86: an assertion's source text, for EUnit's report.
%%%
%%% EUnit names a failed assertion by the text of its expression, and a parse
%%% keeps only where each node starts, so the text is cut from the source here,
%%% where the source and its tokens are both in hand. An assertion's step runs
%%% from after the word `assert` to the first later token on a later line that
%%% is no further right than `assert` itself: the next step, or the next
%%% declaration. `==` and `raises` split it. Lines a span crosses are joined
%%% with one space.
%%% ---------------------------------------------------------------------------

assert_texts(Decls, Tokens, Src) ->
    Lines = list_to_tuple(string:split(Src, "\n", all)),
    Toks = [{element(1, T), element(2, T)} || T <- Tokens],
    fill(Decls, Lines, Toks).

fill({e_assert, L, Form, none}, Lines, Toks) ->
    {e_assert, L, fill(Form, Lines, Toks), assert_text(L, Form, Lines, Toks)};
fill(T, Lines, Toks) when is_tuple(T) ->
    list_to_tuple(fill(tuple_to_list(T), Lines, Toks));
fill(Xs, Lines, Toks) when is_list(Xs) ->
    [fill(X, Lines, Toks) || X <- Xs];
fill(X, _Lines, _Toks) ->
    X.

assert_text({Line, Col} = L, Form, Lines, Toks) ->
    Start = {Line, Col + length("assert")},
    End = step_end(L, Lines, Toks),
    case Form of
        {eq, _, _, Op}     -> {unopened(span(Start, Op, Lines), opens(Start, Op, Toks)), ""};
        {bool, _}          -> {span(Start, End, Lines), ""};
        {raises, _, _, {RLine, RCol} = R} ->
            {span(Start, R, Lines), span({RLine, RCol + length("raises")}, End, Lines)}
    end;
assert_text(_L, _Form, _Lines, _Toks) ->
    {"", ""}.

step_end({Line, Col}, Lines, Toks) ->
    case [{TL, TC} || {_, {TL, TC}} <- Toks, TL > Line, TC =< Col] of
        []    -> {tuple_size(Lines) + 1, 1};
        Later -> lists:min(Later)
    end.

span({L1, C1}, {L2, C2}, Lines) when L1 =:= L2 ->
    tidy(uncomment(slice(line_at(L1, Lines), C1, C2)));
span({L1, C1}, {L2, C2}, Lines) ->
    First = slice(line_at(L1, Lines), C1, infinity),
    Middle = [line_at(N, Lines) || N <- lists:seq(L1 + 1, L2 - 1)],
    Last = slice(line_at(L2, Lines), 1, C2),
    tidy(lists:join(" ", [uncomment(P) || P <- [First | Middle] ++ [Last]])).

%% The tree keeps no parentheses, so `assert (a == b)` is the equality form and
%% its left side is cut as `(a`: each `(` the left side leaves unclosed is
%% dropped from its front. They are counted as tokens, since a template is one
%% token and a paren in its text or its holes is not one.
unopened([$( | T], N) when N > 0 -> unopened(string:trim(T, leading), N - 1);
unopened(Text, _N)               -> Text.

opens(Start, Op, Toks) ->
    lists:sum([paren(Cat) || {Cat, Loc} <- Toks, Loc >= Start, Loc < Op]).

paren('(') -> 1;
paren(')') -> -1;
paren(_)   -> 0.

%% A span runs to the next token, and the lexer skips a `//` comment, so the
%% lines a step crosses can carry comments the step's text must not: each piece
%% loses what follows a `//` outside a string or a quoted atom.
uncomment(Piece) -> uncomment(Piece, none, []).

uncomment([], _In, Acc) -> lists:reverse(Acc);
uncomment([$\\, C | T], In, Acc) when In =/= none -> uncomment(T, In, [C, $\\ | Acc]);
uncomment([Q | T], none, Acc) when Q =:= $"; Q =:= $' -> uncomment(T, Q, [Q | Acc]);
uncomment([Q | T], Q, Acc) -> uncomment(T, none, [Q | Acc]);
uncomment([$/, $/ | _], none, Acc) -> lists:reverse(Acc);
uncomment([C | T], In, Acc) -> uncomment(T, In, [C | Acc]).

line_at(N, Lines) when N >= 1, N =< tuple_size(Lines) -> element(N, Lines);
line_at(_, _Lines) -> "".

%% `From` and `To` are token columns, which are not positions in the line:
%% leex advances a column by each character's UTF-8 width and a tab to its
%% next stop, and a file's source arrives as bytes, so an `é` ahead of a token
%% puts its column two past its position.
slice(Line, From, infinity) -> lists:nthtail(position(Line, From) - 1, Line);
slice(Line, From, To) ->
    P = position(Line, From),
    lists:sublist(lists:nthtail(P - 1, Line), max(position(Line, To) - P, 0)).

position(Line, Col) -> position(Line, Col, 1, 1).

position(_Line, Col, C, I) when C >= Col -> I;
position([], _Col, _C, I)                -> I;
position([X | T], Col, C, I)             -> position(T, Col, leex_col(X, C), I + 1).

%% leex's own rule, `adjust_col/3` in parsetools' leexinc.hrl, at its tab size of 8.
leex_col($\t, C)                -> C + 8 - C rem 8 + 1;
leex_col(X, C) when X =< 16#7F  -> C + 1;
leex_col(X, C) when X =< 16#7FF -> C + 2;
leex_col(X, C) when X =< 16#FFFF -> C + 3;
leex_col(_X, C)                 -> C + 4.

%% The source arrives as bytes from a file and as characters from the REPL;
%% EUnit prints characters.
tidy(Text) ->
    Flat = string:trim(lists:flatten(Text)),
    Chars = case lists:all(fun(Ch) -> Ch < 256 end, Flat) of
                true ->
                    case unicode:characters_to_list(list_to_binary(Flat)) of
                        Decoded when is_list(Decoded) -> Decoded;
                        _ -> Flat
                    end;
                false -> Flat
            end,
    re:replace(Chars, "\\s+", " ", [global, {return, list}, unicode]).
