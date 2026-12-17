defmodule SkipFixture.Env.Source do
  @unit "kg"
  Application.put_env(:skip_fixture, :env_unit, @unit)
  def unit, do: @unit
end
