defmodule SkipFixture.TypedTest do
  use ExUnit.Case, async: true

  test "the reader shouts the source's word" do
    assert SkipFixture.Typed.Reader.shout(1) == "w1!"
  end
end
