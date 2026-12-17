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
  Makes this server's folder under the system's tmp folder afresh, with
  an empty request ebin: only its user can open it, as the request's beams
  go first on the code path. A folder of that name left by an earlier
  server goes first; one that reappears meanwhile is an error.
  """
  def prepare do
    File.rm_rf!(root())
    File.mkdir!(root())
    File.chmod!(root(), 0o700)
    File.mkdir!(request_ebin())
  end

  @doc """
  Makes this server's shadow of the app's folder in `_build`, in its folder
  `prepare/0` made: an `ebin` that holds only the app's `.app` file,
  and a link to each of the folder's other entries, such as `priv`. With
  the shadow `ebin` in the real one's place on the code path, no beam of
  the app's loads, while the app's name, so its `priv_dir` and `app_dir`,
  still resolves. Returns the shadow `ebin`.
  """
  def make(app, ebin) do
    folder = Path.join(root(), Atom.to_string(app))
    real_folder = Path.dirname(ebin)
    app_file = "#{app}.app"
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

defmodule BreakServer.Apps do
  @moduledoc false

  @doc """
  The project's apps, in the order mix compiles and tests them: each one's
  `name`, its folder from the root (`dir`), the `prefix` that turns a path
  from its folder into one from the root, and the apps of the project it
  depends on, transitively (`deps`). A plain project is one app at the
  root; an umbrella's children come after the apps they depend on.
  """
  def list do
    if Mix.Project.umbrella?() do
      Enum.reduce(Mix.Dep.Umbrella.cached(), [], fn dep, apps -> apps ++ [child(dep, apps)] end)
    else
      [%{name: Mix.Project.config()[:app], dir: ".", prefix: "", deps: []}]
    end
  end

  defp child(%Mix.Dep{app: name, opts: opts, deps: deps}, earlier) do
    direct = Enum.map(deps, & &1.app)
    below = for app <- earlier, app.name in direct, dep <- app.deps, do: dep
    %{name: name, dir: opts[:path], prefix: opts[:path] <> "/", deps: Enum.uniq(direct ++ below)}
  end

  @doc """
  Runs `fun` as mix runs a task in an umbrella's child: in the app's own
  project, from its folder, so its config, its build and the paths its code
  reads are its own. An app at the root runs as it is.
  """
  def within(%{dir: "."}, fun), do: fun.()

  def within(%{name: name, dir: dir}, fun) do
    config =
      [inherit_parent_config_files: true] ++ Keyword.delete(Mix.Project.deps_config(), :deps_path)

    Mix.Project.in_project(name, dir, config, fn _module -> fun.() end)
  end

  @doc "The app whose folder holds `path`, a path from the root, or nil."
  def owner(apps, path), do: Enum.find(apps, &String.starts_with?(path, &1.prefix))

  @doc "Those of `paths`, paths from the root, in `app`'s folder, each from that folder."
  def in_app(paths, %{prefix: prefix}),
    do:
      for(
        path <- paths,
        String.starts_with?(path, prefix),
        do: String.replace_prefix(path, prefix, "")
      )
end

defmodule BreakServer.Manifest do
  @moduledoc false

  @version 35

  @doc """
  Reads each of `apps`' compile manifests, as mix wrote it in the app's
  build, into one: each source file, by its path from the root, with the
  `app` it belongs to, its modules, its compile, export and runtime
  references, its external resources (a relative one from the root too),
  and the compile and runtime warnings mix stored for it; for each external
  resource, the source files that read it; and, from each module's record,
  its export digest (`exports`) and its kind (`kinds`: `:module`,
  `:protocol` or `{:impl, protocol}`); and, per app, the modules whose
  record says they define `__mix_recompile__?/0` (`recompile`), sorted, and
  the `infer_signatures` option mix compiled it with, from its deps config (the
  manifest's eighth element). Module names are global, so references cross
  apps. A shape this server doesn't know is an error naming the running
  Elixir version.
  """
  def load(apps) do
    empty = %{sources: %{}, infer_signatures: %{}, exports: %{}, kinds: %{}, recompile: %{}}

    with {:ok, manifest} <- Enum.reduce_while(apps, {:ok, empty}, &put_app/2),
         do: {:ok, Map.put(manifest, :externals, externals(manifest.sources))}
  end

  defp put_app(app, {:ok, acc}) do
    manifest =
      BreakServer.Apps.within(app, fn ->
        Mix.Project.manifest_path() |> Path.join("compile.elixir") |> File.read!()
      end)
      |> :erlang.binary_to_term()

    if known_shape?(manifest),
      do: {:cont, {:ok, merge(acc, manifest, app)}},
      else: {:halt, {:error, "unknown compile manifest shape on Elixir #{System.version()}"}}
  end

  defp merge(acc, manifest, app) do
    modules = elem(manifest, 1)

    %{
      sources: Enum.into(elem(manifest, 2), acc.sources, &app_source(&1, app)),
      infer_signatures:
        Map.put(acc.infer_signatures, app.name, elem(manifest, 7).infer_signatures),
      exports:
        Enum.into(modules, acc.exports, fn {module, record} -> {module, module_export(record)} end),
      kinds:
        Enum.into(modules, acc.kinds, fn {module, record} -> {module, module_kind(record)} end),
      recompile:
        Map.put(
          acc.recompile,
          app.name,
          for({module, record} <- Enum.sort(modules), recompile?(record), do: module)
        )
    }
  end

  defp app_source({file, record}, %{name: name, prefix: prefix}) do
    source = record |> source() |> Map.put(:app, name)
    external = Enum.map(source.external, &from_root(&1, prefix))
    {Path.join(prefix, file), %{source | external: external}}
  end

  defp from_root(path, prefix) do
    if Path.type(path) == :relative, do: Path.join(prefix, path), else: path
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
  `{:ok, files}`: the source files a request's `changed` paths change, in
  their order. A manifest source is changed itself, an external resource
  changes the sources that read it. `{:cold, reason}`, as only a cold run
  can say what the change does, for a path that is no source and no
  external resource.
  """
  def touched(%{sources: sources, externals: externals}, changed) do
    touched = Map.new(changed, &{&1, sources_touched(&1, sources, externals)})

    case Enum.find(changed, &(touched[&1] == [])) do
      nil -> {:ok, changed |> Enum.flat_map(&touched[&1]) |> Enum.uniq()}
      path -> {:cold, "#{path} is not a source mix compiles"}
    end
  end

  @doc "The manifest of `app`'s own sources: what mix's compile of that app reads."
  def app_view(%{sources: sources} = manifest, app),
    do: %{manifest | sources: Map.filter(sources, fn {_file, source} -> source.app == app end)}

  @doc """
  The files mix's first cycle compiles for the `changed` files of the
  manifest's app, the changed ones first: with them, to a fixed point,
  every file that defines a module and whose compile references name a
  stale module, or whose export references name a stale export of
  `carried`, compiles. A stale module is one a file that compiles defines,
  one of `carried`, or one whose file's runtime references name a stale
  module. Its own export references wait for the export cycles
  (`export_cycle/3`). `carried` holds what the apps it depends on hand it
  (`carried/3`); a plain project's app has none.
  """
  def first_cycle(manifest, changed, carried) do
    cycle = %{
      compile: MapSet.new(changed),
      stale: Enum.into(modules(manifest, changed), carried.stale),
      stale_exports: carried.stale_exports
    }

    readers = manifest |> stale_entries(cycle, MapSet.new()) |> MapSet.difference(cycle.compile)
    changed ++ Enum.sort(readers)
  end

  @doc """
  What `deps`, the apps an app depends on, hand its compile once `cycles`
  compiled theirs, as mix's stale_local_deps (mix/compilers/elixir.ex lines
  648-722): `stale`, each dep's modules its compile defined, with, to a
  fixed point, those of its files whose export or runtime references name
  one; and `stale_exports`, those of them compiled with other exports than
  their record's.
  """
  def carried(manifest, deps, cycles) do
    stale =
      for app <- deps, reduce: MapSet.new() do
        acc -> MapSet.union(acc, dep_stale(app_view(manifest, app), cycles.compiled))
      end

    %{stale: stale, stale_exports: MapSet.intersection(cycles.stale_exports, stale)}
  end

  defp dep_stale(%{sources: sources} = view, compiled) do
    seeds = modules(view, Enum.filter(compiled, &Map.has_key?(sources, &1)))
    non_compile_stale(sources, MapSet.new(seeds))
  end

  defp non_compile_stale(sources, stale) do
    next =
      for {_file, source} <- sources,
          names_any?(source.export, stale) or names_any?(source.runtime, stale),
          module <- source.modules,
          into: stale,
          do: module

    if MapSet.size(next) == MapSet.size(stale), do: stale, else: non_compile_stale(sources, next)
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

  defp start(
         %{__struct__: Mimic.Coordinator.State, modules_to_be_copied: marked} = state,
         _version
       ) do
    case marked |> Enum.sort() |> Enum.find(&function_exported?(&1, :__mimic_info__, 0)) do
      nil -> {:ok, state}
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
  Puts Mimic's coordinator back as `start` holds it: each ExUnit run's
  after_suite callbacks unmark every module the test helper marked to
  copy, which the next request's stubs need. Mimic clears a test's stubs
  and allowances itself once its process exits.
  """
  def restore(nil), do: :ok

  def restore(start) do
    :sys.replace_state(@coordinator, fn _state -> start end)
    :ok
  end
end

defmodule BreakServer.CompileTrace do
  @moduledoc false

  # The writes a file's compile can read in another's without calling the
  # module that wrote them.
  @shared_state_writes [{:persistent_term, :put, 2}, {:application, :set_env, :_}]
  @shared_state_writers for {module, function, _arity} <- @shared_state_writes,
                            do: {module, function}

  @process_flags [:call, :arity, :procs, :set_on_spawn]

  @doc """
  Sets up the server's trace session, once: a breakpoint on the calls from
  other modules to every function of `app_modules`, of every module loaded
  later, such as one a request compiles or puts back, and of the writes
  another file's compile can read without a call. A module's code runs
  through such a call, or through a fun it made, which a compile gets from
  such a call too, or from shared state. They stay for the server's life,
  and cost an untraced process a few nanoseconds per call: `run/2` traces
  only the processes of a compile. A session of its own, so a test's
  `:dbg` leaves them alone.
  """
  def setup(app_modules) do
    tables = %{
      calls: :ets.new(:break_server_calls, [:set, :public]),
      writes: :ets.new(:break_server_writes, [:set, :public]),
      spawns: :ets.new(:break_server_spawns, [:set, :public])
    }

    tracer = spawn_link(fn -> trace_receiver(tables) end)
    session = :trace.session_create(:break_server, tracer, [])
    Enum.each(app_modules, &:trace.function(session, {&1, :_, :_}, true, [:global]))
    :trace.function(session, :on_load, true, [:global])
    Enum.each(@shared_state_writes, &:trace.function(session, &1, true, [:global]))

    Map.merge(tables, %{
      session: session,
      tracer: tracer,
      app_modules: MapSet.new(app_modules),
      server: self()
    })
  end

  @doc """
  `fun`'s result, run with the calling process traced, and every process
  it spawns. `ran/1` and `wrote_shared_state?/1` read what they called
  until the next run.
  """
  def run(%{session: session} = trace, fun) do
    Enum.each([trace.calls, trace.writes, trace.spawns], &:ets.delete_all_objects/1)
    :trace.process(session, self(), true, @process_flags)

    try do
      fun.()
    after
      :trace.process(session, :all, false, @process_flags)
      sync(trace)
    end
  end

  @doc """
  Whether a process the run traced has written `:persistent_term` or an
  application's env so far.
  """
  def wrote_shared_state?(trace) do
    sync(trace)
    :ets.info(trace.writes, :size) > 0
  end

  @doc """
  For each file the run compiled, by its absolute path, the modules the
  processes of its compile called from other modules, the app's and those
  loaded since the last `untrace_others/1`. Every traced process but the
  server's own descends from it, and one the server spawned for a file is
  that file's; the server's others, outside every file's compile, count
  for none.
  """
  def ran(%{calls: calls, server: server} = trace) do
    names = spawn_names(trace)
    files = for {_child, {^server, file}} when is_binary(file) <- names, do: file

    called =
      Enum.group_by(
        :ets.tab2list(calls),
        fn {{pid, _module}} -> name(pid, names, server) end,
        fn {{_pid, module}} -> module end
      )

    Map.new(files, &{&1, MapSet.new(Map.get(called, &1, []))})
  end

  @doc """
  Takes the breakpoints off every module loaded since `setup/1` that isn't
  one of the app's, such as a dependency a test loaded first or a test
  module, so a later compile sends no message for their calls.
  """
  def untrace_others(%{session: session, app_modules: app_modules}) do
    for {module, _file} <- :code.all_loaded(),
        not MapSet.member?(app_modules, module),
        :trace.info(session, {module, :module_info, 0}, :traced) == {:traced, :global},
        do: :trace.function(session, {module, :_, :_}, false, [:global])

    :ok
  end

  # Every trace message sent so far reached the receiver, which has stored
  # it.
  defp sync(%{tracer: tracer}) do
    ref = :erlang.trace_delivered(:all)

    receive do
      {:trace_delivered, :all, ^ref} -> :ok
    end

    send(tracer, {:sync, self(), ref})

    receive do
      {^ref, :synced} -> :ok
    end
  end

  defp spawn_names(%{spawns: spawns}),
    do: Map.new(:ets.tab2list(spawns), fn {child, parent, file} -> {child, {parent, file}} end)

  # A process the server spawned for a file is that file's; another, its
  # parent's.
  defp name(server, _names, server), do: :server

  defp name(pid, names, server) do
    case Map.fetch!(names, pid) do
      {^server, file} when is_binary(file) -> file
      {parent, _file} -> name(parent, names, server)
    end
  end

  defp trace_receiver(tables) do
    Process.flag(:priority, :high)
    Process.flag(:message_queue_data, :off_heap)
    receive_traces(tables)
  end

  defp receive_traces(tables) do
    receive do
      {:trace, pid, :call, {module, function, _arity}} ->
        if {module, function} in @shared_state_writers,
          do: :ets.insert(tables.writes, {pid}),
          else: :ets.insert(tables.calls, {{pid, module}})

      {:trace, parent, :spawn, child, mfa} ->
        :ets.insert(tables.spawns, {child, parent, compiled_file(mfa)})

      {:sync, from, ref} ->
        send(from, {ref, :synced})

      _other ->
        :ok
    end

    receive_traces(tables)
  end

  # The parallel compiler spawns each file's process with a closure over
  # the file's absolute path (kernel/parallel_compiler.ex, spawn_workers).
  defp compiled_file({:erlang, :apply, [fun, []]}) when is_function(fun, 0) do
    {:env, env} = :erlang.fun_info(fun, :env)
    Enum.find(env, &(is_binary(&1) and Path.extname(&1) == ".ex"))
  end

  defp compiled_file(_mfa), do: nil
end

defmodule BreakServer.Recordings do
  @moduledoc false

  @doc """
  The files of one app's `plan`, mix's first cycle, to compile, in its
  order: the `touched` ones, then, to a fixed point, every file with no
  recording, or whose recording names a module of `compiled`, those the
  apps before it compiled, or of a file selected so far. A recording is
  what a file's compile ran, by the file's path from the root.
  """
  def select(recordings, manifest, %{plan: plan, touched: touched, compiled: compiled}) do
    context = %{recordings: recordings, manifest: manifest, plan: plan, compiled: compiled}
    selected = grow(MapSet.new(touched), context)
    Enum.filter(plan, &MapSet.member?(selected, &1))
  end

  defp grow(selected, context) do
    changed =
      Enum.into(
        BreakServer.Plan.modules(context.manifest, Enum.to_list(selected)),
        MapSet.new(context.compiled)
      )

    more =
      for file <- context.plan,
          not MapSet.member?(selected, file),
          compiles?(Map.get(context.recordings, file), changed),
          do: file

    if more == [], do: selected, else: grow(Enum.into(more, selected), context)
  end

  defp compiles?(nil, _changed), do: true
  defp compiles?(ran, changed), do: not MapSet.disjoint?(ran, changed)

  @doc """
  `recordings` with what each file of `compiled` ran (`ran`, by file) as
  its recording when none of those modules is one of `changed`, whose code
  this compile changed: the file compiled against the start's code. A file
  that ran one loses its recording. A `touched` file compiled from a source
  that may differ from the start's: it keeps its recording.
  """
  def learn(recordings, ran, %{compiled: compiled, touched: touched, changed: changed}) do
    Enum.reduce(compiled -- touched, recordings, fn file, recordings ->
      file_ran = Map.fetch!(ran, file)

      if MapSet.disjoint?(file_ran, changed),
        do: Map.put(recordings, file, file_ran),
        else: Map.delete(recordings, file)
    end)
  end
end

defmodule BreakServer do
  @moduledoc false

  alias BreakServer.{
    CompileTrace,
    Manifest,
    Mimic,
    Plan,
    Processes,
    Recordings,
    Restore,
    Telemetry
  }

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
         apps = BreakServer.Apps.list(),
         {:ok, manifest} <- Manifest.load(apps),
         {:ok, start} <- start(apps, manifest, "--warnings-as-errors" in argv) do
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

  # The argument, or the app's own `elixirc_options`, as mix reads them.
  defp strict?(app, argument) do
    argument or
      BreakServer.Apps.within(app, fn ->
        Keyword.get(elixirc_options(), :warnings_as_errors, false)
      end)
  end

  defp elixirc_options, do: Mix.Project.config()[:elixirc_options] || []

  # Loads each app's test helper as `mix test` does, with no at-exit run,
  # and records what each request goes back to. An app is strict when
  # `warnings_as_errors`, the argument, or its own `elixirc_options` say so.
  # Sets up the trace of what each file's compile runs, and the
  # recordings it keeps between requests, none yet.
  defp start(apps, manifest, warnings_as_errors) do
    BreakServer.Shadow.prepare()
    ebins = Enum.map(apps, &ebins/1)
    # Before anything slow: a parent gone while the test helper loads ends
    # the server too. Not before the checks, whose exit 1 EOF would race.
    BreakServer.Stdin.watch(self())
    Application.ensure_loaded(:ex_unit)
    Application.put_env(:ex_unit, :autorun, false)

    apps =
      Enum.map(
        apps,
        &(&1 |> load_test_helper() |> Map.put(:strict, strict?(&1, warnings_as_errors)))
      )

    with {:ok, md5s} <- md5s(apps, manifest),
         {:ok, mimic} <- Mimic.start() do
      {:ok, recordings} = Agent.start_link(fn -> %{} end)

      {:ok,
       %{
         root: File.cwd!(),
         apps: apps,
         manifest: manifest,
         ebins: ebins,
         md5s: md5s,
         replaced: replaced(md5s),
         app_envs: loaded_app_envs(),
         mimic: mimic,
         trace: CompileTrace.setup(Map.keys(md5s)),
         recordings: recordings
       }}
    end
  end

  # The app's ebin, as mix builds it, and its shadow.
  defp ebins(app) do
    ebin = BreakServer.Apps.within(app, &Mix.Project.compile_path/0)
    %{app: app.name, real: ebin, shadow: BreakServer.Shadow.make(app.name, ebin)}
  end

  # The app with the env of every loaded application once its test helper
  # ran in its folder, as the umbrella's `mix test` runs it there: what its
  # tests run under. Failures name their file from the root, as there.
  defp load_test_helper(app) do
    BreakServer.Apps.within(app, fn ->
      Code.require_file("test/test_helper.exs")
      ExUnit.configure(ex_unit_options(app))
    end)

    Map.put(app, :app_envs, loaded_app_envs())
  end

  defp ex_unit_options(%{dir: "."}), do: [seed: 0]
  defp ex_unit_options(%{dir: dir}), do: [seed: 0, test_location_relative_path: dir]

  # The md5 of each module in the apps' ebins, loaded: those mix built from
  # sources, and the rest, Erlang's from `src/` among them, that the manifest
  # doesn't name. A request swaps the ebins for shadows, so a module not
  # loaded now could not be loaded during a compile. One that won't load, as
  # when its @on_load fails, is an error naming it. With no `.app` file,
  # only the manifest names an app's.
  defp md5s(apps, %{sources: sources}) do
    built = for {_file, %{modules: modules}} <- sources, module <- modules, do: module
    Enum.each(apps, &Application.ensure_loaded(&1.name))
    listed = Enum.flat_map(apps, &(Application.spec(&1.name, :modules) || []))
    Enum.reduce_while(Enum.uniq(built ++ listed), {:ok, %{}}, &put_md5/2)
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
        CompileTrace.untrace_others(start.trace)
        # A test's output without a final newline would swallow the done line.
        IO.write("\n")
        IO.puts("@@break-check done #{id} #{status}")
        loop(start)
    end
  end

  defp answer(start, tests, changed) do
    with :ok <- recompile_asked(start),
         {:ok, groups} <- test_groups(start.apps, tests),
         {:ok, touched} <- Plan.touched(start.manifest, changed) do
      compile_and_test(start, touched, groups)
    else
      {:cold, reason} ->
        IO.puts(reason)
        "cold"
    end
  end

  # The request's tests by app, in the apps' order, each by its path from
  # its app's folder. A test in no app's folder, which mix test hands to
  # every app, only a cold run can place.
  defp test_groups(apps, tests) do
    case Enum.find(tests, &(BreakServer.Apps.owner(apps, &1) == nil)) do
      nil ->
        {:ok,
         for(app <- apps, (group = BreakServer.Apps.in_app(tests, app)) != [], do: {app, group})}

      test ->
        {:cold, "#{test} is in no app of the umbrella"}
    end
  end

  # Before every compile, before it unloads anything, mix asks each module
  # whose record says it defines `__mix_recompile__?/0`, if it still
  # exports it, and recompiles those that answer true
  # (mix/compilers/elixir.ex lines 407-428): only a cold run says what that
  # compile does. Mix asks in each app's compile, so from its folder, as a
  # module such as a Gettext backend reads its files from there.
  defp recompile_asked(%{apps: apps, manifest: %{recompile: recompile}}) do
    Enum.find_value(apps, :ok, fn app ->
      BreakServer.Apps.within(app, fn -> asked(Map.fetch!(recompile, app.name)) end)
    end)
  end

  defp asked(modules) do
    Enum.find_value(modules, fn module ->
      if function_exported?(module, :__mix_recompile__?, 0) and module.__mix_recompile__?(),
        do: {:cold, "#{inspect(module)} asks mix to recompile it"}
    end)
  end

  # Whatever the compile and the tests do, every module they left in memory
  # goes back to its start before the answer; one that can't ends the
  # server unanswered.
  defp compile_and_test(start, touched, groups) do
    before = %{modules: in_memory(), files: Code.required_files()}

    try do
      with {:ok, warnings, compiled} <- compile(touched, start, before.modules),
           :ok <- print_stored_warnings(start.manifest, compiled, before.modules),
           :ok <- fail_on_warnings(warnings) do
        with_request_beams(fn -> run_tests(groups) end)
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

  # A process of an app's supervision tree that fell during the compile, or
  # a `:telemetry` handler detached meanwhile, whatever the outcome, ends
  # the server unanswered: a cold run, compiling before the apps start,
  # never meets that.
  defp compile([], _start, _before), do: {:ok, [], []}

  defp compile(touched, %{ebins: ebins} = start, before) do
    processes = processes(ebins)
    handlers = Telemetry.handler_ids()
    outcome = compile_apps(touched, start, before)

    case {Processes.fallen(processes), Telemetry.detached(handlers)} do
      {:ok, :ok} ->
        outcome

      {{:fallen, path}, _handlers} ->
        die("#{inspect(path)} died during the compile")

      {:ok, {:detached, id}} ->
        die("telemetry handler #{inspect(id)} detached during the compile")
    end
  end

  defp processes(ebins) do
    Enum.reduce(ebins, %{}, fn %{app: app}, processes ->
      case Processes.snapshot(app) do
        {:ok, app_processes} ->
          Map.merge(processes, app_processes)

        {:unanswered, path} ->
          die("the supervisor at #{inspect(path)} did not answer which_children")
      end
    end)
  end

  # One compile per app, in the apps' order, as mix compiles an umbrella's
  # children, each knowing what the earlier ones compiled, first skipping
  # the files of mix's plan whose recordings say their compile would run
  # nothing this request changes. When a skip can't be trusted
  # (`skipped_unsafely?/2`), the request goes back to start and compiles
  # mix's whole plan, as with no recording. `{:ok, warnings, files}`, the
  # compile and re-check warnings of a strict app, which fail the request,
  # and every cycle's files; :error once an app's compile fails, the
  # compiler having printed its error: no later app compiles;
  # `{:cold, reason}` when a cycle stopped the compile.
  defp compile_apps(touched, start, before) do
    case compile_apps(touched, start, before, Agent.get(start.recordings, & &1)) do
      :redo ->
        put_back(start, before)
        BreakServer.Shadow.drop_beams()
        compile_apps(touched, start, before, %{})

      outcome ->
        outcome
    end
  end

  defp compile_apps(touched, start, before, recordings) do
    {:ok, cycles} =
      Agent.start_link(fn ->
        %{
          compiled: MapSet.new(),
          stale_exports: MapSet.new(),
          export_cycle_modules: MapSet.new(),
          defined: %{},
          skipped: [],
          redo: false,
          cold: nil
        }
      end)

    run = %{
      start: start,
      cycles: cycles,
      touched: touched,
      before: before,
      recordings: recordings
    }

    try do
      start.trace
      |> CompileTrace.run(fn ->
        Enum.reduce_while(start.apps, {:ok, []}, &compile_app(&1, &2, run))
      end)
      |> compiled_apps(Agent.get(cycles, & &1), run)
    after
      Agent.stop(cycles)
    end
  end

  defp compiled_apps(_outcome, %{redo: true}, _run), do: :redo

  defp compiled_apps({:ok, warnings}, cycles, %{start: start} = run) do
    learn(cycles, run)
    compiled_or_cold(cycles, start.manifest, warnings)
  end

  defp compiled_apps(:error, cycles, _run), do: failed_or_cold(cycles)

  # What the compile teaches (`Recordings.learn/3`), its files by their path
  # from the root.
  defp learn(%{compiled: compiled}, %{start: start, touched: touched}) do
    files = MapSet.to_list(compiled)

    ran =
      Map.new(CompileTrace.ran(start.trace), fn {file, modules} ->
        {Path.relative_to(file, start.root), modules}
      end)

    facts = %{compiled: files, touched: touched, changed: changed_modules(start, files)}
    Agent.update(start.recordings, &Recordings.learn(&1, ran, facts))
  end

  # The modules of `files` whose code now differs from the start's.
  defp changed_modules(%{manifest: manifest, md5s: md5s}, files) do
    for module <- Plan.modules(manifest, files),
        module.module_info(:md5) != Map.fetch!(md5s, module),
        into: MapSet.new(),
        do: module
  end

  # The app's compile, from what the apps it depends on hand it
  # (`Plan.carried/3`): its first cycle, mix's but for the files
  # `Recordings.select/3` skips, then its export cycles, and the re-check
  # of its modules that reference what changed and of the skipped files'
  # modules. None when mix's plan and the re-check leave it alone.
  defp compile_app(app, {:ok, warnings}, %{start: %{manifest: manifest}} = run) do
    view = Plan.app_view(manifest, app.name)
    cycles = Agent.get(run.cycles, & &1)
    carried = Plan.carried(manifest, app.deps, cycles)
    changed = Enum.filter(run.touched, &Map.has_key?(view.sources, &1))
    plan = Plan.first_cycle(view, changed, carried)
    compiled = Plan.modules(manifest, MapSet.to_list(cycles.compiled))

    files =
      Recordings.select(run.recordings, view, %{plan: plan, touched: changed, compiled: compiled})

    Agent.update(run.cycles, &%{&1 | skipped: plan -- files})
    app_run = Map.merge(run, %{app: app, view: view, carried: carried})

    if plan == [] and rechecked(app_run) == [] do
      {:cont, {:ok, warnings}}
    else
      case BreakServer.Apps.within(app, fn -> compile_cycles(files, app_run) end) do
        {:ok, app_warnings} -> app_compiled(app, app_warnings, warnings)
        :stopped -> {:halt, {:ok, warnings}}
        :error -> {:halt, :error}
      end
    end
  end

  # As mix, whose compile of a strict app fails on its warnings: no later
  # app compiles. Another app's warnings fail nothing.
  defp app_compiled(%{strict: true}, [_ | _] = app_warnings, warnings),
    do: {:halt, {:ok, warnings ++ app_warnings}}

  defp app_compiled(_app, _app_warnings, warnings), do: {:cont, {:ok, warnings}}

  # One app's compile, as mix's: every app's shadow ebin takes the real
  # one's place on the code path and the modules of each cycle's files are
  # unloaded, so a file that needs one of them waits in the compiler for
  # its new definition, as under mix, which deletes their beams. After the
  # first cycle come mix's export cycles (`each_cycle/2`). The last cycle
  # puts the real ebins back before the re-check, with the beams this
  # request compiled first on the code path: its type check reads the
  # signatures of the modules this compile didn't compile from their beams
  # (module/parallel_checker.ex lines 426-443), those an earlier app's
  # compile wrote included, as mix's of the earlier app wrote them.
  # `{:ok, warnings}`, the compile's and the re-check's; :error once a file
  # fails; :stopped when a cycle stopped the compile.
  defp compile_cycles(files, %{start: start, app: app} = run) do
    options = [
      return_diagnostics: true,
      each_module: fn file, module, binary ->
        BreakServer.Shadow.keep_beam(module, binary)
        each_module(run.cycles, start, file, module)
      end,
      each_cycle: fn -> each_cycle(run) end
    ]

    previous = Code.compiler_options(request_compiler_options(start.manifest, app))

    try do
      switch_ebins(start.ebins, :shadow)

      with :ok <- first_cycle(files, run) do
        case Kernel.ParallelCompiler.compile(BreakServer.Apps.in_app(files, app), options) do
          {:ok, _modules, %{compile_warnings: compile, runtime_warnings: runtime}} ->
            unless_redone(run.cycles, compile ++ runtime)

          {:error, _errors, _diagnostics} ->
            :error
        end
      end
    after
      # The last cycle has put the real ebins back, unless the compile
      # failed or raised; a second switch changes nothing.
      switch_ebins(start.ebins, :real)
      :code.del_path(String.to_charlist(BreakServer.Shadow.request_ebin()))
      Code.compiler_options(previous)
    end
  end

  # A compile a skip made untrustworthy stops: no later app compiles.
  defp unless_redone(cycles, warnings) do
    if Agent.get(cycles, & &1.redo), do: :stopped, else: {:ok, warnings}
  end

  defp first_cycle(files, %{start: start, cycles: cycles}) do
    case Plan.refusal(start.manifest, files, start.replaced) do
      :ok ->
        modules = Plan.modules(start.manifest, files)
        unload(modules)
        Agent.update(cycles, &record_cycle(&1, :first, files, modules))

      {:cold, reason} ->
        Agent.update(cycles, &%{&1 | cold: reason})
        :stopped
    end
  end

  # Mix's each_cycle (mix/compilers/elixir.ex lines 1164-1214): the app's
  # files not compiled yet whose export references name a stale export
  # compile next, with their compile dependents. Once none is left, the
  # real ebins go back and the closing check runs. A stop puts the ebins
  # back too, and checks nothing, as does a skip made untrustworthy, which
  # the request redoes whole.
  defp each_cycle(%{cycles: cycles} = run) do
    case Agent.get(cycles, & &1) do
      %{cold: nil} = state ->
        if skipped_unsafely?(state, run.start.trace),
          do: redo(run),
          else: export_cycle(state, run)

      %{cold: _reason} ->
        stop_compile(run.start)
    end
  end

  defp export_cycle(%{compiled: compiled, stale_exports: stale_exports}, %{view: view} = run) do
    view
    |> Plan.export_cycle(compiled, stale_exports)
    |> next_cycle(run)
  end

  defp redo(%{cycles: cycles, start: start}) do
    Agent.update(cycles, &%{&1 | redo: true})
    stop_compile(start)
  end

  # Whether the files the app's compile skips may compile otherwise than at
  # the start, though their recordings name none of the modules it changed:
  # a module compiled so far changed its exports, which a file can test
  # without a call (`function_exported?/3`), or a file's compile wrote what
  # another's can read without one. Never with none skipped.
  defp skipped_unsafely?(%{skipped: []}, _trace), do: false

  defp skipped_unsafely?(%{stale_exports: stale_exports}, trace),
    do: MapSet.size(stale_exports) > 0 or CompileTrace.wrote_shared_state?(trace)

  defp next_cycle([], %{start: start} = run) do
    switch_ebins(start.ebins, :real)
    true = :code.add_patha(String.to_charlist(BreakServer.Shadow.request_ebin()), :nocache)
    {:runtime, recheck_paths(run), []}
  end

  defp next_cycle(files, %{start: start, app: app} = run) do
    case Plan.refusal(start.manifest, files, start.replaced) do
      :ok ->
        modules = Plan.modules(start.manifest, files)
        unload(modules)
        Agent.update(run.cycles, &record_cycle(&1, :export, files, modules))
        {:compile, BreakServer.Apps.in_app(files, app), []}

      {:cold, reason} ->
        Agent.update(run.cycles, &%{&1 | cold: reason})
        stop_compile(start)
    end
  end

  defp stop_compile(%{ebins: ebins}) do
    switch_ebins(ebins, :real)
    {:runtime, [], []}
  end

  # A first cycle's modules are stale exports until they compile with the
  # exports their records hold; an export cycle's that change theirs stop
  # the compile (`compiled_module/4`).
  defp record_cycle(cycles, :first, files, modules) do
    %{
      cycles
      | compiled: Enum.into(files, cycles.compiled),
        defined: Enum.into(files, cycles.defined, &{&1, MapSet.new()}),
        stale_exports: Enum.into(modules, cycles.stale_exports)
    }
  end

  defp record_cycle(cycles, :export, files, modules) do
    %{
      cycles
      | compiled: Enum.into(files, cycles.compiled),
        defined: Enum.into(files, cycles.defined, &{&1, MapSet.new()}),
        export_cycle_modules: Enum.into(modules, cycles.export_cycle_modules)
    }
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
  # exports stops the compile, as only a cold run can say what follows. The
  # compiler names the file from its app's folder.
  defp each_module(cycles, %{manifest: manifest, root: root}, file, module) do
    exports = Module.get_attribute(module, :exports_md5)
    file = file |> Path.expand() |> Path.relative_to(root)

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

  # Puts each app's `which` ebin, `:shadow` or `:real`, in the place of the
  # app's entry on the code path.
  defp switch_ebins(ebins, which),
    do: Enum.each(ebins, &switch_ebin(&1.app, Map.fetch!(&1, which)))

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

  # The `elixirc_options` of `app`, read in its project, that are compiler
  # options, as mix compiles with them (the server reads
  # `warnings_as_errors` itself), and the server's own on top: a request
  # recompiles implementations of protocols consolidated at start, which
  # mix, compiling before it consolidates, never warns about.
  # `infer_signatures` is the value mix compiled the app with, from its
  # manifest: mix derives it from the project's option (`[:elixir | list]`,
  # or by default `[:elixir]` plus the apps it depends on), which
  # `elixirc_options` alone wouldn't give.
  defp request_compiler_options(%{infer_signatures: infer_signatures}, app) do
    elixirc_options()
    |> Keyword.take(Code.available_compiler_options())
    |> Keyword.merge(
      ignore_already_consolidated: true,
      infer_signatures: Map.fetch!(infer_signatures, app.name)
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
  defp fail_on_warnings([]), do: :ok

  defp fail_on_warnings(_warnings) do
    IO.puts(:stderr, @failed_on_warnings)
    :error
  end

  # The modules of the app mix checks again, without recompiling them, at
  # the end of its compile: those whose export or runtime references name a
  # module this request compiled, in any app. Mix checks too the dependents
  # of a stale module the apps it depends on hand it, whose code is the
  # same, so their check is too.
  defp rechecked(%{view: view, before: before}),
    do: Plan.checked_again(view, compiled_since(before))

  # Each of them, and each module of a file the compile skipped, which mix's
  # compile would have checked against what this one changed, with the beam
  # mix built in the app's ebin.
  defp recheck_paths(%{start: %{ebins: ebins, manifest: manifest}, app: app} = run) do
    %{real: real} = Enum.find(ebins, &(&1.app == app.name))
    skipped = Plan.modules(manifest, Agent.get(run.cycles, & &1.skipped))

    for module <- Enum.uniq(rechecked(run) ++ skipped),
        do: {module, Path.join(real, "#{module}.beam")}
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
  # test file that doesn't compile. Each app's tests run in its own project,
  # under the env its test helper left, as the umbrella's `mix test` runs
  # them; a test file that doesn't compile stops the run there, as it stops
  # mix test.
  defp run_tests(groups) do
    Enum.reduce_while(groups, 0, fn {app, tests}, status ->
      case BreakServer.Apps.within(app, fn -> run_app_tests(app, tests) end) do
        :not_compiled -> {:halt, 1}
        app_status -> {:cont, max(status, app_status)}
      end
    end)
  end

  defp run_app_tests(app, tests) do
    restore_app_envs(app.app_envs)
    Code.unrequire_files(Enum.map(tests, &Path.expand/1))

    case require_tests(tests) do
      {:ok, _modules, _diagnostics} ->
        %{failures: failures} = ExUnit.run()
        if failures > 0, do: 1, else: 0

      {:error, _errors, _diagnostics} ->
        drain_queued_tests()
        :not_compiled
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
