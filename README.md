# Pea.Skills

**Pea.Skills** adds [Agent Skills](https://agentskills.io/specification) support to [Pea](https://github.com/PASDSALT/pea) (Pat's Elixir Agent). It discovers and parses reusable `SKILL.md` instruction packages from disk (`Pea.Skill`), exposes them to a model on demand through a Pea tool (`Pea.Tool.Skill`), and formats explicit skill runs as ordinary user messages.

Instead of stuffing every specialized workflow into one oversized system prompt, skills stay on disk until needed: the model sees only a compact index of each skill's name, description, and path, and loads the full instructions only when a task actually matches.

> **Note:** Pea.Skills loads and serves skill instructions—it does not bundle skills of its own or execute scripts. If a skill tells the model to run helper scripts or read reference files in its directory, pair `Pea.Tool.Skill` with file and shell tools such as `Pea.Tool.Read` and `Pea.Tool.Bash` (and mount `Pea.Skill.dirs/1` read-only when running inside an isolated `Pea.Env`).

## Why this exists

Once an agent handles more than one kind of task, it accumulates specialized procedures—how to work with PDFs, follow a project's release checklist, query an internal CLI, or review a specific subsystem. Handling those workflows naively runs into two problems:

- **Context bloat.** Pasting every procedure into the system prompt burns tokens on every turn and clutters the model's context with instructions that do not apply to the current task.
- **Trapped prompt logic.** Hardcoding task instructions inside each Elixir application makes it awkward to reuse workflows across repositories, users, and different coding agents.

The [Agent Skills specification](https://agentskills.io/specification) packages each workflow as a plain directory containing a `SKILL.md` file (YAML frontmatter plus Markdown instructions) alongside any supporting scripts or reference files. Pea.Skills brings that format to Pea with progressive disclosure—advertising only short summaries up front and loading full instructions on demand—while keeping YAML parsing and skill conventions out of Pea's core library.

## How it works

Pea.Skills provides two modules:

- **Loading and formatting skills (`Pea.Skill`).** `Pea.Skill.load/1` scans one or more directories (skipping hidden `.` directories and `node_modules`, and following symlinks without looping) for `SKILL.md` files, parses their YAML frontmatter and Markdown body, deduplicates by name (first directory wins), and returns `{skills, warnings}` so broken or duplicate skills are reported without crashing startup. `Pea.Skill.parse/1` reads a single file, `Pea.Skill.message/2` builds a `<skill>` user message for explicit invocations, and `Pea.Skill.dirs/1` returns the unique skill directories to pass to an isolated `Pea.Env`.
- **On-demand loading for the model (`Pea.Tool.Skill`).** Implements `Pea.Tool` (with `:parallel` execution). Its tool description lists every model-visible skill's name, description, and location inside `<available_skills>` and restricts the `"name"` argument to an enum of those skills. When the model calls the `skill` tool, it gets back the skill's `<skill>` body and base directory so it can resolve relative script or reference paths. Setting `disable-model-invocation: true` in a skill's frontmatter hides it from the model while keeping it available for explicit runs via `Pea.Skill.message/2`.

## Try it

Requires Elixir 1.20 or later (tested on Elixir 1.20.4 and Erlang/OTP 29).

### Install

Add `:pea` and `:pea_skills` to your `mix.exs` dependencies:

```elixir
def deps do
  [
    {:pea, github: "PASDSALT/pea", tag: "v0.1.0"},
    {:pea_skills, github: "PASDSALT/pea_skills", tag: "v0.1.0"}
  ]
end
```

### Offline quickstart (no `llama-server` or API keys needed)

This self-contained snippet writes a temporary `SKILL.md`, loads it with `Pea.Skill.load/1`, starts a Pea session configured with `Pea.Tool.Skill`, and calls the tool directly via `Pea.Tool.run/3` to print the skill's formatted instructions. It makes no model calls and needs no running `llama-server` or API credentials:

```elixir
root =
  Path.join(System.tmp_dir!(), "pea-skills-#{System.pid()}-#{System.unique_integer([:positive])}")

File.mkdir!(root)

try do
  dir = Path.join(root, "plain-language")
  File.mkdir!(dir)

  File.write!(Path.join(dir, "SKILL.md"), """
  ---
  name: plain-language
  description: Rewrite a sentence in plain English.
  ---
  Use short sentences and explain uncommon terms.
  """)

  {[skill], []} = Pea.Skill.load(root)
  tool = {Pea.Tool.Skill, skills: [skill]}
  model = Pea.Model.new(Pea.API.LlamaCpp, "qwen3-8b")
  {:ok, session} = Pea.start_session(model: model, tools: [tool])

  try do
    context = Pea.Tool.Context.new(tool_call_id: "demo", opts: [skills: [skill]])
    result = Pea.Tool.run(Pea.Tool.Skill, %{"name" => "plain-language"}, context)
    false = result.error?
    true = Pea.Message.text(result) == Pea.Message.text(Pea.Skill.message(skill))
    IO.puts(Pea.Message.text(result))
  after
    Pea.stop_session(session)
  end
after
  File.rm_rf!(root)
end
```

In a live session backed by a model, call `Pea.send/2` with a user prompt to let the model invoke the `skill` tool on its own, or pass `Pea.Skill.message(skill, args)` to run a skill explicitly. See [How to give a session skills](guides/howtos/how-to-give-a-session-skills.md) for a full walkthrough covering multi-directory loading, explicit runs, read-only env mounts, and subagent presets.

### Run the test suite

From a checkout of this repository, install locked dependencies and run the test suite or full quality gate:

```sh
mix deps.get --check-locked
mix test
mix check
```

- `mix test` runs the offline test suite (44 tests and 1 doctest across 2 test files) using temporary directories—no network access, local model server, or API keys are required.
- `mix check` runs formatting (`format --check-formatted`), strict compilation (`compile --warnings-as-errors`), `credo --strict`, ExDoc (`docs --warnings-as-errors`), `mix test`, and Dialyzer.

## Guides

- [How to give a session skills](guides/howtos/how-to-give-a-session-skills.md)

## License and dependencies

The MIT License covers Pea.Skills's original code, tests, and documentation in this repository.

Mix fetches dependencies separately, each under its own license:

- **Runtime:** [pea](https://github.com/PASDSALT/pea) (MIT, pinned at `v0.1.0`) and [yaml_elixir](https://hex.pm/packages/yaml_elixir) (MIT, with transitive dependency [yamerl](https://hex.pm/packages/yamerl), BSD 2-Clause), along with Pea's Hex dependencies.
- **Development and test:** [credo](https://hex.pm/packages/credo) (MIT), [dialyxir](https://hex.pm/packages/dialyxir) (Apache 2.0), and [ex_doc](https://hex.pm/packages/ex_doc) (Apache 2.0).
