%%% bs_emit — lowers a checked B# module to Erlang Abstract Format forms, and
%%% `to_abstr/1` serialises them to the `.abstr` text `erlc +from_abstr` reads.
%%%
%%% The output is plain terms; the frontend never depends on in-process
%%% compiler state. Abstract Format over Core Erlang: `.abstr -> Core` is
%%% free and the reverse is unrecoverable.
%%%
%%% Every function gets a `-spec`, widened to the nearest Erlang-expressible
%%% supertype where the set-theoretic type has no spelling; `spec_type/1` is
%%% that widening. The widening is visible to Dialyzer's `-Wspecdiffs` only,
%%% never `-Wunderspecs`: every emitted spec has a domain narrower than the
%%% success typing and a range that may be wider.
%%%
%%% Nothing is emitted for the failure arm: `erlc` inserts `match_fail` itself
%%% and it cannot be suppressed.

-module(bs_emit).

-export([forms/1, to_abstr/1]).

-define(A, 0).

%%% ---------------------------------------------------------------------------
%%% Naming.
%%%
%%% A module or function name is preserved exactly and quoted: `Readings`
%%% emits module `'Readings'` with function `'Classify'`, called from Erlang
%%% as `'Readings':'Classify'(X)`.
%%% ---------------------------------------------------------------------------

