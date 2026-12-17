defmodule BreakAdmin.BannerTest do
  use ExUnit.Case, async: true

  test "the title names the shop" do
    assert BreakAdmin.Banner.title() == "admin of corner shop"
  end
end
