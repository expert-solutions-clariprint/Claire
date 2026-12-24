[pressure_state() : list -> list(make_list(257,41))]

// The old list is reachable through the undo log until backtrack().
[test_pressure() : void ->
    let state := pressure_state(), keep := list<any>()
    in (choice(), store(state,1,make_list(257,42)),
        printf("BEGIN pressure\n"), flush(stdout),
        for i in (1 .. 5000)
            (let block := make_list(256 + (i mod 17),i)
             in (if (i mod 250 = 0) keep :add block,
                 check_test(block[256] = i, "allocated block")),
             test_temporary_lists()),
        printf("END pressure\n"), flush(stdout),
        check_test(length(keep) = 20, "retained blocks"),
        for j in (1 .. 20)
            check_test(keep[j][256] = j * 250, "retained block contents"),
        check_test(state[1][257] = 42, "active world"),
        backtrack(),
        check_test(state[1][257] = 41, "restored world"),
        printf("PASS pressure\n"), flush(stdout))]

pressure_item <: ephemeral_object(pressure_value:integer)

[test_short_pressure() : void ->
    let keep := list<any>()
    in (printf("BEGIN pressure\n"), flush(stdout),
        for i in (1 .. 150000)
            let item := pressure_item(pressure_value = i)
            in (if (i mod 7500 = 0) keep :add item,
                check_test(item.pressure_value = i, "short allocation")),
        printf("END pressure\n"), flush(stdout),
        check_test(length(keep) = 20, "retained short objects"),
        for j in (1 .. 20)
            check_test((keep[j] as pressure_item).pressure_value = j * 7500, "short contents"),
        printf("PASS pressure\n"), flush(stdout))]

// -s 0 0 reserves 10000 entries including the unused slot at index zero.
[test_world_limit() : void ->
    let depth := world?(), code := 0, l := list(0)
    in (choice(),
        for i in (1 .. 9998) store(l,1,i),
        try choice() catch system_error code := (exception!() as system_error).mClaire/index,
        check_test((code = 37 & world?() = depth + 1), "choice at capacity"),
        code := 0,
        try store(l,1,9999) catch system_error code := (exception!() as system_error).mClaire/index,
        check_test((code = 37 & l[1] = 9998), "store at capacity"),
        backtrack(),
        check_test((world?() = depth & l[1] = 0), "rollback after overflow"),
        choice(), store(l,1,42), backtrack(),
        check_test(l[1] = 0, "reuse after overflow"),
        printf("PASS world\n"))]

pressure_holder <: ephemeral_object(pressure_ref:pressure_item)
(store(pressure_ref))

[test_world_growth() : void ->
    let depth := world?(), l := list(0), a := make_array(1,float,1.5),
        h := pressure_holder(pressure_ref = pressure_item(pressure_value = 10))
    in (choice(), store(l,1,1), store(a,1,2.5),
        h.pressure_ref := pressure_item(pressure_value = 20),
        choice(), store(l,1,2), commit(),
        for i in (3 .. 25000) store(l,1,i),
        check_test(l[1] = 25000, "grown history"),
        choice(), store(l,1,42), backtrack(),
        check_test(l[1] = 25000, "nested rollback"),
        backtrack(),
        check_test((world?() = depth & l[1] = 0), "rollback after growth"),
        check_test(a[1] = 1.5, "float history after growth"),
        check_test(h.pressure_ref.pressure_value = 10, "object history after growth"),
        printf("PASS world\n"))]
