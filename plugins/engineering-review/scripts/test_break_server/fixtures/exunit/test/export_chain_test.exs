defmodule BreakFixture.ExportChainTest do
  use ExUnit.Case, async: true

  alias BreakFixture.Exports.{ChainA, ChainB, ChainC}

  test "chain b holds chain a's fields" do
    assert Map.keys(Map.from_struct(%ChainB{})) == [:a]
  end

  test "each link knows the one before" do
    assert ChainB.a?(%ChainA{})
    assert ChainC.b?(%ChainB{})
  end
end
