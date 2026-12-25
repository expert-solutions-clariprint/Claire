ClaireTests :: module(
    part_of = claire,
    uses = list(Core, Serialize, Language, Reader),
    source = ".",
    made_of = list("checks", "runtime", "backtracking", "pressure", "stacks", "interrupt", "suite"))

// Avoid loading the extra scenarios before READY in timed signal tests.
(if (getenv("CLAIRE_RELIABILITY") = "1")
    ClaireTests.made_of :add "reliability")
