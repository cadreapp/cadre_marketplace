require_relative "test_helper"

# The server on an umbrella, from its root: each app's tests in that app's
# folder, after the apps they depend on, as the umbrella's `mix test` runs them.
class UmbrellaTest < Minitest::Test
  include ExunitHelper

  CORE_TEST = "apps/break_core/test/word_test.exs".freeze
  WEB_TEST = "apps/break_web/test/checkout_test.exs".freeze

  def fixture = UMBRELLA

  # break name => [result, failing tests], per breaks file and profile.
  VERDICTS = {
    ["breaks.json", "exunit"] => {
      "total adds one" => [:caught, ["test bill adds the tax (BreakWeb.CheckoutTest)"]],
      "currency changes" => [:not_caught, []],
      "total loses its parenthesis" => [:doesnt_compile, []],
      "shop renamed" => [:caught, ["test heading names the shop (BreakWeb.CheckoutTest)"]],
      "tagline changes" => [:caught, ["test the tagline is fresh (BreakWeb.CheckoutTest)"]],
      "shop renamed for the admin" => [:caught, ["test the title names the shop (BreakAdmin.BannerTest)"]],
      "word grows" => [:caught, ["test the word is read from the app's priv (BreakCore.WordTest)"]]
    },
    ["strict_breaks.json", "exunit_strict"] => {
      "total renamed" => [:doesnt_compile, []],
      "total adds one, strictly" => [:caught, ["test bill adds the tax (BreakWeb.CheckoutTest)"]]
    }
  }.freeze

  def test_the_fixture_gives_each_break_its_cold_verdict
    VERDICTS.each do |(file, profile), expected|
      got = expected.keys.to_h do |name|
        outcome = cold(fixture_break(name, file:), profile:)
        [name, [outcome.result, outcome.tests_failed]]
      end

      assert_equal expected, got, file
    end
  end

  # The web app's tests read priv/banner.txt and Mix.Project from their own
  # folder; break_core runs first, as it does cold, though named last.
  def test_it_runs_each_apps_tests_in_its_own_folder_in_mixs_order
    run = green(server(compiled_copy), [WEB_TEST, CORE_TEST])

    assert_equal :passed, run.status, run.output
    results = run.output.scan(/^Result: .*$/)
    assert_equal ["Result: 1 passed", "Result: 5 passed"], results, run.output
    assert_equal cold_green([WEB_TEST, CORE_TEST]).output.scan(/^Result: .*$/), results
  end

  # BreakCore.Stamp asks for a recompile from any folder but its app's.
  def test_it_asks_a_module_whether_to_recompile_from_its_apps_folder
    run = green(server(compiled_copy), [CORE_TEST])

    assert_equal :passed, run.status, run.output
    refute_includes run.output, "asks mix to recompile it"
  end

  def test_an_app_with_none_of_the_tests_runs_none
    run = green(server(compiled_copy), [WEB_TEST])

    assert_equal :passed, run.status, run.output
    assert_equal ["Result: 5 passed"], run.output.scan(/^Result: .*$/), run.output
  end

  # break_web's checkout.ex reads label.ex at compile time, so it would
  # compile in a later cycle.
  def test_a_compile_error_in_one_app_compiles_no_later_app
    fresh_copy do |root|
      worker = server(root)
      label = File.join(root, "apps/break_core/lib/break_core/label.ex")
      File.write(label, File.read(label).sub("defmacro shop_name, do:", "defmacro shop_name, do"))

      run = worker.run([WEB_TEST], changed: ["apps/break_core/lib/break_core/label.ex"])

      assert_equal :failed, run.status, run.output
      assert_includes run.output, "== Compilation error in file lib/break_core/label.ex =="
      refute_includes run.output, "checkout.ex"
    end
  end

  def test_a_failure_in_one_app_still_runs_the_next
    fresh_copy do |root|
      write_test(root, "apps/break_core/test/red_test.exs", "assert 1 == 2")

      run = green(server(root), ["apps/break_core/test/red_test.exs", WEB_TEST])

      assert_equal :failed, run.status, run.output
      assert_equal ["Result: 0/1 passed", "Result: 5 passed"], run.output.scan(/^Result: .*$/), run.output
      assert_includes run.output, "     apps/break_core/test/red_test.exs:4\n"
    end
  end

  # As mix compiles each app with its own options: break_core's own flag
  # fails a warning in break_core, not one in break_web.
  def test_an_apps_own_warnings_as_errors_fails_its_warnings_only
    fresh_copy do |root|
      core = File.join(root, "apps/break_core/mix.exs")
      File.write(core, File.read(core).sub("deps: []", "deps: [],\n      elixirc_options: [warnings_as_errors: true]"))
      output, status = run_capped(%w[mix compile], chdir: root, env: {"MIX_ENV" => "test"}, timeout: 120)
      assert_predicate status, :success?, output
      worker = server(root)

      web = swapped(root, "apps/break_web/lib/break_web/checkout.ex", "def heading, do:", "def heading(unused \\\\ 1), do:") do
        worker.run([WEB_TEST], changed: ["apps/break_web/lib/break_web/checkout.ex"])
      end
      core = swapped(root, "apps/break_core/lib/break_core/price.ex", "def currency, do:", "def currency(unused \\\\ 1), do:") do
        worker.run([WEB_TEST], changed: ["apps/break_core/lib/break_core/price.ex"])
      end

      assert_equal :passed, web.status, web.output
      assert_includes web.output, 'variable "unused" is unused'
      assert_equal :failed, core.status, core.output
      assert_includes core.output, "Compilation failed due to warnings while using the --warnings-as-errors option"
    end
  end

  def test_a_test_file_that_does_not_compile_stops_the_apps_after_it
    fresh_copy do |root|
      write_test(root, "apps/break_core/test/broken_test.exs", "assert (1 ==")
      tests = ["apps/break_core/test/broken_test.exs", WEB_TEST]

      run = green(server(root), tests)
      cold_run = cold_green(tests, root:)

      assert_equal :failed, run.status, run.output
      assert_equal :failed, cold_run.status, cold_run.output
      assert_empty cold_run.output.scan(/^Result: .*$/), cold_run.output
      assert_empty run.output.scan(/^Result: .*$/), run.output
    end
  end

  def test_a_test_outside_every_app_is_answered_cold
    run = green(server(compiled_copy), ["test/root_test.exs"])

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "test/root_test.exs is in no app of the umbrella"
  end

  def test_strict_breaks_match_cold_through_the_server
    worker = server(compiled_copy, profile: "exunit_strict")

    got = VERDICTS[["strict_breaks.json", "exunit_strict"]].keys.to_h do |name|
      outcome = verdict(worker, fixture_break(name, file: "strict_breaks.json"), "exunit_strict")
      [name, [outcome.result, outcome.tests_failed]]
    end

    assert_equal VERDICTS[["strict_breaks.json", "exunit_strict"]], got
  end

  private

  # The block's result with `from` swapped for `to` in the copy's `path`,
  # put back after.
  def swapped(root, path, from, to)
    file = File.join(root, path)
    original = File.read(file)
    File.write(file, original.sub(from) { to })
    yield
  ensure
    File.write(file, original) if original
  end

  def write_test(root, path, body)
    File.write(File.join(root, path), <<~EXS)
      defmodule BreakCore.WrittenTest do
        use ExUnit.Case, async: true

        test "written by the test" do
          #{body}
        end
      end
    EXS
  end
end
