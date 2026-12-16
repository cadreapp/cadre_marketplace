# The ExUnit break-check server: `mix run <path>/exunit.exs
# [--warnings-as-errors]`, from a project's root in MIX_ENV=test. It speaks
# the protocol in skills/break-check/contract.md: `@@break-check ready` once
# started, then one JSON request per stdin line, each answered by
# `@@break-check done <id> <status>`. Once its arguments and the compile
# manifest are checked, EOF on stdin ends it at any moment.

defmodule BreakServer.Stdin do
  @moduledoc false

  # Sends each stdin line to `main` as `{:request, line}`. The end of stdin,
  # EOF or a read error, halts the VM whatever `main` is doing, so a server
  # whose runner is gone never lingers. Linked: a watcher that dies ends
  # `main` too, rather than leave it waiting on a stdin nobody reads.
  def watch(main), do: spawn_link(fn -> read(main) end)

  defp read(main) do
    case IO.read(:stdio, :line) do
      line when is_binary(line) ->
        send(main, {:request, line})
        read(main)

      _end_of_stdin ->
        BreakServer.Shadow.remove()
        System.halt(0)
    end
  end
end

defmodule BreakServer.Shadow do
  @moduledoc false

  @doc """
  Makes this server's shadow of the app's folder in `_build`, under the
  system's tmp folder: an `ebin` that holds only the app's `.app` file,
  and a link to each of the folder's other entries, such as `priv`. With
  the shadow `ebin` in the real one's place on the code path, no beam of
  the app's loads, while the app's name, so its `priv_dir` and `app_dir`,
  still resolves. Returns the shadow `ebin`.
  """
  def make(app, ebin) do
    folder = Path.join(root(), Atom.to_string(app))
    real_folder = Path.dirname(ebin)
    app_file = "#{app}.app"
    File.rm_rf!(root())
    File.mkdir_p!(request_ebin())
    File.mkdir_p!(Path.join(folder, "ebin"))
    File.ln_s!(Path.join(ebin, app_file), Path.join([folder, "ebin", app_file]))

    for entry <- File.ls!(real_folder),
        entry != "ebin",
        do: File.ln_s!(Path.join(real_folder, entry), Path.join(folder, entry))

    Path.join(folder, "ebin")
  end

  @doc """
  The folder that holds, while a request's tests run, the beam of each
  module the request compiled, as a cold run's compile writes them to the
  app's `ebin`.
  """
  def request_ebin, do: Path.join(root(), "request_ebin")

  @doc "Writes `binary`, the beam of `module`, to the request's ebin."
  def keep_beam(module, binary),
    do: File.write!(Path.join(request_ebin(), "#{module}.beam"), binary)

  @doc "Empties the request's ebin."
  def drop_beams do
    File.rm_rf!(request_ebin())
    File.mkdir_p!(request_ebin())
  end

  @doc "Removes this server's shadow, if it made one."
  def remove, do: File.rm_rf(root())

  defp root, do: Path.join(System.tmp_dir!(), "break_server_#{System.pid()}")
end

defmodule BreakServer.Manifest do
  @moduledoc false

  @version 35

  @doc """
  Reads mix's compile manifest at `path`: each source file's modules, its
  compile, export and runtime references, its external resources, and the
  compile and runtime warnings mix stored for it; for each external
  resource, the source files that read it; and, from each module's record,
  its export digest (`exports`) and its kind (`kinds`: `:module`,
  `:protocol` or `{:impl, protocol}`); the modules whose record says they
  define `__mix_recompile__?/0` (`recompile`), sorted; and the
  `infer_signatures` option mix compiled with, from its deps config (the
  manifest's eighth element). A shape this server doesn't know is an error
  naming the running Elixir version.
  """
  def load(path) do
    manifest = path |> File.read!() |> :erlang.binary_to_term()

    if known_shape?(manifest) do
      sources = Map.new(elem(manifest, 2), fn {file, record} -> {file, source(record)} end)
      modules = elem(manifest, 1)

      {:ok,
       %{
         sources: sources,
         externals: externals(sources),
         infer_signatures: elem(manifest, 7).infer_signatures,
         exports: Map.new(modules, fn {module, record} -> {module, module_export(record)} end),
         kinds: Map.new(modules, fn {module, record} -> {module, module_kind(record)} end),
         recompile: for({module, record} <- Enum.sort(modules), recompile?(record), do: module)
       }}
    else
      {:error, "unknown compile manifest shape on Elixir #{System.version()}"}
    end
  end

  defp known_shape?({@version, modules, records, _, _, _, _, %{infer_signatures: _}, _, _, _})
       when is_map(modules) and is_map(records) do
    Enum.all?(Map.values(modules), &match?({:module, _, _, _, _, _}, &1)) and
      Enum.all?(Map.values(records), &match?({:source, _, _, _, _, _, _, _, _, _, _, _}, &1))
  end

  defp known_shape?(_manifest), do: false

  # Mix's module record: kind, sources, export, recompile?, timestamp
  # (mix/compilers/elixir.ex line 13).
  defp module_export({:module, _kind, _sources, export, _recompile?, _timestamp}), do: export

  defp module_kind({:module, kind, _sources, _export, _recompile?, _timestamp}), do: kind

  defp recompile?({:module, _kind, _sources, _export, recompile?, _timestamp}), do: recompile?

  defp source(
         {:source, _size, _mtime, _digest, compile, export, runtime, _env, external,
          compile_warnings, runtime_warnings, modules}
       ) do
    %{
      modules: modules,
      compile: compile,
      export: export,
      runtime: runtime,
      external: Enum.map(external, fn {path, _stat, _digest} -> path end),
      compile_warnings: compile_warnings,
      runtime_warnings: runtime_warnings
    }
  end

  defp externals(sources) do
    for {file, %{external: external}} <- sources, path <- external, reduce: %{} do
      acc -> Map.update(acc, path, [file], &[file | &1])
    end
  end
