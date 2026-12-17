defmodule SkipFixture.StructTest do
  use ExUnit.Case, async: true

  test "the reader's default has size 1" do
    assert SkipFixture.Struct.Reader.default_size() == 1
  end
end