forms(Module = #{module := Mod, functions := Fns, env := Env}) ->
    %% A private function is emitted and `-spec`'d like a public one; it is
    %% left out of the export list, the BEAM's only mechanism for the
    %% distinction.
    Exports = [{F, arity(F)} || F <- Fns, is_public(F)],
    Behaviours = maps:get(behaviours, Module, []),
    %% Whether `HandleCall/3` lowers to `handle_call/3` depends on what the
    %% module declares, so the behaviours travel in the context. The
    %% validator table is built once per module and consulted at every call
    %% site, so two `ValidateAs<Order>` share one generated function.
    Validators = validator_table(Fns, Env),
    %% The foreign-wrapper counter is reset per module, so the emitted forms do
    %% not depend on what this OS process emitted before them.
    reset_foreign_wrappers(),
    Ctx = #{module => Mod, env => Env, behaviours => Behaviours,
            imports => maps:get(imports, Module, #{}),
            qmods => maps:get(qmods, Module, #{}),
            validators => Validators,
            remote_names => maps:get(remote_names, Module, #{}),
            %% Which foreign calls are owed a `try` is decided in `bs_check`
            %% and only looked up here.
            foreigns => maps:get(foreigns, Module, #{}),
            %% What the checker decided about a node, each keyed by the node's
            %% file and position: see `find_note/3`.
            %% A bare name's resolved arity, written as `fun Name/Arity` here.
            fnames => maps:get(fnames, Module, #{}),
            %% The `/` sites between two floats; the checker has the operand
            %% types this module never sees. Lowered here to the BEAM's `/`.
            fdivs => maps:get(fdivs, Module, #{}),
            %% F60: projections onto a view's tuple position.
            vprojs => maps:get(vprojs, Module, #{}),
            %% F64: each protocol call's implementations.
            pcalls => maps:get(pcalls, Module, #{}),
            %% F66: each template hole's part.
            iholes => maps:get(iholes, Module, #{}),
            %% F82: the row a call to an operation with kinds was typed under.
            erows => maps:get(erows, Module, #{})},
    %% A crash names the `.bs` file the function was written in. A module is a
    %% directory, so one `.beam` holds functions from several files, and a
    %% repeated `{attribute, _, file, {Name, Line}}` re-points every form
    %% after it. The tuple's line names the file only; each form's own
    %% annotation supplies its line, so the numbers are exact.
    %% Rationale: compiler/features/F15-module-is-a-directory.md.
    Files = maps:get(files, Module, [{undefined, Fns}]),
    [{attribute, ?A, module, Mod},
     %% The author's exports, and then the compiler's one: `'bs@type_atoms'/0`
     %% is on every module.
     {attribute, ?A, export, [{name(F, Behaviours), A} || {F, A} <- Exports]
                             ++ [{type_atoms_name(), 0}]}]
    ++ [{attribute, ?A, behaviour, bs_otp:behaviour_name(B)} || B <- Behaviours]
    %% Recursive `-type` declarations precede the specs that refer to them, so
    %% a reader meets the definition first; Erlang does not care.
    ++ rec_type_attrs(Fns, Env)
    ++ [type_atoms_form(Fns, Env, maps:get(declared_types, Module, []))]
    ++ lists:append([file_group(Path, Fs, Env, Behaviours, Ctx)
                     || {Path, Fs} <- Files])
    %% Generated code goes last and carries no `file` attribute: it belongs to
    %% no `.bs`, and pointing it at one would misattribute the next crash. The
    %% validators cannot crash, since every branch returns a value. The encoder
    %% `ToJson<T>` generates does, on a value its validator refused, and the
    %% stack still names the B# function that called it.
    ++ validator_forms(Validators)
    ++ reserved_forms(Files, Ctx).

%% `undefined` is the one-source callers (`compile_string/2`, the REPL) that
%% have no path to attribute to; no attribute is emitted for them.
%% The context names the file being emitted: a position is unique only within
%% one file, so every note the checker left is keyed by its file as well.
file_group(undefined, Fns, Env, Behaviours, Ctx0) ->
    Ctx = Ctx0#{file => undefined},
    lists:append([[spec_attr(F, Env, Behaviours), function(F, Ctx)] || F <- Fns]);
file_group(Path, Fns, Env, Behaviours, Ctx0) ->
    Ctx = Ctx0#{file => Path},
    [{attribute, ?A, file, {Path, 1}}
     | lists:append([[spec_attr(F, Env, Behaviours), function(F, Ctx)]
                     || F <- Fns])].

%% The checker's note for the node at `L` in the file being emitted, where the
%% checker leaves one only for some nodes of that form.
find_note(Kind, L, C) -> maps:find({maps:get(file, C), L}, maps:get(Kind, C)).

%% The same where every node of the form has a note: a missing one is a
%% compiler fault, so this crashes rather than guessing.
note(Kind, L, C) -> {ok, Note} = find_note(Kind, L, C), Note.

%% The one place a B# function name becomes an Erlang one. The export list,
%% the `-spec`, the definition and every local call go through it, so they
%% cannot disagree and export a name nothing defines.
name(F, Behaviours) -> emitted_name(element(2, F), arity(F), Behaviours).

%% The one place a cross-module call is built. The callee's emitted name comes
%% from the callee's own contract, recorded by `bs_check`; the written name is
%% the fallback for a module that declares no behaviour.
remote(L, Mod0, Fn, As, C) ->
    %% A short namespace name becomes the full dotted path through the table
    %% the checker built; a second resolver here could disagree silently, as
    %% a wrong module atom is `undef` at run time rather than a type error.
    Mod = maps:get(Mod0, maps:get(qmods, C, #{}), Mod0),
    Name = maps:get({Mod, Fn, length(As)}, maps:get(remote_names, C, #{}), Fn),
    {call, L, {remote, L, {atom, L, Mod}, {atom, L, Name}},
     [expr(A, C) || A <- As]}.

emitted_name(Name, Arity, Behaviours) ->
    case bs_otp:callback_name(Name, Arity, Behaviours) of
        none -> Name;
        Otp  -> Otp
    end.

arity(F) -> length(element(5, F)).              % length(#fn.params)
%% Private is the default, so the test is `=:= public` and not `=/= private`;
%% the other spelling would export every unmarked function.
is_public(F) -> element(7, F) =:= public.       % #fn.vis

%%% ---------------------------------------------------------------------------
%%% Functions and clauses
%%%
%%% N clause heads in the parameter position become N native Erlang clause
%%% heads; this is the one structural move the language rests on.
%%% ---------------------------------------------------------------------------

function(F, Ctx0) ->
    %% Every declared type this function's clauses resolve — the boundary
    %% guard's kind and range tests, the record tag — resolves under the
    %% erased binding.
    Ctx = Ctx0#{env => fn_env(F, maps:get(env, Ctx0))},
    Name = name(F, maps:get(behaviours, Ctx, [])),
    Arity = arity(F),
    Params = element(5, F),                     % #fn.params
    Clauses = element(6, F),                    % #fn.clauses
    %% The kind test is emitted on exported functions only, so visibility is
    %% read here, the one place the `#fn` record is in scope, and handed to
    %% the clause as a boolean.
    %% Rationale: compiler/features/F24-boundary-kind.md.
    Public = is_public(F),
    {function, ?A, Name, Arity, [clause(C, Params, Ctx, Public) || C <- Clauses]}.

%% A parameter the body and guard never mention lowers to a `_`-prefixed
%% variable, because Erlang warns on an unused one and `(:ok, n) -> :negative`
%% is idiomatic B#, with the name as documentation.
clause({clause, Line, _Name, Patterns, Guard, Body} = C, Params, Ctx, Public) ->
    %% Desugaring runs first and relational patterns are stripped second, both
    %% before the boundary guard. `ensure_var/3` wraps a pattern it cannot name
    %% in a `p_alias`, and an aliased `p_rel` or `p_rec` would reach
    %% `pattern/2`, which has no clause for either; stripping first means the
    %% guard only ever sees a variable. Desugaring lives here rather than in
    %% `pattern/2` because resolving a record tag needs `Ctx`'s `env`.
    Desugared = [desugar(P, Ctx) || P <- Patterns],
    %% A parameter already known to be an integer needs no second test, at
    %% either site below: the boundary guard establishes it when the
    %% function is public, and a checked B# call site does when it is
    %% private. Computed from the declared types, so it is the same
    %% question `int_guard/5` asks, asked once per position.
    IntOnly = [is_int_only(T, Ctx) || {param, T, _} <- Params],
    {Patterns0, RelTests} = strip_rels(Desugared, IntOnly),
    %% The boundary guard is injected before `Used` is computed. It mentions
    %% the parameter variable, so a parameter the body never names would
    %% otherwise lower to `_Foo` while the guard referenced `Foo`, a compile
    %% error in the emitted Erlang. The relational tests mention `bs@rN` and
    %% are in the same list for the same reason.
    %% What each parameter position accepts, read from the raw clause: the
    %% checker's own pattern and guard reader runs over the surface AST,
    %% and by this line `desugar/2` and `strip_rels/2` have rewritten both.
    %% It is the same clause the checker already typed, asked once more for
    %% one answer.
    Accepts = accepts(C, Ctx, length(Patterns)),
    {Patterns1, Tests} = boundary_guards(Patterns0, Params, Line, Ctx, Public, Accepts),
    %% The boundary tests lead the guard: `is_integer/1` first, then the
    %% comparisons, so a wrong-kind term fails on one test rather than
    %% three. The order is load-bearing: a comparison against a non-number
    %% is not an error in Erlang, it is a silently wrong answer, so the
    %% range test is only meaningful once the type test standing before it
    %% has short-circuited.
    Guard1 = conjoin(Tests ++ RelTests, kind_tested(Guard, skips(Patterns0, IntOnly)),
                     Line),
    %% A `== acc` in one pattern reads `acc` bound by another, and
    %% `used_vars/2` looks only at the body and guard. Without seeding
    %% `Used` from the patterns the binder would lower to `_Acc` while the
    %% match emitted `Acc`, and the emitted Erlang would not compile.
    Read = lists:append([matched_vars(P) || P <- Patterns1]),
    Used = lists:foldl(fun sets:add_element/2,
                       used_vars(Body, guard_vars(Guard1)), Read),
    {clause, Line,
     [pattern(P, Used) || P <- Patterns1],
     guard(Guard1, Ctx),
     body_exprs(Body, Ctx)}.

%%% ---------------------------------------------------------------------------
%%% Bodies
%%%
%%% A binding lowers to a `{match, …}` in the clause body's own sequence,
%%% with no `{block, …}` around it, which keeps the final expression in
%%% tail position.
%%% ---------------------------------------------------------------------------

body_exprs({e_block, _, Binds, Final}, Ctx) ->
    binds(Binds, Final, Ctx) ++ [expr(Final, Ctx)];
body_exprs(E, Ctx) ->
    [expr(E, Ctx)].

binds([], _Final, _Ctx) -> [];
binds([{bind, L, Name, E} | Rest], Final, Ctx) ->
    %% A bound name nothing later mentions lowers to `_`-prefixed rather than
    %% being rejected: naming a value to say what it is is legitimate, and
    %% Erlang would otherwise warn.
    Later = later_vars(Rest, Final),
    Var = case sets:is_element(Name, Later) of
              true  -> var_name(Name);
              false -> list_to_atom([$_ | atom_to_list(var_name(Name))])
          end,
    [{match, L, {var, L, Var}, expr(E, Ctx)} | binds(Rest, Final, Ctx)];
%% A destructuring bind is the same `{match, …}` with a pattern on the left,
%% lowered through `pattern/2` like a clause head; the checker has already
%% proved it cannot fail, and `pattern/2` underscores what nothing reads.
binds([{dbind, L, P, E} | Rest], Final, Ctx) ->
    [{match, L, pattern(P, later_vars(Rest, Final)), expr(E, Ctx)}
     | binds(Rest, Final, Ctx)].

later_vars(Rest, Final) ->
    lists:foldl(fun(B, A) -> used_vars(element(4, B), A) end,
                used_vars(Final, sets:new([{version, 2}])), Rest).

%%% ---------------------------------------------------------------------------
%%% The boundary guard
%%%
%%% A record parameter gets a guard on its `Kind` tag, because a body only
%%% projects fields and would never object to a map claiming the wrong
%%% record. The exact-field-set test is a second tier, emitted only where a
%%% codegen obligation consumes the record.
%%%
%%% The tag test is emitted only where the declared type is a single closed
%%% record, since a union would need a disjunction over tags, and not where
%%% the clause's own pattern already constrains `Kind`, since the head then
%%% performs the identical test.
%%% ---------------------------------------------------------------------------

boundary_guards(Patterns, Params, Line, Ctx, Public, Accepts) ->
    Zipped = lists:zip3(Patterns, Params, lists:seq(1, length(Patterns))),
    Folded = [guard_one(P, Param, lists:nth(I, Accepts), I, Line, Ctx, Public)
              || {P, Param, I} <- Zipped],
    {[NewP || {NewP, _} <- Folded],
     [T || {_, Ts} <- Folded, T <- Ts]}.

%% The tag guard and the integer guard are mutually exclusive: a record type
%% has a `maps` part and an integer type does not, so no parameter is a
%% candidate for both.
guard_one(Pat, {param, TypeExpr, _}, Accept, I, Line, Ctx, Public) ->
    case record_tag(TypeExpr, Ctx) of
        {ok, Tag} ->
            case constrains_kind(Pat) of
                true  -> {Pat, []};
                false ->
                    {Var, Pat1} = ensure_var(Pat, I, Line),
                    {Pat1, [tag_test(Var, Tag, Line)]}
            end;
        none when Public ->
            case kind_only(TypeExpr, Ctx) of
                float -> float_guard(Pat, I, Line);
                _     -> int_guard(Pat, TypeExpr, Accept, I, Line, Ctx)
            end;
        none ->
            {Pat, []}
    end.

%% A public `float` parameter is tested with `is_float/1`, so an `int` from
%% outside is refused. No range half: the part carries no intervals. A
%% float literal in the head pins the kind as an integer literal does.
float_guard(Pat, I, Line) ->
    case pins_float(Pat) of
        true  -> {Pat, []};
        false ->
            {Var, Pat1} = ensure_var(Pat, I, Line),
            {Pat1, [{e_foreign_call, Line, erlang, is_float, [{e_var, Line, Var}]}]}
    end.

pins_float({p_float, _, _})      -> true;
pins_float({p_alias, _, _, P})   -> pins_float(P);
pins_float({p_and, _, A, B})     -> pins_float(A) orelse pins_float(B);
pins_float({p_or, _, A, B})      -> pins_float(A) andalso pins_float(B);
pins_float(_)                    -> false.


%% What each parameter position accepts, or `term` for every position if the
%% checker cannot say. The fallback is the widest answer, not the narrowest:
%% subtracting the declared type from `term` emits every bound the refinement
%% has, so a position the checker could not read is over-guarded rather than
%% unguarded. `check/2` has already run and reported by the time the emitter
%% is called, so a raise here would be a second report of a settled program.
accepts(C, #{env := Env}, N) ->
    try bs_check:clause_accepts(C, Env)
    catch _:_ -> lists:duplicate(N, bs_types:term())
    end.

%%% ---------------------------------------------------------------------------
%%% The kind guard
%%%
%%% An exported function whose parameter is declared `int` (or a refinement of
%%% it) gets an `is_integer/1` guard, because a comparison is not a type test:
%%% `100.5 >= 9` is true, so without it a float reaches `Classify(>= 9)` and
%%% answers from a parameter published as `0..255`.
%%%
%%% Exported functions only: a private function's every call site is a
%%% checked B# call site, so the out-of-domain argument was already
%%% refused. The record tag guard above is emitted on private functions
%%% too; that asymmetry is deliberate.
%%% ---------------------------------------------------------------------------

int_guard(Pat, TypeExpr, Accept, I, Line, Ctx) ->
    case is_int_only(TypeExpr, Ctx) of
        false -> {Pat, []};
        true  ->
            NeedKind = not pins_integer(Pat),
            Arms     = owed_arms(TypeExpr, Accept, Ctx),
            case NeedKind orelse Arms =/= [] of
                false -> {Pat, []};
                true  ->
                    {Var, Pat1} = ensure_var(Pat, I, Line),
                    Kind = case NeedKind of
                               true  -> [int_test(Var, Line)];
                               false -> []
                           end,
                    {Pat1, Kind ++ range_test(Var, Arms, Line)}
            end
    end.

%%% ---------------------------------------------------------------------------
%%% The range guard
%%%
%%% An exported function whose parameter is a refined int carries the part of
%%% the refinement its own clause head has not already proved, and nothing
%%% more.
%%%
%%%     Classify(1)             -> nothing    the literal proves 1 ∈ 0..255
%%%     Classify(>= 4 and <= 7) -> nothing    the span proves 4..7 ⊆ 0..255
%%%     Classify(>= 9)          -> =< 255     the lower half is proved
%%%     Band(n) when n <= 64    -> >= 0       the upper half is proved
%%%
%%% Why this subtracts rather than testing a flag. `constrains_kind/1` above
%%% is a boolean because a tag either is or is not constrained. A bound is
%%% not like that: a clause can prove half of a refinement and owe the other
%%% half, and `Classify(>= 9)` is exactly that clause.
%%%
%%% `Band(n) when n <= 64` emits the lower bound, which is what catches
%%% `Band(-5)`: half the escapes are below the domain, not only above it.
%%% Rationale: compiler/features/F37-boundary-range.md.
%%% ---------------------------------------------------------------------------

%% The bounds a clause owes, as a list of arms. Each arm is one range of the
%% declared type and carries the comparisons that range still needs; the arms
%% are alternatives, because a refinement may name more than one range. `[]`
%% means nothing is owed.
owed_arms(TypeExpr, Accept, #{env := Env}) ->
    try
        Declared = bs_check:resolve(TypeExpr, Env),
        %% Nothing escapes: every integer this clause head can match is already
        %% inside the declared type, so every comparison would be dead weight.
        %% This is the subtraction, and it is what makes a literal clause and a
        %% two-sided span cost nothing.
        case bs_types:is_none(ints_of(bs_types:subtract(Accept, Declared))) of
            true  -> [];
            false ->
                case ranges(bs_types:intersect(Accept, Declared)) of
                    %% The clause matches only integers outside the declared
                    %% type — a vacuous clause, which the checker reports as a
                    %% warning and still compiles. Every finite bound of the
                    %% declared type is emitted, which is false for every
                    %% integer this clause can reach: the clause is dead for
                    %% valid input and the guard says so.
                    [] -> [bounds(R, keep, keep) || R <- ranges(Declared)];
                    Keep -> trim(Keep, Accept)
                end
        end
    catch _:_ -> []
    end.

%% Only the lowest arm's lower bound and the highest arm's upper bound may be
%% dropped, and only where the clause head admits no integer on that side.
%% Interior bounds are always kept: they are the walls of the hole between two
%% ranges, and a clause proves nothing about a hole by lying outside it.
trim(Ranges, Accept) ->
    N = length(Ranges),
    [bounds(R,
            case I =:= 1 andalso not has_below(Accept, R) of
                true  -> drop; false -> keep
            end,
            case I =:= N andalso not has_above(Accept, R) of
                true  -> drop; false -> keep
            end)
     || {R, I} <- lists:zip(Ranges, lists:seq(1, N))].

%% An infinite bound is never a comparison; a dropped one is one the clause has
%% already proved.
bounds({Lo, Hi}, LoK, HiK) ->
    [{'>=', Lo} || Lo =/= neg_inf, LoK =:= keep] ++
    [{'<=', Hi} || Hi =/= pos_inf, HiK =:= keep].

%% Whether the clause head admits an integer strictly below (above) a range.
%% Read off the algebra rather than off the range list, so `term`, a union and
%% a bare `int` are all answered by the same question.
has_below(_Accept, {neg_inf, _}) -> false;
has_below(Accept, {Lo, _}) ->
    not bs_types:is_none(
          bs_types:intersect(Accept, bs_types:range(neg_inf, Lo - 1))).

has_above(_Accept, {_, pos_inf}) -> false;
has_above(Accept, {_, Hi}) ->
    not bs_types:is_none(
          bs_types:intersect(Accept, bs_types:range(Hi + 1, pos_inf))).

ints_of(Ty) -> bs_types:intersect(Ty, bs_types:int()).

%% The integer part's ranges: sorted, disjoint and non-adjacent, which is what
%% lets `trim/2` read the first and last as the outermost.
ranges(Ty) ->
    try #{ints := Rs} = bs_types:unfold(Ty), Rs
    catch _:_ -> []
    end.

%% The arms are alternatives and each arm is a conjunction, so a two-range
%% refinement lowers to `(V >= a andalso V =< b) orelse (V >= c andalso V =< d)`.
%% Built as surface nodes so `used_vars/2`, `guard/2` and `erl_op/1` handle them
%% by their existing paths — `<=` becomes Erlang's `=<` and `or` becomes
%% `orelse` there, in the one place that mapping lives.
range_test(_Var, [], _Line) -> [];
range_test(Var, Arms, Line) ->
    %% An empty arm is a range with no finite bound left to test, so that
    %% alternative is true for every integer and the whole disjunction is
    %% vacuous. Emitting it would be a guard that cannot fail.
    case lists:any(fun(A) -> A =:= [] end, Arms) of
        true  -> [];
        false -> [fold_or([fold_and([cmp(Var, Op, K, Line) || {Op, K} <- A], Line)
                           || A <- Arms], Line)]
    end.

cmp(Var, Op, K, Line) -> {e_op, Line, Op, {e_var, Line, Var}, {e_int, Line, K}}.

fold_or([E], _Line) -> E;
fold_or([E | Rest], Line) -> {e_op, Line, 'or', E, fold_or(Rest, Line)}.

%% A type is int-only when every part but the integer one is empty and the
%% integer one is inhabited. `Octet` and `int` are the same shape with
%% different ranges; `int | :none` is not int-only, because its atom part
%% is a second admissible kind, and gets no guard.
is_int_only(TypeExpr, Ctx) -> kind_only(TypeExpr, Ctx) =:= int.

%% Which of the two numeric parts a declared type is alone in — `int`,
%% `float`, or `none` when another part is inhabited or the type does not
%% resolve. One reader for both kind guards.
kind_only(TypeExpr, #{env := Env}) ->
    try bs_check:resolve(TypeExpr, Env) of
        #{ints := Is, atoms := {finite, []}, floats := {finite, []}, tuples := [],
          lists := [], maps := [], bins := [], opaques := [], vars := [], funs := []}
          when Is =/= [] -> int;
        #{floats := Fl, atoms := {finite, []}, ints := [], tuples := [],
          lists := [], maps := [], bins := [], opaques := [], vars := [], funs := []}
          when Fl =/= {finite, []} -> float;
        _ -> none
    catch _:_ -> none
    end.

%% No guard is emitted where the head already objects: `Only(1)` does not
%% match `1.0`. A relational pattern does not pin, because a comparison
%% orders rather than tests; by the time this runs `strip_rels/1` has made
%% `Classify(>= 9)` a bare `p_var`. A disjunction is only as pinned as its
%% weakest arm; a conjunction is pinned if any arm pins.
pins_integer({p_int, _, _})        -> true;
pins_integer({p_alias, _, _, P})   -> pins_integer(P);
pins_integer({p_and, _, A, B})     -> pins_integer(A) orelse pins_integer(B);
pins_integer({p_or, _, A, B})      -> pins_integer(A) andalso pins_integer(B);
pins_integer(_)                    -> false.

%% Built as a surface node so `used_vars/2` and `expr/2` handle it by their
%% existing paths; `erlang:is_integer/1` is a guard BIF and is legal in a guard
%% as a remote call, like `erlang:map_get/2` in the tag test.
int_test(Var, Line) ->
    {e_foreign_call, Line, erlang, is_integer, [{e_var, Line, Var}]}.

%% A record parameter is a single closed map member carrying a singleton
%% `Kind`; a union, a bare `term` or an untagged map is not one. A recursive
%% record resolves to its binder, and its tag is one unfolding in (F64.13).
record_tag(TypeExpr, #{env := Env}) ->
    try bs_types:unfold(bs_check:resolve(TypeExpr, Env)) of
        #{maps := [{closed, Fields}], atoms := {finite, []}, ints := [],
          floats := {finite, []}, tuples := [], lists := [], bins := [],
          opaques := [], vars := [], funs := []} ->
            case maps:find('Kind', Fields) of
                {ok, #{atoms := {finite, [Tag]}, ints := [], floats := {finite, []},
                       tuples := [], lists := [], maps := [], bins := [],
                       opaques := [], vars := [], funs := []}} -> {ok, Tag};
                _ -> none
            end;
        _ -> none
    catch _:_ -> none
    end.

%% A pattern constrains the tag when it matches `Kind`, through an alias too:
%% a bound record pattern already tested the tag, and a second test would be
%% redundant. `desugar/2` has already turned a `p_rec` into a tagged `p_map`.
constrains_kind({p_map, _, Fields}) -> lists:keymember('Kind', 1, Fields);
constrains_kind({p_alias, _, _, P}) -> constrains_kind(P);
constrains_kind(_)                  -> false.

%% A `p_rec` becomes a `p_map` with the minted tag prepended, and a `p_bind`
%% becomes a `p_alias`; `pattern/2` gains no clause. The tag is read from
%% the resolved type by `record_tag/2` rather than re-minted, so it cannot
%% drift from `bs_check:qualified/2`. The walk recurses, because a record
%% pattern may sit inside a tuple: `(Frame { Type: :method } f, rest)`.
%% Rationale: compiler/features/F22-record-pattern-and-binder.md.
desugar({p_rec, L, Name, Fields}, Ctx) ->
    case bs_check:view_pattern(L, Name, Fields) of
        %% F60: a view is the tuple it names; the checker refused unknown parts.
        {ok, Tuple} -> desugar(Tuple, Ctx);
        none ->
            Tag = case record_tag({t_ref, Name}, Ctx) of
                      {ok, T} -> T;
                      none    -> erlang:error({not_a_record, L, Name})
                  end,
            {p_map, L, [{'Kind', {p_atom, L, Tag}}
                        | [{K, desugar(P, Ctx)} || {K, P} <- Fields]]}
    end;
%% The type prefix over a part resolves to the one BEAM test that decides it
%% and carries nothing else. It is resolved here, beside the record tag,
%% because this is where `Ctx`'s env is in scope, and through
%% `bs_types:part_test/1` because the checker refused the pattern by the same
%% reader — a second opinion here would be a form the checker admitted and the
%% emitter tested wrongly, or the reverse.
%%
%% `check/2` has already run, so `{no, _}` is unreachable from a compiled
%% program; it raises rather than emitting a test that admits the wrong
%% values, which is the failure a silent fallback would ship.
%% Rationale: compiler/features/F53-numeric-union-dispatch.md.
desugar({p_type, L, TypeExpr, V}, #{env := Env} = _Ctx) ->
    case bs_types:part_test(bs_check:resolve(TypeExpr, Env)) of
        {ok, Bif} -> {p_test, L, Bif, V};
        {no, Why} -> erlang:error({type_prefix_undecidable, L, TypeExpr, Why})
    end;
desugar({p_bind, L, V, P}, Ctx)        -> {p_alias, L, V, desugar(P, Ctx)};
desugar({p_tuple, L, Ps}, Ctx)         -> {p_tuple, L, [desugar(P, Ctx) || P <- Ps]};
desugar({p_map, L, Fs}, Ctx)           -> {p_map, L, [{K, desugar(P, Ctx)} || {K, P} <- Fs]};
desugar({p_alias, L, V, P}, Ctx)       -> {p_alias, L, V, desugar(P, Ctx)};
desugar({p_and, L, A, B}, Ctx)         -> {p_and, L, desugar(A, Ctx), desugar(B, Ctx)};
desugar({p_or, L, A, B}, Ctx)          -> {p_or, L, desugar(A, Ctx), desugar(B, Ctx)};
desugar({p_list, L, Items, Rest}, Ctx) ->
    {p_list, L, [desugar(P, Ctx) || P <- Items],
     case Rest of nil -> nil; R -> desugar(R, Ctx) end};
desugar(P, _Ctx)                       -> P.

%% A guard needs a variable to test, so a wildcard gets one. `@` cannot appear
%% in a B# variable, so a synthesised name never collides with a user's.
ensure_var({p_wild, L}, I, _Line) ->
    V = list_to_atom("bs@" ++ integer_to_list(I)),
    {V, {p_var, L, V}};
ensure_var(P = {p_var, _, V}, _I, _Line) ->
    {V, P};
ensure_var(P, I, Line) ->
    %% A structural pattern is aliased whole, so the tag has a name to be read
    %% from.
    V = list_to_atom("bs@" ++ integer_to_list(I)),
    {V, {p_alias, Line, V, P}}.

%% Built as a surface node rather than abstract format, so `used_vars/2` and
%% `expr/2` handle it by their existing paths.
tag_test(Var, Tag, Line) ->
    {e_op, Line, '==',
     {e_foreign_call, Line, erlang, map_get,
      [{e_atom, Line, 'Kind'}, {e_var, Line, Var}]},
     {e_atom, Line, Tag}}.

%%% ---------------------------------------------------------------------------
%%% Relational patterns
%%%
%%% A relational pattern lowers to a variable plus the guard it would have
%%% been: `Classify(>= 4 and <= 7)` becomes `classify(Bs@r1) when Bs@r1 >= 4
%%% andalso Bs@r1 =< 7`, and nothing downstream learns a new shape. One
%%% variable per relational subtree, not per test, because `>= 4 and <= 7`
%%% constrains a single value twice. Only the top of each argument is
%%% walked: the checker refuses a relational pattern anywhere else, so
%%% nesting never reaches emission.
%% The type prefix lowers through the same slot. `Post(float f)` becomes
%% `'Post'(F) when is_float(F)`, which is a variable plus a guard exactly as a
%% relational pattern is — the BEAM has no pattern that asks a value's kind, so
%% a pattern that asks one is a guard wherever it appears.
%%
%% It is stripped here and not in `pattern/2`: `ensure_var/3`,
%% `constrains_kind/1`, `pins_float/1` and `skips/2` all run after this line,
%% and every one of them would meet a shape it has no clause for. By the time
%% they run the pattern is a `p_var` and the test is in the guard list, so not
%% one of them needs to know the form exists.
%%
%% Only the top of each argument is walked, as for `p_rel`, and the checker's
%% `type_prefix_position/2` is what makes that safe: it refuses a prefix
%% anywhere else, so a nested one never reaches emission.
%%
%% No kind test is conjoined, unlike a relational pattern's: `is_float/1` is
%% the kind test. `with_kind/4` exists because an ordering comparison proves
%% ordering and not kind; this proves kind and nothing else.
strip_rels(Patterns, IntOnly) -> strip_rels(Patterns, IntOnly, "bs@r").

%% `Prefix` names the lowered variables. A head or an arm is its own scope, so
%% one prefix serves every one of them; a comprehension's generators share a
%% scope, so each takes its own (F65).
strip_rels(Patterns, IntOnly, Prefix) ->
    {Ps, Tests, _N} =
        lists:foldl(
          fun({{p_test, L, Bif, V}, _Known}, {Acc, Ts, N}) ->
                  {Acc ++ [{p_var, L, V}], Ts ++ [part_expr(Bif, V, L)], N};
             ({P, Known}, {Acc, Ts, N}) ->
                  case is_rel(P) of
                      false -> {Acc ++ [P], Ts, N};
                      true  ->
                          L = element(2, P),
                          V = list_to_atom(Prefix ++ integer_to_list(N)),
                          {Acc ++ [{p_var, L, V}],
                           Ts ++ [with_kind(rel_expr(P, V), V, L, Known)],
                           N + 1}
                  end
          end, {[], [], 1}, lists:zip(Patterns, IntOnly)),
    {Ps, Tests}.

%% Built as a surface node, like `int_test/2` and `tag_test/3` beside it, so
%% `used_vars/2` and `expr/2` handle it by their existing paths. Every BIF
%% `bs_types:part_test/1` can answer is a guard BIF and is legal in a guard as
%% a remote call.
part_expr(Bif, Var, Line) ->
    {e_foreign_call, Line, erlang, Bif, [{e_var, Line, Var}]}.

%% The kind test leads the whole relational subtree rather than each comparison
%% in it, because every leaf of one is an ordering against an integer literal
%% over the same variable — `>= 4 and <= 7` constrains one value twice, so one
%% test settles both. A user's `when` guard is the case that cannot be treated
%% this way; `kind_tested/2` below says why.
with_kind(Expr, _V, _L, true)  -> Expr;
with_kind(Expr, V, L, false)   -> {e_op, L, 'and', int_test(V, L), Expr}.

is_rel({p_rel, _, _, _}) -> true;
is_rel({p_and, _, _, _}) -> true;
is_rel({p_or,  _, _, _}) -> true;
is_rel(_)                -> false.

%% Built as surface nodes, like `tag_test/3`, so `used_vars/2` and `expr/2`
%% handle them by their existing paths.
rel_expr({p_rel, L, Op, K}, V) -> {e_op, L, Op, {e_var, L, V}, {e_int, L, K}};
rel_expr({p_and, L, A, B}, V)  -> {e_op, L, 'and', rel_expr(A, V), rel_expr(B, V)};
rel_expr({p_or,  L, A, B}, V)  -> {e_op, L, 'or',  rel_expr(A, V), rel_expr(B, V)}.

%%% ---------------------------------------------------------------------------
%%% The kind test on a narrowing guard
%%%
%%% An ordering comparison proves ordering, not kind, at the site where the
%%% checker uses one to narrow rather than to select. Every atom sorts above
%%% every integer on the BEAM, so `:foo >= 0` is `true`; the checker's
%%% `apply_guard/3` reads that same comparison as an intersection with
%%% `range(0, pos_inf)` and drops the union's other parts. Without the test
%%% below the two disagree, and a clause runs with a term its body's callees
%%% were type-checked never to see.
%%%
%%% The test goes on the comparison, never on the guard, and that is the whole
%%% difficulty. `bs_check:alternatives/1` splits `n >= 0 or n == :ok` into two
%%% alternatives and credits the second as the atom, so both are values the
%%% clause legitimately matches. Conjoining `is_integer/1` onto the guard would
%%% delete the second: emission would refuse a value the checker proved the
%%% clause takes, and the residual it subtracted for the clauses below would be
%%% wrong in the unsafe direction.
%%%
%%% Only the four ordering operators, and only against an integer literal —
%%% the two shapes `bs_check:comparison/1` reads, mirrored here so the
%%% emitter can never credit less than the checker did. `==` and `!=` are
%%% value tests that already discriminate an atom from an integer, and
%%% `!=` keeps the other parts in what the clause matches, so a test there
%%% would make emission stricter than the checker — the same hole,
%%% inverted.
%%% ---------------------------------------------------------------------------

kind_tested(none, _Skip) -> none;
kind_tested({guard, Expr}, Skip) -> {guard, kind_expr(Expr, Skip)}.

kind_expr({e_op, L, Op, A, B}, Skip) when Op =:= 'and'; Op =:= 'or' ->
    {e_op, L, Op, kind_expr(A, Skip), kind_expr(B, Skip)};
kind_expr(E = {e_op, L, Op, {e_var, _, V}, {e_int, _, _}}, Skip) ->
    ordering(E, Op, V, L, Skip);
kind_expr(E = {e_op, L, Op, {e_int, _, _}, {e_var, _, V}}, Skip) ->
    ordering(E, Op, V, L, Skip);
kind_expr(E, _Skip) ->
    E.

ordering(E, Op, V, L, Skip)
  when Op =:= '>'; Op =:= '>='; Op =:= '<'; Op =:= '<=' ->
    with_kind(E, V, L, maps:get(V, Skip, false));
ordering(E, _Op, _V, _L, _Skip) ->
    E.

%% Which variables need no test, by name. A bare binder at a position whose
%% declared type is int-only is the one shape that can be read off with
%% certainty; an alias or anything structural is left to gain the test, since a
%% redundant `is_integer/1` is a guard BIF and costs nothing worth chasing.
skips(Patterns, IntOnly) ->
    maps:from_list([{V, true} || {{p_var, _, V}, true} <- lists:zip(Patterns, IntOnly)]).

conjoin([], Guard, _Line) -> Guard;
conjoin(Tests, none, Line) -> {guard, fold_and(Tests, Line)};
conjoin(Tests, {guard, Expr}, Line) -> {guard, fold_and(Tests ++ [Expr], Line)}.

fold_and([E], _Line) -> E;
fold_and([E | Rest], Line) -> {e_op, Line, 'and', E, fold_and(Rest, Line)}.

guard_vars(none)          -> sets:new([{version, 2}]);
guard_vars({guard, Expr}) -> used_vars(Expr, sets:new([{version, 2}])).

used_vars({e_var, _, V}, Acc)        -> sets:add_element(V, Acc);
used_vars({e_tuple, _, Es}, Acc)     -> lists:foldl(fun used_vars/2, Acc, Es);
used_vars({e_call, _, _, As}, Acc)   -> lists:foldl(fun used_vars/2, Acc, As);
%% Only the value argument of a `ValidateAs` holds variables; the type
%% arguments are types.
used_vars({e_inst, _, _, _, As}, Acc) -> lists:foldl(fun used_vars/2, Acc, As);
used_vars({e_op, _, _, A, B}, Acc)   -> used_vars(B, used_vars(A, Acc));
used_vars({e_neg, _, E}, Acc)        -> used_vars(E, Acc);
used_vars({e_nil, _}, Acc)           -> Acc;
used_vars({e_proj, _, V, _}, Acc)    -> sets:add_element(V, Acc);
used_vars({e_block, _, Binds, Final}, Acc) ->
    lists:foldl(fun(B, A) -> used_vars(element(4, B), A) end,
                used_vars(Final, Acc), Binds);
used_vars({e_record, _, _, Fs}, Acc) ->
    lists:foldl(fun({_, E}, A) -> used_vars(E, A) end, Acc, Fs);
used_vars({e_map, _, Fs}, Acc) ->
    lists:foldl(fun({_, E}, A) -> used_vars(E, A) end, Acc, Fs);
used_vars({e_with, _, Base, Fs}, Acc) ->
    lists:foldl(fun({_, E}, A) -> used_vars(E, A) end, used_vars(Base, Acc), Fs);
used_vars({e_foreign_call, _, _, _, As}, Acc) -> lists:foldl(fun used_vars/2, Acc, As);
used_vars({e_qcall, _, _, _, As}, Acc) -> lists:foldl(fun used_vars/2, Acc, As);
%% The walk descends into arms: a parameter read only inside an arm body
%% would otherwise lower to `_N` in the head while the arm emitted `N`, a
%% compile error in the emitted Erlang. Arm-bound names are harmless in the
%% set, because an arm may not rebind a name already in scope.
%% An arm's pattern reads names too, a pin or a size, and the name it reads
%% may be the enclosing clause's; one the arm binds itself is not, and counting
%% it would take the underscore from a generator that binds the same name.
used_vars({e_switch, _, Subject, Arms}, Acc) ->
    lists:foldl(fun({arm, _, P, G, Body}, A) ->
                        Own = bs_check:pattern_vars(P),
                        A1 = lists:foldl(fun sets:add_element/2, A,
                                         [V || V <- pattern_reads(P),
                                               not lists:member(V, Own)]),
                        used_vars(Body, sets:union(A1, guard_vars(G)))
                end, used_vars(Subject, Acc), Arms);
%% A valve is walked like the switch it wraps, for the same reason: a
%% parameter read only inside a stage must not be underscored.
used_vars({e_valve, _, Switch}, Acc) -> used_vars(Switch, Acc);
%% A reason is read like any other expression: without this clause a parameter
%% read only inside a `raise` reason would lower to `_E` in the head while the
%% body emitted `E`, and `erlc` would reject the module with `variable 'E' is
%% unbound`.
used_vars({e_raise, _, Reason}, Acc) -> used_vars(Reason, Acc);
used_vars({e_assert, _, {eq, A, B, _}, _}, Acc) -> used_vars(B, used_vars(A, Acc));
used_vars({e_assert, _, {bool, E}, _}, Acc) -> used_vars(E, Acc);
%% A `raises` pattern reads names, a pin or a size, as an arm's does (F86).
used_vars({e_assert, _, {raises, E, P, _}, _}, Acc) ->
    used_vars(E, lists:foldl(fun sets:add_element/2, Acc, pattern_reads(P)));
%% A lambda's body reads the clause's names, so a parameter read only inside
%% one must not be underscored in the head; its own parameters in the set are
%% harmless, since a lambda may not rebind a name in scope.
used_vars({e_lambda, _, _, Body}, Acc) -> used_vars(Body, Acc);
%% A comprehension reads the clause's names in its head, sources and guards;
%% its generators' names in the set are harmless for the lambda's reason.
used_vars({e_comp, _, Head, Quals}, Acc) ->
    lists:foldl(fun({gen, _, P, Src}, A) ->
                        used_vars(Src, lists:foldl(fun sets:add_element/2, A, pattern_reads(P)));
                   ({filter, _, G}, A)    -> used_vars(G, A)
                end, used_vars(Head, Acc), Quals);
used_vars({e_apply, _, V, As}, Acc) ->
    lists:foldl(fun used_vars/2, sets:add_element(V, Acc), As);
%% A template reads the names in its holes, and nothing in its text.
used_vars({e_interp, _, Parts}, Acc) ->
    lists:foldl(fun used_vars/2, Acc, [E || {hole, _, E} <- Parts]);
used_vars({e_list, _, Items, Rest}, Acc) ->
    R = case Rest of nil -> Acc; _ -> used_vars(Rest, Acc) end,
    lists:foldl(fun used_vars/2, R, Items);
used_vars(_, Acc)                    -> Acc.

%% A guard is emitted under a flag, because a foreign call in guard position
%% must stay a bare BIF call: a `case` is not a guard expression, and
%% `:erlang.byte_size(b) > 2` must stay legal there. Nothing escapes a guard
%% unchecked — the comparison consumes the value — so the return guard has
%% nothing to do in one: a guard only where the body's own operations would not
%% object.
guard(none, _Ctx)          -> [];
guard({guard, Expr}, Ctx)  -> [[expr(Expr, Ctx#{in_guard => true})]].

%%% ---------------------------------------------------------------------------
%%% Patterns
%%% ---------------------------------------------------------------------------

%% A float literal where it is matched — a head, a guard's `=:=`, a
%% validator's clause — is written with its sign at zero and bare
%% elsewhere. `erl_lint` warns `match_float_zero` on a bare `0.0` in a
%% pattern and in an `=:=` guard alike, and the signed form means the
%% same thing. One spelling, so no site can drift back to the bare form.
%% Rationale: compiler/features/F51-float.md.
float_form(L, F) when F == 0.0 ->
    <<Sign:1, _:63>> = <<F/float>>,
    {op, L, case Sign of 0 -> '+'; 1 -> '-' end, {float, L, 0.0}};
float_form(L, F) ->
    {float, L, F}.

pattern({p_int, L, N}, _U)     -> {integer, L, N};
pattern({p_float, L, F}, _U)   -> float_form(L, F);
pattern({p_atom, L, A}, _U)    -> {atom, L, A};
pattern({p_wild, L}, _U)       -> {var, L, '_'};
pattern({p_tuple, L, Ps}, U)   -> {tuple, L, [pattern(P, U) || P <- Ps]};
pattern({p_nil, L}, _U)        -> {nil, L};
%% A map pattern uses `:=`: matching a key the term has not got fails the
%% clause, which is the `function_clause` the failure arm exists to
%% produce.
pattern({p_map, L, Fields}, U) ->
    {map, L, [{map_field_exact, L, key_lit(K, L), pattern(P, U)} || {K, P} <- Fields]};
%% An alias's name goes through the `p_var` clause rather than being built
%% here, so an unused binder underscores exactly as an unused parameter
%% does; `Which(Method { Channel: 7 } f) -> :seven` must not warn on `F`.
pattern({p_alias, L, V, P}, U) ->
    {match, L, pattern({p_var, L, V}, U), pattern(P, U)};
%% `[a, b, ..rest]` is a right fold of cons cells onto the rest.
pattern({p_list, L, Items, Rest}, U) ->
    lists:foldr(fun(P, Acc) -> {cons, L, pattern(P, U), Acc} end,
                case Rest of
                    nil -> {nil, L};
                    R   -> pattern(R, U)
                end,
                Items);
pattern({p_var, L, V}, Used)   ->
    case sets:is_element(V, Used) of
        true  -> {var, L, var_name(V)};
        false -> {var, L, list_to_atom([$_ | atom_to_list(var_name(V))])}
    end;
%% `== acc` lowers to the variable itself: a bound variable repeated in an
%% Erlang pattern is already an equality test, so no guard or temporary is
%% emitted. It is never underscored, being a use by definition, and `clause/4`
%% seeds `Used` with it so the binder is not underscored either.
pattern({p_eqvar, L, V}, _Used) -> {var, L, var_name(V)};
%% A binary pattern lowers one segment to one `bin_element` and emits no
%% guard; the BEAM's binary matching does the rest, sub-byte widths
%% included. A `default` type-specifier list means unsigned big-endian
%% integer, the same platform default `bs_check:seg_type/1` infers
%% `range(0, 2^N - 1)` from.
pattern({p_bin, L, Segs}, U) ->
    {bin, L, [segment(S, U) || S <- Segs]};
%% A string literal in pattern position is a binary pattern with one string
%% segment.
pattern({p_str, L, Bytes}, _U) ->
    {bin, L, [{bin_element, L, {string, L, Bytes}, default, default}]}.

segment({seg_bind, L, V, Size}, U) ->
    {bin_element, L, pattern({p_var, L, V}, U), seg_size(L, Size), seg_tsl(Size)};
segment({seg_wild, L, Size}, _U) ->
    {bin_element, L, {var, L, '_'}, seg_size(L, Size), seg_tsl(Size)};
segment({seg_int, L, K, N}, _U) ->
    {bin_element, L, {integer, L, K}, {integer, L, N}, default};
segment({seg_str, L, Bytes}, _U) ->
    {bin_element, L, {string, L, Bytes}, default, default}.

seg_size(_L, rest)            -> default;
seg_size(L, {width, N})       -> {integer, L, N};
%% A size variable is emitted as itself, which is why `bs_check` insists, in a
%% function head, that it was bound earlier in the same pattern: Erlang reads a
%% binary pattern left to right, and an unbound size compiles and simply never
%% matches. A switch arm may also read a name bound before the switch (ticket
%% 135), which `arm/2` leaves unrenamed.
seg_size(L, {sized_by, V})    -> {var, L, var_name(V)}.

%% A `sized_by` segment counts bytes, since `binary` carries unit 8; that is
%% what a length-prefixed wire format means by its length field.
seg_size_of({seg_bind, _, _, Size}) -> Size;
seg_size_of({seg_wild, _, Size})    -> Size;
seg_size_of(_)                      -> rest.

seg_tsl(rest)         -> [binary];
seg_tsl({sized_by, _}) -> [binary];
seg_tsl({width, _})   -> default.

%% Every name a pattern reads. Distinct from the checker's `pattern_vars`,
%% which answers what a pattern binds.
matched_vars({p_eqvar, _, V})          -> [V];
%% A segment's size is a name being read: `<<size:8, payload:size, rest>>`
%% would otherwise emit `_Size` at the binder and `Size` at the use.
matched_vars({p_bin, _, Segs})         ->
    [V || S <- Segs, {sized_by, V} <- [seg_size_of(S)]];
matched_vars({p_tuple, _, Ps})         -> lists:append([matched_vars(P) || P <- Ps]);
matched_vars({p_map, _, Fs})           -> lists:append([matched_vars(P) || {_, P} <- Fs]);
matched_vars({p_alias, _, _, P})       -> matched_vars(P);
matched_vars({p_list, _, Items, Rest}) ->
    lists:append([matched_vars(P) || P <- Items])
        ++ case Rest of nil -> []; R -> matched_vars(R) end;
matched_vars(_)                        -> [].

%% A B# variable is lowercase-initial and an Erlang one must be uppercase-
%% initial, so the first character is capitalised. That is injective over the
%% source grammar, and the name stays readable in a crash report.
var_name(V) ->
    [H | T] = atom_to_list(V),
    list_to_atom([string:to_upper(H) | T]).

%%% ---------------------------------------------------------------------------
%%% Expressions
%%% ---------------------------------------------------------------------------

expr({e_int, L, N}, _C)       -> {integer, L, N};
expr({e_atom, L, A}, _C)      -> {atom, L, A};
%% A string's bytes are already UTF-8, validated by the lexer, so they are
%% emitted raw with no `/utf8` specifier; re-encoding would double-encode every
%% non-ASCII character.
expr({e_str, L, Bytes}, _C)   ->
    {bin, L, [{bin_element, L, {string, L, Bytes}, default, default}]};
%% F66: a template is one binary construction. Text is raw bytes, as above,
%% and each hole is a `/binary` segment, converted first by the part the
%% checker read from its type and noted by the hole's file and position.
expr({e_interp, L, Parts}, C) ->
    Parts1 = [interp_segment(P, L, C) || P <- Parts],
    {bin, L, case Parts1 of [] -> [text_segment(L, [])]; _ -> Parts1 end};
expr({e_var, L, V}, _C)       -> {var, L, var_name(V)};
expr({e_tuple, L, Es}, C)     -> {tuple, L, [expr(E, C) || E <- Es]};
%% A local call takes the same emitted name as the export list and the
%% definition: `HandleCall(...)` in a `GenServer` module must emit
%% `handle_call(...)`, or the module compiles and calls a function it
%% does not have. An unqualified call may be a remote one, and which it
%% is was decided at check time; the emitter only reads the table
%% `bs_check` built.
%% `ToExistingAtom(s)` is the platform's safe lookup with its `badarg`
%% caught and turned into the declared failure member, `(:error, name)`.
%% Emitted inline, as `ParseAtom<T>` is: the whole body is one lookup
%% and there is nothing to share between two sites.
%%
%% The argument is bound once, and the `try` encloses only the BIF. Wrapping
%% the argument's own evaluation would report a crash computing the name as "no
%% atom has that name", and evaluating it twice would run its side effects
%% twice. The variable takes the foreign wrapper's counter so it cannot collide
%% with a second site in the same function.
%% Rationale: compiler/features/F54-to-existing-atom.md.
expr({e_call, L, 'ToExistingAtom', [Arg]}, C) ->
    Name = {var, L, wrapper_var("bs@ea", next_foreign_wrapper())},
    Lookup = {call, L, {remote, L, {atom, L, erlang}, {atom, L, binary_to_existing_atom}},
              [Name, {atom, L, utf8}]},
    Caught = {clause, L, [{tuple, L, [{atom, L, error}, {atom, L, badarg}, {var, L, '_'}]}],
              [], [{tuple, L, [{atom, L, error}, Name]}]},
    {'case', L, expr(Arg, C),
     [{clause, L, [Name], [], [{'try', L, [Lookup], [], [Caught], []}]}]};
expr({e_call, L, F, As}, C)   ->
    Arity = length(As),
    case maps:get({F, Arity}, maps:get(imports, C, #{}), undefined) of
        undefined ->
            Name = emitted_name(F, Arity, maps:get(behaviours, C, [])),
            {call, L, {atom, L, Name}, [expr(A, C) || A <- As]};
        Mod ->
            remote(L, Mod, F, As, C)
    end;

%% `ValidateAs<T>(x)` is a bare local call to the generated validator with the
%% term as its only argument; the type argument was consumed at generation time
%% and nothing of it survives.
%% Rationale: compiler/features/F18-validate-as.md.
expr({e_inst, L, 'ValidateAs', [TypeExpr], [Arg]}, C) ->
    Ty = bs_check:resolve(TypeExpr, maps:get(env, C)),
    {_Checks, _Jsons, _Texts, Table} = maps:get(validators, C),
    {call, L, {atom, L, root_name(maps:get(Ty, Table))}, [expr(Arg, C)]};

%% `ParseAtom<T>(s)` is emitted inline rather than as a generated function: the
%% whole body is one `case` over the members' printed names, so there is
%% nothing to share between two sites and no per-type worklist to build the way
%% `ValidateAs` needs one.
%%
%% Every arm returns an atom literal, which keeps the promise: no
%% `binary_to_existing_atom`, no call that could consult the atom table, and —
%% because the literals are in value position — the members are interned by
%% construction.
%%
%% The name matched is the atom's printed name, so `:'Sw.Invoice'` matches
%% `<<"Sw.Invoice">>`; the quotes are source spelling and never bytes. Those
%% bytes are already UTF-8 and are emitted raw, as `e_str` does, since
%% re-encoding would double-encode every non-ASCII character.
%% Rationale: compiler/features/F39-parse-atom.md.
expr({e_inst, L, 'ParseAtom', [TypeExpr], [Arg]}, C) ->
    Ty = bs_check:resolve(TypeExpr, maps:get(env, C)),
    {ok, Members} = bs_check:parse_atom_members(Ty),
    Arms = [{clause, L, [atom_name_pattern(L, A)], [], [{atom, L, A}]}
            || A <- Members]
           ++ [{clause, L, [{var, L, '_'}], [], [{atom, L, nothing}]}],
    {'case', L, expr(Arg, C), Arms};

%% `ToJson<T>(v)` is a bare local call to the encoder generated for `T`: the
%% validator a `ValidateAs<T>` would use, as the guard owed at a site where
%% generated code consumes a value, then the platform's encoder. One function
%% per distinct `T`, shared as the validators are, rather than the guard
%% written out at every site.
%% Rationale: compiler/features/F50-to-json.md.
expr({e_inst, L, 'ToJson', [TypeExpr], [Arg]}, C) ->
    Ty = bs_check:resolve(TypeExpr, maps:get(env, C)),
    {_Checks, _Jsons, _Texts, Table} = maps:get(validators, C),
    {call, L, {atom, L, json_name(maps:get(Ty, Table))}, [expr(Arg, C)]};

%% `FromJson<T>(s)` is a bare local call to the decoder generated for `T`: the
%% platform's decoder under a catch, then the function a `ValidateAs<T>` calls.
%% One per distinct `T`, as the encoders are.
%% Rationale: compiler/features/F69-from-json.md.
expr({e_inst, L, 'FromJson', [TypeExpr], [Arg]}, C) ->
    Ty = bs_check:resolve(TypeExpr, maps:get(env, C)),
    {_Checks, _Jsons, _Texts, Table} = maps:get(validators, C),
    {call, L, {atom, L, text_name(maps:get(Ty, Table))}, [expr(Arg, C)]};

%% A qualified call is a remote call; the module atom is already the
%% full dotted path, so no name is built here. A reserved qualifier such
%% as `List` names no module: the call lowers to its row's OTP function
%% (`List.Sum(xs)` is `lists:sum(Xs)`), or to a function generated into
%% this module where the row has none, so no `List.beam` ships.
%% `bs_check:reserved_call/6` has already refused a shadowing collision.
%% Rationale: compiler/features/F62-standard-signature-table.md.
%% F64: a protocol call goes straight to the implementing record's export, or,
%% over a union of implementing records, through a `case` on the tag. The
%% subject is bound once; the other arguments are written in each branch and
%% evaluated in the one taken.
%% Rationale: compiler/features/F64-implements.md.
expr({e_qcall, L, _Mod, _Fn, As}, C)
  when is_map_key({map_get(file, C), L}, map_get(pcalls, C)) ->
    [Subject | Rest] = As,
    RestEs = [expr(A, C) || A <- Rest],
    Call = fun(M, F, S) -> {call, L, {remote, L, {atom, L, M}, {atom, L, F}}, [S | RestEs]} end,
    case note(pcalls, L, C) of
        [{_Tag, M, F}] ->
            Call(M, F, expr(Subject, C));
        Targets ->
            V = {var, L, wrapper_var("bs@pc", next_foreign_wrapper())},
            Tag = {call, L, {remote, L, {atom, L, erlang}, {atom, L, map_get}},
                   [{atom, L, 'Kind'}, V]},
            {'case', L, expr(Subject, C),
             [{clause, L, [V], [],
               [{'case', L, Tag,
                 [{clause, L, [{atom, L, T}], [], [Call(M, F, V)]}
                  || {T, M, F} <- Targets]}]}]}
    end;
expr({e_qcall, L, Mod, Fn, As}, C) ->
    case lists:member(Mod, bs_check:reserved_qualifiers()) of
        true ->
            Key = row_key(Mod, Fn, length(As), L, C),
            Es = [expr(A, C) || A <- As],
            case row_target(Key, C) of
                {TMod, TFn} ->
                    {call, L, {remote, L, {atom, L, TMod}, {atom, L, TFn}},
                     otp_args(Key, Es, L)};
                generated ->
                    {call, L, {atom, L, reserved_name(Key)}, Es}
            end;
        false -> remote(L, Mod, Fn, As, C)
    end;
expr({e_op, L, Op, A, B}, C)  -> {op, L, erl_op(Op, L, C), expr(A, C), expr(B, C)};
expr({e_float, L, F}, _C)     -> {float, L, F};
%% The BEAM's own unary minus, so `-x` over a float is `-0.0` at zero, which `0
%% - X` is not.
expr({e_neg, L, E}, C)        -> {op, L, '-', expr(E, C)};
expr({e_nil, L}, _C)          -> {nil, L};

%% A function as a value. The BEAM does the closure: a lambda is one
%% `fun` clause whose head is its parameters' patterns, an unread
%% parameter underscored as a clause's would be; a name is `fun
%% Name/Arity`, or the remote form for an imported one, at the arity the
%% checker fixed and handed over keyed by the token's position; a call
%% through a bound name is a call on the variable.
%% Rationale: compiler/features/F46-function-as-a-value.md.
expr({e_lambda, L, Params, Body}, C) ->
    Used = used_vars(Body, sets:new([{version, 2}])),
    {'fun', L, {clauses, [{clause, L, [pattern(P, Used) || P <- Params], [],
                           [expr(Body, C)]}]}};
expr({e_fname, L, Name, _}, C) ->
    case note(fnames, L, C) of
        {Name, Arity} ->
            {'fun', L, {function, emitted_name(Name, Arity, maps:get(behaviours, C, [])),
                        Arity}};
        {q, Mod0, Name, Arity} ->
            Mod = maps:get(Mod0, maps:get(qmods, C, #{}), Mod0),
            RName = maps:get({Mod, Name, Arity}, maps:get(remote_names, C, #{}), Name),
            {'fun', L, {function, {atom, L, Mod}, {atom, L, RName}, {integer, L, Arity}}}
    end;
expr({e_apply, L, V, As}, C) ->
    {call, L, {var, L, var_name(V)}, [expr(A, C) || A <- As]};

%% A record erases to a map carrying its minted `Kind` tag as ordinary data,
%% which is what lets a clause head dispatch on a union of records. The tag is
%% read from the resolved type, as `desugar/2` reads it for a pattern, so a
%% compiler-known record (`ValidationError`) carries its own tag rather than
%% one minted from this module. Unlike the pattern site this does not refuse:
%% the checker admits the construction syntax over an untagged map alias, and
%% that keeps the tag it always minted.
%% Rationale: compiler/features/F49-validation-error-record.md.
expr({e_record, L, Name, Fields}, C = #{module := Mod}) ->
    Tag = case record_tag({t_ref, Name}, C) of
              {ok, T} -> T;
              none    -> bs_check:qualified(Mod, Name)
          end,
    {map, L,
     [{map_field_assoc, L, {atom, L, 'Kind'}, {atom, L, Tag}}
      | [{map_field_assoc, L, key_lit(K, L), expr(E, C)} || {K, E} <- Fields]]};

%% F57: a brace with no type name is a plain map, with no `Kind`.
expr({e_map, L, Fields}, C) ->
    {map, L, [{map_field_assoc, L, key_lit(K, L), expr(E, C)} || {K, E} <- Fields]};

%% Exact updates reject missing keys with `badkey`; fields and tag stay fixed.
expr({e_with, L, Base, Fields}, C) ->
    {map, L, expr(Base, C),
     [{map_field_exact, L, key_lit(K, L), expr(E, C)} || {K, E} <- Fields]};

%% `map_get` is guard-safe, including for boundary tag tests.
expr({e_proj, L, V, Field}, C) ->
    case find_note(vprojs, L, C) of
        %% F60: the checker resolved this projection onto a view's position.
        {ok, Pos} ->
            {call, L, {remote, L, {atom, L, erlang}, {atom, L, element}},
             [{integer, L, Pos}, {var, L, var_name(V)}]};
        error ->
            {call, L, {remote, L, {atom, L, erlang}, {atom, L, map_get}},
             [{atom, L, Field}, {var, L, var_name(V)}]}
    end;
%% F86 (ticket 133). An assertion raises the term EUnit's own macro raises, so
%% every BEAM runner prints it: `assertEqual` for a `==` at the top, `assert`
%% for a `bool`, `assertException` for `raises`. The expression and pattern
%% texts are the B# source, filled in by `bs_lower:assert_texts/3`.
expr({e_assert, L, Form, Text}, C = #{module := Mod}) ->
    {ExprText, PatText} = case Text of none -> {"", ""}; T -> T end,
    {Line, _} = L,
    Info = [{module, {atom, L, Mod}}, {line, {integer, L, Line}},
            {expression, erl_parse:abstract(ExprText, [{location, L}])}],
    N = next_foreign_wrapper(),
    V = fun(P) -> {var, L, wrapper_var(P, N)} end,
    assertion(L, Form, Info, erl_parse:abstract(PatText, [{location, L}]), V, C);
%% `raise` uses the BEAM error class, not its non-local-return throw class.
expr({e_raise, L, Reason}, C) ->
    {call, L, {remote, L, {atom, L, erlang}, {atom, L, error}}, [expr(Reason, C)]};
%% Synthesised guard calls have no declaration and remain bare calls. The
%% return guard must wrap the exception wrapper: a wrong-shaped return must
%% crash outside the callee's failure channel. Caught failures pass it.
%% Rationale: compiler/features/F52-channelled-foreign-return-guard.md.
expr({e_foreign_call, L, Mod, Fn, As}, C) ->
    Call = {call, L, {remote, L, {atom, L, Mod}, {atom, L, Fn}},
            [expr(A, C) || A <- As]},
    case maps:find({Mod, Fn, length(As)}, maps:get(foreigns, C, #{})) of
        error                    -> Call;
        {ok, #{wrapped := true, ret := Ty}} ->
            return_guard(L, foreign_wrapper(L, Call), Ty);
        {ok, #{ret := Ty}} ->
            case maps:get(in_guard, C, false) of
                true  -> Call;
                false -> return_guard(L, Call, Ty)
            end
    end;
expr({e_list, L, Items, Rest}, C) ->
    lists:foldr(fun(E, Acc) -> {cons, L, expr(E, C), Acc} end,
                case Rest of
                    nil -> {nil, L};
                    R   -> expr(R, C)
                end,
                Items);

%% No fallback arm: the BEAM raises `case_clause` for an unmatched value.
expr({e_switch, L, Subject, Arms}, C) ->
    {'case', L, expr(Subject, C), [arm(A, C) || A <- Arms]};
%% The valve marker keeps checker warnings off arms chosen by `bs_lower`.
expr({e_valve, _, Switch}, C) ->
    expr(Switch, C);
%% One Erlang comprehension. A generator's `<-` skips an element its pattern
%% refuses, which is ticket 114 A2. The pattern lowers as an arm's does, and
%% its kind and relational tests become a filter straight after it, so they
%% skip too; each `when` is one filter, emitted as a guard is, so a guard BIF
%% stays bare and an `or` is not split into two filters.
%% Rationale: compiler/features/F65-comprehensions.md.
expr(E = {e_comp, L, Head, Quals}, C) ->
    Used = used_vars(E, sets:new([{version, 2}])),
    {lc, L, expr(Head, C), lists:append([qual(Q, Used, C) || Q <- Quals])}.

%% An Erlang generator binds every name in its pattern fresh, where a `case`
%% pattern matches a bound one. So `== n` becomes a fresh name and an `=:=`
%% filter, and each generator's lowered names are unique in the module, as
%% the foreign wrapper's are: generators share one scope.
qual({gen, L, P, Src}, Used, C) ->
    Prefix = "bs@g" ++ integer_to_list(next_generator()),
    %% `[false]` as for an arm: an element has no declared type, so a
    %% relational pattern always carries its integer kind test.
    {[P1], RelTests} = strip_rels([desugar(P, C)], [false], Prefix ++ "r"),
    {P2, {EqTests, _}} = fresh_eqvars(P1, {[], Prefix ++ "e"}),
    Tests = conjoin(RelTests ++ EqTests, none, L),
    Gen = {generate, L, pattern(P2, sets:union(Used, guard_vars(Tests))), expr(Src, C)},
    [Gen | filters(Tests, C)];
qual({filter, _, G}, _Used, C) ->
    filters(kind_tested({guard, G}, #{}), C).

filters(none, _C)          -> [];
filters({guard, Expr}, C)  -> [expr(Expr, C#{in_guard => true})].

fresh_eqvars({p_eqvar, L, V}, {Tests, Prefix}) ->
    Fresh = list_to_atom(Prefix ++ integer_to_list(length(Tests) + 1)),
    {{p_var, L, Fresh},
     {Tests ++ [{e_op, L, '==', {e_var, L, Fresh}, {e_var, L, V}}], Prefix}};
fresh_eqvars(T, Acc) when is_tuple(T) ->
    {Es, Acc1} = fresh_eqvars(tuple_to_list(T), Acc),
    {list_to_tuple(Es), Acc1};
fresh_eqvars(Xs, Acc) when is_list(Xs) ->
    lists:mapfoldl(fun fresh_eqvars/2, Acc, Xs);
fresh_eqvars(X, Acc) ->
    {X, Acc}.

%%% --- The foreign wrapper ---
%%%
%%% Catch all three exception classes, including a dead callee's `exit`. Exit
%%% signals are not catchable; supervisor shutdown is not swallowed. Catch
%%% variables must be unique per module to avoid unsafe-variable errors in
%%% repeated or nested tries. `bs@` cannot occur in an author binding.
%%% Rationale: compiler/features/F19-foreign-try-wrapper.md.

-define(WRAPPER_SEQ, {bs_emit, foreign_wrapper_seq}).
%% F65: a comprehension's generators share one Erlang scope, so the names each
%% one's pattern lowers to are numbered per module, reset with the wrappers'.
-define(GENERATOR_SEQ, {bs_emit, generator_seq}).

reset_foreign_wrappers() -> put(?WRAPPER_SEQ, 0), put(?GENERATOR_SEQ, 0), ok.

next_generator() ->
    N = case get(?GENERATOR_SEQ) of undefined -> 0; Seq -> Seq end,
    put(?GENERATOR_SEQ, N + 1),
    N.

%% The names a written pattern reads rather than binds, anywhere in it: a
%% `== name` pin, and a binary segment sized by a name. Each is a use of the
%% name, so whatever binds it, a head, a `var` or an earlier position, must
%% not lower it to an unused `_Name`; were it to, the read would bind afresh
%% and match anything.
pattern_reads({p_eqvar, _, V})     -> [V];
pattern_reads({sized_by, V})       -> [V];
pattern_reads(T) when is_tuple(T)  -> pattern_reads(tuple_to_list(T));
pattern_reads(Xs) when is_list(Xs) -> lists:append([pattern_reads(X) || X <- Xs]);
pattern_reads(_)                   -> [].

next_foreign_wrapper() ->
    N = case get(?WRAPPER_SEQ) of undefined -> 0; Seq -> Seq end,
    put(?WRAPPER_SEQ, N + 1),
    N.

foreign_wrapper(L, Call) ->
    N = next_foreign_wrapper(),
    Class  = {var, L, wrapper_var("bs@fc", N)},
    Reason = {var, L, wrapper_var("bs@fr", N)},
    %% Preserve the exception class inside the result failure payload.
    {'try', L, [Call], [],
     [{clause, L, [{tuple, L, [Class, Reason, {var, L, '_'}]}], [],
       [{tuple, L, [{atom, L, error}, {tuple, L, [Class, Reason]}]}]}],
     []}.

wrapper_var(Prefix, N) -> list_to_atom(Prefix ++ integer_to_list(N)).

assertion(L, {eq, A, B, _}, Info, _Pat, V, C) ->
    Got = V("bs@ag"), Want = V("bs@aw"),
    {block, L,
     [{match, L, Got, expr(A, C)},
      {match, L, Want, expr(B, C)},
      {'case', L, {op, L, '=:=', Got, Want},
       [{clause, L, [{atom, L, true}], [], [{atom, L, ok}]},
        {clause, L, [{atom, L, false}], [],
         [assert_error(L, assertEqual, Info ++ [{expected, Want}, {value, Got}])]}]}]};
assertion(L, {bool, E}, Info, _Pat, V, C) ->
    Got = V("bs@ag"),
    {'case', L, expr(E, C),
     [{clause, L, [{atom, L, true}], [], [{atom, L, ok}]},
      {clause, L, [Got], [],
       [assert_error(L, assert, Info ++ [{expected, {atom, L, true}}, {value, Got}])]}]};
%% An exception raised in a `try`'s `of` clause is not caught by its own
%% `catch`, so the failure for a call that returned leaves the `try` whole.
%% The `try` is the body of a fun applied at once: the names its pattern binds
%% are the assert's own, where a bare `try` would export them as unsafe and a
%% second assert binding the same name would not compile. A fun still sees
%% the names bound before it, which is what a `== n` pin compares against.
assertion(L, {raises, _, _, _} = Form, Info, PatText, V, C) ->
    {call, L, {'fun', L, {clauses, [{clause, L, [], [],
                                     [raises(L, Form, Info, PatText, V, C)]}]}}, []}.

raises(L, {raises, E, P, _}, Info, PatText, V, C) ->
    Got = V("bs@ag"),
    Class = V("bs@ac"), Reason = V("bs@ar"), Stack = V("bs@as"),
    Info1 = Info ++ [{pattern, PatText}],
    {[P1], RelTests} = strip_rels([desugar(P, C)], [false]),
    Guard = conjoin(RelTests, kind_tested(none, #{}), L),
    Read = lists:foldl(fun sets:add_element/2, guard_vars(Guard), pattern_reads(P)),
    Expected = {clause, L, [{tuple, L, [{atom, L, error}, pattern(P1, Read),
                                        {var, L, '_'}]}],
                guard(Guard, C), [{atom, L, ok}]},
    Other = {clause, L, [{tuple, L, [Class, Reason, Stack]}], [],
             [assert_error(L, assertException,
                           Info1 ++ [{unexpected_exception, {tuple, L, [Class, Reason, Stack]}}])]},
    {'try', L, [expr(E, C)],
     [{clause, L, [Got], [],
       [assert_error(L, assertException, Info1 ++ [{unexpected_success, Got}])]}],
     [Expected, Other], []}.

assert_error(L, Kind, Pairs) ->
    Info = lists:foldr(fun({K, F}, Acc) -> {cons, L, {tuple, L, [{atom, L, K}, F]}, Acc} end,
                       {nil, L}, Pairs),
    {call, L, {remote, L, {atom, L, erlang}, {atom, L, error}},
     [{tuple, L, [{atom, L, Kind}, Info]}]}.

%%% --- Foreign return guards ---
%%%
%%% Declarations admit only types decidable by a fixed BEAM guard sequence.
%%% Unsupported types must raise here, never silently lose an alternative. No
%%% fallback arm: refusal raises the BEAM's `{case_clause, Value}`. Fixed
%%% fields require presence and value, not an exact map size. The wrapper
%%% counter gives each binding a module-wide unique name: a single-clause
%%% `case` exports its variables, so reuse would match them.
%%% Rationale: compiler/features/F42-foreign-return-guard.md.

return_guard(L, Call, Ty) ->
    case bs_types:is_subtype(bs_types:term(), Ty) of
        true  -> Call;
        false ->
            N = next_foreign_wrapper(),
            V = {var, L, wrapper_var("bs@rv", N)},
            {'case', L, Call, [{clause, L, [V], [[type_test(V, Ty, L)]], [V]}]}
    end.

%% An uninhabited type emits `false`; an empty guard would accept it.
type_test(_V, #{mu := _} = Ty, _L) ->
    erlang:error({foreign_return_guard, recursive, bs_types:rec_name(Ty)});
type_test(_V, #{recvar := _} = Ty, _L) ->
    erlang:error({foreign_return_guard, recursive, bs_types:rec_name(Ty)});
%% Declarations reject arrows: `is_function/2` checks arity, not types.
type_test(_V, #{funs := Fs}, _L) when Fs =/= [] ->
    erlang:error({foreign_return_guard, arrow});
type_test(V, #{atoms := As, ints := Is, floats := Fl, tuples := Ts, lists := Ls,
               maps := Ms, bins := Bs, opaques := Os}, L) ->
    any_of(atom_tests(V, As, L) ++ int_tests(V, Is, L) ++ float_tests(V, Fl, L)
           ++ tuple_tests(V, Ts, L) ++ list_tests(V, Ls, L) ++ map_tests(V, Ms, L)
           ++ bin_tests(V, Bs, L) ++ opaque_tests(V, Os, L),
           L).

%% F60: one guard per kind.
opaque_tests(V, Os, L) -> [bif(opaque_bif(O), [V], L) || O <- Os].

opaque_bif(pid)       -> is_pid;
opaque_bif(port)      -> is_port;
opaque_bif(reference) -> is_reference.

float_tests(_V, {finite, []}, _L) -> [];
float_tests(V, {finite, Fs}, L)   -> [same(V, float_form(L, F), L) || F <- Fs];
float_tests(V, {cofinite, Xs}, L) ->
    [all_of([bif(is_float, [V], L) | [differs(V, float_form(L, X), L) || X <- Xs]], L)].

atom_tests(_V, {finite, []}, _L) -> [];
atom_tests(V, {finite, As}, L)   -> [same(V, {atom, L, A}, L) || A <- As];
atom_tests(V, {cofinite, Xs}, L) ->
    [all_of([bif(is_atom, [V], L) | [differs(V, {atom, L, X}, L) || X <- Xs]], L)].

int_tests(_V, [], _L) -> [];
int_tests(V, Rs, L)   -> [all_of([bif(is_integer, [V], L) | int_bounds(V, R, L)], L) || R <- Rs].

int_bounds(V, {Lo, Hi}, L) ->
    [{op, L, '>=', V, {integer, L, Lo}} || Lo =/= neg_inf] ++
    [{op, L, '=<', V, {integer, L, Hi}} || Hi =/= pos_inf].

tuple_tests(V, top, L)      -> [bif(is_tuple, [V], L)];
tuple_tests(_V, [], _L)     -> [];
tuple_tests(V, Products, L) ->
    [all_of([bif(is_tuple, [V], L),
             same(bif(tuple_size, [V], L), {integer, L, length(Ms)}, L)
             | [type_test(bif(element, [{integer, L, I}, V], L), T, L)
                || {I, T} <- lists:zip(lists:seq(1, length(Ms)), Ms),
                   not is_term(T)]], L)
     || Ms <- Products].

%% An admitted open tail has element type `term`; `is_list` suffices for it.
list_tests(_V, [], _L)  -> [];
list_tests(V, Spines, L) -> [spine_test(V, S, L) || S <- Spines].

spine_test(V, {[], closed}, L)     -> same(V, {nil, L}, L);
spine_test(V, {[], {open, _}}, L)  -> bif(is_list, [V], L);
spine_test(V, {Prefix, Rest}, L)   ->
    {Tests, Cur} =
        lists:foldl(
          fun(T, {Acc, C}) ->
                  Here = [differs(C, {nil, L}, L)]
                      ++ [type_test(bif(hd, [C], L), T, L) || not is_term(T)],
                  {Acc ++ Here, bif(tl, [C], L)}
          end, {[bif(is_list, [V], L)], V}, Prefix),
    all_of(Tests ++ [same(Cur, {nil, L}, L) || Rest =:= closed], L).

map_tests(V, top, L)      -> [bif(is_map, [V], L)];
map_tests(_V, [], _L)     -> [];
map_tests(V, Members, L)  -> [member_test(V, M, L) || M <- Members].

%% Narrower domain maps require a walk and are rejected at declaration.
member_test(V, {dom, K, Val}, L) ->
    case is_term(K) andalso is_term(Val) of
        true  -> bif(is_map, [V], L);
        false -> erlang:error({foreign_return_guard, domain_map})
    end;
%% Check field presence and value, never count. `term` still needs presence; a
%% narrower field's `map_get` fails the guard on absence.
member_test(V, {_Kind, Fields}, L) ->
    all_of([bif(is_map, [V], L)
            | [case is_term(T) of
                   true  -> bif(is_map_key, [key_lit(K, L), V], L);
                   false -> type_test(bif(map_get, [key_lit(K, L), V], L), T, L)
               end || {K, T} <- lists:sort(maps:to_list(Fields))]], L).

%% A guard cannot decide UTF-8 validity; declarations reject `string`.
bin_tests(_V, [], _L) -> [];
bin_tests(V, Bs, L) ->
    case lists:sort(Bs) of
        [other, utf8] -> [bif(is_binary, [V], L)];
        %% F68: a literal is decided by equality.
        [{finite, Strs}] -> [{op, L, '=:=', V, key_lit(S, L)} || S <- Strs];
        _             -> erlang:error({foreign_return_guard, string})
    end.

is_term(#{mu := _})     -> false;
is_term(#{recvar := _}) -> false;
is_term(any)            -> true;
is_term(none)           -> false;
is_term(T)              -> bs_types:is_subtype(bs_types:term(), T).

%% Remote guard BIF calls cannot be shadowed by local functions.
bif(F, Args, L) -> {call, L, {remote, L, {atom, L, erlang}, {atom, L, F}}, Args}.

%% F66: one segment of a template's binary.
interp_segment({text, Bytes}, L, _C) ->
    text_segment(L, Bytes);
interp_segment({hole, L, E}, _L, C) ->
    V = expr(E, C),
    %% Every hole the checker passed has a note; a missing one is a compiler
    %% fault, and printing it as a `string` would build a `badarg` crash.
    Printed = case note(iholes, L, C) of
                  string -> V;
                  int    -> bif(integer_to_binary, [V], L);
                  float  -> bif(float_to_binary, [V, {cons, L, {atom, L, short}, {nil, L}}], L);
                  atom   -> bif(atom_to_binary, [V], L)
              end,
    {bin_element, L, Printed, default, [binary]}.

text_segment(L, Bytes) -> {bin_element, L, {string, L, Bytes}, default, default}.

%% F58: a field key is an atom for a name and a binary for a string key, and
%% the abstract format spells the two differently.
key_lit(K, L) when is_atom(K) -> {atom, L, K};
key_lit(K, L) when is_binary(K) ->
    {bin, L, [{bin_element, L, {string, L, binary_to_list(K)}, default, default}]}.

%% A validation path names a field `.Name`, and a string key the way F43 names
%% a map entry, `["key"]`, spelled by `bs_types:key_str/1` as the checker's
%% paths are. The path is a binary, so the text goes in as UTF-8 bytes.
field_seg(K) when is_atom(K)   -> [$. | atom_to_list(K)];
field_seg(K) when is_binary(K) ->
    "[" ++ binary_to_list(unicode:characters_to_binary(bs_types:key_str(K))) ++ "]".

same(A, B, L)    -> {op, L, '=:=', A, B}.
differs(A, B, L) -> {op, L, '=/=', A, B}.

any_of([], L)       -> {atom, L, false};
any_of([E], _L)     -> E;
any_of([E | Es], L) -> {op, L, 'orelse', E, any_of(Es, L)}.

all_of([], L)       -> {atom, L, true};
all_of([E], _L)     -> E;
all_of([E | Es], L) -> {op, L, 'andalso', E, all_of(Es, L)}.

%% Arms bypass `clause/4`, so desugaring and relational lowering happen here.
%% `pattern/2` accepts neither `p_rec` nor `p_rel`.
arm({arm, L, P, Guard, Body}, C) ->
    %% Subjects have no declared parameter type; always emit the integer kind
    %% test so relational arms cannot accept atoms.
    {[P1], RelTests} = strip_rels([desugar(P, C)], [false]),
    Guard1 = conjoin(RelTests, kind_tested(Guard, #{}), L),
    %% As `clause/4` does: a pin or a segment size reads a name, and
    %% `used_vars/2` looks only at the body and guard, so without this the
    %% binder of `(a, == a)` lowered to `_A` and the pin bound afresh.
    Read = pattern_reads(P),
    Used = lists:foldl(fun sets:add_element/2, used_vars(Body, guard_vars(Guard1)), Read),
    Outer = [var_name(V) || V <- Read, not lists:member(V, bs_check:pattern_vars(P))],
    own_names({clause, L, [pattern(P1, Used)], guard(Guard1, C), [expr(Body, C)]}, Outer).

%% F7: an arm's names are readable in that arm and nowhere else. An Erlang
%% `case` exports what its clauses bind, so a second switch binding the same
%% name, or a later `var` taking it, would read it as an equality test and
%% fail to match; and the names the emitter mints for an arm's tests would
%% collide the same way. So every name the arm's pattern binds, written or
%% minted, takes a suffix unique in the module, in the pattern, the guard and
%% the body alike. A name the pattern reads without binding, a `== n` pin or
%% a segment's size, names a value from outside the switch and keeps its name.
%% The checker refuses an arm that rebinds a name in scope, so no renamed name
%% was meant to reach outside.
own_names({clause, _, [Pat], _, _} = Clause, Outer) ->
    Suffix = "@a" ++ integer_to_list(next_generator()),
    Renames = maps:from_list([{N, list_to_atom(atom_to_list(N) ++ Suffix)}
                              || N <- lists:usort(erl_vars(Pat)),
                                 N =/= '_', not lists:member(N, Outer)]),
    rename_vars(Clause, Renames).

erl_vars({var, _, N})         -> [N];
erl_vars(T) when is_tuple(T)  -> erl_vars(tuple_to_list(T));
erl_vars(Xs) when is_list(Xs) -> lists:append([erl_vars(X) || X <- Xs]);
erl_vars(_)                   -> [].

rename_vars({var, L, N}, R)         -> {var, L, maps:get(N, R, N)};
rename_vars(T, R) when is_tuple(T)  -> list_to_tuple(rename_vars(tuple_to_list(T), R));
rename_vars(Xs, R) when is_list(Xs) -> [rename_vars(X, R) || X <- Xs];
rename_vars(X, _R)                  -> X.

%% Exact equality agrees with clause heads and `maps:get`; Erlang's `==`
%% coerces values but not map keys.
erl_op('==') -> '=:=';
erl_op('!=') -> '=/=';
erl_op('<=') -> '=<';                            % Erlang spells it the other way round
%% Boolean operators must short-circuit in expression position.
erl_op('and') -> 'andalso';
erl_op('or')  -> 'orelse';
%% Integer division uses `div`; `rem` takes the dividend's sign.
erl_op('/')  -> 'div';
erl_op('%')  -> 'rem';
erl_op(Op)   -> Op.                              % + - * < > >=

%% Only checker-marked float pairs use `/`. Unmarked sites use `div`, so a
%% missing mark raises `badarith` on floats instead of returning a float.
erl_op('/', L, C) ->
    case find_note(fdivs, L, C) of
        {ok, float} -> '/';
        error       -> 'div'
    end;
erl_op(Op, _L, _C) -> erl_op(Op).

%%% ---------------------------------------------------------------------------
%%% Specs
%%% ---------------------------------------------------------------------------

spec_attr(F, Env0, Behaviours) ->
    Params = element(5, F),
    Ret = element(4, F),
    Env = fn_env(F, Env0),
    ArgTypes = [spec_type(bs_check_resolve(T, Env)) || {param, T, _} <- Params],
    RetType = spec_type(bs_check_resolve(Ret, Env)),
    {attribute, ?A, spec,
     {{name(F, Behaviours), length(Params)},
      [{type, ?A, 'fun', [{type, ?A, product, ArgTypes}, RetType]}]}}.

%% Use the checker's resolver to keep record tags consistent.
bs_check_resolve(T, Env) -> bs_check:resolve(T, Env).

%% The checker erases signature variables to `term` (`any()` in specs). `tvars`
%% is the last field of `#fn`, at tuple element 8.
fn_env(F, Env) -> bs_check:erased_env(element(8, F), Env).

%% Recursive references use named types; inlining would not terminate.
%% `rec_type_attrs/2` declares each body once.
spec_type(#{mu := N})     -> {user_type, ?A, N, []};
spec_type(#{recvar := N}) -> {user_type, ?A, N, []};
spec_type(Ty) ->
    case parts(Ty) of
        []  -> {type, ?A, none, []};
        [P] -> P;
        Ps  -> {type, ?A, union, Ps}
    end.

%% Collect binders separately so `spec_type/1` remains a pure conversion.
rec_type_attrs(Fns, Env) ->
    Binders = lists:foldl(fun collect_mu/2, #{}, signature_types(Fns, Env)),
    [{attribute, ?A, type, {N, spec_type(Body), []}}
     || {N, Body} <- lists:sort(maps:to_list(Binders))].

%%% --- Type-position atoms ---
%%%
%%% The exported literal interns type-only atoms when the module loads, so
%%% `ToExistingAtom` works in a VM that never compiled it. Emit it even empty.
%%% Include resolved signatures and declarations, excluding alias variables.
%%% `bs@` cannot occur in author identifiers; the runner and REPL hide it.
%%% Rationale: compiler/features/F55-type-atoms-in-the-chunk.md.

type_atoms_name() -> 'bs@type_atoms'.

%% Type attributes and atom interning share this resolved signature walk.
signature_types(Fns, Env) ->
    lists:append(
      [begin
           E = fn_env(F, Env),
           [bs_check_resolve(T, E) || {param, T, _} <- element(5, F)]
               ++ [bs_check_resolve(element(4, F), E)]
       end || F <- Fns]).

%% Declared aliases hold their variables in a part of their own, never among
%% the atoms, so every atom collected is a literal to intern.
type_atoms_form(Fns, Env, Declared) ->
    Tys = signature_types(Fns, Env) ++ Declared,
    {Atoms, _Seen} = lists:foldl(fun collect_atoms/2, {[], #{}}, Tys),
    {function, ?A, type_atoms_name(), 0,
     [{clause, ?A, [], [], [atom_list(lists:usort(Atoms))]}]}.

%% Walk each binder once and stop at `recvar`. Include cofinite exclusions and
%% map field names: `components/1` yields field types, not their names.
collect_atoms(#{mu := N, body := B}, {Acc, Seen}) ->
    case maps:is_key(N, Seen) of
        true  -> {Acc, Seen};
        false -> collect_atoms(B, {Acc, Seen#{N => true}})
    end;
collect_atoms(#{recvar := _}, State) -> State;
collect_atoms(Ty = #{atoms := Part, maps := Ms}, {Acc, Seen}) ->
    {_, Named} = Part,
    Keys = case Ms of
               top -> [];
               _   -> lists:append([maps:keys(F) || {K, F} <- Ms, K =/= dom])
           end,
    lists:foldl(fun collect_atoms/2, {Named ++ Keys ++ Acc, Seen},
                bs_types:components(Ty)).

atom_list([])       -> {nil, ?A};
atom_list([A | As]) -> {cons, ?A, {atom, ?A, A}, atom_list(As)}.

%% Skipping collected binders and `recvar` terminates recursive walks.
collect_mu(#{mu := N, body := B}, Acc) ->
    case maps:is_key(N, Acc) of
        true  -> Acc;
        false -> lists:foldl(fun collect_mu/2, Acc#{N => B}, bs_types:components(B))
    end;
collect_mu(#{recvar := _}, Acc) -> Acc;
collect_mu(Ty, Acc) ->
    lists:foldl(fun collect_mu/2, Acc, bs_types:components(Ty)).

parts(Ty = #{atoms := As, ints := Is, floats := Fl, tuples := Ts, maps := Ms,
             bins := Bs, opaques := Os, funs := Fs}) ->
    atom_parts(As) ++ [int_part(R) || R <- Is] ++ float_parts(Fl) ++ tuple_parts(Ts)
        ++ list_parts(Ty) ++ map_parts(Ms) ++ bin_parts(Bs)
        ++ [{type, ?A, O, []} || O <- Os] ++ fun_parts(Fs).

%% Erlang types have no float literals; inhabited parts widen to `float()`.
float_parts({finite, []}) -> [];
float_parts(_)            -> [{type, ?A, float, []}].

fun_parts(top) -> [{type, ?A, 'fun', []}];
fun_parts(Fs)  ->
    [{type, ?A, 'fun', [{type, ?A, product, [spec_type(D) || D <- Ds]}, spec_type(C)]}
     || {Ds, C} <- Fs].

%% Erlang types have no UTF-8 refinement; only specs widen to `binary()`. The
%% checker keeps strings and other binaries distinct.
bin_parts([])  -> [];
bin_parts(_)   -> [{type, ?A, binary, []}].

map_parts(top) -> [{type, ?A, map, any}];
map_parts(Members) -> [map_part(M) || M <- Members].

map_part({dom, K, V}) ->
    {type, ?A, map, [{type, ?A, map_field_assoc, [spec_type(K), spec_type(V)]}]};
%% F58: Erlang's type language has no singleton binary, so string keys widen
%% to one `binary() => any()` entry; the name keys stay exact.
map_part({Kind, Fields}) ->
    Exact = [{type, ?A, map_field_exact, [{atom, ?A, K}, spec_type(V)]}
             || {K, V} <- lists:sort(maps:to_list(Fields)), is_atom(K)],
    Strings = case lists:any(fun is_binary/1, maps:keys(Fields)) of
                  true  -> [{type, ?A, map_field_assoc,
                             [{type, ?A, binary, []}, {type, ?A, any, []}]}];
                  false -> []
              end,
    Rest = case Kind of
               closed -> [];
               open   -> [{type, ?A, map_field_assoc,
                           [{type, ?A, any, []}, {type, ?A, any, []}]}]
           end,
    {type, ?A, map, Exact ++ Strings ++ Rest}.

tuple_parts(top) -> [{type, ?A, tuple, any}];
tuple_parts(Ps)  -> [tuple_part(P) || P <- Ps].

%% Erlang has no fixed-length list type, so specs widen the spine. `bs_check`
%% decides exhaustiveness before this widening.
list_parts(Ty) ->
    case {bs_types:has_nil(Ty), bs_types:has_cons(Ty)} of
        {false, false} -> [];
        {true, false}  -> [{type, ?A, nil, []}];
        {Nil, true} ->
            Elem = bs_types:list_elem(Ty),
            Arg = case bs_types:is_subtype(bs_types:term(), Elem) of
                      true  -> {type, ?A, any, []};
                      false -> spec_type(Elem)
                  end,
            case Nil of
                true  -> [{type, ?A, list, [Arg]}];
                false -> [{type, ?A, nonempty_list, [Arg]}]
            end
    end.

atom_parts({finite, L})    -> [{atom, ?A, A} || A <- L];
atom_parts({cofinite, _})  -> [{type, ?A, atom, []}].   % widened: the exclusion is lost

int_part({neg_inf, pos_inf}) -> {type, ?A, integer, []};
int_part({Lo, Hi}) when is_integer(Lo), is_integer(Hi) ->
    {type, ?A, range, [{integer, ?A, Lo}, {integer, ?A, Hi}]};
int_part({neg_inf, Hi}) when is_integer(Hi), Hi < 0 -> {type, ?A, neg_integer, []};
int_part({0, pos_inf})  -> {type, ?A, non_neg_integer, []};
int_part({1, pos_inf})  -> {type, ?A, pos_integer, []};
int_part(_)             -> {type, ?A, integer, []}.     % widened: no Erlang spelling

tuple_part(Components) ->
    {type, ?A, tuple, [spec_type(C) || C <- Components]}.

%%% --- Deep validation ---
%%%
%%% Validation runs only at explicit calls; traversal cost depends on input.
%%% Each resolved type shares one generated function with no runtime type
%%% argument. Register recursive types before walking their children; recursive
%%% occurrences call the registered function. Internals return `{ok, V} |
%%% {error, ValidationError}` so accepted values shaped like errors remain
%%% distinguishable from failures. Only the root wrapper converts to the
%%% language's untagged `T | (:error, E)`.
%%% Rationale: compiler/features/F18-validate-as.md.

-define(VV, {var, ?A, 'Bs@v'}).                 % the term under test
-define(VP, {var, ?A, 'Bs@p'}).                 % the path so far, reversed

%% Validators are shared by resolved type, including subtypes. `ToJson` must
%% validate exact field sets before encoding, but only a `ValidateAs` or
%% `FromJson` root gets a wrapper returning the untagged language result.
validator_table(Fns, Env) ->
    Nodes = inst_nodes(Fns),
    Texts = lists:usort([bs_check:resolve(TE, Env)
                         || {e_inst, _, 'FromJson', [TE], [_]} <- Nodes]),
    Checks = lists:usort([bs_check:resolve(TE, Env)
                          || {e_inst, _, 'ValidateAs', [TE], [_]} <- Nodes]),
    Jsons = lists:usort([bs_check:resolve(TE, Env)
                         || {e_inst, _, 'ToJson', [TE], [_]} <- Nodes]),
    {Checks, Jsons, Texts, close_over(lists:usort(Texts ++ Checks) ++ Jsons, #{})}.

%% Obligations can occur anywhere in an expression; walk all term children.
inst_nodes(T) when is_tuple(T) ->
    Here = case T of
               {e_inst, _, 'ValidateAs', [_], [_]} -> [T];
               {e_inst, _, 'ToJson', [_], [_]}     -> [T];
               {e_inst, _, 'FromJson', [_], [_]}   -> [T];
               _                                   -> []
           end,
    Here ++ inst_nodes(tuple_to_list(T));
inst_nodes(L) when is_list(L) -> lists:append([inst_nodes(E) || E <- L]);
inst_nodes(_)                 -> [].

close_over([], Acc) -> Acc;
close_over([Ty | Rest], Acc) ->
    case maps:is_key(Ty, Acc) of
        true  -> close_over(Rest, Acc);
        false ->
            Name = list_to_atom("bs@validate@" ++ integer_to_list(maps:size(Acc) + 1)),
            close_over(children(Ty) ++ Rest, Acc#{Ty => Name})
    end.

%% Include every descended child and each ambiguous candidate. Recursive
%% binders are already registered before their unfolded children are visited.
children(#{mu := _} = Ty) -> children(bs_types:unfold(Ty));
children(Ty) ->
    #{tuples := Ts, maps := Ms} = Ty,
    tuple_children(Ts) ++ list_children(Ty) ++ map_children(Ms).

tuple_children(top) -> [];
tuple_children(Products) ->
    lists:append([case Case of
                      {one, Fixed, P} -> [C || {I, C} <- indexed(P),
                                               I =/= Fixed, checked(C)];
                      {alts, Ps}      -> [bs_types:tuple(P) || P <- Ps]
                  end || Case <- tuple_cases(Products)]).

list_children(Ty) ->
    Elem = bs_types:list_elem(Ty),
    case bs_types:is_none(Elem) of
        true  -> [];
        false -> [Elem || checked(Elem)]
    end.

map_children(top) -> [];
map_children(Members) ->
    lists:append([case Case of
                      %% Domain walks need both key and value validators.
                      {one, none, {dom, K, V}} -> [T || T <- [K, V], checked(T)];
                      %% Match `map_case/4`'s sorted field order so generated
                      %% function numbering is deterministic.
                      {one, Fixed, {_, Fs}} -> [maps:get(K, Fs)
                                                || K <- lists:sort(maps:keys(Fs)),
                                                   K =/= Fixed,
                                                   checked(maps:get(K, Fs))];
                      {alts, Ms}            -> [member_ty(M) || M <- Ms];
                      {any, Ms}             -> [member_ty(M) || M <- Ms];
                      {lit, _Key, Tagged}   -> [member_ty(M) || {_Strs, M} <- Tagged]
                  end || Case <- map_cases(Members)]).

map_key({Kind, Fs})     -> {Kind, lists:sort(maps:keys(Fs))}.
member_ty({closed, Fs}) -> bs_types:map_closed(Fs);
member_ty({open, Fs})   -> bs_types:map_open(Fs);
member_ty({dom, K, V})  -> bs_types:map_dom(K, V).

%%% --- Unambiguous descent ---
%%%
%%% Worklists and clause builders must share the same decomposition to avoid
%%% missing or unused validators. `one` fixes a literal discriminant; `alts`
%%% keeps blame at this node because shape cannot choose a candidate.

tuple_cases(Products) ->
    lists:append([arity_case(G)
                  || {_, G} <- group_by(fun erlang:length/1, Products)]).

arity_case([P]) -> [{one, none, P}];
arity_case(Ps) ->
    Slots = lists:seq(1, length(hd(Ps))),
    case discriminator(fun(I, P) -> lists:nth(I, P) end, Slots, Ps) of
        none        -> [{alts, Ps}];
        {I, Tagged} -> [{one, I, P} || {_A, P} <- Tagged]
    end.

%% Partition 3-tuple domains before field-set helpers, which read 2-tuples.
%% Records and domains are disjoint on `Kind`. Untagged brace maps beside
%% domains use alternatives with blame at this node: keys alone cannot pick a
%% candidate, even when key types would distinguish the members.
%%
%% Ahead of all of that, `lit`: members that agree on one key holding string
%% literals, no literal in two of them, are told apart by that key's value and
%% by nothing else. Each is validated by its own validator, so what is wrong
%% inside the member the key names is blamed inside it (ticket 78 Q19).
map_cases(Members) ->
    case literal_tag(Members) of
        {Key, Tagged} -> [{lit, Key, Tagged}];
        none          -> shape_cases(Members)
    end.

%% The first key, in key order, that every member has, holds nothing but
%% string literals in each, and shares no literal between two. A `map<K, V>`
%% member has no keys to agree on, and a record already has its tag: `Kind`
%% tells records apart, below, and is asked about first (F70).
literal_tag(Members) when length(Members) < 2 -> none;
literal_tag(Members) ->
    case lists:all(fun({dom, _, _}) -> false;
                      ({_, Fs})     -> not maps:is_key('Kind', Fs)
                   end, Members) of
        false -> none;
        true  ->
            Common = lists:foldl(fun({_, Fs}, Acc) -> [K || K <- Acc, maps:is_key(K, Fs)] end,
                                 lists:sort(maps:keys(element(2, hd(Members)))), tl(Members)),
            literal_tag(Common, Members)
    end.

literal_tag([], _Members) -> none;
literal_tag([K | Rest], Members) ->
    PerMember = [bs_types:only_str_lits(maps:get(K, Fs)) || {_, Fs} <- Members],
    Every = lists:append([Strs || Strs <- PerMember, Strs =/= none]),
    case not lists:member(none, PerMember)
         andalso length(lists:usort(Every)) =:= length(Every) of
        true  -> {K, lists:zip(PerMember, Members)};
        false -> literal_tag(Rest, Members)
    end.

shape_cases(Members) ->
    {Doms, Named} = lists:partition(fun({dom, _, _}) -> true; (_) -> false end,
                                    Members),
    %% Closed members must precede open ones: an open pattern would shadow
    %% them, while the closed `map_size` guard rejects wider maps.
    Ordered = [M || M = {closed, _} <- Named] ++ [M || M = {open, _} <- Named],
    %% A value can match an open member's shape and another member's at once,
    %% so no clause order picks the right one: those are tried in turn.
    Shared = [M || M <- Ordered, lists:any(fun(O) -> O =/= M andalso shared(M, O) end,
                                           Ordered)],
    Shaped = Ordered -- Shared,
    {Records, Bare} = lists:partition(fun({_, Fs}) -> maps:is_key('Kind', Fs) end,
                                      Shaped),
    case {Doms, Bare ++ Shared} of
        {[], []} -> named_cases(Shaped);
        %% With nothing shared, an `{any, []}` clause would catch every map
        %% and refuse it, ahead of the absent-key attempts (F61).
        {[], _}  -> named_cases(Shaped) ++ [{any, Shared} || Shared =/= []];
        {_, []}  -> named_cases(Records) ++ dom_cases(Doms);
        {_, _}   -> named_cases(Records) ++ [{any, Bare ++ Shared ++ Doms}]
    end.

%% Two members share a value when one is open and its keys all occur in the
%% other's (both open: the union of their keys is such a value). A distinct
%% atom field does not separate them here: these clauses match keys, not tags.
shared({closed, _}, {closed, _}) -> false;
shared({open, _}, {open, _})     -> true;
shared({open, A}, {closed, B})   -> lists:all(fun(K) -> maps:is_key(K, B) end, maps:keys(A));
shared({closed, A}, {open, B})   -> shared({open, B}, {closed, A}).

named_cases(Ordered) ->
    lists:append([shape_case(G) || {_, G} <- group_by(fun map_key/1, Ordered)]).

%% Domains overlap at least on the empty map. Declarations reject such unions;
%% internal types still use alternatives rather than shape dispatch.
dom_cases([D]) -> [{one, none, D}];
dom_cases(Ds)  -> [{any, Ds}].

shape_case([M]) -> [{one, none, M}];
shape_case(Ms = [{_, Fs} | _]) ->
    Keys = lists:sort(maps:keys(Fs)),
    case discriminator(fun(K, {_, F}) -> maps:get(K, F) end, Keys, Ms) of
        none        -> [{alts, Ms}];
        {K, Tagged} -> [{one, K, M} || {_A, M} <- Tagged]
    end.

%% A discriminant must be a distinct singleton atom in every candidate; missing
%% or repeated tags could select and blame the wrong candidate.
discriminator(_At, [], _Cs) -> none;
discriminator(At, [Slot | Rest], Cs) ->
    Atoms = [A || C <- Cs, {tag, A} <- [tag_of(At(Slot, C))]],
    case length(Atoms) =:= length(Cs) andalso
         length(lists:usort(Atoms)) =:= length(Atoms) of
        true  -> {Slot, lists:zip(Atoms, Cs)};
        false -> discriminator(At, Rest, Cs)
    end.

tag_of(Ty = #{atoms := {finite, [A]}}) ->
    case Ty =:= bs_types:atom_lit(A) of
        true  -> {tag, A};
        false -> none
    end;
tag_of(_) -> none.

%% `term` needs no validator; the checker rejects `ValidateAs<term>`.
checked(Ty) -> not bs_types:is_subtype(bs_types:term(), Ty).

validator_forms({Checks, Jsons, Texts, Table}) ->
    Ordered = lists:sort(fun({_, A}, {_, B}) -> A =< B end, maps:to_list(Table)),
    Conv = converting(Table),
    {Strict, StrictTable} = twin_table(Jsons, Conv, Table, fun strict_name/1),
    %% `FromJson` reaches a wire twin where an integer may be read as a float.
    Reading = reading(Table),
    {Wire, Twinned} = twin_table(Texts, Reading, Table, fun wire_name/1),
    WireTable = Twinned#{shared => Table},
    %% A shared validator is emitted only where something calls it: a root
    %% with no twin, a twin whose child has none, or a wire twin trying its
    %% alternatives or its fills as they are (`tries/2`, `fill_clause/3`). So
    %% one that can fill is
    %% emitted where `ValidateAs` or `FromJson` reaches it and not for
    %% `ToJson`, which reaches its strict twin instead.
    Rooted = lists:usort(Checks ++ (Texts -- Wire)),
    Shared = reach(Rooted ++ (Jsons -- Strict)
                   ++ [C || Twins <- [Strict, Wire], T <- Twins,
                            C <- children(T), not lists:member(C, Twins)]
                   ++ [C || T <- Wire, C <- tried(T)]
                   ++ [T || T <- Wire, fills_in_turn(T)],
                   maps:keys(Table), []),
    lists:append([validator_form(Ty, Name, Table, Conv)
                  || {Ty, Name} <- Ordered, lists:member(Ty, Shared)])
    ++ lists:append([validator_form(Ty, maps:get(Ty, StrictTable), StrictTable, [])
                     || {Ty, _} <- Ordered, lists:member(Ty, Strict)])
    ++ lists:append([validator_form(Ty, maps:get(Ty, WireTable), WireTable,
                                    lists:usort(Conv ++ Reading))
                     || {Ty, _} <- Ordered, lists:member(Ty, Wire)])
    ++ [root_form(maps:get(Ty, Table)) || Ty <- Rooted]
    ++ [root_form(maps:get(Ty, WireTable)) || Ty <- Texts, lists:member(Ty, Wire)]
    ++ [json_form(maps:get(Ty, Table), maps:get(Ty, StrictTable)) || Ty <- Jsons]
    ++ [text_form(maps:get(Ty, Table), maps:get(Ty, WireTable)) || Ty <- Texts]
    ++ [F || Texts =/= [], F <- decode_forms()]
    ++ [exact_form() || Wire =/= []]
    ++ [F || lists:any(fun({Ty, _}) -> exact_keyed(Ty) end, Ordered),
             F <- unknown_forms()]
    ++ [F || lists:any(fun({Ty, _}) ->
                               dom_walk(bs_types:unfold(Ty)) =/= none orelse exact_keyed(Ty)
                       end, Ordered),
             F <- key_forms()].

%% Only the root unwraps internal success. Keeping call sites variable-free
%% prevents collisions between validations in one expression.
root_form(Name) ->
    XV = {var, ?A, 'Bs@x'},
    VV = {var, ?A, 'Bs@ok'},
    EV = {var, ?A, 'Bs@er'},
    {function, ?A, root_name(Name), 1,
     [{clause, ?A, [XV], [],
       [{'case', ?A, {call, ?A, {atom, ?A, Name}, [XV, {nil, ?A}]},
         [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, VV]}], [], [VV]},
          {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
           [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}]}]}.

%% Validate before JSON encoding, including exact field sets and UTF-8. Invalid
%% values crash with `ValidationError` before reaching the wire.
json_form(Name, Validator) ->
    XV = {var, ?A, 'Bs@x'},
    EV = {var, ?A, 'Bs@er'},
    Encode = {call, ?A, {atom, ?A, iolist_to_binary},
              [{call, ?A, {remote, ?A, {atom, ?A, json}, {atom, ?A, encode}}, [XV]}]},
    Crash = {call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, error}},
             [{tuple, ?A, [{atom, ?A, to_json}, EV]}]},
    {function, ?A, json_name(Name), 1,
     [{clause, ?A, [XV], [],
       [{'case', ?A, {call, ?A, {atom, ?A, Validator}, [XV, {nil, ?A}]},
         [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, {var, ?A, '_'}]}], [], [Encode]},
          {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [], [Crash]}]}]}]}.

%% Decode, then validate. Text that is not JSON is a value, as a term outside
%% `T` is: a `ValidationError` at the top, expecting JSON. `Validator` is the
%% type's wire twin where it has one (F73).
text_form(Name, Validator) ->
    XV = {var, ?A, 'Bs@x'},
    VV = {var, ?A, 'Bs@v'},
    EV = {var, ?A, 'Bs@er'},
    {function, ?A, text_name(Name), 1,
     [{clause, ?A, [XV], [],
       [{'case', ?A, {call, ?A, {atom, ?A, decode_name()}, [XV]},
         [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, VV]}], [],
           [{call, ?A, {atom, ?A, root_name(Validator)}, [VV]}]},
          {clause, ?A, [EV], [], [EV]}]}]}]}.

%%% ---------------------------------------------------------------------------
%%% The decode under `FromJson` (F71)
%%%
%%% One per module that reads text. `json:decode/3` in place of `decode/1`,
%%% for the one callback that sees an object's pairs before they are a map:
%%% `decode/1` keeps one value of a repeated key and drops the other
%%% unvalidated, and which one differs between parsers. The callback is
%%% handed the pairs and not where their object sits, so a repeat is reported
%%% at the top, with the key in `Expected`.
%%%
%%% The decoder collects the pairs as `decode/1` does. When the object closes,
%%% a map smaller than its pairs held a repeat, and only then are the pairs
%%% walked for the key. Looking each key up as it arrived cost 1.26 times
%%% `decode/1` on a 442-byte reply and 2.7 times on one wide object; this
%%% measured the same as `decode/1`. Both were timed on this logic written
%%% by hand, not on the generated function.
%%%
%%% `decode/3` also hands back what it did not read, where `decode/1` refused
%%% it, so a remainder that is not JSON's whitespace is refused here.
%%% Rationale: compiler/features/F71-duplicate-key.md.
%%% ---------------------------------------------------------------------------

decode_name() -> 'bs@validate@decode'.
finish_name() -> 'bs@validate@finish'.
repeated_name() -> 'bs@validate@repeated'.
blank_name()  -> 'bs@validate@blank'.
repeat_tag()  -> 'bs@validate@repeat'.

%% An error no path leads to: the decoder's, at the top.
text_error(Expected, Reason) -> error_value({nil, ?A}, Expected, Reason).

decode_forms() ->
    XV = {var, ?A, 'Bs@x'},
    VV = {var, ?A, 'Bs@v'},
    KV = {var, ?A, 'Bs@k'},
    AV = {var, ?A, 'Bs@acc'},
    RV = {var, ?A, 'Bs@rest'},
    CV = {var, ?A, 'Bs@c'},
    PV = {var, ?A, 'Bs@pairs'},
    OV = {var, ?A, 'Bs@obj'},
    SV = {var, ?A, 'Bs@seen'},
    Any = {var, ?A, '_'},
    Remote = fun(M, F, Args) -> {call, ?A, {remote, ?A, {atom, ?A, M}, {atom, ?A, F}}, Args} end,
    Decoders =
        {map, ?A,
         [{map_field_assoc, ?A, {atom, ?A, object_finish},
           {'fun', ?A, {function, finish_name(), 2}}}]},
    NotJson = text_error(bin_str("JSON"), not_json),
    Once = {bin, ?A, [{bin_element, ?A, {string, ?A, "\""}, default, default},
                      {bin_element, ?A, KV, default, [binary]},
                      {bin_element, ?A, {string, ?A, "\" once"}, default, default}]},
    Raised = fun(Reason) -> {tuple, ?A, [{atom, ?A, error}, Reason, Any]} end,
    Space = [[{op, ?A, '=:=', CV, {integer, ?A, C}}] || C <- [$\s, $\t, $\n, $\r]],
    [{function, ?A, decode_name(), 1,
      [{clause, ?A, [XV], [],
        [{'try', ?A,
          [Remote(json, decode, [XV, {atom, ?A, ok}, Decoders])],
          [{clause, ?A, [{tuple, ?A, [VV, Any, RV]}], [],
            [{'case', ?A, {call, ?A, {atom, ?A, blank_name()}, [RV]},
              [{clause, ?A, [{atom, ?A, true}], [], [{tuple, ?A, [{atom, ?A, ok}, VV]}]},
               {clause, ?A, [{atom, ?A, false}], [], [NotJson]}]}]}],
          [{clause, ?A, [Raised({tuple, ?A, [{atom, ?A, repeat_tag()}, KV]})], [],
            [text_error(Once, duplicate_key)]},
           {clause, ?A, [Raised(Any)], [], [NotJson]}],
          []}]}]},
     %% The pairs arrive last first; `Bs@acc` is the decoder's own, handed back.
     {function, ?A, finish_name(), 2,
      [{clause, ?A, [PV, AV], [],
        [{match, ?A, OV, Remote(maps, from_list, [PV])},
         {'case', ?A, {op, ?A, '=:=', Remote(erlang, map_size, [OV]),
                       Remote(erlang, length, [PV])},
          [{clause, ?A, [{atom, ?A, true}], [], [{tuple, ?A, [OV, AV]}]},
           {clause, ?A, [{atom, ?A, false}], [],
            [Remote(erlang, error,
                    [{tuple, ?A,
                      [{atom, ?A, repeat_tag()},
                       {call, ?A, {atom, ?A, repeated_name()},
                        [Remote(lists, reverse, [PV]), {map, ?A, []}]}]}])]}]}]}]},
     %% The first key, in the order the text gave them, to arrive a second time.
     {function, ?A, repeated_name(), 2,
      [{clause, ?A, [{cons, ?A, {tuple, ?A, [KV, Any]}, RV}, SV], [],
        [{'case', ?A, Remote(maps, is_key, [KV, SV]),
          [{clause, ?A, [{atom, ?A, true}], [], [KV]},
           {clause, ?A, [{atom, ?A, false}], [],
            [{call, ?A, {atom, ?A, repeated_name()},
              [RV, Remote(maps, put, [KV, {atom, ?A, true}, SV])]}]}]}]}]},
     {function, ?A, blank_name(), 1,
      [{clause, ?A,
        [{bin, ?A, [{bin_element, ?A, CV, default, default},
                    {bin_element, ?A, RV, default, [binary]}]}],
        Space, [{call, ?A, {atom, ?A, blank_name()}, [RV]}]},
       {clause, ?A, [RV], [], [{op, ?A, '=:=', RV, {bin, ?A, []}}]}]}].

%% `ToJson` converts nothing, so its guard must not fill an absent option key.
%% A type that could fill gets a strict twin, emitted as validators were
%% before F61: no attempts, nothing rebuilt, calling strict twins where its
%% children could fill too and the shared validators where they cannot. So
%% an absent key under `ToJson` is blamed where it is missing, as before.
%% Rationale: compiler/features/F61-absent-option-key.md.
%%
%% `twin_table/4` is shared with F73's wire twins: the types in `Among`
%% that `Roots` reach through it, and the table with those renamed.
twin_table(Roots, Among, Table, Rename) ->
    Twins = reach([R || R <- Roots, lists:member(R, Among)], Among, []),
    {Twins, maps:map(fun(Ty, Name) ->
                             case lists:member(Ty, Twins) of
                                 true  -> Rename(Name);
                                 false -> Name
                             end
                     end, Table)}.

%% Every type reached from the first argument without leaving `Among`.
reach([], _Among, Seen) -> lists:reverse(Seen);
reach([Ty | Rest], Among, Seen) ->
    case lists:member(Ty, Seen) of
        true  -> reach(Rest, Among, Seen);
        false -> reach([C || C <- children(Ty), lists:member(C, Among)] ++ Rest,
                       Among, [Ty | Seen])
    end.

strict_name(Name) -> list_to_atom(atom_to_list(Name) ++ "@s").

%%% ---------------------------------------------------------------------------
%%% A float position reads a JSON integer (F73)
%%%
%%% Ticket 78 Q18. JSON has one number type and JavaScript writes `1.0` as
%%% `1`, so under `FromJson` an integer the type does not hold as an integer
%%% is read as the float equal to it, where the type holds that float. An
%%% integer no float equals is refused, expecting the type. `ValidateAs` and
%%% `ToJson` make no such conversion: in a term a program built, `1` is an
%%% `int` because the program said so.
%%%
%%% So a type that could read an integer this way, or holds one that could,
%%% gets a wire twin where `FromJson` reaches it, as F61's fills get a strict
%%% twin under `ToJson`. A twin returns its children's values, rebuilt.
%%% Rationale: compiler/features/F73-float-reads-integer.md.
%%% ---------------------------------------------------------------------------

wire_name(Name) -> list_to_atom(atom_to_list(Name) ++ "@w").
exact_name()    -> 'bs@validate@exact'.

%% Floats, and some integer left for one of them to be read from.
reads_integer(#{ints := Is, floats := Fl}) ->
    Fl =/= {finite, []} andalso Is =/= [{neg_inf, pos_inf}].

reading(Table) ->
    Tys = maps:keys(Table),
    grow(Tys, [Ty || Ty <- Tys, reads_integer(bs_types:unfold(Ty))]).

%% After the type's own `int` clauses, so an integer it holds stays one.
%% Only a wire twin's table carries `shared`, the table its twins were
%% renamed from.
read_clauses(#{shared := _}, Ty = #{floats := Fl}, Err) ->
    FV = {var, ?A, 'Bs@fl'},
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_integer, [?VV])]],
      [{'case', ?A, {call, ?A, {atom, ?A, exact_name()}, [?VV]},
        [{clause, ?A, [FV], float_guards(FV, Fl), [{tuple, ?A, [{atom, ?A, ok}, FV]}]},
         {clause, ?A, [{var, ?A, '_'}], [], [Err]}]}]}
     || reads_integer(Ty)];
read_clauses(_Table, _Ty, _Err) -> [].

%% The float equal to an integer, or `none`: `float/1` rounds to the nearest
%% and raises past the largest, and neither is the integer that was written.
exact_form() ->
    IV = {var, ?A, 'Bs@i'},
    FV = {var, ?A, 'Bs@fl'},
    Any = {var, ?A, '_'},
    {function, ?A, exact_name(), 1,
     [{clause, ?A, [IV], [],
       [{'try', ?A,
         [guard_call(float, [IV])],
         [{clause, ?A, [FV], [[{op, ?A, '=:=', guard_call(trunc, [FV]), IV}]], [FV]},
          {clause, ?A, [Any], [], [{atom, ?A, none}]}],
         [{clause, ?A, [{tuple, ?A, [{atom, ?A, error}, Any, Any]}], [],
           [{atom, ?A, none}]}],
         []}]}]}.

%%% --- Reserved qualifier operations ---
%%%
%%% A row with an OTP target is a remote call at the site; a `generated` row
%%% is a local function, one per row of the table, independent of element
%%% type. Compiled programs need no companion `List.beam`.

reserved_forms(Files, Ctx) ->
    Used = lists:usort([row_key(M, F, length(As), L, Ctx#{file => Path})
                        || {Path, Fns} <- Files,
                           {e_qcall, L, M, F, As} <- qcall_nodes(Fns),
                           lists:member(M, bs_check:reserved_qualifiers())]),
    lists:append([reserved_form(K) || K <- Used,
                                      bs_check:standard_target(K) =:= generated])
    ++ lists:append([fold_flip_form()
                     || lists:any(fun(K) -> lists:member(K, Used) end,
                                  [{'List', 'Fold', 3}, {'List', 'FoldRight', 3}])]).

%% The table's row for a call: the one the checker typed it under where the
%% operation has a row for each kind of collection (F82), and otherwise the
%% one its name and arity pick. The site and the generated functions both ask
%% here, so no site calls a function that was not written. The checker notes
%% every call to an operation with kinds, so one with no note has no row
%% under its bare name and `standard_target/1` crashes on it.
row_key(Mod, Fn, Arity, L, C) ->
    case find_note(erows, L, C) of
        {ok, Key} -> Key;
        error     -> {Mod, Fn, Arity}
    end.

%% In a guard, or a comprehension's `when`, a row the checker admitted there
%% (F85) is the BEAM guard function `bs_check:guard_rows/0` names: `Has` lowers
%% to `maps:is_key/2` in a body, which `erlc` refuses in a guard. The argument
%% order is the row's either way, since `is_map_key/2` takes the key first too.
row_target(Key, #{in_guard := true}) ->
    case maps:find(Key, bs_check:guard_rows()) of
        {ok, Target} -> Target;
        error        -> bs_check:standard_target(Key)
    end;
row_target(Key, _C) ->
    bs_check:standard_target(Key).

%% B#'s argument order where OTP's differs. `lists:foldl` and `lists:foldr`
%% call their fun as (elem, acc) and B#'s callback is (acc, elem), ticket 75's
%% order, so the callback goes through a flip evaluated once at the site.
otp_args({'List', Op, 2}, [Xs, F], _L) when Op =:= 'Map'; Op =:= 'Filter' ->
    [F, Xs];
otp_args({'List', Op, 3}, [Xs, Seed, F], L) when Op =:= 'Fold'; Op =:= 'FoldRight' ->
    [{call, L, {atom, L, fold_flip_name()}, [F]}, Seed, Xs];
otp_args(Key, Es, L) ->
    case bs_check:standard_order(Key) of
        none  -> Es;
        Order -> [case I of
                      {atom, A} -> {atom, L, A};
                      _         -> lists:nth(I, Es)
                  end || I <- Order]
    end.

%% One helper serves both folds.
fold_flip_name() -> 'bs@List@flip'.

fold_flip_form() ->
    F = {var, ?A, 'Bs@f'},
    E = {var, ?A, 'Bs@e'},
    Acc = {var, ?A, 'Bs@acc'},
    [{function, ?A, fold_flip_name(), 1,
      [{clause, ?A, [F], [],
        [{'fun', ?A, {clauses, [{clause, ?A, [E, Acc], [],
                                 [{call, ?A, F, [Acc, E]}]}]}}]}]}].

qcall_nodes(T) when is_tuple(T) ->
    Here = case T of
               {e_qcall, _, _, _, _} -> [T];
               _                     -> []
           end,
    Here ++ qcall_nodes(tuple_to_list(T));
qcall_nodes(L) when is_list(L) -> lists:append([qcall_nodes(E) || E <- L]);
qcall_nodes(_)                 -> [].

%% `bs@` names cannot collide with author identifiers, which exclude `@`.
reserved_name({Q, Fn, Arity}) ->
    list_to_atom("bs@" ++ atom_to_list(Q) ++ "@" ++ atom_to_list(Fn)
                 ++ "@" ++ integer_to_list(Arity));
reserved_name({Q, Fn, Arity, Kind}) ->
    list_to_atom(atom_to_list(reserved_name({Q, Fn, Arity})) ++ "@" ++ atom_to_list(Kind)).

%% Elixir's `List.insert_at/3` (ticket 118 Q3): an index past the end appends,
%% a negative one counts from the end, and one before the start prepends.
reserved_form(Key = {'List', 'Insert', 3}) ->
    Text = "insert(Xs, I, X) ->\n"
           "    N = case I < 0 of\n"
           "            true  -> max(length(Xs) + I + 1, 0);\n"
           "            false -> min(I, length(Xs))\n"
           "        end,\n"
           "    {Before, After} = lists:split(N, Xs),\n"
           "    Before ++ [X | After].\n",
    erl_text_form(Key, Text);
%% The second forms of `List.First` and `List.Last` (96 Q3, F88): the element,
%% or `nothing` where the plain form's `hd/1` or `lists:last/1` would crash.
reserved_form(Key = {'List', '?First', 1}) ->
    Text = "first([X | _]) -> X;\n"
           "first([]) -> nothing.\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'List', '?Last', 1}) ->
    Text = "last([]) -> nothing;\n"
           "last(Xs) -> lists:last(Xs).\n",
    erl_text_form(Key, Text);
%% `string:replace/4` answers the pieces around each replacement, as a list.
%% Every piece is a `string` the caller passed or a slice of one, so joining
%% them is a `string` again. `all` is ticket 122's answer.
reserved_form(Key = {'String', 'Replace', 3}) ->
    Text = "replace(S, Pattern, Replacement) ->\n"
           "    unicode:characters_to_binary(string:replace(S, Pattern, Replacement, all)).\n",
    erl_text_form(Key, Text);
%% OTP's `badarg` names nothing. Ticket 123: the row raises the tagged pair
%% that carries the text, which `bsc` prints as `crashed: badarg "1x"`.
reserved_form(Key = {'Int', 'FromString', 1}) ->
    Text = "from_string(S) ->\n"
           "    try erlang:binary_to_integer(S)\n"
           "    catch error:badarg -> erlang:error({badarg, S})\n"
           "    end.\n",
    erl_text_form(Key, Text);
%% The second form answers where the plain one raises: the number, or
%% `(:error, text)` with the text it could not read (ticket 97 Q2). A
%% `result<int, string>` is `int | (:error, string)`, so success is bare.
reserved_form(Key = {'Int', '?FromString', 1}) ->
    Text = "from_string(S) ->\n"
           "    try erlang:binary_to_integer(S)\n"
           "    catch error:badarg -> {error, S}\n"
           "    end.\n",
    erl_text_form(Key, Text);
%% The item first and its place second, counting from 0 (ticket 126).
%% Single-pass recursive loop avoids `lists:seq`'s throwaway integer list
%% and three traversals of `Xs`.
reserved_form(Key = {'Enum', 'WithIndex', 1, list}) ->
    Loop = list_to_atom(atom_to_list(reserved_name(Key)) ++ "@loop"),
    LoopStr = lists:flatten(io_lib:format("~p", [Loop])),
    Entry = "with_index(Xs) -> " ++ LoopStr ++ "(Xs, 0).\n",
    Worker = LoopStr ++ "([], _) -> [];\n"
             ++ LoopStr ++ "([X | Rest], I) -> [{X, I} | "
             ++ LoopStr ++ "(Rest, I + 1)].\n",
    erl_text_form(Key, Entry) ++ erl_raw_form(Worker);
%% `Enum`'s pairs (96 Q3, ticket 138, F89). A plain form crashes for want of
%% a clause where there is nothing to answer, as `lists:max/1` does; its
%% marked form answers `nothing` there. `MaxBy` and `MinBy` keep the first of
%% equal keys, as Elixir's do, and evaluate the key once per element.
reserved_form(Key = {'Enum', '?Max', 1, list}) ->
    Text = "max([]) -> nothing;\n"
           "max(Xs) -> lists:max(Xs).\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Enum', '?Min', 1, list}) ->
    Text = "min([]) -> nothing;\n"
           "min(Xs) -> lists:min(Xs).\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Enum', 'MaxBy', 2, list}) ->
    erl_text_form(Key, best_by_text("", ">"));
reserved_form(Key = {'Enum', '?MaxBy', 2, list}) ->
    erl_text_form(Key, best_by_text("best([], _) -> nothing;\n", ">"));
reserved_form(Key = {'Enum', 'MinBy', 2, list}) ->
    erl_text_form(Key, best_by_text("", "<"));
reserved_form(Key = {'Enum', '?MinBy', 2, list}) ->
    erl_text_form(Key, best_by_text("best([], _) -> nothing;\n", "<"));
%% Hand-written rather than over `lists:search/2`, so that finding nothing
%% crashes with `function_clause` as every other plain form does, and not
%% with a `badmatch` on `false`.
reserved_form(Key = {'Enum', 'Find', 2, list}) ->
    Self = lists:flatten(io_lib:format("~p", [reserved_name(Key)])),
    Text = "find([X | Xs], Test) ->\n"
           "    case Test(X) of\n"
           "        true  -> X;\n"
           "        false -> " ++ Self ++ "(Xs, Test)\n"
           "    end.\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Enum', '?Find', 2, list}) ->
    Text = "find(Xs, Test) ->\n"
           "    case lists:search(Test, Xs) of\n"
           "        {value, X} -> X;\n"
           "        false      -> nothing\n"
           "    end.\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Enum', 'At', 2, list}) ->
    Text = "at(Xs, I) when I >= 0 -> lists:nth(I + 1, Xs);\n"
           "at(Xs, I) -> lists:nth(length(Xs) + I + 1, Xs).\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Enum', '?At', 2, list}) ->
    Text = "at(Xs, I) ->\n"
           "    Len = length(Xs),\n"
           "    N = case I >= 0 of true -> I + 1; false -> Len + I + 1 end,\n"
           "    case N >= 1 andalso N =< Len of\n"
           "        true  -> lists:nth(N, Xs);\n"
           "        false -> nothing\n"
           "    end.\n",
    erl_text_form(Key, Text);
%% Ticket 129: one item for each entry, in `maps:to_list/1`'s order, which is
%% the order `Map.ToList` answers in.
reserved_form(Key = {'Enum', 'Map', 2, map}) ->
    Text = "map(M, F) ->\n"
           "    [F(K, V) || {K, V} <- maps:to_list(M)].\n",
    erl_text_form(Key, Text);
%% Schwartzian transform over `lists:keysort/2`: evaluates `Key` O(N) times
%% instead of O(N log N) while keeping equal-key elements in their original
%% order (`lists:keysort/2` is guaranteed stable in OTP; ticket 124).
reserved_form(Key = {'Enum', 'SortBy', 2, list}) ->
    Text = "sort_by(Xs, Key) ->\n"
           "    [X || {_, X} <- lists:keysort(1, [{Key(X), X} || X <- Xs])].\n",
    erl_text_form(Key, Text);
%% The map `sets:from_list(Xs, [{version, 2}])` builds, built without `sets`:
%% that function's return is the opaque `sets:set()`, and Dialyzer refuses
%% an emitted `-spec` that calls the same value the map it is.
reserved_form(Key = {'Set', 'FromList', 1}) ->
    Text = "from_list(Xs) ->\n"
           "    maps:from_keys(Xs, []).\n",
    erl_text_form(Key, Text);
%% Tickets 142 and 143: a heap is `gb_sets`' tuple over `{P, E}`. Each call
%% hands `apply` a literal module and function, which `erlc` folds into the
%% direct call, so the beam imports `gb_sets`' own functions. Dialyzer reads
%% the source, where `apply` answers `term`: called directly, `gb_sets`' opaque
%% `set()` contradicts every `-spec` that writes a heap as the tuple it is.
%% Rationale: compiler/features/F90-a-heap.md.
reserved_form(Key = {'Heap', 'FromList', 1}) ->
    Text = "from_list(Xs) ->\n"
           "    erlang:apply(gb_sets, from_list, [[{P, E} || {E, P} <- Xs]]).\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Heap', 'Put', 3}) ->
    Text = "put(H, E, P) ->\n"
           "    erlang:apply(gb_sets, add_element, [{P, E}, H]).\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Heap', 'Pop', 1}) ->
    Text = "pop(H) ->\n"
           "    {{P, E}, Rest} = erlang:apply(gb_sets, take_smallest, [H]),\n"
           "    {E, P, Rest}.\n",
    erl_text_form(Key, Text);
reserved_form(Key = {'Heap', '?Pop', 1}) ->
    Text = "pop(H) ->\n"
           "    case erlang:apply(gb_sets, is_empty, [H]) of\n"
           "        true  -> nothing;\n"
           "        false ->\n"
           "            {{P, E}, Rest} = erlang:apply(gb_sets, take_smallest, [H]),\n"
           "            {E, P, Rest}\n"
           "    end.\n",
    erl_text_form(Key, Text);
%% Ticket 127 Q2: a file that cannot be read raises the pair of OTP's reason
%% and the path, which `bsc` prints as `crashed: enoent "/no/such.txt"`.
reserved_form(Key = {'File', 'Read', 1}) ->
    Text = "read(Path) ->\n"
           "    case file:read_file(Path) of\n"
           "        {ok, Bytes}   -> Bytes;\n"
           "        {error, Why}  -> erlang:error({Why, Path})\n"
           "    end.\n",
    erl_text_form(Key, Text);
reserved_form({'Term', 'Compare', 2}) ->
    A = {var, ?A, 'Bs@a'},
    B = {var, ?A, 'Bs@b'},
    [{function, ?A, reserved_name({'Term', 'Compare', 2}), 2,
      [{clause, ?A, [A, B], [[{op, ?A, '<', A, B}]], [{atom, ?A, lt}]},
       {clause, ?A, [A, B], [[{op, ?A, '>', A, B}]], [{atom, ?A, gt}]},
       {clause, ?A, [{var, ?A, '_'}, {var, ?A, '_'}], [], [{atom, ?A, eq}]}]}].

%% `MaxBy` or `MinBy`, by the comparison that replaces the best so far:
%% strict, so the first of equal keys stays. `Empty` is the marked form's
%% clause for `[]`, or nothing, so that the plain form has no clause there.
best_by_text(Empty, Cmp) ->
    Empty ++
    "best([X | Xs], Key) ->\n"
    "    {Best, _} = lists:foldl(fun(Y, {B, K}) ->\n"
    "                                KY = Key(Y),\n"
    "                                case KY " ++ Cmp ++ " K of\n"
    "                                    true  -> {Y, KY};\n"
    "                                    false -> {B, K}\n"
    "                                end\n"
    "                            end, {X, Key(X)}, Xs),\n"
    "    Best.\n".

%% A generated row written as one Erlang function. The text's own name is
%% dropped for the row's `bs@` name, and its arity must be the row's.
erl_text_form(Key, Text) ->
    Arity = element(3, Key),
    {ok, Toks, _} = erl_scan:string(Text),
    {ok, {function, _, _, Arity, Clauses}} = erl_parse:parse_form(Toks),
    [erl_parse:map_anno(fun(_) -> ?A end,
                        {function, ?A, reserved_name(Key), Arity, Clauses})].

erl_raw_form(Text) ->
    {ok, Toks, _} = erl_scan:string(Text),
    {ok, Form} = erl_parse:parse_form(Toks),
    [erl_parse:map_anno(fun(_) -> ?A end, Form)].

%% `ParseAtom` matches the atom's name without source quoting.
atom_name_pattern(L, A) ->
    Bytes = binary_to_list(atom_to_binary(A, utf8)),
    {bin, L, [{bin_element, L, {string, L, Bytes}, default, default}]}.

root_name(Name)   -> list_to_atom(atom_to_list(Name) ++ "@r").
json_name(Name)   -> list_to_atom(atom_to_list(Name) ++ "@j").
text_name(Name)   -> list_to_atom(atom_to_list(Name) ++ "@t").
walker_name(Name) -> list_to_atom(atom_to_list(Name) ++ "@e").

%% Errors name the binder; traversal uses its unfolding. Recursive positions
%% retain the same `mu` node registered in `Table`, enabling calls back here.
validator_form(Ty, Name, Table, Conv) ->
    Err = error_expr(Ty),
    Body = bs_types:unfold(Ty),
    %% A strict twin is emitted with an empty `Conv`, so it gets no attempts;
    %% a wire twin with the types that fill and the types that read (F73).
    Fills = [M || lists:member(Ty, Conv), M <- fillable_members(Body)],
    Keyed = keyed_member(Body),
    Clauses = ty_clauses(Body, Name, Table, Conv, Err)
              ++ [keys_clause(Name) || Keyed =/= none]
              ++ [fill_clause(Ty, Name, Table) || Fills =/= [], Keyed =:= none]
              ++ [{clause, ?A, [{var, ?A, '_'}], [], [Err]}],
    Fn = {function, ?A, Name, 2,
          [{clause, ?A, [?VV, ?VP], [], [{'case', ?A, ?VV, Clauses}]}]},
    [Fn | walker_form(Body, Name, Table, Conv, Err)
          ++ dom_walker_form(Body, Name, Table, Conv, Err)
          ++ keys_form(Keyed, Ty, Name, Fills, Err)
          ++ fill_forms(Fills, Name, Err)].

%% Reverse the path once per failure. Keys and tag must match the
%% `ValidationError` record in `stratum_two/0`; clause heads test that tag.
error_expr(Ty) -> error_at(?VP, bs_types:to_string(Ty), mismatch).

%% `Path` is the reversed path to blame; `Reason` is one of the atoms the
%% record's `Reason` field declares.
error_at(Path, Expected, Reason) ->
    error_value({call, ?A, {remote, ?A, {atom, ?A, lists}, {atom, ?A, reverse}}, [Path]},
                bin_str(Expected), Reason).

%% The one place the record is spelled. `Path` and `Expected` are expressions.
error_value(Path, Expected, Reason) ->
    {tuple, ?A,
     [{atom, ?A, error},
      {map, ?A,
       [{map_field_assoc, ?A, {atom, ?A, 'Kind'}, {atom, ?A, 'ValidationError'}},
        {map_field_assoc, ?A, {atom, ?A, 'Path'}, Path},
        {map_field_assoc, ?A, {atom, ?A, 'Expected'}, Expected},
        {map_field_assoc, ?A, {atom, ?A, 'Reason'}, {atom, ?A, Reason}}]}]}.

ok_expr() -> {tuple, ?A, [{atom, ?A, ok}, ?VV]}.

%% `{ok, V} -> {ok, V}`: a child's value, returned as the child built it.
pass_ok(V) -> {clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, V]}], [], [{tuple, ?A, [{atom, ?A, ok}, V]}]}.

%%% --- Absent and unknown keys ---
%%%
%%% Ticket 78 Q12 and Q21: where a type has exactly one field-set member, a
%%% map that member's clause did not take is asked why. A required key that
%%% is absent is `:missing` at that key, expecting the key's type; a key an
%%% exact member does not name is `:unknown_key` at that key, expecting the
%%% keys it does name. Ahead of both, a key whose type is one atom is asked
%%% about first, absent or holding another: a map carrying another record's
%%% `Kind` is not this record with fields astray. Whatever is left is an
%%% absent option key, which the fill attempts take. With several map
%%% members, a `map<K, V>` among them, there is no one member to ask about.
%%% Rationale: compiler/features/F70-validation-reason.md.

keyed_member(#{maps := [M = {Kind, _}]}) when Kind =:= closed; Kind =:= open -> M;
keyed_member(_) -> none.

keys_name(Name) -> list_to_atom(atom_to_list(Name) ++ "@k").

keys_clause(Name) ->
    {clause, ?A, [{var, ?A, '_'}], [[guard_call(is_map, [?VV])]],
     [{call, ?A, {atom, ?A, keys_name(Name)}, [?VV, ?VP]}]}.

%% `Fills` is non-empty only for a validator that fills, so a strict twin
%% requires its option keys too, as `ToJson` does.
keys_form(none, _Ty, _Name, _Fills, _Err) -> [];
keys_form({Kind, Fs}, Ty, Name, Fills, Err) ->
    Keys = lists:sort(maps:keys(Fs)),
    {Required, Rest} =
        case Fills of
            [] -> {Keys, Err};
            _  -> {Keys -- fill_keys(Fs),
                   {call, ?A, {atom, ?A, fill_name(Name, 1)}, [?VV, ?VP, {atom, ?A, none}]}}
        end,
    At = fun(K, Reason) ->
                 error_at({cons, ?A, bin_str(field_seg(K)), ?VP},
                          bs_types:to_string(maps:get(K, Fs)), Reason)
         end,
    Absent = fun(K) ->
                     {clause, ?A, [{var, ?A, '_'}],
                      [[{op, ?A, 'not', guard_call(is_map_key, [key_lit(K, ?A), ?VV])}]],
                      [At(K, missing)]}
             end,
    Tags = [{K, A} || K <- Required, {tag, A} <- [tag_of(maps:get(K, Fs))]],
    %% Each tag's second clause is reached only with the key present.
    Tagged = lists:append(
               [[Absent(K),
                 {clause, ?A, [{var, ?A, '_'}],
                  [[{op, ?A, '=/=', guard_call(map_get, [key_lit(K, ?A), ?VV]),
                     {atom, ?A, A}}]],
                  [At(K, mismatch)]}]
                || {K, A} <- Tags]),
    Untagged = [Absent(K) || K <- Required, not lists:keymember(K, 1, Tags)],
    Last = case Kind of
               open   -> Rest;
               closed -> unknown_case(Keys, Ty, Rest, Err)
           end,
    [{function, ?A, keys_name(Name), 2,
      [{clause, ?A, [?VV, ?VP], [],
        [{'case', ?A, ?VV,
          Tagged ++ Untagged ++ [{clause, ?A, [{var, ?A, '_'}], [], [Last]}]}]}]}].

%% A key that has no spelling moves the blame to this node, as F43's does.
unknown_case(Keys, Ty, Rest, Err) ->
    SV = {var, ?A, 'Bs@s'},
    Own = lists:foldr(fun(K, Acc) -> {cons, ?A, key_lit(K, ?A), Acc} end, {nil, ?A}, Keys),
    Iter = {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, iterator}},
            [?VV, {atom, ?A, ordered}]},
    {'case', ?A, {call, ?A, {atom, ?A, unknown_name()}, [Iter, Own]},
     [{clause, ?A, [{atom, ?A, none}], [], [Rest]},
      {clause, ?A, [{tuple, ?A, [{atom, ?A, key}, {atom, ?A, none}]}], [], [Err]},
      {clause, ?A, [{tuple, ?A, [{atom, ?A, key}, SV]}], [],
       [error_at({cons, ?A, SV, ?VP}, named_keys(Keys, Ty), unknown_key)]}]}.

%% The keys an exact type names, as a union. `Kind` is the record's tag, not
%% a field its author wrote.
named_keys(Keys, Ty) ->
    case [bs_types:key_str(K) || K <- Keys, K =/= 'Kind'] of
        []    -> bs_types:to_string(Ty);
        Names -> lists:join(" | ", [binary_to_list(unicode:characters_to_binary(N))
                                    || N <- Names])
    end.

unknown_name() -> 'bs@validate@unknown'.
segment_name() -> 'bs@validate@segment'.

%% The first key, in key order, that is not one of `Own`, as `{key, Segment}`:
%% a name as `field_seg/1` spells a field, anything else as F43 spells a key,
%% which is `none` for a key with no spelling.
unknown_forms() ->
    IT = {var, ?A, 'Bs@it'},
    OV = {var, ?A, 'Bs@own'},
    KV = {var, ?A, 'Bs@k'},
    NV = {var, ?A, 'Bs@n'},
    [{function, ?A, unknown_name(), 2,
      [{clause, ?A, [IT, OV], [],
        [{'case', ?A, {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, next}}, [IT]},
          [{clause, ?A, [{atom, ?A, none}], [], [{atom, ?A, none}]},
           {clause, ?A, [{tuple, ?A, [KV, {var, ?A, '_'}, NV]}], [],
            [{'case', ?A, {call, ?A, {remote, ?A, {atom, ?A, lists}, {atom, ?A, member}},
                           [KV, OV]},
              [{clause, ?A, [{atom, ?A, true}], [],
                [{call, ?A, {atom, ?A, unknown_name()}, [NV, OV]}]},
               {clause, ?A, [{atom, ?A, false}], [],
                [{tuple, ?A, [{atom, ?A, key},
                              {call, ?A, {atom, ?A, segment_name()}, [KV]}]}]}]}]}]}]}]},
     {function, ?A, segment_name(), 1,
      [{clause, ?A, [KV], [[guard_call(is_atom, [KV])]],
        [{call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, iolist_to_binary}},
          [{cons, ?A, {integer, ?A, $.},
            {cons, ?A, {call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, atom_to_binary}},
                        [KV]}, {nil, ?A}}}]}]},
       {clause, ?A, [KV], [], [{call, ?A, {atom, ?A, key_name()}, [KV]}]}]}].

exact_keyed(Ty) ->
    case keyed_member(bs_types:unfold(Ty)) of
        {closed, _} -> true;
        _           -> false
    end.

%%% --- Absent option keys ---
%%%
%%% 26 §4: an absent key at an `option<T>` field validates as `:nothing`, the
%%% one conversion `ValidateAs` makes. A validator whose type has members with
%%% such fields ends in one attempt per member, each merging `:nothing` under
%%% that member's option keys and validating the merged map again. A member's
%%% attempt runs only where its other keys are present and one of its option
%%% keys is absent, so the merged value is larger each time and the attempts
%%% terminate. Validators over types that can reach a fill return their
%%% children's values, rebuilt; every other validator is emitted as before.
%%% Rationale: compiler/features/F61-absent-option-key.md.

%% Only a written `:nothing` counts: in `atom` or `term` it is absorbed, and
%% ticket 15 makes `option<atom>` that collapse, so no `option` was written.
optional(Ty) ->
    case bs_types:unfold(Ty) of
        #{atoms := {finite, As}} -> lists:member(nothing, As);
        _                        -> false
    end.

fill_keys(Fs) ->
    lists:sort([K || {K, T} <- maps:to_list(Fs), K =/= 'Kind', optional(T)]).

%% Closed members first, as `map_cases/1` orders them.
fillable_members(#{maps := top}) -> [];
fillable_members(#{maps := Ms}) ->
    [M || Kind <- [closed, open], M = {K, Fs} <- Ms, K =:= Kind, fill_keys(Fs) =/= []].

%% The types whose validators may return a value other than the one handed
%% in: those with a fillable member, and those with a child among them.
converting(Table) ->
    Tys = maps:keys(Table),
    grow(Tys, [Ty || Ty <- Tys, fillable_members(bs_types:unfold(Ty)) =/= []]).

grow(Tys, Conv) ->
    case [Ty || Ty <- Tys, not lists:member(Ty, Conv),
                lists:any(fun(C) -> lists:member(C, Conv) end, children(Ty))] of
        []  -> Conv;
        New -> grow(Tys, Conv ++ New)
    end.

fill_name(Name, I) -> list_to_atom(atom_to_list(Name) ++ "@fill" ++ integer_to_list(I)).

%% Under a wire twin (F73) the type's shared validator makes its attempts
%% first, so a member that holds the value once filled answers before one
%% that must also read an integer as a float, as in `tries/2`.
fill_clause(Ty, Name, Table) ->
    Attempts = {call, ?A, {atom, ?A, fill_name(Name, 1)}, [?VV, ?VP, {atom, ?A, none}]},
    OV = {var, ?A, 'Bs@ao'},
    Body = case Table of
               #{shared := Shared} ->
                   {'case', ?A, {call, ?A, {atom, ?A, maps:get(Ty, Shared)}, [?VV, ?VP]},
                    [pass_ok(OV),
                     {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, {var, ?A, '_'}]}], [],
                      [Attempts]}]};
               _ -> Attempts
           end,
    {clause, ?A, [{var, ?A, '_'}], [[guard_call(is_map, [?VV])]], [Body]}.

%% Whether `fill_clause/3` is emitted for `Ty`.
fills_in_turn(Ty) ->
    Body = bs_types:unfold(Ty),
    fillable_members(Body) =/= [] andalso keyed_member(Body) =:= none.

%% Attempt I carries the first failure it has seen; once every attempt has
%% declined or failed, that failure is the answer, or this node's if none ran.
fill_forms([], _Name, _Err) -> [];
fill_forms(Members, Name, Err) ->
    N = length(Members),
    FV = {var, ?A, 'Bs@first'},
    Last = {function, ?A, fill_name(Name, N + 1), 3,
            [{clause, ?A, [{var, ?A, '_'}, ?VP, {atom, ?A, none}], [], [Err]},
             {clause, ?A, [{var, ?A, '_'}, {var, ?A, '_'}, FV], [],
              [{tuple, ?A, [{atom, ?A, error}, FV]}]}]},
    [fill_form(M, I, Name) || {I, M} <- indexed(Members)] ++ [Last].

fill_form({Kind, Fs}, I, Name) ->
    Opt = fill_keys(Fs),
    Req = lists:sort(maps:keys(Fs)) -- Opt,
    MV = {var, ?A, 'Bs@m'},
    FV = {var, ?A, 'Bs@first'},
    EV = {var, ?A, 'Bs@fe'},
    RV = {var, ?A, 'Bs@fr'},
    Next = fun(First) -> {call, ?A, {atom, ?A, fill_name(Name, I + 1)}, [?VV, ?VP, First]} end,
    Defaults = {map, ?A, [{map_field_assoc, ?A, key_lit(K, ?A), {atom, ?A, nothing}}
                          || K <- Opt]},
    Merged = {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, merge}}, [Defaults, ?VV]},
    Present = [guard_call(is_map_key, [key_lit(K, ?A), ?VV]) || K <- Req],
    Tags = [{op, ?A, '=:=', guard_call(map_get, [key_lit(K, ?A), ?VV]), {atom, ?A, A}}
            || K <- Req, {tag, A} <- [tag_of(maps:get(K, Fs))]],
    Absent = lists:foldr(fun(K, Acc) ->
                                 Not = {op, ?A, 'not', guard_call(is_map_key, [key_lit(K, ?A), ?VV])},
                                 case Acc of
                                     none -> Not;
                                     _    -> {op, ?A, 'orelse', Not, Acc}
                                 end
                         end, none, Opt),
    Exact = [{op, ?A, '=:=', guard_call(map_size, [MV]), {integer, ?A, maps:size(Fs)}}
             || Kind =:= closed],
    Retry = {'case', ?A, {call, ?A, {atom, ?A, Name}, [MV, ?VP]},
             [pass_ok(RV),
              {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
               [Next({'case', ?A, FV, [{clause, ?A, [{atom, ?A, none}], [], [EV]},
                                        {clause, ?A, [{var, ?A, '_'}], [], [FV]}]})]}]},
    {function, ?A, fill_name(Name, I), 3,
     [{clause, ?A, [?VV, ?VP, FV], [],
       [{'case', ?A, Merged,
         [{clause, ?A, [MV], [Present ++ Tags ++ [Absent] ++ Exact], [Retry]},
          {clause, ?A, [{var, ?A, '_'}], [], [Next(FV)]}]}]}]}.

ty_clauses(Ty, Name, Table, Conv, Err) ->
    #{atoms := As, ints := Is, floats := Fl, tuples := Ts, maps := Ms,
      bins := Bs, opaques := Os, funs := Fs} = Ty,
    %% The checker rejects arrows: function types cannot be recovered at
    %% runtime. Reject any that reach emission rather than accept all funs.
    Fs =:= [] orelse erlang:error({validate_over_arrow, Ty}),
    atom_clauses(As)
    ++ int_clauses(Is)
    ++ float_clauses(Fl)
    ++ read_clauses(Table, Ty, Err)
    ++ bin_clauses(lists:sort(Bs), Err)
    ++ [{clause, ?A, [{var, ?A, '_'}], [[guard_call(opaque_bif(O), [?VV])]], [ok_expr()]}
        || O <- Os]
    ++ tuple_clauses(Ts, Table, Conv, Err)
    ++ list_clauses(Ty, Name, Conv)
    ++ map_clauses(Ms, Name, Table, Conv, Err).

atom_clauses({finite, Atoms}) ->
    [{clause, ?A, [{atom, ?A, A}], [], [ok_expr()]} || A <- Atoms];
atom_clauses({cofinite, Excluded}) ->
    Tests = [guard_call(is_atom, [?VV])
             | [{op, ?A, '=/=', ?VV, {atom, ?A, E}} || E <- Excluded]],
    [{clause, ?A, [{var, ?A, '_'}], [Tests], [ok_expr()]}].

int_clauses(Ranges) -> [int_clause(R) || R <- Ranges].

%% Use `float_form/2` for literal comparisons to preserve signed zero.
float_clauses({finite, []}) -> [];
float_clauses(Fl) ->
    [{clause, ?A, [{var, ?A, '_'}], float_guards(?VV, Fl), [ok_expr()]}].

%% The guard under which `V` is one of the type's floats, where it has any.
float_guards(V, {finite, Fs}) ->
    [[{op, ?A, '=:=', V, float_form(?A, F)}] || F <- Fs];
float_guards(V, {cofinite, Excluded}) ->
    [[guard_call(is_float, [V])
      | [{op, ?A, '=/=', V, float_form(?A, E)} || E <- Excluded]]].

int_clause({Lo, Hi}) ->
    Tests = [guard_call(is_integer, [?VV])]
            ++ [{op, ?A, '>=', ?VV, {integer, ?A, Lo}} || is_integer(Lo)]
            ++ [{op, ?A, '=<', ?VV, {integer, ?A, Hi}} || is_integer(Hi)],
    {clause, ?A, [{var, ?A, '_'}], [Tests], [ok_expr()]}.

%% String validation checks UTF-8; binary membership alone is insufficient.
bin_clauses([], _Err) -> [];
bin_clauses([other, utf8], _Err) ->
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_binary, [?VV])]], [ok_expr()]}];
bin_clauses([utf8], Err) ->
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_binary, [?VV])]],
      [utf8_case(ok_expr(), Err)]}];
bin_clauses([other], Err) ->
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_binary, [?VV])]],
      [utf8_case(Err, ok_expr())]}];
