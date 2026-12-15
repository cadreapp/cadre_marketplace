#!/usr/bin/env ruby
# Prints the marketplace's next release for a day: its tag on the first line,
# its title on the second, its notes after.
#
#   git tag --list | ruby script/next_release.rb <YYYY-MM-DD>
#
# The tag is the day and a number, 2026.12.15.1: the day's first release is 1,
# and each later one takes the highest number among the tags on stdin plus one.
# The title names each plugin's version in .claude-plugin/marketplace.json; the
# notes name every plugin, a plugin with no version by the commit it is pinned to.
# A date of another shape prints the usage and exits 2.

require "json"

USAGE = "Usage: git tag --list | ruby script/next_release.rb <YYYY-MM-DD>".freeze
MARKETPLACE = ".claude-plugin/marketplace.json".freeze

def stop
  warn USAGE
  exit 2
end

def next_tag(day, tags)
  numbers = tags.filter_map { |tag| tag[/\A#{Regexp.escape(day)}\.(\d+)\z/, 1]&.to_i }
  "#{day}.#{numbers.max.to_i + 1}"
end

def note(plugin)
  return "- #{plugin["name"]} #{plugin["version"]}" if plugin["version"]

  source = plugin.fetch("source")
  "- #{plugin["name"]}, pinned to #{source["repo"]}@#{source["sha"][0, 7]}"
end

date = ARGV.fetch(0) { stop }
stop unless date.match?(/\A\d{4}-\d{2}-\d{2}\z/)

plugins = JSON.parse(File.read(MARKETPLACE, encoding: "UTF-8")).fetch("plugins")
tag = next_tag(date.tr("-", "."), $stdin.read.split)
versions = plugins.select { |plugin| plugin["version"] }.map { |plugin| "#{plugin["name"]} #{plugin["version"]}" }

puts tag, "#{tag}: #{versions.join(" · ")}", plugins.map { |plugin| note(plugin) }