end

defmodule BreakServer.Plan do
  @moduledoc false

  @doc """
  `{:ok, files}`: the source files mix's first cycle compiles for a
  request's `changed` paths, the changed ones first. A manifest source is
  changed itself, an external resource changes the sources that read it.
  With the changed files, to a fixed point, every file that defines a
  module and whose compile references name a stale module compiles. A
  stale module is one a file that compiles defines, or one whose file's
  runtime references name a stale module. Export references wait for the
  export cycles (`export_cycle/3`).

  `{:cold, reason}`, as only a cold run can say what the change does, for a
  path that is no source and no external resource, or as `refusal/3` says.
  """
  def files(%{sources: sources, externals: externals} = manifest, changed, replaced) do
    touched = Map.new(changed, &{&1, sources_touched(&1, sources, externals)})

    case Enum.find(changed, &(touched[&1] == [])) do
      nil ->
        changed |> Enum.flat_map(&touched[&1]) |> Enum.uniq() |> first_cycle(manifest, replaced)

      path ->
        {:cold, "#{path} is not a source mix compiles"}
    end
  end

  @doc """
  The files an export cycle compiles once the files of `compiled` have:
  every other file whose export references name one of `stale_exports`,
  with its compile dependents as `files/3` finds them, sorted.
  """
  def export_cycle(manifest, compiled, stale_exports) do
    cycle = %{compile: MapSet.new(), stale: MapSet.new(), stale_exports: stale_exports}

    manifest
    |> stale_entries(cycle, compiled)
    |> Enum.sort()
  end

  @doc """
  `{:cold, reason}` when one of `files` defines a module of `replaced`, one
  the server can't put back as it was at its start, or a protocol, whose
  consolidation a request can't redo; `:ok` otherwise. An implementation is
  served.
  """
  def refusal(%{sources: sources, kinds: kinds}, files, replaced) do
    Enum.find_value(files, :ok, fn file ->
      Enum.find_value(sources[file].modules, &refused(&1, file, kinds, replaced))
    end)
  end

  defp refused(module, file, kinds, replaced) do
    cond do
      MapSet.member?(replaced, module) ->
        {:cold, "#{inspect(module)} was not loaded from its beam at start"}

      kinds[module] == :protocol ->
        {:cold, "#{file} defines a protocol"}

      true ->
        nil
    end
  end

  @doc """
  `{:cold, reason}` when a file of `defined`, each compiled file with the
  modules it defined, defines other modules than the manifest says mix
  built from it: a module added, one gone, one another source also defines
  (mix's duplicate-module check, mix/compilers/elixir.ex lines 1356-1362,
  and the consolidation path, lines 187-192, which a cold run takes with
  them); `:ok` otherwise.
  """
  def module_changes(%{sources: sources}, defined) do
    defined
    |> Enum.sort()
    |> Enum.find_value(:ok, fn {file, modules} ->
      built = MapSet.new(sources[file].modules)
      added = modules |> MapSet.difference(built) |> Enum.sort()
      gone = built |> MapSet.difference(modules) |> Enum.sort()
      changed(file, added, gone)
    end)
  end

  defp changed(_file, [], []), do: nil

  defp changed(file, added, gone) do
    {:cold,
     "#{file} defines other modules than mix built: #{inspect(added)} added, #{inspect(gone)} gone"}
  end

  @doc "The modules the manifest says `files` define."
  def modules(%{sources: sources}, files),
    do: for(file <- files, module <- sources[file].modules, do: module)

  @doc """
  The modules mix checks again, without recompiling them, once `compiled`
  are compiled: those of each file whose export or runtime references name
  one of `compiled`, but `compiled` themselves (mix/compilers/elixir.ex
  lines 1245-1246).
  """
  def checked_again(%{sources: sources}, compiled) do
    compiled = MapSet.new(compiled)

    for {_file, source} <- sources,
        checked_again?(source, compiled),
        module <- source.modules,
        not MapSet.member?(compiled, module),
        do: module
  end

  @doc """
  The warnings mix stored for the files a compile leaves alone, which it
  prints again after each compile: every file's but those of `files`, the
  files compiled, and without the runtime ones of a file checked again,
  which that check prints anew (mix/compilers/elixir.ex line 1251).
  """
  def stored_warnings(%{sources: sources}, files, compiled) do
    compiled = MapSet.new(compiled)

    for {_file, source} <- Map.drop(sources, files),
        warning <- source.compile_warnings ++ stored_runtime_warnings(source, compiled),
        do: warning
  end

  defp stored_runtime_warnings(source, compiled) do
    if checked_again?(source, compiled), do: [], else: source.runtime_warnings
  end

  defp checked_again?(source, compiled),
    do: names_any?(source.export, compiled) or names_any?(source.runtime, compiled)

  defp sources_touched(path, sources, externals) do
    itself = if Map.has_key?(sources, path), do: [path], else: []
    itself ++ Map.get(externals, path, [])
  end

  # Mix starts its compile with no stale export, so no export reference
  # counts in the first cycle (mix/compilers/elixir.ex line 165, with no
  # dependency and no source removed).
  defp first_cycle(changed, manifest, replaced) do
    cycle = %{
      compile: MapSet.new(changed),
      stale: MapSet.new(modules(manifest, changed)),
      stale_exports: MapSet.new()
    }

    readers = manifest |> stale_entries(cycle, MapSet.new()) |> MapSet.difference(cycle.compile)
    files = changed ++ Enum.sort(readers)

    with :ok <- refusal(manifest, files, replaced), do: {:ok, files}
  end

  # Mix's remove_stale_entries and remove_stale_entry (mix/compilers/
  # elixir.ex lines 595-641), per file rather than per module, over the
  # files not in `compiled`: a file compiles when its compile references
  # name a stale module, or its export references a stale export, and its
  # modules go stale; a file whose runtime references name a stale module
  # only makes its modules stale. Mix walks module records, so a file that
  # defines none compiles only when it changed itself. To a fixed point;
  # the files to compile.
  defp stale_entries(%{sources: sources} = manifest, cycle, compiled) do
    next =
      sources
      |> Map.drop(Enum.to_list(compiled))
      |> Enum.reduce(cycle, &stale_entry/2)

    if MapSet.size(next.compile) == MapSet.size(cycle.compile) and
         MapSet.size(next.stale) == MapSet.size(cycle.stale),
       do: next.compile,
       else: stale_entries(manifest, next, compiled)
  end

  defp stale_entry({_file, %{modules: []}}, cycle), do: cycle

  defp stale_entry({file, source}, cycle) do
    cond do
      names_any?(source.compile, cycle.stale) or names_any?(source.export, cycle.stale_exports) ->
        %{
          cycle
          | compile: MapSet.put(cycle.compile, file),
            stale: Enum.into(source.modules, cycle.stale)
        }

      names_any?(source.runtime, cycle.stale) ->
        %{cycle | stale: Enum.into(source.modules, cycle.stale)}

      true ->
        cycle
    end
  end

  defp names_any?(references, modules), do: Enum.any?(references, &MapSet.member?(modules, &1))
