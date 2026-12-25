[run_all() : void ->
    test_collections(),
    test_strings(),
    test_date_parsing(),
    test_temporary_lists(),
    test_serialization(),
    test_worlds(),
    test_float_store(),
    test_backtracking(),
    printf("PASS runtime\n")]

[run_test(mode:string) : void ->
    if (mode = "runtime") run_all()
    else if (mode = "pressure") test_pressure()
    else if (mode = "short") test_short_pressure()
    else if (mode = "world") test_world_limit()
    else if (mode = "growth") test_world_growth()
    else if (mode = "eval-stack") test_eval_stack()
    else if (mode = "gc-stack") test_gc_stack(false)
    else if (mode = "gc-growth") test_gc_stack(true)
    else if (mode % {"loop","sleep","pipe","socket","wait"}) interrupt_test(mode)
    else error("Unknown test ~A", mode)]
