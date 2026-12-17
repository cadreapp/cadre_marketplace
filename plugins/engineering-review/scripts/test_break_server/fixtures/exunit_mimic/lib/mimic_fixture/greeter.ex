defmodule MimicFixture.Greeter do
  alias MimicFixture.Clock

  def greeting, do: if(Clock.hour() < 12, do: "good morning", else: "good afternoon")

  def time, do: "#{Clock.hour()}:#{Clock.minute()}"
end