%% F68: a literal is its own clause, matched exactly. A source literal is valid
%% UTF-8, so equality is the whole test.
bin_clauses([{finite, Strs}], _Err) ->
    [{clause, ?A, [key_lit(S, ?A)], [], [ok_expr()]} || S <- Strs];
%% No written type is "every string but these", or a literal beside the
%% non-UTF-8 binaries: both are residuals of subtraction. Refuse one that
%% reaches emission rather than guess at a clause order.
bin_clauses(Bs, _Err) ->
    erlang:error({validate_over_string_residual, Bs}).

%% Only a list from `unicode:characters_to_list/2` succeeds; both `error` and
%% `incomplete` tuples mean invalid UTF-8.
utf8_case(Valid, Invalid) ->
    UV = {var, ?A, 'Bs@u'},
    {'case', ?A,
     {call, ?A, {remote, ?A, {atom, ?A, unicode}, {atom, ?A, characters_to_list}},
      [?VV, {atom, ?A, utf8}]},
     [{clause, ?A, [UV], [[guard_call(is_list, [UV])]], [Valid]},
      {clause, ?A, [{var, ?A, '_'}], [], [Invalid]}]}.

tuple_clauses(top, _Table, _Conv, _Err) ->
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_tuple, [?VV])]], [ok_expr()]}];
tuple_clauses(Products, Table, Conv, Err) ->
    [tuple_case(C, Table, Conv, Err) || C <- tuple_cases(Products)].

