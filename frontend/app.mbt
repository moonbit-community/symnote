///|
struct Model {
  ready : Bool
  busy : Bool
  settings : @domain.AppSettings
  notebooks : Array[@domain.NotebookSummary]
  active : @domain.Notebook
  draft : String
  composer_kind : @domain.NotebookCellKind
  editing_cell_id : String?
  editing_source : String
  pending_delete_cell_id : String?
  search : String
  settings_open : Bool
  settings_tab : String
  inspector_cell_id : String?
  save_state : String
  storage_path : String
  error : String?
  toast : String?
  import_text : String
  sidebar_open : Bool
  confirm_action : String?
  revision : Int
  save_queue : SaveQueue
} derive(Eq)

///|
enum Msg {
  Start
  Bootstrapped(Result[@domain.BootstrapState, String])
  DraftChanged(String)
  SetComposerKind(@domain.NotebookCellKind)
  Submit
  Simplified(
    String,
    String?,
    String,
    Int64,
    Result[@domain.SimplifyResponse, String]
  )
  BeginEdit(String)
  EditSourceChanged(String)
  CancelEdit
  SaveEdit
  AskDeleteCell(String)
  DeleteCell(String)
  SelectNotebook(String)
  NotebookLoaded(Result[@domain.Notebook, String])
  CreateNotebook
  NotebookCreated(Result[@domain.Notebook, String])
  ChooseNotebookImport
  NotebookFileChosen(Result[NotebookFileSelection, String])
  NotebookImported(Result[@domain.Notebook, String])
  TitleChanged(String)
  TogglePin
  Persist(Int, Bool)
  SaveNow
  ActiveSaved(Int, Result[@domain.Notebook, String])
  SearchChanged(String)
  ToggleSidebar
  OpenSettings
  CloseSettings
  SelectSettingsTab(String)
  SetTheme(String)
  SetDensity(String)
  SetMathScale(String)
  ToggleAutosave
  ToggleStructural
  ToggleParserRelaxed
  ToggleImplicitMultiplication
  ToggleCaretPower
  SettingsSaved(Result[@domain.AppSettings, String])
  OpenInspector(String)
  CloseInspector
  CopyText(String)
  ExportNotebook(String)
  NotebookExported(Result[String, String])
  ExportBackup
  BackupExported(Result[String, String])
  ImportTextChanged(String)
  ImportBackup
  Imported(Result[@domain.BootstrapState, String])
  AskConfirm(String)
  CancelConfirm
  ConfirmAction
  DeleteActive
  Deleted(Result[@domain.BootstrapState, String])
  ResetStorage
  ResetFinished(Result[@domain.BootstrapState, String])
  DismissError
  DismissToast
}

///|
fn default_model() -> Model {
  {
    ready: false,
    busy: false,
    settings: @domain.default_settings(),
    notebooks: [],
    active: @domain.new_notebook("loading", 0L, title="Loading"),
    draft: "",
    composer_kind: @domain.Math,
    editing_cell_id: None,
    editing_source: "",
    pending_delete_cell_id: None,
    search: "",
    settings_open: false,
    settings_tab: "appearance",
    inspector_cell_id: None,
    save_state: "Loading",
    storage_path: "",
    error: None,
    toast: None,
    import_text: "",
    sidebar_open: false,
    confirm_action: None,
    revision: 0,
    save_queue: empty_save_queue(),
  }
}

///|
fn summaries_with_notebook(
  items : Array[@domain.NotebookSummary],
  notebook : @domain.Notebook,
) -> Array[@domain.NotebookSummary] {
  let summary = @domain.notebook_summary(notebook)
  let next : Array[@domain.NotebookSummary] = []
  if summary.pinned {
    next.push(summary)
  }
  for item in items {
    if item.id != summary.id && item.pinned {
      next.push(item)
    }
  }
  if !summary.pinned {
    next.push(summary)
  }
  for item in items {
    if item.id != summary.id && !item.pinned {
      next.push(item)
    }
  }
  next
}

