defmodule BreakCore.Stamp do
  @moduledoc false

  # Mix asks this before each compile of break_core, from its folder, where
  # the file is, as Gettext's backend asks whether its .po files changed.
  def __mix_recompile__?, do: not File.exists?("priv/word.txt")
end