end

defmodule BreakServer.Restore do
  @moduledoc false

  @doc """
  Puts each of `modules` back as a cold run finds it: loaded again from its
  beam, or purged and deleted when it has none. A beam that won't load, or
  one whose md5 differs from the module's in `start_md5s`, is a leak, named
  in a message.
  """
  def call(start_md5s, modules) do
    Enum.find_value(modules, :ok, fn module ->
      case put_back(module, start_md5s) do
        :ok -> nil
        {:error, reason} -> {:leak, "cannot put #{inspect(module)} back: #{reason}"}
      end
    end)
  end

  defp put_back(module, start_md5s) do
    :code.purge(module)
    :code.delete(module)

    case :code.where_is_file(~c"#{module}.beam") do
      :non_existing -> :ok
      beam -> load(module, beam, start_md5s)
    end
  end

  defp load(module, beam, start_md5s) do
    case :code.load_abs(:filename.rootname(beam)) do
      {:module, ^module} -> same_md5(module, start_md5s)
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  # A module mix didn't build, from a dependency or the standard library,
  # has no start md5: its beam is how a cold run finds it.
  defp same_md5(module, start_md5s) do
    case Map.fetch(start_md5s, module) do
      {:ok, md5} -> check_md5(module, md5)
      :error -> :ok
    end
  end

  defp check_md5(module, md5) do
    if module.module_info(:md5) == md5, do: :ok, else: {:error, "its md5 differs from the start"}
  end
end

