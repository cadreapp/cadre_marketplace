defmodule SkipFixture.TaskTest do
  use ExUnit.Case, async: true

  test "the reader's size is 3" do
    assert SkipFixture.Task.Reader.size() == 3
  end
end
