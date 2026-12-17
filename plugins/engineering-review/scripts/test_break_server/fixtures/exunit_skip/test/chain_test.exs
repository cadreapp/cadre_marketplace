defmodule SkipFixture.ChainTest do
  use ExUnit.Case, async: true

  test "the reader describes its argument, with or without the plugin" do
    assert SkipFixture.Chain.Reader.described() =~ "1"
  end
end
