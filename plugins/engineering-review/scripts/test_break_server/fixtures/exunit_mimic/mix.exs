defmodule MimicFixture.MixProject do
  use Mix.Project

  def project do
    [
      app: :mimic_fixture,
      version: "0.1.0",
      elixir: "~> 1.20",
      deps: [{:mimic, "~> 2.5", only: :test}]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
