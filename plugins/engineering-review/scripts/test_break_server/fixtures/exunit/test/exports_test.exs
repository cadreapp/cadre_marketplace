defmodule BreakFixture.ExportsTest do
  use ExUnit.Case, async: true

  alias BreakFixture.Exports.{Keeper, Source}

  test "the keeper shouts the source's label" do
    assert Keeper.shout(%Source{}) == "source!"
  end

  test "a source holds a count only" do
    assert Map.keys(Map.from_struct(%Source{})) == [:count]
  end
end
