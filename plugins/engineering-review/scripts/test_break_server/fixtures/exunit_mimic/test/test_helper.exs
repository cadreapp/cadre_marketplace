# A line per load, so a test can tell a server's run from cold runs.
if log = System.get_env("BREAK_FIXTURE_HELPER_LOG") do
  File.write!(log, "loaded\n", [:append])
end

Mimic.copy(MimicFixture.Clock)
ExUnit.start()
