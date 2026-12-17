defmodule SkipFixture.MacroTest do
  use ExUnit.Case, async: true

  test "the reader greets" do
    assert SkipFixture.Macro.Reader.greeting() == "hello"
  end
end
