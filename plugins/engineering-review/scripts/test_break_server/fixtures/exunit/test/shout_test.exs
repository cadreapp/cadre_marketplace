defmodule BreakFixture.ShoutTest do
  use ExUnit.Case, async: true

  test "a string shouts" do
    assert BreakFixture.Shout.shout("hey") == "HEY!"
  end
end
