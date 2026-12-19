defmodule Pea.Skill do
  @moduledoc """
  A skill read from a `SKILL.md` file.

  A skill is a directory with a `SKILL.md` file. The file starts with YAML
  frontmatter. The Markdown after it is the body. The format is the
  [Agent Skills specification](https://agentskills.io/specification).

  ```markdown
  ---
  name: pdf-tools
  description: Extract text and tables from PDF files. Use when reading PDFs.
  ---

  # PDF tools

  Read `references/formats.md` before converting a document.
  ```

  `parse/1` reads one file:

      {:ok, skill, []} = Pea.Skill.parse("/home/me/.agents/skills/pdf-tools/SKILL.md")

      skill.name               #=> "pdf-tools"
      skill.path               #=> "/home/me/.agents/skills/pdf-tools/SKILL.md"
      skill.model_invocation   #=> true

  `load/1` reads every skill under one or more directories:

      {skills, warnings} = Pea.Skill.load("/home/me/.agents/skills")

  `Pea.Tool.Skill` lists them for the model:

      Pea.start_session(model: model, tools: [{Pea.Tool.Skill, skills: skills}])

  ## Fields

    * `:name` - the frontmatter `name`, or the directory name when it is absent.
    * `:description` - the frontmatter `description`, trimmed.
    * `:path` - the absolute path of the `SKILL.md` file.
    * `:body` - the Markdown after the frontmatter, trimmed.
    * `:model_invocation` - `false` when the frontmatter sets
      `disable-model-invocation: true`. Defaults to `true`.
    * `:frontmatter` - the whole frontmatter as a string-keyed map.
  """

  alias Pea.Message

  @max_name_length 64
  @max_description_length 1024

  @enforce_keys [:name, :description, :path, :body]
  defstruct [:name, :description, :path, :body, model_invocation: true, frontmatter: %{}]

  @typedoc "A skill read from a `SKILL.md` file."
  @type t :: %__MODULE__{
          name: String.t(),
          description: String.t(),
          path: Path.t(),
          body: String.t(),
          model_invocation: boolean(),
          frontmatter: %{optional(String.t()) => term()}
        }

  @typedoc """
  Why a file is not a skill.

    * `{:unreadable, reason}` - the file could not be read. `reason` is a
      `t::file.posix/0`.
    * `:no_frontmatter` - the file does not start with a `---` line.
    * `:unclosed_frontmatter` - no `---` line closes the frontmatter.
    * `{:invalid_yaml, message}` - the frontmatter is not valid YAML.
    * `:frontmatter_not_a_map` - the frontmatter is YAML but not a map.
    * `:missing_description` - `description` is absent, blank, or not a string.
  """
  @type error ::
          {:unreadable, File.posix()}
          | :no_frontmatter
          | :unclosed_frontmatter
          | {:invalid_yaml, String.t()}
          | :frontmatter_not_a_map
          | :missing_description

  @typedoc """
  A problem with a skill that still loads.

    * `{:name_too_long, length}` - the name is over 64 characters.
    * `:name_invalid_characters` - the name has characters outside `a-z`, `0-9` and `-`.
    * `:name_hyphens` - the name starts or ends with `-`, or contains `--`.
    * `{:description_too_long, length}` - the description is over 1024 characters.
  """
  @type warning ::
          {:name_too_long, pos_integer()}
          | :name_invalid_characters
          | :name_hyphens
          | {:description_too_long, pos_integer()}

  @typedoc """
  A problem `load/1` found at a path.

  The reason is a `t:warning/0`, a `t:error/0`, `:not_a_directory` for a given
  path that is not a directory, or `{:duplicate_name, path}` for a skill whose
  name the skill at `path` already took.
  """
  @type load_warning ::
          {Path.t(), warning() | error() | :not_a_directory | {:duplicate_name, Path.t()}}

  @doc """
  Loads every skill under one or more directories.

  Returns `{skills, warnings}`. A directory with a `SKILL.md` file is one skill.
  Its subdirectories are not searched. Other directories are searched to any
  depth. Directories whose names start with `.` and `node_modules` directories
  are skipped. Symlinks are followed, and each directory is read once.

  A path that does not exist is skipped. A file that `parse/1` refuses is a
  warning. Two skills with one name keep the first one found. Directories load
  in the order given, and the entries of each in name order.

  ## Examples

      Pea.Skill.load([Path.expand("~/.agents/skills"), ".agents/skills"])
      #=> {[%Pea.Skill{name: "pdf-tools", ...}],
      #    [{"/repo/.agents/skills/pdf-tools/SKILL.md", {:duplicate_name, "/home/me/.agents/skills/pdf-tools/SKILL.md"}}]}
  """
  @spec load(Path.t() | [Path.t()]) :: {[t()], [load_warning()]}
  def load(dirs) when is_list(dirs) do
    {found, warnings, _seen} =
      Enum.reduce(dirs, {[], [], MapSet.new()}, fn dir, {found, warnings, seen} ->
        root(Path.expand(dir), found, warnings, seen)
      end)

    {skills, duplicates} = unique(Enum.reverse(found))
    {skills, Enum.reverse(warnings) ++ duplicates}
  end

  def load(dir) when is_binary(dir), do: load([dir])

  defp root(dir, found, warnings, seen) do
    case File.stat(dir) do
      {:ok, %File.Stat{type: :directory}} -> scan(dir, found, warnings, seen)
      {:ok, _stat} -> {found, [{dir, :not_a_directory} | warnings], seen}
      {:error, :enoent} -> {found, warnings, seen}
      {:error, reason} -> {found, [{dir, {:unreadable, reason}} | warnings], seen}
    end
  end

  # `found` and `warnings` are built in reverse. `seen` holds the device and inode of
  # every directory read, which stops symlink loops.
  defp scan(dir, found, warnings, seen) do
    with {:ok, stat} <- File.stat(dir),
         false <- MapSet.member?(seen, {stat.major_device, stat.inode}),
         seen = MapSet.put(seen, {stat.major_device, stat.inode}),
         {:ok, entries} <- File.ls(dir) do
      read_dir(dir, entries, {found, warnings, seen})
    else
      true -> {found, warnings, seen}
      {:error, reason} -> {found, [{dir, {:unreadable, reason}} | warnings], seen}
    end
  end

  defp read_dir(dir, entries, acc) do
    skill_md = Path.join(dir, "SKILL.md")

    if "SKILL.md" in entries and File.regular?(skill_md),
      do: add_skill(skill_md, acc),
      else: descend(dir, entries, acc)
  end

  defp add_skill(path, {found, warnings, seen}) do
    case parse(path) do
      {:ok, skill, skill_warnings} ->
        {[skill | found], Enum.reverse(Enum.map(skill_warnings, &{path, &1}), warnings), seen}

      {:error, reason} ->
        {found, [{path, reason} | warnings], seen}
    end
  end

  defp descend(dir, entries, acc) do
    entries
    |> Enum.sort()
    |> Enum.reject(&skipped?/1)
    |> Enum.map(&Path.join(dir, &1))
    |> Enum.filter(&File.dir?/1)
    |> Enum.reduce(acc, fn sub, {found, warnings, seen} -> scan(sub, found, warnings, seen) end)
  end

  defp skipped?(name), do: String.starts_with?(name, ".") or name == "node_modules"

  defp unique(skills) do
    {kept, duplicates, _by_name} =
      Enum.reduce(skills, {[], [], %{}}, fn skill, {kept, duplicates, by_name} ->
        case Map.fetch(by_name, skill.name) do
          {:ok, first} ->
            {kept, [{skill.path, {:duplicate_name, first}} | duplicates], by_name}

          :error ->
            {[skill | kept], duplicates, Map.put(by_name, skill.name, skill.path)}
        end
      end)

    {Enum.reverse(kept), Enum.reverse(duplicates)}
  end

  @doc """
  Returns the directory of each skill, once each, in order.

  Pass them as an env's `:read_only` paths. The model can then read and run a
  skill's files inside the env.

  ## Examples

      iex> Pea.Skill.dirs([
      ...>   %Pea.Skill{name: "pdf", description: "d", path: "/skills/pdf/SKILL.md", body: ""},
      ...>   %Pea.Skill{name: "csv", description: "d", path: "/skills/csv/SKILL.md", body: ""}
      ...> ])
      ["/skills/pdf", "/skills/csv"]

      {:ok, session} =
        Pea.start_session(
          model: model,
          tools: [{Pea.Tool.Skill, skills: skills}, Pea.Tool.Bash],
          env: {Pea.Env.Bubblewrap, read_only: Pea.Skill.dirs(skills)}
        )
  """
  @spec dirs([t()]) :: [Path.t()]
  def dirs(skills) when is_list(skills) do
    skills |> Enum.map(&Path.dirname(&1.path)) |> Enum.uniq()
  end

  @doc """
  Builds a user message that runs a skill.

  The message holds the skill's body inside a `<skill>` tag, with its path and
  directory. `args` follow the tag after a blank line.

  ## Examples

      skill = %Pea.Skill{
        name: "pdf-tools",
        description: "Extract text from PDFs.",
        path: "/skills/pdf-tools/SKILL.md",
        body: "Run `scripts/extract.sh`."
      }

      Pea.send(session, Pea.Skill.message(skill, "extract report.pdf"))

  The message text is:

  ```text
  <skill name="pdf-tools" location="/skills/pdf-tools/SKILL.md">
  References are relative to /skills/pdf-tools.

  Run `scripts/extract.sh`.
  </skill>

  extract report.pdf
  ```
  """
  @spec message(t(), String.t() | nil) :: Message.User.t()
  def message(%__MODULE__{} = skill, args \\ nil) when is_binary(args) or is_nil(args) do
    block = """
    <skill name="#{escape(skill.name)}" location="#{escape(skill.path)}">
    References are relative to #{Path.dirname(skill.path)}.

    #{skill.body}
    </skill>\
    """

    case args && String.trim(args) do
      blank when blank in [nil, ""] -> Message.user(block)
      args -> Message.user(block <> "\n\n" <> args)
    end
  end

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  @doc """
  Reads a `SKILL.md` file.

  Returns `{:ok, skill, warnings}` or `{:error, reason}`. See `t:warning/0` and
  `t:error/0`.

  ## Examples

      Pea.Skill.parse("skills/pdf-tools/SKILL.md")
      #=> {:ok, %Pea.Skill{name: "pdf-tools", ...}, []}

      Pea.Skill.parse("skills/Bad_Name/SKILL.md")
      #=> {:ok, %Pea.Skill{name: "Bad_Name", ...}, [:name_invalid_characters]}

      Pea.Skill.parse("skills/empty/SKILL.md")
      #=> {:error, :no_frontmatter}
  """
  @spec parse(Path.t()) :: {:ok, t(), [warning()]} | {:error, error()}
  def parse(path) when is_binary(path) do
    path = Path.expand(path)

    with {:ok, contents} <- read(path),
         {:ok, yaml, body} <- split(contents),
         {:ok, frontmatter} <- frontmatter(yaml),
         {:ok, description} <- description(frontmatter) do
      name = name(frontmatter, path)

      skill = %__MODULE__{
        name: name,
        description: description,
        path: path,
        body: String.trim(body),
        model_invocation: frontmatter["disable-model-invocation"] != true,
        frontmatter: frontmatter
      }

      {:ok, skill, name_warnings(name) ++ description_warnings(description)}
    end
  end

  defp read(path) do
    case File.read(path) do
      {:ok, contents} -> {:ok, contents}
      {:error, reason} -> {:error, {:unreadable, reason}}
    end
  end

  defp split(contents) do
    [first | rest] =
      contents
      |> String.trim_leading("﻿")
      |> String.replace(["\r\n", "\r"], "\n")
      |> String.split("\n")

    if fence?(first), do: close(rest), else: {:error, :no_frontmatter}
  end

  defp close(lines) do
    case Enum.find_index(lines, &fence?/1) do
      nil ->
        {:error, :unclosed_frontmatter}

      index ->
        {yaml, [_fence | body]} = Enum.split(lines, index)
        {:ok, Enum.join(yaml, "\n"), Enum.join(body, "\n")}
    end
  end

  defp fence?(line), do: String.trim_trailing(line) == "---"

  defp frontmatter(yaml) do
    case YamlElixir.read_from_string(yaml) do
      {:ok, map} when is_map(map) -> {:ok, map}
      {:ok, _other} -> {:error, :frontmatter_not_a_map}
      {:error, %YamlElixir.ParsingError{message: message}} -> {:error, {:invalid_yaml, message}}
    end
  end

  defp description(%{"description" => description}) when is_binary(description) do
    case String.trim(description) do
      "" -> {:error, :missing_description}
      trimmed -> {:ok, trimmed}
    end
  end

  defp description(_frontmatter), do: {:error, :missing_description}

  defp name(%{"name" => name}, _path) when is_binary(name) and name != "", do: name
  defp name(_frontmatter, path), do: path |> Path.dirname() |> Path.basename()

  defp name_warnings(name) do
    length = String.length(name)

    [
      length > @max_name_length && {:name_too_long, length},
      not Regex.match?(~r/^[a-z0-9-]+$/, name) && :name_invalid_characters,
      (String.starts_with?(name, "-") or String.ends_with?(name, "-") or
         String.contains?(name, "--")) && :name_hyphens
    ]
    |> Enum.filter(& &1)
  end

  defp description_warnings(description) do
    case String.length(description) do
      length when length > @max_description_length -> [{:description_too_long, length}]
      _length -> []
    end
  end
end
