# skip_fixture

A Mix project with no dependencies: the fixture of `skip_test.rb`, which
compares the ExUnit server, once it has learned what each file's compile
runs, with cold runs.

Each folder under `lib/skip_fixture/` is one case: a `Source` the break
changes, and a `Reader` (or `Host`) in mix's recompile plan when it does.
Each reader prints a line while it compiles, so a test sees whether the
server compiled it or skipped it.