%% Literal discriminants keep single-candidate clauses disjoint.
tuple_case({one, Fixed, P}, Table, Conv, _Err) ->
    Slots = [slot(I, Fixed, C, "Bs@c") || {I, C} <- indexed(P)],
    Steps = [{C, V, bin_str("(" ++ integer_to_list(I) ++ ")"), I}
             || {{I, C}, V} <- lists:zip(indexed(P), Slots),
                I =/= Fixed, checked(C)],
    Rebuild = fun(Outs) ->
                      lists:foldl(fun({I, O}, Acc) ->
                                          {call, ?A, {atom, ?A, setelement},
                                           [{integer, ?A, I}, Acc, O]}
                                  end, ?VV, Outs)
              end,
    {clause, ?A, [{tuple, ?A, Slots}], [], [chain(Steps, Table, Conv, Rebuild)]};
%% Ambiguous candidates keep blame at this node with the whole type expected.
tuple_case({alts, Ps}, Table, Conv, Err) ->
    Wilds = [{var, ?A, '_'} || _ <- hd(Ps)],
    {clause, ?A, [{tuple, ?A, Wilds}], [],
     [alternatives(tries([bs_types:tuple(P) || P <- Ps], Table), Conv, Err)]}.

slot(Slot, Slot, Ty, _Prefix) ->
    {tag, A} = tag_of(Ty),
    {atom, ?A, A};
