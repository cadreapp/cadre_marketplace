defmodule SkipFixture.EnvTest do
  use ExUnit.Case, async: true

  test "the reader's unit is the source's" do
    assert SkipFixture.Env.Reader.unit() == SkipFixture.Env.Source.unit()
  end
end
