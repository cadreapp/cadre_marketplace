defmodule SkipFixture.PathTest do
  use ExUnit.Case, async: true

  test "the reader's limit is 10" do
    assert SkipFixture.Path.Reader.limit() == 10
  end
end
