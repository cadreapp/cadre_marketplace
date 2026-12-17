# A line per load, so a test can tell a server's run from cold runs.
if log = System.get_env("BREAK_FIXTURE_HELPER_LOG") do
  File.write!(log, "break_admin\n", [:append])
end

# As break_web's: mix passes a change in another app on to break_admin
# only in a compile a second later than break_admin's last.
Process.sleep(1_000)

ExUnit.start()
