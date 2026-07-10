///|
pub(all) struct SimplifySuccess {
  input : String
  parsed : String
  output : String
  latex : String
  structural : String
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct SimplifyFailure {
  message : String
  phase : String
} derive(Eq, ToJson, FromJson)

///|
pub(all) enum SimplifyResponse {
  Success(SimplifySuccess)
  Failure(SimplifyFailure)
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct ParserSettings {
  relaxed : Bool
  implicit_multiplication : Bool
  caret_as_power : Bool
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct AppSettings {
  schema_version : Int
  theme : String
  density : String
  math_scale : Int
  default_operation : String
  parser : ParserSettings
  show_structural : Bool
  autosave : Bool
} derive(Eq, ToJson, FromJson)

///|
pub(all) enum NotebookCellKind {
  Math
  Markdown
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct NotebookCell {
  id : String
  index : Int
  kind : NotebookCellKind?
  source : String
  operation : String
  response : SimplifyResponse?
  elapsed_ms : Int
  created_at : Int64
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct Notebook {
  schema_version : Int
  id : String
  title : String
  pinned : Bool
  archived : Bool
  created_at : Int64
  updated_at : Int64
  cells : Array[NotebookCell]
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct NotebookSummary {
  id : String
  title : String
  preview : String
  pinned : Bool
  archived : Bool
  created_at : Int64
  updated_at : Int64
  cell_count : Int
  has_error : Bool
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct BootstrapState {
  settings : AppSettings
  notebooks : Array[NotebookSummary]
  active_notebook : Notebook
  storage_path : String
} derive(Eq, ToJson, FromJson)

///|
pub(all) struct BackupSnapshot {
  schema_version : Int
  exported_at : Int64
  settings : AppSettings
  notebooks : Array[Notebook]
} derive(Eq, ToJson, FromJson)

///|
pub fn default_settings() -> AppSettings {
  {
    schema_version: 1,
    theme: "system",
    density: "comfortable",
    math_scale: 100,
    default_operation: "simplify",
    parser: {
      relaxed: true,
      implicit_multiplication: true,
      caret_as_power: true,
    },
    show_structural: false,
    autosave: true,
  }
}

///|
pub fn new_notebook(
  id : String,
  now : Int64,
  title? : String = "Untitled",
) -> Notebook {
  {
    schema_version: 1,
    id,
    title,
    pinned: false,
    archived: false,
    created_at: now,
    updated_at: now,
    cells: [],
  }
}

///|
pub fn response_is_failure(response : SimplifyResponse) -> Bool {
  match response {
    Failure(_) => true
    Success(_) => false
  }
}

///|
pub fn cell_kind(cell : NotebookCell) -> NotebookCellKind {
  cell.kind.unwrap_or(Math)
}

///|
pub fn new_math_cell(
  id : String,
  index : Int,
  source : String,
  response : SimplifyResponse,
  elapsed_ms : Int,
  created_at : Int64,
) -> NotebookCell {
  {
    id,
    index,
    kind: Some(Math),
    source,
    operation: "simplify",
    response: Some(response),
    elapsed_ms,
    created_at,
  }
}

///|
pub fn new_markdown_cell(
  id : String,
  index : Int,
  source : String,
  created_at : Int64,
) -> NotebookCell {
  {
    id,
    index,
    kind: Some(Markdown),
    source,
    operation: "markdown",
    response: None,
    elapsed_ms: 0,
    created_at,
  }
}

///|
fn reindex_cells(cells : Array[NotebookCell]) -> Array[NotebookCell] {
  let indexed : Array[NotebookCell] = []
  for index, cell in cells {
    indexed.push({ ..cell, index: index + 1 })
  }
  indexed
}

///|
pub fn delete_notebook_cell(
  notebook : Notebook,
  cell_id : String,
  now : Int64,
) -> Notebook {
  {
    ..notebook,
    cells: reindex_cells(notebook.cells.filter(cell => cell.id != cell_id)),
    updated_at: now,
  }
}

///|
pub fn replace_notebook_cell(
  notebook : Notebook,
  replacement : NotebookCell,
  now : Int64,
) -> Notebook {
  let cells : Array[NotebookCell] = []
  for index, cell in notebook.cells {
    if cell.id == replacement.id {
      cells.push({ ..replacement, index: index + 1 })
    } else {
      cells.push({ ..cell, index: index + 1 })
    }
  }
  { ..notebook, cells, updated_at: now }
}

///|
pub fn notebook_summary(notebook : Notebook) -> NotebookSummary {
  let preview = match notebook.cells.last() {
    Some(cell) =>
      if cell_kind(cell) is Markdown {
        inferred_title(cell.source)
      } else {
        cell.source
      }
    None => "No calculations yet"
  }
  {
    id: notebook.id,
    title: notebook.title,
    preview,
    pinned: notebook.pinned,
    archived: notebook.archived,
    created_at: notebook.created_at,
    updated_at: notebook.updated_at,
    cell_count: notebook.cells.length(),
    has_error: notebook.cells.any(cell => {
      match cell.response {
        Some(response) => response_is_failure(response)
        None => false
      }
    }),
  }
}

///|
pub fn inferred_title(source : String) -> String {
  let mut title = ""
  for raw_line in source.split("\n") {
    let line = raw_line.trim().to_owned()
    if line != "" {
      title = line
      break
    }
  }
  while title.has_prefix("#") {
    title = title[1:].trim().to_owned()
  }
  if title == "" {
    "Untitled"
  } else if title.char_length() > 48 {
    let end = title.offset_of_nth_char(48).unwrap_or(title.length())
    title[:end].to_owned() + "..."
  } else {
    title
  }
}
