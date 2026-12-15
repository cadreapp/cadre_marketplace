require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

SCRIPT = File.expand_path("../script/next_release.rb", __dir__)

class NextReleaseTest < Minitest::Test
  def setup = @dir = Dir.mktmpdir
  def teardown = FileUtils.remove_entry(@dir)

  def marketplace(plugins)
    FileUtils.mkdir_p(File.join(@dir, ".claude-plugin"))
    File.write(File.join(@dir, ".claude-plugin", "marketplace.json"), JSON.generate({ "name" => "cadre", "plugins" => plugins }))
  end

  def run_script(*args, tags: "")
    Open3.capture3("ruby", SCRIPT, *args, stdin_data: tags, chdir: @dir)
  end

  def release(date, tags: "")
    out, err, status = run_script(date, tags: tags)
    assert status.success?, err
    tag, title, *notes = out.force_encoding("UTF-8").lines(chomp: true)
    [tag, title, notes.join("\n")]
  end

  def test_the_first_release_of_a_day_is_numbered_one
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }])
    assert_equal "2026.12.16.1", release("2026-12-16", tags: "2026.12.15.1\n2026.12.15.2\n").first
  end

  def test_a_later_release_the_same_day_takes_the_next_number
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }])
    assert_equal "2026.12.15.3", release("2026-12-15", tags: "2026.12.15.2\n2026.12.15.1\n").first
  end

  def test_numbers_count_past_nine
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }])
    tags = (1..10).map { |n| "2026.12.15.#{n}" }.join("\n")
    assert_equal "2026.12.15.11", release("2026-12-15", tags: tags).first
  end

  def test_tags_of_another_shape_are_not_counted
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }])
    tags = "v1.0.0\n2026.12.15.2\n2026.12.15\n2026.12.15.x\nx2026.12.15.4\n2026.12.15.5b\n2026x12x15.6\n"
    assert_equal "2026.12.15.3", release("2026-12-15", tags: tags).first
  end

  def test_the_title_names_each_plugin_version_and_the_notes_name_every_plugin
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }, { "name" => "engineering-review", "version" => "0.27.2" },
                 { "name" => "security-audit", "source" => { "source" => "github", "repo" => "cloudflare/security-audit-skill",
                                                             "sha" => "c1c8a8c1471069fb0e188eeaff69b8e8db6564a8" } }])
    tag, title, notes = release("2026-12-15")
    assert_equal "2026.12.15.1", tag
    assert_equal "2026.12.15.1: cadre 0.43.0 · engineering-review 0.27.2", title
    assert_equal "- cadre 0.43.0\n- engineering-review 0.27.2\n- security-audit, pinned to cloudflare/security-audit-skill@c1c8a8c", notes
  end

  def test_a_date_of_another_shape_is_refused
    marketplace([{ "name" => "cadre", "version" => "0.43.0" }])
    ["15-12-2026", "2026-12-5", "x2026-12-15", "2026-12-15x", ""].each do |date|
      out, err, status = run_script(*[date].reject(&:empty?))
      assert_equal 2, status.exitstatus, date
      assert_empty out
      assert_equal "Usage: git tag --list | ruby script/next_release.rb <YYYY-MM-DD>\n", err
    end
  end
end
