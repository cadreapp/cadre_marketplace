require "digest"
require "fileutils"
require "json"
require_relative "breaks"

module BreakCheck
  # The proof: one line per caught break, written only by the runner, with
  # the hashes that tell a later step whether the proof still holds.
  class Ledger
    def initialize(root)
      @root = root
      @path = File.join(root, ".breaks", "ledger.jsonl")
      @snapshots = File.join(root, ".breaks", "snapshots")
    end

    def self.to_break(entry)
      Break.new(name: entry["name"], file: entry["file"], from: entry["from"], to: entry["to"],
        tests: test_files(entry))
    end

    # The test files a proof ran: every hashed file but its source.
    def self.test_files(entry) = entry["hashes"].keys - [entry["file"]]

    def entries
      return [] unless File.file?(@path)

      BreakCheck.read(@path).lines(chomp: true).reject(&:empty?).map { JSON.parse(_1) }
    end

    # `hashes` are the files as the caller holds them; without, the files here.
    def record(brk, line:, tests_failed:, profile:, hashes: nil)
      entry = {
        "name" => brk.name, "file" => brk.file, "line" => line, "from" => brk.from, "to" => brk.to,
        "tests_failed" => tests_failed, "hashes" => hashes || BreakCheck.file_hashes(@root, [brk.file, *brk.tests]), "profile" => profile
      }
      kept = entries.reject { same_swap?(_1, brk) || (same_name?(_1, brk) && !fresh?(_1)) }
      snapshot(entry)
      write(kept + [entry])
    end

    # A name is a branch's identity in its file, so a new break may take
    # a name only from a proof that is not fresh, whose new proof then
    # replaces it.
    def name_conflicts(breaks)
      all = entries
      breaks.filter_map do |brk|
        next unless all.any? { same_name?(_1, brk) && !same_swap?(_1, brk) && fresh?(_1) }

        "#{brk.name}: a proof in #{brk.file} already has this name"
      end
    end

    # Replayable proofs rerun from the ledger as they are; gone ones need a
    # new break: their `from` moved, or one of their test files is gone.
    def stale
      stale_entries = entries.reject { fresh?(_1) }
      replayable, gone = stale_entries.partition { once?(_1) && tests_exist?(_1) }
      {replayable:, gone:}
    end

    def drop(dropped)
      write(entries - dropped)
    end

    def fresh_entries = entries.select { fresh?(_1) }

    # The lines a fresh proof's `from` covers in its file now.
    def span(entry)
      start = Breaks.occurrences(BreakCheck.read(File.join(@root, entry["file"])), entry["from"]).first
      start..(start + entry["from"].count("\n"))
    end

    # Each break that has a fresh proof of its exact swap, with that proof:
    # the ledger read and hashed once, however many breaks.
    def proofs(breaks)
      fresh = fresh_entries
      breaks.filter_map { |brk| (entry = fresh.find { same_swap?(_1, brk) }) && [brk, entry] }.to_h
    end

    # The fresh proofs whose `from` spans a line `change` touches in their
    # file: one it adds or changes, or one just above or below a deletion.
    def belonging(change)
      touched = change.touched
      fresh_entries.select { |entry| span(entry).any? { touched.include?([entry["file"], _1]) } }
    end

    def table(proofs = fresh_entries)
      rows = proofs.map do |entry|
        swap = "#{code(entry["from"])} → #{code(entry["to"])}"
        "| #{entry["file"]}:#{entry["line"]} | #{swap} | #{cell(entry["tests_failed"].join(", "))} |"
      end
      <<~MARKDOWN
        <details><summary>Break checks (#{proofs.size})</summary>

        | Branch | Swap | Caught by |
        |---|---|---|
        #{rows.join("\n")}

        </details>
      MARKDOWN
    end

    private

    # Fresh: the source file as it was, and each test file as it was or with
    # lines added only, every line it had still there, in order: adding a
    # test leaves the test that caught the break as it was.
    def fresh?(entry)
      now = BreakCheck.file_hashes(@root, entry["hashes"].keys)
      entry["hashes"].all? do |path, hash|
        now[path] == hash || (path != entry["file"] && only_gained_lines?(path, hash))
      end && once?(entry)
    end

    def only_gained_lines?(path, hash)
      copy = File.join(@snapshots, hash)
      current = File.join(@root, path)
      return false unless File.file?(copy) && File.file?(current)

      lines = BreakCheck.read(current).lines(chomp: true)
      position = 0
      BreakCheck.read(copy).lines(chomp: true).all? do |line|
        position += 1 until position == lines.size || lines[position] == line
        (position += 1) <= lines.size
      end
    end

    # A copy of each test file as the proof ran it, named by its hash, so a
    # later change can be read as lines added only. A file that differs here
    # from the hash it was proven with gets no copy.
    def snapshot(entry)
      FileUtils.mkdir_p(@snapshots)
      Ledger.test_files(entry).each do |path|
        hash = entry["hashes"][path]
        next unless BreakCheck.file_hashes(@root, [path])[path] == hash

        FileUtils.cp(File.join(@root, path), File.join(@snapshots, hash))
      end
    end

    # A copy goes once no proof holds its hash.
    def prune(all)
      return unless File.directory?(@snapshots)

      (Dir.children(@snapshots) - all.flat_map { _1["hashes"].values }).each { File.delete(File.join(@snapshots, _1)) }
    end

    def same_swap?(entry, brk) = entry["file"] == brk.file && entry["from"] == brk.from && entry["to"] == brk.to

    def same_name?(entry, brk) = entry["file"] == brk.file && entry["name"] == brk.name

    def tests_exist?(entry) = Ledger.test_files(entry).all? { File.file?(File.join(@root, _1)) }

    def once?(entry)
      path = File.join(@root, entry["file"])
      File.file?(path) && Breaks.occurrences(BreakCheck.read(path), entry["from"]).size == 1
    end

    # A fence longer than any run of backticks inside, padded with the one
    # space on each side that Markdown strips, so a backtick at either end
    # stays code.
    def code(text)
      return "`#{cell(text)}`" unless text.include?("`")

      fence = "`" * (text.scan(/`+/).map(&:size).max + 1)
      "#{fence} #{cell(text)} #{fence}"
    end

    def cell(text) = text.gsub("|", "\\|").gsub("\n", "⏎")

    def write(all)
      FileUtils.mkdir_p(File.dirname(@path))
      temp = "#{@path}.tmp"
      File.write(temp, all.map { JSON.generate(_1) + "\n" }.join)
      File.rename(temp, @path)
      prune(all)
    end
  end
end
