///|
fn remove_tree(root : String) -> Unit raise {
  for directory in [root + "/notebooks", root + "/exports"] {
    if @fs.path_exists(directory) {
      for name in @fs.read_dir(directory) {
        let path = directory + "/" + name
        if @fs.is_file(path) {
          @fs.remove_file(path)
        }
      }
      @fs.remove_dir(directory)
    }
  }
  if @fs.path_exists(root) {
    for name in @fs.read_dir(root) {
      let path = root + "/" + name
      if @fs.is_file(path) {
        @fs.remove_file(path)
      }
    }
    @fs.remove_dir(root)
  }
}

///|
test "SymNote data root takes precedence and legacy override remains supported" {
  let stamp = @storage.now_millis()
  let root = "/tmp/symnote-data-root-test-\{stamp}"
  let legacy = "/tmp/symgui-data-root-test-\{stamp}"
  @sys.set_env_var("SYMG_UI_DATA_DIR", legacy)
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  assert_eq(@storage.data_root(), root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
  assert_eq(@storage.data_root(), legacy)
  remove_tree(root)
  remove_tree(legacy)
  @sys.unset_env_var("SYMG_UI_DATA_DIR")
}

///|
test "repository persists notebooks and imports its backup" {
  let root = "/tmp/symnote-storage-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap()
  assert_eq(initial.active_notebook.title, "Scratch")
  assert_eq(initial.notebooks.length(), 1)
  let cells = initial.active_notebook.cells.copy()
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
      4,
      @storage.now_millis(),
    ),
  )
  cells.push(
    @domain.new_markdown_cell(
      "cell-2",
      2,
      "# Algebra notes",
      @storage.now_millis(),
    ),
  )
  let saved = @storage.save_notebook({
    ..initial.active_notebook,
    title: "Algebra",
    cells,
  })
  let loaded = @storage.load_notebook(saved.id)
  assert_eq(loaded.title, "Algebra")
  assert_eq(loaded.cells.length(), 2)
  assert_true(@domain.cell_kind(loaded.cells[1]) is @domain.Markdown)
  let backup_path = @storage.export_backup()
  assert_true(@fs.path_exists(backup_path))
  let restored = @storage.import_backup(@fs.read_file_to_string(backup_path))
  assert_eq(restored.active_notebook.title, "Algebra")
  assert_eq(restored.active_notebook.cells.length(), 2)
  assert_true(
    @domain.cell_kind(restored.active_notebook.cells[1]) is @domain.Markdown,
  )
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "notebook recovery preserves the valid backup" {
  let root = "/tmp/symnote-recovery-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap().active_notebook
  let recovered_version = @storage.save_notebook({
    ..initial,
    title: "Recovered version",
  })
  let _ = @storage.save_notebook({
    ..recovered_version,
    title: "Newest version",
  })
  let primary_path = root + "/notebooks/" + initial.id + ".json"
  let backup_path = root + "/notebooks/" + initial.id + ".bak"
  @fs.write_string_to_file(primary_path, "{broken")
  let recovered = @storage.load_notebook(initial.id)
  assert_eq(recovered.title, "Recovered version")
  let backup : @domain.Notebook = @json.from_json(
    @json.parse(@fs.read_file_to_string(backup_path)),
  )
  assert_eq(backup.title, "Recovered version")
  let primary : @domain.Notebook = @json.from_json(
    @json.parse(@fs.read_file_to_string(primary_path)),
  )
  assert_eq(primary.title, "Recovered version")
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "invalid backup import leaves the workspace untouched" {
  let root = "/tmp/symnote-import-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap().active_notebook
  let existing = @storage.save_notebook({ ..initial, title: "Keep me" })
  let now = @storage.now_millis()
  let backup : @domain.BackupSnapshot = {
    schema_version: 1,
    exported_at: now,
    settings: @domain.default_settings(),
    notebooks: [
      @domain.new_notebook("valid-import", now, title="Valid import"),
      @domain.new_notebook("../invalid", now, title="Invalid import"),
    ],
  }
  try {
    let _ = @storage.import_backup(backup.to_json().stringify())
  } catch {
    _ => ()
  } noraise {
    _ => fail("expected invalid backup import to fail")
  }
  let untouched = @storage.load_notebook(existing.id)
  assert_eq(untouched.title, "Keep me")
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "repository loads schema one math cells without kind" {
  let root = "/tmp/symnote-legacy-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let _ = @storage.bootstrap()
  let legacy =
    #|{"schema_version":1,"id":"legacy","title":"Legacy","pinned":false,"archived":false,"created_at":"10","updated_at":"11","cells":[{"id":"cell-1","index":1,"source":"x+x","operation":"simplify","response":["Success",{"input":"x+x","parsed":"2*x","output":"2*x","latex":"2 x","structural":"(* 2 sym:x)"}],"elapsed_ms":1,"created_at":"11"}]}
  @fs.write_string_to_file(root + "/notebooks/legacy.json", legacy)
  let notebook = @storage.load_notebook("legacy")
  assert_eq(notebook.cells.length(), 1)
  assert_true(@domain.cell_kind(notebook.cells[0]) is @domain.Math)
  assert_true(notebook.cells[0].response is Some(_))
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "settings recovery restores the primary without damaging its backup" {
  let root = "/tmp/symnote-settings-recovery-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let _ = @storage.bootstrap()
  let recovered_version = @storage.save_settings({
    ..@domain.default_settings(),
    theme: "dark",
  })
  let _ = @storage.save_settings({ ..recovered_version, theme: "light" })
  let primary_path = root + "/settings.json"
  let backup_path = root + "/settings.bak"
  @fs.write_string_to_file(primary_path, "{broken")
  let recovered = @storage.load_settings()
  assert_eq(recovered.theme, "dark")
  let primary : @domain.AppSettings = @json.from_json(
    @json.parse(@fs.read_file_to_string(primary_path)),
  )
  let backup : @domain.AppSettings = @json.from_json(
    @json.parse(@fs.read_file_to_string(backup_path)),
  )
  assert_eq(primary.theme, "dark")
  assert_eq(backup.theme, "dark")
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "safety export fails closed when an indexed notebook is unreadable" {
  let root = "/tmp/symnote-snapshot-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap()
  let now = @storage.now_millis()
  let broken = @domain.new_notebook("broken", now, title="Broken")
  let summaries = initial.notebooks.copy()
  summaries.push(@domain.notebook_summary(broken))
  @fs.write_string_to_file(
    root + "/notebooks/index.json",
    summaries.to_json().stringify(),
  )
  @fs.write_string_to_file(root + "/notebooks/broken.json", "{broken")
  try {
    let _ = @storage.export_backup()
  } catch {
    _ => ()
  } noraise {
    _ => fail("expected safety export to reject an unreadable notebook")
  }
  assert_true(
    @fs.path_exists(root + "/notebooks/" + initial.active_notebook.id + ".json"),
  )
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "index rebuild recovers notebooks from valid backups" {
  let root = "/tmp/symnote-index-recovery-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap().active_notebook
  let recovered_version = @storage.save_notebook({
    ..initial,
    title: "Recovered from index",
  })
  let _ = @storage.save_notebook({
    ..recovered_version,
    title: "Newest before damage",
  })
  @fs.write_string_to_file(
    root + "/notebooks/" + initial.id + ".json",
    "{broken",
  )
  @fs.write_string_to_file(root + "/notebooks/index.json", "{broken")
  let summaries = @storage.load_index()
  assert_true(summaries.any(item => item.id == initial.id))
  let recovered = @storage.load_notebook(initial.id)
  assert_eq(recovered.title, "Recovered from index")
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "index recovery includes notebooks newer than a stale index backup" {
  let root = "/tmp/symnote-stale-index-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap().active_notebook
  let newer = @storage.create_notebook(title="Newer notebook")
  @fs.write_string_to_file(root + "/notebooks/index.json", "{broken")
  let summaries = @storage.load_index()
  assert_true(summaries.any(item => item.id == initial.id))
  assert_true(summaries.any(item => item.id == newer.id))
  assert_eq(summaries.length(), 2)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}

///|
test "reset refuses data that cannot produce an importable safety backup" {
  let root = "/tmp/symnote-safety-schema-test-\{@storage.now_millis()}"
  @sys.set_env_var("SYMNOTE_DATA_DIR", root)
  let initial = @storage.bootstrap().active_notebook
  let primary_path = root + "/notebooks/" + initial.id + ".json"
  @fs.write_string_to_file(
    primary_path,
    { ..initial, schema_version: 2 }.to_json().stringify(),
  )
  try {
    let _ = @storage.reset_storage()
  } catch {
    _ => ()
  } noraise {
    _ => fail("expected reset to reject an unsupported safety snapshot")
  }
  assert_true(@fs.path_exists(primary_path))
  let preserved : @domain.Notebook = @json.from_json(
    @json.parse(@fs.read_file_to_string(primary_path)),
  )
  assert_eq(preserved.schema_version, 2)
  remove_tree(root)
  @sys.unset_env_var("SYMNOTE_DATA_DIR")
}
