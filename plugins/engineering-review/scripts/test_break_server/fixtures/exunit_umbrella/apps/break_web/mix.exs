defmodule BreakWeb.MixProject do
  use Mix.Project

  def project do
    [
      app: :break_web,
      version: "0.1.0",
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.20",
      deps: [{:break_core, in_umbrella: true}]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
