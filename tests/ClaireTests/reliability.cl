gc_node <: ephemeral_object(node_id:integer, links:list)

[cycle_root(n:integer) : gc_node ->
    let x := gc_node(node_id = n, links = list<any>()),
        y := gc_node(node_id = n + 1, links = list<any>())
    in (x.links :add y, x.links :add list(y), y.links :add x, x)]

[check_cycle(x:gc_node, n:integer) : void ->
    let y := (x.links[1] as gc_node)
    in (check_test(x.node_id = n & y.node_id = n + 1, "cycle contents"),
        check_test(identical?(x,y.links[1]), "cycle root"),
        check_test(identical?(y,x.links[2][1]), "shared node"))]

[test_gc_cycles(rounds:integer) : void ->
    let roots := list(cycle_root(0))
    in (for i in (1 .. rounds)
            (choice(), store(roots,1,cycle_root(i)),
             gc(), check_cycle(roots[1],i),
             gc(), check_cycle(roots[1],i),
             backtrack(), gc(), check_cycle(roots[1],0)))]

[test_nested_errors() : integer ->
    let depth := world?(), state := list(1), caught := 0
    in (for i in (1 .. 3)
            (choice(), store(state,1,2),
             try (choice(), store(state,1,3),
                  try error("inner")
                  catch general_error
                      (if ((exception!() as general_error).mClaire/cause = "inner") caught :+ 1,
                       backtrack(), gc(),
                       if (state[1] = 2) error("outer")))
             catch general_error
                 (if ((exception!() as general_error).mClaire/cause = "outer") caught :+ 10,
                  backtrack()),
             check_test(world?() = depth & state[1] = 1, "nested rollback"),
             check_test(caught = 11 * i, "exception in handler")),
        choice(), store(state,1,4), commit(),
        check_test(state[1] = 4 & world?() = depth, "post-error commit"),
        caught)]

// Keep a separate stack of scalar snapshots, never updated with store().
[random_worlds(seed:integer, steps:integer, trace?:boolean) : integer ->
    let s := branch_state(), l := list(0), a := make_array(1,float,0.0),
        saved := make_list(12,0), base := world?(), d := 0, expected := 0,
        rng := seed, digest := 0
    in (write_branch(s,l,a,0),
        for i in (1 .. steps)
            (rng := (rng * 48271) mod 2147483647,
             let op := rng mod 10
             in (if (op <= 2 & d < 12)
                     (d :+ 1, saved[d] := expected, choice())
                 else if (op = 3 & d > 0) (commit(), d :- 1)
                 else if (op = 4 & d > 0)
                     (backtrack(), expected := saved[d], d :- 1)
                 else if (op = 5 & d > 0)
                     (try error("discard")
                      catch general_error
                          (backtrack(), expected := saved[d], d :- 1))
                 else (expected := i, write_branch(s,l,a,i)),
                 if (i mod 1024 = 0) gc(),
                 try (check_test(world?() = base + d, "depth"),
                      check_branch(s,l,a,expected))
                 catch general_error error("seed ~A step ~A op ~A",seed,i,op),
                 digest := (digest * 31 + s.branch_count + d) mod 1000003,
                 if trace? printf("STEP ~A ~A ~A ~A\n",i,world?() - base,l[1],s.branch_ref.branch_id))),
        while (d > 0)
            (backtrack(), expected := saved[d], d :- 1,
             check_branch(s,l,a,expected)),
        check_test(world?() = base, "random world cleanup"),
        digest)]

[reliability(trace?:boolean) : void ->
    let seed := integer!(getenv("CLAIRE_TEST_SEED")),
        steps := integer!(getenv("CLAIRE_TEST_STEPS"))
    in (test_gc_cycles((if trace? 2 else 32)),
        let caught := test_nested_errors(), digest := random_worlds(seed,steps,trace?)
        in printf("RESULT ~A ~A ~A\n",caught,digest,world?()),
        printf("PASS reliability\n"))]
