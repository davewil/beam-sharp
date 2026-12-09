-module(type_algebra_tests).

-include_lib("eunit/include/eunit.hrl").

-import(bs_test_support, [check_only/1]).

%%% ---------------------------------------------------------------------------
%%% Regression tests for soundness bugs and crashes in bs_types
%%% ---------------------------------------------------------------------------

%% Semantically equal but syntactically distinct list spines must keep one
%% representative in `l_absorb/1`, never delete both.
mutual_absorption_in_lists_does_not_collapse_to_none_test() ->
    A = bs_types:union(bs_types:tuple([bs_types:atom_lit(a), bs_types:int()]),
                       bs_types:tuple([bs_types:atom_lit(b), bs_types:string()])),
    B = bs_types:union(bs_types:tuple([bs_types:atom_lit(b), bs_types:string()]),
                       bs_types:tuple([bs_types:atom_lit(a), bs_types:int()])),
    L1 = bs_types:spine([A], closed),
    L2 = bs_types:spine([B], closed),
    U = bs_types:union(L1, L2),
    ?assertNot(bs_types:is_none(U)),
    ?assert(bs_types:is_subtype(L1, U)),
    ?assert(bs_types:is_subtype(L2, U)).

%% End-to-end proof of the same mutual-absorption hole: a function declared
%% `int` returning a union of two differently-ordered list element types must
%% be refused, never silently accepted as `none`.
mutual_absorption_in_lists_is_caught_at_return_check_test() ->
    Src = "module M\n"
          "type A = (:a, int) | (:b, string)\n"
          "type B = (:b, string) | (:a, int)\n"
          "public int F(A x, B y, bool flag)\n"
          "F(x, y, flag) -> flag switch {\n"
          "    :true  => [x],\n"
          "    :false => [y]\n"
          "}\n",
    ?assertMatch({error, [{error, _, 'F', {return_not_declared, _, _}}]},
                 check_only(Src)).

