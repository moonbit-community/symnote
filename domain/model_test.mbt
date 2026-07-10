///|
test "notebook model round-trips through JSON" {
  let notebook = @domain.new_notebook("notebook-1", 42L, title="Algebra")
  let cells = notebook.cells.copy()
  cells.push(
    @domain.new_math_cell(
      "cell-1",
      1,
      "x + x",
      @domain.Success({
        input: "x + x",
        parsed: "x + x",
        output: "2*x",
        latex: "2 x",
        structural: "Mul(2, x)",
      }),
      3,
      43L,
    ),
  )
  let original = { ..notebook, cells, updated_at: 43L }
  let decoded : @domain.Notebook = @json.from_json(original.to_json())
  assert_true(decoded == original)
  let summary = @domain.notebook_summary(decoded)
  assert_eq(summary.cell_count, 1)
  assert_eq(summary.preview, "x + x")
  assert_false(summary.has_error)
}

///|
test "inferred titles are bounded" {
  let title = @domain.inferred_title(
    "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz",
  )
  assert_true(title.length() <= 51)
  assert_true(title.has_suffix("..."))
}

///|
test "inferred titles preserve unicode character boundaries" {
  let source = "a" + "🧮".repeat(48)
  let title = @domain.inferred_title(source)
  assert_eq(title, "a" + "🧮".repeat(47) + "...")
}

///|
test "inferred titles use the first markdown heading" {
  let title = @domain.inferred_title(
    "## Research note\n\nA useful identity is $e^{i\\pi}+1=0$.",
  )
  assert_eq(title, "Research note")
}

///|
test "markdown cells do not carry symbolic responses" {
  let cell = @domain.new_markdown_cell(
    "cell-text-1", 1, "# Polynomial notes", 44L,
  )
  assert_true(@domain.cell_kind(cell) is @domain.Markdown)
  assert_eq(cell.source, "# Polynomial notes")
  assert_true(cell.response is None)
}

///|
test "markdown notebook previews omit heading syntax" {
  let notebook = @domain.new_notebook("notebook-preview", 45L)
  let cells = [
    @domain.new_markdown_cell(
      "cell-text-preview", 1, "## Polynomial notes\n\nFactorization details.", 46L,
    ),
  ]
  let summary = @domain.notebook_summary({ ..notebook, cells, })
  assert_eq(summary.preview, "Polynomial notes")
}

///|
test "deleting a notebook cell preserves order" {
  let notebook = @domain.new_notebook("notebook-2", 10L)
  let cells = [
    @domain.new_markdown_cell("intro", 1, "Introduction", 11L),
    @domain.new_markdown_cell("details", 2, "Details", 12L),
  ]
  let with_cells = { ..notebook, cells, }
  let updated = @domain.delete_notebook_cell(with_cells, "intro", 20L)
  assert_eq(updated.cells.length(), 1)
  assert_eq(updated.cells[0].id, "details")
  assert_eq(updated.cells[0].index, 1)
  assert_eq(updated.updated_at, 20L)
}

///|
test "replacing a notebook cell keeps neighboring content" {
  let notebook = @domain.new_notebook("notebook-3", 10L)
  let original = @domain.new_markdown_cell("intro", 1, "Draft", 11L)
  let neighbor = @domain.new_markdown_cell("details", 2, "Keep me", 12L)
  let with_cells = { ..notebook, cells: [original, neighbor] }
  let replacement = { ..original, source: "Revised" }
  let updated = @domain.replace_notebook_cell(with_cells, replacement, 20L)
  assert_eq(updated.cells[0].source, "Revised")
  assert_eq(updated.cells[1].source, "Keep me")
  assert_eq(updated.updated_at, 20L)
}

///|
test "legacy notebook cells decode as math" {
  let legacy =
    #|{"schema_version":1,"id":"legacy","title":"Legacy","pinned":false,"archived":false,"created_at":"10","updated_at":"11","cells":[{"id":"cell-1","index":1,"source":"x+x","operation":"simplify","response":["Success",{"input":"x+x","parsed":"2*x","output":"2*x","latex":"2 x","structural":"(* 2 sym:x)"}],"elapsed_ms":1,"created_at":"11"}]}
  let notebook : @domain.Notebook = @json.from_json(@json.parse(legacy))
  assert_eq(notebook.cells.length(), 1)
  assert_true(@domain.cell_kind(notebook.cells[0]) is @domain.Math)
  assert_true(notebook.cells[0].response is Some(_))
}
