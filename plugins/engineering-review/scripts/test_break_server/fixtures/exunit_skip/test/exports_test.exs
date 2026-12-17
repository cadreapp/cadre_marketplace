defmodule SkipFixture.ExportsTest do
  use ExUnit.Case, async: true

  test "the host describes its argument, with or without the plugin" do
    assert SkipFixture.Exports.Host.describe(1) =~ "1"
  end
end
