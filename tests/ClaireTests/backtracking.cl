search_state <: ephemeral_object(search_cost:float = 1.5)
(store(search_cost))

[test_float_store() : void ->
    let s := search_state()
    in (s.search_cost := 2.5,
        check_test(s.search_cost = 2.5, "float assignment outside a world"),
        choice(),
        s.search_cost := -3.25,
        check_test(s.search_cost = -3.25, "float assignment inside a world"),
        backtrack(),
        check_test(s.search_cost = 2.5, "float rollback"),
        s.search_cost := 0.0,
        check_test(s.search_cost = 0.0, "float assignment after rollback"))]
