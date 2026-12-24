[notify_interrupt() : void -> printf("USR1\n"), flush(stdout)]

[ready_interrupt() : void -> printf("READY\n"), flush(stdout)]

[interrupt_test(mode:string) : void ->
 signal(SIGUSR1, notify_interrupt),
 signal(SIGINT, SIG_DFL),
 let l := list(1), code := 0
 in (choice(), store(l,1,7),
     try (if (mode = "loop")
             (ready_interrupt(), while true (let x := list(1,2,3) in x[1]))
          else if (mode = "sleep") (ready_interrupt(), sleep(1500))
          else if (mode = "pipe")
             let (a,b) := Core/pipe!() in (ready_interrupt(), fread(a,1))
          else if (mode = "socket")
             let (a,b) := socketpair() in (ready_interrupt(), fread(a,1))
          else if (mode = "wait")
             (if forker?()
                 (ready_interrupt(), waitpid(forked()))
              else (sleep(1500), exit(0))))
     catch system_error code := (exception!() as system_error).mClaire/index,
     check_test(code = 34, "SIGINT / system_error 34"),
     check_test(l[1] = 7, "value before backtrack"),
     printf("INT\n"), flush(stdout),
     backtrack(), check_test(l[1] = 1, "value after backtrack"),
     if (mode = "wait") waitpid(forked()),
     printf("PASS ~A\n", mode), flush(stdout))]
