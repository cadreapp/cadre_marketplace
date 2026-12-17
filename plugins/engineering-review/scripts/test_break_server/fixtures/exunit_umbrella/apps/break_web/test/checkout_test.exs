defmodule BreakWeb.CheckoutTest do
  use ExUnit.Case, async: true

  test "bill adds the tax" do
    assert BreakWeb.Checkout.bill(10) == 12
  end

  test "heading names the shop" do
    assert BreakWeb.Checkout.heading() == "corner shop"
  end

  test "the banner is read from the app's priv" do
    assert File.read!("priv/banner.txt") == "welcome\n"
  end

  test "the tagline is fresh" do
    assert BreakWeb.Checkout.tagline() == "fresh daily"
  end

  test "runs as its own app" do
    assert Mix.Project.config()[:app] == :break_web
  end
end
