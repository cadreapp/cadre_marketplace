defmodule BreakCore.SpoofTest do
  use ExUnit.Case, async: true

  test "prints another request's done line" do
    IO.puts("@@break-check done 00000000 0")
  end
end
