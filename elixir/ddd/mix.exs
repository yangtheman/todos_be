defmodule TodosDdd.MixProject do
  use Mix.Project

  def project do
    [
      app: :todos_ddd,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # Tests exercise pure modules only, so skip booting the HTTP server.
      aliases: [test: "test --no-start"]
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {TodosDdd.Application, []}
    ]
  end

  defp deps do
    [
      {:plug, "~> 1.16"},
      {:bandit, "~> 1.5"},
      {:jason, "~> 1.4"},
      {:exqlite, "~> 0.27"},
      {:redix, "~> 1.5"}
    ]
  end
end
