require_relative "test_helper"

# The fixture itself, run cold: no server test leans on a break that cold
# does not catch, or on a verdict cold does not give.
class FixtureTest < Minitest::Test
  include ExunitHelper

  UNRUN = %w[test/spoof_test.exs test/slow_test.exs].freeze

  # file => [profile, {break name => [result, failing tests]}]
  VERDICTS = {
    "breaks.json" => ["exunit", {
      "add adds one" => [:caught, ["test add sums → total (BreakFixture.CalcTest)"]],
      "zero is positive" => [:not_caught, []],
      "add loses its parenthesis" => [:doesnt_compile, []],
      "platforms drop vercel" => [:caught, ["test choices lists every platform (BreakFixture.SetupTest)"]]
    }],
    "more_breaks.json" => ["exunit", {
      "twice becomes thrice" => [:doesnt_compile, []],
      "counter starts at ten" => [:caught, ["test a new tally counts from zero (BreakFixture.TallyTest)"]],
      "greeting grows" => [:caught, ["test greets (BreakFixture.GreetingTest)"]],
      "sample grows" => [:caught, ["test sample is three (BreakFixture.FixturesTest)"]],
      "left sides grow" => [:caught, ["test both sides are two (BreakFixture.PairTest)"]],
      "platforms drop vercel for the report" => [:caught, ["test the report lists every platform (BreakFixture.ReportTest)"]],
      "counter starts at ten for the census" => [:caught, ["test the census view counts from zero (BreakFixture.CensusTest)"]],
      "platforms drop vercel for the snapshot" => [:caught, ["test the snapshot lists every platform (BreakFixture.SnapshotTest)"]],
      "motto grows" => [:caught, ["test the banner shouts the motto (BreakFixture.MottoTest)"]],
      "platforms drop vercel for the mirror" => [:caught, ["test the mirror lists every platform (BreakFixture.MirrorTest)"]],
      "base value grows" => [:caught, ["test every cycle module takes the base value (BreakFixture.CycleTest)"]],
      "source label changes" => [:caught, ["test the keeper shouts the source's label (BreakFixture.ExportsTest)"]],
      "source gains a function" => [:not_caught, []],
      "source gains a field" => [:caught, ["test a source holds a count only (BreakFixture.ExportsTest)"]],
      # Elixir 1.20 finds Keeper's unknown `count:` key as it type checks,
      # which the profile's compile_error doesn't read.
      "source count becomes total" => [:inconclusive, []],
      "chain a gains a field" => [:caught, ["test chain b holds chain a's fields (BreakFixture.ExportChainTest)"]]
    }],
    "cold_breaks.json" => ["exunit", {
      "shared helper grows" => [:caught, ["test the shared helper gives three (BreakFixture.UsesSharedTest)"]]
    }],
    "strict_breaks.json" => ["exunit_strict", {
      "double drops m" => [:doesnt_compile, []],
      "add renamed" => [:doesnt_compile, []],
      "area grows" => [:caught, ["test area multiplies the sides (BreakFixture.ShapeTest)"]]
    }],
    "extra_breaks.json" => ["exunit", {
      "extra module" => [:caught, ["test no extra module (BreakFixture.ExtraTest)"]],
      "fast branch" => [:not_caught, []]
    }]
  }.freeze

  def test_the_fixture_is_green_cold
    tests = Dir.chdir(FIXTURE) { Dir["test/*_test.exs"].sort - UNRUN }

    run = cold_green(tests)

    assert_equal :passed, run.status, run.output
  end

  def test_each_break_gives_its_cold_verdict
    VERDICTS.each do |file, (profile, expected)|
      got = expected.keys.to_h do |name|
        outcome = cold(fixture_break(name, file:), profile:)
        [name, [outcome.result, outcome.tests_failed]]
      end

      assert_equal expected, got, file
    end
  end

  def test_a_renamed_function_warns_in_its_untouched_caller
    run = cold_broken_run(fixture_break("add renamed", file: "strict_breaks.json"), profile: "exunit_strict")

    assert_includes run.output, "BreakFixture.Calc.add/2 is undefined"
    assert_includes run.output, "lib/break_fixture/user.ex"
  end

  def test_double_drops_m_passes_without_the_flag
    outcome = cold(fixture_break("double drops m", file: "strict_breaks.json"))

    assert_equal :not_caught, outcome.result
  end
end
