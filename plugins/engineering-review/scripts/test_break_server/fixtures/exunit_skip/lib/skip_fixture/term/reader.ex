# Reads what Source's module body wrote, at compile time: no call to Source.
defmodule SkipFixture.Term.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  Code.ensure_compiled!(SkipFixture.Term.Source)
  @unit :persistent_term.get({SkipFixture.Term.Source, :unit})
  def unit, do: @unit
end
