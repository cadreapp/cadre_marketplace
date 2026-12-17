# Every runner file is required here, before any break: a break in the
# runner's own code never loads into the running runner.
require "optparse"
require_relative "breaks"
require_relative "children"
require_relative "cold_executor"
require_relative "diff"
require_relative "executor"
require_relative "ledger"
require_relative "profile"
require_relative "run"
require_relative "server_executor"
require_relative "server_process"
require_relative "test_run"
require_relative "uncovered"
require_relative "workspace"

module BreakCheck
  module CLI
    COMMANDS = %i[breaks stale uncovered table].freeze

    BANNER = <<~TEXT
      Usage: ruby break_check.rb BREAKS.json [--partition N] [--cold] [--recheck]   break each branch, record what is caught
             ruby break_check.rb --stale [--replay [--partition N] [--cold]]   list stale proofs, or rerun them
             ruby break_check.rb --uncovered BASE                              changed lines since BASE with no fresh proof
             ruby break_check.rb --table [BASE]                                the fresh proofs as the PR's table: with BASE, only the change's since BASE
      Run from the repository root; profiles come from its .break-check.json.
      --profile NAME picks one other than its default; a replay uses each proof's own.
      --cold runs every break with the profile's command, even when it has a server.
      --recheck breaks each branch even when a fresh proof of its swap exists, so a test added since shows it catches the break.
    TEXT

    # Prints as it goes, so a run killed midway still shows its results.
    # Returns the exit code.
    def self.run(argv, out: $stdout)
      dispatch(parse(argv), out)
    rescue RestoreFailed => error
      out.puts "RESTORE FAILED: #{error.message}"
      3
    rescue Error, OptionParser::ParseError => error
      out.puts error.message
      2
    rescue StandardError => error
      out.puts "unexpected error: #{error.class}: #{error.message}"
      2
    end

    def self.parse(argv)
      options = {}
      rest = OptionParser.new(BANNER) do |parser|
        parser.on("--partition N", Integer, "the N that {partition} becomes in the profile's and its server's command and env; required to run tests with a profile that names {partition} in any of them") { options[:partition] = _1 }
        parser.on("--profile NAME", "picks a profile of .break-check.json other than its default") { options[:profile] = _1 }
        parser.on("--stale") { options[:stale] = true }
        parser.on("--replay") { options[:replay] = true }
        parser.on("--cold") { options[:cold] = true }
        parser.on("--recheck") { options[:recheck] = true }
        parser.on("--table [BASE]") do
          options[:table] = true
          options[:base] = _1
        end
        parser.on("--uncovered BASE") { options[:uncovered] = _1 }
      end.parse(argv)
      raise Usage, "one breaks file at a time" if rest.size > 1
      raise Usage, "--replay goes with --stale" if options[:replay] && !options[:stale]
      raise Usage, "--replay replays each proof with its own profile: leave out --profile" if options[:replay] && options[:profile]
      raise Usage, "--cold goes with a breaks file or --stale --replay" if options[:cold] && !(rest.first || options[:replay])
      raise Usage, "--recheck goes with a breaks file" if options[:recheck] && !rest.first

      options.merge(breaks: rest.first).tap do |parsed|
        raise Usage, "one command at a time" if COMMANDS.count { parsed[_1] } > 1
      end
    end

    # Every command reads .break-check.json first, so a run outside a
    # repository's root never reads as an all-clear.
    def self.dispatch(options, out)
      raise Usage, BANNER unless COMMANDS.any? { options[_1] }
      return replay(options[:partition], options[:cold], out) if options[:stale] && options[:replay]

      profile = Profiles.load(Dir.pwd, name: options[:profile], partition: options[:partition])
      ledger = Ledger.new(Dir.pwd)
      workspace = Workspace.new(Dir.pwd, out:)

      if options[:table]
        workspace.lock_and_recover { out.print ledger.table(table_rows(ledger, options[:base])) }
        0
      elsif options[:uncovered]
        uncovered = Uncovered.new(Dir.pwd, profile)
        workspace.lock_and_recover { print_uncovered(uncovered.call(options[:uncovered]), out) }
      elsif options[:stale]
        workspace.lock_and_recover { print_stale(ledger.stale, out) }
      else
        exit_code(Run.new(profile:, out:, cold: options[:cold], recheck: options[:recheck]).call(Breaks.load(options[:breaks])))
      end
    end

    # Gone proofs are named first and dropped only once the replay has run,
    # so a replay that cannot run loses nothing. Their branches show up
    # again in --uncovered. Each proof replays with the profile that made
    # it, or the default when it names none; `cold` as Run takes it.
    def self.replay(partition, cold, out)
      profiles, default = Profiles.load_all(Dir.pwd, partition:)
      ledger = Ledger.new(Dir.pwd)
      workspace = Workspace.new(Dir.pwd, out:)
      stale = workspace.lock_and_recover { ledger.stale }
      stale[:gone].each { out.puts "gone #{_1["file"]}:#{_1["line"]} #{_1["name"]}" }
      groups = by_profile(stale[:replayable], profiles, default)
      outcomes = PartitionClaims.claim(Dir.pwd, groups.keys.filter_map(&:partition)) do
        groups.flat_map { |profile, entries| Run.new(profile:, out:, partitions: [], cold:).call(entries.map { Ledger.to_break(_1) }) }
      end
      return exit_code(outcomes) if stale[:gone].empty?

      workspace.lock_and_recover { ledger.drop(stale[:gone]) }
      out.puts "#{stale[:gone].size} gone #{(stale[:gone].size == 1) ? "proof" : "proofs"} dropped"
      1
    end

    # The proofs grouped by the profile that replays them. A profile the
    # file no longer has, or one missing its --partition, stops the replay
    # before anything runs.
    def self.by_profile(entries, profiles, default)
      groups = entries.group_by { _1.fetch("profile", default) }
      problems = groups.reject { |name, _| profiles.key?(name) }.flat_map do |name, lost|
        lost.map do
          "#{_1["name"]}: its proof names profile #{name}, which #{Profiles::SETTINGS} does not have; " \
            "break it again from a breaks file with --profile, and the new proof replaces it"
        end
      end
      raise Usage, problems.join("\n") if problems.any?

      groups.transform_keys { profiles.fetch(_1) }.tap do |by|
        # Building each command's argv refuses a missing --partition before
        # any profile runs.
        by.each_key { _1.command.call([]) }
      end
    end

    # Every fresh proof, or with a base only those that belong to the
    # change since it.
    def self.table_rows(ledger, base) = base ? ledger.belonging(Diff.since(Dir.pwd, base)) : ledger.fresh_entries

    def self.print_uncovered(lines, out)
      lines.each { out.puts "#{_1[:file]}:#{_1[:line]} | #{_1[:text]}" }
      out.puts "#{lines.size} changed lines have no fresh proof"
      lines.empty? ? 0 : 1
    end

    def self.print_stale(stale, out)
      stale.each { |kind, entries| entries.each { out.puts "#{kind} #{_1["file"]}:#{_1["line"]} #{_1["name"]}" } }
      count = stale.values.sum(&:size)
      out.puts "#{count} stale"
      count.zero? ? 0 : 1
    end

    def self.exit_code(outcomes) = outcomes.all? { _1.result == :caught } ? 0 : 1
  end
end
