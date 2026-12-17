%%% The checker: declarations, scope, exhaustiveness and clause bodies.
%%% Exhaustiveness subtracts each clause's matched type from the declared
%%% input; a signature is required to supply that input. Translatable guards
%%% narrow the subtraction; other guards leave only the pattern's contribution.
%%% `bs_emit` shares this module's resolver and tables.

-module(bs_check).

-export([check/1, check/2]).
%% `check/2` is the single-source case of the `check_dir/3` declaration pass.
-export([check_dir/2, check_dir/3]).
%% `bsc` builds imports from modules already checked in this invocation.
-export([exports_of/1, exports_of/2, exports_of/3, private_of/1, types_of/3, hinted/2]).
%% The emitter publishes polymorphic signatures under the erased environment.
-export([polys_of/2, erased_env/2, type_source/1]).
%% F64: which records implement a protocol, for a dependent's World entry, and
%% whether a name is a protocol's, for `bs_diag`'s reserved-name wording.
-export([implements_of/3, is_protocol/1]).
%% The emitter shares type resolution and qualified record tags here.
-export([resolve/2, qualified/2, record_fields/1, view_pattern/3]).
%% The emitter subtracts clause-head guarantees from the declared refinement so
%% boundary guards check only the remainder.
-export([clause_accepts/2]).
%% The emitter lowers each reserved call to its row's target and emits only
%% operations admitted by the checker.
-export([reserved_qualifiers/0, reserved_table/0, standard_target/1, standard_order/1,
         guard_rows/0]).
%% The emitter builds `ParseAtom<T>` arms from the admitted member list.
-export([parse_atom_members/1, built_obligations/0, codegen_obligations/0]).
%% The emitter renames what a switch arm binds and keeps what it only reads.
-export([pattern_vars/1]).

%% Fault injection reaches otherwise unreachable branches in `as_pasted/2` and
%% `declared_text/2`.
-ifdef(TEST).
-export([as_pasted/2, declared_text/2, declarations_pasted/3, declared_records/6]).
-endif.

%% Keep record field positions stable: `bs_emit` reads them with `element/2`
%% (`element(5, F)` is `params`). Append fields after `tvars`.
%% `block` is `none`, or the positions of the arms of the clause block the
%% function was written as (ticket 110). `shown` is the name a diagnostic
%% prints for a protocol implementation, whose own name is its export (F64).
-record(fn, {name, line, ret, params, clauses = [], vis = private, tvars = [],
             block = none, carried = none, shown = undefined}).

