defmodule SkipFixture.Term.Source do
  @unit "kg"
  :persistent_term.put({__MODULE__, :unit}, @unit)
  def unit, do: @unit
end
