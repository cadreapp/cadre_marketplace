# Generates a function per source, as a dispatch table does: Source is a
# compile reference, but nothing of it runs while Reader compiles. It calls
# Source.word/1 at runtime.
defmodule SkipFixture.Typed.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")

  for source <- [SkipFixture.Typed.Source] do
    def shout(x), do: unquote(source).word(x) <> "!"
  end
end
