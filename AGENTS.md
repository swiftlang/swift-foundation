# Rules for contributions to this repository

* New development happens on the `main` branch first, not `release` branches.
* Do not manually wrap comments or code at 80 characters (or any other arbitrary limit).
* Keep tests as focused as possible on the issue. Do not use internal/private functions if possible - the test should be verifying the public interface of the library.
* Keep tests fast and independent. Swift Testing runs tests in parallel, so a test must not depend on global state that another test changes; if it has to, mark the suite `.serialized`.
* Do not use `@Test(arguments:)`. Swift Testing reports each argument as its own test case, and the result bundle holds a record of about 8 KB for each case, so a test with thousands of arguments makes a result bundle of tens of megabytes and makes the processing of the results in CI slow. Write one test with a `for` loop over the arguments, and put the argument in the message of every `#expect` and `#require` so that a failure names the value. Inside the loop use `guard ... else { Issue.record("\(argument)"); continue }` instead of `try #require`, so that one bad argument does not skip the rest.
* Prefer boundary and edge-case inputs to exhaustive sweeps or long random or stress loops. A race test should stop after an iteration count or a short time budget, not run for a fixed number of seconds.
* A test that runs work on several tasks to check thread safety should split a fixed amount of work across the tasks, not repeat all of it on each task. Keep the total small enough for slow devices and sanitizer builds; a `.timeLimit` also counts the time a task waits for a thread.
* Do not assert on the total contents of a process-wide cache or registry; other tests can use it at the same time. Use names unique to the test and check only those.
* Do not measure performance in tests. Add a benchmark in `Benchmarks/` instead.
* Wait for a condition, not for a fixed time (do not `sleep` to let something happen).
* Each exit test (`#expect(processExitsWith:)`) starts a new process, which is slow. Use exit tests only for preconditions and fatal errors, with one for each distinct case.
* Do not write comments about how something "used to be" before your change. Focus comments on explanations of things which are not obvious from the code. If the comment does not add real value to a human reader, delete it. History is available in source control.