%% Semantically equal but syntactically distinct map members must keep one
%% representative in `m_absorb/1`, never delete both.
mutual_absorption_in_maps_does_not_collapse_to_none_test() ->
    A = bs_types:union(bs_types:tuple([bs_types:atom_lit(a), bs_types:int()]),
                       bs_types:tuple([bs_types:atom_lit(b), bs_types:string()])),
    B = bs_types:union(bs_types:tuple([bs_types:atom_lit(b), bs_types:string()]),
                       bs_types:tuple([bs_types:atom_lit(a), bs_types:int()])),
    M1 = bs_types:map_closed(#{'X' => A}),
    M2 = bs_types:map_closed(#{'X' => B}),
    U = bs_types:union(M1, M2),
    ?assertNot(bs_types:is_none(U)),
    ?assert(bs_types:is_subtype(M1, U)),
    ?assert(bs_types:is_subtype(M2, U)).

%% Signed float zeros (`0.0` vs `-0.0`) must remain distinct inside map and
%% list absorption, matching `fl_set/1`.
signed_float_zeros_survive_map_and_list_absorption_test() ->
    Pos0 = bs_types:float_lit(0.0),
    Neg0 = bs_types:float_lit(-0.0),
    M1 = bs_types:map_closed(#{'X' => Pos0}),
    M2 = bs_types:map_closed(#{'X' => Neg0}),
    MU = bs_types:union(M1, M2),
    ?assert(bs_types:is_subtype(M1, MU)),
    ?assert(bs_types:is_subtype(M2, MU)),
    L1 = bs_types:spine([Pos0], closed),
    L2 = bs_types:spine([Neg0], closed),
    LU = bs_types:union(L1, L2),
    ?assert(bs_types:is_subtype(L1, LU)),
    ?assert(bs_types:is_subtype(L2, LU)).

%% Nested `mu` binders sharing a synthetic name (e.g. `'$mu0'`) must be tracked
%% by binder term, not by name alone.
nested_same_name_mu_binders_preserve_inhabitation_and_heads_test() ->
    Inner = bs_types:mu('$mu0',
                        bs_types:union(bs_types:atom_lit(ok),
                                       bs_types:tuple([bs_types:atom_lit(wrap),
                                                       bs_types:recvar('$mu0')]))),
    Outer = bs_types:mu('$mu0',
                        bs_types:union(bs_types:tuple([bs_types:atom_lit(inner), Inner]),
                                       bs_types:tuple([bs_types:atom_lit(step),
                                                       bs_types:recvar('$mu0')]))),
    ?assertNot(bs_types:is_none(Outer)),
    Heads = bs_types:head_parts(Outer, #{}),
    ?assert(lists:any(fun(H) -> string:find(H, ":ok") =/= nomatch end, Heads)).

%% Intersecting braced maps with `map<K, V>` must keep inhabited intersections
%% and still exclude records (`Kind`) and incompatible keys/values.
map_meet_with_domain_preserves_inhabited_intersections_test() ->
    DomAtomInt = bs_types:map_dom(bs_types:atom_top(), bs_types:int()),
    ClosedUnion = bs_types:map_closed(#{a => bs_types:union(bs_types:int(), bs_types:float_top())}),
    ClosedInt = bs_types:map_closed(#{a => bs_types:int()}),
    MeetClosed = bs_types:intersect(ClosedUnion, DomAtomInt),
    ?assertNot(bs_types:is_none(MeetClosed)),
    ?assert(bs_types:is_subtype(ClosedInt, MeetClosed)),
    ?assert(bs_types:is_subtype(MeetClosed, ClosedInt)),
    ?assert(bs_types:is_subtype(MeetClosed, DomAtomInt)),

    OpenInt = bs_types:map_open(#{a => bs_types:int()}),
    MeetOpen = bs_types:intersect(OpenInt, DomAtomInt),
    ?assertNot(bs_types:is_none(MeetOpen)),
    ?assert(bs_types:is_subtype(ClosedInt, MeetOpen)),

    OpenEmpty = bs_types:map_open(#{}),
    MeetEmptyOpen = bs_types:intersect(OpenEmpty, DomAtomInt),
    ?assert(bs_types:is_subtype(DomAtomInt, MeetEmptyOpen)),
    ?assert(bs_types:is_subtype(MeetEmptyOpen, DomAtomInt)),

    %% Records carry `Kind` and remain disjoint from `map<K, V>`.
    Rec = bs_types:map_closed(#{'Kind' => bs_types:atom_lit('Order'), 'Id' => bs_types:int()}),
    ?assert(bs_types:is_none(bs_types:intersect(Rec, bs_types:map_dom(bs_types:atom_top(), bs_types:term())))),

    %% Incompatible key or value types remain disjoint.
    ?assert(bs_types:is_none(bs_types:intersect(bs_types:map_closed(#{a => bs_types:string()}), DomAtomInt))),
    ?assert(bs_types:is_none(bs_types:intersect(bs_types:map_closed(#{<<"a">> => bs_types:int()}), DomAtomInt))).

%% String-keyed closed maps carry singleton string-literal key types (F68).
string_key_type_is_singleton_literal_test() ->
    M = bs_types:map_closed(#{<<"a">> => bs_types:int()}),
    ?assert(bs_types:is_subtype(M, bs_types:map_dom(bs_types:str_lit(<<"a">>), bs_types:int()))),
    ?assertNot(bs_types:is_subtype(M, bs_types:map_dom(bs_types:str_lit(<<"b">>), bs_types:int()))),
    ?assert(bs_types:is_subtype(M, bs_types:map_dom(bs_types:string(), bs_types:int()))).

%% The `list` part of `term()` (`{[], {open, any}}`) and `list(term())` denote
%% the same set of lists.
term_list_part_is_subtype_of_list_term_test() ->
    TermList = (bs_types:none())#{lists => [{[], {open, any}}]},
    ListTerm = bs_types:list(bs_types:term()),
    ?assert(bs_types:is_subtype(TermList, ListTerm)),
    ?assert(bs_types:is_subtype(ListTerm, TermList)),
    %% Recursive type covering `term()` must terminate under `e_covers(_, any)`.
    T = bs_types:term(),
    RecTop = bs_types:mu('RecTop', T#{lists => [{[], closed},
                                                {[bs_types:recvar('RecTop')],
                                                 {open, bs_types:recvar('RecTop')}}]}),
    ?assert(bs_types:is_subtype(T, RecTop)),
    ?assert(bs_types:is_subtype(RecTop, T)).

%% A type variable can be instantiated to any concrete type and is therefore
%% inseparable from every inhabited constituent.
type_variable_is_inseparable_from_concrete_constituents_test() ->
    T = bs_types:tvar('T'),
    ?assertNot(bs_types:separable(T, bs_types:int())),
    ?assertNot(bs_types:separable(bs_types:int(), T)),
    ?assertNot(bs_types:separable(T, bs_types:atom_lit(ok))),
    ?assertNot(bs_types:separable(T, bs_types:float_lit(1.0))),
    ?assertNot(bs_types:separable(T, bs_types:str_lit(<<"a">>))),
    ?assertNot(bs_types:separable(T, bs_types:tvar('U'))),
    ?assert(bs_types:separable(T, bs_types:none())).

%% `is_open/1` must handle recursive types without crashing:
%% - inhabited unbounded recursive types are open (like `list<bool>`)
%% - uninhabited recursive types are not open (like `none()`)
%% - tagged recursive records close on their `Kind` tag
is_open_handles_recursive_types_test() ->
    Chain = bs_types:mu('Chain',
                        bs_types:union(bs_types:atom_lit(nil),
                                       bs_types:tuple([bs_types:atom_lit(c),
                                                       bs_types:recvar('Chain')]))),
    ?assert(bs_types:is_open(Chain)),
    ?assert(bs_types:is_open(bs_types:tuple([bs_types:atom_lit(c), Chain]))),

    EmptyRec = bs_types:mu('Empty', bs_types:tuple([bs_types:atom_lit(c),
                                                    bs_types:recvar('Empty')])),
    ?assertNot(bs_types:is_open(EmptyRec)),

    %% A base case keeps it inhabited, so the answer comes from the tag and not
    %% from the uninhabited branch above: the same shape untagged is open.
    %% A bare recursive variable has no parts to union, so the reference sits
    %% in a one-tuple beside the `:nil` base.
    Next = bs_types:union(bs_types:atom_lit(nil), bs_types:tuple([bs_types:recvar('Node')])),
    NodeRec = bs_types:mu('Node',
                          bs_types:map_closed(#{'Kind' => bs_types:atom_lit('Node'),
                                                'Next' => Next})),
    ?assertNot(bs_types:is_none(NodeRec)),
    ?assertNot(bs_types:is_open(NodeRec)),
    Untagged = bs_types:mu('Node', bs_types:map_closed(#{'Next' => Next})),
    ?assert(bs_types:is_open(Untagged)),

    %% End-to-end: a catch-all over a recursive type must not crash the checker.
    Src = "module M\n"
          "type R = :nil | (:c, R)\n"
          "public int F(R x)\n"
          "F(_) -> 1\n",
    ?assertMatch({ok, _, []}, check_only(Src)).

%% Exported part readers must unfold recursive `mu` binders rather than crashing
%% or returning empty results.
part_readers_unfold_recursive_types_test() ->
    Tree = bs_types:mu('Tree', bs_types:list(bs_types:recvar('Tree'))),
    ?assert(bs_types:has_lists(Tree)),
    ?assert(bs_types:has_nil(Tree)),
    ?assert(bs_types:has_cons(Tree)),
    ?assert(bs_types:is_subtype(Tree, bs_types:list_elem(Tree))),

    RecMap = bs_types:mu('RM', bs_types:map_dom(bs_types:atom_top(), bs_types:recvar('RM'))),
    ?assert(bs_types:is_dom(RecMap)),
    {K, V} = bs_types:map_kv(RecMap),
    ?assert(bs_types:is_subtype(bs_types:atom_top(), K)),
    ?assert(bs_types:is_subtype(RecMap, V)),

    %% End-to-end: comprehending over a recursive list alias must not crash.
    Src = "module M\n"
          "type Tree = list<Tree>\n"
          "public Tree Make()\n"
          "Make() -> []\n"
          "public list<Tree> F()\n"
          "F() -> [x for x in Make()]\n",
    ?assertMatch({ok, _, []}, check_only(Src)).

%% Two recursive types alike but for their binder's name are one type, and
%% subtyping between them terminates. Before the binders were told apart by
%% `=:=`, nested synthetic binders could collide.
alpha_equivalent_recursive_types_are_one_type_test() ->
    Tree = fun(N) -> bs_types:mu(N, bs_types:list(bs_types:recvar(N))) end,
    ?assert(bs_types:is_subtype(Tree('L1'), Tree('L2'))),
    ?assert(bs_types:is_subtype(Tree('L2'), Tree('L1'))).

%% `union/2` with `none()` acts as identity even for `mu` and `recvar`.
union_with_none_preserves_mu_and_recvar_test() ->
    Tree = bs_types:mu('Tree', bs_types:list(bs_types:recvar('Tree'))),
    ?assertEqual(Tree, bs_types:union(Tree, bs_types:none())),
    ?assertEqual(Tree, bs_types:union(bs_types:none(), Tree)),
    V = bs_types:recvar('X'),
    ?assertEqual(V, bs_types:union(V, bs_types:none())),
    ?assertEqual(V, bs_types:union(bs_types:none(), V)).

%% Degenerate infinite integer intervals contain no integers.
degenerate_infinite_ranges_are_empty_test() ->
    ?assert(bs_types:is_none(bs_types:range(pos_inf, pos_inf))),
    ?assert(bs_types:is_none(bs_types:range(neg_inf, neg_inf))).

%% A `Kind` field that also admits a function must not be rendered as a
%% singleton record tag in `head_parts/2` or `to_pattern/1`.
kind_field_with_arrow_is_not_a_record_tag_test() ->
    KindTy = bs_types:union(bs_types:atom_lit('Order'),
                            bs_types:fun_ty([bs_types:int()], bs_types:int())),
    M = bs_types:map_closed(#{'Kind' => KindTy, 'Id' => bs_types:int()}),
    Heads = bs_types:head_parts(M, #{'Order' => "Order"}),
    ?assertNot(lists:any(fun(H) -> string:find(H, "Order ") =/= nomatch end, Heads)),
    ?assertNotEqual("{ Kind: :'Order' }", bs_types:to_pattern(M)).

%%% ---------------------------------------------------------------------------
%%% Randomized algebraic-law tests (deterministic seed, zero external deps)
%%% ---------------------------------------------------------------------------

algebraic_laws_hold_across_generated_types_test() ->
    S0 = rand:seed_s(exsss, {2026, 12, 8}),
    {Types, _S1} = gen_types(250, S0, []),
    %% Unary laws and totality (no function_clause crashes).
    lists:foreach(
      fun(A) ->
              ?assert(bs_types:is_subtype(A, A)),
              ?assert(bs_types:is_none(bs_types:subtract(A, A))),
              ?assert(bs_types:is_subtype(bs_types:none(), A)),
              ?assert(bs_types:is_subtype(A, bs_types:term())),
              ?assertEqual(bs_types:is_none(A), bs_types:is_subtype(A, bs_types:none())),
              ?assert(bs_types:is_subtype(bs_types:union(A, bs_types:none()), A)),
              ?assert(bs_types:is_subtype(A, bs_types:union(A, bs_types:none()))),
              %% Totality of readers/printers on every closed generated type.
              _ = bs_types:is_open(A),
              _ = bs_types:to_string(A),
              _ = bs_types:to_pattern(A),
              _ = bs_types:head_parts(A, #{}),
              _ = bs_types:part_test(A),
              _ = bs_types:list_elem(A),
              _ = bs_types:map_kv(A),
              _ = bs_types:guard_buckets(A)
      end, Types),
    %% Binary laws over paired samples.
    Pairs = lists:zip(Types, tl(Types) ++ [hd(Types)])
            ++ lists:zip(Types, lists:reverse(Types)),
    lists:foreach(
      fun({A, B}) ->
              Uab = bs_types:union(A, B),
              Uba = bs_types:union(B, A),
              ?assert(bs_types:is_subtype(A, Uab)),
              ?assert(bs_types:is_subtype(B, Uab)),
              ?assert(bs_types:is_subtype(Uab, Uba)),
              ?assert(bs_types:is_subtype(Uba, Uab)),
              %% Subtraction never over-subtracts and stays inside minuend.
              Diff = bs_types:subtract(A, B),
              ?assert(bs_types:is_subtype(Diff, A)),
              ?assert(bs_types:is_subtype(A, bs_types:union(Diff, B))),
              %% Intersection never drops a subtype witness.
              Iab = bs_types:intersect(A, B),
              case bs_types:is_subtype(A, B) of
                  true  -> ?assert(bs_types:is_subtype(A, Iab));
                  false -> ok
              end,
              %% Emptiness of intersection is symmetric.
              Iba = bs_types:intersect(B, A),
              ?assertEqual(bs_types:is_none(Iab), bs_types:is_none(Iba))
      end, Pairs).

%%% --- Type generator ---

gen_types(0, S, Acc) -> {lists:reverse(Acc), S};
gen_types(N, S0, Acc) ->
    {T, S1} = gen_type(2, S0),
    gen_types(N - 1, S1, [T | Acc]).

gen_type(0, S0) ->
    {Pick, S1} = rand:uniform_s(17, S0),
    T = case Pick of
            1  -> bs_types:none();
            2  -> bs_types:atom_lit(a);
            3  -> bs_types:atom_lit(b);
            4  -> bs_types:atom_top();
            5  -> bs_types:subtract(bs_types:atom_top(), bs_types:atom_lit(a));
            6  -> bs_types:int();
            7  -> bs_types:range(-5, 5);
            8  -> bs_types:range(0, pos_inf);
            9  -> bs_types:float_lit(0.0);
            10 -> bs_types:float_lit(-0.0);
            11 -> bs_types:float_top();
            12 -> bs_types:str_lit(<<"x">>);
            13 -> bs_types:string();
            14 -> bs_types:binary_top();
            15 -> bs_types:opaque(pid);
            16 -> bs_types:tvar('T');
            17 -> bs_types:term()
        end,
    {T, S1};
gen_type(Depth, S0) ->
    {Pick, S1} = rand:uniform_s(15, S0),
    case Pick of
        P when P =< 3 ->
            gen_type(0, S1);
        4 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {B, S3} = gen_type(Depth - 1, S2),
            {bs_types:union(A, B), S3};
        5 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {B, S3} = gen_type(Depth - 1, S2),
            {bs_types:tuple([A, B]), S3};
        6 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:list(A), S2};
        7 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:spine([A], closed), S2};
        8 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:map_closed(#{k => A}), S2};
        9 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:map_open(#{k => A}), S2};
        10 ->
            {K, S2} = gen_type(0, S1),
            {V, S3} = gen_type(Depth - 1, S2),
            {bs_types:map_dom(K, V), S3};
        11 ->
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:map_closed(#{'Kind' => bs_types:atom_lit('Rec'), 'V' => A}), S2};
        12 ->
            %% String-keyed closed map.
            {A, S2} = gen_type(Depth - 1, S1),
            {bs_types:map_closed(#{<<"x">> => A}), S2};
        13 ->
            %% Arrow type.
            {A, S2} = gen_type(Depth - 1, S1),
            {B, S3} = gen_type(Depth - 1, S2),
            {bs_types:fun_ty([A], B), S3};
        14 ->
            %% Contractive recursive tuple type.
            {Base, S2} = gen_type(0, S1),
            Rec = bs_types:mu('R', bs_types:union(Base,
                                                  bs_types:tuple([bs_types:atom_lit(n),
                                                                  bs_types:recvar('R')]))),
            {Rec, S2};
        15 ->
            %% Contractive recursive list type.
            Rec = bs_types:mu('L', bs_types:list(bs_types:recvar('L'))),
            {Rec, S1}
    end.
