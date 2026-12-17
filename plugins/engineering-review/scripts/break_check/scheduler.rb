require_relative "classification"
require_relative "executor"

module BreakCheck
  # Drives its workers through the breaks, chunk by chunk: the chunk's green
  # baseline, then each break; then, on a server, one closing green run
  # over the test files of every caught it holds. Only a server's caught is
  # kept, once that closing run vouches for it. Its first NOT CAUGHT and
  # first doesn't compile rerun cold once the servers are gone, as spot
  # checks: the others stand when those agree, and rerun cold too when one
  # doesn't. A server lost mid-chunk is replaced, and the chunk goes on;
  # one that won't start, or dies twice in a row, leaves its worker cold
  # for the rest of the run. A cold answer is no death: it can't apply a
  # run faithfully, so what it touched reruns cold; nor is a server's red
  # or timed-out baseline, whose chunk reruns cold for its cold baseline to
  # judge.
  class Scheduler
    # A server's verdicts that stand once a cold rerun of the first of
    # their kind agrees with it.
    SPOT_CHECKED = %i[not_caught doesnt_compile].freeze

    # A server's answers that say nothing of the tests: it died, or it
    # can't take the run.
    NO_VERDICT = %i[died cold].freeze

    # Deaths in a row after which a worker runs cold.
    DEATHS_IN_A_ROW = 2

    # A caught break and what its ledger line keeps, as they were right
    # after its restore.
    Proof = Data.define(:outcome, :line, :hashes)

    # The breaks grouped by their test files, first seen first, each group
    # cut into chunks of at most ⌈breaks ÷ jobs⌉; the largest come first.
    def self.chunks(breaks, jobs)
      size = (breaks.size / jobs.to_f).ceil
      chunks = breaks.group_by(&:tests).values.flat_map { _1.each_slice(size).to_a }
      chunks.each_with_index.sort_by { |chunk, index| [-chunk.size, index] }.map(&:first)
    end

    # `make_cold` and `make_server` give a worker a new executor, not
    # started; `make_server` is nil when the run has no server.
    def initialize(profile:, workers:, ledger:, out:, make_cold:, make_server:)
      @profile = profile
      raise ArgumentError, "a Scheduler drives one worker, got #{workers.size}" unless workers.size == 1

      @worker = workers.first
      @ledger = ledger
      @out = out
      @make_cold = make_cold
      @make_server = make_server
    end

    # The outcomes, in the breaks order.
    def call(breaks)
      @outcomes = {}
      @cold_queue = []
      # The server's caught breaks, as Proofs, until its closing run.
      @held = []
      # The spot checks' breaks, each with the server's verdict on it, and
      # the server's verdicts that stand once those agree.
      @spot_checks = {}
      @standing = []
      @deaths = 0
      # Not started yet: a server starts at the first chunk that needs it.
      @worker.replace_executor(@make_server.call(@worker)) if @make_server
      # One worker: one chunk per set of tests.
      Scheduler.chunks(breaks, 1).each { run_chunk(_1) }
      close_held
      run_cold_queue
      breaks.map { @outcomes.fetch(_1) }
    end

    private

    # Only a server is ever not alive: the death checks run on servers
    # alone.
    def run_chunk(chunk)
      start_server unless @worker.executor.alive?
      @worker.executor.server? ? server_chunk(chunk) : cold_chunk(chunk)
    end

    # A server that can't start leaves its worker cold for the rest of the
    # run. A refusal and an interrupt go on up.
    def start_server
      @worker.executor.start
    rescue NotStarted, SystemCallError => error
      @out.puts "server didn't start (#{error.message}): running cold"
      go_cold
    end

    # Every verdict of a cold run is final.
    def cold_chunk(chunk)
      tests = chunk.first.tests
      baseline = @worker.run(tests, changed: [])
      refuse(tests, baseline) unless baseline.passed?
      chunk.each do |brk|
        outcome = swapped_verdict(brk)
        (outcome.result == :caught) ? keep(proof(brk, outcome)) : final(outcome)
      end
    end

    # A server lost mid-chunk is replaced: the break it died in and every
    # held proof go to the cold queue, and the breaks not yet run go on
    # after a fresh baseline.
    def server_chunk(chunk)
      tests = chunk.first.tests
      baseline = @worker.run(tests, changed: [])
      return server_died([], chunk) if baseline.status == :died
      # The server stays for the later chunks.
      return @cold_queue.concat(chunk) if baseline.status == :cold
      return red_baseline(chunk) unless baseline.passed?
      # Every request on this server comes after this green one.
      @deaths = 0
      chunk.each_with_index do |brk, index|
        outcome = swapped_verdict(brk)
        rest = chunk.drop(index + 1)
        return server_died([brk], rest) if outcome == :died

        judge(brk, outcome)
        # A request that timed out stopped its server.
        return replace_server([], rest) unless @worker.executor.alive?
      end
    end

    # A red or timed-out baseline on a server is no verdict on the tests:
    # the chunk's cold baseline gives it. No death: the server answered.
    # A red one may be a held break's leak, though: while the server
    # lives, the closing run tells, and the server that replaces a leaky
    # one runs the chunk again.
    def red_baseline(chunk)
      server = @worker.executor
      close_held if server.alive?
      return run_chunk(chunk) unless @worker.executor.equal?(server)

      replace_server(chunk, [])
    end

    # A server's caught is held, its Proof kept only once the closing run
    # passes; its cold reruns cold; its not caught and doesn't compile
    # wait on their spot check; every other verdict is final.
    def judge(brk, outcome)
      if outcome == :cold
        @cold_queue << brk
      elsif SPOT_CHECKED.include?(outcome.result)
        spot_check_or_stand(outcome)
      elsif outcome.result == :caught
        @held << proof(brk, outcome)
      else
        final(outcome)
      end
    end

    # The first of its kind in the run is its spot check, rerun cold; the
    # others stand on it.
    def spot_check_or_stand(outcome)
      if @spot_checks.value?(outcome.result)
        @standing << outcome
      else
        @spot_checks[outcome.brk] = outcome.result
        @cold_queue << outcome.brk
      end
    end

    # The cold queue runs once the servers are stopped, so no server's
    # state reaches its runs. Then the server's standing verdicts are
    # final, or, when a spot check disagreed, rerun cold as well.
    def run_cold_queue
      go_cold
      run_cold(@cold_queue)
      disagreement = @spot_checks.find { |brk, result| @outcomes.fetch(brk).result != result }
      return @standing.each { final(_1) } unless disagreement

      brk, result = disagreement
      @out.puts "rechecking the server's NOT CAUGHT and doesn't compile cold: " \
        "#{brk.name} is #{Outcome::LABELS.fetch(result)} on the server, #{@outcomes.fetch(brk).label} cold"
      run_cold(@standing.map(&:brk))
    end

    def run_cold(breaks) = Scheduler.chunks(breaks, 1).each { run_chunk(_1) }

    # A server's held proofs are kept only once a green run of every test
    # file they name passes after them: a red one means a break's state
    # leaked into the server, and a cold one can't vouch that it is back
    # where it started. With nothing held there is nothing to vouch for.
    def close_held
      return if @held.empty?

      closing = @worker.run(@held.flat_map { _1.outcome.brk.tests }.uniq, changed: [])
      if closing.passed?
        @held.each { keep(_1) }
        @held = []
      elsif closing.status == :died
        server_died([], [])
      else
        replace_server([], [])
      end
    end

    def server_died(breaks, rest)
      @deaths += 1
      replace_server(breaks, rest)
    end

    # The held proofs, which only this server's closing run could vouch
    # for, and `breaks` go to the cold queue. The server is replaced by one
    # that starts when the worker runs again, or after DEATHS_IN_A_ROW by
    # cold runs; then `rest`, the chunk's breaks not yet run, go on.
    def replace_server(breaks, rest)
      @cold_queue.concat(breaks_of(@held), breaks)
      @held = []
      if @deaths >= DEATHS_IN_A_ROW
        go_cold
      else
        @worker.replace_executor(@make_server.call(@worker))
      end
      run_chunk(rest) if rest.any?
    end

    def go_cold = @worker.replace_executor(@make_cold.call(@worker).start)

    def breaks_of(held) = held.map { _1.outcome.brk }

    def refuse(tests, run)
      names = Classification.names(@profile, run.output)
      detail = names.any? ? names.join("\n") : Classification.tail(run.output)
      raise Refused, "the tests are not green before their breaks (#{@worker.label}: #{tests.join(", ")}):\n#{detail}"
    end

    # The break's verdict, swapped in for its run alone.
    def swapped_verdict(brk)
      outcome = nil
      @worker.swap(brk) { outcome = verdict(brk) }
      outcome
    end

    # Taken right after the restore.
    def proof(brk, outcome) = Proof.new(outcome:, line: line(brk), hashes: @worker.hashes([brk.file, *brk.tests]))

    # The Outcome of the break's run, or the server's answer when it says
    # nothing of the tests (NO_VERDICT).
    def verdict(brk)
      outcome = attempt(brk)
      outcome = attempt(brk) if outcome == :infrastructure
      return outcome unless outcome == :infrastructure

      Outcome.new(brk:, result: :inconclusive, tests_failed: [], reason: "infrastructure failed twice")
    end

    def attempt(brk)
      run = @worker.run(brk.tests, changed: [brk.file])
      return run.status if NO_VERDICT.include?(run.status)

      Classification.call(@profile, brk, run)
    end

    def line(brk) = Breaks.occurrences(BreakCheck.read(File.join(@worker.root, brk.file)), brk.from).first

    def keep(proof)
      outcome = proof.outcome
      @ledger.record(outcome.brk, line: proof.line, tests_failed: outcome.tests_failed, profile: @profile.name, hashes: proof.hashes)
      final(outcome)
    end

    def final(outcome)
      @outcomes[outcome.brk] = outcome
      print_outcome(outcome)
    end

    def print_outcome(outcome)
      detail =
        case outcome.result
        when :caught then "  ← #{outcome.tests_failed.join(", ")}"
        when :inconclusive then "  (#{outcome.reason})"
        else ""
        end
      @out.puts "#{outcome.label}  #{outcome.brk.name}#{detail}"
    end
  end
end
