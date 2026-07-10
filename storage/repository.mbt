///|
pub(all) suberror StorageError {
  StorageError(String)
} derive(@debug.Debug)

///|
pub impl Show for StorageError with fn output(self, logger) {
  match self {
    StorageError(message) => logger.write_string(message)
  }
}

///|
extern "C" fn epoch_millis_ffi() -> Int64 = "symnote_storage_epoch_millis"

///|
#borrow(temporary_path, target_path)
extern "C" fn atomic_replace_ffi(
  temporary_path : Bytes,
  target_path : Bytes,
) -> Int = "symnote_storage_atomic_replace"

///|
let id_counter : Ref[Int] = Ref(0)

///|
pub fn now_millis() -> Int64 {
  epoch_millis_ffi()
}

///|
fn next_id(prefix : String) -> String {
  let counter = id_counter.val
  id_counter.val += 1
  "\{prefix}-\{now_millis()}-\{counter}"
}

///|
fn join_path(parent : String, child : String) -> String {
  if parent.has_suffix("/") || parent.has_suffix("\\") {
    parent + child
  } else {
    parent + "/" + child
  }
}

///|
fn ensure_directory(path : String) -> Unit raise {
  if !@fs.path_exists(path) {
    @fs.create_dir(path)
  } else if !@fs.is_dir(path) {
    raise StorageError("Expected a directory at \{path}.")
  }
}

///|
fn has_workspace_data(root : String) -> Bool raise {
  if !@fs.path_exists(root) || !@fs.is_dir(root) {
    return false
  }
  if @fs.path_exists(join_path(root, "settings.json")) ||
    @fs.path_exists(join_path(root, "settings.bak")) {
    return true
  }
  let notebooks = join_path(root, "notebooks")
  if !@fs.path_exists(notebooks) || !@fs.is_dir(notebooks) {
    return false
  }
  @fs.read_dir(notebooks).any(name => {
    name.has_suffix(".json") || name.has_suffix(".bak")
  })
}

///|
fn branded_data_root(base : String) -> String raise {
  let current = join_path(base, "SymNote")
  if has_workspace_data(current) {
    ensure_directory(current)
    return current
  }
  // Keep existing workspaces in place so the product rename cannot hide data.
  let legacy = join_path(base, "SymGUI")
  if has_workspace_data(legacy) {
    ensure_directory(legacy)
    legacy
  } else {
    ensure_directory(current)
    current
  }
}

///|
pub fn data_root() -> String raise {
  match @sys.get_env_var("SYMNOTE_DATA_DIR") {
    Some(path) if path.trim() != "" => {
      ensure_directory(path)
      path
    }
    _ =>
      match @sys.get_env_var("SYMG_UI_DATA_DIR") {
        Some(path) if path.trim() != "" => {
          ensure_directory(path)
          path
        }
        _ =>
          match @sys.get_env_var("APPDATA") {
            Some(base) if base.trim() != "" => branded_data_root(base)
            _ =>
              match @sys.get_env_var("XDG_DATA_HOME") {
                Some(base) if base.trim() != "" => branded_data_root(base)
                _ => {
                  let home = match @sys.get_env_var("HOME") {
                    Some(value) => value
                    None =>
                      raise StorageError(
                        "Cannot locate the user's home directory.",
                      )
                  }
                  let application_support = join_path(
                    home, "Library/Application Support",
                  )
                  if @fs.path_exists(application_support) {
                    branded_data_root(application_support)
                  } else {
                    let local_directory = join_path(home, ".local")
                    ensure_directory(local_directory)
                    let share = join_path(local_directory, "share")
                    ensure_directory(share)
                    branded_data_root(share)
                  }
                }
              }
          }
      }
  }
}

///|
fn notebooks_directory() -> String raise {
  let directory = join_path(data_root(), "notebooks")
  ensure_directory(directory)
  directory
}

///|
fn exports_directory() -> String raise {
  let directory = join_path(data_root(), "exports")
  ensure_directory(directory)
  directory
}

///|
fn settings_path() -> String raise {
  join_path(data_root(), "settings.json")
}