%% `resolve/2` reads only `types`; the emitter passes that map directly.
%% `params` holds every `{Name, ResolvedType}` so diagnostics can suggest
%% complete clause heads.
-record(ctx, {types = #{}, callees = #{}, ret, fname, arity = 0, binds = #{},
              params = [],
              imports = #{},
              %% Polymorphic return templates use the same keys as `callees`.
              polys = #{},
              %% Own type variables prevent codegen obligations over unresolved
              %% types.
              tvars = [],
              %% F64: `{Protocol, Tag} => {Module, Record, Elem, RecordType}`
              %% for every record that implements a protocol, here or in an
              %% imported module (`local_impls/3`).
              impls = #{},
              %% F86: a test's emitted function name to the test's own name.
              tests = #{}}).

%% A comprehension's generator while its `when`s are read (F65): its pattern's
%% type and binders, the domain it bound, the scope its `when`s are checked in,
%% and their conjunction so far.
-record(comp_gen, {pty, binds, domain, guard_scope, guard = none}).

%%% Entry point

%% Returns {ok, Module, [Diagnostic]} | {error, [Diagnostic]}.
check(Decls) -> check(Decls, #{}).

%% `World` maps module atoms to checked exports, behaviours and resolved types.
%% `bsc` supplies modules checked in this invocation; nothing is read from
%% disk.
check(Decls, World) ->
    case check_dir([{undefined, Decls}], World, undefined) of
        {ok, Module, Tagged} -> {ok, Module, [D || {_, D} <- Tagged]};
        {error, Tagged}      -> {error, [D || {_, D} <- Tagged]}
    end.

%%% Checking a directory
%%% The declaration pass covers the whole directory; functions are checked per
%%% file to preserve diagnostic paths. A name alone cannot identify a file
%%% because different arities may live in different files. `Expect` is the
%%% module atom computed by `bsc` from the directory path, or `undefined` for
%%% callers without a path.
%%% Rationale: compiler/features/F15-module-is-a-directory.md.

check_dir(Sources, World) -> check_dir(Sources, World, undefined).

check_dir(Sources, World, Expect) ->
    %% Unknown-type errors can suggest a `using` from the reachable world.
    with_type_hints(World, fun() -> check_dir1(Sources, World, Expect) end).

check_dir1(Sources0, World, Expect) ->
    {Imports, Env} = declared(Sources0, World, Expect, strict),
    %% F64: an `implements` block becomes the function it defines, after
    %% `declared/4` has refused it by kind.
    Sources1 = [{P, desugar_implements(D)} || {P, D} <- Sources0],
    %% F86: a test becomes the public `'<name>_test'/0` EUnit runs, after
    %% `--api` and `declared/4` have read the decls without it.
    {Sources, TestDiags, TestNames} = desugar_tests(Sources1),
    Decls = lists:append([D || {_, D} <- Sources]),
    Module = module_name(Decls),
    PerFile = [{P, collect(D)} || {P, D} <- Sources],
    Foreigns = foreign_wrappers(Decls, Env),
    Ctx = #ctx{types = Env, callees = callees(Decls, Env, Imports),
               polys = polys(Decls, Env, Imports),
               imports = Imports,
               impls = maps:merge(world_impls(World),
                                  local_impls(lists:append([D || {_, D} <- Sources0]),
                                              Module, Env))},
    Tagged0 = TestDiags ++ [T || {P, Fs} <- PerFile,
                                 T <- check_file(P, Fs, Ctx#ctx{tests = TestNames})],
    %% Internal notes travel through the diagnostic channel; remove them before
    %% printing diagnostics.
    {Notes, Tagged} = lists:partition(
                        fun({_, D}) -> is_note(D) end,
                        Tagged0),
    %% A module is a directory, so a note is keyed by its file as well as by
    %% what names the node within it: two files may hold a node at one line and
    %% column, and each numbers its valves afresh. A note keyed without its
    %% file reaches the sibling's node (ENG-576).
    Keyed = fun(Kind) ->
                    maps:from_list([{{Path, K}, V}
                                    || {Path, {NoteKind, K, V}} <- Notes, NoteKind =:= Kind])
            end,
    %% The dead stop arms of each valve, by the valve's error binder.
    Prunes = Keyed(prune),
    %% A bare name's resolved arity, by the token's position; the emitter
    %% writes `fun Name/Arity` from it.
    Fnames = Keyed(fname),
    %% The `/` sites between two floats, by the operator's position. The
    %% emitter lowers these to BEAM `/` and every other `/` to `div`.
    Fdivs = Keyed(fdiv),
    %% F60: projections the checker resolved onto a view's tuple position.
    Vprojs = Keyed(vproj),
    %% F64: each protocol call's targets, `[{Tag, Module, Function}]`.
    Pcalls = Keyed(pcall),
    %% F66: each template hole's part, by the hole's `{`.
    Iholes = Keyed(ihole),
    %% F82: the row each call to an operation with kinds was typed under.
    Erows = Keyed(erow),
    PerFile1 = [{P, prune_valves(Fs, P, Prunes)} || {P, Fs} <- PerFile],
    Fns1 = lists:append([Fs || {_, Fs} <- PerFile1]),
    case [D || {_, D} <- Tagged, element(1, D) =:= error] of
        []     -> behaviours_satisfied(Decls),
                  {ok, #{module => Module, functions => Fns1, env => Env,
                         %% The emitter places file attributes before each
                         %% file's functions.
                         files => PerFile1,
                         %% The emitter retains atoms from all declared types
                         %% in the chunk. Opaque alias variables preserve
                         %% literals that `term` would absorb.
                         declared_types => declared_types(Decls, Env),
                         behaviours => [B || {behaviour, _, B} <- Decls],
                         %% The emitter consumes imports resolved at check
                         %% time.
                         imports => resolved_funs(Imports, local_keys(Decls)),
                         %% The emitter writes full module atoms for short
                         %% names.
                         qmods => resolved_mods(Imports),
                         %% Remote callback names depend on each callee's
                         %% declared behaviours.
                         remote_names => remote_names(World),
                         %% The emitter uses the `e_foreign_call` triple to
                         %% find calls requiring `try`.
                         foreigns => Foreigns,
                         fnames => Fnames,
                         fdivs => Fdivs,
                         vprojs => Vprojs,
                         pcalls => Pcalls,
                         iholes => Iholes,
                         erows => Erows}, Tagged};
        _Fatal -> {error, Tagged}
    end.

%% Raised function errors retain their source file. Pathless `check/2` callers
%% receive bare tuples.
check_file(undefined, Fns, Ctx) ->
    [{undefined, in_test(F, shown_names(as_block_arms(F, D)), Ctx)}
     || F <- Fns, {_, Ds} <- [check_fn(F, Ctx)], D <- Ds];
check_file(Path, Fns, Ctx) ->
    try [{Path, in_test(F, shown_names(as_block_arms(F, D)), Ctx)}
         || F <- Fns, {_, Ds} <- [check_fn(F, Ctx)], D <- Ds]
    catch
        error:Reason when is_tuple(Reason), element(1, Reason) =/= in_file ->
            erlang:error({in_file, Path, Reason})
    end.

%% Ticket 110: a diagnostic that prints a clause to paste prints an arm for a
%% function written as a block. Which diagnostics print one is `bs_diag`'s to
%% say; it renders `in_block` with the head name left out. Every other
%% diagnostic, and every internal note, passes through.
as_block_arms(#fn{block = none, carried = none}, D) ->
    D;
as_block_arms(F, {Sev, L, Fn, P} = D) when is_tuple(P) ->
    case bs_diag:prints_a_head(element(1, P)) of
        %% Ticket 134: a second clause makes a function with its body on its
        %% signature a block, so the clause it is offered is an arm as well.
        true when F#fn.block =:= none -> {Sev, L, Fn, {in_carried, P}};
        true  -> {Sev, L, Fn, {in_block, P}};
        false -> D
    end;
as_block_arms(_F, D) ->
    D.

%%% Directory declarations

%% Files without a module declaration inherit the directory's module.
one_module_per_directory(_Sources, undefined) -> ok;
one_module_per_directory(Sources, _Expect) ->
    Declared = [{P, N, L} || {P, D} <- Sources, {module, L, N} <- D],
    case lists:usort([N || {_, N, _} <- Declared]) of
        []  -> erlang:error({no_module_declaration,
                             [P || {P, _} <- Sources, is_list(P)]});
        [_] -> ok;
        _   -> erlang:error({module_disagreement, lists:sort(Declared)})
    end.

%% `index.bs` excludes functions, including foreign signatures.
no_function_in_index(Path, Decls) when is_list(Path) ->
    case filename:basename(Path) of
        "index.bs" ->
            %% F64: an `implements` block holds an operation's clauses, so it
            %% is refused here as a function is, under the operation's name.
            Impls = [{index_refusal_name(P), L} || {implements, L, P, _, _, _} <- Decls],
            %% F86: a test compiles to a function, and is refused in its
            %% own words.
            Tests = [{{test, test_name(N)}, L} || {test, L, N, _} <- Decls],
            case Impls ++ Tests ++ [{N, L} || {signature, L, N, _, _, _, _} <- Decls] of
                %% `resolve_error/2` unwraps this file attribution and
                %% re-dispatches.
                [{{test, Name}, L} | _] ->
                    erlang:error({in_file, Path, {test_in_index, Name, L}});
                [{N, L} | _] ->
                    erlang:error({in_file, Path, {function_in_index, N, L}});
                []           -> ok
            end;
        _ -> ok
    end;
no_function_in_index(_Path, _Decls) -> ok.

%% `bsc` computes `Expect` from the directory path.
module_matches_path(_Module, _Sources, undefined) -> ok;
module_matches_path(Module, _Sources, Module) -> ok;
module_matches_path(Module, Sources, Expect) ->
    %% The fallback must be `{1, 1}`: `bs_diag` requires both line and column
    %% when the file has no module declaration.
    Line = case [L || {_, D} <- Sources, {module, L, N} <- D, N =:= Module] of
               [L | _] -> L;
               []      -> {1, 1}
           end,
    erlang:error({module_path_mismatch, Module, Expect, Line}).

%% Only whole module names are reserved; a path segment such as `List` in
%% `Shop.Collections.List` is legal.
reserved_module_name(Module, Sources) ->
    %% A protocol's name qualifies its operations as a reserved qualifier does
    %% (F64), so a module of that name would never be reached.
    case lists:member(Module, reserved_qualifiers() ++ maps:keys(protocol_table())) of
        false -> ok;
        true  ->
            %% The fallback must include both line and column for `bs_diag`.
            Line = case [L || {_, D} <- Sources, {module, L, N} <- D,
                              N =:= Module] of
                       [L | _] -> L;
                       []      -> {1, 1}
                   end,
            erlang:error({reserved_module_name, Module, Line})
    end.

%% Missing callbacks are declaration errors. Only presence is checked here;
%% Dialyzer checks types against OTP's `-callback` declarations.
behaviours_satisfied(Decls) ->
    Defined = [{N, length(Ps)} || {signature, _, N, _, Ps, _, _} <- Decls],
    [case bs_otp:missing(N, Defined) of
         []      -> ok;
         Missing -> erlang:error({behaviour_not_satisfied, L, N, Missing})
     end || {behaviour, L, N} <- Decls],
    ok.

module_name(Decls) ->
    case [N || {module, _, N} <- Decls] of
        [N | _] -> N;
        []      -> 'Main'
    end.

%%% The module system

%% Duplicates are keyed by name and arity to allow overloading. Check before
%% exhaustiveness can merge duplicate signatures and report unreachable
%% clauses.
name_redeclared(Decls) ->
    Sigs = [{{N, length(Ps)}, L} || {signature, L, N, _, Ps, _, _} <- Decls],
    Grouped = lists:foldl(fun({K, L}, Acc) ->
                                  maps:update_with(K, fun(Ls) -> [L | Ls] end, [L], Acc)
                          end, #{}, Sigs),
    case [{N, A, lists:min(Ls)} || {{N, A}, Ls} <- maps:to_list(Grouped), length(Ls) > 1] of
        []                  -> ok;
        [{N, A, L} | _]     -> erlang:error({name_redeclared, N, A, L})
    end.

%%% Visibility

%% The parser marks unannotated signatures `none`. Only `public` is exported;
%% testing for absence of `private` would export unannotated signatures.

%% OTP calls require exports; `-behaviour` has no runtime effect. Require
%% public visibility only for callbacks of this module's declared behaviours.
private_callback(Decls) ->
    Behaviours = [B || {behaviour, _, B} <- Decls],
    Private = [{N, length(Ps), L} || {signature, L, N, _, Ps, V, _} <- Decls, V =/= public],
    case [{N, A, L, Otp} || {N, A, L} <- Private,
                            Otp <- [bs_otp:callback_name(N, A, Behaviours)],
                            Otp =/= none] of
        []                    -> ok;
        [{N, A, L, Otp} | _]  -> erlang:error({private_callback, N, A, Otp, L})
    end.

%%% The declaration pass
%%% A compile and `bsc --api` both refuse a module through `declared/4`, so a
%%% refusal added here reaches both; one wired beside it reaches only one.
%%% Order decides which diagnostic a module with several faults reports.
%%% `behaviours_satisfied/1` is the one declaration check outside it: a compile
%%% runs it after the bodies so their errors are not hidden, and `exports_of/3`,
%%% which checks no bodies, runs it straight after this list.

declared(Sources, World, Expect, Mode) ->
    Decls = lists:append([D || {_, D} <- Sources]),
    one_module_per_directory(Sources, Expect),
    [no_function_in_index(P, D) || {P, D} <- Sources],
    compiler_known_redeclared(Decls),
    compiler_known_function(Decls),
    implements_refused(Decls),
    %% Imports must precede the type environment: local declarations may refer
    %% to imported records and aliases.
    Self = module_name(Decls),
    Imports = import_env(Decls, Self, World, Mode),
    Env = type_env(Decls, Imports, World),
    %% Refuse collapsed failure channels before later diagnostics can describe
    %% the collapsed type.
    collapse_refused(Decls, Env),
    %% Refuse undecidable foreign returns before `foreign_wrappers/2` calls
    %% `error_members/1`, which requires non-recursive members.
    foreign_rets_decidable(Decls, Env),
    %% Scan bodies for `ToJson<T>` and `FromJson<T>` refusals: `--api` does
    %% not type bodies.
    wire_form_refused(Decls ++ implementation_clauses(Decls), Env),
    %% F64: a block's type arguments resolve here, so `--api` refuses
    %% `Enumerable<Nope>` as a compile does.
    [at_loc(L, fun() -> resolve(T, Env) end)
     || {implements, L, _, TArgs, _, _} <- Decls, T <- TArgs],
    %% Reserved-name checks precede path checks so the reserved-name diagnostic
    %% is independent of the directory.
    reserved_module_name(Self, Sources),
    module_matches_path(Self, Sources, Expect),
    name_redeclared(Decls),
    private_callback(Decls),
    {Imports, Env}.

%% `private_of/1` distinguishes private callees from unknown names in
%% cross-module diagnostics.
exports_of(Decls) -> exports_of(Decls, #{}).

%% `one_module_per_directory/2` passes an `undefined` expectation and
%% `no_function_in_index/2` an `undefined` path, so a pathless caller skips
%% both, and `module_matches_path/3` too.
exports_of(Decls, World) -> exports_of([{undefined, Decls}], World, undefined).

%% Resolve imported types as compilation does, but skip unknown imports: `bsc
%% --api` reads available declarations without building dependencies.
exports_of(Sources, World, Expect) ->
    Decls = lists:append([D || {_, D} <- Sources]),
    {_, Env} = declared(Sources, World, Expect, lenient),
    behaviours_satisfied(Decls),
    maps:from_list([{{N, length(Ps)},
                     at_loc(L, fun() -> erased_sig(Ps, R, TV, Env) end)}
                    || {signature, L, N, R, Ps, V, TV} <- Decls, V =:= public]).

%% Build public polymorphic templates under the same environment as
%% `exports_of/2`, so dependents resolve names consistently.
polys_of(Decls, World) ->
    Self = module_name(Decls),
    Imports = import_env(Decls, Self, World, lenient),
    Env = type_env(Decls, Imports, World),
    maps:from_list([{{N, length(Ps)},
                     at_loc(L, fun() -> template(TV, Ps, R, Env) end)}
                    || {signature, L, N, R, Ps, V, TV} <- Decls,
                       V =:= public, TV =/= []]).

%% Dependents receive every declared type under its qualified name and, with a
%% module-tier import, its bare name. Ground types retain producer tags.
%% Qualify references in parametric templates to the producer's declarations
%% and imports; leave template parameters untouched.
%% Rationale: compiler/features/F44-type-names-cross-using.md.
types_of(Decls, Self, World) ->
    Imports = import_env(Decls, Self, World, lenient),
    Env = type_env(Decls, Imports, World),
    Own = declared_type_names(Decls),
    %% Qualify references to the producer's unqualified imports too.
    Theirs = [{N, qualified(M, N)}
              || {N, [M]} <- maps:to_list(maps:get(types, Imports))],
    Rename = maps:from_list(Theirs ++ [{N, qualified(Self, N)} || N <- Own]),
    maps:from_list([{N, crossing(maps:get(N, Env), Rename)} || N <- Own]).

%% Opaque alias variables preserve literals for the emitted atom chunk.
declared_types(Decls, Env) ->
    [resolve(Body, opaque_env(Params, Env)) || {type_alias, _, _, Params, Body} <- Decls]
        ++ [resolve({t_ref, N}, Env) || {type_refined, _, N, _, _} <- Decls]
        ++ [resolve({t_ref, N}, Env) || {record_decl, _, N, _} <- Decls].

declared_type_names(Decls) ->
    [N || {type_alias, _, N, _, _} <- Decls]
        ++ [N || {type_refined, _, N, _, _} <- Decls]
        ++ [N || {record_decl, _, N, _} <- Decls].

crossing({parametric, Params, Body}, Rename) ->
    {parametric, Params, qualify_refs(Body, maps:without(Params, Rename))};
crossing(T, _Rename) ->
    T.

qualify_refs({t_ref, N} = T, Rename) ->
    case maps:find(N, Rename) of
        {ok, Q} -> {t_ref, Q};
        error   -> T
    end;
qualify_refs({t_generic, N, Args}, Rename) ->
    {t_generic, maps:get(N, Rename, N), [qualify_refs(A, Rename) || A <- Args]};
qualify_refs({t_union, Ms}, Rename) ->
    {t_union, [qualify_refs(M, Rename) || M <- Ms]};
qualify_refs({t_tuple, Cs}, Rename) ->
    {t_tuple, [qualify_refs(C, Rename) || C <- Cs]};
qualify_refs({t_map, Fields}, Rename) ->
    {t_map, [{field, F, qualify_refs(T, Rename)} || {field, F, T} <- Fields]};
qualify_refs({t_map_open, Fields}, Rename) ->
    {t_map_open, [{field, F, qualify_refs(T, Rename)} || {field, F, T} <- Fields]};
qualify_refs({t_refined, L, Base, Pred}, Rename) ->
    {t_refined, L, qualify_refs(Base, Rename), Pred};
qualify_refs(T, _Rename) ->
    T.

%%% Unknown-type hints
%%% `resolve/3` knows only the current environment; `hinted/2` uses the world
%%% to distinguish missing imports, missing types and unreachable modules.
%%% Preserve position and file wrappers when rewriting errors.

with_type_hints(World, Fun) ->
    try Fun()
    catch
        error:Reason:S when is_tuple(Reason) ->
            erlang:raise(error, hinted(Reason, World), S)
    end.

hinted({at, Loc, R}, World)     -> {at, Loc, hinted(R, World)};
hinted({in_file, P, R}, World)  -> {in_file, P, hinted(R, World)};
hinted({unknown_type, N}, World) ->
    case split_qualified(N) of
        {Mod, Name} ->
            case reachable(Mod, World) of
                []      -> {type_module_not_imported, Mod, Name};
                [Full]  -> {unknown_type_in_module, Full, Name};
                [_ | _] -> {unknown_type, N}
            end;
        bare ->
            case suppliers(N, World) of
                []   -> {unknown_type, N};
                Mods -> {unknown_type, N, Mods}
            end
    end;
hinted(R, _World) -> R.

split_qualified(N) ->
    case string:split(atom_to_list(N), ".", trailing) of
        [Mod, Name] -> {list_to_atom(Mod), list_to_atom(Name)};
        _           -> bare
    end.

%% Exact and suffix module matches are diagnostic suggestions only; this lookup
%% imports nothing.
reachable(Mod, World) ->
    Suffix = "." ++ atom_to_list(Mod),
    lists:sort([M || M <- maps:keys(World),
                     M =:= Mod orelse
                         lists:suffix(Suffix, atom_to_list(M))]).

suppliers(N, World) ->
    lists:sort([M || {M, Entry} <- maps:to_list(World),
                     maps:is_key(N, maps:get(types, Entry, #{}))]).

private_of(Decls) ->
    maps:from_keys([{N, length(Ps)} || {signature, _, N, _, Ps, V, _} <- Decls,
                                       V =/= public],
                   true).

%% Import tables use modules checked in this invocation:
%%   funs: {Name, Arity} -> [Module], module-tier imports
%%   mods: Short -> [Module], namespace-tier imports
%%   qual: {q, Mod, Name, Arity} -> Sig, reachable qualified callees
%%   types: Name -> [Module], consumed by `imported_types/2`
%% The resolved path determines the import tier, not its spelling. Compilation
%% refuses unknown imports; `--api` skips them.
import_env(Decls, Self, World, Mode) ->
    Imports = [{L, M} || {import, L, M} <- Decls],
    Known = maps:keys(World),
    lists:foldl(fun({L, M}, Acc) -> add_import(L, M, Self, World, Known, Mode, Acc) end,
                #{funs => #{}, mods => #{}, types => #{}, qual => qual_table(World),
                  polys => poly_table(World),
                  privates => private_table(World), imported => []},
                Imports).

add_import(L, M, Self, World, Known, Mode, Acc) ->
    case maps:is_key(M, World) of
        true  -> add_module_import(M, World, Acc);
        false ->
            %% Namespaces emit nothing. Exclude `Self`: importing its namespace
            %% must not make a module its own dependency.
            case {children(M, Known) -- [Self], Mode} of
                {[], strict}  -> erlang:error({unknown_module, M, L});
                {[], lenient} -> Acc;
                {Children, _} -> add_namespace_import(M, Children, Acc)
            end
    end.

%% Local names take precedence over imports at `unqualified_key/4`.
add_module_import(M, World, Acc) ->
    Entry = maps:get(M, World),
    Exports = maps:get(exports, Entry),
    Funs0 = maps:get(funs, Acc),
    Funs = maps:fold(fun(K, _Sig, F) ->
                             %% Collisions are errors only at use sites.
                             maps:update_with(K, fun(Ms) -> [M | Ms] end, [M], F)
                     end, Funs0, Exports),
    %% Type collisions are also refused at use sites. A missing `types` entry
    %% means the module offers no types.
    Types = maps:fold(fun(N, _T, T0) ->
                              maps:update_with(N, fun(Ms) -> [M | Ms] end, [M], T0)
                      end, maps:get(types, Acc), maps:get(types, Entry, #{})),
    Acc#{funs := Funs, types := Types, imported := [M | maps:get(imported, Acc)]}.

add_namespace_import(Prefix, Children, Acc) ->
    Mods0 = maps:get(mods, Acc),
    Mods = lists:foldl(fun(Child, Ms) ->
                               Short = strip_prefix(Prefix, Child),
                               maps:update_with(Short, fun(L) -> [Child | L] end,
                                                [Child], Ms)
                       end, Mods0, Children),
    Acc#{mods := Mods, imported := Children ++ maps:get(imported, Acc)}.

%% Qualified keys match those resolved by `call/6`.
qual_table(World) ->
    maps:fold(fun(M, #{exports := Ex}, Acc) ->
                      maps:fold(fun({N, A}, Sig, In) ->
                                        In#{{q, M, N, A} => Sig}
                                end, Acc, Ex)
              end, #{}, World).

%% Polymorphic templates use the same keys as `call/6`. A missing `polys` entry
%% means no polymorphic exports.
poly_table(World) ->
    maps:fold(fun(M, Entry, Acc) ->
                      maps:fold(fun({N, A}, Tpl, In) ->
                                        In#{{q, M, N, A} => Tpl}
                                end, Acc, maps:get(polys, Entry, #{}))
              end, #{}, World).

%% Keep private names separate from callable entries in `qual_table/1`, using
%% the same keys.
private_table(World) ->
    maps:fold(fun(M, Entry, Acc) ->
                      maps:fold(fun({N, A}, _, In) -> In#{{q, M, N, A} => true} end,
                                Acc, maps:get(private, Entry, #{}))
              end, #{}, World).

%% Only unambiguous imports reach the emitter. Drop locally declared names so
%% the emitter agrees with `unqualified_key/4`'s local precedence.
resolved_funs(Imports, Local) ->
    maps:fold(fun(K, [M], Acc) ->
                      case lists:member(K, Local) of
                          true  -> Acc;
                          false -> Acc#{K => M}
                      end;
                 (_, _, Acc) -> Acc
              end, #{}, maps:get(funs, Imports, #{})).

local_keys(Decls) ->
    [{N, length(Ps)} || {signature, _, N, _, Ps, _, _} <- Decls].

resolved_mods(Imports) ->
    maps:fold(fun(K, [M], Acc) -> Acc#{K => M};
                 (_, _,   Acc) -> Acc
              end, #{}, maps:get(mods, Imports, #{})).

remote_names(World) ->
    maps:fold(fun(M, #{exports := Ex, behaviours := Bs}, Acc) ->
                      maps:fold(fun({N, A}, _Sig, In) ->
                                        case bs_otp:callback_name(N, A, Bs) of
                                            none -> In;
                                            Otp  -> In#{{M, N, A} => Otp}
                                        end
                                end, Acc, Ex)
              end, #{}, World).

children(Prefix, Known) ->
    P = atom_to_list(Prefix) ++ ".",
    [M || M <- Known, lists:prefix(P, atom_to_list(M))].

strip_prefix(Prefix, Child) ->
    P = atom_to_list(Prefix) ++ ".",
    list_to_atom(lists:nthtail(length(P), atom_to_list(Child))).

%%% Signatures and clauses

collect(Decls) ->
    Blocks = maps:from_list([{{N, A}, Arms} || {clause_block, _, N, A, Arms} <- Decls]),
    Carried = maps:from_list([{{N, A}, {At, Unnamed}}
                              || {carried_body, _, N, A, At, Unnamed} <- Decls]),
    %% Exclude foreign signatures: they have no clauses to check.
    Sigs = [#fn{name = N, line = L, ret = R, params = P, vis = V, tvars = TV,
                block = maps:get({N, length(P)}, Blocks, none),
                carried = maps:get({N, length(P)}, Carried, none),
                shown = impl_op_of(N)}
            || {signature, L, N, R, P, V, TV} <- Decls],
    [F#fn{clauses = [C || C = {clause, _, Name, Ps, _, _} <- Decls,
                          Name =:= F#fn.name,
                          length(Ps) =:= length(F#fn.params)]}
     || F <- Sigs].

%% Foreign signatures are callees even though `collect/1` excludes them. Local
%% keys are `{Name, Arity}`; foreign keys match `e_foreign_call` as `{f,
%% Module, Function, Arity}`. Arity distinguishes overloads.
callees(Decls, Env, Imports) ->
    %% Polymorphic argument checks use the maximal extent; only the return
    %% requires solving type variables.
    Local = [{{N, length(Ps)},
              at_loc(SL, fun() -> erased_sig(Ps, R, TV, Env) end)}
             || {signature, SL, N, R, Ps, _, TV} <- Decls],
    Foreign = [{{f, Mod, N, length(Ps)},
                at_loc(L, fun() -> sig(Ps, R, Env) end)}
               || {foreign, _, Mod, Sigs} <- Decls,
                  {foreign_sig, L, N, R, Ps} <- Sigs],
    maps:merge(maps:get(qual, Imports, #{}),
               maps:from_list(Local ++ Foreign)).

%%% Foreign returns
%%% A foreign return must be decidable by one O(1) BEAM guard. Parameters are
%%% established by their producers and are not checked by this pass. Recursive
%%% types are not unfolded. Refined list elements, map domains and UTF-8
%%% strings require walks; `list<term>` and `map<term, term>` do not. Named
%%% records require a compiler-minted `Kind` absent from Erlang values; inline
%%% map fields can be checked with `map_get`. Check structural offenders before
%%% strings so suggestions address the required walk rather than only replacing
%%% `string` with `binary`.
%%% Rationale: compiler/features/F40-foreign-return-rule.md.

foreign_rets_decidable(Decls, Env) ->
    _ = [foreign_ret_decidable(L, Mod, N, R, Env)
         || {foreign, _, Mod, Sigs} <- Decls,
            {foreign_sig, L, N, R, _Ps} <- Sigs],
    ok.

foreign_ret_decidable(Line, Mod, Fun, Ret, Env) ->
    Ty = resolve(Ret, Env),
    case beyond_one_guard(Ty) of
        none ->
            ok;
        {Why, Name, Fields, At} ->
            erlang:error({foreign_ret_beyond_one_guard, Line, Mod, Fun,
                          declared_text(Ret, Ty), Why, Name, Fields, At})
    end.

%% Returns `none` or `{Why, Name, Fields, At}`. `Fields` supplies the suggested
%% inline record form; `At` selects a whole-return or nested edit.
beyond_one_guard(Ty) ->
    case offender(Ty, structural, whole) of
        none  -> offender(Ty, string, whole);
        Found -> Found
    end.

offender(#{mu := _} = Ty, structural, At) ->
    {recursive, bs_types:rec_name(Ty), none, At};
offender(#{recvar := _} = Ty, structural, At) ->
    {recursive, bs_types:rec_name(Ty), none, At};
offender(#{mu := _}, string, _At) ->
    none;
offender(#{recvar := _}, string, _At) ->
    none;
offender(Ty = #{tuples := Ts, maps := Ms, bins := Bs, funs := Fs}, Pass, At) ->
    first([fun() -> list_offender(Ty, Pass, only(Ty, lists, At)) end,
           fun() -> map_offender(Ms, Pass, only(Ty, maps, At)) end,
           fun() -> tuple_offender(Ts, Pass) end,
           fun() -> bin_offender(Bs, Pass, only(Ty, bins, At)) end,
           fun() -> fun_offender(Fs, Pass, only(Ty, funs, At)) end]).

%% `is_function/2` checks arity, not argument or return types. Only the
%% unrestricted fun part of `term` is guard-decidable.
fun_offender([], _Pass, _At)       -> none;
fun_offender(top, _Pass, _At)      -> none;
fun_offender(_Fs, structural, At)  -> {arrow, none, none, At};
fun_offender(_Fs, string, _At)     -> none.

%% A part inside a union is `inside`, even at the top level; suggesting a
%% whole-type replacement there would discard the union's other members.
only(_Ty, _Part, inside) ->
    inside;
only(Ty, Part, whole) ->
    Alone = (bs_types:none())#{Part => maps:get(Part, Ty)},
    case bs_types:is_subtype(Ty, Alone) of
        true  -> whole;
        false -> inside
    end.

first([])       -> none;
first([F | Fs]) ->
    case F() of
        none  -> first(Fs);
        Found -> Found
    end.

%% List spines require element-type inspection, except `[]`, which has no
%% elements and is decided by exact equality.
list_offender(Ty, structural, At) ->
    case bs_types:has_lists(Ty) of
        false -> none;
        true  ->
            Elem = bs_types:list_elem(Ty),
            case bs_types:is_none(Elem)
                orelse bs_types:is_subtype(bs_types:term(), Elem) of
                true  -> none;
                false -> {list, none, none, At}
            end
    end;
list_offender(_Ty, string, _At) ->
    none.

map_offender(top, _Pass, _At) ->
    none;
map_offender(Members, Pass, At) ->
    first([fun() -> map_member_offender(M, Pass, At) end || M <- Members]).

map_member_offender({dom, K, V}, structural, At) ->
    Term = bs_types:term(),
    case bs_types:is_subtype(Term, K) andalso bs_types:is_subtype(Term, V) of
        true  -> none;
        false -> {map, none, none, At}
    end;
map_member_offender({dom, _K, _V}, string, _At) ->
    none;
map_member_offender({_Kind, Fs}, Pass, At) ->
    case maps:find('Kind', Fs) of
        {ok, #{atoms := {finite, [Tag]}}} when Pass =:= structural ->
            {record, record_short_name(Tag),
             bs_types:to_string(bs_types:map_closed(maps:remove('Kind', Fs))),
             At};
        {ok, _} ->
            none;
        error ->
            first([fun() -> offender(F, Pass, inside) end
                   || F <- maps:values(Fs)])
    end.

%% Record `Kind` holds a qualified name; diagnostics use its last segment.
record_short_name(Tag) ->
    list_to_atom(lists:last(string:split(atom_to_list(Tag), ".", all))).

tuple_offender(top, _Pass) ->
    none;
%% F90: a heap's tree is recursive, and is named as the heap it is, not by
%% its binder, which no author can write.
tuple_offender(Products, structural) ->
    case [H || P <- Products, H <- [bs_types:heap_name(P)], H =/= none] of
        [Heap | _] -> {recursive, list_to_atom(Heap), none, inside};
        []         -> first([fun() -> offender(M, structural, inside) end
                             || M <- lists:append(Products)])
    end;
tuple_offender(Products, Pass) ->
    first([fun() -> offender(M, Pass, inside) end || M <- lists:append(Products)]).

%% `string` is a refinement of the binary part no guard decides. F68: a set of
%% literals is one a guard does decide, by equality, so it is not an offender.
bin_offender([{finite, _}], string, _At) ->
    none;
bin_offender(Bs, string, At) when Bs =/= [], Bs =/= [other, utf8] ->
    {string, none, none, At};
bin_offender(_Bs, _Pass, _At) ->
    none.

sig(Params, Ret, Env) ->
    {[resolve(T, Env) || {param, T, _} <- Params], resolve(Ret, Env)}.

%%% Polymorphic signatures
%%% Erased variables give callers the maximal extent and emit `any()` specs.
%%% Declarations instead bind each variable to a part of the algebra of its
%%% own (`bs_types:tvar/1`), which no other type absorbs. This prevents
%%% assumptions about an instantiation's shape and checks exhaustiveness once
%%% for every instantiation.
%%% Rationale: compiler/features/F45-polymorphic-signatures.md.

erased_env(Vars, Env) ->
    maps:merge(Env, maps:from_list([{V, bs_types:term()} || V <- Vars])).

%% Erasure respects variance: arrow domains reverse polarity, so `fn(T) -> U`
%% has maximal extent `fn(none) -> term`. Using `term` for its domain would
%% reject valid function arguments.
erased_sig(Params, Ret, [], Env) ->
    sig(Params, Ret, Env);
erased_sig(Params, Ret, Vars, Env) ->
    {[erase_ty(T, Vars, Env, pos, []) || {param, T, _} <- Params],
     erase_ty(Ret, Vars, Env, pos, [])}.

erase_ty(T, Vars, Env, Pol, Seen) ->
    case vars_in(T, Vars) of
        [] -> resolve(T, Env);
        _  -> erase_ty1(T, Vars, Env, Pol, Seen)
    end.

erase_ty1({t_ref, _V}, _Vars, _Env, pos, _Seen) -> bs_types:term();
erase_ty1({t_ref, _V}, _Vars, _Env, neg, _Seen) -> bs_types:none();
erase_ty1({t_fun, Ds, C}, Vars, Env, Pol, Seen) ->
    bs_types:fun_ty([erase_ty(D, Vars, Env, contra(Pol), Seen) || D <- Ds],
                    erase_ty(C, Vars, Env, Pol, Seen));
erase_ty1({t_union, Ms}, Vars, Env, Pol, Seen) ->
    bs_types:union([erase_ty(M, Vars, Env, Pol, Seen) || M <- Ms]);
erase_ty1({t_tuple, Cs}, Vars, Env, Pol, Seen) ->
    bs_types:tuple([erase_ty(C, Vars, Env, Pol, Seen) || C <- Cs]);
erase_ty1({t_generic, list, [A]}, Vars, Env, Pol, Seen) ->
    bs_types:list(erase_ty(A, Vars, Env, Pol, Seen));
%% A domain map is covariant in its key and its value, as a list is in its element.
erase_ty1({t_generic, map, [K, V]}, Vars, Env, Pol, Seen) ->
    bs_types:map_dom(erase_ty(K, Vars, Env, Pol, Seen), erase_ty(V, Vars, Env, Pol, Seen));
erase_ty1({t_generic, N, Args} = T, Vars, Env, Pol, Seen) when N =/= map ->
    case {maps:get(N, Env, undefined), lists:member({N, Args}, Seen)} of
        {{parametric, Params, Body}, false} when length(Params) =:= length(Args) ->
            Sub = maps:from_list(lists:zip(Params, Args)),
            erase_ty(subst(Body, Sub), Vars, Env, Pol, [{N, Args} | Seen]);
        _ ->
            resolve(T, erased_env(Vars, Env))
    end;
%% Map fields and refinements use the positive extent; `tpl1/5` records these
%% positions as erased.
erase_ty1(T, Vars, Env, _Pol, _Seen) ->
    resolve(T, erased_env(Vars, Env)).

contra(pos) -> neg;
contra(neg) -> pos.

opaque_env(Vars, Env) ->
    maps:merge(Env, maps:from_list([{V, bs_types:tvar(V)} || V <- Vars])).

%% Keys match `callees/3` for local and imported polymorphic callees.
polys(Decls, Env, Imports) ->
    Local = [{{N, length(Ps)}, at_loc(SL, fun() -> template(TV, Ps, R, Env) end)}
             || {signature, SL, N, R, Ps, _, TV} <- Decls, TV =/= []],
    maps:merge(maps:get(polys, Imports, #{}), maps:from_list(Local)).

%% Ground parts resolve at the declaration, so consumers need no producer
%% aliases. Variables survive in lists, domain maps, tuples, unions and arrows. Other
%% positions erase to their extent and force the variable to `term`: values can
%% reach the body through those positions.
%% Rationale: compiler/features/F45-polymorphic-signatures.md.
template(Vars, Params, Ret, Env) ->
    {PsT, E1} = lists:mapfoldl(fun({param, T, _}, E) -> tpl(T, Vars, Env, [], E) end,
                               [], Params),
    {RetT, E2} = tpl(Ret, Vars, Env, [], E1),
    {poly, Vars, PsT, RetT, lists:usort(E2)}.

tpl(T, Vars, Env, Seen, Erased) ->
    case mentions(T, Vars) of
        false -> {resolve(T, Env), Erased};
        true  -> tpl1(T, Vars, Env, Seen, Erased)
    end.

tpl1({t_ref, V}, _Vars, _Env, _Seen, Erased) ->
    {{t_ref, V}, Erased};
tpl1({t_generic, list, [A]}, Vars, Env, Seen, Erased) ->
    {A1, E1} = tpl(A, Vars, Env, Seen, Erased),
    {{t_generic, list, [A1]}, E1};
tpl1({t_generic, map, [K, V]}, Vars, Env, Seen, Erased) ->
    {K1, E1} = tpl(K, Vars, Env, Seen, Erased),
    {V1, E2} = tpl(V, Vars, Env, Seen, E1),
    {{t_generic, map, [K1, V1]}, E2};
tpl1({t_tuple, Cs}, Vars, Env, Seen, Erased) ->
    {Cs1, E1} = lists:mapfoldl(fun(C, E) -> tpl(C, Vars, Env, Seen, E) end, Erased, Cs),
    {{t_tuple, Cs1}, E1};
tpl1({t_union, Ms}, Vars, Env, Seen, Erased) ->
    {Ms1, E1} = lists:mapfoldl(fun(M, E) -> tpl(M, Vars, Env, Seen, E) end, Erased, Ms),
    {{t_union, Ms1}, E1};
tpl1({t_fun, Ds, C}, Vars, Env, Seen, Erased) ->
    {Ds1, E1} = lists:mapfoldl(fun(D, E) -> tpl(D, Vars, Env, Seen, E) end, Erased, Ds),
    {C1, E2} = tpl(C, Vars, Env, Seen, E1),
    {{t_fun, Ds1, C1}, E2};
tpl1({t_generic, N, Args} = T, Vars, Env, Seen, Erased) when N =/= map ->
    case {maps:get(N, Env, undefined), lists:member({N, Args}, Seen)} of
        {{parametric, Params, Body}, false} when length(Params) =:= length(Args) ->
            Sub = maps:from_list(lists:zip(Params, Args)),
            tpl(subst(Body, Sub), Vars, Env, [{N, Args} | Seen], Erased);
        _ -> erase(T, Vars, Env, Erased)
    end;
tpl1(T, Vars, Env, _Seen, Erased) ->
    erase(T, Vars, Env, Erased).

erase(T, Vars, Env, Erased) ->
    {resolve(T, erased_env(Vars, Env)), vars_in(T, Vars) ++ Erased}.

mentions(T, Vars) -> vars_in(T, Vars) =/= [].

vars_in({t_ref, N}, Vars) ->
    case lists:member(N, Vars) of true -> [N]; false -> [] end;
vars_in({t_union, Ms}, Vars)      -> lists:append([vars_in(M, Vars) || M <- Ms]);
vars_in({t_tuple, Cs}, Vars)      -> lists:append([vars_in(C, Vars) || C <- Cs]);
vars_in({t_generic, _, As}, Vars) -> lists:append([vars_in(A, Vars) || A <- As]);
vars_in({t_map, Fields}, Vars)    -> lists:append([vars_in(T, Vars) || {_, T} <- Fields]);
vars_in({t_map_open, Fields}, Vars) -> vars_in({t_map, Fields}, Vars);
vars_in({t_refined, _, B, _}, Vars) -> vars_in(B, Vars);
vars_in({t_fun, Ds, C}, Vars)     -> lists:append([vars_in(T, Vars) || T <- Ds ++ [C]]);
vars_in(_, _)                     -> [].

%% Argument occurrences supply lower bounds covariantly and upper bounds
%% contravariantly, tagged with their argument index for diagnostics. Return
%% variance selects the solution: join lower bounds for positive or absent
%% variables, meet upper bounds for negative ones, join both for mixed. A lower
%% bound outside an upper bound is a conflict. Erased variables stay `term`
%% regardless of bounds. Solving is total even for arguments rejected by
%% `arg_diags/7`.
%% Rationale: compiler/features/F46-function-as-a-value.md.
solution({poly, Vars, PsT, RetT, Erased}, ATys) ->
    Bounds = bounds(PsT, lists:zip(lists:seq(1, length(ATys)), ATys)),
    Pols = polarity(RetT, pos, #{}),
    Sub = maps:from_list(
            [{V, case lists:member(V, Erased) of
                     true  -> bs_types:term();
                     false -> pick(maps:get(V, Pols, absent), bounds_of(V, Bounds))
                 end} || V <- Vars]),
    Conflicts = [{V, Conflict}
                 || V <- Vars, not lists:member(V, Erased),
                    Conflict <- [escape(bounds_of(V, Bounds))],
                    Conflict =/= none],
    {Sub, Conflicts}.

bounds(PsT, Typed) ->
    lists:foldl(fun({I, Ty}, Acc) -> solve(lists:nth(I, PsT), Ty, pos, I, Acc) end,
                #{}, Typed).

bounds_of(V, Bounds) -> maps:get(V, Bounds, {[], []}).

pick(neg, {_Lo, Up})        -> meet(Up);
pick(both, {Lo, Up})        -> join(Lo ++ Up);
pick(_Covariant, {Lo, _Up}) -> join(Lo).

%% Partial argument bounds supply expectations only (`retype/8`).
known({[], Up}) -> meet(Up);
known({Lo, _})  -> join(Lo).

%% The join of no bounds is `none` and the meet of none is `term`.
join(Bounds) -> bs_types:union([T || {_, T} <- Bounds]).

%% A variable read only in arrow domains must sit inside every upper bound, so
%% its solution is a lower bound. `intersect/2` over-approximates where the
%% meet has no exact form (an open map against `map<K, V>`), which is safe for
%% narrowing a clause and not here: then a bound below all the others is the
%% meet, and with none `none` is the bound that is always below.
meet(Bounds) ->
    Ups = [U || {_, U} <- Bounds],
    Below = fun(T) -> lists:all(fun(U) -> bs_types:is_subtype(T, U) end, Ups) end,
    Meet = lists:foldl(fun(U, Acc) -> bs_types:intersect(Acc, U) end,
                       bs_types:term(), Ups),
    case Below(Meet) of
        true  -> Meet;
        false -> case lists:filter(Below, Ups) of
                     [U | _] -> U;
                     []      -> bs_types:none()
                 end
    end.

%% Check lower bounds separately so diagnostics name the contributing arguments
%% and the offending value, not their union.
escape({Lo, Up}) ->
    case [{LI, L, UI, U} || {UI, U} <- Up, {LI, L} <- Lo,
                            not bs_types:is_subtype(L, U)] of
        []          -> none;
        [First | _] -> First
    end.

%% Unmentioned variables are absent from the polarity map.
polarity(T, _Pol, Acc) when is_map(T) -> Acc;
polarity({t_ref, V}, Pol, Acc) ->
    maps:update_with(V, fun(P) when P =:= Pol -> P; (_) -> both end, Pol, Acc);
polarity({t_generic, list, [E]}, Pol, Acc) -> polarity(E, Pol, Acc);
polarity({t_generic, map, [K, V]}, Pol, Acc) -> polarity(V, Pol, polarity(K, Pol, Acc));
polarity({t_tuple, Cs}, Pol, Acc) ->
    lists:foldl(fun(C, A) -> polarity(C, Pol, A) end, Acc, Cs);
polarity({t_union, Ms}, Pol, Acc) ->
    lists:foldl(fun(M, A) -> polarity(M, Pol, A) end, Acc, Ms);
polarity({t_fun, Ds, C}, Pol, Acc) ->
    Acc1 = lists:foldl(fun(D, A) -> polarity(D, contra(Pol), A) end, Acc, Ds),
    polarity(C, Pol, Acc1).

%% Maximal argument share a union member can claim.
extent(T) when is_map(T)         -> T;
extent({t_ref, _})               -> bs_types:term();
extent({t_generic, list, [A]})   -> bs_types:list(extent(A));
extent({t_generic, map, [K, V]}) -> bs_types:map_dom(extent(K), extent(V));
extent({t_tuple, Cs})            -> bs_types:tuple([extent(C) || C <- Cs]);
extent({t_union, Ms})            -> bs_types:union([extent(M) || M <- Ms]);
%% The largest arrow is `fn(none, ...) -> term`: domains are contravariant.
extent({t_fun, Ds, _C})          -> bs_types:fun_ty([bs_types:none() || _ <- Ds],
                                                    bs_types:term()).

%% Bounds accumulate as `#{V => {Lower, Upper}}`, each a list of `{Arg, Ty}`.
solve(T, _A, _Pol, _I, Acc) when is_map(T) -> Acc;
solve({t_ref, V}, A, Pol, I, Acc) ->
    {Lo, Up} = maps:get(V, Acc, {[], []}),
    Acc#{V => case Pol of
                  pos -> {Lo ++ [{I, A}], Up};
                  neg -> {Lo, Up ++ [{I, A}]}
              end};
solve({t_generic, list, [E]}, A, Pol, I, Acc) ->
    solve(E, bs_types:list_elem(bs_types:unfold(A)), Pol, I, Acc);
solve({t_generic, map, [K, V]}, A, Pol, I, Acc) ->
    {AK, AV} = bs_types:map_kv(bs_types:unfold(A)),
    solve(V, AV, Pol, I, solve(K, AK, Pol, I, Acc));
solve({t_tuple, Cs}, A, Pol, I, Acc) ->
    N = length(Cs),
    {_, Out} = lists:foldl(fun(C, {J, S}) ->
                                   {J + 1, solve(C, bs_types:tuple_comp(A, N, J), Pol, I, S)}
                           end, {1, Acc}, Cs),
    Out;
solve({t_union, Ms}, A, Pol, I, Acc) ->
    %% A member gets the argument minus every other member's extent.
    Indexed = lists:zip(lists:seq(1, length(Ms)), Ms),
    lists:foldl(fun({J, M}, S) ->
                        Others = bs_types:union([extent(O) || {K, O} <- Indexed, K =/= J]),
                        solve(M, bs_types:subtract(A, Others), Pol, I, S)
                end, Acc, Indexed);
%% Every matching-arity arrow contributes bounds; domains flip polarity. Upper
%% bounds meet because either function must accept the variable. The top
%% contributes no bounds.
solve({t_fun, Ds, C}, A, Pol, I, Acc) ->
    N = length(Ds),
    Arrows = case bs_types:arrows(A) of
                 top -> [];
                 Fs  -> [F || {ADs, _} = F <- Fs, length(ADs) =:= N]
             end,
    lists:foldl(fun({ADs, AC}, S0) ->
                        S1 = lists:foldl(fun({D, AD}, S) ->
                                                 solve(D, AD, contra(Pol), I, S)
                                         end, S0, lists:zip(Ds, ADs)),
                        solve(C, AC, Pol, I, S1)
                end, Acc, Arrows).

subst_tpl(T, _S) when is_map(T)       -> T;
subst_tpl({t_ref, V}, S)              -> maps:get(V, S);
subst_tpl({t_generic, list, [E]}, S)  -> bs_types:list(subst_tpl(E, S));
subst_tpl({t_generic, map, [K, V]}, S) -> bs_types:map_dom(subst_tpl(K, S), subst_tpl(V, S));
subst_tpl({t_tuple, Cs}, S)           -> bs_types:tuple([subst_tpl(C, S) || C <- Cs]);
subst_tpl({t_union, Ms}, S)           -> bs_types:union([subst_tpl(M, S) || M <- Ms]);
subst_tpl({t_fun, Ds, C}, S)          -> bs_types:fun_ty([subst_tpl(D, S) || D <- Ds],
                                                         subst_tpl(C, S)).


%% Every type variable must occur in a parameter for call-site inference. A
%% bare type-variable parameter permits only a binder or wildcard. Reject shape
%% tests before the walk can misreport opaque variables as vacuous.
recoverable_diags(#fn{tvars = []}) -> [];
recoverable_diags(#fn{name = Name, line = L, params = Params, tvars = Vars}) ->
    InParams = lists:append([vars_in(T, Vars) || {param, T, _} <- Params]),
    [{error, L, Name, {unrecoverable_type_variable, V}}
     || V <- Vars, not lists:member(V, InParams)].

opacity_diags(_Clauses, _Params, [], _Name) -> [];
opacity_diags(Clauses, Params, Vars, Name) ->
    Bare = [{I, V} || {I, {param, {t_ref, V}, _}}
                          <- lists:zip(lists:seq(1, length(Params)), Params),
                      lists:member(V, Vars)],
    [{error, L, Name, {pattern_on_type_variable, V, I}}
     || {clause, L, _, Ps, _, _} <- Clauses,
        {I, V} <- Bare,
        not binds_only(lists:nth(I, Ps))].

binds_only({p_var, _, _}) -> true;
binds_only({p_wild, _})   -> true;
binds_only(_)             -> false.

%% Type expressions have no source position. Positionless resolve errors use
%% the nearest enclosing declaration; positioned errors keep their own. Prelude
%% entries have no declaration and pass `undefined`.
at_loc(undefined, Fun) ->
    Fun();
at_loc(Loc, Fun) ->
    try Fun()
    catch
        error:Reason:S when is_tuple(Reason), tuple_size(Reason) > 0 ->
            case positionless(element(1, Reason)) of
                true  -> erlang:raise(error, {at, Loc, Reason}, S);
                false -> erlang:raise(error, Reason, S)
            end
    end.

%% Explicit opt-in for errors that need an enclosing declaration's position.
positionless(unknown_type)    -> true;
positionless(ambiguous_type)  -> true;
positionless(unknown_builtin) -> true;
positionless(generic_arity)   -> true;
positionless(needs_type_args) -> true;
positionless(not_parametric)  -> true;
positionless(cyclic_type)     -> true;
positionless(_)               -> false.

%%% --- Foreign wrappers ---

%% Entries use `e_foreign_call` keys. The emitter reads both the wrapper flag
%% and resolved return type; the boundary guard sits outside the wrapper.
%% Aliases trigger wrapping by resolved type, not spelling.
%% Rationale: compiler/features/F19-foreign-try-wrapper.md,
%% compiler/features/F52-channelled-foreign-return-guard.md.
foreign_wrappers(Decls, Env) ->
    maps:from_list(
      [{{Mod, N, length(Ps)}, #{wrapped => wraps(Ty, Env), ret => Ty}}
       || {foreign, _, Mod, Sigs} <- Decls,
          {foreign_sig, _L, N, R, Ps} <- Sigs,
          Ty <- [resolve(R, Env)]]).

%% The payload must equal `foreign_error` exactly; containment is insufficient.
%% `result<int, term>` gets no wrapper. The boundary guard catches bad returns.
%% OTP error tuples can be ordinary values, so throwing functions that also
%% return errors must declare both payloads separately.
wraps(Ret, Env) ->
    Fe = maps:get(foreign_error, Env),
    lists:any(fun(P) -> same_type(P, Fe) end, error_members(Ret)).

%% `term` has tuple part `top`, with no named payload to trigger wrapping.
error_members(#{tuples := top}) -> [];
error_members(#{tuples := Products}) ->
    Err = bs_types:atom_lit(error),
    [Payload || [Tag, Payload] <- Products, same_type(Tag, Err)].

same_type(A, B) -> bs_types:is_subtype(A, B) andalso bs_types:is_subtype(B, A).

%%% --- Union declaration checks ---
%%%
%%% Absorption must raise before indiscriminability: only surviving members
%%% reach the pairwise check, so `:ok | atom` fails absorption alone.
%%% Declarations supply lines; paths distinguish nested positions on one line.
%%% Rationale: compiler/features/F36-an-absorbed-member.md.


collapse_refused(Decls, Env) ->
    lists:foreach(fun(D) -> collapse_decl(D, Env) end, Decls).

%% Parametric aliases wait for instantiation before normalisation. Paths start
%% at the return name, `Fn.arg` or `Rec.Field`.
collapse_decl({signature, L, N, Ret, Params, _, TV}, Env0) ->
    Env = opaque_env(TV, Env0),
    collapse_ty(Ret, Env, L, root(N)),
    lists:foreach(fun({param, T, P}) -> collapse_ty(T, Env, L, seg(root(N), P))
                  end, Params);
collapse_decl({foreign, _, _Mod, Sigs}, Env) ->
    lists:foreach(
      fun({foreign_sig, L, N, Ret, Ps}) ->
              collapse_ty(Ret, Env, L, root(N)),
              lists:foreach(
                fun({param, T, P}) -> collapse_ty(T, Env, L, seg(root(N), P))
                end, Ps)
      end, Sigs);
collapse_decl({type_alias, L, N, [], Body}, Env)  ->
    collapse_ty(Body, Env, L, root(N));
collapse_decl({type_refined, L, N, Base, _}, Env) ->
    collapse_ty(Base, Env, L, root(N));
collapse_decl({record_decl, L, N, Fields}, Env) ->
    lists:foreach(fun({field, F, T}) -> collapse_ty(T, Env, L, seg(root(N), F))
                  end, Fields);
%% F64: a block's type arguments are declared types too; each path names the
%% protocol parameter it binds. `implements_refused/1` has run, so `P` is known.
collapse_decl({implements, L, P, TArgs, _For, _}, Env) ->
    {TVars, _} = maps:get(P, protocol_table()),
    lists:foreach(fun({TV, T}) -> collapse_ty(T, Env, L, lists:concat([P, "<", TV, ">"]))
                  end, lists:zip(TVars, TArgs));
collapse_decl(_, _Env) -> ok.

%% `bs_diag` renders these dotted paths unchanged; tuple ordinals are 1-based.
root(N) when is_atom(N) -> atom_to_list(N);
root(N) when is_list(N) -> N;
%% F58: a string key reads `["a"]`, as a validation path spells it.
root(N) when is_binary(N) -> "[" ++ bs_types:key_str(N) ++ "]";
root(N)                 -> lists:flatten(io_lib:format("~p", [N])).

seg(Path, S) when is_binary(S) -> Path ++ root(S);
seg(Path, S) -> Path ++ "." ++ root(S).

%% Resolution errors belong to the later `callees/3` and `check_fn/2` passes.
%% Only this pass's own refusals propagate, with their stacks intact.
collapse_ty(T, Env, L, Path) ->
    try scan_ty(T, Env, L, Path, [])
    catch
        error:{absorbed_member, _, _, _, _, _} = E:S ->
            erlang:raise(error, E, S);
        error:{indiscriminable_union, _, _, _, _} = E:S ->
            erlang:raise(error, E, S);
        error:_ ->
            ok
    end.

%% `Seen` stops contractive aliases expanding forever; `resolve/3` handles
%% their recursive meaning.
scan_ty({t_union, Ms}, Env, L, Path, Seen) ->
    collapse_members(Ms, Env, L, Path),
    indiscriminable_members(Ms, Env, L, Path),
    lists:foreach(fun(M) -> scan_ty(M, Env, L, Path, Seen) end, Ms);
%% Expand before `bs_types:union/1` erases member boundaries. Arguments resolve
%% in the caller's chain before substitution.
scan_ty({t_generic, N, Args}, Env, L, Path, Seen) ->
    lists:foreach(fun(A) -> scan_ty(A, Env, L, Path, Seen) end, Args),
    case maps:get(N, Env, undefined) of
        {parametric, Params, Body} when length(Params) =:= length(Args) ->
            case lists:member(N, Seen) of
                true ->
                    ok;
                false ->
                    Sub = maps:from_list(
                            lists:zip(Params, [resolve(A, Env) || A <- Args])),
                    scan_ty(subst(Body, Sub), Env, L, Path, [N | Seen])
            end;
        _ ->
            ok
    end;
scan_ty({t_tuple, Cs}, Env, L, Path, Seen) ->
    lists:foreach(fun({I, C}) -> scan_ty(C, Env, L, seg(Path, I), Seen) end,
                  lists:zip(lists:seq(1, length(Cs)), Cs));
scan_ty({t_map_open, Fields}, Env, L, Path, Seen) ->
    scan_ty({t_map, Fields}, Env, L, Path, Seen);
scan_ty({t_map, Fields}, Env, L, Path, Seen) ->
    lists:foreach(fun({field, F, T}) -> scan_ty(T, Env, L, seg(Path, F), Seen)
                  end, Fields);
scan_ty({t_refined, _, Base, _}, Env, L, Path, Seen) ->
    scan_ty(Base, Env, L, Path, Seen);
scan_ty({t_fun, Ds, C}, Env, L, Path, Seen) ->
    lists:foreach(fun({I, D}) -> scan_ty(D, Env, L, seg(Path, I), Seen) end,
                  lists:zip(lists:seq(1, length(Ds)), Ds)),
    scan_ty(C, Env, L, seg(Path, ret), Seen);
%% Do not follow `t_ref`: its declaration owns the diagnostic.
scan_ty(_, _Env, _L, _Path, _Seen) ->
    ok.

collapse_members(Ms, _Env, _L, _Path) when length(Ms) < 2 -> ok;
collapse_members(Ms, Env, L, Path) ->
    each_member(Ms, [resolve(M, Env) || M <- Ms], [], L, Path).

%% Check every member. The surface shape selects only the diagnostic hint.
%% Reversing `Before` is safe because union is commutative.
each_member([], [], _Before, _L, _Path) ->
    ok;
each_member([M | Ms], [R | Rs], Before, L, Path) ->
    Others = bs_types:union(Before ++ Rs),
    case absorbed(R, Others) of
        true  -> erlang:error({absorbed_member, L, Path, failure_channel(M),
                               R, Others});
        false -> ok
    end,
    each_member(Ms, Rs, [R | Before], L, Path).

%% Substitution preserves these surface shapes for failure-channel hints.
failure_channel({t_atom, nothing})                 -> nothing;
failure_channel({t_tuple, [{t_atom, error}, _]})   -> error;
failure_channel(_)                                 -> none.

%%% --- Union discriminability ---
%%%
%%% Pair normalised constituents, not written members: aliases may be unions.
%%% Either constituent's pattern reach or disjoint BEAM guard buckets suffice.
%%% `bs_types:head_reach/1` must track the pattern grammar. Reachability does
%%% not prove separation: a pattern reaching both counts.


indiscriminable_members(Ms, _Env, _L, _Path) when length(Ms) < 2 -> ok;
indiscriminable_members(Ms, Env, L, Path) ->
    Normalised = bs_types:union([resolve(M, Env) || M <- Ms]),
    pairwise(bs_types:constituents(Normalised), L, Path).

pairwise([], _L, _Path) -> ok;
pairwise([R | Rs], L, Path) ->
    lists:foreach(fun(O) -> discriminable(R, O, L, Path) end, Rs),
    pairwise(Rs, L, Path).

discriminable(A, B, L, Path) ->
    case reaches(A) orelse reaches(B) orelse disjoint_buckets(A, B) of
        true  -> ok;
        false -> erlang:error({indiscriminable_union, L, Path, A, B})
    end.

%% `pattern` reaches a member. A bare binder (`guard`) needs the bucket test; a
%% typed binder (`none`) is not a pattern.
reaches(T) -> bs_types:head_reach(T) =:= pattern.

disjoint_buckets(A, B) ->
    Bs = bs_types:guard_buckets(B),
    [] =:= [X || X <- bs_types:guard_buckets(A), lists:member(X, Bs)].

%%% --- Resolving surface types ---

%% Local declarations shadow imported names.
%% Rationale: compiler/features/F44-type-names-cross-using.md.
type_env(Decls, Imports, World) ->
    Mod = module_name(Decls),
    %% Shared positions for duplicate checks and entry resolution.
    Locs = [{N, L} || {type_alias, L, N, _, _} <- Decls]
        ++ [{N, L} || {type_refined, L, N, _, _} <- Decls]
        ++ [{N, L} || {record_decl, L, N, _} <- Decls],
    %% All type declarations share one namespace. Reject duplicates before
    %% `maps:from_list/1` silently keeps the rightmost entry.
    type_redeclared(Locs),
    Aliases = [{N, alias(Params, T)} || {type_alias, _, N, Params, T} <- Decls],
    %% Keep refinements as surface nodes to inherit `resolve/3`'s cycle guard.
    Refined = [{N, {t_refined, L, Base, Pred}}
               || {type_refined, L, N, Base, Pred} <- Decls],
    Records = [{N, record_surface(Mod, L, N, Fs)}
               || {record_decl, L, N, Fs} <- Decls],
    Local = maps:from_list(Aliases ++ Refined ++ Records),
    Imported = imported_types(Imports, World),
    Env = maps:merge(maps:merge(prelude(), Imported), Local),
    %% Ground entries resolve once; parametric templates wait for substitution.
    %% Resolve under each entry's name to tie recursive references at its root.
    %% Sort keys for deterministic cycle errors; map traversal order is
    %% undefined. Use declaration positions; prelude entries pass `undefined`
    %% to `at_loc/2`.
    LocOf = maps:from_list(Locs),
    %% Imports retain their declaration-site resolution. Local and prelude
    %% entries resolve against an environment containing those imports.
    Own = lists:sort(maps:keys(prelude()) ++ maps:keys(Local)),
    lists:foldl(
      fun(N, Acc) ->
              case maps:get(N, Env) of
                  {parametric, _, _} = P -> Acc#{N => P};
                  T ->
                      Loc = maps:get(N, LocOf, undefined),
                      Acc#{N => at_loc(Loc,
                                       fun() ->
                                           bs_types:mu(N, resolve(T, Env, [N]))
                                       end)}
              end
      end, Imported, Own).

alias([], Body)     -> Body;
alias(Params, Body) -> {parametric, Params, Body}.

%% Source order is deliberate: report the first duplicate at its second
%% declaration, carrying the first position, and stop.
type_redeclared(Locs) ->
    type_redeclared(lists:keysort(2, Locs), #{}).

type_redeclared([], _Seen) ->
    ok;
type_redeclared([{N, L} | Rest], Seen) ->
    case Seen of
        #{N := First} -> erlang:error({type_redeclared, N, L, First});
        _             -> type_redeclared(Rest, Seen#{N => L})
    end.

%% Reachable modules supply `Mod.Name`; namespace imports supply `Short.Name`;
%% module imports supply bare names. Ambiguities are refused at use sites. Full
%% names win over short names, so `Orders` is not hidden by `Shop.Orders`.
imported_types(no_imports, _World) ->
    #{};
imported_types(Imports, World) ->
    Full = maps:fold(fun(M, Entry, Acc) ->
                             maps:fold(fun(N, T, In) ->
                                               In#{qualified(M, N) => T}
                                       end, Acc, maps:get(types, Entry, #{}))
                     end, #{}, World),
    Short = maps:fold(fun(S, Ms, Acc) -> short_types(S, Ms, World, Acc) end,
                      #{}, maps:get(mods, Imports)),
    Bare = maps:map(fun(N, [M]) -> world_type(M, N, World);
                       (_N, Ms) -> {ambiguous, lists:sort(Ms)}
                    end, maps:get(types, Imports)),
    maps:merge(maps:merge(Short, Full), Bare).

short_types(S, [M], World, Acc) ->
    maps:fold(fun(N, T, In) -> In#{qualified(S, N) => T} end, Acc,
              maps:get(types, maps:get(M, World), #{}));
short_types(S, Ms, World, Acc) ->
    Names = lists:usort(lists:append([maps:keys(maps:get(types, maps:get(M, World), #{}))
                                      || M <- Ms])),
    lists:foldl(fun(N, In) -> In#{qualified(S, N) => {ambiguous, lists:sort(Ms)}} end,
                Acc, Names).

world_type(M, N, World) ->
    maps:get(N, maps:get(types, maps:get(M, World))).

%% The prelude combines ordinary aliases and compiler-known types.
prelude() -> maps:merge(stratum_one(), stratum_two()).

%% Lowercase prelude aliases cannot collide with PascalCase user aliases.
stratum_one() ->
    #{option => {parametric, ['T'],
                 {t_union, [{t_ref, 'T'}, {t_atom, nothing}]}},
      result => {parametric, ['T', 'E'],
                 {t_union, [{t_ref, 'T'},
                            {t_tuple, [{t_atom, error}, {t_ref, 'E'}]}]}},
      %% Ticket 128: the map OTP's `sets` builds, from each element to `[]`.
      %% Only `[]` is a `list<none>`, so the type holds nothing but a set.
      set => {parametric, ['T'],
              {t_generic, map, [{t_ref, 'T'},
                                {t_generic, list, [{t_builtin, none}]}]}},
      %% Tickets 142 and 143: the tuple OTP's `gb_sets` builds, a size and a
      %% tree, over `{P, E}` so the smallest priority comes out first. The tree
      %% is recursive, so it has a name of its own; `$` is outside the
      %% type-name grammar, so no author writes it or shadows it.
      %% Rationale: compiler/features/F90-a-heap.md.
      heap => {parametric, ['E', 'P'],
               {t_tuple, [{t_builtin, int},
                          {t_generic, 'heap$tree',
                           [{t_tuple, [{t_ref, 'P'}, {t_ref, 'E'}]}]}]}},
      'heap$tree' => {parametric, ['T'],
                      {t_union, [{t_atom, nil},
                                 {t_tuple, [{t_ref, 'T'},
                                            {t_generic, 'heap$tree', [{t_ref, 'T'}]},
                                            {t_generic, 'heap$tree', [{t_ref, 'T'}]}]}]}},
      %% Exception classes are distinct by tag, so collapse checks accept them.
      foreign_error =>
          {t_union, [{t_tuple, [{t_atom, error}, {t_builtin, term}]},
                     {t_tuple, [{t_atom, throw}, {t_builtin, term}]},
                     {t_tuple, [{t_atom, exit},  {t_builtin, term}]}]}}.

validation_reasons() -> [not_json, missing, unknown_key, duplicate_key, mismatch].

%% `ValidationError` is the validator's record payload: path, expected type
%% and which of five things went wrong (ticket 78 Q16).
%% `record_of/3`, `known_record_tags/0` and `bs_emit:record_tag/2` read its tag
%% from this map layout.
%% Its bare tag cannot collide with user record tags, which contain a dot.
%% `compiler_known_redeclared/1` prevents shadowing; merge order does not.
%% Rationale: compiler/features/F49-validation-error-record.md.
stratum_two() ->
    #{'ValidationError' =>
          {t_map, [{field, 'Kind', {t_atom, 'ValidationError'}},
                   {field, 'Path', {t_generic, list, [{t_builtin, string}]}},
                   {field, 'Expected', {t_builtin, string}},
                   {field, 'Reason', {t_union, [{t_atom, A} || A <- validation_reasons()]}}]},
      %% F60 (ticket 88): the tuples OTP sends, named by `bs_types:views/0`.
      'Down' =>
          {t_tuple, [{t_atom, 'DOWN'},
                     {t_builtin, reference},
                     {t_union, [{t_atom, process}, {t_atom, port}]},
                     {t_union, [{t_builtin, pid}, {t_builtin, port},
                                {t_tuple, [{t_builtin, atom}, {t_builtin, atom}]}]},
                     {t_builtin, term}]},
      'Exit' =>
          {t_tuple, [{t_atom, 'EXIT'}, {t_builtin, pid}, {t_builtin, term}]}}.

%% F60: a view pattern is the tuple it names, with `_` where a part is unnamed.
%% A part the view does not have is refused as a record's unknown field is.
view_pattern(Line, Name, Fields) ->
    case maps:find(Name, bs_types:views()) of
        error -> none;
        {ok, {Tag, Declared}} ->
            [case lists:member(K, Declared) of
                 true  -> ok;
                 false -> erlang:error({pattern_field_unknown, Line, Name, K, Declared})
             end || {K, _} <- Fields],
            {ok, {p_tuple, Line,
                  [{p_atom, Line, Tag}
                   | [case lists:keyfind(F, 1, Fields) of
                          {F, P} -> P;
                          false  -> {p_wild, Line}
                      end || F <- Declared]]}}
    end.

%% The closed set of names after which `<` opens a type bracket rather than
%% a comparison. Checked here rather than in the lexer, because here a
%% built name, a decided-but-unbuilt name and a non-obligation differ.
%% Rationale: compiler/features/F6-angle-brackets.md.
codegen_obligations() ->
    ['ValidateAs', 'ParseAtom', 'ToExistingAtom', 'ToJson', 'FromJson'].

%% The names this compiler generates code for. The unbuilt-obligation
%% diagnostic reads this list rather than carrying its own sentence, so it
%% cannot go stale when the next name is built.
built_obligations() ->
    ['ValidateAs', 'ParseAtom', 'ToExistingAtom', 'ToJson', 'FromJson'].

%%% --- Protocols (F64) ---
%%%
%%% Tickets 99 and 91 Q2: a record's own module implements a compiler-known
%%% protocol with an `implements` block of clauses. The protocol supplies each
%%% operation's signature, written over `Self` and the protocol's type
%%% parameters, so the block is checked as the function it defines.
%%% Rationale: compiler/features/F64-implements.md.

protocol_table() ->
    #{'Enumerable' =>
          {['T'],
           [{'Reduce', ['TAcc'],
             [{param, {t_ref, 'Self'}, s},
              {param, {t_ref, 'TAcc'}, acc},
              {param, {t_fun, [{t_ref, 'TAcc'}, {t_ref, 'T'}], {t_ref, 'TAcc'}}, f}],
             {t_ref, 'TAcc'}}]}}.

is_protocol(Name) -> maps:is_key(Name, protocol_table()).

%% One export per implementing record: a module may implement a protocol for
%% two records at different element types, and one merged function could be
%% checked against neither.
impl_export(P, Op, For) ->
    list_to_atom(lists:concat(["bs@", P, "@", Op, "@", For])).

%% The operation a diagnostic names for an implementation, else `undefined`.
impl_op_of(N) ->
    case atom_to_list(N) of
        "bs@" ++ _ = S ->
            case string:split(S, "@", all) of
                ["bs", _P, Op, _For] -> list_to_atom(Op);
                _                    -> undefined
            end;
        _ -> undefined
    end.

shown(#fn{shown = undefined, name = N}) -> N;
shown(#fn{shown = Op})                  -> Op.

%% `index.bs` refuses a block under its protocol's first operation.
index_refusal_name(P) ->
    case maps:find(P, protocol_table()) of
        {ok, {_, [{Op, _, _, _} | _]}} -> list_to_atom(lists:concat([P, ".", Op]));
        error                          -> P
    end.

implements_refused(Decls) ->
    Records = [N || {record_decl, _, N, _} <- Decls],
    Impls = [I || I = {implements, _, _, _, _, _} <- Decls],
    lists:foreach(fun(I) -> implements_ok(I, Records) end, Impls),
    Keys = [{P, For} || {implements, _, P, _, For, _} <- Impls],
    case Keys -- lists:usort(Keys) of
        [] -> ok;
        [{P, For} | _] ->
            [_, L | _] = [L || {implements, L, P1, _, F1, _} <- Impls,
                               P1 =:= P, F1 =:= For],
            erlang:error({implements_duplicate, P, For, L})
    end.

implements_ok({implements, L, P, TArgs, For, Clauses}, Records) ->
    case maps:find(P, protocol_table()) of
        error ->
            erlang:error({unknown_protocol, P, lists:sort(maps:keys(protocol_table())), L});
        {ok, {TVars, Ops}} ->
            length(TArgs) =:= length(TVars) orelse
                erlang:error({protocol_type_args, P, length(TVars), length(TArgs), L}),
            %% 99 Q4: the implementation lives in the type's own module.
            lists:member(For, Records) orelse
                erlang:error({implements_foreign_type, P, For, L}),
            Names = [N || {N, _, _, _} <- Ops],
            lists:foreach(
              fun({clause, CL, N, Ps, _, _}) ->
                      case lists:keyfind(N, 1, Ops) of
                          false ->
                              erlang:error({implements_op_unknown, P, N, Names, CL});
                          {N, _, OPs, _} when length(OPs) =/= length(Ps) ->
                              erlang:error({implements_op_arity, P, N, length(OPs),
                                            length(Ps), CL});
                          _ -> ok
                      end
              end, Clauses),
            %% 91 Q5: nothing is optional.
            case [N || N <- Names, not lists:keymember(N, 3, Clauses)] of
                []      -> ok;
                Missing -> erlang:error({implements_op_missing, P, For, Missing, L})
            end
    end.

%% F86 (ticket 133). Each `test "name" -> steps` becomes a public function of no
%% arguments returning `:ok`, named `'name_test'` so that EUnit and `rebar3
%% eunit` find it as they find an Erlang test. Its `var` lines stay bindings,
%% and each `assert` line is bound to `_`, so the checker and the
%% emitter meet an ordinary body. Two tests of one name in a module would be one
%% function, and are refused, as is a test named for a function already
%% declared; an `assert` in any function that is not a test is
%% refused, since catching a raise is a test's alone (ticket 15 §4).
desugar_tests(Sources) ->
    Named = [{P, L, N} || {P, D} <- Sources, {test, L, N, _} <- D],
    Dups = [{P, {error, L, test_fn(N), {duplicate_test, test_name(N)}}}
            || {P, L, N} <- Named,
               length([x || {_, _, N2} <- Named, N2 =:= N]) > 1,
               {P, L} =/= hd([{P2, L2} || {P2, L2, N2} <- Named, N2 =:= N])],
    %% A test is a function of no arguments, so one named for a function the
    %% module already declares with none would merge into it.
    Declared = [Nm || {_, D} <- Sources, {signature, _, Nm, _, [], _, _} <- D],
    Taken = [{P, {error, L, test_fn(N), {test_name_taken, test_name(N)}}}
             || {P, L, N} <- Named, lists:member(test_fn(N), Declared)],
    Outside = [{P, {error, AL, N, assert_outside_test}}
               || {P, D} <- Sources, {clause, _, N, _, G, B} <- D,
                  AL <- assert_sites([G, B])],
    %% A refused test is not compiled, so the refusal is its one report.
    Later = [{P, L} || {P, {error, L, _, {Tag, _}}} <- Dups ++ Taken,
                       Tag =:= duplicate_test orelse Tag =:= test_name_taken],
    {[{P, lists:append([desugar_test(X) || X <- D,
                                           not is_later_test(X, P, Later)])}
      || {P, D} <- Sources],
     Dups ++ Taken ++ Outside,
     maps:from_list([{test_fn(N), test_name(N)} || {P, L, N} <- Named,
                                                   not lists:member({P, L}, Later)])}.

%% A diagnostic raised in a test's body names the function it compiles to;
%% `bs_diag` prints the test's own name in its place, so it is carried here.
%% A test is its function of no arguments, so a user's function of the same
%% name at another arity keeps its own. Internal notes pass through, since
%% none is an error or a warning.
in_test(#fn{name = N, params = []}, {Sev, L, Fn, P} = D, Ctx)
  when Sev =:= error; Sev =:= warning ->
    case maps:find(N, Ctx#ctx.tests) of
        {ok, Name} -> {Sev, L, Fn, {in_test, Name, P}};
        error      -> D
    end;
in_test(_F, D, _Ctx) ->
    D.

test_name(N) -> unicode:characters_to_list(iolist_to_binary(N)).

is_later_test({test, L, _, _}, P, Later) -> lists:member({P, L}, Later);
is_later_test(_, _P, _Later)              -> false.

desugar_test({test, L, N, Steps}) ->
    Name = test_fn(N),
    Binds = [test_step(S) || S <- Steps],
    [{signature, L, Name, {t_atom, ok}, [], public, []},
     {clause, L, Name, [], none, {e_block, L, Binds, {e_atom, L, ok}}}];
desugar_test({clause, _, _, _, _, _} = D) ->
    [refused_asserts(D)];
desugar_test(D) ->
    [D].

%% An `assert` outside a test is refused above; marking its text slot lets
%% `type_of` read it as `none`, so the refusal is its one report rather than
%% also the `:ok` an `int` function was not declared to return.
refused_asserts({e_assert, L, Form, _Text}) ->
    {e_assert, L, refused_asserts(Form), refused};
refused_asserts(T) when is_tuple(T) ->
    list_to_tuple(refused_asserts(tuple_to_list(T)));
refused_asserts(Xs) when is_list(Xs) ->
    [refused_asserts(X) || X <- Xs];
refused_asserts(X) ->
    X.

test_step({e_assert, L, _, _} = A) -> {dbind, L, {p_wild, L}, A};
test_step(Bind)                    -> Bind.

test_fn(N) -> binary_to_atom(<<(iolist_to_binary(N))/binary, "_test">>, utf8).

%% Every `assert` inside a term, at any depth.
assert_sites({e_assert, L, _, _} = A) ->
    [L | assert_sites(tuple_to_list(A) -- [e_assert, L])];
assert_sites(T) when is_tuple(T) -> assert_sites(tuple_to_list(T));
assert_sites(Xs) when is_list(Xs) -> lists:append([assert_sites(X) || X <- Xs]);
assert_sites(_) -> [].

implementation_clauses(Decls) ->
    [C || {implements, _, _, _, _, Cs} <- Decls, C <- Cs].

%% Each block becomes one public function per operation, its signature the
%% protocol's with `Self` and the type parameters substituted, and its clauses
%% the block's, renamed. `declared/4` has refused every malformed block.
desugar_implements(Decls) ->
    lists:append([desugar_implement(D) || D <- Decls]).

desugar_implement({implements, L, P, TArgs, For, Clauses}) ->
    {TVars, Ops} = maps:get(P, protocol_table()),
    Sub = maps:from_list([{'Self', {t_ref, For}} | lists:zip(TVars, TArgs)]),
    Renames = maps:from_list([{{Op, length(Ps)}, impl_export(P, Op, For)}
                              || {Op, _, Ps, _} <- Ops]
                             ++ [{Op, impl_export(P, Op, For)} || {Op, _, _, _} <- Ops]),
    [{signature, L, impl_export(P, Op, For), subst(Ret, Sub),
      [{param, subst(T, Sub), N} || {param, T, N} <- Ps], public, OpTVars}
     || {Op, OpTVars, Ps, Ret} <- Ops]
    ++ [renamed(C, Renames) || C <- Clauses];
desugar_implement(D) ->
    [D].

%% Inside a block an operation's own name is its implementation, so ticket
%% 99's `Reduce(k, a, f)` recurses and `Reduce` in value position is it too.
%% Only call and name nodes are rewritten, so a walk over every term reaches
%% them without naming the other node kinds. `R` holds `{Op, Arity}` keys for
%% calls and for names written with an arity, and bare `Op` keys for names
%% written without one, so `Reduce/2` stays the module's own function.
renamed({clause, L, N, Ps, G, B}, R) ->
    {clause, L, maps:get({N, length(Ps)}, R, N), Ps, renamed_calls(G, R),
     renamed_calls(B, R)}.

renamed_calls({e_call, L, N, As}, R) ->
    {e_call, L, maps:get({N, length(As)}, R, N), renamed_calls(As, R)};
renamed_calls({e_fname, L, N, unknown}, R) ->
    {e_fname, L, maps:get(N, R, N), unknown};
renamed_calls({e_fname, L, N, A}, R) ->
    {e_fname, L, maps:get({N, A}, R, N), A};
renamed_calls(T, R) when is_tuple(T) ->
    list_to_tuple(renamed_calls(tuple_to_list(T), R));
renamed_calls(Xs, R) when is_list(Xs) ->
    [renamed_calls(X, R) || X <- Xs];
renamed_calls(X, _R) ->
    X.

%% `{Protocol, Tag} => {Module, Record, Elem, RecordType}`, each type resolved in
%% the implementing module. A call checks its subject against `RecordType`, so a
%% value wearing the tag without the record's fields is not dispatched on.
local_impls(Decls, Module, Env) ->
    maps:from_list([{{P, qualified(Module, For)},
                     {Module, For, impl_elem(TArgs, Env), resolve({t_ref, For}, Env)}}
                    || {implements, _, P, TArgs, For, _} <- Decls,
                       maps:is_key(P, protocol_table())]).

impl_elem([T], Env) -> resolve(T, Env);
impl_elem(_, _Env)  -> bs_types:term().

world_impls(World) ->
    lists:foldl(fun(E, Acc) -> maps:merge(Acc, maps:get(implements, E, #{})) end,
                #{}, maps:values(World)).

implements_of(Decls, Self, World) ->
    Imports = import_env(Decls, Self, World, lenient),
    Env = type_env(Decls, Imports, World),
    local_impls(Decls, Self, Env).

%% `Enumerable.Reduce(v, acc, f)`: typed as `List.Fold` is, over the elements
%% the subject's implementations declare. The emitter learns each call's
%% targets from a `pcall` note, since it sees no types.
protocol_call(L, P, Op, Args, S, C) ->
    {_TVars, Ops} = maps:get(P, protocol_table()),
    case [O || O = {N, _, Ps, _} <- Ops, N =:= Op, length(Ps) =:= length(Args)] of
        [] ->
            {_ATys, D} = type_of_all(Args, S, C),
            {reported(),
             D ++ [{error, L, C#ctx.fname,
                    {protocol_op_unknown, P, Op, [N || {N, _, _, _} <- Ops]}}]};
        [_] ->
            [Subject | _] = Args,
            {STy, D0} = type_of(Subject, S, C),
            case bs_types:is_none(STy) of
                true ->
                    {reported(), D0};
                false ->
                    case implementers(P, STy, C) of
                        {ok, Targets, Elem} ->
                            {Ret, D1} = protocol_op(P, Op, STy, Elem, Args, L, S, C),
                            Note = {pcall, L, [{Tag, M, impl_export(P, Op, For)}
                                               || {Tag, M, For} <- Targets]},
                            {Ret, [Note | D0 ++ D1]};
                        %% The other arguments are not typed: with no
                        %% implementation there is no element type, and a
                        %% lambda would be refused for want of one.
                        {missing, Shown, Advice} ->
                            {reported(),
                             D0 ++ [{error, L, C#ctx.fname,
                                     {protocol_not_implemented, P, Shown, Advice}}]}
                    end
            end
    end.

protocol_op('Enumerable', 'Reduce', STy, Elem, [_, Seed, F] = Args, L, S, C) ->
    {SeedTy, D1} = type_of(Seed, S, C),
    {FTy, D2} = fold_fun(F, SeedTy, Elem, S, C, 3),
    Acc = bs_types:union(SeedTy, codomain(FTy, 2)),
    Ps = [STy, Acc, bs_types:fun_ty([Acc, Elem], Acc)],
    {Acc, D1 ++ D2 ++ arg_diags(L, qualified_name('Enumerable', 'Reduce'), Args,
                                 [STy, SeedTy, FTy], Ps, 1, C)}.

%% Every member of the subject must be a record whose module implements the
%% protocol, and a subtype of that record: a tag alone is not the record.
%% `Advice` is the `implements` line a lacking record needs, or `none` for a
%% value that is no such record.
implementers(P, Ty0, C) ->
    Ty = bs_types:unfold(Ty0),
    {Maps, Rest} = map_parts(Ty),
    Members = member_types(Maps),
    Plain = not bs_types:is_none(Rest) orelse Maps =:= []
                orelse length(Members) =/= length(Maps),
    case Plain of
        true ->
            {missing, lists:flatten(bs_types:to_pattern(Ty)), none};
        false ->
            Found = [{M, implementation_of(P, M, C)} || M <- Members],
            case [M || {M, error} <- Found] of
                [] ->
                    Targets = [{tag_of(M), Mod, For} || {M, {ok, {Mod, For, _, _}}} <- Found],
                    Elem = bs_types:union([E || {_, {ok, {_, _, E, _}}} <- Found]),
                    {ok, Targets, Elem};
                [M | _] ->
                    case {record_name(M), maps:find({P, tag_of(M)}, C#ctx.impls)} of
                        {unknown, _}     -> {missing, member_label(M), none};
                        {_, {ok, _}}     -> {missing, member_label(M), none};
                        {Name, error}    -> {missing, atom_to_list(Name),
                                             implements_advice(P, Name)}
                    end
            end
    end.

implementation_of(P, M, C) ->
    case maps:find({P, tag_of(M)}, C#ctx.impls) of
        {ok, {_, _, _, RecTy} = Impl} ->
            case bs_types:is_subtype(M, RecTy) of
                true  -> {ok, Impl};
                false -> error
            end;
        error -> error
    end.

%% A type's map members, and whatever else it holds.
map_parts(T) ->
    Maps = case T of
               #{maps := Ms} when is_list(Ms) -> Ms;
               _                              -> []
           end,
    {Maps, bs_types:subtract(T, (bs_types:none())#{maps => Maps})}.

%% Checker notes travel through the diagnostic channel to the emitter.
is_note(D) -> lists:member(element(1, D), [prune, fname, fdiv, vproj, pcall, ihole, erow]).

%% F64: a diagnostic names an implementation by its operation, never by its
%% export. Notes keep the export, which the emitter calls.
shown_names(D) ->
    case is_note(D) of
        true  -> D;
        false -> shown_term(D)
    end.

shown_term(A) when is_atom(A) ->
    case impl_op_of(A) of
        undefined -> A;
        Op        -> Op
    end;
shown_term(T) when is_tuple(T) -> list_to_tuple([shown_term(X) || X <- tuple_to_list(T)]);
shown_term(L) when is_list(L)  -> [shown_term(X) || X <- L];
shown_term(X)                  -> X.

implements_advice(P, Name) ->
    {TVars, Ops} = maps:get(P, protocol_table()),
    Args = case TVars of [] -> ""; _ -> "<" ++ lists:join(", ", [atom_to_list(T) || T <- TVars]) ++ ">" end,
    Heads = [lists:concat([Op, "(", Name, " ",
                           lists:join(", ", [atom_to_list(N) || {param, _, N} <- Ps]),
                           ") -> ..."])
             || {Op, _, Ps, _} <- Ops],
    lists:flatten(io_lib:format("implements ~s~s for ~s { ~s }",
                                [P, Args, Name, lists:join(" ", Heads)])).

%%% --- Reserved qualifiers ---
%%%
%%% Obligations are unqualified; operations require a qualifier.
%%% Rationale: compiler/features/F32-reserved-qualifiers.md.

%% `Map` is reserved even without operations.
reserved_qualifiers() ->
    ['List', 'Map', 'Term', 'Float', 'String', 'Int', 'Enum', 'File', 'Set', 'Heap'].

%% The standard environment's rows: `{Qualifier, Name, Arity}`, with the kind
%% of collection after it where an operation has a row for each (F82), and the OTP
%% function that already does it, or `generated` where none answers in B#'s
%% terms. The signature half of each row is `reserved_sig/4`. Keys include
%% arity, matching BEAM identity and preventing extra arguments from being
%% silently ignored.
%% Rationale: compiler/features/F62-standard-signature-table.md.
standard_table() ->
    [{{'List', 'Map', 2},      {lists, map}},
     {{'List', 'Filter', 2},   {lists, filter}},
     {{'List', 'Fold', 3},     {lists, foldl}},
     {{'List', 'FoldRight', 3}, {lists, foldr}},
     {{'List', 'Flatten', 1},  {lists, flatten}},
     {{'Term', 'Compare', 2},  generated},
     %% Ticket 142: each turns `(e, p)` into the `{P, E}` `gb_sets` orders, and
     %% back. `Pop` crashes on an empty heap with `gb_sets`' own crash; `?Pop`
     %% answers `:nothing` (ticket 48 Q8). Typed by `reserved_sig/4`.
     {{'Heap', 'FromList', 1}, generated},
     {{'Heap', 'Put', 3},      generated},
     {{'Heap', 'Pop', 1},      generated},
     {{'Heap', '?Pop', 1},     generated}]
    ++ [{Key, Target} || {Key, Target, _Order, _Sig} <- declared_rows()].

%% Rows whose signature is B# source, typed as a call to a user's polymorphic
%% function is typed (F45), with no clause of its own in `reserved_sig/4`. The order
%% lists which B# argument OTP takes in each position, or a constant the row
%% fixes. Names and argument order are Elixir's (ticket 96 Q2); behaviour is the
%% OTP function's (Q1), and Elixir's where ticket 118 chose it.
%% Rationale: compiler/features/F75-list-and-map-rows.md.
declared_rows() ->
    [{{'List', 'Sum', 1},       {lists, sum},       [1],    "int Sum(list<int> xs)"},
     {{'List', 'Length', 1},    {erlang, length},   [1],    "int Length(list<term> xs)"},
     {{'List', 'Reverse', 1},   {lists, reverse},   [1],    "list<T> Reverse<T>(list<T> xs)"},
     {{'List', 'Sort', 1},      {lists, sort},      [1],    "list<T> Sort<T>(list<T> xs)"},
     {{'Float', 'FromInt', 1},  {erlang, float},    [1],    "float FromInt(int n)"},
     {{'List', 'Seq', 2},       {lists, seq},       [1, 2], "list<int> Seq(int first, int last)"},
     {{'List', 'Concat', 2},    {erlang, '++'},     [1, 2], "list<T> Concat<T>(list<T> xs, list<T> ys)"},
     %% Stops at the shorter list, as Elixir's does (ticket 118 Q1).
     {{'List', 'Zip', 2},       {lists, zip},       [1, 2, {atom, trim}],
      "list<(A, B)> Zip<A, B>(list<A> xs, list<B> ys)"},
     %% A value of another type is never found, so it neither fails nor widens.
     {{'List', 'Contains', 2},  {lists, member},    [2, 1], "bool Contains(list<term> xs, term x)"},
     {{'List', 'Delete', 2},    {lists, delete},    [2, 1], "list<T> Delete<T>(list<T> xs, term x)"},
     {{'List', 'Duplicate', 2}, {lists, duplicate}, [2, 1], "list<T> Duplicate<T>(T x, int n)"},
     %% No OTP function inserts at an index; Elixir's `insert_at` rules (ticket 118 Q3).
     {{'List', 'Insert', 3},    generated,          [1, 2, 3],
      "list<T> Insert<T>(list<T> xs, int i, T x)"},
     %% Pairs (96 Q3, spelled by 108; under `List` by ticket 138): the plain
     %% name crashes on `[]` with OTP's own crash, `hd/1`'s `badarg` and
     %% `lists:last/1`'s `function_clause`. No OTP function answers
     %% `:nothing`, so the marked forms are generated.
     {{'List', 'First', 1},     {erlang, hd},       [1],    "T First<T>(list<T> xs)"},
     {{'List', '?First', 1},    generated,          [1],    "option<T> First<T>(list<T> xs)"},
     {{'List', 'Last', 1},      {lists, last},      [1],    "T Last<T>(list<T> xs)"},
     {{'List', '?Last', 1},     generated,          [1],    "option<T> Last<T>(list<T> xs)"},
     {{'Map', 'FromList', 1},   {maps, from_list},  [1],    "map<K, V> FromList<K, V>(list<(K, V)> pairs)"},
     {{'Map', 'ToList', 1},     {maps, to_list},    [1],    "list<(K, V)> ToList<K, V>(map<K, V> m)"},
     {{'Map', 'Put', 3},        {maps, put},        [2, 3, 1], "map<K, V> Put<K, V>(map<K, V> m, K k, V v)"},
     %% The pair (48 Q8, 96 Q3): the plain name crashes on a missing key, as
     %% `maps:get/2` does, and the marked form (ticket 108) is `maps:get/3`
     %% with `:nothing` as its default. A second form's key carries the marker
     %% in its name, `bs_lower:marked/1`; its text names the operation plainly.
     {{'Map', 'Get', 2},        {maps, get},        [2, 1], "V Get<K, V>(map<K, V> m, term k)"},
     {{'Map', '?Get', 2},       {maps, get},        [2, 1, {atom, nothing}],
      "option<V> Get<K, V>(map<K, V> m, term k)"},
     {{'Map', 'Remove', 2},     {maps, remove},     [2, 1], "map<K, V> Remove<K, V>(map<K, V> m, term k)"},
     %% Elixir's `update/4`; `update!/3` is one of 96 Q3's pairs (ticket 118 Q4).
     {{'Map', 'Update', 4},     {maps, update_with}, [2, 4, 3, 1],
      "map<K, V> Update<K, V>(map<K, V> m, K k, V init, fn(V) -> V f)"},
     {{'Map', 'Has', 2},        {maps, is_key},     [2, 1], "bool Has(map<term, term> m, term k)"},
     {{'Map', 'Keys', 1},       {maps, keys},       [1],    "list<K> Keys<K, V>(map<K, V> m)"},
     {{'Map', 'Values', 1},     {maps, values},     [1],    "list<V> Values<K, V>(map<K, V> m)"},
     {{'Map', 'Size', 1},       {erlang, map_size}, [1],    "int Size(map<term, term> m)"},
     {{'Map', 'Merge', 2},      {maps, merge},      [1, 2], "map<K, V> Merge<K, V>(map<K, V> a, map<K, V> b)"},
     {{'Map', 'Take', 2},       {maps, with},       [2, 1], "map<K, V> Take<K, V>(map<K, V> m, list<term> keys)"},
     {{'Map', 'Drop', 2},       {maps, without},    [2, 1], "map<K, V> Drop<K, V>(map<K, V> m, list<term> keys)"},
     %% Ticket 128, ticket 130: a set is the map OTP's `sets` builds. No row
     %% calls `sets`, whose own type for that map is opaque: Dialyzer refuses an
     %% emitted `-spec` that says map on either side of a `sets` call. Each
     %% is the `maps`/`erlang` function that does the same over the same value.
     {{'Set', 'FromList', 1},   generated,          [1],    "set<T> FromList<T>(list<T> xs)"},
     {{'Set', 'Has', 2},        {maps, is_key},     [2, 1], "bool Has(set<term> s, term x)"},
     {{'Set', 'Size', 1},       {erlang, map_size}, [1],    "int Size(set<term> s)"},
     {{'Set', 'ToList', 1},     {maps, keys},       [1],    "list<T> ToList<T>(set<T> s)"},
     {{'Set', 'Union', 2},      {maps, merge},      [1, 2], "set<T> Union<T>(set<T> a, set<T> b)"},
     %% OTP's `string` keeps valid UTF-8, so the text, the separator and each
     %% piece are `string`, never `binary` (ENG-455). `all` is ticket 96 Q1's
     %% own spelling.
     {{'String', 'Split', 2},   {string, split},    [1, 2, {atom, all}],
      "list<string> Split(string s, string separator)"},
     %% Every occurrence (ticket 122). `string:replace/4` hands back the
     %% pieces, so the row is generated around it to answer one `string`.
     {{'String', 'Replace', 3}, generated,          [1, 2, 3],
      "string Replace(string s, string pattern, string replacement)"},
     %% Text that is no integer raises `(:badarg, text)` (ticket 123), so the
     %% row is generated around `binary_to_integer/1` to catch its bare `badarg`.
     {{'Int', 'FromString', 1}, generated,          [1],
      "int FromString(string s)"},
     %% Its second form answers the number, or `(:error, text)` with the text
     %% it could not read (ticket 97 Q2): a parse's failure has a reason.
     {{'Int', '?FromString', 1}, generated,         [1],
      "result<int, string> FromString(string s)"},
     %% An `Enum` row's key ends in the kind of collection it is over: the
     %% row is picked from the first argument's type (ticket 96 Q5), a list's
     %% first where an operation has both. `two_kinds/2` refuses an argument
     %% that may be either.
     %% Over a map the function takes the key and the value and the answer is
     %% a list, in `maps:to_list/1`'s order (ticket 129).
     {{'Enum', 'Map', 2, list}, {lists, map},       [2, 1],
      "list<R> Map<T, R>(list<T> xs, fn(T) -> R f)"},
     {{'Enum', 'Map', 2, map},  generated,          [1, 2],
      "list<R> Map<K, V, R>(map<K, V> m, fn(K, V) -> R f)"},
     {{'Enum', 'Sum', 1, list}, {lists, sum},       [1],    "int Sum(list<int> xs)"},
     %% Stable (ticket 124): no OTP function sorts by a key, so the row is
     %% generated around `lists:sort/2`.
     {{'Enum', 'SortBy', 2, list}, generated,       [1, 2],
      "list<T> SortBy<T, K>(list<T> xs, fn(T) -> K key)"},
     %% The item first and the count from 0 (ticket 126). No OTP function
     %% answers in that order, so the row is generated.
     {{'Enum', 'WithIndex', 1, list}, generated,    [1],
      "list<(T, int)> WithIndex<T>(list<T> xs)"},
     %% Pairs (96 Q3, spelled by 108, under `Enum` by ticket 138). `Max` and
     %% `Min` are OTP's, crashing on `[]` with `function_clause`; the rest are
     %% generated, and their plain forms crash for want of a clause, as those
     %% two do. Every marked form is generated. `At` counts from 0, a negative index from the end.
     {{'Enum', 'Max', 1, list},    {lists, max},    [1],    "T Max<T>(list<T> xs)"},
     {{'Enum', '?Max', 1, list},   generated,       [1],    "option<T> Max<T>(list<T> xs)"},
     {{'Enum', 'Min', 1, list},    {lists, min},    [1],    "T Min<T>(list<T> xs)"},
     {{'Enum', '?Min', 1, list},   generated,       [1],    "option<T> Min<T>(list<T> xs)"},
     {{'Enum', 'MaxBy', 2, list},  generated,       [1, 2],
      "T MaxBy<T, K>(list<T> xs, fn(T) -> K key)"},
     {{'Enum', '?MaxBy', 2, list}, generated,       [1, 2],
      "option<T> MaxBy<T, K>(list<T> xs, fn(T) -> K key)"},
     {{'Enum', 'MinBy', 2, list},  generated,       [1, 2],
      "T MinBy<T, K>(list<T> xs, fn(T) -> K key)"},
     {{'Enum', '?MinBy', 2, list}, generated,       [1, 2],
      "option<T> MinBy<T, K>(list<T> xs, fn(T) -> K key)"},
     {{'Enum', 'Find', 2, list},   generated,       [1, 2],
      "T Find<T>(list<T> xs, fn(T) -> bool pred)"},
     {{'Enum', '?Find', 2, list},  generated,       [1, 2],
      "option<T> Find<T>(list<T> xs, fn(T) -> bool pred)"},
     {{'Enum', 'At', 2, list},     generated,       [1, 2],    "T At<T>(list<T> xs, int i)"},
     {{'Enum', '?At', 2, list},    generated,       [1, 2],    "option<T> At<T>(list<T> xs, int i)"},
     %% `file:read_file/1` answers `{ok, Bytes}` or `{error, Reason}` and never
     %% the bytes themselves (ticket 120), so the row is generated around it. A
     %% file that cannot be read raises `(reason, path)` (ticket 127 Q2).
     {{'File', 'Read', 1},      generated,          [1],
      "binary Read(string path)"}].

%% The operations by name and arity, each once however many kinds it has.
reserved_table() -> lists:uniq([plain_key(K) || {K, _} <- standard_table()]).

plain_key({Q, Fun, Arity, _Kind}) -> {Q, Fun, Arity};
plain_key(Key)                    -> Key.

%% The kinds of collection an operation has a row over, in the table's order,
%% or none for an operation whose key carries no kind.
row_kinds({Q, Fun, Arity}) ->
    [Kind || {{Q1, F1, A1, Kind}, _, _, _} <- declared_rows(),
             {Q1, F1, A1} =:= {Q, Fun, Arity}].


%% Ticket 118 Q5: the rows that look for a value, as `{Collection, Part,
%% Sought, Shape}`: which argument is searched, whether its elements or its
%% keys, which argument is looked for, and whether that is one value or a list
%% of them. The signature types the sought value `term`; this says it must be
%% able to equal something the collection holds.
sought_row({'List', Op, 2}) when Op =:= 'Contains'; Op =:= 'Delete' -> {1, elem, 2, one};
sought_row({'Map', Op, 2}) when Op =:= 'Remove'; Op =:= 'Has'       -> {1, key, 2, one};
sought_row({'Map', Op, 2}) when Op =:= 'Get'; Op =:= '?Get'         -> {1, key, 2, one};
sought_row({'Map', Op, 2}) when Op =:= 'Take'; Op =:= 'Drop'        -> {1, key, 2, each};
sought_row({'Set', 'Has', 2})                                       -> {1, key, 2, one};
sought_row(_)                                                       -> none.

%% The emitter's argument order for a declared row, or `none` for the rows
%% `bs_emit:otp_args/3` orders by hand.
standard_order(Key) ->
    case lists:keyfind(Key, 1, declared_rows()) of
        {Key, _Target, Order, _Sig} -> Order;
        false                       -> none
    end.

%% A declared row's signature, parsed as the source declaration it is.
declared_sig(Key) ->
    case lists:keyfind(Key, 1, declared_rows()) of
        {Key, _Target, _Order, Text} ->
            {ok, Tokens, _} = bs_lexer:string("module Std\npublic " ++ Text ++ "\n"),
            {ok, Decls} = bs_parser:parse(Tokens),
            [Sig] = [D || D = {signature, _, _, _, _, _, _} <- Decls],
            {ok, Sig};
        false -> none
    end.

%% The standard operations a guard may use, and the BEAM guard function each one
%% is in a guard. Each compiles to a guard function and cannot fail on a value
%% of its declared type, so a guard using one behaves as a body would. `Has`
%% needs the entry: its row lowers to `maps:is_key/2`, which is not a guard
%% function. `Map.Get` is held (ticket 132): a missing key crashes a body and
%% only fails a guard. The check and the emitter both read this table.
%% Rationale: compiler/features/F85-a-standard-operation-in-a-guard.md.
guard_rows() ->
    #{{'Set', 'Has', 2}     => {erlang, is_map_key},
      {'Map', 'Has', 2}     => {erlang, is_map_key},
      {'Set', 'Size', 1}    => {erlang, map_size},
      {'Map', 'Size', 1}    => {erlang, map_size},
      {'List', 'Length', 1} => {erlang, length}}.

%% Admitted by name, at any arity: a wrong arity is then the row's own arity
%% error, not advice to move a call that only lacks an argument.
guard_row({e_qcall, _, Mod, Fun, _Args}) ->
    lists:member(qualified_name(Mod, Fun), guard_row_names());
guard_row(_) ->
    false.

guard_row_names() ->
    [qualified_name(Mod, Fun) || {Mod, Fun, _} <- maps:keys(guard_rows())].

%% Typing an admitted call keeps every error under it, as a body would, save
%% one: a BEAM guard BIF needs no `using` in a guard (F41), inside `Set.Has` or
%% beside it.
row_error({error, _, _, {unknown_callee, Shown, Got}}) ->
    not guard_bif_name(Shown, Got);
row_error({error, _, _, {Tag, Shown, Got, _}}) when Tag =:= arity_mismatch;
                                                    Tag =:= arity_not_declared ->
    not guard_bif_name(Shown, Got);
row_error({error, _, _, _}) ->
    true.

guard_bif_name(Shown, Arity) when is_atom(Shown) ->
    case atom_to_list(Shown) of
        ":erlang." ++ Fun -> erl_internal:guard_bif(list_to_atom(Fun), Arity);
        _                 -> false
    end;
guard_bif_name(_, _) ->
    false.

%% Only operations the checker admitted reach the emitter, so a missing row
%% crashes here rather than as an unmatched `reserved_form/1`.
standard_target(Key) ->
    {Key, Target} = lists:keyfind(Key, 1, standard_table()),
    Target.

%% The rows whose signature is not yet B# source: the callbacks' expectations
%% are computed in `reserved_args/5`, and `Fold` iterates its accumulator.
%% Function arguments accept wider domains and narrower codomains. `Fold` joins
%% the seed and callback result for its accumulator type.
reserved_sig('List', 'Map', 2, [ATy, FTy]) ->
    Elem = elem_expected(ATy),
    {ok, {[bs_types:list(bs_types:term()), bs_types:fun_ty([Elem], bs_types:term())],
          bs_types:list(codomain(FTy, 1))}};
reserved_sig('List', 'Filter', 2, [ATy, _FTy]) ->
    Elem = elem_expected(ATy),
    {ok, {[bs_types:list(bs_types:term()), bs_types:fun_ty([Elem], bool())],
          bs_types:list(Elem)}};
reserved_sig('List', Op, 3, [ATy, SeedTy, FTy]) when Op =:= 'Fold'; Op =:= 'FoldRight' ->
    Elem = elem_expected(ATy),
    Acc = bs_types:union(SeedTy, codomain(FTy, 2)),
    {ok, {[bs_types:list(bs_types:term()), Acc, bs_types:fun_ty([Acc, Elem], Acc)],
          Acc}};
%% Elixir's every-depth flatten: the element with every list member opened.
%% No signature text says "the innermost element", so the return is computed.
%% Rationale: wayfinder/issues/118-the-list-and-map-rows-that-need-a-decision.md Q2.
reserved_sig('List', 'Flatten', 1, [ATy]) ->
    {ok, {[bs_types:list(bs_types:term())],
          bs_types:list(bs_types:flat_elem(bs_types:list_elem(bs_types:unfold(ATy))))}};
reserved_sig('Term', 'Compare', 2, _ATys) ->
    %% Three singleton atoms enable exhaustive switches and named residuals.
    {ok, {[bs_types:term(), bs_types:term()], order_type()}};
%% Tickets 142 and 143. As B# source these would read `heap<E, P> Put<E, P>(heap<E, P> h,
%% E e, P p)` and the like, but a declared row is typed through `template/4`,
%% which solves a variable under a recursive alias to `term` (F45's erasure),
%% and every heap would be `heap<term, term>`. So the element and priority
%% types are read off the argument, at every depth of its tree: a heap written
%% by hand may hold another type below its root.
%% Rationale: compiler/features/F90-a-heap.md.
reserved_sig('Heap', 'FromList', 1, [ATy]) ->
    Pair = bs_types:list_elem(bs_types:unfold(ATy)),
    {ok, {[bs_types:list(bs_types:tuple([bs_types:term(), bs_types:term()]))],
          heap_type(bs_types:tuple_comp(Pair, 2, 1), bs_types:tuple_comp(Pair, 2, 2))}};
reserved_sig('Heap', 'Put', 3, [HTy, ETy, PTy]) ->
    {E, P} = bs_types:heap_parts(HTy),
    {ok, {[any_heap(), bs_types:term(), bs_types:term()],
          heap_type(bs_types:union(E, ETy), bs_types:union(P, PTy))}};
reserved_sig('Heap', 'Pop', 1, [HTy]) ->
    {E, P} = bs_types:heap_parts(HTy),
    {ok, {[any_heap()], popped(E, P)}};
reserved_sig('Heap', '?Pop', 1, [HTy]) ->
    {E, P} = bs_types:heap_parts(HTy),
    {ok, {[any_heap()], bs_types:union(popped(E, P), bs_types:atom_lit(nothing))}};
reserved_sig(_Q, _Fun, _Arity, _ATys) -> error.

%% `heap<E, P>` over resolved types, through the prelude alias an author's
%% `heap<string, int>` resolves through, so the two are one binder.
heap_type(E, P) -> resolve({t_generic, heap, [E, P]}, stratum_one()).

any_heap() -> heap_type(bs_types:term(), bs_types:term()).

%% What `Heap.Pop` hands back: the element, its priority and the rest.
popped(E, P) -> bs_types:tuple([E, P, heap_type(E, P)]).

order_type() ->
    bs_types:union([bs_types:atom_lit(lt),
                    bs_types:atom_lit(eq),
                    bs_types:atom_lit(gt)]).

%% `unresolved/6` distinguishes an unknown name from a wrong arity.
reserved_arities(Q, Fun) ->
    [A || {Q1, F1, A} <- reserved_table(), Q1 =:= Q, F1 =:= Fun].

%% Every type-declaration form must reject compiler-known names.
compiler_known_redeclared(Decls) ->
    Known = maps:keys(stratum_two()),
    Declared = [{N, L} || {type_alias,   L, N, _, _} <- Decls]
            ++ [{N, L} || {type_refined, L, N, _, _} <- Decls]
            ++ [{N, L} || {record_decl,  L, N, _}    <- Decls],
    case [{N, L} || {N, L} <- Declared, lists:member(N, Known)] of
        []             -> ok;
        [{N, L} | _]   -> erlang:error({compiler_known_type, N, L})
    end.

%% Records desugar to tagged maps; the algebra has no record node.
record_surface(Mod, Line, Name, Fields) ->
    %% Reject author `Kind` fields before minting overwrites them.
    case [F || F = {field, 'Kind', _} <- Fields] of
        [] -> ok;
        _  -> erlang:error({kind_field_is_minted, Line, Name})
    end,
    {t_map, [{field, 'Kind', {t_atom, qualified(Mod, Name)}} | Fields]}.

%% Mint tags from qualified names so records in different modules stay distinct.
qualified(Mod, Name) ->
    list_to_atom(atom_to_list(Mod) ++ "." ++ atom_to_list(Name)).

%% Preserve declared field order for the emitter; minted `Kind` is not assigned.
record_fields({t_map, Fields}) -> [N || {field, N, _} <- Fields, N =/= 'Kind'].

%% The record tag comes from the resolved type, matching `qualified/2` and
%% `bs_emit:record_tag/2`. Only one closed map with a singleton `Kind` is a
%% record.
%% Rationale: compiler/features/F22-record-pattern-and-binder.md.
record_of(Name, Line, Env) ->
    %% A recursive record resolves to its binder, so unfold it once to reach
    %% the member that carries the tag (F64.13).
    case bs_types:unfold(resolve({t_ref, Name}, Env)) of
        #{maps := [{closed, Fs}], atoms := {finite, []}, ints := [],
          floats := {finite, []}, tuples := [], lists := [], bins := [],
          opaques := [], vars := [], funs := []} ->
            case maps:find('Kind', Fs) of
                {ok, #{atoms := {finite, [Tag]}, ints := [], floats := {finite, []},
                       tuples := [], lists := [], maps := [], bins := [],
                       opaques := [], vars := [], funs := []}} ->
                    %% `Kind` is compiler-minted and cannot be written in a
                    %% record pattern.
                    {Tag, maps:keys(Fs) -- ['Kind']};
                _ -> erlang:error({not_a_record, Line, Name})
            end;
        _ -> erlang:error({not_a_record, Line, Name})
    end.

%% The emitter may pass surface types or already-resolved types. `Seen` tracks
%% aliases and constructor crossings: recursion must cross a constructor;
%% unions and refinements do not count. `$` keeps `'$ctor'` out of the
%% type-name grammar.
%% Rationale: compiler/features/F28-recursive-types.md.
resolve(T, Env) -> resolve(T, Env, []).

resolve(T, _Env, _Seen) when is_map(T) -> T;
resolve({t_atom, A}, _Env, _Seen)    -> bs_types:atom_lit(A);
resolve({t_str, S}, _Env, _Seen)     -> bs_types:str_lit(S);
%% Lowercase declared entries may be surface types during `type_env/1` or
%% resolved maps afterwards. They need the same cycle guard as aliases. The
%% environment distinguishes missing type arguments from unknown types.
resolve({t_builtin, B}, Env, Seen) ->
    case maps:get(B, Env, undefined) of
        {parametric, Params, _} ->
            erlang:error({needs_type_args, B, length(Params)});
        undefined -> builtin(B);
        T when is_map(T) -> T;
        Surface ->
            case revisit(B, Seen) of
                knot -> bs_types:recvar(B);
                new  -> bs_types:mu(B, resolve(Surface, Env, [B | Seen]))
            end
    end;
%% A contractive revisit returns a back-reference to the entering `mu`.
%% `bs_types:mu/2` drops unused binders.
resolve({t_ref, N}, Env, Seen) ->
    case revisit(N, Seen) of
        knot -> bs_types:recvar(N);
        new ->
            case maps:get(N, Env, undefined) of
                undefined -> erlang:error({unknown_type, N});
                {parametric, Params, _} ->
                    erlang:error({needs_type_args, N, length(Params)});
                %% Import collisions are refused at use, so unused collisions
                %% are valid. Qualified names disambiguate.
                {ambiguous, Mods} ->
                    erlang:error({ambiguous_type, N, Mods});
                T when is_map(T) -> T;
                Surface -> bs_types:mu(N, resolve(Surface, Env, [N | Seen]))
            end
    end;
resolve({t_tuple, Cs}, Env, Seen) ->
    bs_types:tuple([resolve(C, Env, ctor(Seen)) || C <- Cs]);
%% Declared maps are closed: extra fields make a different type.
resolve({t_map, Fields}, Env, Seen) ->
    bs_types:map_closed(
      maps:from_list([{N, resolve(T, Env, ctor(Seen))} || {field, N, T} <- Fields]));
%% F59: an open member admits keys it does not name.
resolve({t_map_open, Fields}, Env, Seen) ->
    bs_types:map_open(
      maps:from_list([{N, resolve(T, Env, ctor(Seen))} || {field, N, T} <- Fields]));
%% Lists are algebra primitives, not expressible as alias bodies.
resolve({t_generic, list, [T]}, Env, Seen) ->
    bs_types:list(resolve(T, Env, ctor(Seen)));
resolve({t_generic, list, Args}, _Env, _Seen) ->
    erlang:error({generic_arity, list, 1, length(Args)});
%% Domain maps are algebra primitives. `bs_types:map_dom/2` owns the `Kind`
%% exclusion.
resolve({t_generic, map, [K, V]}, Env, Seen) ->
    bs_types:map_dom(resolve(K, Env, ctor(Seen)), resolve(V, Env, ctor(Seen)));
resolve({t_generic, map, Args}, _Env, _Seen) ->
    erlang:error({generic_arity, map, 2, length(Args)});
%% Substitution removes type variables before the algebra sees the body.
%% Recursion keys on the resolved instantiation, not just the alias name.
%% Recurrence with different arguments is non-regular and must be refused to
%% avoid unbounded expansion.
resolve({t_generic, N, Args}, Env, Seen) ->
    case maps:get(N, Env, undefined) of
        undefined -> erlang:error({unknown_generic, N});
        {parametric, Params, Body} when length(Params) =:= length(Args) ->
            %% Resolve arguments in the caller's chain: they are siblings of
            %% this application, not descendants.
            RArgs = [resolve(A, Env, Seen) || A <- Args],
            Key = {N, RArgs},
            case revisit(Key, Seen) of
                knot -> bs_types:recvar(gen_name(Key));
                new ->
                    non_regular_check(N, RArgs, Seen),
                    Sub = maps:from_list(lists:zip(Params, RArgs)),
                    bs_types:mu(gen_name(Key),
                                resolve(subst(Body, Sub), Env, [Key | Seen]))
            end;
        {parametric, Params, _} ->
            erlang:error({generic_arity, N, length(Params), length(Args)});
        {ambiguous, Mods} ->
            erlang:error({ambiguous_type, N, Mods});
        _Ground ->
            erlang:error({not_parametric, N})
    end;
resolve({t_union, Ms}, Env, Seen) ->
    bs_types:union([resolve(M, Env, Seen) || M <- Ms]);
%% Both arrow domains and codomains count as constructor crossings.
resolve({t_fun, Ds, C}, Env, Seen) ->
    bs_types:fun_ty([resolve(D, Env, ctor(Seen)) || D <- Ds],
                    resolve(C, Env, ctor(Seen)));
%% A refinement is a subset of its base, not a constructor crossing.
resolve({t_refined, Line, Base, Pred}, Env, Seen) ->
    refine(resolve(Base, Env, Seen), Pred, Line).

%% Refinements and guards share `alternatives/1`; `value` names the whole type
%% at the empty path. Unreadable refinements must error: resolving to the base
%% would silently widen the declared type.
refine(Base, Pred, Line) ->
    case alternatives(Pred) of
        unknown -> erlang:error({opaque_refinement, Line});
        Alts ->
            Results = [refine_all(Base, #{value => []}, A) || A <- Alts],
            case lists:member(none_marker, Results) of
                %% `none_marker` means a name other than `value` was read.
                true  -> erlang:error({opaque_refinement, Line});
                false ->
                    Refined = bs_types:union(Results),
                    case bs_types:is_none(Refined) of
                        %% An empty parameter refinement would make a function
                        %% uncallable.
                        true  -> erlang:error({empty_refinement, Line});
                        false -> Refined
                    end
            end
    end.

%% One marker per descent; constructor components are siblings.
ctor(Seen) -> ['$ctor' | Seen].

%% The caller binds a contractive revisit; other cycles are errors. Keys are
%% alias atoms or `{Name, ResolvedArgs}` instantiations.
revisit(Key, Seen) ->
    case lists:member(Key, Seen) of
        false -> new;
        true  ->
            Since = lists:takewhile(fun(E) -> E =/= Key end, Seen),
            case lists:member('$ctor', Since) of
                true  -> knot;
                false -> erlang:error({cyclic_type, key_name(Key)})
            end
    end.

key_name({N, _}) -> N;
key_name(N)      -> N.

%% Hash resolved arguments so repeated instantiations use the same binder.
gen_name({N, RArgs}) ->
    list_to_atom(atom_to_list(N) ++ "$" ++ integer_to_list(erlang:phash2(RArgs))).

non_regular_check(N, RArgs, Seen) ->
    case [K || {M, A} = K <- Seen, M =:= N, A =/= RArgs] of
        []      -> ok;
        [_ | _] -> erlang:error({non_regular_recursion, N})
    end.

%% Substituted arguments are resolved maps; `resolve/3` passes them through
%% without re-walking them.
subst(T, _Sub) when is_map(T)      -> T;
subst({t_ref, N} = T, Sub)         -> maps:get(N, Sub, T);
subst({t_union, Ms}, Sub)          -> {t_union, [subst(M, Sub) || M <- Ms]};
subst({t_tuple, Cs}, Sub)          -> {t_tuple, [subst(C, Sub) || C <- Cs]};
subst({t_generic, N, Args}, Sub)   -> {t_generic, N, [subst(A, Sub) || A <- Args]};
subst({t_fun, Ds, C}, Sub)         -> {t_fun, [subst(D, Sub) || D <- Ds], subst(C, Sub)};
subst({t_map, Fields}, Sub) ->
    {t_map, [{field, N, subst(T, Sub)} || {field, N, T} <- Fields]};
subst({t_map_open, Fields}, Sub) ->
    {t_map_open, [{field, N, subst(T, Sub)} || {field, N, T} <- Fields]};
subst(T, _Sub)                     -> T.

builtin(int)  -> bs_types:int();
%% BEAM floats are disjoint from integers.
builtin(float) -> bs_types:float_top();
builtin(atom) -> bs_types:atom_top();
builtin(term) -> bs_types:term();
builtin(none) -> bs_types:none();
builtin(bool) -> bs_types:union(bs_types:atom_lit(true), bs_types:atom_lit(false));
%% `string` is the valid UTF-8 subset of `binary`.
builtin(binary) -> bs_types:binary_top();
builtin(string) -> bs_types:string();
%% F60 (ticket 88 Q3): opaque, each decided by one guard; `pid` carries no
%% message type (ticket 14 §1).
builtin(pid)       -> bs_types:opaque(pid);
builtin(reference) -> bs_types:opaque(reference);
builtin(port)      -> bs_types:opaque(port);
builtin(B)    -> erlang:error({unknown_builtin, B}).

%%% Checking one function

check_fn(F = #fn{line = Line, params = Params, ret = Ret}, Ctx0) ->
    Name = shown(F),
    %% Type variables stay opaque in the declaration and body environment.
    Env = opaque_env(F#fn.tvars, Ctx0#ctx.types),
    %% Exhaustiveness uses the parameter product: redundancy can span columns.
    Declared = bs_types:tuple([resolve(T, Env) || {param, T, _} <- Params]),
    Ctx = Ctx0#ctx{types = Env, ret = resolve(Ret, Env), fname = Name,
                   arity = length(Params), tvars = F#fn.tvars,
                   params = [{PName, resolve(T, Env)} || {param, T, PName} <- Params]},
    case F#fn.clauses of
        [] ->
            {F, [{error, Line, Name, no_clauses}]};
        Clauses ->
            {Residual, Diags0} =
                case map_pattern_diags(Clauses, Params, Env, Name)
                     ++ recoverable_diags(F)
                     ++ opacity_diags(Clauses, Params, F#fn.tvars, Name) of
                    %% Reject unsupported domain-map destructuring before the
                    %% walk. Empty the residual to suppress a consequential
                    %% inexhaustive error.
                    [_ | _] = Ds -> {bs_types:none(), Ds};
                    []           -> walk(Clauses, Declared, Declared, Ctx, [], 1, [])
                end,
            Diags = with_corrected_signature(F, Ctx#ctx.ret, Env, Diags0),
            Final =
                case bs_types:is_none(Residual) of
                    true  -> Diags;
                    %% Keep the residual as a type so the caller can print a
                    %% clause head.
                    false -> Diags ++ [{error, Line, Name,
                                       {inexhaustive, Residual,
                                        record_names(Env)}}]
                end,
            {F, outside_block(F) ++ beside_body(F, Final)}
    end.

%% Ticket 110: a block is the whole of its function, so a named clause beside
%% one is refused. It stays among the clauses, so coverage is judged as written
%% and no inexhaustive error cascades from the refusal; a stray clause that
%% could never match still draws its own `unreachable` warning, which is true.
outside_block(#fn{block = none}) ->
    [];
outside_block(#fn{name = Name, block = Arms, clauses = Clauses}) ->
    [{error, CL, Name, {clause_outside_block, CL}}
     || {clause, CL, _, _, _, _} <- Clauses, not lists:member(CL, Arms)].

%% Ticket 134: a signature that carries its body is the whole of its function
%% too, so a named clause beside it is refused where a block's would be, and
%% coverage is judged as written in the same way. Its parameters are the body's
%% only way to its arguments, so one with no name is refused at the signature.
%% The parser stood a wildcard where that name would bind, so what else was
%% found may judge that wildcard and not the program: over a closed type it
%% reads as a `_` that discards cases. None of it is reported until the
%% parameter is named, which costs a body with a second fault one more compile.
beside_body(#fn{carried = none}, Diags) ->
    Diags;
beside_body(#fn{name = Name, line = Line, carried = {At, Unnamed}, clauses = Clauses},
            Diags) ->
    Stray = [{error, CL, Name, {clause_beside_body, CL}}
             || {clause, CL, _, _, _, _} <- Clauses, CL =/= At],
    case Unnamed of
        [] -> Stray ++ Diags;
        _  -> [{error, Line, Name, {body_needs_parameter_name, I}} || I <- Unnamed] ++ Stray
    end.

%%% Corrected signatures
%%% Union all clauses' return residuals before attaching one correction
%%% throughout the function. Synthesis is limited to heads, never bodies.
%%% Rationale: compiler/features/F25-corrected-signature.md.

with_corrected_signature(F, Declared, Env, Diags) ->
    case [R || {error, _, _, {return_not_declared, R}} <- Diags] of
        []  -> Diags;
        %% F64: the protocol declares an implementation's signature, so there
        %% is no line of the author's to correct.
        _ when F#fn.shown =/= undefined ->
            C = {declared_text(F#fn.ret, Declared), {withhold, protocol_operation}},
            [attach_correction(D, C) || D <- Diags];
        Rs  -> C = corrected_signature(F, Declared, bs_types:union(Rs), Env),
               [attach_correction(D, C) || D <- Diags]
    end.

attach_correction({error, L, N, {return_not_declared, R}}, C) ->
    {error, L, N, {return_not_declared, R, C}};
attach_correction(D, _C) ->
    D.

%% What `bs_diag` is handed, one of four:
%%
%%   Line                       the signature to paste
%%   {replacing, Line, D, New}  the same, where it drops the declared `D`
%%                              because `New` contains it
%%   {refused, {SA, A}, {SB, B}, Records}
%%                              no clause head can tell `A` from `B`, which
%%                              the author wrote as `SA` and `SB`; `Records`
%%                              is the named type of records to use instead,
%%                              or why none is shown
%%   {withhold, Why}            no line, and `Why` says why
%%
%% A line never disappears without a reason and never replaces the declared
%% type silently. Each travels with the declared return as written, because
%% every return mismatch leads with the clause: the signature states intent.
corrected_signature(F = #fn{ret = Ret}, Declared, Union, Env) ->
    {declared_text(Ret, Declared), correction_of(F, Declared, Union, Env)}.

%% Prose preserves written names and inline-map field order; algebra text is a
%% fallback, never source to paste.
declared_text(Ret, Declared) ->
    case written(Ret) of
        none -> bs_types:to_string(Declared);
        Src  -> Src
    end.

written({t_map, Fields}) ->
    joined("{ ", [field_written(F) || F <- Fields], ", ", " }");
written({t_map_open, Fields}) ->
    joined("{ ", [field_written(F) || F <- Fields] ++ [".."], ", ", " }");
%% Preserve inline maps inside composites too; `type_source/1` refuses them.
written({t_union, Ms}) ->
    joined("", [written(M) || M <- Ms], " | ", "");
written({t_tuple, Cs}) ->
    joined("(", [written(C) || C <- Cs], ", ", ")");
written({t_generic, N, As}) ->
    joined(atom_to_list(N) ++ "<", [written(A) || A <- As], ", ", ">");
written({t_fun, Ds, C}) ->
    case {joined("fn(", [written(D) || D <- Ds], ", ", ") -> "), written(C)} of
        {none, _} -> none;
        {_, none} -> none;
        {D, S}    -> D ++ S
    end;
written(T) ->
    type_source(T).

joined(Open, Parts, Sep, Close) ->
    case lists:member(none, Parts) of
        true  -> none;
        false -> lists:flatten([Open, lists:join(Sep, Parts), Close])
    end.

field_written({field, Name, T}) ->
    case written(T) of
        none -> none;
        S    -> lists:flatten([bs_types:key_str(Name), ": ", S])
    end.

correction_of(F, Declared, Union0, Env) ->
    %% F68: the offered signature says `string` where a clause returned a
    %% literal.
    Union = bs_types:widen_strs(Union0),
    case signature_line(F, Declared, Union) of
        {withhold, _} = Withheld -> Withheld;
        {Line, Replaced} ->
            case {as_pasted(Line, Env), Replaced} of
                {ok, none}       -> Line;
                {ok, {Src, New}} -> {replacing, Line, Src, New};
                {Refusal, _}     -> as_written(Refusal, F, Line, Env)
            end
    end.

%%% Refusals in the author's words
%%% Pair resolved members with written names, falling back to algebra text for
%%% unnamed constituents. Repair advice uses two named records and a named
%%% union; `Kind` remains compiler-minted.

as_written({refused, A, B}, F, Line, Env) ->
    Ms = returned_members(Line),
    {refused, {written_as(A, Ms, Env), A}, {written_as(B, Ms, Env), B},
     records_for(F, Ms, A, B, Env)};
as_written({withhold, {absorbed_member, M, By}}, _F, Line, Env) ->
    {withhold, {absorbed_member, {written_as(M, returned_members(Line), Env), M}, By}};
as_written(Refusal, _F, _Line, _Env) ->
    Refusal.

returned_members(Line) ->
    {signature, _, _, Ret, _, _, _} = pasted_signature(Line),
    return_members(Ret).

return_members({t_union, Ms}) -> Ms;
return_members(T)             -> [T].

written_as(T, Ms, Env) ->
    case locate(T, Ms, Env) of
        {top, _, W}    -> source_or_printed(W, T);
        {arg, _, _, W} -> source_or_printed(W, T);
        none           -> bs_types:to_string(T)
    end.

source_or_printed(W, T) ->
    case type_source(W) of
        none -> bs_types:to_string(T);
        Src  -> Src
    end.

%% Only top-level members and generic arguments placed directly in a union have
%% replaceable positions. A list element is not a union member.
locate(T, Ms, Env) ->
    case [{top, I, W} || {I, W} <- lists:enumerate(Ms), equivalent(resolve(W, Env), T)] of
        [P | _] -> P;
        []      -> case [{arg, I, K, A} || {I, W} <- lists:enumerate(Ms),
                                           {K, A} <- member_args(W, Env),
                                           equivalent(resolve(A, Env), T)] of
                       [P | _] -> P;
                       []      -> none
                   end
    end.

member_args({t_generic, N, Args}, Env) ->
    case maps:get(N, Env, undefined) of
        {parametric, Ps, {t_union, Body}} when length(Ps) =:= length(Args) ->
            [{K, A} || {K, {P, A}} <- lists:enumerate(lists:zip(Ps, Args)),
                       lists:member({t_ref, P}, Body)];
        _ ->
            []
    end;
member_args(_, _Env) ->
    [].

%% Aliases and expansions are equivalent by value set, not term identity.
equivalent(S, T) -> bs_types:is_subtype(S, T) andalso bs_types:is_subtype(T, S).

%% Record advice requires written positions for both members; members hidden
%% inside resolved aliases cannot be safely rewritten.
records_for(F, Ms, A, B, Env) ->
    case {locate(A, Ms, Env), locate(B, Ms, Env)} of
        {none, _} ->
            {no_records, nested(A, Ms, Env)};
        {_, none} ->
            {no_records, nested(B, Ms, Env)};
        %% Two generic arguments cannot share one replacement position.
        {{arg, _, _, _}, {arg, J, _, _}} ->
            {no_records, nested(B, [lists:nth(J, Ms)], Env)};
        {PA, PB} ->
            {First, Second, Place} = placed(PA, PB),
            declared_records(F, First, Second, Place, Ms, Env)
    end.

%% Keep the generic position to preserve its wrapper; otherwise keep the first
%% written member.
placed({top, I, WA}, {top, J, WB}) when I < J -> {WA, WB, {top, I, J}};
placed({top, I, WA}, {top, J, WB})            -> {WB, WA, {top, J, I}};
placed({arg, I, K, WA}, {top, J, WB})         -> {WA, WB, {arg, I, K, J}};
placed({top, J, WB}, {arg, I, K, WA})         -> {WA, WB, {arg, I, K, J}}.

nested(T, Ms, Env) ->
    Holder = [W || W <- Ms, bs_types:is_subtype(T, resolve(W, Env))],
    {nested, bs_types:to_string(T), holder_source(Holder)}.

holder_source([W | _]) ->
    case type_source(W) of
        none -> "the declared type";
        Src  -> Src
    end;
holder_source([]) ->
    "the declared type".

declared_records(F, First, Second, Place, Ms, Env) ->
    {Union, R1, R2} = placeholders(Env),
    Renamed = renamed(Place, Ms, {t_ref, list_to_atom(Union)}),
    case [type_source(T) || T <- [First, Second, Renamed]] of
        [S1, S2, Returns] when S1 =/= none, S2 =/= none, Returns =/= none ->
            Decls = ["record " ++ R1 ++ " { Value: " ++ S1 ++ " }",
                     "record " ++ R2 ++ " { Value: " ++ S2 ++ " }",
                     "type " ++ Union ++ " = " ++ R1 ++ " | " ++ R2],
            case declarations_pasted(Decls, line_of(F, Returns), Env) of
                ok  -> {records, Decls, Returns};
                Why -> {no_records, Why}
            end;
        _ ->
            {no_records, {check_failed, unwritable}}
    end.

renamed({top, Keep, Drop}, Ms, Name) ->
    union_node([case I of Keep -> Name; _ -> W end
                || {I, W} <- lists:enumerate(Ms), I =/= Drop]);
renamed({arg, Keep, K, Drop}, Ms, Name) ->
    union_node([case I of Keep -> with_arg(W, K, Name); _ -> W end
                || {I, W} <- lists:enumerate(Ms), I =/= Drop]).

with_arg({t_generic, N, Args}, K, Name) ->
    {t_generic, N, [case J of K -> Name; _ -> A end || {J, A} <- lists:enumerate(Args)]}.

union_node([One]) -> One;
union_node(Many)  -> {t_union, Many}.

%% Placeholder names must avoid the module's existing types. Check without
%% creating atoms: unused names have no environment keys. Names are chosen per
%% function and may collide across suggestions; authors must choose distinct
%% names when combining them.
placeholders(Env) -> placeholders("Name", Env).

placeholders(Base, Env) ->
    Names = [Base, Base ++ "1", Base ++ "2"],
    case lists:any(fun(S) -> in_env(S, Env) end, Names) of
        true  -> placeholders("New" ++ Base, Env);
        false -> list_to_tuple(Names)
    end.

in_env(S, Env) ->
    try maps:is_key(list_to_existing_atom(S), Env)
    catch error:badarg -> false
    end.

%% Before printing, parse and declaration-check the suggested records and
%% signature in the author's environment. Refusal is a compiler defect.
declarations_pasted(Decls, Signature, Env) ->
    Src = lists:flatten([lists:join("\n", Decls ++ [Signature]), "\n"]),
    try
        {ok, Toks, _} = bs_lexer:string(Src),
        {ok, Parsed} = bs_parser:parse(Toks),
        {signature, _, _, Ret, _, _, _} = lists:last(Parsed),
        Env1 = with_declared(Env, lists:droplast(Parsed)),
        _ = resolve(Ret, Env1),
        collapse_refused(Parsed, Env1),
        ok
    catch
        _:Reason -> {check_failed, reason_name(Reason)}
    end.

%% Suggested records mint under the default module name; this check needs only
%% distinct tags. Resolve declarations as `type_env/1` does.
with_declared(Env, Decls) ->
    Mod = module_name([]),
    New = [{N, record_surface(Mod, L, N, Fs)} || {record_decl, L, N, Fs} <- Decls]
          ++ [{N, Body} || {type_alias, _, N, [], Body} <- Decls],
    Surface = maps:merge(Env, maps:from_list(New)),
    lists:foldl(fun({N, T}, Acc) -> Acc#{N => bs_types:mu(N, resolve(T, Surface, [N]))} end,
                Env, New).

%% Before printing, parse and resolve the signature in the module's type
%% environment, then run the declaration check shared by `check/2` and
%% `exports_of/1`. This catches unwritable types, indistinguishable members and
%% absorbed members. Unexpected failures withhold only the suggestion and carry
%% their class and reason to `bs_diag` as compiler defects.
as_pasted(Line, Env) ->
    case pasted_signature(Line) of
        none ->
            {withhold, unspellable};
        {signature, _, _, Ret, _, _, _} = Sig ->
            try
                _ = resolve(Ret, Env),
                collapse_decl(Sig, Env),
                ok
            catch
                error:{indiscriminable_union, _, _, A, B} ->
                    {refused, A, B};
                error:{absorbed_member, _, _, _, M, By} ->
                    {withhold, {absorbed_member, M, By}};
                error:{unknown_type, _} ->
                    {withhold, unspellable};
                error:{unknown_builtin, _} ->
                    {withhold, unspellable};
                Class:Reason ->
                    {withhold, {crashed, Class, reason_name(Reason)}}
            end
    end.

pasted_signature(Line) ->
    case bs_lexer:string(Line ++ "\n") of
        {ok, Toks, _} ->
            case bs_parser:parse(Toks) of
                {ok, [{signature, _, _, _, _, _, _} = Sig]} -> Sig;
                _                                        -> none
            end;
        _ ->
            none
    end.

%% OTP error reasons are atoms or atom-led tuples. Keep only the reason name:
%% the `~0p` descriptor must not carry types or source fragments.
reason_name(R) when is_tuple(R), tuple_size(R) > 0 -> element(1, R);
reason_name(R)                                     -> R.

%% Withhold signatures containing unwritable residuals or declared forms. Keep
%% this function's name: naming it `pasteable` creates that atom before
%% `bs_diag` creates `kind`, changing `~0p` map-key order between batch and
%% standalone runs.
signature_line(F = #fn{ret = Ret, params = Params}, Declared, Union) ->
    Rendered = bs_types:to_string(Union),
    case writable(Rendered) of
        false -> {withhold, unspellable};
        true  ->
            case {type_source(Ret), params_source(Params)} of
                {none, _} -> {withhold, declared_form};
                {_, none} -> {withhold, declared_form};
                {RetSrc, _Ps} ->
                    Absorbed = bs_types:is_subtype(Declared, Union),
                    Line = line_of(F, declared_member(Absorbed, RetSrc) ++ Rendered),
                    Replaced = Absorbed andalso not bs_types:is_none(Declared),
                    {Line, replaced(Replaced, RetSrc, Rendered)}
            end
    end.

%% Requires parameters accepted by `params_source/1`.
line_of(#fn{name = Name, params = Params, vis = Vis, tvars = TV}, RetText) ->
    lists:flatten([vis_source(Vis), RetText, " ", atom_to_list(Name),
                   vars_source(TV), "(", params_source(Params), ")"]).

vars_source([]) -> "";
vars_source(Vs) -> "<" ++ lists:join(", ", [atom_to_list(V) || V <- Vs]) ++ ">".

%% Concatenate source to preserve the declared alias name. Omit it when the
%% resolved residual contains it, since absorbed members are refused.
%% Subtraction can overapproximate: a domain-map residual may still contain the
%% declared type.
declared_member(true, _RetSrc) -> "";
declared_member(false, RetSrc) -> RetSrc ++ " | ".

%% Report a replaced type by its written name. Exclude `none`: every type
%% contains it.
replaced(true, RetSrc, Rendered) -> {RetSrc, Rendered};
replaced(false, _RetSrc, _Rendered) -> none.

%% Check rendered text: `bs_types` prints unwritable record field sets with
%% braces and binary complements with backslashes, even inside composites. A
%% recursive type with no alias prints one unfolding with `...` where it
%% recurs, and one an alias resolved prints its binder, `Tree$115070510`;
%% neither lexes. Both are looked for outside quoted atoms and string
%% literals, since `:'$end_of_table'` and `"..."` are types a signature can
%% say. Refusing them here, before `is_subtype/2` below, matters: over two
%% different binary trees that check can run for minutes (F90).
writable(S) ->
    Bare = re:replace(S, "'(?:[^'\\\\]|\\\\.)*'|\"(?:[^\"\\\\]|\\\\.)*\"", "",
                      [global, unicode, {return, list}]),
    string:find(S, "{") =:= nomatch andalso string:find(S, "\\") =:= nomatch
        andalso string:find(Bare, "...") =:= nomatch andalso string:find(Bare, "$") =:= nomatch.

%% Preserve the original visibility in the suggested signature.
vis_source(public) -> "public ";
vis_source(_)      -> "".

params_source(Params) ->
    Rendered = [param_source(P) || P <- Params],
    case lists:member(none, Rendered) of
        true  -> none;
        false -> lists:join(", ", Rendered)
    end.

param_source({param, T, Name}) ->
    case type_source(T) of
        none -> none;
        S    -> S ++ " " ++ atom_to_list(Name)
    end.

%% Render declarations from the AST to preserve writable record names; algebra
%% text exposes minted tags. Unknown forms withhold the whole line. Atom
%% quoting follows the type printer's source-spelling rules.
type_source({t_atom, A})        -> bs_types:atom_str(A);
type_source({t_str, S})         -> bs_types:key_str(S);
type_source({t_builtin, B})     -> atom_to_list(B);
type_source({t_ref, N})         -> atom_to_list(N);
type_source({t_tuple, Cs})      -> bracket("(", Cs, ", ", ")");
type_source({t_union, Ms})      -> join_source(Ms, " | ");
type_source({t_generic, N, As}) ->
    case bracket("<", As, ", ", ">") of
        none -> none;
        S    -> atom_to_list(N) ++ S
    end;
type_source({t_fun, Ds, C}) ->
    case {join_source(Ds, ", "), type_source(C)} of
        {none, _}    -> none;
        {_, none}    -> none;
        {DsS, CS}    -> "fn(" ++ DsS ++ ") -> " ++ CS
    end;
%% Inline maps may carry `Kind` fields and are not rendered as suggestions.
%% Named records arrive as `t_ref` and remain writable.
type_source({t_map, _Fields})   -> none;
type_source({t_map_open, _})    -> none;
type_source(_)                  -> none.

join_source(Ts, Sep) ->
    Rendered = [type_source(T) || T <- Ts],
    case lists:member(none, Rendered) of
        true  -> none;
        false -> lists:flatten(lists:join(Sep, Rendered))
    end.

bracket(Open, Ts, Sep, Close) ->
    case join_source(Ts, Sep) of
        none -> none;
        S    -> Open ++ S ++ Close
    end.

%%% Scope
%%% Report unbound names against source, before `erlc` sees emitted forms.
%%% Bindings cannot shadow. These checks are syntactic, not type inference.
%%% Rationale: compiler/features/F8-bind-and-match.md.

scope_diags({clause, Line, Name, Patterns, Guard, Body}) ->
    {Bound, HeadDiags} = head_scope(Patterns, Line, Name),
    HeadDiags ++
    %% Guards see only clause-head bindings.
    guard_scope(Guard, Bound, Line, Name) ++ check_scope(Body, Bound, Name, Line, []).

%% Repeated bare head names must be refused: the checker treats variables as
%% covering the domain, but Erlang repeats impose equality. Duplicates must be
%% caught before `pattern_row/2` silently merges their bindings. Heads match
%% simultaneously, so `== name` may refer left or right.
head_scope(Patterns, Line, Name) ->
    {Bound, Dups} =
        lists:foldl(
          fun(V, {B, A}) ->
                  case lists:member(V, B) of
                      true  -> {B, [{error, Line, Name, {repeated_in_head, V}} | A]};
                      false -> {[V | B], A}
                  end
          end, {[], []},
          lists:append([pattern_vars(P) || P <- Patterns])),
    %% Head match references must resolve within the head itself.
    Refs = lists:append([pattern_matched_vars(P) || P <- Patterns]),
    Unbound = [{error, Line, Name, {unbound_variable, V}}
               || V <- lists:usort(Refs), not lists:member(V, Bound)],
    {Bound, Dups ++ Unbound}.

guard_scope(none, _Bound, _Line, _Name)        -> [];
guard_scope({guard, G}, Bound, Line, Name)     -> name_diags(G, Bound, Line, Name, []).

check_scope({e_block, _, Binds, Final}, Bound0, Name, Line, Acc0) ->
    {Bound, Acc} =
        lists:foldl(
          fun({bind, L, V, E}, {B, A}) ->
                  bind_names(E, [V], B, L, Name, A);
             ({dbind, L, P, E}, {B, A}) ->
                  bind_names(E, pattern_vars(P), B, L, Name, A)
          end, {Bound0, Acc0}, Binds),
    %% The parser gives the final expression no line; use the clause's line.
    name_diags(Final, Bound, Line, Name, Acc);
check_scope(Final, Bound, Name, Line, Acc) ->
    name_diags(Final, Bound, Line, Name, Acc).

%% Read the right-hand side before introducing names; bindings cannot shadow.
bind_names(Expr, Vars, Bound, Line, Name, Acc) ->
    Acc1 = name_diags(Expr, Bound, Line, Name, Acc),
    lists:foldl(
      fun(V, {B, A}) ->
              case lists:member(V, B) of
                  true  -> {B, [{error, Line, Name, {rebinding, V}} | A]};
                  false -> {[V | B], A}
              end
      end, {Bound, Acc1}, Vars).

name_diags(Expr, Bound, Line, Name, Acc) ->
    [{error, Line, Name, {unbound_variable, V}}
     || V <- lists:usort(expr_vars(Expr)), not lists:member(V, Bound)]
        ++ rebinds(Expr, Bound, Name) ++ Acc.

%% Reject switch-arm rebinding: Erlang treats an already-bound pattern variable
%% as an equality test. Traverse generically below special cases because
%% switches can occur anywhere in an expression.
rebinds({e_switch, _, Subject, Arms}, Bound, Name) ->
    rebinds(Subject, Bound, Name)
        ++ lists:append([arm_rebinds(A, Bound, Name) || A <- Arms]);
%% Lambda parameters cannot shadow outer bindings or repeat each other.
rebinds({e_lambda, Line, Params, Body}, Bound, Name) ->
    Vars = lists:append([pattern_vars(P) || P <- Params]),
    Dups = Vars -- lists:usort(Vars),
    [{error, Line, Name, {rebinding, V}}
     || V <- lists:usort(Vars ++ Dups), lists:member(V, Bound) orelse lists:member(V, Dups)]
        ++ rebinds(Body, Bound ++ Vars, Name);
%% A generator's names, like an arm's, may not rebind an outer name, and each
%% generator and guard sees only the names bound before it (F65).
rebinds({e_comp, _, Head, Quals}, Bound, Name) ->
    {Inner, Diags} =
        lists:foldl(
          fun({gen, Line, P, Src}, {B, Acc}) ->
                  Vars = pattern_vars(P),
                  %% A name repeated in one pattern is refused as a lambda's
                  %% repeated parameter is.
                  Dups = Vars -- lists:usort(Vars),
                  {B ++ Vars,
                   Acc ++ rebinds(Src, B, Name)
                       ++ [{error, Line, Name, {rebinding, V}}
                           || V <- lists:usort(Vars),
                              lists:member(V, B) orelse lists:member(V, Dups)]
                       ++ [{error, Line, Name, {unbound_variable, V}}
                           || V <- lists:usort(pattern_matched_vars(P)),
                              not lists:member(V, B ++ Vars)]};
             ({filter, _, G}, {B, Acc}) ->
                  {B, Acc ++ rebinds(G, B, Name)}
          end, {Bound, []}, Quals),
    Diags ++ rebinds(Head, Inner, Name);
%% F86: a `raises` pattern is an arm's pattern, so it is refused what an arm
%% is: rebinding a name in scope, or reading with `==` one that is not.
rebinds({e_assert, Line, {raises, E, P, _}, _}, Bound, Name) ->
    rebinds(E, Bound, Name)
        ++ arm_rebinds({arm, Line, P, none, {e_atom, Line, ok}}, Bound, Name);
rebinds(T, Bound, Name) when is_tuple(T) -> rebinds(tuple_to_list(T), Bound, Name);
rebinds(L, Bound, Name) when is_list(L) ->
    lists:append([rebinds(E, Bound, Name) || E <- L]);
rebinds(_, _, _) -> [].

arm_rebinds({arm, Line, P, Guard, Body}, Bound, Name) ->
    Vars = pattern_vars(P),
    Inner = Bound ++ Vars,
    [{error, Line, Name, {rebinding, V}}
     || V <- lists:usort(Vars), lists:member(V, Bound)]
    %% Arm match references must resolve before emission to Erlang.
        ++ [{error, Line, Name, {unbound_variable, V}}
            || V <- lists:usort(pattern_matched_vars(P)),
               not lists:member(V, Bound ++ Vars)]
        ++ rebinds(Body, Inner, Name)
        ++ case Guard of none -> []; {guard, G} -> rebinds(G, Inner, Name) end.

pattern_vars({p_var, _, V})            -> [V];
%% Segment sizes read names; only segment binders introduce them.
pattern_vars({p_bin, _, Segs})         ->
    [V || {seg_bind, _, V, _} <- Segs];
pattern_vars({p_tuple, _, Ps})         -> lists:append([pattern_vars(P) || P <- Ps]);
pattern_vars({p_map, _, Fs})           -> lists:append([pattern_vars(P) || {_, P} <- Fs]);
%% Record type names bind nothing; their field patterns bind normally.
pattern_vars({p_rec, _, _, Fs})        -> lists:append([pattern_vars(P) || {_, P} <- Fs]);
%% A trailing binder and its nested pattern both introduce names.
pattern_vars({p_bind, _, V, P})        -> [V | pattern_vars(P)];
%% A type prefix binds only its trailing name.
pattern_vars({p_type, _, _, V})        -> [V];
pattern_vars({p_list, _, Items, Rest}) ->
    lists:append([pattern_vars(P) || P <- Items])
        ++ case Rest of nil -> []; R -> pattern_vars(R) end;
%% `p_eqvar` is deliberately absent: it reads a value without binding.
pattern_vars(_)                        -> [].

%% A pattern can both bind and read names; keep these walks separate.
pattern_matched_vars({p_eqvar, _, V})          -> [V];
pattern_matched_vars({p_tuple, _, Ps})         ->
    lists:append([pattern_matched_vars(P) || P <- Ps]);
pattern_matched_vars({p_map, _, Fs})           ->
    lists:append([pattern_matched_vars(P) || {_, P} <- Fs]);
pattern_matched_vars({p_rec, _, _, Fs})        ->
    lists:append([pattern_matched_vars(P) || {_, P} <- Fs]);
pattern_matched_vars({p_bind, _, _, P})        -> pattern_matched_vars(P);
pattern_matched_vars({p_list, _, Items, Rest}) ->
    lists:append([pattern_matched_vars(P) || P <- Items])
        ++ case Rest of nil -> []; R -> pattern_matched_vars(R) end;
pattern_matched_vars(_)                        -> [].

%% Reads free variables; the emitter's `used_vars/2` decides underscoring.
expr_vars({e_var, _, V})               -> [V];
expr_vars({e_proj, _, V, _})           -> [V];
expr_vars({e_tuple, _, Es})            -> lists:append([expr_vars(E) || E <- Es]);
expr_vars({e_call, _, _, As})          -> lists:append([expr_vars(A) || A <- As]);
%% Type arguments contain no value variables.
expr_vars({e_inst, _, _, _, As})       -> lists:append([expr_vars(A) || A <- As]);
expr_vars({e_foreign_call, _, _, _, As}) -> lists:append([expr_vars(A) || A <- As]);
expr_vars({e_qcall, _, _, _, As})        -> lists:append([expr_vars(A) || A <- As]);
expr_vars({e_op, _, _, A, B})          -> expr_vars(A) ++ expr_vars(B);
expr_vars({e_neg, _, E})               -> expr_vars(E);
expr_vars({e_record, _, _, Fs})        -> lists:append([expr_vars(E) || {_, E} <- Fs]);
expr_vars({e_map, _, Fs})              -> lists:append([expr_vars(E) || {_, E} <- Fs]);
expr_vars({e_with, _, Base, Fs})       ->
    expr_vars(Base) ++ lists:append([expr_vars(E) || {_, E} <- Fs]);
expr_vars({e_list, _, Items, Rest})    ->
    lists:append([expr_vars(E) || E <- Items])
        ++ case Rest of nil -> []; R -> expr_vars(R) end;
expr_vars({e_block, _, Binds, Final})  ->
    lists:append([expr_vars(element(4, B)) || B <- Binds]) ++ expr_vars(Final);
%% Subtract pattern bindings per arm; sibling arms do not share scope.
expr_vars({e_switch, _, Subject, Arms}) ->
    expr_vars(Subject) ++ lists:append([arm_free_vars(A) || A <- Arms]);
expr_vars({e_valve, _, Switch})        -> expr_vars(Switch);
expr_vars({e_raise, _, Reason})        -> expr_vars(Reason);
%% Lambda parameters are local to the body; applying a bound name reads it.
expr_vars({e_lambda, _, Params, Body}) ->
    Bound = lists:append([pattern_vars(P) || P <- Params]),
    [V || V <- expr_vars(Body), not lists:member(V, Bound)];
expr_vars({e_apply, _, V, As})         -> [V | lists:append([expr_vars(A) || A <- As])];
%% A generator's names are local to what follows it in the comprehension.
expr_vars({e_comp, _, Head, Quals})    -> comp_free_vars(Quals, Head);
expr_vars({e_interp, _, Parts})        -> lists:append([expr_vars(E) || {hole, _, E} <- Parts]);
%% F86: an assertion reads its operands. A `raises` pattern's names are local
%% to the pattern, as an arm's are.
expr_vars({e_assert, _, {eq, A, B, _}, _}) -> expr_vars(A) ++ expr_vars(B);
expr_vars({e_assert, _, {bool, E}, _}) -> expr_vars(E);
expr_vars({e_assert, _, {raises, E, _, _}, _}) -> expr_vars(E);
expr_vars(_)                           -> [].

comp_free_vars([], Head) ->
    expr_vars(Head);
comp_free_vars([{gen, _, P, Src} | Rest], Head) ->
    Bound = pattern_vars(P),
    expr_vars(Src) ++ [V || V <- comp_free_vars(Rest, Head), not lists:member(V, Bound)];
comp_free_vars([{filter, _, G} | Rest], Head) ->
    expr_vars(G) ++ comp_free_vars(Rest, Head).

arm_free_vars({arm, _, P, Guard, Body}) ->
    Bound = pattern_vars(P),
    Read = case Guard of none -> []; {guard, G} -> expr_vars(G) end ++ expr_vars(Body),
    [V || V <- Read, not lists:member(V, Bound)].

%%% --- The body check ---
%%%
%%% Containment sites: call argument, construction, projection, clause return
%%% and destructuring bind. Structural expressions synthesise types.
%%% Construction reports field names: closed maps with different keys are
%%% disjoint. Other sites report residuals rendered as clause heads.
%%% Rationale: compiler/features/F5-body-check-site.md.

clause_diags(C = {clause, Line, _, Patterns, Guard, Body}, Domain, GuardDomain,
             Bindings, Ctx0) ->
    case segment_diags(Patterns, Ctx0#ctx.fname) of
        %% Broken segment bindings make downstream type diagnostics invalid.
        [_ | _] = SegErrors -> SegErrors;
        [] -> clause_diags_1(C, Line, Patterns, Guard, Body, Domain, GuardDomain,
                             Bindings, Ctx0)
    end.

clause_diags_1(C, Line, Patterns, Guard, Body, Domain, GuardDomain, Bindings, Ctx0) ->
    guard_diags(Guard, Ctx0) ++
    case scope_diags(C) of
        [] ->
            Ctx = Ctx0#ctx{binds = Bindings},
            Scope = clause_scope(Patterns, Bindings, Domain),
            GuardScope = clause_scope(Patterns, Bindings, GuardDomain),
            %% The declared return supplies a body lambda's expected arrow.
            {Ty, Diags} = expected(Body, Ctx#ctx.ret, Scope, Ctx),
            mixed_guard_diags(Guard, GuardScope, Ctx) ++ Diags
                ++ return_diags(Ty, Line, Ctx);
        Errors ->
            %% Unbound names yield `term`; skip typing to avoid cascading
            %% errors.
            Errors
    end.

%% Guard refinement credits only readable guards. This check retains numeric
%% refusals: the emitter adds integer tests to integer comparisons, so a float
%% compared against an int literal would silently never match.
mixed_guard_diags(none, _Scope, _Ctx) -> [];
mixed_guard_diags({guard, Expr}, Scope, Ctx) ->
    %% `guard_diags/2` owns illegal-call errors. Typing such calls can raise,
    %% including on inaccessible qualified modules; suppress those raises.
    try {type_of(Expr, Scope, Ctx), guard_row_errors(Expr, Scope, Ctx)} of
        {{_, Diags}, RowErrors} ->
            Kept = [in_guard(D, Ctx) || D <- Diags, keep_from_guard(D)],
            Kept ++ [D || D <- RowErrors, not lists:member(D, Kept)]
    catch
        _:_ -> []
    end.

%% A standard operation admitted in a guard (F85) is typed here, and all its
%% errors kept: a guard over the wrong argument would otherwise fail quietly,
%% where the same call in a body is refused.
%% A call the guard refuses is reported by `guard_diags/2` alone, so an error
%% about it here would be a second, contradicting message at the same place.
guard_row_errors(Expr, Scope, Ctx) ->
    Refused = [At || {At, _} <- guard_calls(Expr)],
    [D || Call <- subtrees_of([e_qcall], Expr), guard_row(Call),
          {_, Diags} <- [type_of(Call, Scope, Ctx)],
          D = {error, At, _, _} <- Diags, row_error(D), not lists:member(At, Refused)].

in_guard({ihole, L, Part}, Ctx) when Part =/= string ->
    {error, L, Ctx#ctx.fname, {interp_in_guard, Part}};
in_guard(D, _Ctx) -> D.

%% Preserve float-division sites for the emitter, including inside guards.
keep_from_guard({fdiv, _, _}) -> true;
keep_from_guard({vproj, _, _}) -> true;
%% F66: a hole the BEAM prints only through a BIF no guard may call is refused
%% here, the one place a guard's holes are typed. A `string` hole is a binary
%% segment, which a guard may build, so its note goes on to the emitter.
keep_from_guard({ihole, _, _}) -> true;
keep_from_guard({error, _, _, {interp_hole, _, _}}) -> true;
keep_from_guard(D)            -> mixed_pair(D).

mixed_pair({error, _, _, {mixed_operands, _, _, _, _}}) -> true;
%% Numeric-union refusals must survive guard filtering too.
mixed_pair({error, _, _, {numeric_union_operand, _, _, _, _}}) -> true;
%% F67: a guard over an operand with no numeric part is silently false, not a
%% crash, so the refusal matters there most of all.
mixed_pair({error, _, _, {non_numeric_operand, _, _, _, _, _}}) -> true;
mixed_pair(_)                                           -> false.

%%% --- Binary patterns ---
%%%
%%% A size must name an earlier binding in the same binary, which erlc would
%%% otherwise report under a name the author never wrote. A switch arm, a
%%% generator and a raises pattern may also read a name bound before them
%%% (ticket 135); a sibling position of the same pattern sizes nothing at any
%%% site (ENG-1169). None of them binds a name already in scope, so the outer
%%% names are all it may read.

segment_diags(Patterns, Name) ->
    segment_diags(Patterns, [], Name).

%% `Outer` holds the names a size may read from outside the pattern.
segment_diags(Patterns, Outer, Name) ->
    lists:append([bin_diags(P, Outer, Name) || P <- Patterns]).

%% An arm or a generator: its sizes may also read what is in `Scope` before it.
%% Only the size check reaches them; a head's width and literal rules do not.
scoped_segment_diags(P, Scope, Name) ->
    [D || D = {error, _, _, {segment_size_not_bound, _, _}}
              <- segment_diags([P], maps:keys(Scope), Name)].

bin_diags({p_bin, _, Segs}, Outer, Name)  -> seg_list_diags(Segs, Outer, Name);
bin_diags({p_tuple, _, Ps}, Outer, Name)  -> segment_diags(Ps, Outer, Name);
bin_diags({p_map, _, Fs}, Outer, Name)    -> segment_diags([P || {_, P} <- Fs], Outer, Name);
bin_diags({p_rec, _, _, Fs}, Outer, Name) -> segment_diags([P || {_, P} <- Fs], Outer, Name);
bin_diags({p_bind, _, _, P}, Outer, Name) -> bin_diags(P, Outer, Name);
bin_diags({p_list, _, Items, Rest}, Outer, Name) ->
    segment_diags(Items, Outer, Name)
        ++ case Rest of nil -> []; R -> bin_diags(R, Outer, Name) end;
bin_diags(_, _, _)                        -> [].

seg_list_diags(Segs, Outer, Name) ->
    lists:reverse(element(2, lists:foldl(
        fun(Seg, {Bound, Acc}) ->
            {seg_binds(Seg) ++ Bound, seg_diags(Seg, Segs, Bound, Name) ++ Acc}
        end, {Outer, []}, Segs))).

seg_binds({seg_bind, _, V, _}) -> [V];
seg_binds(_)                   -> [].

seg_diags(Seg, All, Bound, Name) ->
    size_diags(Seg, All, Bound, Name) ++ literal_diags(Seg, Name).

%% Erlang requires an unsized remainder segment to be last.
size_diags(Seg, All, Bound, Name) when element(1, Seg) =:= seg_bind;
                                       element(1, Seg) =:= seg_wild ->
    Line = element(2, Seg),
    Size = element(tuple_size(Seg), Seg),
    Last = lists:last(All),
    case Size of
        rest when Seg =/= Last ->
            [{error, Line, Name, {unsized_segment_not_last, Size, Line}}];
        {width, N} when not (is_integer(N) andalso N > 0) ->
            [{error, Line, Name, {segment_width_not_positive, N, Line}}];
        {sized_by, V} ->
            case lists:member(V, Bound) of
                true  -> [];
                false -> [{error, Line, Name, {segment_size_not_bound, V, Line}}]
            end;
        _ -> []
    end;
size_diags(_, _, _, _) -> [].

literal_diags({seg_int, Line, K, N}, Name) when is_integer(N), N > 0 ->
    Max = (1 bsl N) - 1,
    case K >= 0 andalso K =< Max of
        true  -> [];
        false -> [{error, Line, Name, {segment_literal_too_wide, K, N, Line}}]
    end;
literal_diags({seg_int, Line, _K, N}, Name) ->
    [{error, Line, Name, {segment_width_not_positive, N, Line}}];
literal_diags(_, _) -> [].

%% Guards share the expression grammar, so reject forms before emission: `_`
%% crashes `bs_emit:expr/2`; switches and raises are illegal Erlang guards.
%% Calls are legal only to guard BIFs, as defined by erl_internal:guard_bif/2.
%% Rationale: compiler/features/F41-call-in-guard.md.
guard_diags(none, _Ctx) -> [];
guard_diags({guard, Expr}, C) ->
    [{error, L, C#ctx.fname, wildcard_as_value} || L <- nodes_of(e_wild, Expr)]
        ++ [{error, L, C#ctx.fname, switch_in_guard} || L <- nodes_of(e_switch, Expr)]
        ++ [{error, L, C#ctx.fname, raise_in_guard} || L <- nodes_of(e_raise, Expr)]
        ++ [{error, L, C#ctx.fname, comprehension_in_guard} || L <- nodes_of(e_comp, Expr)]
        ++ [{error, L, C#ctx.fname, R} || {L, R} <- guard_calls(Expr)].

%% The walk stops at each call it meets, so a call a guard admits hands its own
%% arguments back to it: `Set.Has(s, Big(n))` refuses `Big` (F85).
guard_calls(Expr) ->
    lists:append([guard_call(Call)
                  || Call <- subtrees_of([e_call, e_qcall, e_inst, e_foreign_call, e_apply,
                                          e_lambda, e_switch, e_raise, e_comp], Expr)]).

%% Diagnostics preserve authored callee spelling, before import resolution.
%% Stop at switches, raises and comprehensions: their own errors cover nested
%% calls.
guard_call({e_switch, _, _, _}) -> [];
guard_call({e_comp, _, _, _}) -> [];
guard_call({e_raise, _, _}) -> [];
guard_call({e_call, L, Name, _Args}) ->
    [{L, {call_in_guard, Name}}];
%% BEAM guards admit neither lambdas nor calls through bound names.
guard_call({e_apply, L, Var, _Args}) ->
    [{L, {call_in_guard, Var}}];
guard_call({e_lambda, L, _, _}) ->
    [{L, lambda_in_guard}];
guard_call({e_inst, L, Name, _TypeArgs, _Args}) ->
    [{L, {call_in_guard, Name}}];
guard_call(Call = {e_qcall, L, Mod, Fun, Args}) ->
    case guard_row(Call) of
        true  -> guard_calls(Args);
        false -> [{L, {call_in_guard, qualified_name(Mod, Fun)}}]
    end;
guard_call({e_foreign_call, L, erlang, Fun, Args}) ->
    case erl_internal:guard_bif(Fun, length(Args)) of
        true  -> guard_calls(Args);
        false -> [{L, {foreign_call_in_guard, foreign_name(erlang, Fun)}}]
    end;
guard_call({e_foreign_call, L, Mod, Fun, _Args}) ->
    [{L, {foreign_call_in_guard, foreign_name(Mod, Fun)}}].

%% Stop at matched nodes to avoid duplicate errors for nested refused forms.
%% All expression nodes carry their source line in the second tuple element.
nodes_of(Tag, T) -> [element(2, N) || N <- subtrees_of([Tag], T)].

subtrees_of(Tags, T) when is_tuple(T), tuple_size(T) > 0 ->
    case lists:member(element(1, T), Tags) of
        true  -> [T];
        false -> subtrees_of(Tags, tuple_to_list(T))
    end;
subtrees_of(Tags, L) when is_list(L) ->
    lists:append([subtrees_of(Tags, E) || E <- L]);
subtrees_of(_Tags, _) -> [].

%% Every emitted function has a -spec; the body must satisfy its return type.
return_diags(Ty, Line, #ctx{ret = Ret, fname = Name}) ->
    case bs_types:subtract(Ty, Ret) of
        R ->
            case bs_types:is_none(R) of
                true  -> [];
                false -> [{error, Line, Name, {return_not_declared, R}}]
            end
    end.

%% Read variable types from the refined domain at the recorded pattern path; a
%% bare variable's pattern type is only `term`.
clause_scope(Patterns, Bindings, Domain) ->
    Named = lists:append([pattern_vars(P) || P <- Patterns]),
    maps:from_list([{V, var_type(V, Bindings, Domain)} || V <- Named]).

var_type(V, Bindings, Domain) ->
    case maps:get(V, Bindings, undefined) of
        %% Unaddressable list-item bindings use the safe overestimate `term`.
        undefined -> bs_types:term();
        no_path   -> bs_types:term();
        Path      -> at_path(Domain, Path)
    end.

%% Union alternatives at each path step: tuple domains contain products, and
%% map domains contain members.
at_path(Ty, []) -> Ty;
at_path(#{tuples := top}, [I | _]) when is_integer(I) -> bs_types:term();
at_path(#{tuples := Products}, [I | Rest]) when is_integer(I) ->
    at_path(union_of([lists:nth(I, P) || P <- Products, length(P) >= I]), Rest);
at_path(#{maps := top}, [{field, _} | _]) -> bs_types:term();
at_path(#{maps := Members}, [{field, K} | Rest]) ->
    at_path(union_of([maps:get(K, Fs) || {_, Fs} <- Members, maps:is_key(K, Fs)]), Rest);
%% Binary types have no addressable components; the pattern's segment width
%% supplies the type instead.
at_path(_Ty, [{seg, SegTy} | Rest]) ->
    at_path(SegTy, Rest);
%% F56: the tail after string literals is a `string` exactly when the subject's
%% binary part is.
at_path(Ty, [{str_tail} | Rest]) ->
    Bin = bs_types:intersect(Ty, bs_types:binary_top()),
    Tail = case not bs_types:is_none(Bin)
                    andalso bs_types:is_subtype(Bin, bs_types:string()) of
               true  -> bs_types:string();
               false -> bs_types:binary_top()
           end,
    at_path(Tail, Rest);
at_path(Ty, [{elem} | Rest]) ->
    at_path(elem_of(Ty), Rest);
%% A non-empty list's tail may be empty, with the same element type.
at_path(Ty, [{tail} | Rest]) ->
    at_path(bs_types:list(elem_of(Ty)), Rest).

elem_of(Ty) -> bs_types:list_elem(Ty).

union_of([]) -> bs_types:none();
union_of(Ts) -> bs_types:union(Ts).

%%% --- Synthesis and containment ---

%% Nested calls are checked during synthesis, when argument types are known.
type_of({e_int, _, N}, _S, _C)  -> {bs_types:range(N, N), []};
type_of({e_float, _, F}, _S, _C) -> {bs_types:float_lit(F), []};
%% Unary minus preserves int/float kind; rewriting it as `0 - e` would
%% introduce mixed operands for floats.
%% F67: unary `-` refuses an operand with no numeric part, as binary `-` does,
%% and over an uninhabited operand is uninhabited: `none` is a subtype of
%% `float`, so it answered `float` and the return check refused that.
type_of({e_neg, L, E}, S, C) ->
    {Ty, D} = type_of(E, S, C),
    case operand_verdict(Ty, C) of
        uninhabited -> {reported(), D};
        lacks       -> {reported(), D ++ [non_numeric_operand('-', operand, Ty, L, C)]};
        numeric ->
            case in_part(Ty, float) of
                true  -> {bs_types:float_top(), D};
                false -> {bs_types:int(), D}
            end
    end;
type_of({e_atom, _, A}, _S, _C) -> {bs_types:atom_lit(A), []};
%% The lexer guarantees UTF-8 for string literals; downstream passes trust it.
type_of({e_str, _, Bytes}, _S, _C) -> {bs_types:str_lit(iolist_to_binary(Bytes)), []};
%% F66: a template is a `string`, since joining valid UTF-8 gives valid UTF-8,
%% and each hole's part is read from its type (ticket 112 A3).
type_of({e_interp, _, Parts}, S, C) ->
    {bs_types:string(), lists:append([hole_diags(L, E, S, C) || {hole, L, E} <- Parts])};
type_of({e_var, _, V}, S, _C)   -> {maps:get(V, S, bs_types:term()), []};
%% `_` parses as an expression for destructuring, but erlc forbids it as a
%% value.
type_of({e_wild, L}, _S, C) ->
    {reported(), [{error, L, C#ctx.fname, wildcard_as_value}]};
%% A raise cannot return, so bottom satisfies any declared return and adds
%% nothing to the justified return type. Unlike reported(), it is not an error.
type_of({e_raise, _, Reason}, S, C) ->
    {_, D} = type_of(Reason, S, C),
    {bs_types:none(), D};
%% F86: an assertion is `:ok` when it holds and crashes when it does not, so it
%% types its operands and adds nothing of its own but the `bool` check. Only a
%% test body may hold one; `assert_outside_test` is found before this runs,
%% and marks the text of each it refuses.
type_of({e_assert, L, Form, refused}, S, C) ->
    {reported(), assert_diags(L, Form, S, C)};
type_of({e_assert, L, Form, _Text}, S, C) ->
    {bs_types:atom_lit(ok), assert_diags(L, Form, S, C)};
type_of({e_tuple, _, Es}, S, C) ->
    {Tys, D} = type_of_all(Es, S, C),
    {bs_types:tuple(Tys), D};
%% F67: a `+` chain is typed as the left fold the parser built, each `+` at its
%% own position, so a refusal inside it can print the whole chain as one
%% template rather than the first two operands the fold reaches.
type_of({e_op, _, '+', _, _} = E, S, C) ->
    Chain = plus_chain(E),
    Typed = [{L, type_of(X, S, C)} || {L, X} <- Chain],
    Template = chain_template(Chain, [T || {_, {T, _}} <- Typed]),
    [{_, {T0, D0}} | Rest] = Typed,
    lists:foldl(fun({L, {BTy, DB}}, {ATy, D}) ->
                        {Ty, DOp} = op_result('+', ATy, BTy, L, C),
                        {Ty, D ++ DB ++ [with_template(X, Template) || X <- DOp]}
                end, {T0, D0}, Rest);
%% Arithmetic synthesises numeric types, not exact result intervals.
type_of({e_op, L, Op, A, B}, S, C) ->
    {ATy, D1} = type_of(A, S, C),
    {BTy, D2} = type_of(B, S, C),
    {Ty, D3} = op_result(Op, ATy, BTy, L, C),
    {Ty, D1 ++ D2 ++ D3 ++ divisor_diags(Op, BTy, L, C)};
type_of({e_nil, _}, _S, _C) -> {bs_types:nil(), []};
type_of({e_list, _, Items, Rest}, S, C) ->
    {Tys, D1} = type_of_all(Items, S, C),
    {RestElem, D2} =
        case Rest of
            nil -> {bs_types:none(), []};
            R   -> {RT, RD} = type_of(R, S, C), {elem_of(RT), RD}
        end,
    {bs_types:cons(union_of(Tys ++ [RestElem])), D1 ++ D2};
type_of({e_block, _, Binds, Final}, S, C) ->
    {S1, D1} = lists:foldl(fun(B, Acc) -> bind_step(B, Acc, C) end, {S, []}, Binds),
    {T, D2} = type_of(Final, S1, C),
    {T, D1 ++ D2};
%% Projection requires the field in every member; the residual names those
%% without.
type_of({e_proj, L, V, Field}, S, C) ->
    Recv = maps:get(V, S, bs_types:term()),
    case view_projection(Recv, Field) of
        {ok, Pos, Ty} -> {Ty, [{vproj, L, Pos}]};
        none          -> record_projection(L, Recv, Field, C)
    end;
%% F57: a brace with no type name builds an exact field set from its values'
%% types; the check sites compare it against what the site expects, as they do
%% any value. A repeated key is refused: an Erlang map literal keeps the last.
%% Rationale: compiler/features/F57-brace-expression.md.
type_of({e_map, L, Fields}, S, C) ->
    brace(L, Fields, fun(Es) -> type_of_all(Es, S, C) end, C);
type_of({e_record, L, Name, Fields}, S, C) ->
    case bs_types:is_view(Name) of
        true  -> {reported(), [{error, L, C#ctx.fname, {view_constructed, Name}}]};
        false -> record_construction(L, Name, Fields, S, C)
    end;
type_of({e_with, L, Base, Fields}, S, C) ->
    {T, D1} = type_of(Base, S, C),
    %% An update of a view builds a new one, which only the VM does.
    case view_name(T) of
        {ok, Name} ->
            {reported(), D1 ++ [{error, L, C#ctx.fname, {view_constructed, Name}}]};
        none ->
            update(L, T, Fields, D1, S, C)
    end;
%% A comprehension types each generator's pattern against its list's element
%% type, as an arm against its subject, and skips what the pattern refuses, so
%% no residual is owed. Its type is a list of its head's.
%% Rationale: compiler/features/F65-comprehensions.md.
type_of({e_comp, _L, Head, Quals}, S, C) ->
    %% The parser puts a generator first, so a guard always has one before it.
    {Scope, D0} = comp_quals(Quals, S, C, none, []),
    {HeadTy, D1} = type_of(Head, Scope, C),
    {bs_types:list(HeadTy), D0 ++ D1};
%% A switch uses the clause walk over one synthesised column, sharing pattern
%% and guard refinement, certainty and residuals. Its type unions arm results.
type_of({e_switch, L, Subject, Arms}, S, C) ->
    {SubjTy, D0} = type_of(Subject, S, C),
    {Ty, D1} = switch_over(L, SubjTy, Arms, S, C, authored),
    {Ty, D0 ++ D1};
%% Check the switch generated by bs_lower. An infallible subject gets a valve
%% diagnostic; the generated value catch-all is exempt from authored-arm rules.
%% Rationale: compiler/features/F30-valve-short-circuit-set.md.
type_of({e_valve, L, {e_switch, _, Subject, Arms}}, S, C) ->
    {SubjTy, D0} = type_of(Subject, S, C),
    %% All but the last arm define the stop set; derive it from bs_lower's
    %% patterns so lowering and checking cannot disagree.
    StopPats = [P || {arm, _, P, _, _} <- lists:droplast(Arms)],
    StopTy = union_of([element(1, pattern_type(P, [], C#ctx.types))
                       || P <- StopPats]),
    case bs_types:is_none(bs_types:intersect(StopTy, SubjTy)) of
        true ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname, {valve_on_infallible, SubjTy}}]};
        false ->
            {Ty, D1} = switch_over(L, SubjTy, Arms, S, C, generated),
            %% bs_lower runs before typing and emits both stop arms. Prune
            %% unreachable arms before emission to avoid Dialyzer warnings.
            %% Keep the emptiness predicate identical to `arms/10`: disjoint
            %% stop patterns make each arm's domain its intersection with
            %% SubjTy. The note records dead arms; the stop set remains fixed.
            {Ty, D0 ++ D1 ++ prune_note(Arms, SubjTy, C)}
    end;
%% ValidateAs generates code for a concrete compile-time type; no runtime type
%% variable or callee survives. Check nested argument expressions even though
%% validation accepts any input type.
%% Rationale: compiler/features/F18-validate-as.md.
type_of({e_inst, L, 'ValidateAs', TypeArgs, Args}, S, C) ->
    {_, D0} = type_of_all(Args, S, C),
    case {TypeArgs, Args, over_variable(TypeArgs, C)} of
        {_, _, [V | _]} ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_over_type_variable, 'ValidateAs', V}}]};
        {[TypeExpr], [_], []} ->
            validated(L, TypeExpr, D0, C);
        _ ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_arity, 'ValidateAs', length(TypeArgs),
                      length(Args)}}]}
    end;
%% FromJson is `json:decode` then ValidateAs, so its target meets the same
%% refusals and its result is the same type. wire_form_refused/2 checks the
%% wire form before body typing. The argument is the text, a `binary`: a body
%% arrives as bytes and the decoder refuses the ones that are not UTF-8.
%% Rationale: compiler/features/F69-from-json.md, F74-from-json-binary.md.
type_of({e_inst, L, 'FromJson', TypeArgs, Args}, S, C) ->
    case {TypeArgs, Args, over_variable(TypeArgs, C)} of
        {_, _, [V | _]} ->
            {_, D0} = type_of_all(Args, S, C),
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_over_type_variable, 'FromJson', V}}]};
        {[TypeExpr], [_], []} ->
            Text = bs_types:binary_top(),
            {ATys, D0} = expected_all(Args, [Text], S, C),
            validated(L, TypeExpr,
                      arg_diags(L, 'FromJson', Args, ATys, [Text], 1, C) ++ D0, C);
        _ ->
            {_, D0} = type_of_all(Args, S, C),
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_arity, 'FromJson', length(TypeArgs),
                      length(Args)}}]}
    end;
%% ParseAtom generates matches from printed names to a finite set of atoms. Its
%% result is T | :nothing for strings naming no member.
%% Rationale: compiler/features/F39-parse-atom.md.
type_of({e_inst, L, 'ParseAtom', TypeArgs, Args}, S, C) ->
    {ATys, D0} = type_of_all(Args, S, C),
    case {TypeArgs, Args, over_variable(TypeArgs, C)} of
        {_, _, [V | _]} ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_over_type_variable, 'ParseAtom', V}}]};
        {[TypeExpr], [_], []} ->
            Ty = resolve(TypeExpr, C#ctx.types),
            case parse_atom_members(Ty) of
                error ->
                    {reported(),
                     D0 ++ [{error, L, C#ctx.fname, {parse_atom_not_finite, Ty}}]};
                {ok, _} ->
                    parse_atom_arg(L, Ty, ATys, D0, C)
            end;
        _ ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_arity, 'ParseAtom', length(TypeArgs),
                      length(Args)}}]}
    end;
%% wire_form_refused/2 checks wire forms before body typing. Here T must be
%% ground and the argument must be contained in T, as for an ordinary call.
type_of({e_inst, L, 'ToJson', TypeArgs, Args}, S, C) ->
    case {TypeArgs, Args, over_variable(TypeArgs, C)} of
        {_, _, [V | _]} ->
            {_, D0} = type_of_all(Args, S, C),
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_over_type_variable, 'ToJson', V}}]};
        {[TypeExpr], [_], []} ->
            Ty = resolve(TypeExpr, C#ctx.types),
            {ATys, D0} = expected_all(Args, [Ty], S, C),
            {bs_types:string(), arg_diags(L, 'ToJson', Args, ATys, [Ty], 1, C) ++ D0};
        _ ->
            {_, D0} = type_of_all(Args, S, C),
            {reported(),
             D0 ++ [{error, L, C#ctx.fname,
                     {obligation_arity, 'ToJson', length(TypeArgs),
                      length(Args)}}]}
    end;
%% ToExistingAtom takes no type argument, but remains in the parser's closed
%% bracket-name set so an instantiation gets an arity diagnostic.
type_of({e_inst, L, 'ToExistingAtom', TypeArgs, Args}, S, C) ->
    to_existing_atom(L, TypeArgs, Args, S, C);
type_of({e_inst, L, Name, _TypeArgs, Args}, S, C) ->
    {_, D0} = type_of_all(Args, S, C),
    Reason = case lists:member(Name, codegen_obligations()) of
                 true  -> {obligation_unbuilt, Name};
                 false -> {not_an_obligation, Name}
             end,
    {reported(), D0 ++ [{error, L, C#ctx.fname, Reason}]};
%% Must precede user-function lookup; compiler_known_function/1 reserves this
%% name against user declarations.
type_of({e_call, L, 'ToExistingAtom', Args}, S, C) ->
    to_existing_atom(L, [], Args, S, C);
type_of({e_call, L, Name, Args}, S, C) ->
    call(L, unqualified_key(Name, length(Args), L, C), Name, Args, S, C);
%% A lambda requires an expected arrow; type_of/3 has no expectation.
type_of({e_lambda, L, _Params, _Body}, _S, C) ->
    {reported(), [{error, L, C#ctx.fname, lambda_without_expectation}]};
type_of({e_fname, L, Name, unknown}, S, C) ->
    case declared_arities(Name, C) of
        [N]  -> fname_type(L, Name, N, S, C);
        Many -> {reported(), [{error, L, C#ctx.fname, {name_arity_unfixed, Name, Many}}]}
    end;
type_of({e_fname, L, Name, Arity}, S, C) ->
    fname_type(L, Name, Arity, S, C);
%% Callable types contain only arrows of the requested arity. Arguments must
%% fit the meet of domains; results join codomains. `term` is not callable.
%% Rationale: compiler/features/F46-function-as-a-value.md.
type_of({e_apply, L, V, Args}, S, C) ->
    Ty = maps:get(V, S, bs_types:term()),
    N = length(Args),
    Arrows = case bs_types:arrows(Ty) of
                 top -> [];
                 Fs  -> Fs
             end,
    Callable = Arrows =/= []
        andalso lists:all(fun({Ds, _}) -> length(Ds) =:= N end, Arrows)
        andalso bs_types:is_none(bs_types:subtract(Ty, bs_types:funs_of(Ty))),
    case {bs_types:is_none(Ty), Callable} of
        {true, _} ->
            %% Suppress a second error for an already-refused expression.
            {_, D} = type_of_all(Args, S, C),
            {reported(), D};
        {_, false} ->
            {_, D} = type_of_all(Args, S, C),
            {reported(), D ++ [{error, L, C#ctx.fname, {not_callable, V, N, Ty}}]};
        {_, true} ->
            Doms = [lists:foldl(fun bs_types:intersect/2, bs_types:term(),
                                [lists:nth(I, Ds) || {Ds, _} <- Arrows])
                    || I <- lists:seq(1, N)],
            {ATys, D} = expected_all(Args, Doms, S, C),
            Ret = bs_types:union([Cod || {_, Cod} <- Arrows]),
            {Ret, arg_diags(L, V, Args, ATys, Doms, 1, C) ++ D}
    end;
type_of({e_foreign_call, L, Mod, Fun, Args}, S, C) ->
    call(L, {f, Mod, Fun, length(Args)}, foreign_name(Mod, Fun), Args, S, C);
type_of({e_qcall, L, Mod0, Fun, Args}, S, C) ->
    %% Handle reserved qualifiers before import resolution: they have no
    %% entries in the import tables. A protocol's name qualifies its
    %% operations the same way (F64).
    %% A `?` after the dot asks for a second form, which only the compiler
    %% supplies (ticket 108): under any other qualifier it is refused here,
    %% before the name is looked up as a function nobody could have declared.
    case {maps:is_key(Mod0, protocol_table()),
          lists:member(Mod0, reserved_qualifiers()),
          bs_lower:form(Fun)} of
        {true, _, plain} -> protocol_call(L, Mod0, Fun, Args, S, C);
        {false, true, _} -> reserved_call(L, Mod0, Fun, Args, S, C);
        {_, _, {second, Plain}} ->
            {_ATys, D} = type_of_all(Args, S, C),
            {reported(),
             D ++ [{error, L, C#ctx.fname, {second_form_not_standard, Mod0, Plain}}]};
        _ ->
            Mod = qualified_module(Mod0, L, C),
            call(L, {q, Mod, Fun, length(Args)}, qualified_name(Mod, Fun),
                 Args, S, C)
    end;
%% An argument a caller typed before choosing what to check it against
%% (`kinded_op/8`): its type and what typing it said, as they were.
type_of({e_typed, _E, Ty, D}, _S, _C) ->
    {Ty, D};
type_of(_, _S, _C) ->
    {bs_types:term(), []}.

%% Codegen type arguments must be ground before resolve/2: signature variables
%% erase to names absent from the emitter's validator environment.
over_variable(TypeArgs, C) ->
    lists:append([vars_in(T, C#ctx.tvars) || T <- TypeArgs]).

%% What a validation of `TypeExpr` returns, or the reason it cannot be
%% generated. resolve/2 owns diagnostics for unknown, cyclic or recursive
%% types. Fun types cannot be recovered at runtime for validation. Check
%% member separability last so arrows and collapse each produce only their own
%% diagnostic.
validated(L, TypeExpr, D0, C) ->
    Ty = resolve(TypeExpr, C#ctx.types),
    case {has_arrow(Ty), validate_collapses(Ty, C#ctx.types)} of
        {true, _} ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname, {validate_over_arrow, Ty}}]};
        {_, true} ->
            {reported(),
             D0 ++ [{error, L, C#ctx.fname, {validate_collapses, Ty}}]};
        _ ->
            case inseparable_pair(Ty) of
                {A, B} ->
                    {reported(),
                     D0 ++ [{error, L, C#ctx.fname,
                             {validate_indiscriminable, Ty, A, B}}]};
                none ->
                    {validate_result(Ty, C#ctx.types), D0}
            end
    end.

%% Namespace imports may shadow reserved qualifiers. Reject only ambiguous
%% short-qualified calls; imports, unqualified and fully qualified calls stand.
reserved_call(L, Q, Fun, Args, S, C) ->
    case maps:get(Q, maps:get(mods, C#ctx.imports, #{}), []) of
        [] -> reserved_op(L, Q, Fun, Args, S, C);
        Claimants ->
            {_ATys, D} = type_of_all(Args, S, C),
            {reported(),
             D ++ [{error, L, C#ctx.fname,
                    {reserved_qualifier_shadowed, Q, Fun, lists:sort(Claimants)}}]}
    end.

reserved_op(L, Q, Fun, Args, S, C) ->
    Name = {Q, Fun, length(Args)},
    Shown = qualified_name(Q, Fun),
    case {row_kinds(Name), declared_sig(Name)} of
        {[], {ok, Sig}} ->
            {Ret, Own, ArgD, ATys} = declared_op(L, Shown, Sig, Args, S, C),
            D = Own ++ ArgD,
            {Ret, D ++ sought_diags(L, Q, Fun, ATys, D, C)};
        {[], none} ->
            written_op(L, Q, Fun, Args, S, C);
        {Kinds, none} ->
            kinded_op(L, Q, Name, Shown, Kinds, Args, S, C)
    end.

%% An operation with a row for each kind of collection. The first argument is
%% typed once, on its own, and the row is picked from its type (ticket 96 Q5);
%% the rest are typed under that row alone, which is what gives a lambda its
%% parameters. The typed argument is handed on as it stands, so a nest of such
%% calls is typed once at each depth.
kinded_op(L, Q, Name, Shown, Kinds, [Coll | Rest], S, C) ->
    {CTy, CD} = type_of(Coll, S, C),
    Args = [{e_typed, Coll, CTy, CD} | Rest],
    Under = fun(Kind) ->
                Key = erlang:append_element(Name, Kind),
                {ok, Sig} = declared_sig(Key),
                {Ret, Own, ArgD, _ATys} = declared_op(L, Shown, Sig, Args, S, C),
                {Ret, [{erow, L, Key} | Own ++ ArgD]}
            end,
    case {two_kinds(Q, [CTy]), bs_types:is_none(CTy)} of
        %% Neither row's signature has anything to say about the other
        %% arguments, so they are not typed: this is the one complaint.
        {true, _} ->
            {reported(), CD ++ [{error, L, C#ctx.fname, {enum_two_kinds, Shown, CTy}}]};
        %% Nothing reaches the call, so its argument says nothing of the kind:
        %% the first row the rest of the call is well typed under.
        {false, true} ->
            Tried = [Under(Kind) || Kind <- Kinds],
            %% The argument's own complaint is in every row's answer, and
            %% says nothing of which row the rest of the call fits.
            Clean = [R || R = {_, D} <- Tried,
                          not lists:any(fun is_error/1, D -- CD)],
            %% With none clean, a row its lambda has the parameters for says
            %% what the lambda's body gets wrong; a row it does not fit says
            %% only that, which is the wrong row's complaint.
            Fits = [R || R = {_, D} <- Tried, not unexpected_lambda(Rest, D)],
            hd(Clean ++ Fits ++ Tried);
        {false, false} ->
            Under(picked_kind(CTy, Kinds))
    end.

is_error(D) -> element(1, D) =:= error.

%% Whether a lambda these arguments would hand their expectation to was told
%% that nothing expects it. A lambda in another call's arguments is that
%% call's, and its complaint says nothing of this one.
unexpected_lambda(Args, D) ->
    lists:any(fun(E) -> lambda_unexpected_at(Args, E) end, D).

lambda_unexpected_at(Args, {error, L, _Fn, lambda_without_expectation}) ->
    lists:member(L, lists:append([fed_lambdas(A) || A <- Args]));
lambda_unexpected_at(_Args, _E) ->
    false.

%% Where the lambdas are that an argument passes its expectation on to: the
%% forms `expected/4` hands an expected type down through. A block is not
%% among them, since no argument can be one.
fed_lambdas({e_lambda, L, _, _})      -> [L];
fed_lambdas({e_switch, _, _, Arms})   -> lists:append([fed_lambdas(Body)
                                                       || {arm, _, _, _, Body} <- Arms]);
fed_lambdas({e_map, _, Fields})       -> lists:append([fed_lambdas(V) || {_, V} <- Fields]);
fed_lambdas({e_tuple, _, Es})         -> lists:append([fed_lambdas(E) || E <- Es]);
fed_lambdas({e_list, _, Items, Rest}) -> lists:append([fed_lambdas(E) || E <- Items])
                                             ++ case Rest of nil -> []; _ -> fed_lambdas(Rest) end;
fed_lambdas(_)                        -> [].

%% Whether a value of this type may be a list, and whether it may be a map.
may_be(Ty) ->
    {not bs_types:is_none(bs_types:intersect(Ty, any_list())),
     not bs_types:is_none(bs_types:intersect(Ty, any_map()))}.

any_list() -> bs_types:list(bs_types:term()).
any_map()  -> bs_types:map_dom(bs_types:term(), bs_types:term()).

%% The map's row for a value that may be a map and cannot be a list; the
%% first row for everything else, where its signature says what is wrong.
picked_kind(Ty, Kinds = [First | _]) ->
    case lists:member(map, Kinds) andalso may_be(Ty) =:= {false, true} of
        true  -> map;
        false -> First
    end.

%% `Enum` chooses its row from the first argument's type when the program is
%% compiled (ticket 96 Q5), so a value that may be a list or a map, and
%% nothing else, has no row to choose. A record is no map here, and `term` is
%% more than the two.
two_kinds('Enum', [Ty | _]) ->
    bs_types:is_subtype(Ty, bs_types:union(any_list(), any_map()))
        andalso may_be(Ty) =:= {true, true};
two_kinds(_Q, _ATys) -> false.

%% Only two inhabited types with no overlap are refused. An empty collection
%% says nothing, an argument already refused has its diagnostic, and a type
%% variable has no shape until a caller picks one (F45), so it could hold the
%% value sought.
sought_diags(L, Q, Fun, ATys, D, C) ->
    case {sought_row({Q, Fun, length(ATys)}), [E || E = {error, _, _, _} <- D]} of
        {{CI, Part, SI, Shape}, []} ->
            Coll = bs_types:unfold(lists:nth(CI, ATys)),
            Held = case Part of
                       elem -> bs_types:list_elem(Coll);
                       key  -> element(1, bs_types:map_kv(Coll))
                   end,
            Sought = case Shape of
                         one  -> lists:nth(SI, ATys);
                         each -> bs_types:list_elem(bs_types:unfold(lists:nth(SI, ATys)))
                     end,
            case bs_types:is_none(Held) orelse bs_types:is_none(Sought)
                 orelse holds_variable(Held, C) orelse holds_variable(Sought, C)
                 orelse not bs_types:is_none(bs_types:intersect(Held, Sought)) of
                true  -> [];
                false -> [{error, L, C#ctx.fname,
                           {sought_never_found, qualified_name(Q, Fun), SI, Shape,
                            Sought, Part, Held}}]
            end;
        _ -> []
    end.

%% A declaration's type variables are a part of their own while its body is
%% checked (F45), so a type holding one, at any depth, could be anything a
%% caller chooses there.
holds_variable(_Ty, #ctx{tvars = []}) -> false;
holds_variable(Ty, #ctx{tvars = Vars}) -> bs_types:names_var(Vars, Ty).

%% A row's text names builtins, its own variables and the prelude's lowercase
%% aliases (`option<V>`), so it resolves in that environment alone, where no
%% author's alias can capture a name it uses: an author's are PascalCase.
declared_op(L, Shown, {signature, _, _, R, Ps, _, TV}, Args, S, C) ->
    Env = stratum_one(),
    Template = case TV of
                   [] -> undefined;
                   _  -> template(TV, Ps, R, Env)
               end,
    checked_call_parts(L, Shown, Args, erased_sig(Ps, R, TV, Env), Template, S, C).

written_op(L, Q, Fun, Args, S, C) ->
    {ATys, D} = reserved_args(Q, Fun, Args, S, C),
    case reserved_sig(Q, Fun, length(Args), ATys) of
        %% Nothing answers the call, so nothing was there to type a lambda
        %% among its arguments by: that is this complaint, not a second one.
        error ->
            {reported(),
             [E || E <- D, not lambda_unexpected_at(Args, E)]
             ++ [{error, L, C#ctx.fname, unanswered(Q, Fun, length(Args))}]};
        {ok, {Ps, Ret}} ->
            {Ret, arg_diags(L, qualified_name(Q, Fun), Args, ATys, Ps, 1, C) ++ D}
    end.

%% What the table does not answer. A marked call is told apart three ways: its
%% second form exists at another arity; the operation has one form only, which
%% is named plainly, since there is no `?Sum` to go and find; or the qualifier
%% has no such operation under either form, and the marker is beside the point.
unanswered(Q, Fun, Arity) ->
    case {bs_lower:form(Fun), reserved_arities(Q, Fun)} of
        {{second, Plain}, []} ->
            case reserved_arities(Q, Plain) of
                [] -> {unknown_reserved_operation, Q, Plain, Arity, []};
                Takes ->
                    {no_second_form, Q, Plain, second_forms(Q), Takes,
                     lists:member({Q, Plain}, pairs_not_built())}
            end;
        {_, Have} ->
            {unknown_reserved_operation, Q, Fun, Arity, Have}
    end.

%% A pair a ticket has decided and nothing builds, where the operation's name
%% already answers at another arity: `Map.Update` with three arguments crashes
%% at a missing key and has a second form (ticket 118 Q4), and the row built
%% is the four-argument one that takes a default. Saying such a name "has no
%% second form" would be false, at whatever arity the marked call was written.
pairs_not_built() -> [{'Map', 'Update'}].

%% The operations under a qualifier that come as a pair, by their plain names.
second_forms(Q) ->
    lists:usort([Plain || {Q1, F, _} <- reserved_table(), Q1 =:= Q,
                          {second, Plain} <- [bs_lower:form(F)]]).

%% Type the list before the callback to supply its element-type expectation.
%% Fold also needs an accumulator expectation computed by iteration.
reserved_args('List', Op, [Xs, F], S, C) when Op =:= 'Map'; Op =:= 'Filter' ->
    {XTy, D1} = type_of(Xs, S, C),
    Elem = elem_expected(XTy),
    Cod = case Op of 'Map' -> bs_types:term(); 'Filter' -> bool() end,
    {FTy, D2} = expected(F, bs_types:fun_ty([Elem], Cod), S, C),
    {[XTy, FTy], D1 ++ D2};
reserved_args('List', Op, [Xs, Seed, F], S, C) when Op =:= 'Fold'; Op =:= 'FoldRight' ->
    {XTy, D1} = type_of(Xs, S, C),
    {STy, D2} = type_of(Seed, S, C),
    {FTy, D3} = fold_fun(F, STy, elem_expected(XTy), S, C, 3),
    {[XTy, STy, FTy], D1 ++ D2 ++ D3};
%% Flattening opens every list member, so a type variable, which a caller may
%% choose to be a list, is read at its extent: the result cannot promise it.
reserved_args('List', 'Flatten', [Xs], S, C) ->
    {XTy, D} = type_of(Xs, S, C),
    case holds_variable(bs_types:list_elem(bs_types:unfold(XTy)), C) of
        true  -> {[bs_types:list(bs_types:term())], D};
        false -> {[XTy], D}
    end;
reserved_args(_Q, _Fun, Args, S, C) ->
    type_of_all(Args, S, C).

%% Join the seed with callback results until the accumulator stabilises. After
%% three growing iterations, type the callback once more over `term`.
fold_fun(F, _Acc, Elem, S, C, 0) ->
    expected(F, bs_types:fun_ty([bs_types:term(), Elem], bs_types:term()), S, C);
fold_fun(F, Acc, Elem, S, C, N) ->
    {FTy, D} = expected(F, bs_types:fun_ty([Acc, Elem], bs_types:term()), S, C),
    Acc1 = bs_types:union(Acc, codomain(FTy, 2)),
    case bs_types:is_subtype(Acc1, Acc) of
        true  -> {FTy, D};
        false -> fold_fun(F, Acc1, Elem, S, C, N - 1)
    end.

bool() -> bs_types:union(bs_types:atom_lit(true), bs_types:atom_lit(false)).

assert_diags(_L, {eq, A, B, _}, S, C) ->
    {_, DA} = type_of(A, S, C),
    {_, DB} = type_of(B, S, C),
    DA ++ DB;
%% The bare form is a claim that something is true, so what it asserts must be
%% a `bool`: `assert Total(xs)` is a mistake for `assert Total(xs) == n`. A
%% type that already carries an error is not refused twice.
assert_diags(L, {bool, E}, S, C) ->
    {T, D} = type_of(E, S, C),
    case has_error(D) orelse bs_types:is_subtype(T, bool()) of
        true  -> D;
        false -> D ++ [{error, L, C#ctx.fname, {assert_not_bool, T}}]
    end;
%% The raises pattern is typed as an arm's is, which is where a nested type
%% prefix or relational pattern is refused; the emitter has no form for either.
%% The refusal is this assert's own, since an arm's advice, a clause of its own
%% or a `when` guard, has nowhere to go in a test.
assert_diags(_L, {raises, E, Pat, _}, S, C) ->
    Nested = try pattern_type(Pat, [], C#ctx.types) of
                 _ -> []
             catch
                 error:{Kind, Line} when Kind =:= type_prefix_nested;
                                         Kind =:= relational_pattern_nested ->
                     [{error, Line, C#ctx.fname, {raises_pattern_nested, Kind}}]
             end,
    {_, D} = type_of(E, S, C),
    %% Sized as an arm's is: by a name bound before the assert (F7.18).
    Nested ++ scoped_segment_diags(Pat, S, C#ctx.fname) ++ D.

has_error(Ds) -> lists:any(fun(D) -> element(1, D) =:= error end, Ds).

%% Bottom after a diagnostic satisfies enclosing containment checks,
%% suppressing cascading errors.
reported() -> bs_types:none().

%% Build result<T, ValidationError> from the standard environment's entry so
%% the validator's failure type cannot drift from its declaration.
validate_result(Ty, Env) ->
    bs_types:union(Ty, validate_error(Env)).

validate_error(Env) ->
    bs_types:tuple([bs_types:atom_lit(error),
                    maps:get('ValidationError', Env)]).

%% Reject targets that absorb the validator's tagged failure member.
validate_collapses(Ty, Env) ->
    absorbed(validate_error(Env), Ty).

%% T | M equals T exactly when M is a subtype of T. Validation and declaration
%% checks share this predicate to keep their collapse rules aligned.
absorbed(Member, Others) -> bs_types:is_subtype(Member, Others).

%% Validator members must be separable by clause heads. Declaration checking
%% asks only whether patterns reach members, which does not ensure separation.
inseparable_pair(Ty) ->
    first_inseparable(bs_types:constituents(Ty)).

first_inseparable([]) ->
    none;
first_inseparable([A | Rest]) ->
    case [B || B <- Rest, not bs_types:separable(A, B)] of
        [B | _] -> {A, B};
        []      -> first_inseparable(Rest)
    end.

%%% --- ParseAtom<T> ---

%% Require a nonempty finite atom union with no other type parts. Checking only
%% atoms would silently discard other members; cofinite sets cannot be
%% enumerated for code generation.
parse_atom_members(#{atoms := {finite, As}, ints := [], floats := {finite, []},
                     tuples := [], lists := [], maps := [], bins := [],
                     opaques := [], vars := [], funs := []}) when As =/= [] ->
    {ok, lists:usort(As)};
parse_atom_members(_) ->
    error.

%% Binary input distinguishes an unknown name from a value that is not a name.
%% `none` suppresses duplicate diagnostics for an already-refused argument.
parse_atom_arg(L, Ty, [ATy], D0, C) ->
    case bs_types:is_subtype(ATy, bs_types:binary_top()) of
        true  -> {bs_types:union(Ty, bs_types:atom_lit(nothing)), D0};
        false -> {reported(),
                  D0 ++ [{error, L, C#ctx.fname, {parse_atom_arg, ATy}}]}
    end.

%%% --- `ToExistingAtom` ---

%% The result includes the tagged failure even if the signature omits it. Input
%% must be `string`: failure returns the name as a string, and
%% `binary_to_existing_atom` raises `badarg` for both invalid UTF-8 and missing
%% names. `none` suppresses duplicate argument diagnostics.
%% Rationale: compiler/features/F54-to-existing-atom.md.
to_existing_atom(L, [], [Arg], S, C) ->
    {[ATy], D0} = type_of_all([Arg], S, C),
    case bs_types:is_subtype(ATy, bs_types:string()) of
        true  -> {existing_atom_result(), D0};
        false -> {reported(),
                  D0 ++ [{error, L, C#ctx.fname, {to_existing_atom_arg, ATy}}]}
    end;
to_existing_atom(L, TypeArgs, Args, S, C) ->
    {_, D0} = type_of_all(Args, S, C),
    {reported(),
     D0 ++ [{error, L, C#ctx.fname,
             {obligation_arity, 'ToExistingAtom', length(TypeArgs), length(Args)}}]}.

existing_atom_result() ->
    bs_types:union(bs_types:atom_top(),
                   bs_types:tuple([bs_types:atom_lit(error), bs_types:string()])).

%% `type_of/3` intercepts this name before callee lookup, so signatures and
%% clauses must both reject redeclarations.
compiler_known_function(Decls) ->
    Declared = [{N, L} || {signature, L, N, _, _, _, _} <- Decls]
            ++ [{N, L} || {clause, L, N, _, _, _} <- Decls],
    case [{N, L} || {N, L} <- Declared, N =:= 'ToExistingAtom'] of
        []           -> ok;
        [{N, L} | _] -> erlang:error({compiler_known_function, N, L})
    end.

%%% --- `ToJson<T>` and `FromJson<T>` ---
%%%
%%% `json:encode` rejects tuples, arrows and invalid UTF-8 binaries, and
%%% `json:decode` produces none of them. Walk the resolved type to find these
%%% behind aliases; `term` admits them too. Check clause bodies in the
%%% declaration pass: `bsc --api` skips typing bodies.
%%% Rationale: compiler/features/F50-to-json.md, F69-from-json.md.

wire_form_refused(Decls, Env) ->
    TVars = maps:from_list([{{N, length(Ps)}, TV}
                            || {signature, _, N, _, Ps, _, TV} <- Decls]),
    lists:foreach(
      fun({clause, _, Fn, Ps, _, _} = Clause) ->
              Vars = maps:get({Fn, length(Ps)}, TVars, []),
              lists:foreach(
                fun({e_inst, L, Name, [TE], _}) ->
                        wire_site(Name, L, Fn, TE, Vars, Env)
                end, wire_nodes(Clause));
         (_) ->
              ok
      end, Decls).

%% Walk arbitrary expression positions without duplicating the node grammar.
%% The dependency is `bs_emit` -> `bs_check`; this cannot call the emitter's
%% equivalent walk.
wire_nodes(T) when is_tuple(T) ->
    Here = case T of
               {e_inst, _, 'ToJson', [_], _}   -> [T];
               {e_inst, _, 'FromJson', [_], _} -> [T];
               _                               -> []
           end,
    Here ++ wire_nodes(tuple_to_list(T));
wire_nodes(L) when is_list(L) -> lists:append([wire_nodes(E) || E <- L]);
wire_nodes(_)                 -> [].

%% `type_of/3` diagnoses type variables; `resolve/2` diagnoses resolution
%% failures. Catch all resolution errors here to avoid duplicate reports.
wire_site(Name, L, Fn, TE, Vars, Env) ->
    Resolved = case vars_in(TE, Vars) of
                   [] -> try {ok, resolve(TE, Env)} catch error:_ -> skip end;
                   _  -> skip
               end,
    case {Resolved, Name} of
        {{ok, Ty}, 'ToJson'} ->
            case unencodable(Ty) of
                none ->
                    ok;
                {Segs, Member, Kind} ->
                    erlang:error({unencodable_member, L, Fn, Ty, Segs, Member, Kind})
            end;
        %% F69: what no JSON text decodes to. The member is named here, since
        %% a record's name is the checker's to know.
        {{ok, Ty}, 'FromJson'} ->
            case unencodable(decode, Ty, [], []) of
                none ->
                    ok;
                {Segs, Member, record} ->
                    erlang:error({undecodable_member, L, Fn, Ty, Segs,
                                  atom_to_list(record_name(Member)), record});
                {Segs, Member, Kind} ->
                    erlang:error({undecodable_member, L, Fn, Ty, Segs,
                                  bs_types:to_string(Member), Kind})
            end;
        {skip, _} ->
            ok
    end.

%% Return `{Segments, Member, Kind}` or `none`. Segments use `.Field`, `[_]`
%% for elements/values and `[key]` for keys. Member is the failing constituent,
%% not the whole union.
%% F69: `decode` asks what `FromJson<T>` asks. An open member reads what an
%% exact one does, so it stands; a record is refused, its inverse being
%% deferred by ticket 78 Q4.
unencodable(Ty) -> unencodable(encode, Ty, [], []).

unencodable(Dir, #{mu := N} = T, Segs, Seen) ->
    case lists:member(N, Seen) of
        true  -> none;
        false -> unencodable(Dir, bs_types:unfold(T), Segs, [N | Seen])
    end;
unencodable(_Dir, #{recvar := _}, _Segs, _Seen) ->
    none;
unencodable(Dir, T, Segs, Seen) ->
    #{tuples := Ts, funs := Fs, bins := Bs, maps := Ms, opaques := Os} = T,
    At = lists:reverse(Segs),
    %% F59: an open member would publish keys no type declares.
    Open = Dir =:= encode andalso is_list(Ms)
           andalso lists:any(fun({open, _}) -> true; (_) -> false end, Ms),
    Records = [C || Dir =:= decode, C <- bs_types:constituents(T),
                    record_name(C) =/= unknown],
    case bs_types:is_subtype(bs_types:term(), T) orelse Ms =:= top of
        true -> {At, T, term};
        false when Ts =/= [] -> {At, holding(tuples, T), tuple};
        false when Fs =/= [] -> {At, holding(funs, T), arrow};
        false when Open      -> {At, open_member(T), open_map};
        %% F60: a process, reference or port has no value outside this VM.
        false when Os =/= [] -> {At, holding(opaques, T), opaque};
        false when Records =/= [] -> {At, hd(Records), record};
        false ->
            case lists:member(other, Bs) of
                true  -> {At, holding(bins, T), binary};
                false -> first_unencodable(Dir, inner_positions(T), Segs, Seen)
            end
    end.

%% The caller found this part non-empty; its constituent exists, so `hd/1` is
%% total.
holding(Part, T) ->
    hd([C || C <- bs_types:constituents(T), maps:get(Part, C) =/= []]).

%% The open member itself, since an exact map beside it encodes.
open_member(T) ->
    hd([C || C = #{maps := Ms} <- bs_types:constituents(T), is_list(Ms),
             lists:any(fun({open, _}) -> true; (_) -> false end, Ms)]).

%% Visit list elements first; sort map fields and visit domain keys before
%% values. Unknown member kinds must fail rather than silently count as
%% encodable.
inner_positions(#{maps := Ms} = T) ->
    Elem = bs_types:list_elem(T),
    [{"[_]", Elem} || not bs_types:is_none(Elem)]
    ++ lists:append(
         [case M of
              {dom, K, V} -> [{"[key]", K}, {"[_]", V}];
              {_, Fields} -> [{field_path_seg(F), maps:get(F, Fields)}
                              || F <- lists:sort(maps:keys(Fields))]
          end || M <- Ms]).

%% F58: `.Name` for a name key, `["key"]` for a string key, as the validator spells it.
field_path_seg(F) when is_atom(F)   -> "." ++ atom_to_list(F);
field_path_seg(F) when is_binary(F) -> "[" ++ bs_types:key_str(F) ++ "]".

first_unencodable(_Dir, [], _Segs, _Seen) ->
    none;
first_unencodable(Dir, [{Seg, Ty} | Rest], Segs, Seen) ->
    case unencodable(Dir, Ty, [Seg | Segs], Seen) of
        none  -> first_unencodable(Dir, Rest, Segs, Seen);
        Found -> Found
    end.

type_of_all(Es, S, C) ->
    {Tys, Ds} = lists:unzip([type_of(E, S, C) || E <- Es]),
    {Tys, lists:append(Ds)}.

%% Construction requires exactly the declared fields and their declared types.
record_construction(L, Name, Fields, S, C) ->
    RecTy = maps:get(Name, C#ctx.types, undefined),
    %% Declared field types supply expectations for lambda values.
    {Tys, D} = record_field_types(Fields, RecTy, S, C),
    case RecTy of
        undefined ->
            {reported(), [{error, L, C#ctx.fname, {unknown_record, Name}} | D]};
        Ty ->
            case construct_members(Ty) of
                [_, _ | _] = Members ->
                    {reported(), [{error, L, C#ctx.fname,
                                   {construct_union, Name, Members}} | D]};
                _ ->
                    record_fields_checked(L, Name, Fields, Tys, Ty, D, C)
            end
    end.

%% A construction's fields against the one member its name stands for.
record_fields_checked(L, Name, Fields, Tys, Ty, D, C) ->
    case declared_fields(Ty) of
        unknown -> {Ty, D};
        Declared ->
            Keys = [K || {K, _} <- Fields],
            case field_delta(Keys, Declared) of
                %% Check names first: undeclared keys have no type
                %% against which to check their values.
                {[], []} ->
                    {Ty, field_value_diags(Keys, Tys, Ty, Name, L, C) ++ D};
                {Missing, Extra} ->
                    {Ty, [{error, L, C#ctx.fname,
                           {field_set_mismatch, Name, construction,
                            Missing, Extra}} | D]}
            end
    end.

%% The members a construction's name stands for, as `{record, Name}`,
%% `{shape, Text}` for a map member with no record name, or `{part, Text}` for
%% anything else, map members first. A map member is named as `with` names one
%% (ticket 109); two members that would print alike print in full instead.
construct_members(#{mu := _} = T) ->
    construct_members(bs_types:unfold(T));
construct_members(T) ->
    {Maps, Rest} = map_parts(T),
    Entries = [construct_member((bs_types:none())#{maps => [M]}, M) || M <- Maps]
              ++ [{part, P, none} || not bs_types:is_none(Rest),
                                     P <- bs_types:pattern_parts(Rest)],
    Texts = [Text || {_, Text, _} <- Entries],
    [case Kind =:= shape andalso length([X || X <- Texts, X =:= Text]) > 1 of
         true  -> {shape, bs_types:to_string(MTy)};
         false -> {Kind, Text}
     end || {Kind, Text, MTy} <- Entries].

construct_member(MTy, {dom, _, _}) ->
    {part, lists:flatten(bs_types:to_pattern(MTy)), MTy};
construct_member(MTy, _) ->
    case record_name(MTy) of
        unknown -> {shape, member_label(MTy), MTy};
        Name    -> {record, atom_to_list(Name), MTy}
    end.

%% Updates preserve the base type and check values against declared fields.
%% Every base member must carry each updated key; unions are checked per
%% member.
update(L, T, Fields, D1, S, C) ->
    {Tys, D2} = type_of_all([E || {_, E} <- Fields], S, C),
    Keys = [K || {K, _} <- Fields],
    {Ty, D3} =
        case {declared_fields(T), tag_of(T)} of
            {Declared, Tag} when Declared =/= unknown, Tag =/= unknown ->
                Name = member_label(T),
                case lists:sort(Keys -- Declared) of
                    [] ->
                        {T, field_value_diags(Keys, Tys, T, Name, L, C)};
                    Extra ->
                        {T, [{error, L, C#ctx.fname,
                              {field_set_mismatch, Name, update, [], Extra}}]}
                end;
            _ ->
                with_subject(T, Keys, Tys, L, C)
        end,
    {Ty, D1 ++ D2 ++ D3}.

%%% --- The expected type ---
%%%
%%% Lambdas need an expected arrow; bare names use its arity. Declared types
%%% flow through result positions and components, not arbitrary operands. Keep
%%% the expectation outside `#ctx`, which every operand inherits.
%%% Rationale: compiler/features/F46-function-as-a-value.md.

expected(E = {e_lambda, _, _, _}, Ty, S, C) ->
    lambda_against(E, Ty, S, C);
expected({e_fname, L, Name, unknown}, Ty, S, C) ->
    Arities = case bs_types:arrows(Ty) of
                  top -> [];
                  Fs  -> lists:usort([length(Ds) || {Ds, _} <- Fs])
              end,
    case Arities of
        [N] -> fname_type(L, Name, N, S, C);
        _   -> type_of({e_fname, L, Name, unknown}, S, C)
    end;
expected({e_switch, L, Subject, Arms}, Ty, S, C) ->
    {SubjTy, D0} = type_of(Subject, S, C),
    {T, D1} = switch_over(L, SubjTy, Arms, S, C, authored, Ty),
    {T, D0 ++ D1};
expected({e_block, _, Binds, Final}, Ty, S, C) ->
    {S1, D1} = lists:foldl(fun(B, Acc) -> bind_step(B, Acc, C) end, {S, []}, Binds),
    {T, D2} = expected(Final, Ty, S1, C),
    {T, D1 ++ D2};
%% A brace's values take the field types the site expects, so a lambda there
%% has its arrow, as record construction's values have theirs.
expected({e_map, L, Fields}, Ty, S, C) ->
    brace(L, Fields,
          fun(Es) ->
              expected_all(Es, [brace_field(Ty, K) || {K, _} <- Fields], S, C)
          end, C);
expected({e_tuple, _, Es}, Ty, S, C) ->
    N = length(Es),
    {Tys, D} = expected_all(Es, [bs_types:tuple_comp(Ty, N, I) || I <- lists:seq(1, N)],
                            S, C),
    {bs_types:tuple(Tys), D};
expected({e_list, _, Items, Rest}, Ty, S, C) ->
    Elem = elem_expected(Ty),
    {Tys, D1} = expected_all(Items, [Elem || _ <- Items], S, C),
    {RestElem, D2} =
        case Rest of
            nil -> {bs_types:none(), []};
            R   -> {RT, RD} = expected(R, Ty, S, C), {elem_of(RT), RD}
        end,
    {bs_types:cons(union_of(Tys ++ [RestElem])), D1 ++ D2};
expected(E, _Ty, S, C) ->
    type_of(E, S, C).

expected_all(Es, Tys, S, C) ->
    {Out, Ds} = lists:unzip([expected(E, T, S, C) || {E, T} <- lists:zip(Es, Tys)]),
    {Out, lists:append(Ds)}.

%% Unfold recursive lists; a bare back-reference imposes no expectation.
elem_expected(Ty) ->
    case bs_types:unfold(Ty) of
        #{lists := _} = T -> bs_types:list_elem(T);
        _                 -> bs_types:term()
    end.

%% A bare back-reference imposes no expectation, as in `elem_expected/1`.
brace_field(#{recvar := _}, _K) -> bs_types:term();
brace_field(Ty, K)              -> field_type(Ty, K).

brace(L, Fields, TypeValues, C) ->
    Keys = [K || {K, _} <- Fields],
    case Keys -- lists:usort(Keys) of
        [Dup | _] ->
            {reported(), [{error, L, C#ctx.fname, {duplicate_field, Dup}}]};
        [] ->
            {Tys, D} = TypeValues([E || {_, E} <- Fields]),
            {bs_types:map_closed(maps:from_list(lists:zip(Keys, Tys))), D}
    end.

%% Unknown records and fields use synthesis; the field-set check diagnoses them
%% separately.
record_field_types(Fields, RecTy, S, C) when is_map(RecTy) ->
    case declared_fields(RecTy) of
        unknown  -> type_of_all([E || {_, E} <- Fields], S, C);
        Declared ->
            expected_all([E || {_, E} <- Fields],
                         [case lists:member(K, Declared) of
                              true  -> field_type(RecTy, K);
                              false -> bs_types:term()
                          end || {K, _} <- Fields], S, C)
    end;
record_field_types(Fields, _RecTy, S, C) ->
    type_of_all([E || {_, E} <- Fields], S, C).

%% Parameters must be irrefutable over the domain. Type the body against the
%% codomain, but retain its actual type for the site's containment check. Take
%% the first arrow of matching arity; declared functions have only one.
lambda_against({e_lambda, L, Params, Body}, Ty, S, C) ->
    N = length(Params),
    Candidates = case bs_types:arrows(Ty) of
                     top -> [];
                     Fs  -> [F || {Ds, _} = F <- Fs, length(Ds) =:= N]
                 end,
    case Candidates of
        [] ->
            {reported(), [{error, L, C#ctx.fname, lambda_without_expectation}]};
        [{Ds, Cod} | _] ->
            {Bound, D1} = lambda_params(Params, Ds, 1, L, C),
            {BodyTy, D2} = expected(Body, Cod, maps:merge(S, Bound), C),
            {bs_types:fun_ty(Ds, BodyTy), D1 ++ D2}
    end.

lambda_params([], [], _I, _L, _C) ->
    {#{}, []};
lambda_params([P | Ps], [D | Ds], I, L, C) ->
    {PTy, PBinds, Exact} = pattern_type(P, [], C#ctx.types),
    Residual = bs_types:subtract(D, PTy),
    Diag = case {Exact, bs_types:is_none(Residual)} of
               {true, true}  -> [];
               {_, false}    -> [{error, L, C#ctx.fname,
                                  {lambda_param_refuted, I, Residual}}];
               %% Inexact patterns understate the residual; use the whole
               %% domain.
               {false, true} -> [{error, L, C#ctx.fname,
                                  {lambda_param_refuted, I, D}}]
           end,
    %% A refuted parameter's names are `term`, as an unbound name's are: read
    %% off a domain the pattern does not cover, `(:ok, n)` over a `result`
    %% bound `n` to the error's `string`, and F67 refused `acc + n` for it.
    Bound = maps:from_list([{V, case Diag of
                                    [] -> at_path(D, Path);
                                    _  -> bs_types:term()
                                end} || {V, Path} <- maps:to_list(PBinds)]),
    {Rest, Diags} = lambda_params(Ps, Ds, I + 1, L, C),
    {maps:merge(Bound, Rest), Diag ++ Diags}.

%% Resolve local names before imports. Pass the resolved key as a diagnostic
%% note so the emitter can emit the function reference without resolving again.
fname_type(L, Name, Arity, _S, C) ->
    Key = unqualified_key(Name, Arity, L, C),
    case maps:get(Key, C#ctx.callees, undefined) of
        undefined ->
            case private_callee(Key, Arity, C) of
                {yes, M} ->
                    {reported(),
                     [{error, L, C#ctx.fname, {private_function, M, Name, Arity}}]};
                no ->
                    unresolved(L, Key, Name, lists:seq(1, Arity), [], C)
            end;
        {Ps, Ret} ->
            {bs_types:fun_ty(Ps, Ret), [{fname, L, Key}]}
    end.

declared_arities(Name, C) ->
    Local = [A || {N, A} <- maps:keys(C#ctx.callees), N =:= Name],
    Imported = [A || {N, A} <- maps:keys(maps:get(funs, C#ctx.imports, #{})),
                     N =:= Name],
    lists:usort(Local ++ Imported).

codomain(Ty, N) ->
    case bs_types:arrows(Ty) of
        top -> bs_types:term();
        Fs  -> bs_types:union([Cod || {Ds, Cod} <- Fs, length(Ds) =:= N])
    end.

%% Polymorphic calls type expressions needing expectations after other
%% arguments, using their partial solution.
hungry({e_lambda, _, _, _})        -> true;
hungry({e_fname, _, _, unknown})   -> true;
hungry({e_switch, _, _, _})        -> true;
hungry({e_block, _, _, _})         -> true;
hungry({e_tuple, _, Es})           -> lists:any(fun hungry/1, Es);
hungry({e_list, _, Items, Rest})   ->
    lists:any(fun hungry/1, Items) orelse (Rest =/= nil andalso hungry(Rest));
hungry(_)                          -> false.

%% Validators accept `term` without checking its top fun part. Explicit arrows
%% require a function type that cannot be recovered at run time.
has_arrow(Ty) -> has_arrow(Ty, []).

has_arrow(#{mu := N} = T, Seen) ->
    not lists:member(N, Seen) andalso has_arrow(bs_types:unfold(T), [N | Seen]);
has_arrow(#{recvar := _}, _Seen) ->
    false;
has_arrow(T, Seen) ->
    case bs_types:arrows(T) of
        top -> false;
        []  -> lists:any(fun(Comp) -> has_arrow(Comp, Seen) end, bs_types:components(T));
        _   -> true
    end.

%% The valve must inspect the subject type before deciding to walk the arms.
switch_over(L, SubjTy, Arms, S, C, Origin) ->
    switch_over(L, SubjTy, Arms, S, C, Origin, none).

%% Pass the site's expectation to arm bodies so nested lambdas can be typed.
switch_over(L, SubjTy, Arms, S, C, Origin, Expect) ->
    %% Keep the declared subject alongside the shrinking residual so
    %% `redundancy/4` can distinguish vacuous patterns from shadowed arms.
    {Tys, Residual, D1} = arms(Arms, SubjTy, SubjTy, S, C, 1, [], [], Origin, Expect),
    D2 = case bs_types:is_none(Residual) of
             true  -> [];
             %% Render missing arms through the head channel with record names,
             %% so records use source patterns rather than erased map shapes.
             false -> [{error, L, C#ctx.fname,
                        {switch_inexhaustive, Residual,
                         record_names(C#ctx.types)}}]
         end,
    {union_of(Tys), D1 ++ D2}.

%% Check redundancy against the running residual. Pattern advice applies only
%% to authored arms; body, guard and exhaustiveness checks apply to both.
arms([], Residual, _Declared, _S, _C, _N, Tys, Diags, _Origin, _Expect) ->
    {Tys, Residual, Diags};
arms([{arm, AL, P, Guard, Body} | Rest], Residual, Declared, S, C, N, Tys, Diags, Origin,
     Expect) ->
    {PTy, Binds, Exact} = pattern_type(P, [], C#ctx.types),
    {Certain0, Possible} = apply_guard(PTy, Binds, Guard),
    %% Inexact patterns may bound Possible but cannot establish Certain.
    Certain = case Exact of true -> Certain0; false -> bs_types:none() end,
    D1 = case Origin of
             generated -> [];
             authored ->
                 %% Preserve the pre-guard pattern type to distinguish
                 %% shadowing, a vacuous pattern and an unsatisfiable guard.
                 case map_arm_deferred(P, Declared) of
                     %% Reject unsupported map patterns before redundancy: a
                     %% warning would allow a dead arm to compile.
                     true ->
                         [{error, AL, C#ctx.fname,
                           {map_pattern_deferred, arm, Declared}}];
                     false ->
                 case redundancy(PTy, Possible, Residual, Declared) of
                     vacuous    -> [{warning, AL, C#ctx.fname,
                                     {vacuous_arm, N, Declared}}];
                     dead_guard -> [{warning, AL, C#ctx.fname,
                                     {unsatisfiable_arm_guard, N}}];
                     shadowed   -> [{warning, AL, C#ctx.fname,
                                     {unreachable_arm, N}}];
                     live       -> []
                 end
                 end
                 %% Arms obey the same catch-all restrictions as clause heads.
                 ++ catch_all_diags({clause, AL, C#ctx.fname, [P], Guard, ignored},
                                    Residual, AL, C#ctx.fname,
                                    record_names(C#ctx.types))
                 %% A head's size rule, with the names bound before the switch.
                 ++ scoped_segment_diags(P, S, C#ctx.fname)
         end,
    %% Type bodies against Possible: Certain is empty for untranslatable guards
    %% and would make every containment check pass.
    Domain = bs_types:intersect(Residual, Possible),
    %% Paths start at `[]`: a switch has one subject, not a parameter product.
    Scope = maps:merge(S, maps:from_list(
                            [{V, at_path(Domain, Path)}
                             || {V, Path} <- maps:to_list(Binds)])),
    %% Check guards before narrowing can erase mixed numeric operands. Suppress
    %% the contradictory dead-guard warning beside a mixed-pair error.
    GuardDomain = bs_types:intersect(Residual, PTy),
    GuardScope = maps:merge(S, maps:from_list(
                                 [{V, at_path(GuardDomain, Path)}
                                  || {V, Path} <- maps:to_list(Binds)])),
    D1g = mixed_guard_diags(Guard, GuardScope, C),
    D1b = case lists:any(fun mixed_pair/1, D1g) of
              true  -> [D || D <- D1,
                             D =/= {warning, AL, C#ctx.fname, {unsatisfiable_arm_guard, N}}];
              false -> D1
          end,
    {BodyTy, D2} = case Expect of
                       none -> type_of(Body, Scope, C);
                       _    -> expected(Body, Expect, Scope, C)
                   end,
    %% Unreachable generated arms contribute no type; otherwise stop arms widen
    %% the valve with impossible values. Authored arms retain their type. Check
    %% every body regardless of whether its type contributes.
    Tys1 = case Origin =:= generated andalso bs_types:is_none(Domain) of
               true  -> Tys;
               false -> Tys ++ [BodyTy]
           end,
    arms(Rest, bs_types:subtract(Residual, Certain), Declared, S, C, N + 1,
         Tys1, Diags ++ D1b ++ D1g ++ guard_diags(Guard, C) ++ D2, Origin, Expect).

%%% --- A comprehension's qualifiers ---
%%%
%%% A generator is an arm whose leftover elements are skipped. Its pattern is
%%% typed at the top, as a switch subject's is, so the part prefix is legal
%%% there; it narrows the list's element type and is reported only when no
%%% element can match it. A guard keeps guard rules, and the guard-level
%%% operator refusals reach it as they reach an arm's.
%%%
%%% A guard narrows the generator before it, as an arm's guard narrows its
%%% pattern: the generator is the pattern, its `when`s joined by `and` are the
%%% guard, and what follows them is the body. So its `when`s are checked in the
%%% scope the generator bound, as `arms/10` checks a guard against its
%%% pattern's domain, `when a when b` narrows exactly as `when (a) and (b)`, and the
%%% head and every later generator see that narrowing.
%%% Rationale: compiler/features/F65-comprehensions.md.

comp_quals([], S, _C, _Gen, Diags) ->
    {S, Diags};
comp_quals([{gen, L, P, Src} | Rest], S, C, _Gen, Diags) ->
    {SrcTy, D0} = type_of(Src, S, C),
    {PTy, Binds, _Exact} = pattern_type(P, [], C#ctx.types),
    %% `list_elem/1` answers `none` for `int` and `term` for `term`, so a
    %% source that is no list is refused before its element type is read.
    {Elem, D1} =
        case bs_types:is_subtype(SrcTy, bs_types:list(bs_types:term())) of
            true  -> {bs_types:list_elem(SrcTy), []};
            false -> {reported(), [{error, L, C#ctx.fname, {generator_not_list, SrcTy}}]}
        end,
    Domain = bs_types:intersect(Elem, PTy),
    D2 = case map_arm_deferred(P, Elem) of
             true ->
                 [{error, L, C#ctx.fname, {map_pattern_deferred, generator, Elem}}];
             %% `redundancy/4`'s membership test, with no guard and nothing
             %% subtracted: a generator skips, so only `vacuous` can apply. An
             %% empty source has no element to match, so nothing is vacuous.
             false ->
                 case bs_types:is_none(Elem) orelse redundancy(PTy, PTy, Elem, Elem) of
                     vacuous -> [{warning, L, C#ctx.fname, {vacuous_generator, Elem}}];
                     _       -> []
                 end
         end,
    %% As an arm's: a size reads the names bound before the generator, an
    %% earlier generator's included, and never a sibling position.
    D3 = scoped_segment_diags(P, S, C#ctx.fname),
    Scope = bind_at(S, Domain, Binds),
    comp_quals(Rest, Scope, C,
               #comp_gen{pty = PTy, binds = Binds, domain = Domain, guard_scope = Scope},
               Diags ++ D0 ++ D1 ++ D2 ++ D3);
%% Each `when` joins the generator's guard with `and`, and the binders are
%% narrowed afresh from the domain the generator bound. A guard reading a name
%% the generator did not bind gets its pattern back from `apply_guard/3`, which
%% narrows nothing. A guard that admits nothing narrows nothing either, so what
%% follows it keeps its diagnostics; an arm's narrows and warns, which a
%% generator's awaits (ENG-575).
comp_quals([{filter, L, G} | Rest], S, C,
           Gen = #comp_gen{pty = PTy, binds = Binds, domain = Domain,
                           guard_scope = GuardScope, guard = Prior}, Diags) ->
    D = guard_diags({guard, G}, C) ++ mixed_guard_diags({guard, G}, GuardScope, C),
    Guard = case Prior of
                none -> G;
                _    -> {e_op, L, 'and', Prior, G}
            end,
    {_Certain, Possible} = apply_guard(PTy, Binds, {guard, Guard}),
    Admitted = bs_types:intersect(Domain, Possible),
    Narrowed = case bs_types:is_none(Admitted) of
                   true  -> Domain;
                   false -> Admitted
               end,
    comp_quals(Rest, bind_at(S, Narrowed, Binds), C, Gen#comp_gen{guard = Guard}, Diags ++ D).

%% Bind each of a pattern's names to its path's part of `Domain`, over `S`.
bind_at(S, Domain, Binds) ->
    maps:merge(S, maps:from_list([{V, at_path(Domain, Path)}
                                  || {V, Path} <- maps:to_list(Binds)])).

%%% --- Pruning the valve's dead stop arms ---

%% Key dead stop arms by the error binder, which `bs_lower` makes unique per
%% stage within one file; `check_dir1` adds the file. Line numbers collide for
%% nested valves on one line.
%% Rationale: compiler/features/F30-valve-short-circuit-set.md.
prune_note(Arms = [ErrArm | _], SubjTy, C) ->
    Stop = lists:droplast(Arms),
    Dead = [I || {I, {arm, _, P, _, _}} <- lists:enumerate(Stop),
                 bs_types:is_none(
                   bs_types:intersect(
                     element(1, pattern_type(P, [], C#ctx.types)), SubjTy))],
    case {Dead, binder(ErrArm)} of
        {[], _}          -> [];
        {_, undefined}   -> [];
        {_, B}           -> [{prune, B, Dead}]
    end.

binder({arm, _, {p_tuple, _, [{p_atom, _, error}, {p_var, _, V}]}, _, _}) -> V;
binder(_) -> undefined.

%% Valves can occur in any expression position. Prune the tree before `bs_emit`
%% consumes it; the emitter needs no type information.
prune_valves(T, _Path, Prunes) when map_size(Prunes) =:= 0 -> T;
prune_valves({e_valve, L, {e_switch, SL, Subj, Arms}}, Path, Prunes) ->
    Arms1 = case binder(hd(Arms)) of
                undefined -> Arms;
                B ->
                    Dead = maps:get({Path, B}, Prunes, []),
                    Stop = lists:droplast(Arms),
                    Val  = lists:last(Arms),
                    [A || {I, A} <- lists:enumerate(Stop),
                          not lists:member(I, Dead)] ++ [Val]
            end,
    {e_valve, L, {e_switch, SL, prune_valves(Subj, Path, Prunes),
                  prune_valves(Arms1, Path, Prunes)}};
prune_valves(T, Path, Prunes) when is_tuple(T) ->
    list_to_tuple(prune_valves(tuple_to_list(T), Path, Prunes));
prune_valves([H | T], Path, Prunes) ->
    [prune_valves(H, Path, Prunes) | prune_valves(T, Path, Prunes)];
prune_valves(X, _, _) -> X.

%% A hole prints one way per part, chosen here from its static type and handed
%% to the emitter as an `ihole` note keyed by the hole's `{`. Any other type is
%% refused, a union spanning two parts included: there is no one lowering for
%% it. An uninhabited hole never prints and was reported where it was made, so
%% it is emitted as a `string` and refused for nothing.
hole_diags(L, E, S, C) ->
    {Ty, D} = type_of(E, S, C),
    D ++ case hole_part(Ty) of
             refused -> [{error, L, C#ctx.fname, {interp_hole, Ty, hole_records(Ty)}}];
             Part    -> [{ihole, L, Part}]
         end.

%% A record fills a hole once its module implements `Formattable` (ticket 113,
%% ENG-565, not built), and a union when every member is such a record; the
%% refusal names them so it can say which wait on that and not claim a record
%% never prints. `none` for anything else.
hole_records(Ty) ->
    Names = [record_name(M) || M <- bs_types:constituents(Ty)],
    case Names =/= [] andalso not lists:member(unknown, Names) of
        true  -> Names;
        false -> none
    end.

hole_part(Ty) ->
    Parts = [{string, bs_types:string()}, {int, bs_types:int()},
             {float, bs_types:float_top()}, {atom, bs_types:atom_top()}],
    case bs_types:is_none(Ty) of
        true  -> string;
        false ->
            case [P || {P, Top} <- Parts, bs_types:is_subtype(Ty, Top)] of
                [P | _] -> P;
                []      -> refused
            end
    end.

%% The emitter has no types; the `fdiv` note selects BEAM float division.
%% Reject mixed numeric parts instead of BEAM's implicit promotion. Both
%% operands must be inhabited to avoid cascading errors from `none`.
op_result(Op, ATy, BTy, L, C) ->
    case {part_of(ATy), part_of(BTy)} of
        {float, float} when Op =:= '/' ->
            {bs_types:float_top(), [{fdiv, L, float}]};
        {float, float} when Op =:= '+'; Op =:= '-'; Op =:= '*' ->
            {bs_types:float_top(), []};
        %% BEAM `rem` requires integers; float remainder would crash.
        {float, float} when Op =:= '%' ->
            {reported(), [{error, L, C#ctx.fname, float_remainder}]};
        {int, float} when Op =/= 'and', Op =/= 'or' ->
            {reported(), [mixed(Op, int, float, ATy, L, C)]};
        {float, int} when Op =/= 'and', Op =/= 'or' ->
            {reported(), [mixed(Op, float, int, BTy, L, C)]};
        _ ->
            case non_numeric(Op, ATy, BTy, C) of
                none         -> union_result(Op, ATy, BTy, L, C);
                uninhabited  -> {reported(), []};
                {Side, OpTy} -> {reported(), [non_numeric_operand(Op, Side, OpTy, L, C)]}
            end
    end.

%% F67 (ticket 112 A4): an arithmetic operand that meets neither `int` nor
%% `float` is refused, where the BEAM would raise `badarith`. Meets, not is a
%% subtype of: `int | :none` and `term` have a numeric part and are ticket
%% 83's leave.
%%
%% Arithmetic over an uninhabited operand is uninhabited: the operand never
%% arrives, whether it raised or was refused below. It answered `int` before,
%% and then `a + "/" + b` refused its second `+` over the first one's `int`
%% and the return check refused the `int` the chain never made.
non_numeric(Op, ATy, BTy, C) when Op =:= '+'; Op =:= '-'; Op =:= '*'; Op =:= '/';
                                  Op =:= '%' ->
    case {operand_verdict(ATy, C), operand_verdict(BTy, C)} of
        {uninhabited, _} -> uninhabited;
        {_, uninhabited} -> uninhabited;
        {lacks, _}       -> {left, ATy};
        {_, lacks}       -> {right, BTy};
        _                -> none
    end;
non_numeric(_Op, _ATy, _BTy, _C) ->
    none.

%% One operand of an arithmetic operator, binary or unary: `uninhabited`,
%% `lacks` a numeric part, or `numeric` enough to pass.
%%
%% A type variable is not refused: `F<T>(T a) -> a + 1` compiled before F67,
%% and whether ticket 27's opacity refuses it is not decided (F67's Leaves).
%% The body sees a variable as a part of its own (`opaque_env/2`), so a type
%% holding one is the variable.
operand_verdict(Ty, C) ->
    Numeric = bs_types:union(bs_types:int(), bs_types:float_top()),
    Variable = fun() ->
                       lists:any(fun(V) -> bs_types:is_subtype(bs_types:tvar(V), Ty) end,
                                 C#ctx.tvars)
               end,
    case bs_types:is_none(Ty) of
        true -> uninhabited;
        false ->
            case bs_types:is_none(bs_types:intersect(Ty, Numeric)) andalso not Variable() of
                true  -> lacks;
                false -> numeric
            end
    end.

%% A `string` under `+` is a join, which a template spells; the chain's own
%% rendering replaces `unwritten` when there is one (`with_template/2`). Under
%% any other operator a string is no join, and nothing is offered. A record
%% is named as the author wrote it, as `interp_hole` names one.
non_numeric_operand(Op, Side, Ty, L, C) ->
    Template = case Op =:= '+' andalso bs_types:is_subtype(Ty, bs_types:string()) of
                 true  -> unwritten;
                 false -> none
             end,
    {error, L, C#ctx.fname,
     {non_numeric_operand, Op, Side, Ty, hole_records(Ty), Template}}.

with_template({error, L, Fn, {non_numeric_operand, Op, Side, Ty, Rs, unwritten}}, Text)
  when Text =/= none ->
    {error, L, Fn, {non_numeric_operand, Op, Side, Ty, Rs, Text}};
with_template(D, _Text) ->
    D.

%% The parser nests `+` to the left, so the chain is the left spine; a
%% parenthesised `+` on the right is one operand, typed as a chain of its own.
plus_chain({e_op, L, '+', A, B}) -> plus_chain(A) ++ [{L, B}];
plus_chain(E)                    -> [{none, E}].

%% The template a chain of `+` means, or `none`. It is printed only where it
%% builds the string C# would: every operand fills a hole (`hole_part/1`), and
%% one of the first two is a `string`, since C#'s `+` adds numbers until a
%% string joins them. The operands it copies are names, one-level projections
%% and plain literals, each printed as written; any other operand leaves the
%% advice naming the form without writing it.
chain_template(Chain, Tys) ->
    Parts = [case bs_types:is_none(T) of
                 true  -> refused;
                 false -> hole_part(T)
             end || T <- Tys],
    Pieces = [template_piece(X) || {_, X} <- Chain],
    case not lists:member(refused, Parts)
         andalso lists:member(string, lists:sublist(Parts, 2))
         andalso not lists:member(none, Pieces) of
        true  -> "$\"" ++ lists:append(Pieces) ++ "\"";
        false -> none
    end.

template_piece({e_var, _, V})         -> "{" ++ atom_to_list(V) ++ "}";
template_piece({e_proj, _, V, Field}) -> "{" ++ atom_to_list(V) ++ "." ++ atom_to_list(Field) ++ "}";
%% A literal is UTF-8 bytes (the lexer checked them), and the advice is text:
%% copied as bytes, `é` printed as `Ã©` and built a different string.
template_piece({e_str, _, Bytes}) ->
    case template_text(Bytes, []) of
        none -> none;
        Text -> unicode:characters_to_list(list_to_binary(Text))
    end;
template_piece(_) -> none.

%% A literal's bytes as template text: a brace doubles, as a template writes
%% one. A byte that needs an escape to be written is not re-escaped here.
template_text([], Acc)                  -> lists:reverse(Acc);
template_text([$\{ | T], Acc)           -> template_text(T, "{{" ++ Acc);
template_text([$\} | T], Acc)           -> template_text(T, "}}" ++ Acc);
template_text([B | _], _) when B =:= $"; B =:= $\\; B < 32 -> none;
template_text([B | T], Acc)             -> template_text(T, [B | Acc]).

%% Keep this operator set aligned with both mixed-part clauses above: every
%% operator except `and` and `or`. Both operands must be inhabited. Only wholly
%% numeric unions qualify; unions with other parts fall through.
%% Rationale: compiler/features/F53-numeric-union-dispatch.md.
union_result(Op, ATy, BTy, L, C) when Op =/= 'and', Op =/= 'or' ->
    Inhabited = fun(T) -> not bs_types:is_none(T) end,
    case {numeric_union(ATy) andalso Inhabited(BTy),
          numeric_union(BTy) andalso Inhabited(ATy)} of
        {true, _} -> {reported(), [union_operand(Op, left, ATy, L, C)]};
        {_, true} -> {reported(), [union_operand(Op, right, BTy, L, C)]};
        _         -> {op_type(Op), []}
    end;
union_result(Op, _ATy, _BTy, _L, _C) ->
    {op_type(Op), []}.

%% Inspect resolved types so aliases and refinements receive the same check.
numeric_union(Ty) ->
    Numeric = bs_types:union(bs_types:int(), bs_types:float_top()),
    not bs_types:is_none(Ty)
        andalso bs_types:is_subtype(Ty, Numeric)
        andalso not bs_types:is_subtype(Ty, bs_types:int())
        andalso not bs_types:is_subtype(Ty, bs_types:float_top()).

%% Dispatch advice must preserve the function's full parameter list and names.
%% Use the first numeric-union parameter, or `none` if none exists. A literal
%% conversion hint cannot separate a union's numeric parts.
union_operand(Op, Side, Ty, L, C) ->
    {error, L, C#ctx.fname, {numeric_union_operand, Op, Side, Ty,
                             advised_heads(C#ctx.params)}}.

%% `bs_diag` renders `{Before, Name, After}` as a typed parameter amid the
%% remaining names; `none` means no parameter can supply a head hint.
advised_heads(Params) ->
    Names = [N || {N, _} <- Params],
    case [I || {I, {_, T}} <- lists:enumerate(Params), numeric_union(T)] of
        [I | _] ->
            {lists:sublist(Names, I - 1), lists:nth(I, Names),
             lists:nthtail(I, Names)};
        [] ->
            none
    end.

%% The checker chooses the numeric parts and any literal conversion; `bs_diag`
%% only renders them.
mixed(Op, Left, Right, IntTy, L, C) ->
    Literal = case IntTy of
                  #{ints := [{N, N}]} when is_integer(N) -> integer_to_list(N) ++ ".0";
                  _                                       -> none
              end,
    {error, L, C#ctx.fname, {mixed_operands, Op, Left, Right, Literal}}.

part_of(Ty) ->
    case bs_types:is_none(Ty) of
        true  -> neither;
        false ->
            case {in_part(Ty, int), in_part(Ty, float)} of
                {true, _} -> int;
                {_, true} -> float;
                _         -> neither
            end
    end.

in_part(Ty, int)   -> bs_types:is_subtype(Ty, bs_types:int());
in_part(Ty, float) -> bs_types:is_subtype(Ty, bs_types:float_top()).

op_type('+') -> bs_types:int();
op_type('-') -> bs_types:int();
op_type('*') -> bs_types:int();
%% Arithmetic returns `int`, not an exact interval.
op_type('/') -> bs_types:int();
op_type('%') -> bs_types:int();
op_type(_)   -> bs_types:union(bs_types:atom_lit(true), bs_types:atom_lit(false)).

%% Reject provably zero divisors, including refinements and signed float zero.
%% Unknown divisors remain legal and may crash at run time. `erlc` folds only
%% literal pairs, so it does not diagnose `X div 0`.
divisor_diags(Op, BTy, L, C) when Op =:= '/'; Op =:= '%' ->
    Zero = bs_types:union([bs_types:range(0, 0),
                           bs_types:float_lit(0.0), bs_types:float_lit(-0.0)]),
    case not bs_types:is_none(BTy) andalso bs_types:is_subtype(BTy, Zero) of
        true  -> [{error, L, C#ctx.fname, {divide_by_zero, Op}}];
        false -> []
    end;
divisor_diags(_, _, _, _) -> [].

%% Bindings declare no expected type; their values require synthesis.
bind_step({bind, _, V, E}, {S, D}, C) ->
    {T, D1} = type_of(E, S, C),
    {S#{V => T}, D ++ D1};
%% Destructuring binds must be provably irrefutable.
bind_step({dbind, L, P, E}, {S, D}, C) ->
    %% Reject relational binds even when irrefutable: the emitter has no guard
    %% position for their test.
    RelDiags = case has_rel(P) of
                   true  -> [{error, L, C#ctx.fname, relational_in_bind}];
                   false -> []
               end,
    {T, D1} = type_of(E, S, C),
    {PTy, PBinds, Exact} = pattern_type(P, [], C#ctx.types),
    Residual = bs_types:subtract(T, PTy),
    D2 = case {Exact, bs_types:is_none(Residual)} of
             {true, true}  -> [];
             {_, false}    -> [{error, L, C#ctx.fname, {bind_may_fail, Residual}}];
             %% Inexact patterns understate the residual; use the whole RHS.
             {false, true} -> [{error, L, C#ctx.fname, {bind_may_fail, T}}]
         end,
    Bound = maps:from_list([{V, at_path(T, Path)} || {V, Path} <- maps:to_list(PBinds)]),
    {maps:merge(S, Bound), D ++ D1 ++ D2 ++ RelDiags}.

%% Relational patterns can be nested in combinators and structural patterns.
has_rel({p_rel, _, _, _})        -> true;
has_rel({p_and, _, A, B})        -> has_rel(A) orelse has_rel(B);
has_rel({p_or,  _, A, B})        -> has_rel(A) orelse has_rel(B);
has_rel({p_tuple, _, Ps})        -> lists:any(fun has_rel/1, Ps);
has_rel({p_map, _, Fs})          -> lists:any(fun({_, P}) -> has_rel(P) end, Fs);
has_rel({p_rec, _, _, Fs})       -> lists:any(fun({_, P}) -> has_rel(P) end, Fs);
has_rel({p_bind, _, _, P})       -> has_rel(P);
has_rel({p_list, _, Items, Rest}) ->
    lists:any(fun has_rel/1, Items)
        orelse (Rest =/= nil andalso has_rel(Rest));
has_rel(_)                       -> false.

call(L, Key, Shown, Args, S, C) ->
    case maps:get(Key, C#ctx.callees, undefined) of
        undefined ->
            {_ATys, D} = type_of_all(Args, S, C),
            case private_callee(Key, length(Args), C) of
                {yes, M} ->
                    {reported(),
                     [{error, L, C#ctx.fname,
                       {private_function, M, Shown, length(Args)}} | D]};
                no -> unresolved(L, Key, Shown, Args, D, C)
            end;
        {Ps, Ret} when length(Ps) =/= length(Args) ->
            {_ATys, D} = type_of_all(Args, S, C),
            {Ret, [{error, L, C#ctx.fname,
                    {arity_mismatch, Shown, length(Args), length(Ps)}} | D]};
        Sig ->
            checked_call(L, Shown, Args, Sig, maps:get(Key, C#ctx.polys, undefined), S, C)
    end.

%% A resolved callee's arguments against its signature, solving its template
%% first when it has one.
checked_call(L, Shown, Args, Sig, Template, S, C) ->
    {Ret, Own, ArgD, _ATys} = checked_call_parts(L, Shown, Args, Sig, Template, S, C),
    {Ret, Own ++ ArgD}.

%% A declared standard row arrives here too. It keeps the argument types for
%% its own checks, and the call's diagnostics apart from the ones typing the
%% arguments raised, since a row may replace the first and must keep the second.
checked_call_parts(L, Shown, Args, {Ps, Ret}, undefined, S, C) ->
    {ATys, D} = expected_all(Args, Ps, S, C),
    {Ret, arg_diags(L, Shown, Args, ATys, Ps, 1, C), D, ATys};
checked_call_parts(L, Shown, Args, {Ps, _Ret}, Template = {poly, _, PsT, RetT, _}, S, C) ->
    {ATys, D} = poly_args(Template, Args, S, C),
    {Sub, Conflicts} = solution(Template, ATys),
    case Conflicts of
        [] ->
            Inst = [subst_tpl(PT, Sub) || PT <- PsT],
            {subst_tpl(RetT, Sub),
             poly_arg_diags(L, Shown, Args, ATys, Ps, Inst, C), D, ATys};
        _ ->
            {reported(),
             arg_diags(L, Shown, Args, ATys, Ps, 1, C) ++
             [{error, L, C#ctx.fname,
               {instantiation_conflict, Shown, V, LI, Lo, UI, Up}}
              || {V, {LI, Lo, UI, Up}} <- Conflicts], D, ATys}
    end.

%% Type arguments needing no expectation first, at the template's extent. Use
%% their partial solution for lambdas, bare names and containing forms.
poly_args({poly, Vars, PsT, _RetT, Erased}, Args, S, C) ->
    Indexed = lists:zip(lists:seq(1, length(Args)), lists:zip(Args, PsT)),
    Extent = maps:from_list([{V, bs_types:term()} || V <- Vars]),
    Fixed = maps:from_list([{I, expected(A, subst_tpl(PT, Extent), S, C)}
                            || {I, {A, PT}} <- Indexed, not hungry(A)]),
    Hungry = [{I, A, PT} || {I, {A, PT}} <- Indexed, hungry(A)],
    Typed = retype(Hungry, Fixed, #{}, none, {Vars, PsT, Erased}, S, C, 1),
    {Tys, Ds} = lists:unzip([maps:get(I, Typed) || I <- lists:seq(1, length(Args))]),
    {Tys, lists:append(Ds)}.

%% Partial solutions prefer lower bounds regardless of variance; unbounded
%% variables use `term`. Retype dependent arguments as expectations widen.
%% After three changing rounds, use the extent. Keep only final diagnostics.
retype(Hungry, Fixed, Prev, LastExpect, T = {Vars, PsT, Erased}, S, C, Round) ->
    Typed = maps:merge(Fixed, Prev),
    Bounds = bounds(PsT, [{I, Ty} || {I, {Ty, _}} <- maps:to_list(Typed)]),
    Partial = maps:from_list([{V, case lists:member(V, Erased) of
                                      true  -> bs_types:term();
                                      false -> known(bounds_of(V, Bounds))
                                  end} || V <- Vars]),
    Expect = [{I, A, subst_tpl(PT, Partial)} || {I, A, PT} <- Hungry],
    if
        Expect =:= LastExpect ->
            Typed;
        Round > 3 ->
            Extent = maps:from_list([{V, bs_types:term()} || V <- Vars]),
            maps:merge(Fixed, maps:from_list([{I, expected(A, subst_tpl(PT, Extent), S, C)}
                                              || {I, A, PT} <- Hungry]));
        true ->
            Next = maps:from_list([{I, expected(A, Ty, S, C)} || {I, A, Ty} <- Expect]),
            retype(Hungry, Fixed, Next, Expect, T, S, C, Round + 1)
    end.

%% Check privacy before arity so a private F/2 beside a public F/1 is not
%% reported as an arity error. Private names cannot enter the import table;
%% search imported modules for unresolved unqualified calls.
private_callee({q, M, N, A}, _Arity, C) ->
    case maps:is_key({q, M, N, A}, maps:get(privates, C#ctx.imports, #{})) of
        true  -> {yes, M};
        false -> no
    end;
private_callee({N, A}, _Arity, C) ->
    Privates = maps:get(privates, C#ctx.imports, #{}),
    case [M || M <- maps:get(imported, C#ctx.imports, []),
               maps:is_key({q, M, N, A}, Privates)] of
        [M | _] -> {yes, M};
        []      -> no
    end;
private_callee(_Key, _Arity, _C) -> no.

%% Report available arities when the name exists at another arity.
unresolved(L, Key, Shown, Args, D, C) ->
    case other_arities(Key, C#ctx.callees) of
        []    -> {reported(),
                  [{error, L, C#ctx.fname,
                    {unknown_callee, Shown, length(Args)}} | D]};
        [One] -> {reported(),
                  [{error, L, C#ctx.fname,
                    {arity_mismatch, Shown, length(Args), One}} | D]};
        Many  -> {reported(),
                  [{error, L, C#ctx.fname,
                    {arity_not_declared, Shown, length(Args),
                     lists:sort(Many)}} | D]}
    end.

other_arities({N, _}, Callees) ->
    lists:sort([A || {Nm, A} <- maps:keys(Callees), Nm =:= N]);
other_arities({f, M, N, _}, Callees) ->
    lists:sort([A || {f, Mm, Nm, A} <- maps:keys(Callees), Mm =:= M, Nm =:= N]);
other_arities({q, M, N, _}, Callees) ->
    lists:sort([A || {q, Mm, Nm, A} <- maps:keys(Callees), Mm =:= M, Nm =:= N]).

arg_diags(_L, _Callee, [], [], [], _I, _C) -> [];
arg_diags(L, Callee, [A | As], [T | Ts], [P | Ps], I, C) ->
    arg_diag(L, Callee, A, T, P, I, C) ++ arg_diags(L, Callee, As, Ts, Ps, I + 1, C).

arg_diag(L, Callee, A, T, P, I, C) ->
    R = bs_types:subtract(T, P),
    case bs_types:is_none(R) of
        true  -> [];
        %% The residual proposes a clause in the caller, never the callee.
        false -> [{error, L, C#ctx.fname,
                   {arg_not_accepted, Callee, I, R, head_hint(A, C)}}]
    end.

%% Check the extent first, then the instantiated parameter: an arrow's extent
%% can be the top arrow and miss an instantiation mismatch. Report at most one
%% diagnostic per argument.
poly_arg_diags(L, Callee, Args, ATys, Ps, Inst, C) ->
    Rows = lists:zip3(lists:seq(1, length(Args)), Args, lists:zip3(ATys, Ps, Inst)),
    lists:append([case arg_diag(L, Callee, A, T, P, I, C) of
                      []   -> arg_diag(L, Callee, A, T, Q, I, C);
                      Diag -> Diag
                  end || {I, A, {T, P, Q}} <- Rows]).

%% Only whole-parameter arguments have a caller-head position to refine. Carry
%% record names in the hint so `caller_head` can render source patterns.
head_hint({e_var, _, V}, #ctx{binds = B, arity = N, types = Env}) ->
    case maps:get(V, B, undefined) of
        [I] when is_integer(I) -> {I, N, record_names(Env)};
        _                      -> none
    end;
head_hint({e_typed, E, _, _}, C) -> head_hint(E, C);
head_hint(_, _) -> none.

foreign_name(Mod, Fun) ->
    list_to_atom(":" ++ atom_to_list(Mod) ++ "." ++ atom_to_list(Fun)).

%% Locals take precedence over imports; only competing imports are ambiguous.
unqualified_key(Name, Arity, L, C) ->
    Key = {Name, Arity},
    case maps:is_key(Key, C#ctx.callees) of
        true  -> Key;
        false ->
            case maps:get(Key, maps:get(funs, C#ctx.imports, #{}), []) of
                []    -> Key;          %% unknown: `call/6` reports it
                [M]   -> {q, M, Name, Arity};
                %% Qualify ambiguous candidates so the diagnostic offers a fix.
                Many  -> erlang:error({ambiguous_call, Name, Arity,
                                       lists:sort(Many), L})
            end
    end.

%% Qualified calls still require a `using` entry: those entries declare the
%% file's dependencies.
qualified_module(Mod, L, C) ->
    Mods = maps:get(mods, C#ctx.imports, #{}),
    case maps:get(Mod, Mods, []) of
        [M]  -> M;
        []   -> require_imported(Mod, L, C);
        Many -> erlang:error({ambiguous_module, Mod, lists:sort(Many), L})
    end.

require_imported(Mod, L, C) ->
    case lists:member(Mod, maps:get(imported, C#ctx.imports, [])) of
        true  -> Mod;
        false -> erlang:error({module_not_imported, Mod, L})
    end.

qualified_name(Mod, Fun) ->
    list_to_atom(atom_to_list(Mod) ++ "." ++ atom_to_list(Fun)).

%% Field-set residuals use names; type subtraction only identifies the record.
field_delta(Supplied, Declared) ->
    {lists:sort(Declared -- Supplied), lists:sort(Supplied -- Declared)}.

%% Read resolved fields; the emitter's `record_fields/1` reads surface types.
%% `Kind` is generated, never assigned. Unfold recursive records before the
%% catch-all or their known fields become `unknown`. A `mu` body is a
%% partition, so unfolding terminates.
declared_fields(#{mu := _} = T) -> declared_fields(bs_types:unfold(T));
declared_fields(#{maps := [{closed, Fs}]}) -> maps:keys(Fs) -- ['Kind'];
declared_fields(_)                         -> unknown.

field_type(#{mu := _} = T, Field) -> field_type(bs_types:unfold(T), Field);
field_type(#{maps := top}, _Field) -> bs_types:term();
field_type(#{maps := Members}, Field) ->
    union_of([maps:get(Field, Fs) || {_, Fs} <- Members, maps:is_key(Field, Fs)]).

%% Construction and `with` check each value against its declared field type.
%% `reported()` is `none()`, so subtraction suppresses cascading errors.
%% Rationale: compiler/features/F21-field-value-obligations.md.
field_value_diags(Keys, Tys, RecTy, Name, L, C) ->
    [{error, L, C#ctx.fname, {field_value_not_accepted, Name, K, R}}
     || {K, VTy} <- lists:zip(Keys, Tys),
        R <- [bs_types:subtract(VTy, field_type(RecTy, K))],
        not bs_types:is_none(R)].

%% Every member of a `with` subject must carry every updated key. Check keys
%% separately so each residual identifies the members lacking that field. A key
%% absent from all named records is an undeclared-name error per member. Failed
%% synthesis skips value checks; a refused subject returns `reported()`.
with_subject(T, Keys, Tys, L, C) ->
    case bs_types:is_none(T) of
        true ->
            {T, []};
        false ->
            Verdicts = [{K, subject_verdict(T, K)} || K <- Keys],
            Absent   = [{K, Lacking} || {K, {absent, Lacking}} <- Verdicts],
            Invented = [K || {K, invented} <- Verdicts],
            case {Absent, Invented} of
                {[], []} ->
                    {T, member_value_diags(T, Keys, Tys, L, C)};
                _ ->
                    {reported(),
                     [{error, L, C#ctx.fname, {field_absent, update, K, Lacking}}
                      || {K, Lacking} <- Absent]
                     ++ invented_diags(T, Invented, L, C)}
            end
    end.

%% `invented` requires only named closed records, none carrying the key. Other
%% subjects lacking the key return the lacking residual as `absent`.
subject_verdict(T, K) ->
    Lacking = lacking(T, K),
    case bs_types:is_none(Lacking) of
        true ->
            carried;
        false ->
            case bs_types:is_none(bs_types:subtract(T, Lacking))
                 andalso all_named_records(T) of
                true  -> invented;
                false -> {absent, Lacking}
            end
    end.

%% Unrecognised shapes return false so missing keys are refused as `absent`.
all_named_records(#{mu := _} = T) ->
    all_named_records(bs_types:unfold(T));
all_named_records(#{maps := Members} = T) when is_list(Members), Members =/= [] ->
    bs_types:is_none(bs_types:subtract(T, bs_types:map_open(#{})))
        andalso lists:all(fun(M) -> tag_of(M) =/= unknown end,
                          member_types(Members));
all_named_records(_) ->
    false.

%% With no invented keys, do not read members: the subject may be `term` or
%% `int`, with no member list.
invented_diags(_T, [], _L, _C) ->
    [];
invented_diags(T, Ks, L, C) ->
    [{error, L, C#ctx.fname,
      {field_set_mismatch, member_label(M), update, [], lists:sort(Ks)}}
     || M <- member_types(members_of(T))].

%% Shared by projection and update: the residual may lack `Field`.
lacking(Ty, Field) ->
    bs_types:subtract(Ty, bs_types:map_open(#{Field => bs_types:term()})).

%% Check values against every member's declaration: the runtime subject may be
%% any member. Reached only when every member carries every updated key. Open
%% maps narrowed by record patterns also use this path.
member_value_diags(T, Keys, Tys, L, C) ->
    lists:append(
      [field_value_diags(Keys, Tys, MTy, member_label(MTy), L, C)
       || MTy <- member_types(members_of(T))]).

%% No catch-all: `maps := top` cannot pass the key-presence check. Other shapes
%% require an explicit contract with `bs_types`.
members_of(#{mu := _} = T)                          -> members_of(bs_types:unfold(T));
members_of(#{maps := Members}) when is_list(Members) -> Members.

%% `Openness` is `closed | open`; the minted `Kind` field lives inside `Fs`.
member_types(Members) ->
    [(bs_types:none())#{maps => [{Openness, Fs}]} || {Openness, Fs} <- Members].

%% Untagged members use their printed shape so value errors remain reportable,
%% and so does a member whose tag names no record, `{ Kind: :invoice }`.
member_label(MTy) ->
    case record_name(MTy) of
        unknown -> lists:flatten(bs_types:to_pattern(MTy));
        Name    -> Name
    end.

%% Head hints use only names resolvable in this environment, keyed by tag.
%% Deriving a name from a tag could suggest a type outside the file's scope.
%% Missing names retain the discriminator; multi-tag aliases are excluded.
record_names(Env) ->
    %% Bare and qualified imports share a tag. Prefer the shortest visible name.
    lists:foldl(
      fun({Tag, Name}, Acc) ->
              case maps:find(Tag, Acc) of
                  {ok, Held} when length(Held) =< length(Name) -> Acc;
                  _ -> Acc#{Tag => Name}
              end
      end, #{},
      [{Tag, atom_to_list(Name)}
       || Name <- maps:keys(Env),
          Tag <- [minted_tag(Name, Env)],
          Tag =/= undefined]).

%% Parametric, cyclic or unknown entries may raise during resolution.
%% Unresolvable names cannot be offered as heads.
minted_tag(Name, Env) ->
    try resolve({t_ref, Name}, Env) of
        Ty ->
            case field_type(Ty, 'Kind') of
                #{atoms := {finite, [Tag]}, ints := [], floats := {finite, []},
                  tuples := [], lists := [], maps := [], bins := [],
                  opaques := [], vars := [], funs := []} -> Tag;
                _ -> undefined
            end
    catch
        _:_ -> undefined
    end.

%% A member's single tag, or `unknown`. `with` classifies members by this;
%% `record_name/1` only decides what a diagnostic calls one.
tag_of(Ty) ->
    case field_type(Ty, 'Kind') of
        #{atoms := {finite, [Tag]}} -> Tag;
        _                           -> unknown
    end.

%% Minted tags end in the record's declared name after the last dot. `with`
%% needs this name for diagnostics because it has only the base type. Multiple
%% tags have no single record name. A bare tag names a record only when the
%% compiler declares it: a hand-written `:invoice` is a tag (ticket 109).
record_name(Ty) ->
    case tag_of(Ty) of
        unknown -> unknown;
        Tag ->
            case split_qualified(Tag) of
                {_Mod, Name} -> Name;
                bare ->
                    case lists:member(Tag, known_record_tags()) of
                        true  -> Tag;
                        false -> unknown
                    end
            end
    end.

known_record_tags() ->
    [Tag || {t_map, Fs} <- maps:values(stratum_two()),
            {field, 'Kind', {t_atom, Tag}} <- Fs].

%% Pair domain-map parameters with patterns by position: destructuring a record
%% in another position must not trigger this refusal.
%% Rationale: compiler/features/F33-map-type.md.
map_pattern_diags(Clauses, Params, Env, Name) ->
    Doms = [I || {I, {param, T, _}} <- lists:enumerate(Params),
                 bs_types:is_dom(resolve(T, Env))],
    [{error, CLine, Name, {map_pattern_deferred, head, resolve(ParamT, Env)}}
     || {clause, CLine, _, Patterns, _, _} <- Clauses,
        I <- Doms,
        length(Patterns) >= I,
        destructures_map(lists:nth(I, Patterns)),
        {param, ParamT, _} <- [lists:nth(I, Params)]].

%% Record patterns are deliberately excluded: their minted `Kind` makes
%% ordinary non-membership diagnostics valid against a domain map.
destructures_map({p_map, _, _})       -> true;
destructures_map({p_bind, _, _, Ptn}) -> destructures_map(Ptn);
destructures_map(_)                   -> false.

%% Switch arms need this refusal too; clause-head checks do not reach them, and
%% a vacuous-arm warning alone still permits compilation.
map_arm_deferred(P, Subject) ->
    bs_types:is_dom(Subject) andalso destructures_map(P).

walk([], Residual, _Declared, _Ctx, Diags, _N, _Earlier) ->
    {Residual, lists:reverse(Diags)};
walk([C = {clause, CLine, Name, _, _, _} | Rest], Residual, Declared, Ctx, Diags, N,
     Earlier) ->
    Env = Ctx#ctx.types,
    %% Only `Certain` may be subtracted for coverage. Redundancy uses
    %% `Possible`. An untranslatable guard separates these lower and upper
    %% bounds.
    {Certain0, Possible, Bindings, Base} = clause_type(C, Env),
    Certain = opposite_pair_credit(C, Certain0, Earlier, Declared, Env),
    %% Redundancy uses the running residual. Keep `Declared` separately to
    %% distinguish out-of-domain patterns from shadowing and impossible guards.
    Diags1 =
        case redundancy(Base, Possible, Residual, Declared) of
            vacuous    -> [{warning, CLine, Name, {vacuous_clause, N, Declared}} | Diags];
            dead_guard -> [{warning, CLine, Name, {unsatisfiable_guard, N}} | Diags];
            shadowed   -> [{warning, CLine, Name, {unreachable_clause, N}} | Diags];
            live       -> Diags
        end,
    Diags2 = catch_all_diags(C, Residual, CLine, Name, record_names(Env)) ++ Diags1,
    %% Body checks use `Possible`: an unread guard makes `Certain` empty, which
    %% would make every containment check pass.
    Domain = bs_types:intersect(Residual, Possible),
    %% Type the guard before narrowing, or an int comparison over a float could
    %% erase the mixed pair that needs a diagnostic.
    GuardDomain = bs_types:intersect(Residual, Base),
    ClauseDiags = clause_diags(C, Domain, GuardDomain, Bindings, Ctx),
    %% A mixed-pair error suppresses the dead-guard warning produced by integer
    %% narrowing: widening that guard is not the required correction.
    Diags2b = case lists:any(fun mixed_pair/1, ClauseDiags) of
                  true  -> [D || D <- Diags2,
                                 D =/= {warning, CLine, Name, {unsatisfiable_guard, N}}];
                  false -> Diags2
              end,
    Diags3 = ClauseDiags ++ Diags2b,
    walk(Rest, bs_types:subtract(Residual, Certain), Declared, Ctx, Diags3, N + 1,
         [C | Earlier]).

%% Ticket 137: a clause whose guard is the exact opposite of an earlier clause's,
%% over an identical head, is credited as if it had no guard. Every value the
%% head matches either passes the earlier guard, and was taken there, or fails
%% it and so passes this one. Credit lands on the LATER clause only, so a clause
%% between the two is still reached, and only `Certain` changes: redundancy, the
%% body's domain and the emitter read `Possible` as before.
%% Rationale: compiler/features/F92-an-opposite-guard-pair.md.
opposite_pair_credit({clause, L, Nm, Patterns, {guard, G}, B}, Certain, Earlier, Declared, Env) ->
    {Whole, _, Binds, Base} = clause_type({clause, L, Nm, Patterns, none, B}, Env),
    Domain = bs_types:intersect(Declared, Base),
    Head = unlined(Patterns),
    case [E || E = {clause, _, _, Ps, {guard, EG}, _} <- Earlier,
               unlined(Ps) =:= Head,
               opposite_guards(EG, G, Binds, Domain)] of
        [] -> Certain;
        _  -> bs_types:union([Certain, Whole])
    end;
opposite_pair_credit(_C, Certain, _Earlier, _Declared, _Env) ->
    Certain.

%% Two heads are the same when they are written the same, line numbers aside.
%% Comparing what they match is not enough: every element of a list pattern
%% shares one path, so `[x, y, ..r]` and `[y, x, ..r]` match the same values
%% and bind the same names to the same paths while `x` is a different element.
unlined(T) when is_tuple(T), tuple_size(T) >= 2, is_atom(element(1, T)) ->
    Tag = atom_to_list(element(1, T)),
    %% Only syntax nodes carry a line in element 2: `{width, 8}` must keep its 8.
    %% Binary segments (`seg_`) keep theirs, so two binary heads never pair; a
    %% binary head credits nothing even unguarded, so no pair is lost.
    T1 = case is_line(element(2, T)) andalso lists:member(lists:sublist(Tag, 2),
                                                          ["p_", "t_", "e_"]) of
             true  -> setelement(2, T, 0);
             false -> T
         end,
    list_to_tuple([unlined(X) || X <- tuple_to_list(T1)]);
unlined(T) when is_tuple(T) -> list_to_tuple([unlined(X) || X <- tuple_to_list(T)]);
unlined(L) when is_list(L)  -> [unlined(X) || X <- L];
unlined(X)                  -> X.

is_line(N) when is_integer(N)                     -> true;
is_line({A, B}) when is_integer(A), is_integer(B) -> true;
is_line(_)                                        -> false.

%% One comparison and its exact opposite, operands in the same order. Each
%% operand is a name the head binds or a literal: neither can fail, so the two
%% guards cannot both fail. `a % b == 0` fails both when `b` is zero.
%% An ordering against an int literal is read only where the name is an int:
%% the emitter puts an `is_integer/1` test on it (`bs_emit:kind_tested/2`), so
%% over `int | :none` both guards fail on `:none`.
opposite_guards({e_op, _, Op1, L1, R1}, {e_op, _, Op2, L2, R2}, Binds, Domain) ->
    A = operand(L1, Binds),
    B = operand(R1, Binds),
    opposite_op(Op1) =:= Op2
        andalso A =/= error andalso B =/= error
        andalso A =:= operand(L2, Binds) andalso B =:= operand(R2, Binds)
        andalso not kind_test_can_fail(Op1, A, B, Binds, Domain);
opposite_guards(_, _, _, _) ->
    false.

kind_test_can_fail(Op, A, B, Binds, Domain) ->
    Ordering = lists:member(Op, ['<', '<=', '>', '>=']),
    case {A, B} of
        {{var, V}, {int, _}} when Ordering -> not is_int_at(V, Binds, Domain);
        {{int, _}, {var, V}} when Ordering -> not is_int_at(V, Binds, Domain);
        _                                  -> false
    end.

is_int_at(V, Binds, Domain) ->
    bs_types:is_subtype(var_type(V, Binds, Domain), bs_types:int()).

%% `==` lowers to `=:=` and `!=` to `=/=`, so each pair is a complement on the
%% BEAM's total term order.
opposite_op('<')  -> '>=';
opposite_op('>=') -> '<';
opposite_op('>')  -> '<=';
opposite_op('<=') -> '>';
opposite_op('==') -> '!=';
opposite_op('!=') -> '==';
opposite_op(_)    -> none.

%% An operand with its line erased, or `error` when it is not one the rule reads.
operand({e_var, _, V}, Binds) ->
    case maps:is_key(V, Binds) of
        true  -> {var, V};
        false -> error
    end;
operand({e_int, _, K}, _)   -> {int, K};
operand({e_float, _, F}, _) -> {float, F};
operand({e_atom, _, A}, _)  -> {atom, A};
operand({e_str, _, S}, _)   -> {str, iolist_to_binary(S)};
operand(_, _)               -> error.

%% Diagnostic precedence is deliberate: out-of-domain pattern, impossible
%% guard, then shadowing. `Base` must precede guard narrowing to distinguish
%% the first two. Clause heads and switch arms share this classification.
%% Unread guards retain `Possible` and are not classified as impossible.
redundancy(Base, Possible, Residual, Declared) ->
    InDomain    = not bs_types:is_none(bs_types:intersect(Base, Declared)),
    GuardAdmits = not bs_types:is_none(bs_types:intersect(Possible, Declared)),
    Adds        = not bs_types:is_none(bs_types:intersect(Possible, Residual)),
    if
        not InDomain    -> vacuous;
        not GuardAdmits -> dead_guard;
        not Adds        -> shadowed;
        true            -> live
    end.

%% Only unguarded all-wildcard clauses are catch-alls; binders retain values
%% and guards constrain them even when untranslatable. A catch-all is refused
%% over a closed, inhabited residual.
catch_all_diags({clause, _, _, Patterns, none, _}, Residual, Line, Name, Names) ->
    case all_wild(Patterns) andalso closed_and_inhabited(Residual) of
        true  -> [{error, Line, Name, {catch_all_over_closed, Residual, Names}}];
        false -> []
    end;
catch_all_diags(_C, _Residual, _Line, _Name, _Names) ->
    [].

all_wild([])       -> false;      % a nullary function has nothing to catch
all_wild(Patterns) -> lists:all(fun({p_wild, _}) -> true; (_) -> false end, Patterns).

closed_and_inhabited(Residual) ->
    not bs_types:is_none(Residual) andalso not bs_types:is_open(Residual).

%%% --- What a clause matches ---

%% Bindings record paths so body checks read variable types from the domain,
%% not the pattern: a bare variable's pattern type is only `term`.
clause_type({clause, _, _, Patterns, Guard, _}, Env) ->
    {Components, Bindings, Exact} = pattern_row(Patterns, Env),
    Base = bs_types:tuple(Components),
    {Certain, Possible} = apply_guard(Base, Bindings, Guard),
    %% `redundancy/4` needs the unguarded `Base`, independent of exactness.
    case Exact of
        true  -> {Certain, Possible, Bindings, Base};
        %% Inexact patterns bound `Possible` but cannot credit `Certain`.
        false -> {bs_types:none(), Possible, Bindings, Base}
    end.

%% Boundary guards subtract declared refinements from per-parameter upper
%% bounds. Use `Possible`; `positions/2` must widen empty products to `term` so
%% an uninhabited type cannot suppress required boundary comparisons.
%% Rationale: compiler/features/F37-boundary-range.md.
clause_accepts({clause, _, _, Patterns, _, _} = Clause, Env) ->
    {_Certain, Possible, _Bindings, _Base} = clause_type(Clause, Env),
    positions(Possible, length(Patterns)).

%% Unioning each position across products loses correlation but only widens
%% acceptance, so it can add boundary comparisons, never remove them. No
%% product of the right arity must yield `term` at every position so the
%% emitter retains every required bound.
positions(Ty, N) ->
    Products = try
                   #{tuples := Ps} = bs_types:unfold(Ty),
                   [P || P <- Ps, is_list(P), length(P) =:= N]
               catch _:_ -> []
               end,
    case Products of
        []   -> lists:duplicate(N, bs_types:term());
        Ps2  -> [bs_types:union([lists:nth(I, P) || P <- Ps2])
                 || I <- lists:seq(1, N)]
    end.

pattern_row(Patterns, Env) ->
    Triples = [pattern_type(P, [I], Env)
               || {P, I} <- lists:zip(Patterns, lists:seq(1, length(Patterns)))],
    Tys   = [T || {T, _, _} <- Triples],
    Binds = [B || {_, B, _} <- Triples],
    Exact = lists:all(fun({_, _, E}) -> E end, Triples),
    {Tys, lists:foldl(fun maps:merge/2, #{}, Binds), Exact}.

%% Returns {Type, Bindings, Exact}. Bindings locate variables for refinement;
%% `Exact` distinguishes the matched set from an upper bound.
pattern_type({p_int, _, N}, _Path, _Env)  -> {bs_types:range(N, N), #{}, true};
%% A float literal matches one value under `=:=`, so it is exact.
pattern_type({p_float, _, F}, _Path, _Env) -> {bs_types:float_lit(F), #{}, true};
pattern_type({p_atom, _, A}, _Path, _Env) -> {bs_types:atom_lit(A), #{}, true};
pattern_type({p_wild, _}, _Path, _Env)    -> {bs_types:term(), #{}, true};
pattern_type({p_var, _, V}, Path, _Env)   -> {bs_types:term(), #{V => Path}, true};
%% A matched name has an unknown value, so it credits no `Certain` coverage.
%% Its `term` upper bound is intersected with the residual for body checking.
pattern_type({p_eqvar, _, _V}, _Path, _Env) -> {bs_types:term(), #{}, false};
%% Relational patterns represent exact integer intervals and credit coverage.
pattern_type({p_rel, Line, Op, K}, Path, _Env) ->
    argument_position(Line, Path),
    {rel_type(Op, K), #{}, true};
%% Both operands use the same path: they constrain one value twice.
pattern_type({p_and, _, A, B}, Path, Env) ->
    rel_combine(fun bs_types:intersect/2, A, B, Path, Env);
pattern_type({p_or, _, A, B}, Path, Env) ->
    rel_combine(fun bs_types:union/2, A, B, Path, Env);
pattern_type({p_tuple, _, Ps}, Path, Env) ->
    Indexed = lists:zip(Ps, lists:seq(1, length(Ps))),
    Triples = [child_type(P, Path ++ [I], Env) || {P, I} <- Indexed],
    {bs_types:tuple([T || {T, _, _} <- Triples]),
     lists:foldl(fun maps:merge/2, #{}, [B || {_, B, _} <- Triples]),
     lists:all(fun({_, _, E}) -> E end, Triples)};
%% Property patterns constrain only named fields. Exactness follows their
%% children. Real field paths let guards refine them; `no_path` would erase
%% coverage for guarded record patterns.
pattern_type({p_map, _, Fields}, Path, Env) ->
    Triples = [{K, child_type(P, Path ++ [{field, K}], Env)} || {K, P} <- Fields],
    {bs_types:map_open(maps:from_list([{K, T} || {K, {T, _, _}} <- Triples])),
     lists:foldl(fun maps:merge/2, #{}, [B || {_, {_, B, _}} <- Triples]),
     lists:all(fun({_, {_, _, E}}) -> E end, Triples)};
%% Named record patterns must match the same open map as an explicit `Kind`
%% pattern. `record_of/3` resolves through the shared tag-minting point.
%% Rationale: compiler/features/F22-record-pattern-and-binder.md.
pattern_type({p_rec, Line, Name, Fields} = P, Path, Env) ->
    case view_pattern(Line, Name, Fields) of
        {ok, Tuple} -> pattern_type(Tuple, Path, Env);
        none        -> record_pattern_type(P, Path, Env)
    end;
%% A type prefix is exact only when `part_test/1` decides membership. Raise
%% refusal here so both clause heads and switch arms reject it. The emitter
%% lowers only whole-argument prefixes to variables plus guards; `child_type/3`
%% must reject nested prefixes structurally, not by path.
%% Rationale: compiler/features/F53-numeric-union-dispatch.md.
pattern_type({p_type, Line, TypeExpr, V}, Path, Env) ->
    Ty = resolve(TypeExpr, Env),
    case bs_types:part_test(Ty) of
        {ok, _Bif} -> {Ty, #{V => Path}, true};
        {no, Why}  -> erlang:error({type_prefix_undecidable, Line,
                                    bs_types:to_string(Ty), Why})
    end;
%% A trailing binder shares the wrapped pattern's path and exactness, so guards
%% and bodies read the same position.
pattern_type({p_bind, _, V, P}, Path, Env) ->
    {T, B, E} = pattern_type(P, Path, Env),
    {T, B#{V => Path}, E};
%% Binary patterns have no structure in the type algebra. Their `binary` upper
%% bound credits no coverage: truncated binaries may not match. A catch-all
%% remains required and legal over the open binary residual.
pattern_type({p_bin, _, Segs}, Path, _Env) ->
    {bs_types:binary_top(), seg_bindings(Segs, Path), false};
%% F68: a string literal takes exactly its own string, as an atom or a float
%% literal does. Over `string` the residual is every other string, which is
%% open, so a catch-all is still required there; over a union of literals the
%% clauses can close it.
pattern_type({p_str, _, Bytes}, _Path, _Env) ->
    {bs_types:str_lit(iolist_to_binary(Bytes)), #{}, true};
pattern_type({p_nil, _}, _Path, _Env) -> {bs_types:nil(), #{}, true};
%% List patterns preserve each prefix position and the open or closed tail.
%% Exactness follows the children; widening the prefix to any non-empty list
%% would falsely prove short lists covered.
pattern_type({p_list, _, Items, Rest}, Path, Env) ->
    %% Every element uses opaque `{elem}`: guards credit no refinement through
    %% list positions, preventing constraints from leaking between them.
    Triples = [child_type(P, Path ++ [{elem}], Env) || P <- Items],
    Prefix = [T || {T, _, _} <- Triples],
    Openness = case Rest of nil -> closed; _ -> open end,
    Binds0 = lists:foldl(fun maps:merge/2, #{}, [B || {_, B, _} <- Triples]),
    Binds = case Rest of
                nil -> Binds0;
                R   -> maps:merge(Binds0, binding(R, Path ++ [{tail}]))
            end,
    Exact = lists:all(fun({_, _, E}) -> E end, Triples),
    {bs_types:spine(Prefix, Openness), Binds, Exact}.

%% A named record pattern must match the same open map as an explicit `Kind`
%% pattern. `record_of/3` resolves through the shared tag-minting point.
record_pattern_type({p_rec, Line, Name, Fields}, Path, Env) ->
    {Tag, Declared} = record_of(Name, Line, Env),
    %% Reject undeclared fields before typing them so typos report directly,
    %% rather than collapsing the pattern and reporting non-exhaustiveness.
    [case lists:member(K, Declared) of
         true  -> ok;
         false -> erlang:error({pattern_field_unknown, Line, Name, K, Declared})
     end || {K, _} <- Fields],
    Triples = [{K, child_type(P, Path ++ [{field, K}], Env)} || {K, P} <- Fields],
    Named = maps:from_list([{K, T} || {K, {T, _, _}} <- Triples]),
    {bs_types:map_open(Named#{'Kind' => bs_types:atom_lit(Tag)}),
     lists:foldl(fun maps:merge/2, #{}, [B || {_, {_, B, _}} <- Triples]),
     lists:all(fun({_, {_, _, E}}) -> E end, Triples)}.

record_projection(L, Recv, Field, C) ->
    Lacking = lacking(Recv, Field),
    case bs_types:is_none(Lacking) of
        true  -> {field_type(Recv, Field), []};
        false -> {reported(),
                  [{error, L, C#ctx.fname,
                    {field_absent, projection, Field, Lacking}}]}
    end.

%% F60: `d.Reason` on a view reads a tuple position. The receiver must be
%% tuples only, each of them the same view, or it is not a view projection.
view_projection(Recv, Field) ->
    case view_name(Recv) of
        {ok, Name} ->
            {_, Declared} = maps:get(Name, bs_types:views()),
            case index_of(Field, Declared, 1) of
                none -> none;
                I    -> {ok, I + 1,
                         bs_types:union([lists:nth(I + 1, P)
                                         || P <- maps:get(tuples, unrec(Recv))])}
            end;
        none -> none
    end.

%% A type is a view when it is tuples only, each of them the same view.
view_name(T0) ->
    T = unrec(T0),
    case maps:get(tuples, T, []) of
        Products when is_list(Products), Products =/= [] ->
            TuplesOnly = (bs_types:none())#{tuples => Products},
            Views = [bs_types:view_of_tuple(P) || P <- Products],
            case {bs_types:is_subtype(T, TuplesOnly),
                  lists:usort([N || {ok, N, _} <- Views]),
                  lists:all(fun({ok, _, _}) -> true; (_) -> false end, Views)} of
                {true, [Name], true} -> {ok, Name};
                _                    -> none
            end;
        _ -> none
    end.

unrec(T) ->
    case bs_types:is_rec(T) of
        true  -> bs_types:unfold(T);
        false -> T
    end.

index_of(_X, [], _I)      -> none;
index_of(X, [X | _], I)   -> I;
index_of(X, [_ | T], I)   -> index_of(X, T, I + 1).

%%% --- Binary segment bindings ---

%% Segment paths carry the width-derived type: binaries have no addressable
%% components in the algebra. BEAM defaults to unsigned, big-endian segments,
%% so a width of N binds an integer in 0..2^N - 1.
%% Rationale: compiler/features/F13-binary-patterns.md.
%%
%% F56: an unsized tail after string literals only is read from the subject at
%% `Path`, because a literal is whole UTF-8 characters and the rest of a valid
%% string is then valid too. Any other segment before it can split a character.
seg_bindings(Segs, Path) -> seg_bindings(Segs, Path, true, #{}).

seg_bindings([], _Path, _Literals, Acc) ->
    Acc;
seg_bindings([{seg_bind, _, V, rest} | Segs], Path, true, Acc) ->
    seg_bindings(Segs, Path, false, Acc#{V => Path ++ [{str_tail}]});
seg_bindings([{seg_bind, _, V, Size} | Segs], Path, _Literals, Acc) ->
    seg_bindings(Segs, Path, false, Acc#{V => [{seg, seg_type(Size)}]});
seg_bindings([{seg_str, _, _} | Segs], Path, Literals, Acc) ->
    seg_bindings(Segs, Path, Literals, Acc);
seg_bindings([_ | Segs], Path, _Literals, Acc) ->
    seg_bindings(Segs, Path, false, Acc).

seg_type({width, N}) when is_integer(N), N > 0 -> bs_types:range(0, (1 bsl N) - 1);
%% Invalid widths return `int` so `segment_width_not_positive` can report
%% instead of an internal `function_clause`.
seg_type({width, _})    -> bs_types:int();
%% Dependent-sized segments and remainders erase length to `binary`.
seg_type({sized_by, _}) -> bs_types:binary_top();
seg_type(rest)          -> bs_types:binary_top().

rel_combine(Op, A, B, Path, Env) ->
    {TA, BA, EA} = pattern_type(A, Path, Env),
    {TB, BB, EB} = pattern_type(B, Path, Env),
    {Op(TA, TB), maps:merge(BA, BB), EA andalso EB}.

%% Intervals must agree with `int_cmp/3`: relational patterns and guards have
%% the same meaning. Pattern `==` instead matches a bound value.
rel_type('>=', K) -> bs_types:range(K, pos_inf);
rel_type('>',  K) -> bs_types:range(K + 1, pos_inf);
rel_type('<=', K) -> bs_types:range(neg_inf, K);
rel_type('<',  K) -> bs_types:range(neg_inf, K - 1).

%% Relational patterns allow only a whole head parameter or switch subject.
%% Head paths are `[I]`; switch subject paths are `[]`.
%% Rationale: compiler/features/F2-interval-refinements.md.
argument_position(_Line, [])                     -> ok;
argument_position(_Line, [I]) when is_integer(I) -> ok;
argument_position(Line, _Path) ->
    erlang:error({relational_pattern_nested, Line}).

%% Composite children must pass here to reject nested type prefixes before
%% emission, for both heads and arms. Paths alone cannot distinguish a head
%% parameter from a tuple element of a switch subject: both can be `[I]`.
child_type({p_type, Line, _TypeExpr, _V}, _Path, _Env) ->
    erlang:error({type_prefix_nested, Line});
%% A relational pattern likewise: `argument_position/2` reads the path, which
%% admitted `(>= 0, n)` in an arm and a generator and crashed the emitter (F65).
child_type({Rel, Line, _, _}, _Path, _Env) when Rel =:= p_rel; Rel =:= p_and; Rel =:= p_or ->
    erlang:error({relational_pattern_nested, Line});
child_type(P, Path, Env) ->
    pattern_type(P, Path, Env).

%% List paths let bodies read component types, but guards cannot refine them:
%% the list algebra supports component reads, not component refinement.
binding({p_var, _, V}, Path) -> #{V => Path};
binding(_, _)                -> #{}.

%% `at_path/2` can read these steps; guards cannot refine them. Binary segments
%% have no addressable structure in the type algebra.
opaque_step({elem})    -> true;
opaque_step({tail})    -> true;
opaque_step({seg, _})  -> true;
opaque_step({str_tail}) -> true;
opaque_step(_)         -> false.

%%% --- Guards as type operations ---

apply_guard(Ty, _Bindings, none) ->
    {Ty, Ty};
apply_guard(Ty, Bindings, {guard, Expr}) ->
    %% Alternatives union; each conjunction intersects per-variable constraints.
    case alternatives(Expr) of
        unknown ->
            %% An unread guard may always fail, so it credits no coverage.
            {bs_types:none(), Ty};
        Alts ->
            Results = [refine_all(Ty, Bindings, A) || A <- Alts],
            case lists:member(none_marker, Results) of
                true  -> {bs_types:none(), Ty};
                false -> Refined = bs_types:union(Results), {Refined, Refined}
            end
    end.

%% An empty constraint list means unconstrained; `unknown` is untranslatable.
alternatives({e_op, _, 'or', L, R}) ->
    case {alternatives(L), alternatives(R)} of
        {unknown, _} -> unknown;
        {_, unknown} -> unknown;
        {A, B}       -> A ++ B
    end;
alternatives({e_op, _, 'and', L, R}) ->
    case {alternatives(L), alternatives(R)} of
        {unknown, _} -> unknown;
        {_, unknown} -> unknown;
        {As, Bs}     -> [A ++ B || A <- As, B <- Bs]
    end;
alternatives(Cmp) ->
    case comparison(Cmp) of
        unknown     -> unknown;
        Constraint  -> [[Constraint]]
    end.

comparison({e_op, _, Op, {e_var, _, V}, {e_int, _, K}}) -> int_cmp(Op, V, K);
comparison({e_op, _, Op, {e_int, _, K}, {e_var, _, V}}) -> int_cmp(flip(Op), V, K);
comparison({e_op, _, '==', {e_var, _, V}, {e_atom, _, A}}) ->
    {V, {include, bs_types:atom_lit(A)}};
comparison({e_op, _, '!=', {e_var, _, V}, {e_atom, _, A}}) ->
    {V, {exclude, bs_types:atom_lit(A)}};
%% F68: a string literal is compared as an atom literal is.
comparison({e_op, _, '==', {e_var, _, V}, {e_str, _, S}}) ->
    {V, {include, bs_types:str_lit(iolist_to_binary(S))}};
comparison({e_op, _, '!=', {e_var, _, V}, {e_str, _, S}}) ->
    {V, {exclude, bs_types:str_lit(iolist_to_binary(S))}};
comparison(_) ->
    unknown.

int_cmp('>',  V, K) -> {V, {include, bs_types:range(K + 1, pos_inf)}};
int_cmp('>=', V, K) -> {V, {include, bs_types:range(K, pos_inf)}};
int_cmp('<',  V, K) -> {V, {include, bs_types:range(neg_inf, K - 1)}};
int_cmp('<=', V, K) -> {V, {include, bs_types:range(neg_inf, K)}};
int_cmp('==', V, K) -> {V, {include, bs_types:range(K, K)}};
int_cmp('!=', V, K) -> {V, {exclude, bs_types:range(K, K)}};
int_cmp(_, _, _)    -> unknown.

flip('>')  -> '<';
flip('<')  -> '>';
flip('>=') -> '<=';
flip('<=') -> '>=';
flip(Op)   -> Op.

refine_all(Ty, Bindings, Constraints) ->
    lists:foldl(
      fun(_, none_marker) -> none_marker;
         ({V, C}, Acc) ->
              case maps:get(V, Bindings, undefined) of
                  %% Unbound or unaddressable variables prevent coverage
                  %% credit. Returning `Acc` would incorrectly credit an unread
                  %% guard.
                  undefined -> none_marker;
                  no_path   -> none_marker;
                  Path      ->
                      case lists:any(fun opaque_step/1, Path) of
                          true  -> none_marker;
                          false -> refine_at(Acc, Path, C)
                      end
              end;
         (unknown, Acc) -> Acc
      end, Ty, Constraints).

%% An empty path refines a switch subject; head paths start with an index.
refine_at(Ty, [], C) ->
    apply_constraint(Ty, C);
%% Patterns supply a map member list here. Unexpected `top` must under-credit
%% coverage rather than silently over-credit it.
refine_at(Ty = #{maps := top}, [{field, _} | _], _C) ->
    Ty#{maps := []};
refine_at(Ty = #{maps := Members}, [{field, K} | Rest], C) ->
    Refined =
        [begin
             Comp = maps:get(K, Fields),
             New = case Rest of
                       [] -> apply_constraint(Comp, C);
                       _  -> refine_at(Comp, Rest, C)
                   end,
             {Kind, Fields#{K => New}}
         end || {Kind, Fields} <- Members, maps:is_key(K, Fields)],
    Ty#{maps := [M || M = {_, Fs} <- Refined,
                      not lists:any(fun bs_types:is_none/1, maps:values(Fs))]};
refine_at(Ty, [I | Rest], C) ->
    #{tuples := Products} = Ty,
    Refined =
        [begin
             Comp = lists:nth(I, P),
             New = case Rest of
                       [] -> apply_constraint(Comp, C);
                       _  -> refine_at(Comp, Rest, C)
                   end,
             setnth(I, P, New)
         end || P <- Products, length(P) >= I],
    Kept = [P || P <- Refined, not lists:any(fun bs_types:is_none/1, P)],
    Ty#{tuples := Kept}.

apply_constraint(Ty, {include, C}) -> bs_types:intersect(Ty, C);
apply_constraint(Ty, {exclude, C}) -> bs_types:subtract(Ty, C).

setnth(1, [_ | T], V) -> [V | T];
setnth(N, [H | T], V) -> [H | setnth(N - 1, T, V)].
