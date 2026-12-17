defmodule BreakAdmin.FeatureTest do
  use ExUnit.Case, async: true

  test "prices have no discount" do
    refute BreakAdmin.Feature.discounts?()
  end
end
