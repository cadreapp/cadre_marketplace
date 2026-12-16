# mimic_fixture

A Mix project whose test helper copies a module with Mimic: the fixture of
the ExUnit break-check server's Mimic tests. `MimicFixture.Clock` is copied;
`test/afternoon_test.exs` stubs it, `test/morning_test.exs` doesn't.