slot(Slot, _Fixed, Ty, Prefix) -> component_var(Prefix, Slot, Ty).

list_clauses(Ty, Name, Conv) ->
    Rebuilt = lists:member(bs_types:list_elem(Ty), Conv),
    case {bs_types:has_nil(Ty), bs_types:has_cons(Ty)} of
        {false, false} -> [];
        {true, false}  -> [nil_clause()];
        {Nil, true}    -> [nil_clause() || Nil] ++ [cons_clause(Name, Rebuilt)]
    end.

nil_clause() -> {clause, ?A, [{nil, ?A}], [], [ok_expr()]}.

%% Cons patterns accept improper lists; the walker checks properness and blames
%% the list at an improper tail. A walker over elements that may be filled
%% collects them and returns the list it built.
cons_clause(Name, Rebuilt) ->
    EV = {var, ?A, 'Bs@le'},
    LV = {var, ?A, 'Bs@lo'},
    {Args, Done} = case Rebuilt of
                       false -> {[?VV, {integer, ?A, 0}, ?VP],
                                 {clause, ?A, [{atom, ?A, ok}], [], [ok_expr()]}};
                       true  -> {[?VV, {integer, ?A, 0}, ?VP, {nil, ?A}], pass_ok(LV)}
                   end,
    {clause, ?A, [{cons, ?A, {var, ?A, '_'}, {var, ?A, '_'}}], [],
     [{'case', ?A,
       {call, ?A, {atom, ?A, walker_name(Name)}, Args},
       [Done,
        {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
         [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}]}.

walker_form(Ty, Name, Table, Conv, Err) ->
    Elem = bs_types:list_elem(Ty),
    case bs_types:is_none(Elem) of
        true  -> [];
        false ->
            case {checked(Elem), lists:member(Elem, Conv)} of
                {true, true}  -> [collecting_walker(Name, maps:get(Elem, Table), Err)];
                {true, false} -> [walker(Name, maps:get(Elem, Table), Err)];
                {false, _}    -> [walker(Name, none, Err)]
            end
    end.

walker(Name, Sub, Err) ->
    W  = walker_name(Name),
    IV = {var, ?A, 'Bs@i'},
    TV = {var, ?A, 'Bs@t'},
    HV = {var, ?A, 'Bs@h'},
    {HeadPat, Step} =
        case Sub of
            none ->
                {{cons, ?A, {var, ?A, '_'}, TV},
                 {call, ?A, {atom, ?A, W}, [TV, IV, ?VP]}};
            VName ->
                EV = {var, ?A, 'Bs@we'},
                {{cons, ?A, HV, TV},
                 {'case', ?A,
                  {call, ?A, {atom, ?A, VName},
                   [HV, {cons, ?A, index_segment(IV), ?VP}]},
                  [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, {var, ?A, '_'}]}], [],
                    [{call, ?A, {atom, ?A, W},
                      [TV, {op, ?A, '+', IV, {integer, ?A, 1}}, ?VP]}]},
                   {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
                    [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}}
        end,
    {function, ?A, W, 3,
     [{clause, ?A, [{nil, ?A}, {var, ?A, '_'}, {var, ?A, '_'}], [], [{atom, ?A, ok}]},
      {clause, ?A, [HeadPat, IV, ?VP], [], [Step]},
      %% An improper tail blames the list, not an element.
      {clause, ?A, [{var, ?A, '_'}, {var, ?A, '_'}, ?VP], [], [Err]}]}.

%% `walker/3` with the validated elements collected, reversed, in a fourth
%% argument.
collecting_walker(Name, VName, Err) ->
    W  = walker_name(Name),
    IV = {var, ?A, 'Bs@i'},
    TV = {var, ?A, 'Bs@t'},
    HV = {var, ?A, 'Bs@h'},
    AV = {var, ?A, 'Bs@acc'},
    OV = {var, ?A, 'Bs@ho'},
    EV = {var, ?A, 'Bs@we'},
    Step = {'case', ?A,
            {call, ?A, {atom, ?A, VName}, [HV, {cons, ?A, index_segment(IV), ?VP}]},
            [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, OV]}], [],
              [{call, ?A, {atom, ?A, W},
                [TV, {op, ?A, '+', IV, {integer, ?A, 1}}, ?VP, {cons, ?A, OV, AV}]}]},
             {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
              [{tuple, ?A, [{atom, ?A, error}, EV]}]}]},
    {function, ?A, W, 4,
     [{clause, ?A, [{nil, ?A}, {var, ?A, '_'}, {var, ?A, '_'}, AV], [],
       [{tuple, ?A, [{atom, ?A, ok},
                     {call, ?A, {remote, ?A, {atom, ?A, lists}, {atom, ?A, reverse}}, [AV]}]}]},
      {clause, ?A, [{cons, ?A, HV, TV}, IV, ?VP, AV], [], [Step]},
      %% An improper tail blames the list, not an element.
      {clause, ?A, [{var, ?A, '_'}, {var, ?A, '_'}, ?VP, {var, ?A, '_'}], [], [Err]}]}.

