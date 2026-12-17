defmodule BreakAdmin.PriceTag do
  @moduledoc false

  # Names BreakCore.Price at compile time only, as a dispatch table does:
  # its type check reads Price's signatures, which break_core's compile
  # just wrote.
  for price <- [BreakCore.Price] do
    def tag, do: unquote(price).currency() <> "!"
  end
end
