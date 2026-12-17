# A line per load, so a test can tell a server's run from cold runs.
if log = System.get_env("BREAK_FIXTURE_HELPER_LOG") do
  File.write!(log, "break_web\n", [:append])
end

# Mix passes a change in break_core on to break_web only in a compile a
# second later than break_web's last. A cold run that lasts a second keeps
# the next run's compile, after a break is put back, in a later second.
Process.sleep(1_000)

ExUnit.start()