index_segment(IV) ->
    {call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, iolist_to_binary}},
     [{cons, ?A, {integer, ?A, $[},
       {cons, ?A, {call, ?A, {remote, ?A, {atom, ?A, erlang},
                              {atom, ?A, integer_to_list}}, [IV]},
        {cons, ?A, {integer, ?A, $]}, {nil, ?A}}}}]}.

%%% --- Domain map traversal ---
%%%
%%% Check entries in key order, keys before values, stopping at first failure.
%%% Ordered iteration costs O(n log n) and makes blame deterministic. Path keys
%%% are integers, atoms or UTF-8 binaries. Unspellable keys still validate;
%%% only on failure do they move blame to the map and its type.
%%% Rationale: compiler/features/F43-map-key-walk.md.

dom_name(Name) -> list_to_atom(atom_to_list(Name) ++ "@d").

%% `map_cases/1` yields at most one direct domain walk; alternatives each use
%% their own validator.
dom_walk(#{maps := top}) -> none;
dom_walk(#{maps := Ms}) ->
    case [D || {one, none, D = {dom, _, _}} <- map_cases(Ms)] of
        [{dom, K, V}] ->
            case checked(K) orelse checked(V) of
                true  -> {K, V};
                false -> none
            end;
        [] -> none
    end.

%% A walk over entries that may be filled collects them into the map it
%% returns; any other walk answers `ok` and the map is handed back as it was.
dom_walk_call(Name, Rebuilt) ->
    EV = {var, ?A, 'Bs@de'},
    MV = {var, ?A, 'Bs@dm'},
    Iter = {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, iterator}},
            [?VV, {atom, ?A, ordered}]},
    {Args, Done} = case Rebuilt of
                       false -> {[Iter, ?VP], {clause, ?A, [{atom, ?A, ok}], [], [ok_expr()]}};
                       true  -> {[Iter, ?VP, {map, ?A, []}], pass_ok(MV)}
                   end,
    {'case', ?A, {call, ?A, {atom, ?A, dom_name(Name)}, Args},
     [Done,
      {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
       [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}.

dom_rebuilt({K, V}, Conv) -> lists:member(K, Conv) orelse lists:member(V, Conv).

dom_walker_form(Body, Name, Table, Conv, Err) ->
    case dom_walk(Body) of
        none   -> [];
        {K, V} -> [dom_walker(Name, K, V, Table, dom_rebuilt({K, V}, Conv), Err)]
    end.

dom_walker(Name, K, V, Table, Rebuilt, Err) ->
    W  = dom_name(Name),
    IT = {var, ?A, 'Bs@it'},
    KV = {var, ?A, 'Bs@k'},
    EV = {var, ?A, 'Bs@v'},
    NV = {var, ?A, 'Bs@n'},
    SV = {var, ?A, 'Bs@s'},
    AV = {var, ?A, 'Bs@acc'},
    KO = {var, ?A, 'Bs@ko'},
    VO = {var, ?A, 'Bs@vo'},
    Path = {cons, ?A, SV, ?VP},
    %% Only a rebuilt walk binds a validated key or value; the other reads the
    %% entry as it was.
    Out = fun(Ty, Var, In) ->
                  case Rebuilt andalso checked(Ty) of
                      true  -> {Var, Var};
                      false -> {{var, ?A, '_'}, In}
                  end
          end,
    {KPat, KNew} = Out(K, KO, KV),
    {VPat, VNew} = Out(V, VO, EV),
    Next = case Rebuilt of
               false -> {call, ?A, {atom, ?A, W}, [NV, ?VP]};
               true  -> {call, ?A, {atom, ?A, W},
                         [NV, ?VP, {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, put}},
                                    [KNew, VNew, AV]}]}
           end,
    VStep = case checked(V) of
                true  -> dom_step(maps:get(V, Table), EV, VPat, Path, SV, Next, Err, 2);
                false -> Next
            end,
    KStep = case checked(K) of
                true  -> dom_step(maps:get(K, Table), KV, KPat, Path, SV, VStep, Err, 1);
                false -> VStep
            end,
    ValPat = case checked(V) orelse Rebuilt of
                 true  -> EV;
                 false -> {var, ?A, '_'}
             end,
    {Params, Done} = case Rebuilt of
                         false -> {[IT, ?VP], {atom, ?A, ok}};
                         true  -> {[IT, ?VP, AV], {tuple, ?A, [{atom, ?A, ok}, AV]}}
                     end,
    {function, ?A, W, length(Params),
     [{clause, ?A, Params, [],
       [{'case', ?A, {call, ?A, {remote, ?A, {atom, ?A, maps}, {atom, ?A, next}}, [IT]},
         [{clause, ?A, [{atom, ?A, none}], [], [Done]},
          {clause, ?A, [{tuple, ?A, [KV, ValPat, NV]}], [],
           [{match, ?A, SV, {call, ?A, {atom, ?A, key_name()}, [KV]}},
            KStep]}]}]}]}.

%% A failed entry with an unspellable key blames the map, not its child.
dom_step(Validator, Value, OkPat, Path, SV, Continue, Err, N) ->
    EV = {var, ?A, list_to_atom("Bs@e" ++ integer_to_list(N))},
    {'case', ?A, {call, ?A, {atom, ?A, Validator}, [Value, Path]},
     [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, OkPat]}], [], [Continue]},
      {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, {var, ?A, '_'}]}],
       [[{op, ?A, '=:=', SV, {atom, ?A, none}}]], [Err]},
      {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
       [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}.

key_name()       -> 'bs@validate@key'.
bare_name()      -> 'bs@validate@bare'.
bare_rest_name() -> 'bs@validate@bare@rest'.

%% Atom path spelling must match `bs_types:atom_str/1`. Binary keys need valid
%% UTF-8; unspellable keys return `none`.
key_forms() ->
    KV = {var, ?A, 'Bs@k'},
    AV = {var, ?A, 'Bs@a'},
    LV = {var, ?A, 'Bs@l'},
    C  = {var, ?A, 'Bs@c'},
    R  = {var, ?A, 'Bs@r'},
    Ch = fun(X) -> {integer, ?A, X} end,
    Seg = fun(Parts) ->
                  {call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, iolist_to_binary}},
                   [lists:foldr(fun(P, Acc) -> {cons, ?A, P, Acc} end, {nil, ?A},
                                [Ch($[) | Parts] ++ [Ch($])])]}
          end,
    Between = fun(Lo, Hi) -> [{op, ?A, '>=', C, Ch(Lo)}, {op, ?A, '=<', C, Ch(Hi)}] end,
    [{function, ?A, key_name(), 1,
      [{clause, ?A, [KV], [[guard_call(is_integer, [KV])]],
        [Seg([{call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, integer_to_list}},
               [KV]}])]},
       {clause, ?A, [KV], [[guard_call(is_atom, [KV])]],
        [{match, ?A, AV,
          {call, ?A, {remote, ?A, {atom, ?A, erlang}, {atom, ?A, atom_to_list}}, [KV]}},
         {'case', ?A, {call, ?A, {atom, ?A, bare_name()}, [AV]},
          [{clause, ?A, [{atom, ?A, true}], [], [Seg([Ch($:), AV])]},
           {clause, ?A, [{atom, ?A, false}], [], [Seg([Ch($:), Ch($'), AV, Ch($')])]}]}]},
       {clause, ?A, [KV], [[guard_call(is_binary, [KV])]],
        [{'case', ?A,
          {call, ?A, {remote, ?A, {atom, ?A, unicode}, {atom, ?A, characters_to_list}},
           [KV, {atom, ?A, utf8}]},
          [{clause, ?A, [LV], [[guard_call(is_list, [LV])]], [Seg([Ch($"), KV, Ch($")])]},
           {clause, ?A, [{var, ?A, '_'}], [], [{atom, ?A, none}]}]}]},
       {clause, ?A, [{var, ?A, '_'}], [], [{atom, ?A, none}]}]},
     {function, ?A, bare_name(), 1,
      [{clause, ?A, [{cons, ?A, C, R}], [Between($a, $z)],
        [{call, ?A, {atom, ?A, bare_rest_name()}, [R]}]},
       {clause, ?A, [{var, ?A, '_'}], [], [{atom, ?A, false}]}]},
     {function, ?A, bare_rest_name(), 1,
      [{clause, ?A, [{nil, ?A}], [], [{atom, ?A, true}]},
       {clause, ?A, [{cons, ?A, C, R}],
        [Between($a, $z), Between($A, $Z), Between($0, $9), [{op, ?A, '=:=', C, Ch($_)}]],
        [{call, ?A, {atom, ?A, bare_rest_name()}, [R]}]},
       {clause, ?A, [{var, ?A, '_'}], [], [{atom, ?A, false}]}]}].

