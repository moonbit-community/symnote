///|
struct NotebookDocument {
  kind : String
  schema_version : Int
  exported_at : Int64
  notebook : @domain.Notebook
} derive(ToJson, FromJson)

///|
fn truncate_export_stem(stem : String) -> String {
  let out = StringBuilder::new()
  let mut used = 0
  for character in stem {
    let codepoint = character.to_int()
    let width = if codepoint <= 0x7F {
      1
    } else if codepoint <= 0x7FF {
      2
    } else if codepoint <= 0xFFFF {
      3
    } else {
      4
    }
    if used + width > 160 {
      break
    }
    out.write_char(character)
    used += width
  }
  let mut truncated = out.to_string()
  while truncated.has_suffix("-") {
    truncated = truncated[:truncated.length() - 1].to_owned()
  }
  if truncated == "" {
    "untitled"
  } else {
    truncated
  }
}

///|
fn export_stem(title : String) -> String {
  let mut stem = title.trim().to_owned().to_lower()
  for
    replacement_pair in [
      (" ", "-"),
      ("/", "-"),
      ("\\", "-"),
      (":", "-"),
      ("*", "-"),
      ("?", "-"),
      ("\"", "-"),
      ("<", "-"),
      (">", "-"),
      ("|", "-"),
      (".", "-"),
      ("\n", "-"),
      ("\r", "-"),
      ("\t", "-"),
    ] {
    let (old, replacement) = replacement_pair
    stem = stem.replace_all(old~, new=replacement)
  }
  while stem.contains("--") {
    stem = stem.replace_all(old="--", new="-")
  }
  while stem.has_prefix("-") {
    stem = stem[1:].to_owned()
  }
  while stem.has_suffix("-") {
    stem = stem[:stem.length() - 1].to_owned()
  }
  truncate_export_stem(if stem == "" { "untitled" } else { stem })
}

///|
fn available_export_path(stem : String, suffix : String) -> String raise {
  let directory = exports_directory()
  let initial = join_path(directory, stem + suffix)
  if !@fs.path_exists(initial) {
    return initial
  }
  let mut copy = 2
  while true {
    let candidate = join_path(directory, "\{stem}-\{copy}\{suffix}")
    if !@fs.path_exists(candidate) {
      return candidate
    }
    copy += 1
  }
  initial
}

///|
fn markdown_title(title : String) -> String {
  title
  .replace_all(old="\n", new=" ")
  .replace_all(old="\r", new=" ")
  .trim()
  .to_owned()
}

///|
fn math_cell_markdown(cell : @domain.NotebookCell) -> String {
  let mut longest = 0
  let mut current = 0
  for character in cell.source {
    if character == '`' {
      current += 1
      if current > longest {
        longest = current
      }
    } else {
      current = 0
    }
  }
  let fence = "`".repeat(if longest < 3 { 3 } else { longest + 1 })
  let parts : Array[String] = ["\{fence}symbit\n\{cell.source}\n\{fence}"]
  match cell.response {
    Some(@domain.Success(result)) =>
      if result.latex.trim() != "" {
        parts.push("$$\n\{result.latex}\n$$")
      } else if result.output.trim() != "" {
        parts.push("```text\n\{result.output}\n```")
      }
    Some(@domain.Failure(failure)) =>
      parts.push("> Evaluation error: \{failure.message}")
    None => ()
  }
  parts.join("\n\n")
}

///|
fn notebook_markdown(notebook : @domain.Notebook) -> String {
  let title = markdown_title(notebook.title)
  let blocks : Array[String] = [
    "# \{if title == "" { "Untitled" } else { title }}",
  ]
  for cell in notebook.cells {
    if @domain.cell_kind(cell) is @domain.Markdown {
      if cell.source.trim() != "" {
        blocks.push(cell.source)
      }
    } else {
      blocks.push(math_cell_markdown(cell))
    }
  }
  blocks.join("\n\n") + "\n"
}

