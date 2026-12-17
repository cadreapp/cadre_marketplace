# Reads, at compile time, the application env Source's module body writes:
# no call to Source.
defmodule SkipFixture.Env.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  Code.ensure_compiled!(SkipFixture.Env.Source)
  @unit :application.get_env(:skip_fixture, :env_unit, nil)
  def unit, do: @unit
end