map_clauses(top, _Name, _Table, _Conv, _Err) ->
    [{clause, ?A, [{var, ?A, '_'}], [[guard_call(is_map, [?VV])]], [ok_expr()]}];
map_clauses(Members, Name, Table, Conv, Err) ->
    lists:append([case C of
                      {lit, Key, Tagged} -> lit_clauses(Key, Tagged, Table);
                      _                  -> [map_case(C, Name, Table, Conv, Err)]
                  end || C <- map_cases(Members)]).

%% One clause per literal, handing the map to the member that literal names
%% and returning what it returns, filled or not. Then a map whose tag names
%% no member, and a map with no tag: both blamed at the tag, expecting the
%% tags. A member's validator has one map member, so F70 names its keys.
lit_clauses(Key, Tagged, Table) ->
    Tags = bs_types:to_string(bs_types:union([bs_types:str_lit(S)
                                              || {Strs, _} <- Tagged, S <- Strs])),
    AtTag = fun(Reason) ->
                    error_at({cons, ?A, bin_str(field_seg(Key)), ?VP}, Tags, Reason)
            end,
    TagIs = fun(Value) -> {map, ?A, [{map_field_exact, ?A, key_lit(Key, ?A), Value}]} end,
    [{clause, ?A, [TagIs(key_lit(S, ?A))], [],
      [{call, ?A, {atom, ?A, maps:get(member_ty(M), Table)}, [?VV, ?VP]}]}
     || {Strs, M} <- Tagged, S <- Strs]
    ++ [{clause, ?A, [TagIs({var, ?A, '_'})], [], [AtTag(mismatch)]},
        {clause, ?A, [{var, ?A, '_'}], [[guard_call(is_map, [?VV])]], [AtTag(missing)]}].