defmodule BreakServer.Processes do
  @moduledoc false

  @which_children_timeout 5_000

  @doc """
  `{:ok, snapshot}`: every process under `app`'s supervisor, walked down,
  each with its path of child ids. Keyed by pid, as the children of a
  `DynamicSupervisor` or a `Task.Supervisor` all have the id `:undefined`.
  An app with no supervisor gives `%{}`. `{:unanswered, path}` when the
  supervisor at `path` exits or doesn't list its children within 5 s.
  """
  def snapshot(app) do
    case :application.get_supervisor(app) do
      {:ok, supervisor} -> children(supervisor, [])
      :undefined -> {:ok, %{}}
    end
  end

  @doc """
  `:ok` when every process of `snapshot` is alive; `{:fallen, path}`
  otherwise, the path of the outermost one gone: the shortest, the least
  in term order among those as short.
  """
  def fallen(snapshot) do
    case for({pid, path} <- snapshot, not Process.alive?(pid), do: path) do
      [] -> :ok
      paths -> {:fallen, Enum.min_by(paths, &{length(&1), &1})}
    end
  end

  defp children(supervisor, path) do
    case which_children(supervisor) do
      {:ok, children} -> Enum.reduce_while(children, {:ok, %{}}, &child(&1, &2, path))
      :error -> {:unanswered, path}
    end
  end

  # A child being restarted has no pid to record.
  defp child({id, pid, type, _modules}, {:ok, processes}, path) when is_pid(pid) do
    child_path = path ++ [id]

    case below(pid, type, child_path) do
      {:ok, below} -> {:cont, {:ok, processes |> Map.put(pid, child_path) |> Map.merge(below)}}
      unanswered -> {:halt, unanswered}
    end
  end

  defp child(_restarting, processes, _path), do: {:cont, processes}

  defp below(supervisor, :supervisor, path), do: children(supervisor, path)
  defp below(_worker, :worker, _path), do: {:ok, %{}}

  # Supervisor.which_children/1 waits forever.
  defp which_children(supervisor) do
    {:ok, :gen_server.call(supervisor, :which_children, @which_children_timeout)}
  catch
    :exit, _reason -> :error
  end
end

defmodule BreakServer.Telemetry do
  @moduledoc false

  @doc """
  The ids of the `:telemetry` handlers attached now, none when the app has
  no `:telemetry` or hasn't started it: no handler can be attached then.
  The library detaches a handler that raises for good.
  """
  def handler_ids, do: handler_ids(:telemetry)

  # Through a variable, as the compiler would warn about a module the app
  # may not have.
  defp handler_ids(telemetry) do
    if Code.ensure_loaded?(telemetry) and
         List.keymember?(Application.started_applications(), telemetry, 0),
       do: MapSet.new(telemetry.list_handlers([]), & &1.id),
       else: MapSet.new()
  end

  @doc """
  `:ok` when every handler of `handler_ids` is still attached;
  `{:detached, id}` otherwise, the least id gone in term order.
  """
  def detached(handler_ids) do
    case handler_ids |> MapSet.difference(handler_ids()) |> Enum.sort() do
      [] -> :ok
      [id | _] -> {:detached, id}
    end
  end
end

defmodule BreakServer.Mimic do
  @moduledoc false

  @coordinator Mimic.Coordinator
  @tables [Mimic.Coordinator, Mimic.LazyAllowances]

  @doc """
  `{:ok, start}`: what `restore/1` puts back after each request, Mimic's
  coordinator as the test helper left it, with the modules it marked to
  copy, or nil when the app has no Mimic. `{:error, reason}` when no
  request could get that start back: a module the helper already copied,
  which the first request's after_suite callbacks would put back, or a
  Mimic without the coordinator of Mimic 2.4 and later.
  """
  def start do
    case Application.spec(:mimic, :vsn) do
      nil -> {:ok, nil}
      version -> start(coordinator_state(), version)
    end
  end

  defp start(%{__struct__: Mimic.Coordinator.State, modules_to_be_copied: marked} = state, _version) do
    case marked |> Enum.sort() |> Enum.find(&function_exported?(&1, :__mimic_info__, 0)) do
      nil -> {:ok, %{state: state, tables: Map.new(@tables, &{&1, :ets.tab2list(&1)})}}
      module -> {:error, "Mimic copied #{inspect(module)} at start"}
    end
  end

  defp start(_state, version),
    do: {:error, "Mimic #{version} has no coordinator this server can put back"}

  defp coordinator_state do
    case Process.whereis(@coordinator) do
      nil -> nil
      coordinator -> :sys.get_state(coordinator)
    end
  end

  @doc """
  Puts Mimic's coordinator and its tables back as `start` holds them: each
  ExUnit run's after_suite callbacks unmark every module the test helper
  marked to copy, which the next request's stubs need.
  """
  def restore(nil), do: :ok

  def restore(%{state: state, tables: tables}) do
    :sys.replace_state(@coordinator, fn _state -> state end)

    Enum.each(tables, fn {table, rows} ->
      :ets.delete_all_objects(table)
      :ets.insert(table, rows)
    end)
  end
end

