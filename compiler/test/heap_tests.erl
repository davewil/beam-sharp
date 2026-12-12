%%% Scenarios: compiler/features/F90-a-heap.md
%%% A `heap<E, P>` is the tuple OTP's `gb_sets` builds over `{P, E}` (ticket
%%% 143, amended by ticket 142 Q2), handing back its smallest priority first.
%%% Read at the boundary: what the operations answer, what a heap is printed as
%%% in a value and in a diagnostic, what is refused, and which OTP functions
%%% the compiled module calls.
-module(heap_tests).

-include_lib("eunit/include/eunit.hrl").

%%% Helpers

in_dir(Files) ->
    Root = bs_test_support:fixture_root(),
    Paths = [bs_test_support:place(Root, N, S) || {N, S} <- Files],
    {Root, hd(Paths)}.

compile_(Body) ->
    {Root, Main} = in_dir([caller(Body)]),
    {Root, bs_test_support:run_cli("--src-root " ++ Root ++ " -o " ++ Root
                                   ++ "/out " ++ Main)}.

compile(Body) ->
    {_Root, Out} = compile_(Body),
    Out.

run(Body, Call) ->
    {Root, Main} = in_dir([caller(Body)]),
    bs_test_support:run_cli("--src-root " ++ Root ++ " " ++ Main ++ " " ++ Call).

ok_rc(Out)    -> ?assert(string:find(Out, "rc:0") =/= nomatch).
bad_rc(Out)   -> ?assert(string:find(Out, "rc:1") =/= nomatch).
has(Out, S)   -> ?assert(string:find(Out, S) =/= nomatch).
hasnt(Out, S) -> ?assertEqual(nomatch, string:find(Out, S)).
value(Out)    -> string:trim(hd(string:split(Out, "\n"))).

caller(Body) -> {"P.bs", "module P\n" ++ Body}.

%% Every entry, smallest priority first, by popping until nothing is left.
in_order() ->
    "list<string> InOrder(heap<string, int> h)\n"
    "InOrder(h) -> Heap.?Pop(h) switch {\n"
    "    (e, _, rest) => [e, ..InOrder(rest)],\n"
    "    :nothing     => []\n"
    "}\n".

from_list() ->
    "public list<string> Go(list<(string, int)> due)\n"
    "Go(due) -> InOrder(Heap.FromList(due))\n" ++ in_order().

%%% Building one and taking from it

%% F90.1 — entries come out smallest priority first.
from_list_comes_out_smallest_first_test() ->
    ?assertEqual("[\"b\", \"c\", \"a\"]",
                 value(run(from_list(), "Go '[(\"a\",3),(\"b\",1),(\"c\",2)]'"))),
    ?assertEqual("[]", value(run(from_list(), "Go '[]'"))).

%% F90.2 — `Heap.Put` takes the element and its priority apart.
put_adds_an_entry_test() ->
    Body = "public list<string> Go(list<(string, int)> due)\n"
           "Go(due) -> InOrder(Heap.Put(Heap.FromList(due), \"d\", 0))\n" ++ in_order(),
    ?assertEqual("[\"d\", \"b\", \"c\", \"a\"]",
                 value(run(Body, "Go '[(\"a\",3),(\"b\",1),(\"c\",2)]'"))).

%% `Heap.Pop` hands back the element, its priority, and the rest.
pop_hands_back_element_priority_and_rest_test() ->
    Body = "public (string, int, list<string>) Go(list<(string, int)> due)\n"
           "Go(due) -> Heap.Pop(Heap.FromList(due)) switch {\n"
           "    (e, p, rest) => (e, p, InOrder(rest))\n"
           "}\n" ++ in_order(),
    ?assertEqual("(\"b\", 1, [\"c\", \"a\"])",
                 value(run(Body, "Go '[(\"a\",3),(\"b\",1),(\"c\",2)]'"))).

%% Piped into, as any row is.
the_rows_take_a_pipe_test() ->
    Body = "public list<string> Go(list<(string, int)> due)\n"
           "Go(due) -> due |> Heap.FromList() |> Heap.Put(\"d\", 0) |> InOrder()\n"
           ++ in_order(),
    ?assertEqual("[\"d\", \"a\"]", value(run(Body, "Go '[(\"a\",3)]'"))).