///|
fn settings_backup_path() -> String raise {
  join_path(data_root(), "settings.bak")
}

///|
fn index_path() -> String raise {
  join_path(notebooks_directory(), "index.json")
}

///|
fn index_backup_path() -> String raise {
  join_path(notebooks_directory(), "index.bak")
}

///|
fn valid_id(id : String) -> Bool {
  id != "" &&
  id != "loading" &&
  !id.contains("/") &&
  !id.contains("\\") &&
  !id.contains("..")
}

///|
fn notebook_path(id : String) -> String raise {
  if !valid_id(id) {
    raise StorageError("Invalid notebook id.")
  }
  join_path(notebooks_directory(), id + ".json")
}

///|
fn notebook_backup_path(id : String) -> String raise {
  if !valid_id(id) {
    raise StorageError("Invalid notebook id.")
  }
  join_path(notebooks_directory(), id + ".bak")
}

///|
fn[T : FromJson] parse_json_file(path : String) -> T raise {
  @json.from_json(@json.parse(@fs.read_file_to_string(path)))
}

///|
fn write_text_atomic(
  path : String,
  backup_path : String,
  content : String,
) -> Unit raise {
  if @fs.path_exists(path) {
    @fs.write_string_to_file(backup_path, @fs.read_file_to_string(path))
  }
  replace_text_atomic(path, content)
}

///|
fn replace_text_atomic(path : String, content : String) -> Unit raise {
  let temporary_path = path + ".tmp"
  @fs.write_string_to_file(temporary_path, content)
  let status = atomic_replace_ffi(
    @ffi.to_cstr(temporary_path),
    @ffi.to_cstr(path),
  )
  if status != 0 {
    if @fs.path_exists(temporary_path) {
      @fs.remove_file(temporary_path)
    }
    raise StorageError("Could not replace \{path} atomically.")
  }
}

///|
fn[T : ToJson] write_json_atomic(
  path : String,
  backup_path : String,
  value : T,
) -> Unit raise {
  write_text_atomic(path, backup_path, value.to_json().stringify())
}

///|
fn sort_summaries(items : Array[@domain.NotebookSummary]) -> Unit {
  items.sort_by(fn(a, b) {
    if a.pinned != b.pinned {
      if a.pinned {
        -1
      } else {
        1
      }
    } else if a.updated_at > b.updated_at {
      -1
    } else if a.updated_at < b.updated_at {
      1
    } else {
      a.title.compare(b.title)
    }
  })
}

///|
fn write_index(items : Array[@domain.NotebookSummary]) -> Unit raise {
  sort_summaries(items)
  write_json_atomic(index_path(), index_backup_path(), items)
}

///|
fn load_notebook_or_backup(id : String) -> @domain.Notebook raise {
  let path = notebook_path(id)
  parse_json_file(path) catch {
    _ => {
      let backup = notebook_backup_path(id)
      if !@fs.path_exists(backup) {
        raise StorageError("Notebook \{id} could not be read.")
      }
      let notebook : @domain.Notebook = parse_json_file(backup)
      replace_text_atomic(path, notebook.to_json().stringify())
      notebook
    }
  }
}

///|
fn notebook_ids_on_disk() -> Array[String] raise {
  let ids : Array[String] = []
  for name in @fs.read_dir(notebooks_directory()) {
    let id = if name.has_suffix(".json") && name != "index.json" {
      Some(name[:name.length() - 5].to_owned())
    } else if name.has_suffix(".bak") && name != "index.bak" {
      Some(name[:name.length() - 4].to_owned())
    } else {
      None
    }
    match id {
      Some(value) => {
        if !valid_id(value) {
          raise StorageError("Notebook directory contains an invalid id.")
        }
        if !ids.any(existing => existing == value) {
          ids.push(value)
        }
      }
      None => ()
    }
  }
  ids
}

