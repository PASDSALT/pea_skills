defmodule Pea.SkillTest do
  use ExUnit.Case, async: true

  alias Pea.{Message, Skill}

  doctest Pea.Skill

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    {:ok, root: Path.expand(tmp_dir)}
  end

  # Writes `contents` to `<root>/<dir>/SKILL.md` and returns the path.
  defp skill!(root, dir, contents) do
    path = Path.join([root, dir, "SKILL.md"])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, contents)
    path
  end

  # A skill struct with no file behind it.
  defp skill(name, fields \\ []) do
    struct!(
      %Skill{name: name, description: "about #{name}", path: "/s/#{name}/SKILL.md", body: ""},
      fields
    )
  end

  describe "parse/1" do
    test "reads name, description, body and path", %{root: root} do
      path =
        skill!(root, "pdf-tools", """
        ---
        name: pdf-tools
        description: Extract text from PDFs.
        ---

        # PDF tools

        Read `references/formats.md`.
        """)

      assert {:ok, skill, []} = Skill.parse(path)

      assert %Skill{
               name: "pdf-tools",
               description: "Extract text from PDFs.",
               path: ^path,
               body: "# PDF tools\n\nRead `references/formats.md`.",
               model_invocation: true
             } = skill

      assert skill.frontmatter == %{
               "name" => "pdf-tools",
               "description" => "Extract text from PDFs."
             }
    end

    test "expands a relative path", %{root: root} do
      path = skill!(root, "rel", "---\ndescription: d\n---\n")
      relative = Path.relative_to(path, File.cwd!(), force: true)

      assert {:ok, %Skill{path: ^path}, []} = Skill.parse(relative)
    end

    test "takes the directory name when name is absent", %{root: root} do
      path = skill!(root, "from-dir", "---\ndescription: d\n---\nbody\n")

      assert {:ok, %Skill{name: "from-dir"}, []} = Skill.parse(path)
    end

    test "keeps a name that differs from the directory without a warning", %{root: root} do
      path = skill!(root, "dir", "---\nname: other\ndescription: d\n---\n")

      assert {:ok, %Skill{name: "other"}, []} = Skill.parse(path)
    end

    test "reads folded, literal and quoted descriptions", %{root: root} do
      folded = skill!(root, "folded", "---\ndescription: >\n  one\n  two\n---\n")
      literal = skill!(root, "literal", "---\ndescription: |\n  one\n  two\n---\n")
      quoted = skill!(root, "quoted", ~s(---\ndescription: "Use when: a, b"\n---\n))

      assert {:ok, %Skill{description: "one two"}, []} = Skill.parse(folded)
      assert {:ok, %Skill{description: "one\ntwo"}, []} = Skill.parse(literal)
      assert {:ok, %Skill{description: "Use when: a, b"}, []} = Skill.parse(quoted)
    end

    test "keeps every frontmatter field", %{root: root} do
      path =
        skill!(root, "full", """
        ---
        name: full
        description: d
        license: MIT
        allowed-tools: Read Bash
        metadata:
          author: me
          version: "1.0"
        ---
        """)

      assert {:ok, skill, []} = Skill.parse(path)

      assert skill.frontmatter["license"] == "MIT"
      assert skill.frontmatter["allowed-tools"] == "Read Bash"
      assert skill.frontmatter["metadata"] == %{"author" => "me", "version" => "1.0"}
    end

    test "disable-model-invocation: true sets model_invocation to false", %{root: root} do
      hidden =
        skill!(root, "hidden", "---\ndescription: d\ndisable-model-invocation: true\n---\n")

      shown = skill!(root, "shown", "---\ndescription: d\ndisable-model-invocation: false\n---\n")

      assert {:ok, %Skill{model_invocation: false}, []} = Skill.parse(hidden)
      assert {:ok, %Skill{model_invocation: true}, []} = Skill.parse(shown)
    end

    test "reads CRLF line endings and a byte order mark", %{root: root} do
      path = skill!(root, "crlf", "﻿---\r\ndescription: d\r\n---\r\nline one\r\nline two\r\n")

      assert {:ok, %Skill{description: "d", body: "line one\nline two"}, []} = Skill.parse(path)
    end

    test "reads an empty body", %{root: root} do
      path = skill!(root, "empty-body", "---\ndescription: d\n---")

      assert {:ok, %Skill{body: ""}, []} = Skill.parse(path)
    end

    test "a missing file is unreadable", %{root: root} do
      assert Skill.parse(Path.join(root, "nope/SKILL.md")) == {:error, {:unreadable, :enoent}}
    end

    test "a file without frontmatter", %{root: root} do
      path = skill!(root, "plain", "# Just markdown\n")

      assert Skill.parse(path) == {:error, :no_frontmatter}
    end

    test "frontmatter without a closing line", %{root: root} do
      path = skill!(root, "open", "---\ndescription: d\n# body\n")

      assert Skill.parse(path) == {:error, :unclosed_frontmatter}
    end

    test "frontmatter that is not valid YAML", %{root: root} do
      path = skill!(root, "bad-yaml", "---\ndescription: [unclosed\n---\n")

      assert {:error, {:invalid_yaml, message}} = Skill.parse(path)
      assert is_binary(message)
    end

    test "frontmatter that is not a map", %{root: root} do
      list = skill!(root, "list", "---\n- a\n- b\n---\n")
      scalar = skill!(root, "scalar", "---\njust text\n---\n")

      assert Skill.parse(list) == {:error, :frontmatter_not_a_map}
      assert Skill.parse(scalar) == {:error, :frontmatter_not_a_map}
    end

    test "a missing, blank or non-string description", %{root: root} do
      for {dir, yaml} <- [
            {"absent", "name: absent"},
            {"blank", ~s(description: "  ")},
            {"empty", ""},
            {"number", "description: 42"}
          ] do
        path = skill!(root, dir, "---\n#{yaml}\n---\n")
        assert Skill.parse(path) == {:error, :missing_description}, dir
      end
    end
  end

  describe "parse/1 warnings" do
    test "a name over 64 characters", %{root: root} do
      name = String.duplicate("a", 65)
      path = skill!(root, "long", "---\nname: #{name}\ndescription: d\n---\n")

      assert {:ok, %Skill{name: ^name}, [{:name_too_long, 65}]} = Skill.parse(path)
    end

    test "a name with characters outside a-z, 0-9 and -", %{root: root} do
      for name <- ["PDF", "pdf_tools", "pdf tools", "pdf.tools"] do
        path = skill!(root, "chars", ~s(---\nname: "#{name}"\ndescription: d\n---\n))
        assert {:ok, _skill, [:name_invalid_characters]} = Skill.parse(path), name
      end
    end

    test "a name with a leading, trailing or doubled hyphen", %{root: root} do
      for name <- ["-pdf", "pdf-", "pdf--tools"] do
        path = skill!(root, "hyphens", ~s(---\nname: "#{name}"\ndescription: d\n---\n))
        assert {:ok, _skill, [:name_hyphens]} = Skill.parse(path), name
      end
    end

    test "a directory name is checked like a frontmatter name", %{root: root} do
      path = skill!(root, "Bad_Dir", "---\ndescription: d\n---\n")

      assert {:ok, %Skill{name: "Bad_Dir"}, [:name_invalid_characters]} = Skill.parse(path)
    end

    test "a description over 1024 characters", %{root: root} do
      description = String.duplicate("d", 1025)
      path = skill!(root, "wordy", "---\ndescription: #{description}\n---\n")

      assert {:ok, %Skill{description: ^description}, [{:description_too_long, 1025}]} =
               Skill.parse(path)
    end

    test "every warning at once", %{root: root} do
      name = "-" <> String.duplicate("A", 64)
      description = String.duplicate("d", 1100)
      path = skill!(root, "all", ~s(---\nname: "#{name}"\ndescription: #{description}\n---\n))

      assert {:ok, _skill, warnings} = Skill.parse(path)

      assert warnings == [
               {:name_too_long, 65},
               :name_invalid_characters,
               :name_hyphens,
               {:description_too_long, 1100}
             ]
    end
  end

  describe "load/1" do
    defp minimal(name), do: "---\nname: #{name}\ndescription: d\n---\n"

    test "finds skills at any depth, in name order", %{root: root} do
      skill!(root, "b-skill", minimal("b-skill"))
      skill!(root, "a-skill", minimal("a-skill"))
      skill!(root, "group/nested/c-skill", minimal("c-skill"))

      assert {skills, []} = Skill.load(root)
      assert Enum.map(skills, & &1.name) == ["a-skill", "b-skill", "c-skill"]
    end

    test "a directory given as a skill loads that skill", %{root: root} do
      skill!(root, "only", minimal("only"))

      assert {[%Skill{name: "only"}], []} = Skill.load(Path.join(root, "only"))
    end

    test "does not search below a skill", %{root: root} do
      skill!(root, "outer", minimal("outer"))
      skill!(root, "outer/references/inner", minimal("inner"))

      assert {[%Skill{name: "outer"}], []} = Skill.load(root)
    end

    test "skips hidden and node_modules directories", %{root: root} do
      skill!(root, ".hidden/one", minimal("one"))
      skill!(root, "node_modules/two", minimal("two"))
      skill!(root, "three", minimal("three"))

      assert {[%Skill{name: "three"}], []} = Skill.load(root)
    end

    test "ignores a SKILL.md that is a directory", %{root: root} do
      File.mkdir_p!(Path.join(root, "odd/SKILL.md"))

      assert Skill.load(root) == {[], []}
    end

    test "loads directories in the order given", %{root: root} do
      first = Path.join(root, "first")
      second = Path.join(root, "second")
      skill!(second, "z-skill", minimal("z-skill"))
      skill!(first, "a-skill", minimal("a-skill"))

      assert {skills, []} = Skill.load([second, first])
      assert Enum.map(skills, & &1.name) == ["z-skill", "a-skill"]
    end

    test "keeps the first of two skills with one name", %{root: root} do
      first = skill!(Path.join(root, "first"), "pdf", minimal("pdf"))
      second = skill!(Path.join(root, "second"), "pdf", minimal("pdf"))

      assert {[%Skill{path: ^first}], warnings} =
               Skill.load([Path.join(root, "first"), Path.join(root, "second")])

      assert warnings == [{second, {:duplicate_name, first}}]
    end

    test "skips a missing directory", %{root: root} do
      assert Skill.load(Path.join(root, "nope")) == {[], []}
    end

    test "a file given as a directory is a warning", %{root: root} do
      file = Path.join(root, "file.md")
      File.write!(file, "x")

      assert Skill.load(file) == {[], [{file, :not_a_directory}]}
    end

    test "parse warnings and errors carry the file's path", %{root: root} do
      warned = skill!(root, "Warned", "---\ndescription: d\n---\n")
      broken = skill!(root, "broken", "no frontmatter\n")
      skill!(root, "fine", minimal("fine"))

      assert {[%Skill{name: "Warned"}, %Skill{name: "fine"}], warnings} = Skill.load(root)

      assert warnings == [
               {warned, :name_invalid_characters},
               {broken, :no_frontmatter}
             ]
    end

    test "follows a symlink once", %{root: root} do
      skill!(root, "skills/real", minimal("real"))
      File.ln_s!(Path.join(root, "skills"), Path.join(root, "skills/loop"))
      File.ln_s!(Path.join(root, "skills/real"), Path.join(root, "linked"))

      assert {[%Skill{name: "real"}], []} = Skill.load([Path.join(root, "skills"), root])
    end

    test "relative directories expand against the working directory", %{root: root} do
      skill!(root, "rel", minimal("rel"))
      relative = Path.relative_to(root, File.cwd!(), force: true)

      assert {[%Skill{name: "rel", path: path}], []} = Skill.load(relative)
      assert path == Path.join([root, "rel", "SKILL.md"])
    end
  end

  describe "dirs/1" do
    test "each directory once, in order" do
      skills = [skill("pdf"), skill("csv"), %{skill("pdf2") | path: "/s/pdf/other/SKILL.md"}]
      assert Skill.dirs(skills ++ [skill("pdf")]) == ["/s/pdf", "/s/csv", "/s/pdf/other"]
    end
  end

  describe "message/2" do
    test "the exact text" do
      skill = skill("pdf-tools", body: "Run `scripts/extract.sh`.")

      assert Message.text(Skill.message(skill, "extract report.pdf")) == """
             <skill name="pdf-tools" location="/s/pdf-tools/SKILL.md">
             References are relative to /s/pdf-tools.

             Run `scripts/extract.sh`.
             </skill>

             extract report.pdf\
             """
    end

    test "without args ends at the closing tag" do
      message = Skill.message(skill("a", body: "Do it."))

      assert %Message.User{} = message
      assert Message.text(message) =~ ~r/Do it\.\n<\/skill>$/
    end

    test "blank args add nothing" do
      skill = skill("a", body: "Do it.")

      assert Message.text(Skill.message(skill, "  \n")) == Message.text(Skill.message(skill))
    end

    test "runs a hidden skill" do
      message = Skill.message(skill("hidden", model_invocation: false, body: "Secret."))

      assert Message.text(message) =~ "Secret."
    end

    test "escapes the tag's attributes" do
      message = Skill.message(skill(~s(a"b), path: ~s(/s/"x"/SKILL.md)))

      assert Message.text(message) =~
               ~s(<skill name="a&quot;b" location="/s/&quot;x&quot;/SKILL.md">)
    end
  end
end
