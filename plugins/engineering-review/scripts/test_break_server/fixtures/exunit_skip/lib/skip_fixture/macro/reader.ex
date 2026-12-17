defmodule SkipFixture.Macro.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  require SkipFixture.Macro.Source
  def greeting, do: SkipFixture.Macro.Source.greeting()
end
