// Use a real lambda frame instead of exhausting the native C++ call stack.
[test_eval_stack() : void ->
    let f := (read("lambda[(x:integer), x + 1]") as lambda), size := f.dimension
    in (for i in (1 .. 2)
            let code := 0
            in (f.dimension := 7800,
                check_test(funcall(f,41) = 42, "large evaluation frame"),
                f.dimension := 7900,
                try funcall(f,41)
                catch system_error code := (exception!() as system_error).mClaire/index,
                check_test(code = 24, "evaluation stack overflow"),
                f.dimension := size,
                check_test(funcall(f,41) = 42, "evaluation stack recovery")),
        printf("PASS eval-stack\n"))]

// Only the compiled module can access the kernel's protection primitives.
// Repeat a single root so heap exhaustion cannot mask a stack failure.
[push_test_roots(n:integer) : void ->
    externC("{ GC_BIND; for (CL_INT k = 0; k < n; ++k) GC_PUSH(CTRUE); GC_UNBIND; }")]

[reserve_test_roots(n:integer) : void ->
    externC("{ GC_RESERVE(n); GC__ANY(CTRUE,n); GC_UNBIND; }")]

[test_gc_stack(grow:boolean) : void ->
    let keep := list(42)
    in (check_test(externC("ClAlloc->maxGC",integer) = 20000, "initial GC stack"),
        for i in (1 .. 2)
            let code := 0
            in (try (if grow reserve_test_roots(45000) else push_test_roots(21000))
                catch system_error code := (exception!() as system_error).mClaire/index,
                check_test(code = (if grow 0 else 27), "GC protection capacity"),
                if grow
                    (check_test(externC("ClAlloc->maxGC",integer) = 80000, "two GC expansions"),
                     push_test_roots(45000))
                else (code := 0,
                      try reserve_test_roots(21000)
                      catch system_error code := (exception!() as system_error).mClaire/index,
                      check_test(code = 27, "GC reserve overflow")),
                push_test_roots(19000),
                reserve_test_roots(19000),
                gc(),
                check_test(keep[1] = 42, "GC stack recovery")),
        printf("PASS gc-stack\n"))]
