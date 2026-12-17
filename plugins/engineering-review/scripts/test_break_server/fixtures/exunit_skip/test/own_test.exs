defmodule SkipFixture.OwnTest do
  use ExUnit.Case, async: true

  test "the reader's limit is the source's" do
    assert SkipFixture.Own.Reader.limit() == SkipFixture.Own.Source.limit()
  end
end
