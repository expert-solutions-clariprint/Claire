search_state <: ephemeral_object(search_cost:float = 1.5)
(store(search_cost))

[test_float_store() : void ->
    let s := search_state(), nz:float := float!("-0.0")
    in (s.search_cost := 2.5,
        check_test(s.search_cost = 2.5, "float assignment outside a world"),
        choice(),
        s.search_cost := -3.25,
        check_test(s.search_cost = -3.25, "float assignment inside a world"),
        backtrack(),
        check_test(s.search_cost = 2.5, "float rollback"),
        s.search_cost := 0.0,
        check_test(s.search_cost = 0.0, "float assignment after rollback"),
        // put_store ignores equal values, including the two signed zeros.
        s.search_cost := nz,
        check_test(1.0 / s.search_cost > 0.0, "equal float assignment outside a world"),
        choice(),
        s.search_cost := nz,
        check_test(1.0 / s.search_cost > 0.0, "equal float assignment inside a world"),
        backtrack(),
        check_test(1.0 / s.search_cost > 0.0, "signed zero rollback"))]

branch_value <: ephemeral_object(branch_id:integer)
branch_state <: ephemeral_object(
    branch_count:integer = 0,
    branch_cost:float = 0.0,
    branch_ref:branch_value)
(store(branch_count,branch_cost,branch_ref))

[write_branch(s:branch_state, l:list, a:array, n:integer) : void ->
    s.branch_count := n,
    s.branch_cost := float!(n) + 0.25,
    s.branch_ref := branch_value(branch_id = n),
    store(l,1,n),
    store(a,1,float!(n) + 0.5)]

[check_branch(s:branch_state, l:list, a:array, n:integer) : void ->
    check_test(s.branch_count = n, "integer slot"),
    check_test(s.branch_cost = float!(n) + 0.25, "float slot"),
    check_test(s.branch_ref.branch_id = n, "object slot"),
    check_test(l[1] = n, "list element"),
    check_test(a[1] = float!(n) + 0.5, "float array")]

[test_backtracking() : void ->
    let s := branch_state(), l := list(0), a := make_array(1,float,0.0),
        depth := world?(), caught := false
    in (write_branch(s,l,a,1),
        check_branch(s,l,a,1),
        choice(), write_branch(s,l,a,2),
        choice(), write_branch(s,l,a,3), write_branch(s,l,a,4),
        gc(), backtrack(), check_branch(s,l,a,2),
        choice(), write_branch(s,l,a,5), commit(),
        check_branch(s,l,a,5),
        gc(), backtrack(), check_branch(s,l,a,1),
        choice(), write_branch(s,l,a,6), commit(),
        check_branch(s,l,a,6),
        try (choice(), write_branch(s,l,a,7),
             choice(), write_branch(s,l,a,8), error("abandon branch"))
        catch general_error (caught := true, backtrack(depth)),
        check_test(caught, "branch exception"),
        check_test(world?() = depth, "world depth"),
        check_branch(s,l,a,6))]