///|
pub fn export_notebook(id : String, format : String) -> String raise {
  let notebook = load_notebook(id)
  if notebook.schema_version != 1 {
    raise StorageError("Unsupported notebook schema version.")
  }
  let stem = export_stem(notebook.title)
  let normalized = format.trim().to_owned().to_lower()
  let (path, content) = match normalized {
    "symnote" => {
      let path = available_export_path(stem, ".symnote.json")
      let document : NotebookDocument = {
        kind: "symnote-notebook",
        schema_version: 1,
        exported_at: now_millis(),
        notebook,
      }
      (path, document.to_json().stringify())
    }
    "markdown" =>
      (available_export_path(stem, ".md"), notebook_markdown(notebook))
    _ => raise StorageError("Unsupported notebook export format.")
  }
  @fs.write_string_to_file(path, content)
  path
}

///|
fn independent_copy(notebook : @domain.Notebook) -> @domain.Notebook {
  let now = now_millis()
  let id = next_id("notebook")
  let cells : Array[@domain.NotebookCell] = []
  for index, cell in notebook.cells {
    cells.push({
      ..cell,
      id: "cell-\{id}-\{index + 1}",
      index: index + 1,
      created_at: now,
    })
  }
  {
    ..notebook,
    schema_version: 1,
    id,
    pinned: false,
    archived: false,
    created_at: now,
    updated_at: now,
    cells,
  }
}

///|
fn import_native_notebook(content : String) -> @domain.Notebook raise {
  let document : NotebookDocument = try
    @json.from_json(@json.parse(content))
  catch {
    _ =>
      raise StorageError("The selected file is not a valid SymNote notebook.")
  } noraise {
    value => value
  }
  if document.kind != "symnote-notebook" || document.schema_version != 1 {
    raise StorageError("Unsupported SymNote notebook format.")
  }
  if document.notebook.schema_version != 1 {
    raise StorageError("Unsupported notebook schema version.")
  }
  save_notebook(independent_copy(document.notebook))
}

///|
fn markdown_filename_title(filename : String) -> String {
  let normalized = filename.replace_all(old="\\", new="/")
  let mut basename = "Untitled"
  for part in normalized.split("/") {
    if part != "" {
      basename = part.to_owned()
    }
  }
  let lower = basename.to_lower()
  let stem = if lower.has_suffix(".markdown") {
    basename[:basename.length() - 9].to_owned()
  } else if lower.has_suffix(".md") {
    basename[:basename.length() - 3].to_owned()
  } else {
    basename
  }
  if stem.trim() == "" {
    "Untitled"
  } else {
    stem
  }
}

///|
fn markdown_import_parts(
  filename : String,
  content : String,
) -> (String, String) {
  let fallback_title = markdown_filename_title(filename)
  let body_lines : Array[String] = []
  let mut found_heading = false
  let mut skipping_blank_lines = false
  let mut title = fallback_title
  for raw_line in content.split("\n") {
    let line = raw_line.to_owned()
    let trimmed = line.trim().to_owned()
    if !found_heading {
      if trimmed == "" {
        continue
      }
      if !trimmed.has_prefix("# ") {
        return (fallback_title, content)
      }
      let heading = trimmed[2:].trim().to_owned()
      if heading != "" {
        title = heading
      }
      found_heading = true
      skipping_blank_lines = true
      continue
    }
    if skipping_blank_lines && trimmed == "" {
      continue
    }
    skipping_blank_lines = false
    body_lines.push(line)
  }
  (title, body_lines.join("\n"))
}

///|
fn import_markdown_notebook(
  filename : String,
  content : String,
) -> @domain.Notebook raise {
  if content.trim() == "" {
    raise StorageError("The selected Markdown file is empty.")
  }
  let now = now_millis()
  let id = next_id("notebook")
  let (title, body) = markdown_import_parts(filename, content)
  let notebook = @domain.new_notebook(id, now, title~)
  if body.trim() == "" {
    save_notebook(notebook)
  } else {
    save_notebook({
      ..notebook,
      cells: [@domain.new_markdown_cell("cell-\{id}-1", 1, body, now)],
    })
  }
}

///|
pub fn import_notebook(
  filename : String,
  content : String,
) -> @domain.Notebook raise {
  let lower = filename.trim().to_owned().to_lower()
  if lower.has_suffix(".symnote.json") {
    import_native_notebook(content)
  } else if lower.has_suffix(".md") || lower.has_suffix(".markdown") {
    import_markdown_notebook(filename, content)
  } else {
    raise StorageError(
      "Choose a .symnote.json, .md, or .markdown notebook file.",
    )
  }
}
