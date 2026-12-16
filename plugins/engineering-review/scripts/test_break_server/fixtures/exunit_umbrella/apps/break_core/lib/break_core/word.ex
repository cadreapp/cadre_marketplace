defmodule BreakCore.Word do
  @moduledoc false

  # Read at compile time from the app's own folder, where mix compiles it.
  @external_resource "priv/word.txt"
  @word "priv/word.txt" |> File.read!() |> String.trim()

  def word, do: @word
end