///|
fn rebuild_index_from_ids(
  ids : Array[String],
) -> Array[@domain.NotebookSummary] raise {
  let items : Array[@domain.NotebookSummary] = []
  for id in ids {
    let notebook = load_notebook_or_backup(id)
    if notebook.id != id {
      raise StorageError("Notebook id does not match its file name.")
    }
    items.push(@domain.notebook_summary(notebook))
  }
  sort_summaries(items)
  let encoded = items.to_json().stringify()
  replace_text_atomic(index_path(), encoded)
  replace_text_atomic(index_backup_path(), encoded)
  items
}

///|
fn rebuild_index() -> Array[@domain.NotebookSummary] raise {
  rebuild_index_from_ids(notebook_ids_on_disk())
}

///|
fn recover_index() -> Array[@domain.NotebookSummary] raise {
  let disk_ids = notebook_ids_on_disk()
  let ids : Array[String] = []
  let backup = index_backup_path()
  if @fs.path_exists(backup) {
    let backup_items : Array[@domain.NotebookSummary] = load_index_file(backup) catch {
      _ => []
    }
    for item in backup_items {
      if disk_ids.any(id => id == item.id) && !ids.any(id => id == item.id) {
        ids.push(item.id)
      }
    }
  }
  for id in disk_ids {
    if !ids.any(existing => existing == id) {
      ids.push(id)
    }
  }
  rebuild_index_from_ids(ids)
}

///|
fn load_index_file(path : String) -> Array[@domain.NotebookSummary] raise {
  let decoded : Array[@domain.NotebookSummary] = parse_json_file(path)
  let items = decoded.filter(item => valid_id(item.id))
  if items.length() != decoded.length() {
    raise StorageError("Notebook index contains an invalid id.")
  }
  sort_summaries(items)
  items
}

///|
pub fn load_index() -> Array[@domain.NotebookSummary] raise {
  let path = index_path()
  if !@fs.path_exists(path) {
    let backup = index_backup_path()
    if !@fs.path_exists(backup) {
      return rebuild_index()
    }
  }
  load_index_file(path) catch {
    _ => recover_index()
  }
}

///|
pub fn load_settings() -> @domain.AppSettings raise {
  let path = settings_path()
  if !@fs.path_exists(path) {
    let settings = @domain.default_settings()
    write_json_atomic(path, settings_backup_path(), settings)
    return settings
  }
  parse_json_file(path) catch {
    _ => {
      let backup = settings_backup_path()
      let settings = if @fs.path_exists(backup) {
        parse_json_file(backup) catch {
          _ => @domain.default_settings()
        }
      } else {
        @domain.default_settings()
      }
      let encoded = settings.to_json().stringify()
      replace_text_atomic(path, encoded)
      replace_text_atomic(backup, encoded)
      settings
    }
  }
}

///|
pub fn save_settings(
  settings : @domain.AppSettings,
) -> @domain.AppSettings raise {
  let saved = { ..settings, schema_version: 1 }
  write_json_atomic(settings_path(), settings_backup_path(), saved)
  saved
}

///|
fn store_notebook(notebook : @domain.Notebook) -> Unit raise {
  write_json_atomic(
    notebook_path(notebook.id),
    notebook_backup_path(notebook.id),
    notebook,
  )
}

///|
pub fn load_notebook(id : String) -> @domain.Notebook raise {
  load_notebook_or_backup(id)
}

///|
pub fn save_notebook(notebook : @domain.Notebook) -> @domain.Notebook raise {
  if !valid_id(notebook.id) {
    raise StorageError("Invalid notebook id.")
  }
  let title = notebook.title.trim().to_owned()
  let saved = {
    ..notebook,
    schema_version: 1,
    title: if title == "" {
      "Untitled"
    } else {
      title
    },
    updated_at: now_millis(),
  }
  store_notebook(saved)
  let summaries = load_index().filter(item => item.id != saved.id)
  summaries.push(@domain.notebook_summary(saved))
  write_index(summaries)
  saved
}

///|
pub fn create_notebook(title? : String = "Untitled") -> @domain.Notebook raise {
  let now = now_millis()
  let notebook = @domain.new_notebook(next_id("notebook"), now, title~)
  save_notebook(notebook)
}

