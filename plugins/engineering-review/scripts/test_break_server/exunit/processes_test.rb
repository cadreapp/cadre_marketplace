require_relative "test_helper"

# The app runs while a request compiles, and the modules the request
# recompiles are absent meanwhile. A process of the app's supervision tree
# that falls then, as one calling an absent module does, is a death: a cold
# run, which compiles before the app starts, never meets it.
class ProcessesTest < Minitest::Test
  include ExunitHelper

  SLOW_TICK = "lib/break_fixture/slow_tick.ex".freeze

  # The Ticker calls SlowTick every 20 ms, and SlowTick's module body sleeps
  # 500 ms: a compile of it leaves it absent long enough for the Ticker to
  # call it and fall. Its supervisor, :ticks, restarts it without falling
  # itself, so only a walk below the app's supervisor finds the Ticker gone.
  # The server's shadow lives under its TMPDIR, and goes with its death.
  def test_an_app_process_that_dies_during_the_compile_is_a_death
    fresh_copy do |root|
      compile(root) { add_ticking_app(root) }
      tmp = Dir.mktmpdir("exunit_tmp")
      worker = server(root, env: {"TMPDIR" => tmp})
      brk = BreakCheck::Break.new(name: "slow tick grows", file: SLOW_TICK,
        from: "def value, do: 1", to: "def value, do: 2", tests: ["test/slow_tick_test.exs"])
      shadows = shadows(tmp)

      run = broken_run(worker, brk)

      assert_equal :died, run.status, run.output
      assert_includes run.output, "[:ticks, BreakFixture.Ticker] died during the compile"
      refute_includes run.output, "Running ExUnit"
      assert_equal 1, shadows.size, "no shadow under #{tmp} while the server ran"
      assert_empty shadows(tmp)
    ensure
      FileUtils.rm_rf(tmp) if tmp
    end
  end

  # :mute says it is a supervisor and never answers which_children. The
  # walk gives up on it well before the request's 60 s. A request that
  # compiles nothing walks no process, so it is served.
  def test_a_supervisor_that_does_not_answer_is_a_death_once_a_request_compiles
    fresh_copy do |root|
      compile(root) { add_mute_app(root) }
      worker = server(root)
      green = green(worker, ["test/calc_test.exs"])
      assert_equal :passed, green.status, green.output
      started = BreakCheck.clock

      run = broken_run(worker, fixture_break("add adds one", file: "breaks.json"))

      assert_equal :died, run.status, run.output
      assert_includes run.output, "the supervisor at [:mute] did not answer which_children"
      assert_operator BreakCheck.clock - started, :<, 30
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

  # The app attaches SlowTick.handle/4 to the event the Ticker emits every
  # 20 ms. While SlowTick is absent the handler raises, and :telemetry
  # detaches it for good; the Ticker lives on. The fixture has no deps, so
  # src/telemetry.erl stands in for the library, with its contract, and the
  # app starts a :telemetry application for it.
  def test_a_telemetry_handler_detached_during_the_compile_is_a_death
    fresh_copy do |root|
      compile(root) do
        add_ticking_app(root, tick: ":telemetry.execute([:fixture, :tick], %{}, %{})",
          start: <<~START)
            :ok = :application.load({:application, :telemetry, [description: ~c"stand-in", vsn: ~c"0.0.0", modules: [:telemetry], registered: [], applications: [:kernel, :stdlib]]})
            :ok = Application.start(:telemetry)
            :ok = :telemetry.attach("slow tick", [:fixture, :tick], &BreakFixture.SlowTick.handle/4, nil)
          START
        add_telemetry_stand_in(root)
      end
      worker = server(root)
      brk = BreakCheck::Break.new(name: "slow tick grows", file: SLOW_TICK,
        from: "def value, do: 1", to: "def value, do: 2", tests: ["test/slow_tick_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :died, run.status, run.output
      assert_includes run.output, %(telemetry handler "slow tick" detached during the compile)
      refute_includes run.output, "died during the compile"
      refute_includes run.output, "Running ExUnit"
    end
  end

  # A :telemetry module whose application isn't started has no handler
  # table: the library's list_handlers/1 raises then, as this stand-in's
  # does. No handler can be attached, so the request is served.
  def test_a_telemetry_module_whose_app_is_not_started_is_served
    fresh_copy do |root|
      compile(root) { add_unstarted_telemetry_stand_in(root) }
      worker = server(root)
      brk = fixture_break("platforms drop vercel", file: "breaks.json")

      served = verdict(worker, brk, "exunit")
      cold = cold(brk)

      assert_equal :caught, cold.result, cold.reason
      assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    end
  end

  # A transient child that ended normally stays in its supervisor's list
  # with no pid: there is no process of its to watch.
  def test_a_child_that_ended_and_has_no_pid_is_served
    fresh_copy do |root|
      compile(root) do
        write_app(root, "[%{id: :done, start: {Task, :start_link, [fn -> :ok end]}, restart: :transient}]")
      end
      worker = server(root)
      brk = fixture_break("platforms drop vercel", file: "breaks.json")

      served = verdict(worker, brk, "exunit")
      cold = cold(brk)

      assert_equal :caught, cold.result, cold.reason
      assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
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

  def shadows(tmp) = Dir.children(tmp).grep(/\Abreak_server_\d+\z/)

  # The app's start: `start` runs first, then the app's supervisor starts
  # with `children`.
  def write_app(root, children, start: "")
    mix = File.join(root, "mix.exs")
    File.write(mix, File.read(mix).sub("[extra_applications: [:logger]]", "[mod: {BreakFixture.App, []}, extra_applications: [:logger]]"))
    File.write(File.join(root, "lib/break_fixture/app.ex"), <<~EX)
      defmodule BreakFixture.App do
        use Application

        @impl true
        def start(_type, _args) do
          #{start}
          Supervisor.start_link(#{children.chomp}, strategy: :one_for_one)
        end
      end
    EX
  end

  def add_mute_app(root)
    write_app(root, "[%{id: :mute, type: :supervisor, start: {BreakFixture.Mute, :start_link, []}}]")
    File.write(File.join(root, "lib/break_fixture/mute.ex"), <<~EX)
      defmodule BreakFixture.Mute do
        use GenServer

        def start_link, do: GenServer.start_link(__MODULE__, nil)

        @impl true
        def init(nil), do: {:ok, nil}

        @impl true
        def handle_call(_request, _from, state), do: {:noreply, state}
      end
    EX
  end

  # The Ticker runs `tick` every 20 ms; `start` runs as the app starts.
  def add_ticking_app(root, tick: "BreakFixture.SlowTick.value()", start: "")
    write_app(root, <<~CHILDREN, start:)
      [
        %{
          id: :ticks,
          type: :supervisor,
          start: {Supervisor, :start_link, [[BreakFixture.Ticker], [strategy: :one_for_one, max_restarts: 1000]]}
        }
      ]
    CHILDREN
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
          #{tick}
          Process.send_after(self(), :tick, 20)
          {:noreply, state}
        end
      end
    EX
    File.write(File.join(root, SLOW_TICK), <<~EX)
      defmodule BreakFixture.SlowTick do
        Process.sleep(500)

        def value, do: 1

        def handle(_event, _measurements, _metadata, _config), do: :ok
      end
    EX
    File.write(File.join(root, "test/slow_tick_test.exs"), <<~EXS)
      defmodule BreakFixture.SlowTickTest do
        use ExUnit.Case, async: true

        test "value is one", do: assert(BreakFixture.SlowTick.value() == 1)
      end
    EXS
  end

  # The telemetry library's handler table, as far as the server reads it: a
  # handler that raises is detached, and list_handlers/1 gives maps with
  # an id.
  def add_telemetry_stand_in(root)
    FileUtils.mkdir_p(File.join(root, "src"))
    File.write(File.join(root, "src/telemetry.erl"), <<~'ERL')
      -module(telemetry).
      -export([attach/4, list_handlers/1, execute/3]).

      attach(Id, Event, Function, Config) ->
          persistent_term:put({?MODULE, Id}, {Event, Function, Config}).

      list_handlers([]) ->
          [#{id => Id, event_name => Event, function => Function, config => Config}
           || {{?MODULE, Id}, {Event, Function, Config}} <- persistent_term:get()].

      execute(Event, Measurements, Metadata) ->
          [try Function(Event, Measurements, Metadata, Config)
           catch _:_ -> persistent_term:erase({?MODULE, Id})
           end
           || {{?MODULE, Id}, {E, Function, Config}} <- persistent_term:get(), E =:= Event],
          ok.
    ERL
  end

  # The library's list_handlers/1 reads the table its started application
  # owns.
  def add_unstarted_telemetry_stand_in(root)
    FileUtils.mkdir_p(File.join(root, "src"))
    File.write(File.join(root, "src/telemetry.erl"), <<~'ERL')
      -module(telemetry).
      -export([list_handlers/1]).

      list_handlers([]) -> ets:tab2list(telemetry_handler_table).
    ERL
  end
end
