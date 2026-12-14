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
    File.mkdir_p!(Path.join(folder, "ebin"))
    File.ln_s!(Path.join(ebin, app_file), Path.join([folder, "ebin", app_file]))

    for entry <- File.ls!(real_folder),
        entry != "ebin",
        do: File.ln_s!(Path.join(real_folder, entry), Path.join(folder, entry))

    Path.join(folder, "ebin")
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
  resource, the source files that read it; and a graph from each module to
  the modules of every source file whose references name it (`dependents`).
  A shape this server doesn't know is an error naming the running Elixir
  version.
  """
  def load(path) do
    manifest = path |> File.read!() |> :erlang.binary_to_term()

    if known_shape?(manifest) do
      sources = Map.new(elem(manifest, 2), fn {file, record} -> {file, source(record)} end)

      {:ok, %{sources: sources, externals: externals(sources), dependents: dependents(sources)}}
    else
      {:error, "unknown compile manifest shape on Elixir #{System.version()}"}
    end
  end

  defp known_shape?({@version, _, records, _, _, _, _, _, _, _, _}) when is_map(records),
    do: Enum.all?(Map.values(records), &match?({:source, _, _, _, _, _, _, _, _, _, _, _}, &1))

  defp known_shape?(_manifest), do: false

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

  defp dependents(sources) do
    graph(
      for {_file, source} <- sources,
          reference <- Enum.uniq(source.compile ++ source.export ++ source.runtime),
          module <- source.modules,
          do: {reference, module}
    )
  end

  defp graph(edges) do
    graph = :digraph.new()

    for {from, to} <- edges do
      :digraph.add_vertex(graph, from)
      :digraph.add_vertex(graph, to)
      :digraph.add_edge(graph, from, to)
    end

    graph
  end
end

defmodule BreakServer.Plan do
  @moduledoc false

  @doc """
  `{:ok, files}`: the source files a request's `changed` paths make mix
  compile, at least, the changed ones first. A manifest source is changed
  itself, an external resource changes the sources that read it. With the
  changed files, every file with a compile or export reference to a stale
  module compiles. A stale module is a changed file's, or one whose file
  references a stale one at compile time, through its exports or at
  runtime.

  `{:cold, reason}`, as only a cold run can say what the change does, for a
  path that is no source and no external resource, or a file to compile
  that defines one of `replaced` (the modules the server can't put back as
  they were at its start).
  """
  def files(%{sources: sources, externals: externals} = manifest, changed, replaced) do
    touched = Map.new(changed, &{&1, sources_touched(&1, sources, externals)})

    case Enum.find(changed, &(touched[&1] == [])) do
      nil -> changed |> Enum.flat_map(&touched[&1]) |> Enum.uniq() |> plan(manifest, replaced)
      path -> {:cold, "#{path} is not a source mix compiles"}
    end
  end

  @doc """
  The modules mix checks again, without recompiling them, once `compiled`
  are compiled: those of each file whose runtime references name one of
  `compiled`, but `compiled` themselves. Mix checks export dependents too,
  but every file with an export reference to a stale module compiles.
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
  which that check prints anew.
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
    do: Enum.any?(source.runtime, &MapSet.member?(compiled, &1))

  defp sources_touched(path, sources, externals) do
    itself = if Map.has_key?(sources, path), do: [path], else: []
    itself ++ Map.get(externals, path, [])
  end

  defp plan(changed, %{sources: sources} = manifest, replaced) do
    stale = stale_modules(changed, manifest)
    readers = Enum.sort(for {file, source} <- sources, reads?(source, stale), do: file) -- changed
    files = changed ++ readers

    with :ok <- none_replaced(files, sources, replaced), do: {:ok, files}
  end

  # Mix's closure, with export references always counted: a file that
  # references a stale module makes every module it defines stale.
  defp stale_modules(changed, %{sources: sources, dependents: dependents}) do
    changed
    |> Enum.flat_map(&sources[&1].modules)
    |> :digraph_utils.reachable(dependents)
    |> MapSet.new()
  end

  # Whether the source's compile or export references name one of `modules`.
  defp reads?(%{compile: compile, export: export}, modules),
    do: Enum.any?(compile ++ export, &MapSet.member?(modules, &1))

  defp none_replaced(files, sources, replaced) do
    case Enum.find(Enum.flat_map(files, &sources[&1].modules), &MapSet.member?(replaced, &1)) do
      nil -> :ok
      module -> {:cold, "#{inspect(module)} was not loaded from its beam at start"}
    end
  end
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

