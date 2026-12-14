require_relative "test_helper"

# The app runs while a request compiles, and the modules the request
# recompiles are absent meanwhile. A process of the app's supervision tree
# that falls then, as one calling an absent module does, is a death: a cold
# run, which compiles before the app starts, never meets it.
class ProcessesTest < Minitest::Test
  include ExunitHelper

  MIX_TEST = {"MIX_ENV" => "test"}.freeze
  SLOW_TICK = "lib/break_fixture/slow_tick.ex".freeze

  # The Ticker calls SlowTick every 20 ms, and SlowTick's module body sleeps
  # 500 ms: a compile of it leaves it absent long enough for the Ticker to
  # call it and fall. Its supervisor, :ticks, restarts it without falling
  # itself, so only a walk below the app's supervisor finds the Ticker gone.
  def test_an_app_process_that_dies_during_the_compile_is_a_death
    fresh_copy do |root|
      compile(root) { add_ticking_app(root) }
      worker = server(root)
      brk = BreakCheck::Break.new(name: "slow tick grows", file: SLOW_TICK,
        from: "def value, do: 1", to: "def value, do: 2", tests: ["test/slow_tick_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :died, run.status, run.output
      assert_includes run.output, "[:ticks, BreakFixture.Ticker] died during the compile"
      refute_includes run.output, "Running ExUnit"
    end
  end

  # SlowTick is absent for its sleep, then the compile fails on the call after it.
  def test_an_app_process_that_dies_during_a_failed_compile_is_a_death
    fresh_copy do |root|
      compile(root) { add_ticking_app(root) }
      worker = server(root)
      brk = BreakCheck::Break.new(name: "slow tick fails", file: SLOW_TICK,
        from: "def value, do: 1", to: "BreakFixture.Nope.call()", tests: ["test/slow_tick_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :died, run.status, run.output
      assert_includes run.output, "[:ticks, BreakFixture.Ticker] died during the compile"
    end
  end

  # SlowTick is absent for its sleep, then its file defines a module mix
  # didn't build from it, which stops the compile for cold.
  def test_an_app_process_that_dies_during_a_compile_stopped_for_cold_is_a_death
    fresh_copy do |root|
      compile(root) { add_ticking_app(root) }
      worker = server(root)
      brk = BreakCheck::Break.new(name: "slow tick adds a module", file: SLOW_TICK,
        from: "def value, do: 1", to: "def value, do: 1\n  defmodule Extra, do: def(x, do: 1)", tests: ["test/slow_tick_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :died, run.status, run.output
      assert_includes run.output, "[:ticks, BreakFixture.Ticker] died during the compile"
      refute_includes run.output, "defines other modules than mix built"
    end
  end

  def test_an_app_with_no_supervisor_tree_is_served
    worker = server(compiled_copy)
    brk = fixture_break("platforms drop vercel", file: "breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal cold.result, served.result, served.reason
    assert_equal cold.tests_failed, served.tests_failed
  end

  private

  def add_ticking_app(root)
    mix = File.join(root, "mix.exs")
    File.write(mix, File.read(mix).sub("[extra_applications: [:logger]]", "[mod: {BreakFixture.App, []}, extra_applications: [:logger]]"))
    File.write(File.join(root, "lib/break_fixture/app.ex"), <<~EX)
      defmodule BreakFixture.App do
        use Application

        @impl true
        def start(_type, _args) do
          ticks = %{
            id: :ticks,
            type: :supervisor,
            start: {Supervisor, :start_link, [[BreakFixture.Ticker], [strategy: :one_for_one, max_restarts: 1000]]}
          }

          Supervisor.start_link([ticks], strategy: :one_for_one)
        end
      end
    EX
    File.write(File.join(root, "lib/break_fixture/ticker.ex"), <<~EX)
      defmodule BreakFixture.Ticker do
        use GenServer

        def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

        @impl true
        def init(_opts) do
          Process.send_after(self(), :tick, 20)
          {:ok, nil}
        end

        @impl true
        def handle_info(:tick, state) do
          BreakFixture.SlowTick.value()
          Process.send_after(self(), :tick, 20)
          {:noreply, state}
        end
      end
    EX
    File.write(File.join(root, SLOW_TICK), <<~EX)
      defmodule BreakFixture.SlowTick do
        Process.sleep(500)

        def value, do: 1
      end
    EX
    File.write(File.join(root, "test/slow_tick_test.exs"), <<~EXS)
      defmodule BreakFixture.SlowTickTest do
        use ExUnit.Case, async: true

        test "value is one", do: assert(BreakFixture.SlowTick.value() == 1)
      end
    EXS
  end

  # Compiles the copy after the block's edit, in a later second than its
  # last compile, so mix sees the edit.
  def compile(root)
    ExunitHelper.settle(root)
    yield
    output, status = run_capped(%w[mix compile], chdir: root, env: MIX_TEST, timeout: 120)
    ExunitHelper.touched(root)
    assert_predicate status, :success?, output
  end
end
