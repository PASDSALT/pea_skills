defmodule PeaSkills.MixProject do
  use Mix.Project

  def project do
    [
      app: :pea_skills,
      version: "0.2.0",
      description: "Load Agent Skills and make them available to Pea sessions.",
      source_url: "https://github.com/PASDSALT/pea_skills",
      package: [
        licenses: ["MIT"],
        links: %{
          "GitHub" => "https://github.com/PASDSALT/pea_skills",
          "Changelog" => "https://github.com/PASDSALT/pea_skills/blob/main/CHANGELOG.md"
        },
        files: ~w(lib mix.exs README.md CHANGELOG.md LICENSE .formatter.exs guides)
      ],
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      dialyzer: dialyzer(),
      aliases: aliases(),
      name: "Pea.Skills",
      docs: &docs/0
    ]
  end

  def cli do
    # `mix check` runs `mix test`, which must not run in :dev.
    [preferred_envs: [check: :test]]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:pea, "~> 0.2.0"},
      # SKILL.md frontmatter.
      {:yaml_elixir, "~> 2.13.1"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      # :test too, so the `docs` step of `mix check` (preferred env: test) can run.
      {:ex_doc, "~> 0.40.3", only: [:dev, :test], runtime: false}
    ]
  end

  # The gate every step has to pass. Dialyzer is last because it's the slowest.
  defp aliases do
    [
      check: [
        "format --check-formatted",
        "compile --warnings-as-errors",
        "credo --strict",
        "docs --warnings-as-errors",
        "test",
        "dialyzer"
      ]
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v0.2.0",
      extras: [
        "README.md",
        "CHANGELOG.md",
        "guides/howtos/how-to-give-a-session-skills.md"
      ],
      groups_for_extras: [
        "How-to guides": ~r"guides/howtos/"
      ]
    ]
  end

  defp dialyzer do
    [
      plt_file: {:no_warn, "priv/plts/project.plt"},
      plt_core_path: "priv/plts",
      plt_add_apps: [:ex_unit],
      flags: [:error_handling, :unmatched_returns, :extra_return, :missing_return]
    ]
  end
end
