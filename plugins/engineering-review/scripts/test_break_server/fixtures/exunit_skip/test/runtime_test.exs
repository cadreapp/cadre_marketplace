defmodule SkipFixture.RuntimeTest do
  use ExUnit.Case, async: true

  test "the reader relays the source's word" do
    assert SkipFixture.Runtime.Reader.word() == "alpha"
    assert SkipFixture.Runtime.Reader.name() == "relay"
  end
end
