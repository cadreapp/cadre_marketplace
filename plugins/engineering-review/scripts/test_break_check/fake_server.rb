# A stand-in for a break-check test server, for the runner's tests: the
# protocol in contract.md, answered through fake_tests.rb's `FakeTests.run`.
# How it starts comes from .server_mode (absent: normal); each request acts
# on its own file names, then on `mode=<word>` in lib/*.ex as fake_tests.rb
# reads it.
require "json"
require_relative "fake_tests"

$stdout.sync = true
$stderr.sync = true

# A test, the kit or the CLI spawns every fake server: once that parent has
# been gone for the grace, a failed test or a broken stop left it, and it
# ends, whatever its mode. The grace outlasts any test's wait, so a test
# that kills a server's parent still sees whether the runner stopped it.
parent = Process.ppid
orphan_grace = Float(ENV.fetch("FAKE_SERVER_ORPHAN_GRACE", "120"))
Thread.new do
  sleep 0.2 while Process.ppid == parent
  sleep orphan_grace
  exit!(0)
end

start = File.exist?(".server_mode") ? File.read(".server_mode").strip : "normal"
# Another server of this tree still running, read before this one names
# itself in .server_pid: a server holding a partition's database refuses.
crowded = %w[exclusive exclusive_ignore_eof].include?(start) && FakeTests.server_state == "true"
File.write(".server_starts", "start\n", mode: "a")
File.write(".server_pid", Process.pid.to_s)

case start
when "never_ready" then sleep
when "exclusive", "exclusive_ignore_eof" then exit 3 if crowded
when "refuse"
  puts "Another mix test run is using this partition"
  sleep
when "infra"
  $stderr.print FakeTests::INFRASTRUCTURE
  sleep
when "exit" then exit 3
when "crash" then Process.kill("KILL", Process.pid)
# Ready, with its stdin closed: a request finds no reader.
when "close_stdin"
  # Ruby keeps fd 0 open on close: reopening it drops the pipe.
  $stdin.reopen(File::NULL)
  puts "@@break-check ready"
  sleep
# A line that is not UTF-8, then as normal.
when "bad_bytes_start" then $stdout.write("\xFF\n".b)
# Ready twice, then as normal.
when "ready_twice" then puts "@@break-check ready"
# Ready, then never reads a request.
when "deaf"
  puts "@@break-check ready"
  sleep
# Ready; answers a request as soon as its id is read, then reads the rest
# at 50 KB/s.
when "early_answer"
  puts "@@break-check ready"
  puts "@@break-check done #{$stdin.read(64)[/"id":"(\h+)"/, 1]} 0"
  loop do
    $stdin.read(1024) or sleep
    sleep 0.02
  end
# Ready; keeps every byte of its stdin in .stdin, and lives through the
# runner's TERM until its KILL.
when "record_stdin"
  trap("TERM", "IGNORE")
  puts "@@break-check ready"
  loop { File.write(".stdin", $stdin.readpartial(65_536), mode: "ab") }
# Ready, then reads its stdin at 50 KB/s and never answers.
when "slow_reader"
  puts "@@break-check ready"
  loop do
    $stdin.read(1024) or sleep
    sleep 0.02
  end
end

# EOF stops the server, even mid-request, unless it ignores EOF.
requests = Queue.new
Thread.new do
  $stdin.each_line { requests << JSON.parse(_1) }
  # A sleeping thread keeps the main one's wait for a request from reading
  # as a deadlock.
  # A server may take a while to end once its stdin is closed.
  sleep 1 if start == "slow_stop"
  %w[ignore_eof exclusive_ignore_eof].include?(start) ? sleep : exit!(0)
end

puts(start == "ready_crlf" ? "@@break-check ready\r" : "@@break-check ready")
exit 0 if start == "exit_after_ready"
# Exits right after ready, once: the next server starts as normal.
if start == "exit_after_ready_once"
  File.delete(".server_mode")
  exit 0
end
if start == "crash_after_ready"
  puts "** (EXIT) the server crashed"
  exit 5
end

def done(id, status) = puts("@@break-check done #{id} #{status}")

# Per mode, what a server prints before its own answer, and the mode whose
# FakeTests output and status it answers with.
SERVER_MODES = {"server_misses" => ["", "pass"], "crlf" => ["", "pass"], "ready_again" => ["@@break-check ready\n", "fail"],
                "leak" => ["", "fail"]}.freeze

leaked = false
broke = false
spoofed = false
loop do
  request = requests.pop
  id, tests, changed = request.values_at("id", "tests", "changed")
  # Each request, a break's or a green run's, in the order it came.
  File.write(".server_requests", changed.any? ? "break\n" : "green\n", mode: "a")
  File.write(".server_tests", "#{tests.join(",")}\n", mode: "a")
  broke ||= changed.any?
  # Dies at the first green run after a break, and leaves every server
  # after it exiting right after ready.
  if start == "dies_closing" && broke && changed.empty?
    File.write(".server_mode", "exit_after_ready")
    exit 4
  end
  # Answers a green run of more than one test file after a break, a
  # closing run over several sets, cold, or dies in it and leaves every
  # server after it exiting right after ready.
  union = broke && changed.empty? && tests.size > 1
  next done(id, "cold") if start == "cold_union" && union
  if start == "dies_union" && union
    File.write(".server_mode", "exit_after_ready")
    exit 4
  end
  # Never answers a spoof request that names changed files.
  next if start == "changed_unanswered" && changed.any? && tests.any? { _1.include?("spoof") }
  # Every request on a test file named cold_set is answered cold.
  next done(id, "cold") if tests.any? { _1.include?("cold_set") }
  # Every request on a test file named server_red fails, as a cold run of
  # it never does.
  if tests.any? { _1.include?("server_red") }
    print FakeTests::FAIL
    next done(id, 1)
  end

  if tests.any? { _1.include?("spoof") }
    puts "@@break-check done 00000000 0"
    next if start == "wrong_id"
    # Misses its own id on its first spoof request only.
    if start == "wrong_id_once" && !spoofed
      spoofed = true
      next
    end
  end
  next done(id, "cold") if changed.any? { _1.include?("cold_change") }

  sleep 30 if tests.any? { _1.include?("slow") }

  # A leak's state outlives its request: every later one fails.
  mode = leaked ? "fail" : FakeTests.mode
  leaked ||= mode == "leak"
  case mode
  when "server_compile"
    print FakeTests::COMPILE
    done(id, 1)
  when "cold" then done(id, "cold")
  when "die" then exit 4
  when "flood" then loop { puts "x" * 100 }
  # A process outside the group keeps writing to the output; the server dies.
  when "escape_flood"
    fork do
      Process.setsid
      File.write(".escaped_pid", Process.pid.to_s)
      loop do
        puts "x" * 100
        sleep 0.001
      end
    end
    sleep 0.05 until File.exist?(".escaped_pid")
    exit 4
  else
    before, answer_as = SERVER_MODES.fetch(mode, ["", mode])
    output, status = FakeTests.run(answer_as, tests)
    # A server may name its failures in another order than a cold run.
    output = output.lines.reverse.join if mode == "two_failures"
    print before, output
    mode == "crlf" ? print("@@break-check done #{id} #{status}\r\n") : done(id, status)
  end
end
