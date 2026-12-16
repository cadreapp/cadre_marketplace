defmodule MimicFixture.AfternoonTest do
  use ExUnit.Case, async: true
  use Mimic

  alias MimicFixture.{Clock, Greeter}

  test "greets the afternoon at three" do
    stub(Clock, :hour, fn -> 15 end)

    assert {Greeter.greeting(), Greeter.time()} == {"good afternoon", "15:30"}
  end
end
