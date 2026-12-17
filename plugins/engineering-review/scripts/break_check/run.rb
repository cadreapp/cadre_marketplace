require_relative "breaks"
require_relative "children"
require_relative "cold_executor"
require_relative "ledger"
require_relative "partition_claims"
require_relative "profile"
require_relative "scheduler"
require_relative "server_executor"
require_relative "tree_worker"
require_relative "workspace"

module BreakCheck
  # Checks the breaks, skips those with a fresh proof, hands the rest to a
  # scheduler and sums the outcomes up.
  class Run
    # `partitions` are the ones this run claims; a caller that already
    # holds them (a replay of several profiles) passes none. `cold` runs
    # every break with the profile's command, server or not. `recheck`
    # runs every break, a fresh proof of its swap or not.
    def initialize(profile:, out: $stdout, children: Children.new(Dir.pwd), partitions: [profile.partition].compact, cold: false, recheck: false)
      @out = out
      @root = Dir.pwd
      @workspace = Workspace.new(@root, out:)
      @ledger = Ledger.new(@root)
      @children = children
      @profile = profile
      @workers = [TreeWorker.new(root: @root, executor: cold_executor(@root).start, workspace: @workspace)]
      @partitions = partitions
      @recheck = recheck
      make_server = !cold && profile.server && ->(worker) { ServerExecutor.new(profile:, root: worker.root, children:) }
      @scheduler = Scheduler.new(profile:, workers: @workers, ledger: @ledger, out:,
        make_cold: ->(worker) { cold_executor(worker.root) }, make_server:)
    end

    def call(breaks)
      with_traps do
        @workspace.lock_and_recover(recovery: -> { @workers.flat_map(&:prepare) }) do
          problems = Breaks.problems(breaks, root: @root) + @ledger.name_conflicts(breaks)
          raise Refused, problems.join("\n") if problems.any?

          outcomes = outcomes(breaks)
          summary(outcomes)
          outcomes
        ensure
          # A backstop for any group an executor left: stopped while the lock
          # is still held.
          @children.stop_all
        end
      end
    end

    private

    # Proven breaks print first, before any test runs; the rest go to the
    # scheduler. The outcomes come back in the breaks order.
    def outcomes(breaks)
      skipped = @recheck ? {} : @ledger.proofs(breaks).to_h { |brk, proof| [brk, proven(brk, proof)] }
      ran = scheduled(breaks - skipped.keys).to_h { |outcome| [outcome.brk, outcome] }
      breaks.map { |brk| skipped.fetch(brk) { ran.fetch(brk) } }
    end

    # The breaks' outcomes, run under the run's partitions; with no break
    # left to run, none is claimed.
    def scheduled(breaks)
      return [] if breaks.empty?

      PartitionClaims.claim(@root, @partitions) do
        @scheduler.call(breaks)
      ensure
        # Every server stops while its partition is still claimed.
        @workers.each(&:close)
      end
    end

    def cold_executor(root) = ColdExecutor.new(profile: @profile, root:, children: @children)

    def proven(brk, proof)
      @out.puts "proven  #{brk.name}  (fresh in the ledger)"
      Outcome.new(brk:, result: :caught, tests_failed: proof["tests_failed"], reason: nil)
    end

    # A handler only raises: a trap context can't stop and reap the test
    # run, so the ensure on the way out does.
    def with_traps
      previous = %w[INT TERM].to_h do |signal|
        [signal, trap(signal) { raise SignalException, signal }]
      end
      yield
    ensure
      previous&.each { |signal, handler| trap(signal, handler) }
    end

    def summary(outcomes)
      counts = Outcome::LABELS.keys.to_h { |result| [result, outcomes.count { _1.result == result }] }
      @out.puts "#{counts[:caught]} caught, #{counts[:not_caught]} not caught, " \
        "#{counts[:doesnt_compile]} doesn't compile, #{counts[:inconclusive]} inconclusive"
    end
  end
end
