# break_umbrella

An umbrella of three Mix apps with no dependencies: the fixture of the ExUnit
break-check server's umbrella tests. `break_web` reads `break_core` at compile
time and at runtime, and `break_admin`, which depends on `break_web` only,
reads `break_core` at compile time: a break in `break_core` can be caught by
another app's tests only.

This file is the change the server must answer `cold` for: it is no source
the server compiles.
