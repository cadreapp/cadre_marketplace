defmodule BreakCore.SlowTest do
  use ExUnit.Case, async: true

  test "takes three seconds" do
    Process.sleep(3_000)
  end
end