defmodule BreakServer do
  @moduledoc false

  alias BreakServer.{Manifest, Plan, Restore}

  # What `mix test` 1.20 requires test files with, under the project's own
  # `test_elixirc_options` (lib/mix/compilers/test.ex).
  @test_options [docs: false, debug_info: false, infer_signatures: false]

  @failed_on_warnings "Compilation failed due to warnings while using the --warnings-as-errors option"

  def main(argv) do
    with :ok <- check_arguments(argv),
         {:ok, manifest} <-
           Manifest.load(Path.join(Mix.Project.manifest_path(), "compile.elixir")),
         {:ok, start} <- start(manifest, warnings_as_errors?(argv)) do
      IO.puts("@@break-check ready")
      loop(start)
    else
      {:error, message} ->
        IO.puts(:stderr, message)
        BreakServer.Shadow.remove()
        System.halt(1)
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

    with {:ok, md5s} <- md5s(manifest) do
      {:ok,
       %{
         manifest: manifest,
         ebins: ebins,
         md5s: md5s,
         replaced: replaced(md5s),
         warnings_as_errors: warnings_as_errors,
         app_envs: loaded_app_envs()
       }}
    end
  end

  # The md5 of each module mix built, loaded. One that won't load, as when
  # its @on_load fails, is an error naming it.
  defp md5s(%{sources: sources}) do
    modules = for {_file, %{modules: modules}} <- sources, module <- modules, do: module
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
        # A test's output without a final newline would swallow the done line.
        IO.write("\n")
        IO.puts("@@break-check done #{id} #{status}")
        loop(start)
    end
  end

  defp answer(start, tests, changed) do
    case Plan.files(start.manifest, changed, start.replaced) do
      {:ok, files} ->
        compile_and_test(start, files, tests)

      {:cold, reason} ->
        IO.puts(reason)
        "cold"
    end
  end

  # Whatever the compile and the tests do, every module they left in memory
  # goes back to its start before the answer; one that can't ends the
  # server unanswered.
  defp compile_and_test(start, files, tests) do
    before = %{modules: in_memory(), files: Code.required_files()}

    recheck = fn -> {:runtime, recheck_paths(start.manifest, before.modules), []} end

    try do
      with {:ok, warnings} <- compile(files, start, recheck),
           :ok <- print_stored_warnings(start.manifest, files, before.modules),
           :ok <- fail_on_warnings(warnings, start.warnings_as_errors) do
        run_tests(tests)
      else
        :error -> 1
      end
    after
      # A file required again finds its modules gone.
      Code.unrequire_files(Code.required_files() -- before.files)
      put_back(start, before.modules)
    end
  end

  # One compile, as mix's: the app's shadow ebin takes the real one's place
  # on the code path and the modules of the files to compile are unloaded,
  # so a file that needs one of them waits in the compiler for its new
  # definition, as under mix, which deletes their beams. The last cycle puts
  # the real ebin back before the re-check: its type check reads the
  # signatures of the modules this request didn't compile from their beams
  # (module/parallel_checker.ex lines 426-443). `{:ok, warnings}`, the
  # compile's and the re-check's; :error once a file fails: the compiler
  # has printed its error.
  defp compile([], _start, _recheck), do: {:ok, []}

  defp compile(files, %{manifest: manifest, ebins: ebins}, recheck) do
    each_cycle = fn ->
      switch_ebin(ebins.app, ebins.real)
      recheck.()
    end

    options = [return_diagnostics: true, each_cycle: each_cycle]
    previous = Code.compiler_options(request_compiler_options())

    try do
      switch_ebin(ebins.app, ebins.shadow)
      unload(for file <- files, module <- manifest.sources[file].modules, do: module)

      case Kernel.ParallelCompiler.compile(files, options) do
        {:ok, _modules, %{compile_warnings: compile, runtime_warnings: runtime}} ->
          {:ok, compile ++ runtime}

        {:error, _errors, _diagnostics} ->
          :error
      end
    after
      # The last cycle has put the real ebin back, unless the compile
      # failed or raised; a second switch changes nothing.
      switch_ebin(ebins.app, ebins.real)
      Code.compiler_options(previous)
    end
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
  # the server's own on top: a request recompiles modules that exist, and
  # implementations of protocols consolidated at start, which mix,
  # compiling before it consolidates, never warns about.
  defp request_compiler_options do
    elixirc_options()
    |> Keyword.take(Code.available_compiler_options())
    |> Keyword.merge(ignore_module_conflict: true, ignore_already_consolidated: true)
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
        IO.puts(:stderr, message)
        BreakServer.Shadow.remove()
        System.halt(1)
    end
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