%% Domain maps exclude `Kind`; only non-`term` keys or values need a walk.
map_case({one, none, {dom, K, V}}, Name, _Table, Conv, _Err) ->
    Guard = [[guard_call(is_map, [?VV]),
              {op, ?A, 'not', guard_call(is_map_key, [{atom, ?A, 'Kind'}, ?VV])}]],
    Body = case checked(K) orelse checked(V) of
               false -> ok_expr();
               true  -> dom_walk_call(Name, dom_rebuilt({K, V}, Conv))
           end,
    {clause, ?A, [{var, ?A, '_'}], Guard, [Body]};
map_case({any, Ms}, _Name, Table, Conv, Err) ->
    {clause, ?A, [{var, ?A, '_'}], [[guard_call(is_map, [?VV])]],
     [alternatives(tries([member_ty(M) || M <- Ms], Table), Conv, Err)]};
map_case({one, Fixed, {Kind, Fs}}, _Name, Table, Conv, _Err) ->
    Pairs = [{K, maps:get(K, Fs)} || K <- lists:sort(maps:keys(Fs))],
    Slots = [map_slot(K, Fixed, T, I) || {I, {K, T}} <- indexed(Pairs)],
    Pat   = {map, ?A, [{map_field_exact, ?A, key_lit(K, ?A), V}
                       || {{K, _}, V} <- lists:zip(Pairs, Slots)]},
    Steps = [{T, V, bin_str(field_seg(K)), K}
             || {{K, T}, V} <- lists:zip(Pairs, Slots),
                K =/= Fixed, checked(T)],
    Rebuild = fun(Outs) ->
                      {map, ?A, ?VV, [{map_field_exact, ?A, key_lit(K, ?A), O}
                                      || {K, O} <- Outs]}
              end,
    {clause, ?A, [Pat], closed_guard(Kind, length(Pairs)),
     [chain(Steps, Table, Conv, Rebuild)]};
map_case({alts, Ms = [{Kind, Fs} | _]}, _Name, Table, Conv, Err) ->
    Keys = lists:sort(maps:keys(Fs)),
    Pat  = {map, ?A, [{map_field_exact, ?A, key_lit(K, ?A), {var, ?A, '_'}}
                      || K <- Keys]},
    {clause, ?A, [Pat], closed_guard(Kind, length(Keys)),
     [alternatives(tries([member_ty(M) || M <- Ms], Table), Conv, Err)]}.

map_slot(Key, Key, Ty, _I) ->
    {tag, A} = tag_of(Ty),
    {atom, ?A, A};
map_slot(_Key, _Fixed, Ty, I) -> component_var("Bs@f", I, Ty).

%% Map patterns allow extra keys; closed members require `map_size/1` too.
closed_guard(closed, N) ->
    [[{op, ?A, '=:=', {call, ?A, {atom, ?A, map_size}, [?VV]}, {integer, ?A, N}}]];
closed_guard(open, _N) ->
    [].

%% Return the first child failure unchanged to preserve its deeper blame.
%% A child that may be filled binds what it returns, and `Rebuild` puts those
%% back in place of what was handed in; with none, the term is returned as is.
chain(Steps, Table, Conv, Rebuild) -> chain(Steps, Table, Conv, Rebuild, 1, []).

chain([], _Table, _Conv, _Rebuild, _N, []) -> ok_expr();
chain([], _Table, _Conv, Rebuild, _N, Outs) ->
    {tuple, ?A, [{atom, ?A, ok}, Rebuild(lists:reverse(Outs))]};
chain([{SubTy, Value, Segment, Slot} | Rest], Table, Conv, Rebuild, N, Outs) ->
    EV = {var, ?A, list_to_atom("Bs@e" ++ integer_to_list(N))},
    {OkPat, Outs1} = case lists:member(SubTy, Conv) of
                         true  -> OV = {var, ?A, list_to_atom("Bs@o" ++ integer_to_list(N))},
                                  {OV, [{Slot, OV} | Outs]};
                         false -> {{var, ?A, '_'}, Outs}
                     end,
    {'case', ?A,
     {call, ?A, {atom, ?A, maps:get(SubTy, Table)},
      [Value, {cons, ?A, Segment, ?VP}]},
     [{clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, OkPat]}], [],
       [chain(Rest, Table, Conv, Rebuild, N + 1, Outs1)]},
      {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, EV]}], [],
       [{tuple, ?A, [{atom, ?A, error}, EV]}]}]}.

%% Discard failed alternatives' paths: they describe shapes the value was never
%% required to have. Blame this node if every alternative fails. An
%% alternative that may be filled answers with the value it returned.
alternatives([], _Conv, Err) -> Err;
alternatives([{Ty, Validator} | Rest], Conv, Err) ->
    OV = {var, ?A, 'Bs@ao'},
    Ok = case lists:member(Ty, Conv) of
             true  -> pass_ok(OV);
             false -> {clause, ?A, [{tuple, ?A, [{atom, ?A, ok}, {var, ?A, '_'}]}], [],
                       [ok_expr()]}
         end,
    {'case', ?A, {call, ?A, {atom, ?A, Validator}, [?VV, ?VP]},
     [Ok,
      {clause, ?A, [{tuple, ?A, [{atom, ?A, error}, {var, ?A, '_'}]}], [],
       [alternatives(Rest, Conv, Err)]}]}.

%% Each alternative with the validator to ask. Under a wire twin (F73) every
%% alternative is asked for the value as it is, by its shared validator,
%% before any is asked to read an integer as a float: `{ "v": int } |
%% { "v": float }` holds `1` as it is, whichever member is asked first.
tries(Tys, Table = #{shared := Shared}) ->
    [{Ty, maps:get(Ty, Shared)} || Ty <- Tys]
    ++ [{Ty, maps:get(Ty, Table)} || Ty <- Tys, maps:get(Ty, Table) =/= maps:get(Ty, Shared)];
tries(Tys, Table) ->
    [{Ty, maps:get(Ty, Table)} || Ty <- Tys].

%% The types `alternatives/3` is handed at `Ty`.
tried(Ty) ->
    #{tuples := Ts, maps := Ms} = bs_types:unfold(Ty),
    [bs_types:tuple(P) || Ts =/= top, {alts, Ps} <- tuple_cases(Ts), P <- Ps]
    ++ [member_ty(M) || Ms =/= top, {Kind, Members} <- map_cases(Ms),
                        Kind =:= alts orelse Kind =:= any, M <- Members].

%% Unchecked components use `_` to avoid unused-variable warnings.
component_var(Prefix, I, Ty) ->
    case checked(Ty) of
        true  -> {var, ?A, list_to_atom(Prefix ++ integer_to_list(I))};
        false -> {var, ?A, '_'}
    end.

indexed(L) -> lists:zip(lists:seq(1, length(L)), L).

bin_str(S) ->
    {bin, ?A, [{bin_element, ?A, {string, ?A, lists:flatten(S)}, default, default}]}.

guard_call(F, Args) -> {call, ?A, {atom, ?A, F}, Args}.

%% Preserve first-appearance order for stable emitted modules.
group_by(KeyFun, Items) ->
    lists:foldl(fun(I, Acc) ->
                        K = KeyFun(I),
                        case lists:keyfind(K, 1, Acc) of
                            false   -> Acc ++ [{K, [I]}];
                            {K, Is} -> lists:keyreplace(K, 1, Acc, {K, Is ++ [I]})
                        end
                end, [], Items).

%%% --- Serialisation ---
%%%
%%% `erlc +from_abstr` compiles these text forms without an `.erl` file.

%% `~p` can print byte lists as quoted strings. Declare Latin-1 so `erlc`'s
%% default UTF-8 decoding cannot change non-ASCII bytes.
to_abstr(Forms) ->
    iolist_to_binary(["%% coding: latin-1\n"
                      | [io_lib:format("~p.~n", [F]) || F <- Forms]]).
