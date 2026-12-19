%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/"], excluded: []},
      strict: true,
      checks: %{
        enabled: [
          # This is a typed library: every public function gets a @spec. Credo
          # only checks that one is *present*. Whether it's correct is Dialyzer's
          # job. This check ships disabled, so it has to be enabled here.
          {Credo.Check.Readability.Specs, []},
          {Credo.Check.Design.AliasUsage, priority: :low, if_nested_deeper_than: 2},
          {Credo.Check.Refactor.Nesting, max_nesting: 2},
          {Credo.Check.Refactor.CyclomaticComplexity, max_complexity: 9}
        ],
        disabled: [
          # High friction, pure style, no bugs prevented. Off by choice.
          {Credo.Check.Readability.AliasOrder, []},
          {Credo.Check.Readability.StrictModuleLayout, []}
        ]
      }
    }
  ]
}
