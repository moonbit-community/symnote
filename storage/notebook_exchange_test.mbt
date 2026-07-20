///|
fn exchange_test_root(label : String) -> String {
  "/tmp/symnote-exchange-\{label}-\{@storage.now_millis()}"
}

///|
test "native notebook export imports as an independent copy" {
  let root = exchange_test_root("native")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let original = @storage.bootstrap().active_notebook
  let cells = [
    @domain.new_markdown_cell(
      "intro",
      1,
      "## Polynomial identities\n\nA short derivation.",
      @storage.now_millis(),
    ),
    @domain.new_math_cell(
      "calculation",
      2,
      "(x + 1)^2",
      @domain.Success({
        input: "(x + 1)^2",
        parsed: "(x + 1)^2",
        output: "x^2 + 2*x + 1",
        latex: "x^{2} + 2 x + 1",
        structural: "Add(Pow(x, 2), Mul(2, x), 1)",
      }),
      4,
      @storage.now_millis(),
    ),
  ]
  let saved = @storage.save_notebook({
    ..original,
    title: "Polynomial identities",
    pinned: true,
    cells,
  })
  let path = @storage.export_notebook(saved.id, "symnote")
  assert_true(path.has_suffix("polynomial-identities.symnote.json"))
  assert_true(@fs.path_exists(path))
  let imported = @storage.import_notebook(
    "polynomial-identities.symnote.json",
    @fs.read_file_to_string(path),
  )
  assert_true(imported.id != saved.id)
  assert_eq(imported.title, saved.title)
  assert_false(imported.pinned)
  assert_false(imported.archived)
  assert_eq(imported.cells.length(), 2)
  assert_true(imported.cells[0].id != saved.cells[0].id)
  assert_eq(imported.cells[0].source, saved.cells[0].source)
  assert_true(imported.cells[1].response == saved.cells[1].response)
  assert_eq(@storage.load_index().length(), 2)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "markdown notebook export is readable and preserves rendered math" {
  let root = exchange_test_root("markdown-export")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let original = @storage.bootstrap().active_notebook
  let cells = [
    @domain.new_markdown_cell(
      "intro",
      1,
      "A note about a useful identity.",
      @storage.now_millis(),
    ),
    @domain.new_math_cell(
      "calculation",
      2,
      "exp(i*pi) + 1",
      @domain.Success({
        input: "exp(i*pi) + 1",
        parsed: "exp(i*pi) + 1",
        output: "0",
        latex: "0",
        structural: "Integer(0)",
      }),
      2,
      @storage.now_millis(),
    ),
    @domain.new_math_cell(
      "fenced-source",
      3,
      "literal ```` fence",
      @domain.Success({
        input: "literal ```` fence",
        parsed: "literal ```` fence",
        output: "literal fence",
        latex: "",
        structural: "Symbol(literal_fence)",
      }),
      1,
      @storage.now_millis(),
    ),
  ]
  let saved = @storage.save_notebook({
    ..original,
    title: "Euler / Identity",
    cells,
  })
  let path = @storage.export_notebook(saved.id, "markdown")
  assert_true(path.has_suffix("euler-identity.md"))
  let markdown = @fs.read_file_to_string(path)
  assert_true(markdown.has_prefix("# Euler / Identity\n"))
  assert_true(markdown.contains("A note about a useful identity."))
  assert_true(markdown.contains("```symbit\nexp(i*pi) + 1\n```"))
  assert_true(markdown.contains("$$\n0\n$$"))
  assert_true(markdown.contains("`````symbit\nliteral ```` fence\n`````"))
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "notebook export truncates long filenames" {
  let root = exchange_test_root("long-filename")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let original = @storage.bootstrap().active_notebook
  let saved = @storage.save_notebook({ ..original, title: "数学".repeat(100) })
  let path = @storage.export_notebook(saved.id, "symnote")
  let mut basename = ""
  for part in path.split("/") {
    if part != "" {
      basename = part.to_owned()
    }
  }
  assert_true(@fs.path_exists(path))
  assert_true(basename.char_length() <= 70)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "markdown import creates a new markdown notebook" {
  let root = exchange_test_root("markdown-import")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let existing = @storage.bootstrap().active_notebook
  let source = "# Fourier notes\n\nThe transform of $e^{-x^2}$ is Gaussian."
  let imported = @storage.import_notebook("fourier-notes.md", source)
  assert_true(imported.id != existing.id)
  assert_eq(imported.title, "Fourier notes")
  assert_eq(imported.cells.length(), 1)
  assert_true(@domain.cell_kind(imported.cells[0]) is @domain.Markdown)
  assert_eq(
    imported.cells[0].source,
    "The transform of $e^{-x^2}$ is Gaussian.",
  )
  assert_eq(@storage.load_index().length(), 2)
  let path = @storage.export_notebook(imported.id, "markdown")
  let roundtrip = @fs.read_file_to_string(path)
  assert_true(
    roundtrip.has_prefix(
      "# Fourier notes\n\nThe transform of $e^{-x^2}$ is Gaussian.",
    ),
  )
  assert_false(roundtrip.contains("# Fourier notes\n\n# Fourier notes"))
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "markdown import without an h1 keeps the document intact" {
  let root = exchange_test_root("markdown-filename")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let _ = @storage.bootstrap()
  let source = "An opening paragraph.\n\n## Details\n\nNothing is discarded."
  let imported = @storage.import_notebook("Analysis draft.markdown", source)
  assert_eq(imported.title, "Analysis draft")
  assert_eq(imported.cells.length(), 1)
  assert_true(@domain.cell_kind(imported.cells[0]) is @domain.Markdown)
  assert_eq(imported.cells[0].source, source)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "invalid native notebook import leaves the index unchanged" {
  let root = exchange_test_root("invalid-native")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let existing = @storage.bootstrap().active_notebook
  let exported = @storage.export_notebook(existing.id, "symnote")
  let invalid = @fs.read_file_to_string(exported).replace_all(
    old="symnote-notebook",
    new="another-format",
  )
  try {
    let _ = @storage.import_notebook("notes.symnote.json", invalid)
  } catch {
    _ => ()
  } noraise {
    _ => fail("expected invalid native notebook import to fail")
  }
  let items = @storage.load_index()
  assert_eq(items.length(), 1)
  assert_eq(items[0].id, existing.id)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "unsupported notebook import leaves existing notebooks untouched" {
  let root = exchange_test_root("invalid")
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let existing = @storage.bootstrap().active_notebook
  try {
    let _ = @storage.import_notebook("notes.txt", "not a notebook")
  } catch {
    _ => ()
  } noraise {
    _ => fail("expected unsupported notebook import to fail")
  }
  let items = @storage.load_index()
  assert_eq(items.length(), 1)
  assert_eq(items[0].id, existing.id)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}
