defmodule SkipFixture.VerifyTest do
  use ExUnit.Case, async: true

  test "the source has rules" do
    assert SkipFixture.Verify.Source.rules() != []
  end
end
