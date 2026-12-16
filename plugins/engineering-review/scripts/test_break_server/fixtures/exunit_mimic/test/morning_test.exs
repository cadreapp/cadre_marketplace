defmodule MimicFixture.MorningTest do
  use ExUnit.Case, async: true

  test "greets the morning at nine" do
    assert {MimicFixture.Greeter.greeting(), MimicFixture.Greeter.time()} ==
             {"good morning", "9:30"}
  end
end
