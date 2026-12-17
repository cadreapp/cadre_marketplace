defmodule SkipFixture.DeepTest do
  use ExUnit.Case, async: true

  test "the top's limit is 10" do
    assert SkipFixture.Deep.Top.limit() == 10
  end
end