defmodule BreakServer do
  @moduledoc false

  alias BreakServer.{Manifest, Mimic, Plan, Processes, Restore, Telemetry}

  # What `mix test` 1.20 requires test files with, under the project's own
  # `test_elixirc_options` (lib/mix/compilers/test.ex).
  @test_options [docs: false, debug_info: false, infer_signatures: false]

  @failed_on_warnings "Compilation failed due to warnings while using the --warnings-as-errors option"

  # A crash, such as a request that isn't JSON, removes the shadow on its
  # way out; a halt removes it first.
  def main(argv) do
    serve(argv)
  after
    BreakServer.Shadow.remove()
  end

  defp serve(argv) do
    with :ok <- check_arguments(argv),
         {:ok, manifest} <-
           Manifest.load(Path.join(Mix.Project.manifest_path(), "compile.elixir")),
         {:ok, start} <- start(manifest, warnings_as_errors?(argv)) do
      IO.puts("@@break-check ready")
      loop(start)
    else
      {:error, message} -> die(message)
    end
  end

  defp check_arguments(argv) do
    case Enum.reject(argv, &(&1 == "--warnings-as-errors")) do
      [] -> :ok
      [argument | _] -> {:error, "unknown argument: #{argument}"}
    end
  end

  # The argument, or the project's own `elixirc_options`, as mix reads them.
  defp warnings_as_errors?(argv) do
    "--warnings-as-errors" in argv or
      Keyword.get(elixirc_options(), :warnings_as_errors, false)
  end

  defp elixirc_options, do: Mix.Project.config()[:elixirc_options] || []

  # Loads the test helper as `mix test` does, with no at-exit run, and
  # records what each request goes back to.
  defp start(manifest, warnings_as_errors) do
    app = Mix.Project.config()[:app]
    ebin = Mix.Project.compile_path()
    ebins = %{app: app, real: ebin, shadow: BreakServer.Shadow.make(app, ebin)}
    # Before anything slow: a parent gone while the test helper loads ends
    # the server too. Not before the checks, whose exit 1 EOF would race.
    BreakServer.Stdin.watch(self())
    Application.ensure_loaded(:ex_unit)
    Application.put_env(:ex_unit, :autorun, false)
    Code.require_file("test/test_helper.exs")
    ExUnit.configure(seed: 0)

    with {:ok, md5s} <- md5s(manifest),
         {:ok, mimic} <- Mimic.start() do
      {:ok,
       %{
         manifest: manifest,
         ebins: ebins,
         md5s: md5s,
         replaced: replaced(md5s),
         warnings_as_errors: warnings_as_errors,
         app_envs: loaded_app_envs(),
         mimic: mimic
       }}
    end
  end

  # The md5 of each module in the app's ebin, loaded: those mix built from
  # sources, and the rest, Erlang's from `src/` among them, that the manifest
  # doesn't name. A request swaps the ebin for a shadow, so a module not
  # loaded now could not be loaded during a compile. One that won't load, as
  # when its @on_load fails, is an error naming it. With no `.app` file,
  # only the manifest names them.
  defp md5s(%{sources: sources}) do
    built = for {_file, %{modules: modules}} <- sources, module <- modules, do: module
    app = Mix.Project.config()[:app]
    Application.ensure_loaded(app)
    modules = Enum.uniq(built ++ (Application.spec(app, :modules) || []))
    Enum.reduce_while(modules, {:ok, %{}}, &put_md5/2)
  end

  defp put_md5(module, {:ok, md5s}) do
    case Code.ensure_loaded(module) do
      {:module, ^module} ->
        {:cont, {:ok, Map.put(md5s, module, module.module_info(:md5))}}

      {:error, reason} ->
        {:halt, {:error, "cannot load #{inspect(module)} at start: #{inspect(reason)}"}}
    end
  end

  # The modules mix built that the test helper replaced: compiled in memory,
  # or loaded from other code than their beam's. Their beams don't give
  # their start back.
  defp replaced(md5s) do
    for {module, md5} <- md5s,
        :code.which(module) == [] or beam_md5(module) != md5,
        into: MapSet.new(),
        do: module
  end

  defp beam_md5(module) do
    {:ok, {^module, md5}} = :beam_lib.md5(:code.where_is_file(~c"#{module}.beam"))
    md5
  end

  defp loop(start) do
    receive do
      {:request, line} ->
        %{"id" => id, "tests" => tests, "changed" => changed} = JSON.decode!(line)
        status = answer(start, tests, changed)
        restore_app_envs(start.app_envs)
        Mimic.restore(start.mimic)
        # A test's output without a final newline would swallow the done line.
        IO.write("\n")
        IO.puts("@@break-check done #{id} #{status}")
        loop(start)
    end
  end

  defp answer(start, tests, changed) do
    with :ok <- recompile_asked(start.manifest),
         {:ok, files} <- Plan.files(start.manifest, changed, start.replaced) do
      compile_and_test(start, files, tests)
    else
      {:cold, reason} ->
        IO.puts(reason)
        "cold"
    end
  end

  # Before every compile, before it unloads anything, mix asks each module
  # whose record says it defines `__mix_recompile__?/0`, if it still
  # exports it, and recompiles those that answer true
  # (mix/compilers/elixir.ex lines 407-428): only a cold run says what that
  # compile does.
  defp recompile_asked(%{recompile: modules}) do
    Enum.find_value(modules, :ok, fn module ->
      if function_exported?(module, :__mix_recompile__?, 0) and module.__mix_recompile__?(),
        do: {:cold, "#{inspect(module)} asks mix to recompile it"}
    end)
  end

  # Whatever the compile and the tests do, every module they left in memory
  # goes back to its start before the answer; one that can't ends the
  # server unanswered.
  defp compile_and_test(start, files, tests) do
    before = %{modules: in_memory(), files: Code.required_files()}

    recheck = fn -> {:runtime, recheck_paths(start.manifest, before.modules), []} end

    try do
      with {:ok, warnings, compiled} <- compile(files, start, recheck),
           :ok <- print_stored_warnings(start.manifest, compiled, before.modules),
           :ok <- fail_on_warnings(warnings, start.warnings_as_errors) do
        with_request_beams(fn -> run_tests(tests) end)
      else
        :error ->
          1

        {:cold, reason} ->
          IO.puts(reason)
          "cold"
      end
    after
      # A file required again finds its modules gone.
      Code.unrequire_files(Code.required_files() -- before.files)
      BreakServer.Shadow.drop_beams()
      put_back(start, before.modules)
    end
  end

  # One compile, as mix's: the app's shadow ebin takes the real one's place
  # on the code path and the modules of each cycle's files are unloaded, so
  # a file that needs one of them waits in the compiler for its new
  # definition, as under mix, which deletes their beams. After the first
  # cycle come mix's export cycles (`each_cycle/3`). The last cycle puts the
  # real ebin back before the re-check: its type check reads the signatures
  # of the modules this request didn't compile from their beams
  # (module/parallel_checker.ex lines 426-443). `{:ok, warnings, files}`,
  # the compile's and the re-check's warnings and every cycle's files;
  # :error once a file fails: the compiler has printed its error;
  # `{:cold, reason}` when a cycle stopped the compile. A process of the
  # app's supervision tree that fell meanwhile, or a `:telemetry` handler
  # detached meanwhile, whatever the outcome, ends the server unanswered: a
  # cold run, compiling before the app starts, never meets that.
  defp compile([], _start, _recheck), do: {:ok, [], []}

  defp compile(files, %{ebins: ebins} = start, recheck) do
    processes = processes(ebins.app)
    handlers = Telemetry.handler_ids()
    outcome = compile_cycles(files, start, recheck)

    case {Processes.fallen(processes), Telemetry.detached(handlers)} do
      {:ok, :ok} ->
        outcome

      {{:fallen, path}, _handlers} ->
        die("#{inspect(path)} died during the compile")

      {:ok, {:detached, id}} ->
        die("telemetry handler #{inspect(id)} detached during the compile")
    end
  end

  defp processes(app) do
    case Processes.snapshot(app) do
      {:ok, processes} ->
        processes

      {:unanswered, path} ->
        die("the supervisor at #{inspect(path)} did not answer which_children")
    end
  end

  defp compile_cycles(files, %{manifest: manifest, ebins: ebins} = start, recheck) do
    {:ok, cycles} =
      Agent.start_link(fn ->
        %{
          compiled: MapSet.new(files),
          stale_exports: MapSet.new(Plan.modules(manifest, files)),
          export_cycle_modules: MapSet.new(),
          defined: Map.new(files, &{&1, MapSet.new()}),
          cold: nil
        }
      end)

    options = [
      return_diagnostics: true,
      each_module: fn file, module, binary ->
        BreakServer.Shadow.keep_beam(module, binary)
        each_module(cycles, manifest, file, module)
      end,
      each_cycle: fn -> each_cycle(cycles, start, recheck) end
    ]

    previous = Code.compiler_options(request_compiler_options(manifest))

    try do
      switch_ebin(ebins.app, ebins.shadow)
      unload(Plan.modules(manifest, files))

      case Kernel.ParallelCompiler.compile(files, options) do
        {:ok, _modules, %{compile_warnings: compile, runtime_warnings: runtime}} ->
          compiled_or_cold(Agent.get(cycles, & &1), manifest, compile ++ runtime)

        {:error, _errors, _diagnostics} ->
          failed_or_cold(Agent.get(cycles, & &1))
      end
    after
      # The last cycle has put the real ebin back, unless the compile
      # failed or raised; a second switch changes nothing.
      switch_ebin(ebins.app, ebins.real)
      Code.compiler_options(previous)
      Agent.stop(cycles)
    end
  end

  # After a compile that succeeded: what it defined must be what mix built
  # (`Plan.module_changes/2`).
  defp compiled_or_cold(%{cold: nil, compiled: compiled} = cycles, manifest, warnings) do
    case Plan.module_changes(manifest, cycles.defined) do
      :ok -> {:ok, warnings, MapSet.to_list(compiled)}
      {:cold, reason} -> {:cold, reason}
    end
  end

  defp compiled_or_cold(%{cold: reason}, _manifest, _warnings), do: {:cold, reason}

  # A failed compile answers 1, unless a cycle recorded a stop, as the
  # type check that follows a stop can fail too: once stopped, only a cold
  # run can say what the compile does.
  defp failed_or_cold(%{cold: nil}), do: :error
  defp failed_or_cold(%{cold: reason}), do: {:cold, reason}

  # Mix's each_module (mix/compilers/elixir.ex lines 1315-1322): a module
  # compiled with the exports its manifest record holds is no stale export;
  # one with no record was never one. Mix 1.20.4 drops the stale exports of
  # a later cycle (line 1206), so one an export cycle compiled with other
  # exports stops the compile, as only a cold run can say what follows.
  defp each_module(cycles, manifest, file, module) do
    exports = Module.get_attribute(module, :exports_md5)
    file = Path.relative_to_cwd(file)

    Agent.update(cycles, fn state ->
      state
      |> defined(file, module)
      |> compiled_module(module, Map.get(manifest.exports, module), exports)
    end)
  end

  defp defined(state, file, module),
    do: %{
      state
      | defined: Map.update!(state.defined, file, &MapSet.put(&1, module))
    }

  defp compiled_module(cycles, module, recorded, exports)
       when recorded == exports,
       do: %{cycles | stale_exports: MapSet.delete(cycles.stale_exports, module)}

  defp compiled_module(%{cold: nil} = cycles, module, _recorded, _exports) do
    if MapSet.member?(cycles.export_cycle_modules, module),
      do: %{cycles | cold: "#{inspect(module)} changed its exports in an export cycle"},
      else: cycles
  end

  defp compiled_module(cycles, _module, _recorded, _exports), do: cycles

  # Mix's each_cycle (mix/compilers/elixir.ex lines 1164-1214): the files
  # not compiled yet whose export references name a stale export compile
  # next, with their compile dependents. Once none is left, the real ebin
  # goes back and the closing check runs. A stop puts the ebin back too,
  # and checks nothing.
  defp each_cycle(cycles, %{manifest: manifest} = start, recheck) do
    case Agent.get(cycles, & &1) do
      %{cold: nil, compiled: compiled, stale_exports: stale_exports} ->
        manifest
        |> Plan.export_cycle(compiled, stale_exports)
        |> next_cycle(cycles, start, recheck)

      %{cold: _reason} ->
        stop_compile(start)
    end
  end

  defp next_cycle([], _cycles, %{ebins: ebins}, recheck) do
    switch_ebin(ebins.app, ebins.real)
    recheck.()
  end

  defp next_cycle(files, cycles, %{manifest: manifest} = start, _recheck) do
    case Plan.refusal(manifest, files, start.replaced) do
      :ok ->
        modules = Plan.modules(manifest, files)
        unload(modules)
        Agent.update(cycles, &record_export_cycle(&1, files, modules))
        {:compile, files, []}

      {:cold, reason} ->
        Agent.update(cycles, &%{&1 | cold: reason})
        stop_compile(start)
    end
  end

  defp record_export_cycle(cycles, files, modules) do
    %{
      cycles
      | compiled: Enum.into(files, cycles.compiled),
        defined: Enum.into(files, cycles.defined, &{&1, MapSet.new()}),
        export_cycle_modules: Enum.into(modules, cycles.export_cycle_modules)
    }
  end

  defp stop_compile(%{ebins: ebins}) do
    switch_ebin(ebins.app, ebins.real)
    {:runtime, [], []}
  end

  # Puts `ebin` in the place of the app's entry on the code path, leaving
  # every other entry and its cache alone. Mix adds the app's ebin uncached
  # (mix/tasks/loadpaths.ex line 77, compile.all.ex line 63).
  defp switch_ebin(app, ebin),
    do: true = :code.replace_path(app, String.to_charlist(ebin), :nocache)

  # As mix's remove_and_purge (mix/compilers/elixir.ex), which also deletes
  # the beam.
  defp unload(modules) do
    Enum.each(modules, fn module ->
      :code.purge(module)
      :code.delete(module)
    end)
  end

  # The project's `elixirc_options` that are compiler options, as mix
  # compiles with them (the server reads `warnings_as_errors` itself), and
  # the server's own on top: a request recompiles implementations of
  # protocols consolidated at start, which mix, compiling before it
  # consolidates, never warns about. `infer_signatures` is the value mix
  # compiled with, from its manifest: mix derives it from the project's
  # option (`[:elixir | list]`, or by default `[:elixir]` plus the apps it
  # depends on), which `elixirc_options` alone wouldn't give.
  defp request_compiler_options(%{infer_signatures: infer_signatures}) do
    elixirc_options()
    |> Keyword.take(Code.available_compiler_options())
    |> Keyword.merge(
      ignore_already_consolidated: true,
      infer_signatures: infer_signatures
    )
  end

  # As mix prints them after a compile that succeeds. Under the flag there
  # are none: the start compile failed on any.
  defp print_stored_warnings(manifest, files, before) do
    manifest
    |> Plan.stored_warnings(files, compiled_since(before))
    |> Enum.each(&Code.print_diagnostic/1)
  end

  # The compiler printed the warnings; mix's own line says why they fail.
  defp fail_on_warnings([_ | _], true) do
    IO.puts(:stderr, @failed_on_warnings)
    :error
  end

  defp fail_on_warnings(_warnings, _warnings_as_errors), do: :ok

  # Each module mix would check again, with the beam mix built: the
  # dependents of what this request compiled.
  defp recheck_paths(manifest, before) do
    for module <- Plan.checked_again(manifest, compiled_since(before)),
        do: {module, Path.join(Mix.Project.compile_path(), "#{module}.beam")}
  end

  # What this request compiled: the modules new or changed in memory since
  # `before`.
  defp compiled_since(before),
    do: for({module, md5} <- in_memory(), Map.get(before, module) != md5, do: module)

  # The md5 of each module compiled in memory rather than loaded from a beam.
  defp in_memory do
    for {module, []} <- :code.all_loaded(), into: %{}, do: {module, module.module_info(:md5)}
  end

  defp put_back(start, before) do
    case put_back_all(start.md5s, before) do
      :ok ->
        :ok

      {:leak, message} ->
        die(message)
    end
  end

  # Exit 1, saying why. After ready, a death: the runner reruns the request
  # cold.
  defp die(message) do
    IO.puts(:stderr, message)
    BreakServer.Shadow.remove()
    System.halt(1)
  end

  # Every module new in memory since `before` goes: what the request
  # compiled, whatever file a module names as its source, a module a failed
  # compile defined, and the request's test modules. Every module mix built
  # whose md5 moved goes back to its beam; one the compile unloaded and a
  # failed compile never defined again loads from its beam as its md5 is
  # read, the real ebin back. A module the test helper compiled in memory
  # that changed or went can't come back.
  defp put_back_all(start_md5s, before) do
    now = in_memory()
    new = now |> Map.drop(Map.keys(before)) |> Map.keys()
    moved = for {module, md5} <- start_md5s, module.module_info(:md5) != md5, do: module

    changed =
      for {module, md5} <- before,
          not Map.has_key?(start_md5s, module),
          Map.get(now, module) != md5,
          do: module

    case changed do
      [] ->
        Restore.call(start_md5s, Enum.uniq(new ++ moved))

      [module | _] ->
        {:leak, "cannot put #{inspect(module)} back: #{helper_loss_reason(module, now)}"}
    end
  end

  defp helper_loss_reason(module, now) when is_map_key(now, module),
    do: "its md5 differs from the start"

  defp helper_loss_reason(_module, _now), do: "it was compiled in memory and is gone"

  # While the tests run, the request's beams come first on the code path, so
  # what reads a module's beam rather than its loaded code finds the beam a
  # cold run's compile wrote, as Mimic, which copies a module from
  # `:code.get_object_code/1`. A module that a test unloads, as Mimic's
  # after_suite reset does, loads again from there too.
  defp with_request_beams(run) do
    ebin = String.to_charlist(BreakServer.Shadow.request_ebin())
    true = :code.add_patha(ebin, :nocache)

    try do
      run.()
    after
      :code.del_path(ebin)
    end
  end

  # 1 when `mix test` would exit non-zero: a failed or an invalid test, or a
  # test file that doesn't compile.
  defp run_tests(tests) do
    Code.unrequire_files(Enum.map(tests, &Path.expand/1))

    case require_tests(tests) do
      {:ok, _modules, _diagnostics} ->
        %{failures: failures} = ExUnit.run()
        if failures > 0, do: 1, else: 0

      {:error, _errors, _diagnostics} ->
        drain_queued_tests()
        1
    end
  end

  # The test files that did compile queued their modules in ExUnit's server:
  # a silent run that excludes every test, and includes none, takes them out
  # without running their code, so the next request runs only its own. The
  # loop puts the formatters and the filters back.
  defp drain_queued_tests do
    ExUnit.configure(formatters: [], include: [], exclude: [:test])
    ExUnit.run()
  end

  defp require_tests(tests) do
    project_options = Mix.Project.config()[:test_elixirc_options] || []
    previous = Code.compiler_options(Keyword.merge(@test_options, project_options))

    try do
      Kernel.ParallelCompiler.require(tests, return_diagnostics: true)
    after
      Code.compiler_options(previous)
    end
  end

  # Each loaded application's env, once the test helper has run.
  defp loaded_app_envs do
    for {app, _description, _version} <- Application.loaded_applications(),
        into: %{},
        do: {app, Application.get_all_env(app)}
  end

  # What a request set in those envs ends with it: a test's put_env, a test
  # file's after_suite callbacks and its ExUnit.configure calls.
  defp restore_app_envs(start) do
    for {app, app_env} <- start,
        {key, _value} <- Application.get_all_env(app),
        not Keyword.has_key?(app_env, key),
        do: Application.delete_env(app, key)

    Application.put_all_env(Map.to_list(start))
  end
end

BreakServer.main(System.argv())
