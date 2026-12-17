# Checks Source once compiled, as Spark's verifiers do: @after_verify runs
# in the compiler's checker, and warns. Source is a compile reference
# through the generated source/0, and nothing of it runs in Reader's own
# process.
defmodule SkipFixture.Verify.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @after_verify __MODULE__

  for source <- [SkipFixture.Verify.Source] do
    def source, do: unquote(source)
  end

  def __after_verify__(_module) do
    if Enum.empty?(source().rules()), do: IO.warn("#{inspect(source())} has no rules", [])
    :ok
  end
end