///|
fn ensure_notebook() -> @domain.Notebook raise {
  let items = load_index()
  for item in items {
    try {
      return load_notebook_or_backup(item.id)
    } catch {
      _ => ()
    }
  }
  create_notebook(title="Scratch")
}

///|
pub fn bootstrap(active_id? : String = "") -> @domain.BootstrapState raise {
  let settings = load_settings()
  let active_notebook = if active_id != "" {
    load_notebook_or_backup(active_id) catch {
      _ => ensure_notebook()
    }
  } else {
    ensure_notebook()
  }
  {
    settings,
    notebooks: load_index(),
    active_notebook,
    storage_path: data_root(),
  }
}

///|
pub fn delete_notebook(id : String) -> @domain.BootstrapState raise {
  let path = notebook_path(id)
  let backup = notebook_backup_path(id)
  if @fs.path_exists(path) {
    @fs.remove_file(path)
  }
  if @fs.path_exists(backup) {
    @fs.remove_file(backup)
  }
  write_index(load_index().filter(item => item.id != id))
  bootstrap()
}

///|
fn snapshot() -> @domain.BackupSnapshot raise {
  let notebooks : Array[@domain.Notebook] = []
  let ids : Array[String] = []
  for item in load_index() {
    if !ids.any(id => id == item.id) {
      ids.push(item.id)
    }
  }
  for id in notebook_ids_on_disk() {
    if !ids.any(existing => existing == id) {
      ids.push(id)
    }
  }
  for id in ids {
    let notebook = load_notebook_or_backup(id)
    if notebook.id != id {
      raise StorageError("Notebook id does not match its file name.")
    }
    notebooks.push(notebook)
  }
  {
    schema_version: 1,
    exported_at: now_millis(),
    settings: load_settings(),
    notebooks,
  }
}

///|
pub fn export_backup() -> String raise {
  let backup = snapshot()
  validate_backup(backup)
  let path = join_path(
    exports_directory(),
    "symnote-backup-\{backup.exported_at}.json",
  )
  @fs.write_string_to_file(path, backup.to_json().stringify())
  path
}

///|
fn remove_notebook_files() -> Unit raise {
  for name in @fs.read_dir(notebooks_directory()) {
    if name.has_suffix(".json") ||
      name.has_suffix(".bak") ||
      name.has_suffix(".tmp") {
      let path = join_path(notebooks_directory(), name)
      if @fs.is_file(path) {
        @fs.remove_file(path)
      }
    }
  }
}

///|
fn validate_backup(imported : @domain.BackupSnapshot) -> Unit raise {
  if imported.schema_version != 1 || imported.settings.schema_version != 1 {
    raise StorageError("Unsupported backup schema version.")
  }
  let ids : Array[String] = []
  for notebook in imported.notebooks {
    if notebook.schema_version != 1 {
      raise StorageError("Backup contains an unsupported notebook schema.")
    }
    if !valid_id(notebook.id) {
      raise StorageError("Backup contains an invalid notebook id.")
    }
    if ids.any(id => id == notebook.id) {
      raise StorageError("Backup contains duplicate notebook ids.")
    }
    ids.push(notebook.id)
  }
}

///|
fn stage_import_file(
  destination : String,
  content : String,
  staged : Array[(String, String)],
) -> Unit raise {
  let path = destination + ".import"
  @fs.write_string_to_file(path, content)
  staged.push((path, destination))
}

///|
fn commit_import_file(staged : String, destination : String) -> Unit raise {
  let status = atomic_replace_ffi(
    @ffi.to_cstr(staged),
    @ffi.to_cstr(destination),
  )
  if status != 0 {
    raise StorageError("Could not commit imported file \{destination}.")
  }
}

///|
priv struct FileSnapshot {
  path : String
  content : String?
}

///|
fn capture_file_snapshot(path : String) -> FileSnapshot raise {
  {
    path,
    content: if @fs.path_exists(path) {
      Some(@fs.read_file_to_string(path))
    } else {
      None
    },
  }
}

