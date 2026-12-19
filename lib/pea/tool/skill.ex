defmodule Pea.Tool.Skill do
  @name "skill"

  @moduledoc """
  Loads a skill's instructions by name.

  The tool description lists each skill's name, description and path. The model
  calls the tool with a name and gets the skill's body back.

  ## Options

    * `:skills` - required. `Pea.Skill` structs, as `Pea.Skill.load/1` returns them.
      Skills with `model_invocation: false` are left out. At least one skill must be
      left, or `c:Pea.Tool.spec/1` raises `ArgumentError`.

  ```elixir
  {skills, _warnings} = Pea.Skill.load(Path.expand("~/.agents/skills"))

  {:ok, session} =
    Pea.start_session(
      model: model,
      tools: [{Pea.Tool.Skill, skills: skills}, Pea.Tool.Read, Pea.Tool.Bash]
    )
  ```

  ## Arguments

    * `name` - required. One of the listed skill names.

  ## Result

  The text of `Pea.Skill.message/2` with no args:

  ```text
  <skill name="pdf-tools" location="/skills/pdf-tools/SKILL.md">
  References are relative to /skills/pdf-tools.

  Run `scripts/extract.sh`.
  </skill>
  ```

  The body is the one `Pea.Skill.load/1` read.
  """

  @behaviour Pea.Tool

  alias Pea.API.ToolDecl
  alias Pea.Message
  alias Pea.Tool.Context

  @description """
  Load a skill's instructions by name. Each skill below gives instructions for one kind \
  of task. Call this tool when a task matches a skill's description, then follow the \
  instructions it returns. Resolve relative paths in a skill against its directory.
  """

  @impl Pea.Tool
  def spec(opts) do
    skills = visible!(opts)

    ToolDecl.new(@name, String.trim(@description) <> "\n\n" <> listing(skills), %{
      "type" => "object",
      "properties" => %{
        "name" => %{
          "type" => "string",
          "enum" => Enum.map(skills, & &1.name),
          "description" => "The skill to load."
        }
      },
      "required" => ["name"],
      "additionalProperties" => false
    })
  end

  @impl Pea.Tool
  def options do
    [
      skills: [
        type: {:list, {:struct, Pea.Skill}},
        required: true,
        doc: "The skills the model may load, as `Pea.Skill.load/1` returns them."
      ]
    ]
  end

  @impl Pea.Tool
  def execution_mode, do: :parallel

  @impl Pea.Tool
  def execute(%{"name" => name}, %Context{opts: opts}) do
    skill =
      opts |> Keyword.fetch!(:skills) |> Enum.find(&(&1.name == name and &1.model_invocation))

    {:ok, skill |> Pea.Skill.message() |> Message.text()}
  end

  defp visible!(opts) do
    case opts |> Keyword.fetch!(:skills) |> Enum.filter(& &1.model_invocation) do
      [] -> raise ArgumentError, "#{@name}: :skills has no skill the model may invoke"
      skills -> skills
    end
  end

  defp listing(skills) do
    Enum.join(
      ["<available_skills>" | Enum.map(skills, &entry/1)] ++ ["</available_skills>"],
      "\n"
    )
  end

  defp entry(skill) do
    """
      <skill>
        <name>#{escape(skill.name)}</name>
        <description>#{escape(skill.description)}</description>
        <location>#{escape(skill.path)}</location>
      </skill>\
    """
  end

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end
end
