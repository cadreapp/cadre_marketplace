defmodule SkipFixture.BodyTest do
  use ExUnit.Case, async: true

  test "the reader's limit is 10" do
    assert SkipFixture.Body.Reader.limit() == 10
  end
end