///|
fn restore_file_snapshot(snapshot : FileSnapshot) -> Unit raise {
  match snapshot.content {
    Some(content) => replace_text_atomic(snapshot.path, content)
    None => if @fs.path_exists(snapshot.path) { @fs.remove_file(snapshot.path) }
  }
}

///|
fn cleanup_staged_files(staged : Array[(String, String)]) -> Unit {
  for item in staged {
    let (source, _) = item
    if @fs.path_exists(source) {
      @fs.remove_file(source) catch {
        _ => ()
      }
    }
  }
}

///|
fn obsolete_notebook_paths(imported_ids : Array[String]) -> Array[String] raise {
  let paths : Array[String] = []
  for name in @fs.read_dir(notebooks_directory()) {
    let id = if name.has_suffix(".json") && name != "index.json" {
      Some(name[:name.length() - 5].to_owned())
    } else if name.has_suffix(".bak") && name != "index.bak" {
      Some(name[:name.length() - 4].to_owned())
    } else {
      None
    }
    match id {
      Some(value) if !imported_ids.any(imported => imported == value) => {
        let path = join_path(notebooks_directory(), name)
        if @fs.is_file(path) {
          paths.push(path)
        }
      }
      _ => ()
    }
  }
  paths
}

///|
fn commit_staged_import(
  staged : Array[(String, String)],
  obsolete : Array[String],
) -> Unit raise {
  let rollback : Array[FileSnapshot] = []
  for item in staged {
    let (_, destination) = item
    rollback.push(capture_file_snapshot(destination))
  }
  for path in obsolete {
    if !rollback.any(snapshot => snapshot.path == path) {
      rollback.push(capture_file_snapshot(path))
    }
  }
  try {
    for item in staged {
      let (source, destination) = item
      commit_import_file(source, destination)
    }
    for path in obsolete {
      if @fs.path_exists(path) {
        @fs.remove_file(path)
      }
    }
  } catch {
    error => {
      let rollback_failed = Ref(false)
      for snapshot in rollback {
        restore_file_snapshot(snapshot) catch {
          _ => rollback_failed.val = true
        }
      }
      cleanup_staged_files(staged)
      if rollback_failed.val {
        raise StorageError("Import failed and its rollback was incomplete.")
      }
      raise error
    }
  }
  cleanup_staged_files(staged)
}

///|
pub fn import_backup(content : String) -> @domain.BootstrapState raise {
  let imported : @domain.BackupSnapshot = @json.from_json(@json.parse(content))
  validate_backup(imported)
  let summaries : Array[@domain.NotebookSummary] = []
  let imported_ids : Array[String] = []
  let staged : Array[(String, String)] = []
  try {
    for notebook in imported.notebooks {
      let encoded = notebook.to_json().stringify()
      stage_import_file(notebook_path(notebook.id), encoded, staged)
      stage_import_file(notebook_backup_path(notebook.id), encoded, staged)
      imported_ids.push(notebook.id)
      summaries.push(@domain.notebook_summary(notebook))
    }
    sort_summaries(summaries)
    let settings = { ..imported.settings, schema_version: 1 }
    let encoded_settings = settings.to_json().stringify()
    stage_import_file(settings_path(), encoded_settings, staged)
    stage_import_file(settings_backup_path(), encoded_settings, staged)
    let encoded_index = summaries.to_json().stringify()
    stage_import_file(index_path(), encoded_index, staged)
    stage_import_file(index_backup_path(), encoded_index, staged)
    let _ = export_backup()
    commit_staged_import(staged, obsolete_notebook_paths(imported_ids))
  } catch {
    error => {
      cleanup_staged_files(staged)
      raise error
    }
  }
  bootstrap()
}

///|
pub fn reset_storage() -> @domain.BootstrapState raise {
  let _ = export_backup()
  remove_notebook_files()
  let settings = settings_path()
  let settings_backup = settings_backup_path()
  if @fs.path_exists(settings) {
    @fs.remove_file(settings)
  }
  if @fs.path_exists(settings_backup) {
    @fs.remove_file(settings_backup)
  }
  bootstrap()
}
