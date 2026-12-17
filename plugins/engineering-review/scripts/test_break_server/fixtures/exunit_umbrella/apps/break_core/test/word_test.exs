defmodule BreakCore.WordTest do
  use ExUnit.Case, async: true

  test "the word is read from the app's priv" do
    assert BreakCore.Word.word() == "hello"
  end
end
