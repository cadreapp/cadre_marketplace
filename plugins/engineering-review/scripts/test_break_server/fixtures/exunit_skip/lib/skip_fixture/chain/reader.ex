# Calls Host at compile time, and through it the plugin: under mix it waits
# for the Host its compile defines again.
defmodule SkipFixture.Chain.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @described SkipFixture.Chain.Host.describe(1)
  def described, do: @described
end
