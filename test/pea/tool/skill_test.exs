defmodule Pea.Tool.SkillTest do
  use ExUnit.Case, async: true

  alias Pea.Message
  alias Pea.Tool.Context

  defp skill(name, fields \\ []) do
    struct!(
      %Pea.Skill{name: name, description: "about #{name}", path: "/s/#{name}/SKILL.md", body: ""},
      fields
    )
  end

  defp run(arguments, skills) do
    result =
      Pea.Tool.run(
        Pea.Tool.Skill,
        arguments,
        Context.new(tool_call_id: "c1", opts: [skills: skills])
      )

    {result.error?, Message.text(result)}
  end

  describe "spec/1" do
    test "lists each model-visible skill in the description and the enum" do
      decl =
        Pea.Tool.Skill.spec(
          skills: [skill("pdf"), skill("csv"), skill("hidden", model_invocation: false)]
        )

      assert decl.name == "skill"

      assert decl.description =~ """
             <available_skills>
               <skill>
                 <name>pdf</name>
                 <description>about pdf</description>
                 <location>/s/pdf/SKILL.md</location>
               </skill>
               <skill>
                 <name>csv</name>
                 <description>about csv</description>
                 <location>/s/csv/SKILL.md</location>
               </skill>
             </available_skills>\
             """

      refute decl.description =~ "hidden"
      assert decl.input_schema["properties"]["name"]["enum"] == ["pdf", "csv"]
    end

    test "escapes name, description and path" do
      decl =
        Pea.Tool.Skill.spec(
          skills: [skill("a&b", description: "<b>\"x\"</b>", path: "/s/it's/SKILL.md")]
        )

      assert decl.description =~ "<name>a&amp;b</name>"
      assert decl.description =~ "<description>&lt;b&gt;&quot;x&quot;&lt;/b&gt;</description>"
      assert decl.description =~ "<location>/s/it&apos;s/SKILL.md</location>"
    end

    test "raises with no model-visible skill" do
      for skills <- [[], [skill("hidden", model_invocation: false)]] do
        assert_raise ArgumentError, ~r/no skill the model may invoke/, fn ->
          Pea.Tool.Skill.spec(skills: skills)
        end
      end
    end
  end

  describe "execute/2" do
    test "returns the skill's message text" do
      pdf = skill("pdf", path: "/skills/pdf/SKILL.md", body: "Run `scripts/extract.sh`.")

      assert run(%{"name" => "pdf"}, [skill("csv"), pdf]) ==
               {false,
                """
                <skill name="pdf" location="/skills/pdf/SKILL.md">
                References are relative to /skills/pdf.

                Run `scripts/extract.sh`.
                </skill>\
                """}
    end

    test "refuses a name that is not listed" do
      hidden = skill("hidden", model_invocation: false)

      for name <- ["missing", "hidden"] do
        assert {true, text} = run(%{"name" => name}, [skill("pdf"), hidden])
        assert text =~ "skill: invalid arguments"
      end
    end
  end
end