%% F90.3 — an entry put twice is one (ticket 142 Q3); one element at two
%% priorities is two; of one priority, the smaller element comes first.
equal_entries_are_one_test() ->
    ?assertEqual("[\"a\"]", value(run(from_list(), "Go '[(\"a\",1),(\"a\",1)]'"))),
    ?assertEqual("[\"a\", \"a\"]", value(run(from_list(), "Go '[(\"a\",1),(\"a\",2)]'"))),
    ?assertEqual("[\"a\", \"b\"]", value(run(from_list(), "Go '[(\"b\",1),(\"a\",1)]'"))).

%% F90.4 — the pair: the plain form crashes on an empty heap with `gb_sets`'
%% own crash, and the marked form answers `:nothing`.
pop_crashes_and_the_marked_form_answers_nothing_test() ->
    Plain = run("public (string, int, heap<string, int>) Go(list<(string, int)> due)\n"
                "Go(due) -> Heap.Pop(Heap.FromList(due))\n", "Go '[]'"),
    has(Plain, "function_clause"),
    Marked = run("public option<(string, int, heap<string, int>)> Go(list<(string, int)> due)\n"
                 "Go(due) -> Heap.?Pop(Heap.FromList(due))\n", "Go '[]'"),
    ?assertEqual(":nothing", value(Marked)).

%%% A heap is the tuple gb_sets builds

%% F90.5 — the value is `gb_sets`' own, and its root is not the smallest.
from_list_builds_gb_sets_tuple_test() ->
    ?assertEqual("(2, ((3, \"a\"), ((1, \"b\"), :nil, :nil), :nil))",
                 value(run("public heap<string, int> Go(list<(string, int)> due)\n"
                           "Go(due) -> Heap.FromList(due)\n",
                           "Go '[(\"a\",3),(\"b\",1)]'"))).

%% F90.6 — a heap built here is a set to `gb_sets`, one `gb_sets` built is a
%% heap here, a clause head opens one, and a literal of its shape is one.
a_heap_built_here_is_a_set_to_erlang_test() ->
    Body = "using :gb_sets {\n"
           "    int size(heap<string, int> h)\n"
           "    bool is_element((int, string) x, heap<string, int> h)\n"
           "}\n"
           "public (int, bool, bool) Go(list<(string, int)> due)\n"
           "Go(due) -> Asked(Heap.FromList(due))\n"
           "(int, bool, bool) Asked(heap<string, int> h)\n"
           "Asked(h) -> (:gb_sets.size(h), :gb_sets.is_element((1, \"b\"), h),"
           " :gb_sets.is_element((1, \"a\"), h))\n",
    ?assertEqual("(2, :true, :false)",
                 value(run(Body, "Go '[(\"a\",3),(\"b\",1)]'"))).

%% Handed in as the tuple `gb_sets` built, nothing converted.
a_heap_from_erlang_is_a_heap_test() ->
    Body = "public (string, int) Go(heap<string, int> h)\n"
           "Go(h) -> Heap.Pop(h) switch {\n"
           "    (e, p, _) => (e, p)\n"
           "}\n",
    ?assertEqual("(\"b\", 1)",
                 value(run(Body, "Go '(2, ((3, \"a\"), ((1, \"b\"), :nil, :nil), :nil))'"))).

%% F90.14 — a foreign function may not promise a heap: only a walk decides one, so it
%% returns `term` and `ValidateAs` walks it (F40). The refusal names the heap.
a_foreign_heap_is_validated_test() ->
    Promised = compile("using :gb_sets {\n"
                       "    heap<string, int> from_list(list<(int, string)> xs)\n"
                       "}\n"
                       "public heap<string, int> Go(list<(int, string)> xs)\n"
                       "Go(xs) -> :gb_sets.from_list(xs)\n"),
    bad_rc(Promised),
    has(Promised, "`heap<string, int>` is recursive: only a walk decides one"),
    hasnt(Promised, "$tree"),
    Validated = run("using :gb_sets {\n"
                    "    term from_list(list<(int, string)> xs)\n"
                    "}\n"
                    "public result<heap<string, int>, ValidationError> Go(list<(int, string)> xs)\n"
                    "Go(xs) -> ValidateAs<heap<string, int>>(:gb_sets.from_list(xs))\n",
                    "Go '[(3,\"a\"),(1,\"b\")]'"),
    ?assertEqual("(2, ((3, \"a\"), ((1, \"b\"), :nil, :nil), :nil))", value(Validated)).

