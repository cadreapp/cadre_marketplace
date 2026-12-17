defmodule SkipFixture.TermTest do
  use ExUnit.Case, async: true

  test "the reader's unit is the source's" do
    assert SkipFixture.Term.Reader.unit() == SkipFixture.Term.Source.unit()
  end
end
