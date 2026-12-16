defimpl BreakFixture.Shout, for: BitString do
  def shout(value), do: String.upcase(value) <> "!"
end
