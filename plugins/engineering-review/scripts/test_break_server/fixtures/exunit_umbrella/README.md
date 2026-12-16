# break_umbrella

An umbrella of two Mix apps with no dependencies: the fixture of the ExUnit
break-check server's umbrella tests. `break_web` reads `break_core` at compile
time and at runtime, so a break in `break_core` can be caught by `break_web`'s
tests only.

This file is the change the server must answer `cold` for: it is no source
the server compiles.