a_clause_head_opens_a_heap_test() ->
    Body = "public int Go(list<(string, int)> due)\n"
           "Go(due) -> Count(Heap.FromList(due))\n"
           "int Count(heap<string, int> h)\n"
           "Count((n, _)) -> n\n",
    ?assertEqual("2", value(run(Body, "Go '[(\"a\",3),(\"b\",1),(\"a\",3)]'"))).

a_literal_of_its_shape_is_a_heap_test() ->
    Body = "public list<string> Go()\n"
           "Go() -> InOrder(Heap.Put((0, :nil), \"a\", 1))\n" ++ in_order(),
    ?assertEqual("[\"a\"]", value(run(Body, "Go"))).

a_literal_empty_heap_is_returned_as_one_test() ->
    Body = "public heap<string, int> Go()\n"
           "Go() -> (0, :nil)\n",
    ?assertEqual("(0, :nil)", value(run(Body, "Go"))).

%% F90.8 — a heap written by hand is typed by every entry, not its root: here one
%% below the root is no `string`, and the heap it makes is refused.
put_reads_every_entry_of_its_heap_test() ->
    Out = compile("public heap<string, int> Go()\n"
                  "Go() -> Heap.Put((2, ((1, \"a\"), ((0, :oops), :nil, :nil), :nil)), \"b\", 5)\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    has(Out, ":oops").

%% F90.12 — a module's own `Tree` is its own: the heap's tree is not a name
%% an author can write or shadow.
a_modules_own_tree_is_its_own_test() ->
    Body = "type Tree<T> = :leaf | (Tree<T>, T, Tree<T>)\n"
           "public (int, list<string>) Go(list<(string, int)> due)\n"
           "Go(due) -> (Depth((:leaf, 1, :leaf)), InOrder(Heap.FromList(due)))\n"
           "int Depth(Tree<int> t)\n"
           "Depth(:leaf) -> 0\n"
           "Depth((l, _, _)) -> 1 + Depth(l)\n" ++ in_order(),
    ?assertEqual("(1, [\"b\", \"a\"])", value(run(Body, "Go '[(\"a\",3),(\"b\",1)]'"))).

%%% What it is called in a diagnostic

%% F90.7 — a heap is named as its author wrote it, and the signature the
%% compiler offers is one that compiles.
a_diagnostic_names_a_heap_test() ->
    Out = compile("public int Go(list<(string, int)> due)\n"
                  "Go(due) -> Heap.FromList(due)\n"),
    bad_rc(Out),
    has(Out, "not covered by the declared return type:\n    heap<string, int>"),
    hasnt(Out, "$tree"),
    has(Out, "public int | heap<string, int> Go(list<(string, int)> due)").

%% F90.7 — the clause the compiler proposes for a heap it was not given one for names
%% it as a heap, as it names a set.
a_proposed_clause_names_a_heap_test() ->
    Out = compile("public int Go(heap<string, int> | int v)\n"
                  "Go(0) -> 0\n"),
    bad_rc(Out),
    has(Out, "Go(h: heap<string, int>) -> ..."),
    hasnt(Out, "$tree").

%% The guard that keeps an unspellable tree from the signature check reads
%% only outside quotes: an atom ETS returns is a type a signature can say.
a_dollar_inside_an_atom_is_still_offered_test() ->
    Out = compile("public int Go(bool b)\n"
                  "Go(true) -> 1\n"
                  "Go(false) -> :'$end_of_table'\n"),
    bad_rc(Out),
    has(Out, "public int | :'$end_of_table' Go(bool b)").

%% A pair of an `int` and anything else is still the pair it is.
a_pair_is_still_named_a_pair_test() ->
    Out = compile("public int Go(int n)\n"
                  "Go(n) -> (n, :nil)\n"),
    bad_rc(Out),
    has(Out, "(int, :nil)"),
    hasnt(Out, "heap<").

%%% What is refused

%% F90.8 — the priority's type is kept: a heap of one is not a heap of another.
put_keeps_the_priority_type_test() ->
    Out = compile("public heap<string, int> Go(heap<string, int> h)\n"
                  "Go(h) -> Heap.Put(h, \"x\", \"late\")\n"),
    bad_rc(Out),
    has(Out, "returns a value its signature does not declare"),
    has(Out, "If `heap<string, int>` is what you meant"),
    has(Out, "\"late\""),
    hasnt(Out, "$tree").

the_rows_refuse_what_they_do_not_take_test() ->
    From = compile("public heap<int, int> Go(list<int> xs)\n"
                   "Go(xs) -> Heap.FromList(xs)\n"),
    bad_rc(From),
    has(From, "hands Heap.FromList an argument it does not accept"),
    Pop = compile("public (string, int, heap<string, int>) Go(map<string, int> m)\n"
                  "Go(m) -> Heap.Pop(m)\n"),
    bad_rc(Pop),
    has(Pop, "hands Heap.Pop an argument it does not accept").

%% F90.9 — two type arguments.
a_heap_takes_two_type_arguments_test() ->
    One = compile("public heap<int> Go(int n)\n"
                  "Go(n) -> n\n"),
    bad_rc(One),
    has(One, "heap takes 2 type arguments, and got 1"),
    Three = compile("public heap<int, int, int> Go(int n)\n"
                    "Go(n) -> n\n"),
    bad_rc(Three),
    has(Three, "heap takes 2 type arguments, and got 3").

%% F90.10 — `Heap` is reserved, and the operations ticket 142 Q5 left out are
%% refused by name.
heap_is_a_reserved_qualifier_test() ->
    {_, Main} = in_dir([{"Heap.bs", "module Heap\npublic int Go(int n)\nGo(n) -> n\n"}]),
    Bare = bs_test_support:run_cli(Main),
    bad_rc(Bare),
    has(Bare, "`Heap` is a reserved qualifier"),
    Out = compile("public int Go(heap<string, int> h)\n"
                  "Go(h) -> Heap.Size(h)\n"),
    bad_rc(Out),
    has(Out, "`Heap` has no operation of that name"),
    hasnt(Out, "never imported").

%%% What the module calls

%% F90.11 — each row reaches `gb_sets` through a literal `erlang:apply/3`,
%% which `erlc` folds into the direct call: Dialyzer reads the source and sees
%% no opaque `gb_sets:set()` beside a spec that says tuple (F90.13).
the_module_calls_gb_sets_and_no_heap_module_test() ->
    {Root, Out} = compile_(
        "public (list<string>, (string, int, heap<string, int>)) Go(list<(string, int)> due)\n"
        "Go(due) -> (InOrder(Heap.Put(Heap.FromList(due), \"d\", 0)), Heap.Pop(Heap.FromList(due)))\n"
        ++ in_order()),
    ok_rc(Out),
    {ok, {_, [{imports, Is}]}} = beam_lib:chunks(Root ++ "/out/P.beam", [imports]),
    ?assert(lists:member({gb_sets, from_list, 1}, Is)),
    ?assert(lists:member({gb_sets, add_element, 2}, Is)),
    ?assert(lists:member({gb_sets, take_smallest, 1}, Is)),
    ?assert(lists:member({gb_sets, is_empty, 1}, Is)),
    ?assertNot(lists:member({erlang, apply, 3}, Is)),
    ?assertEqual([], [M || {M, _, _} <- Is,
                           hd(atom_to_list(M)) >= $A, hd(atom_to_list(M)) =< $Z]),
    ?assertNot(filelib:is_file(Root ++ "/out/Heap.beam")).
