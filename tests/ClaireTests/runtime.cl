[test_collections() : void ->
    let total := 0, i := 0,
        limit := (if (getenv("CLAIRE_TEST_GCSTRESS") = "1") 2000 else 200000)
    in (while (i < limit)
            (let x := list(1,2,3) in total :+ x[1], i :+ 1),
        check_test(total = limit, "while / GC")),
    let a := make_array(10, integer, 0) in kill!(a)]

[test_strings() : void ->
    check_test(substring("hello",4,2) = "", "substring"),
    let parts := explode("abc","")
    in check_test((length(parts) = 3 & parts[1] = "a" &
                   parts[2] = "b" & parts[3] = "c"), "explode")]

[test_serialization() : void ->
    let b := blob!(), values := list(4294967297,-4294967297)
    in (serialize(b,values), set_index(b,0),
        check_test(unserialize(b) = values, "64-bit serialization"),
        fclose(b))]

[test_worlds() : void ->
    let l := list(1)
    in (choice(), store(l,1,7), choice(), store(l,1,9),
        backtrack(), check_test(l[1] = 7, "inner world"),
        backtrack(), check_test(l[1] = 1, "outer world"))]

[test_temporary_lists() : void ->
    check_test(explode("abc","") = list("a","b","c"), "temporary lists"),
    check_test(list("a","b","c") = explode("abc",""), "temporary lists reversed")]

[test_date_parsing() : void ->
    check_test(make_date("2024-02-29T12:34:56+02:30") =
               make_date("2024-02-29T10:04:56+00:00"), "positive UTC offset"),
    check_test(make_date("2024-02-29 12:34:56-0230") =
               make_date("2024-02-29T15:04:56+00:00"), "negative UTC offset"),
    check_test(make_date("29/02/2024 12:34") =
               make_date("2024-02-29T12:34:00"), "date without seconds")]
