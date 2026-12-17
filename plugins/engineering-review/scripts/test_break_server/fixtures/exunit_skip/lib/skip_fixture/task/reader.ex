# Calls Source at compile time, in a process its compile spawns, which the
# compiler doesn't make wait for Source: Reader waits first.
defmodule SkipFixture.Task.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  Code.ensure_compiled!(SkipFixture.Task.Source)
  @size Task.await(Task.async(fn -> SkipFixture.Task.Source.size() end))
  def size, do: @size
end