///|
fn model_from_bootstrap(model : Model, state : @domain.BootstrapState) -> Model {
  apply_preferences_ffi(
    state.settings.theme,
    state.settings.density,
    state.settings.math_scale,
  )
  {
    ..model,
    ready: true,
    busy: false,
    settings: state.settings,
    notebooks: state.notebooks,
    active: state.active_notebook,
    storage_path: state.storage_path,
    save_state: "Saved",
    error: None,
    toast: None,
    inspector_cell_id: None,
    confirm_action: None,
    editing_cell_id: None,
    editing_source: "",
    pending_delete_cell_id: None,
    revision: 0,
    save_queue: empty_save_queue(),
  }
}

///|
fn persist_command(
  emit : @rabbita.Emit[Msg],
  notebook : @domain.Notebook,
  revision : Int,
) -> @rabbita.Cmd {
  @rabbita.perform(result => emit(ActiveSaved(revision, result)), async fn() noraise {
    bridge_save_notebook(notebook)
  })
}

///|
fn enqueue_persist(
  emit : @rabbita.Emit[Msg],
  model : Model,
  notebook : @domain.Notebook,
  revision : Int,
) -> (@rabbita.Cmd, Model) {
  let save : PendingNotebookSave = { notebook, revision }
  let (start, save_queue) = save_queue_push(model.save_queue, save)
  let next = { ..model, save_queue, save_state: "Saving" }
  match start {
    Some(current) =>
      (persist_command(emit, current.notebook, current.revision), next)
    None => (@rabbita.none, next)
  }
}

///|
fn settings_command(
  emit : @rabbita.Emit[Msg],
  settings : @domain.AppSettings,
) -> @rabbita.Cmd {
  @rabbita.perform(result => emit(SettingsSaved(result)), async fn() noraise {
    bridge_save_settings(settings)
  })
}

///|
fn parse_math_scale(text : String, fallback : Int) -> Int {
  @strconv.parse_int(text) catch {
    _ => fallback
  }
}

///|
fn active_cell(model : Model, id : String) -> @domain.NotebookCell? {
  for cell in model.active.cells {
    if cell.id == id {
      return Some(cell)
    }
  }
  None
}

///|
fn edit_is_dirty(model : Model) -> Bool {
  match model.editing_cell_id {
    Some(id) =>
      match active_cell(model, id) {
        Some(cell) => model.editing_source != cell.source
        None => false
      }
    None => false
  }
}

///|
fn notebook_is_unsaved(model : Model) -> Bool {
  model.save_state == "Unsaved" || model.save_state == "Save failed"
}

///|
fn commit_active_change(
  emit : @rabbita.Emit[Msg],
  model : Model,
  active : @domain.Notebook,
) -> (@rabbita.Cmd, Model) {
  let revision = model.revision + 1
  let next = {
    ..model,
    active,
    notebooks: summaries_with_notebook(model.notebooks, active),
    revision,
    save_state: if model.settings.autosave {
      "Saving"
    } else {
      "Unsaved"
    },
  }
  if model.settings.autosave {
    enqueue_persist(emit, next, active, revision)
  } else {
    (@rabbita.none, next)
  }
}

