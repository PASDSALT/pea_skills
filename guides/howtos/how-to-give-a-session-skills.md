# How to give a session skills

This guide shows how to load skills from disk, give them to the model as a tool, and
run one by name. A skill is a directory with a `SKILL.md` file, in the
[Agent Skills](https://agentskills.io/specification) format.

## Write a skill

Put each skill in its own directory. The directory holds `SKILL.md` and any
files it refers to:

```text
skills/
└── pdf-tools/
    ├── SKILL.md
    └── scripts/
        └── extract.sh
```

`SKILL.md` starts with frontmatter. `description` is required. The model reads
it to decide when to load the skill.

```markdown
---
name: pdf-tools
description: Extract text from PDF files. Use when the user asks about a PDF.
---

# PDF tools

Run `scripts/extract.sh <file>` and read its output.
```

Write paths relative to the skill's directory. The session examples below assume
you supply your own executable `scripts/extract.sh` inside `skills/pdf-tools/`, a
sample `report.pdf` in the session's workspace, and a local Messages server such
as Splash serving `unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_M` on port `8000`.

## Load the skills

`Pea.Skill.load/1` reads every skill under the directories you pass:

```elixir
{skills, warnings} = Pea.Skill.load(["skills", Path.expand("~/.agents/skills")])

for {path, reason} <- warnings do
  IO.warn("#{path}: #{inspect(reason)}")
end
```

A skill that fails to parse is a warning and is left out. Two skills with one
name keep the first. See `t:Pea.Skill.load_warning/0` for every reason.

## Start the session

Pass the skills to `Pea.Tool.Skill`. Give the model a tool that runs commands too:

```elixir
model = Pea.Model.new(Pea.API.LocalMessages, "unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_M")

{:ok, session} =
  Pea.start_session(
    model: model,
    system: "You are a careful assistant.",
    tools: [{Pea.Tool.Skill, skills: skills}, Pea.Tool.Read, Pea.Tool.Bash]
  )

:ok = Pea.send(session, "What does report.pdf say about Q3?")
```

The `skill` tool's description lists each skill's name, description and path.
The model calls `skill` with a name when a task matches, and gets the body back.

To list a skill only for explicit runs, set `disable-model-invocation: true` in
its frontmatter.

## Run a skill by name

`Pea.Skill.message/2` builds a user message with the skill's body and your
arguments:

```elixir
skill = Enum.find(skills, &(&1.name == "pdf-tools"))

:ok = Pea.send(session, Pea.Skill.message(skill, "summarise report.pdf"))
```

The message is an ordinary user message. It goes into the session log like any
other.

## Mount skills in an env

A skill's scripts and references run inside the session's env. When using an
isolated `Pea.Env` driver that restricts host filesystem access (such as
[pea_env_bubblewrap](https://github.com/PASDSALT/pea_env_bubblewrap) or your own
`Pea.Env` implementation), pass `Pea.Skill.dirs/1` as `:read_only` paths so the model can
read and run skill files inside the env:

```elixir
{:ok, session} =
  Pea.start_session(
    model: model,
    tools: [{Pea.Tool.Skill, skills: skills}, Pea.Tool.Read, Pea.Tool.Bash],
    # Requires the separate pea_env_bubblewrap package.
    env: {Pea.Env.Bubblewrap, read_only: Pea.Skill.dirs(skills)}
  )
```

## Give an agent type skills

A subagent starts with no tools from its parent. Add the skill tool to its type:

```elixir
{Pea.Tool.Agent,
 types: %{
   "pdf" => [
     description: "Reads PDFs and reports what they say.",
     tools: [
       {Pea.Tool.Skill, skills: Enum.filter(skills, &(&1.name == "pdf-tools"))},
       Pea.Tool.Read,
       Pea.Tool.Bash
     ]
   ]
 }}
```

See [How to run a subagent](https://github.com/PASDSALT/pea/blob/v0.2.0/guides/howtos/how-to-run-a-subagent.md).