///|
fn update(
  emit : @rabbita.Emit[Msg],
  msg : Msg,
  model : Model,
) -> (@rabbita.Cmd, Model) {
  match msg {
    Start =>
      (
        @rabbita.perform(result => emit(Bootstrapped(result)), async fn() noraise {
          bridge_bootstrap("")
        }),
        model,
      )
    Bootstrapped(result) =>
      match result {
        Ok(state) => (@rabbita.none, model_from_bootstrap(model, state))
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              ready: true,
              error: Some(message),
              save_state: "Unavailable",
            },
          )
      }
    DraftChanged(source) => (@rabbita.none, { ..model, draft: source })
    SetComposerKind(kind) => (@rabbita.none, { ..model, composer_kind: kind })
    Submit => {
      let raw_source = model.draft
      let source = raw_source.trim().to_owned()
      if source == "" || model.busy || !model.ready {
        (@rabbita.none, model)
      } else if model.composer_kind is @domain.Markdown {
        let now = browser_now()
        let cells = model.active.cells.copy()
        cells.push(
          @domain.new_markdown_cell(
            "cell-\{now}-\{cells.length() + 1}",
            cells.length() + 1,
            raw_source,
            now,
          ),
        )
        let next_title = if model.active.cells.is_empty() &&
          (model.active.title == "Untitled" || model.active.title == "Scratch") {
          @domain.inferred_title(raw_source)
        } else {
          model.active.title
        }
        let active = {
          ..model.active,
          title: next_title,
          updated_at: now,
          cells,
        }
        commit_active_change(
          emit,
          { ..model, draft: "", error: None, toast: None },
          active,
        )
      } else {
        let notebook_id = model.active.id
        let started = browser_now()
        (
          @rabbita.perform(
            result => {
              emit(Simplified(notebook_id, None, source, started, result))
            },
            async fn() noraise {
              bridge_simplify(source, model.settings.parser)
            },
          ),
          {
            ..model,
            busy: true,
            draft: "",
            error: None,
            toast: None,
            save_state: "Evaluating",
          },
        )
      }
    }
    Simplified(notebook_id, target_id, source, started, result) =>
      if notebook_id != model.active.id {
        (
          @rabbita.none,
          {
            ..model,
            busy: false,
            error: Some("The active notebook changed during evaluation."),
          },
        )
      } else {
        let response = match result {
          Ok(value) => value
          Err(message) => @domain.Failure({ message, phase: "bridge" })
        }
        let now = browser_now()
        let active = match target_id {
          Some(id) =>
            match active_cell(model, id) {
              Some(existing) =>
                @domain.replace_notebook_cell(
                  model.active,
                  @domain.new_math_cell(
                    existing.id,
                    existing.index,
                    source,
                    response,
                    (now - started).to_int(),
                    existing.created_at,
                  ),
                  now,
                )
              None =>
                return (
                  @rabbita.none,
                  {
                    ..model,
                    busy: false,
                    editing_cell_id: None,
                    editing_source: "",
                    error: Some("The edited block no longer exists."),
                  },
                )
            }
          None => {
            let cells = model.active.cells.copy()
            cells.push(
              @domain.new_math_cell(
                "cell-\{now}-\{cells.length() + 1}",
                cells.length() + 1,
                source,
                response,
                (now - started).to_int(),
                now,
              ),
            )
            let next_title = if model.active.cells.is_empty() &&
              (
                model.active.title == "Untitled" ||
                model.active.title == "Scratch"
              ) {
              @domain.inferred_title(source)
            } else {
              model.active.title
            }
            { ..model.active, title: next_title, updated_at: now, cells }
          }
        }
        commit_active_change(
          emit,
          {
            ..model,
            busy: false,
            editing_cell_id: None,
            editing_source: "",
            error: None,
            toast: if target_id is Some(_) {
              Some("Block updated")
            } else {
              None
            },
          },
          active,
        )
      }
    BeginEdit(id) => {
      schedule_close_open_details_ffi()
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) && model.editing_cell_id != Some(id) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else {
        match active_cell(model, id) {
          Some(cell) =>
            (
              @rabbita.none,
              {
                ..model,
                editing_cell_id: Some(id),
                editing_source: cell.source,
                inspector_cell_id: None,
              },
            )
          None => (@rabbita.none, { ..model, error: Some("Block not found.") })
        }
      }
    }
    EditSourceChanged(source) =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        (@rabbita.none, { ..model, editing_source: source })
      }
    CancelEdit =>
      (@rabbita.none, { ..model, editing_cell_id: None, editing_source: "" })
    SaveEdit => {
      let raw_source = model.editing_source
      let source = raw_source.trim().to_owned()
      if source == "" || model.busy {
        (@rabbita.none, { ..model, error: Some("A block cannot be empty.") })
      } else {
        match model.editing_cell_id {
          None => (@rabbita.none, model)
          Some(id) =>
            match active_cell(model, id) {
              None =>
                (
                  @rabbita.none,
                  {
                    ..model,
                    editing_cell_id: None,
                    editing_source: "",
                    error: Some("The edited block no longer exists."),
                  },
                )
              Some(cell) =>
                if @domain.cell_kind(cell) is @domain.Markdown {
                  let now = browser_now()
                  let replacement = {
                    ..cell,
                    kind: Some(@domain.Markdown),
                    source: raw_source,
                    operation: "markdown",
                    response: None,
                    elapsed_ms: 0,
                  }
                  let active = @domain.replace_notebook_cell(
                    model.active,
                    replacement,
                    now,
                  )
                  commit_active_change(
                    emit,
                    {
                      ..model,
                      editing_cell_id: None,
                      editing_source: "",
                      error: None,
                      toast: Some("Block updated"),
                    },
                    active,
                  )
                } else {
                  let started = browser_now()
                  (
                    @rabbita.perform(
                      result => {
                        emit(
                          Simplified(
                            model.active.id,
                            Some(id),
                            source,
                            started,
                            result,
                          ),
                        )
                      },
                      async fn() noraise {
                        bridge_simplify(source, model.settings.parser)
                      },
                    ),
                    {
                      ..model,
                      busy: true,
                      save_state: "Evaluating",
                      error: None,
                    },
                  )
                }
            }
        }
      }
    }
    DeleteCell(id) =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        let now = browser_now()
        let active = @domain.delete_notebook_cell(model.active, id, now)
        commit_active_change(
          emit,
          {
            ..model,
            editing_cell_id: None,
            editing_source: "",
            pending_delete_cell_id: None,
            inspector_cell_id: None,
            confirm_action: None,
            toast: Some("Block deleted"),
          },
          active,
        )
      }
    SelectNotebook(id) =>
      if model.busy || id == model.active.id {
        (@rabbita.none, { ..model, sidebar_open: false })
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before leaving.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        (
          @rabbita.perform(result => emit(NotebookLoaded(result)), async fn() noraise {
            bridge_load_notebook(id)
          }),
          {
            ..model,
            busy: true,
            save_state: "Opening",
            sidebar_open: false,
            inspector_cell_id: None,
            editing_cell_id: None,
            editing_source: "",
            pending_delete_cell_id: None,
          },
        )
      }
    NotebookLoaded(result) =>
      match result {
        Ok(notebook) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              active: notebook,
              draft: "",
              editing_cell_id: None,
              editing_source: "",
              inspector_cell_id: None,
              confirm_action: None,
              pending_delete_cell_id: None,
              save_state: "Saved",
              revision: 0,
              save_queue: empty_save_queue(),
              error: None,
            },
          )
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Unavailable",
              error: Some(message),
            },
          )
      }
    CreateNotebook =>
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before leaving.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        (
          @rabbita.perform(result => emit(NotebookCreated(result)), async fn() noraise {
            bridge_create_notebook("Untitled")
          }),
          { ..model, busy: true, save_state: "Creating" },
        )
      }
    NotebookCreated(result) =>
      match result {
        Ok(notebook) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              active: notebook,
              notebooks: summaries_with_notebook(model.notebooks, notebook),
              draft: "",
              composer_kind: @domain.Math,
              editing_cell_id: None,
              editing_source: "",
              pending_delete_cell_id: None,
              search: "",
              sidebar_open: false,
              save_state: "Saved",
              revision: 0,
              save_queue: empty_save_queue(),
              error: None,
            },
          )
        Err(message) =>
          (@rabbita.none, { ..model, busy: false, error: Some(message) })
      }
    ChooseNotebookImport =>
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before importing.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        (
          @rabbita.perform(result => emit(NotebookFileChosen(result)), async fn() noraise {
            bridge_pick_notebook_file()
          }),
          { ..model, busy: true, save_state: "Choosing file", error: None },
        )
      }
    NotebookFileChosen(result) =>
      match result {
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Import failed",
              error: Some(message),
            },
          )
        Ok(selection) =>
          if selection.cancelled {
            (@rabbita.none, { ..model, busy: false, save_state: "Saved" })
          } else {
            (
              @rabbita.perform(result => emit(NotebookImported(result)), async fn() noraise {
                bridge_import_notebook(selection.filename, selection.content)
              }),
              { ..model, save_state: "Importing" },
            )
          }
      }
    NotebookImported(result) =>
      match result {
        Ok(notebook) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              active: notebook,
              notebooks: summaries_with_notebook(model.notebooks, notebook),
              draft: "",
              composer_kind: @domain.Math,
              editing_cell_id: None,
              editing_source: "",
              inspector_cell_id: None,
              confirm_action: None,
              pending_delete_cell_id: None,
              search: "",
              sidebar_open: false,
              save_state: "Saved",
              revision: 0,
              save_queue: empty_save_queue(),
              error: None,
              toast: Some("Imported \{notebook.title}"),
            },
          )
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Import failed",
              error: Some(message),
            },
          )
      }
    TitleChanged(title) =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        let revision = model.revision + 1
        let active = { ..model.active, title, updated_at: browser_now() }
        (
          @rabbita.delay(emit(Persist(revision, false)), 450),
          {
            ..model,
            active,
            notebooks: summaries_with_notebook(model.notebooks, active),
            revision,
            save_state: "Unsaved",
          },
        )
      }
    TogglePin =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        schedule_close_open_details_ffi()
        let revision = model.revision + 1
        let active = {
          ..model.active,
          pinned: !model.active.pinned,
          updated_at: browser_now(),
        }
        enqueue_persist(
          emit,
          {
            ..model,
            active,
            notebooks: summaries_with_notebook(model.notebooks, active),
            revision,
          },
          active,
          revision,
        )
      }
    Persist(revision, force) =>
      if model.busy ||
        revision != model.revision ||
        (!model.settings.autosave && !force) {
        (@rabbita.none, model)
      } else {
        enqueue_persist(emit, model, model.active, revision)
      }
    SaveNow =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        enqueue_persist(emit, model, model.active, model.revision)
      }
    ActiveSaved(revision, result) => {
      let completed = match result {
        Ok(saved) => {
          let current = revision == model.revision &&
            saved.id == model.active.id
          let active = if current { saved } else { model.active }
          {
            ..model,
            active,
            notebooks: summaries_with_notebook(model.notebooks, active),
            save_state: if current {
              "Saved"
            } else {
              model.save_state
            },
            error: None,
          }
        }
        Err(message) =>
          { ..model, save_state: "Save failed", error: Some(message) }
      }
      let (start, save_queue) = save_queue_complete(completed.save_queue)
      let next = { ..completed, save_queue, }
      match start {
        Some(save) =>
          (
            persist_command(emit, save.notebook, save.revision),
            { ..next, save_state: "Saving" },
          )
        None => (@rabbita.none, next)
      }
    }
    SearchChanged(query) => (@rabbita.none, { ..model, search: query })
    ToggleSidebar =>
      (@rabbita.none, { ..model, sidebar_open: !model.sidebar_open })
    OpenSettings =>
      (@rabbita.none, { ..model, settings_open: true, sidebar_open: false })
    CloseSettings =>
      (
        @rabbita.none,
        {
          ..model,
          settings_open: false,
          confirm_action: None,
          pending_delete_cell_id: None,
        },
      )
    SelectSettingsTab(tab) =>
      (@rabbita.none, { ..model, settings_tab: tab, confirm_action: None })
    SetTheme(theme) => {
      let settings = { ..model.settings, theme, }
      apply_preferences_ffi(theme, settings.density, settings.math_scale)
      (settings_command(emit, settings), { ..model, settings, })
    }
    SetDensity(density) => {
      let settings = { ..model.settings, density, }
      apply_preferences_ffi(settings.theme, density, settings.math_scale)
      (settings_command(emit, settings), { ..model, settings, })
    }
    SetMathScale(text) => {
      let math_scale = parse_math_scale(text, model.settings.math_scale)
      let settings = { ..model.settings, math_scale, }
      apply_preferences_ffi(settings.theme, settings.density, math_scale)
      (settings_command(emit, settings), { ..model, settings, })
    }
    ToggleAutosave => {
      let settings = { ..model.settings, autosave: !model.settings.autosave }
      (settings_command(emit, settings), { ..model, settings, })
    }
    ToggleStructural => {
      let settings = {
        ..model.settings,
        show_structural: !model.settings.show_structural,
      }
      (settings_command(emit, settings), { ..model, settings, })
    }
    ToggleParserRelaxed => {
      let parser = {
        ..model.settings.parser,
        relaxed: !model.settings.parser.relaxed,
      }
      let settings = { ..model.settings, parser, }
      (settings_command(emit, settings), { ..model, settings, })
    }
    ToggleImplicitMultiplication => {
      let parser = {
        ..model.settings.parser,
        implicit_multiplication: !model.settings.parser.implicit_multiplication,
      }
      let settings = { ..model.settings, parser, }
      (settings_command(emit, settings), { ..model, settings, })
    }
    ToggleCaretPower => {
      let parser = {
        ..model.settings.parser,
        caret_as_power: !model.settings.parser.caret_as_power,
      }
      let settings = { ..model.settings, parser, }
      (settings_command(emit, settings), { ..model, settings, })
    }
    SettingsSaved(result) =>
      match result {
        Ok(settings) => (@rabbita.none, { ..model, settings, error: None })
        Err(message) => (@rabbita.none, { ..model, error: Some(message) })
      }
    OpenInspector(id) => {
      schedule_close_open_details_ffi()
      (@rabbita.none, { ..model, inspector_cell_id: Some(id) })
    }
    CloseInspector => (@rabbita.none, { ..model, inspector_cell_id: None })
    CopyText(text) => {
      schedule_close_open_details_ffi()
      copy_text_ffi(text)
      (@rabbita.none, { ..model, toast: Some("Copied") })
    }
    ExportNotebook(format) =>
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before exporting.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        schedule_close_open_details_ffi()
        (
          @rabbita.perform(result => emit(NotebookExported(result)), async fn() noraise {
            bridge_export_notebook(model.active.id, format)
          }),
          { ..model, busy: true, save_state: "Exporting" },
        )
      }
    NotebookExported(result) =>
      match result {
        Ok(path) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Saved",
              toast: Some("Notebook exported: \{path}"),
            },
          )
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Export failed",
              error: Some(message),
            },
          )
      }
    ExportBackup =>
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before exporting.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        schedule_close_open_details_ffi()
        (
          @rabbita.perform(result => emit(BackupExported(result)), async fn() noraise {
            bridge_export_backup()
          }),
          { ..model, busy: true, save_state: "Exporting" },
        )
      }
    BackupExported(result) =>
      match result {
        Ok(path) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Saved",
              toast: Some("Backup: \{path}"),
            },
          )
        Err(message) =>
          (
            @rabbita.none,
            {
              ..model,
              busy: false,
              save_state: "Export failed",
              error: Some(message),
            },
          )
      }
    ImportTextChanged(content) =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        (@rabbita.none, { ..model, import_text: content })
      }
    ImportBackup =>
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else if notebook_is_unsaved(model) {
        (
          @rabbita.none,
          { ..model, error: Some("Save notebook changes before importing.") },
        )
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else if model.import_text.trim() == "" {
        (@rabbita.none, { ..model, error: Some("Backup JSON is empty.") })
      } else {
        (
          @rabbita.perform(result => emit(Imported(result)), async fn() noraise {
            bridge_import_backup(model.import_text)
          }),
          { ..model, busy: true, save_state: "Importing" },
        )
      }
    Imported(result) =>
      match result {
        Ok(state) =>
          (
            @rabbita.none,
            {
              ..model_from_bootstrap(model, state),
              settings_open: false,
              import_text: "",
              toast: Some("Backup imported"),
            },
          )
        Err(message) =>
          (@rabbita.none, { ..model, busy: false, error: Some(message) })
      }
    AskDeleteCell(id) => {
      schedule_close_open_details_ffi()
      if model.busy {
        (@rabbita.none, model)
      } else if edit_is_dirty(model) && model.editing_cell_id != Some(id) {
        (
          @rabbita.none,
          { ..model, error: Some("Save or cancel the current edit first.") },
        )
      } else {
        (
          @rabbita.none,
          {
            ..model,
            confirm_action: Some("delete-cell"),
            pending_delete_cell_id: Some(id),
          },
        )
      }
    }
    AskConfirm(action) => {
      schedule_close_open_details_ffi()
      if model.busy {
        (@rabbita.none, model)
      } else {
        (
          @rabbita.none,
          {
            ..model,
            confirm_action: Some(action),
            pending_delete_cell_id: None,
          },
        )
      }
    }
    CancelConfirm =>
      (
        @rabbita.none,
        { ..model, confirm_action: None, pending_delete_cell_id: None },
      )
    ConfirmAction =>
      if model.busy {
        (@rabbita.none, model)
      } else {
        match model.confirm_action {
          Some("delete") =>
            (emit(DeleteActive), { ..model, confirm_action: None })
          Some("reset") =>
            (emit(ResetStorage), { ..model, confirm_action: None })
          Some("delete-cell") =>
            match model.pending_delete_cell_id {
              Some(id) =>
                (
                  emit(DeleteCell(id)),
                  {
                    ..model,
                    confirm_action: None,
                    pending_delete_cell_id: None,
                  },
                )
              None => (@rabbita.none, { ..model, confirm_action: None })
            }
          _ =>
            (
              @rabbita.none,
              { ..model, confirm_action: None, pending_delete_cell_id: None },
            )
        }
      }
    DeleteActive =>
      if model.busy {
        (@rabbita.none, model)
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        (
          @rabbita.perform(result => emit(Deleted(result)), async fn() noraise {
            bridge_delete_notebook(model.active.id)
          }),
          { ..model, busy: true, save_state: "Deleting" },
        )
      }
    Deleted(result) =>
      match result {
        Ok(state) =>
          (
            @rabbita.none,
            {
              ..model_from_bootstrap(model, state),
              toast: Some("Notebook deleted"),
            },
          )
        Err(message) =>
          (@rabbita.none, { ..model, busy: false, error: Some(message) })
      }
    ResetStorage =>
      if model.busy {
        (@rabbita.none, model)
      } else if model.save_queue.in_flight {
        (
          @rabbita.none,
          { ..model, error: Some("Wait for the current save to finish.") },
        )
      } else {
        (
          @rabbita.perform(result => emit(ResetFinished(result)), async fn() noraise {
            bridge_reset_storage()
          }),
          { ..model, busy: true, save_state: "Resetting" },
        )
      }
    ResetFinished(result) =>
      match result {
        Ok(state) =>
          (
            @rabbita.none,
            {
              ..model_from_bootstrap(model, state),
              settings_open: false,
              toast: Some("Workspace reset"),
            },
          )
        Err(message) =>
          (@rabbita.none, { ..model, busy: false, error: Some(message) })
      }
    DismissError => (@rabbita.none, { ..model, error: None })
    DismissToast => (@rabbita.none, { ..model, toast: None })
  }
}

///|
#warnings("-alert_unstable")
fn symnote_app() -> @rabbita.App {
  let (emit, cell) = @rabbita.cell_with_emit(
    model=default_model(),
    update~,
    view~,
  )
  let app = @rabbita.new(cell)
  app.with_init(emit(Start))
  app
}

///|
fn main {
  symnote_app().mount("app")
}
