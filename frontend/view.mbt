///|
using @html {
  aside,
  button,
  details,
  div,
  footer,
  form,
  h1,
  h2,
  h3,
  header,
  input,
  label,
  main_,
  nothing,
  option,
  p,
  pre,
  section,
  select,
  small,
  span,
  summary,
  textarea,
}

///|
fn selected_class(base : String, selected : Bool) -> String {
  if selected {
    base + " is-selected"
  } else {
    base
  }
}

///|
fn ui_icon(name : String) -> @html.Html {
  span(class="ui-icon", attrs=@html.Attrs::build().data_set("icon", name), "")
}

///|
fn visible_summary(item : @domain.NotebookSummary, query : String) -> Bool {
  let needle = query.trim().to_owned().to_lower()
  needle == "" ||
  item.title.to_lower().contains(needle) ||
  item.preview.to_lower().contains(needle)
}

///|
fn notebook_row(
  emit : @rabbita.Emit[Msg],
  model : Model,
  item : @domain.NotebookSummary,
) -> @html.Html {
  button(
    class=selected_class("notebook-row", item.id == model.active.id),
    type_="button",
    disabled=model.busy,
    on_click=emit(SelectNotebook(item.id)),
    [
      div(class="notebook-row-main", [
        span(class="notebook-title", item.title),
        if item.pinned {
          span(class="pin-mark", title="Pinned", [ui_icon("pin")])
        } else {
          nothing
        },
      ]),
      small(class="notebook-preview", item.preview),
      small(class="notebook-meta", title="Block count", [
        ui_icon("file-text"),
        span(item.cell_count.to_string()),
      ]),
    ],
  )
}

///|
fn notebook_group(
  emit : @rabbita.Emit[Msg],
  model : Model,
  label_text : String,
  pinned : Bool,
) -> @html.Html {
  let items = model.notebooks.filter(item => {
    item.pinned == pinned && visible_summary(item, model.search)
  })
  if items.is_empty() {
    nothing
  } else {
    section(class="notebook-group", [
      h2(class="sidebar-heading", label_text),
      div(
        class="notebook-list",
        items.map(item => notebook_row(emit, model, item)),
      ),
    ])
  }
}

///|
fn sidebar_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  let sidebar_class = if model.sidebar_open {
    "sidebar is-open"
  } else {
    "sidebar"
  }
  aside(class=sidebar_class, [
    header(class="sidebar-header", [
      div(class="sidebar-heading-row", [
        h1(class="sidebar-title", "Notebooks"),
        div(class="sidebar-heading-actions", [
          button(
            class="icon-button import-notebook",
            type_="button",
            title="Import notebook",
            disabled=model.busy,
            on_click=emit(ChooseNotebookImport),
            [ui_icon("import")],
          ),
          button(
            class="icon-button new-notebook",
            type_="button",
            title="New notebook",
            disabled=model.busy,
            on_click=emit(CreateNotebook),
            [ui_icon("plus")],
          ),
        ]),
      ]),
      div(class="search-field", [
        ui_icon("search"),
        input(
          input_type=@html.Search,
          class="notebook-search",
          value=model.search,
          placeholder="Search",
          on_input=value => emit(SearchChanged(value)),
          nothing,
        ),
      ]),
    ]),
    div(class="sidebar-scroll", [
      notebook_group(emit, model, "Pinned", true),
      notebook_group(emit, model, "Recent", false),
      if model.notebooks
        .filter(item => visible_summary(item, model.search))
        .is_empty() {
        p(class="sidebar-empty", "No notebooks")
      } else {
        nothing
      },
    ]),
    footer(class="sidebar-footer", [ui_icon("database"), span("Local")]),
  ])
}

///|
fn topbar_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  header(class="topbar", [
    button(
      class="icon-button mobile-sidebar-button",
      type_="button",
      title="Toggle notebooks",
      on_click=emit(ToggleSidebar),
      [ui_icon("menu")],
    ),
    div(class="brand-lockup", [
      span(class="brand-mark", "S"),
      span(class="brand-name", "SymNote"),
    ]),
    span(class="topbar-divider", ""),
    span(class="topbar-location", model.active.title),
    div(class="topbar-actions", [
      if model.save_state == "Unsaved" || model.save_state == "Save failed" {
        button(
          class="command-button",
          type_="button",
          title="Save notebook",
          on_click=emit(SaveNow),
          [ui_icon("save")],
        )
      } else {
        nothing
      },
      button(
        class="icon-button",
        type_="button",
        title="Settings",
        on_click=emit(OpenSettings),
        [ui_icon("settings")],
      ),
    ]),
  ])
}

///|
fn notebook_header(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  header(class="notebook-header", [
    div(class="notebook-title-block", [
      input(
        input_type=@html.Text,
        class="notebook-title-input",
        value=model.active.title,
        placeholder="Untitled",
        on_input=value => emit(TitleChanged(value)),
        attrs=@html.Attrs::build().disabled(model.busy),
        nothing,
      ),
      p(class="notebook-subtitle", [
        ui_icon("file-text"),
        span("\{model.active.cells.length()}"),
        if model.active.pinned {
          span(class="subtitle-pin", title="Pinned", [ui_icon("pin")])
        } else {
          nothing
        },
      ]),
    ]),
    details(class="notebook-menu", [
      summary(class="icon-button menu-trigger", title="Notebook menu", [
        ui_icon("ellipsis"),
      ]),
      div(class="popover-menu notebook-popover", [
        button(type_="button", disabled=model.busy, on_click=emit(TogglePin), [
          ui_icon(if model.active.pinned { "pin-off" } else { "pin" }),
          span(if model.active.pinned { "Unpin" } else { "Pin" }),
        ]),
        button(
          type_="button",
          disabled=model.busy,
          on_click=emit(ExportNotebook("symnote")),
          [ui_icon("download"), span("Export Notebook")],
        ),
        button(
          type_="button",
          disabled=model.busy,
          on_click=emit(ExportNotebook("markdown")),
          [ui_icon("file-text"), span("Export as Markdown")],
        ),
        button(
          class="danger-command",
          type_="button",
          disabled=model.busy,
          on_click=emit(AskConfirm("delete")),
          [ui_icon("trash-2"), span("Delete")],
        ),
      ]),
    ]),
  ])
}

///|
fn success_output(
  model : Model,
  result : @domain.SimplifySuccess,
) -> @html.Html {
  div(class="output-content", [
    div(
      class="latex-output",
      attrs=@html.Attrs::build().data_set("latex", result.latex),
      result.output,
    ),
    if model.settings.show_structural {
      pre(class="structural-inline", result.structural)
    } else {
      nothing
    },
  ])
}

///|
fn failure_output(error : @domain.SimplifyFailure) -> @html.Html {
  div(class="output-content output-error", [
    span(class="error-phase", error.phase),
    span(error.message),
  ])
}

///|
fn cell_menu(
  emit : @rabbita.Emit[Msg],
  model : Model,
  cell : @domain.NotebookCell,
) -> @html.Html {
  let (plain, latex, has_details) = match cell.response {
    Some(@domain.Success(result)) => (result.output, result.latex, true)
    Some(@domain.Failure(error)) => (error.message, "", true)
    None => (cell.source, "", false)
  }
  details(class="cell-menu", [
    summary(class="cell-menu-trigger", title="Block menu", [ui_icon("ellipsis")]),
    div(class="popover-menu cell-popover", [
      button(
        type_="button",
        disabled=model.busy,
        on_click=emit(BeginEdit(cell.id)),
        [ui_icon("pencil"), span("Edit")],
      ),
      button(
        type_="button",
        disabled=model.busy,
        on_click=emit(CopyText(plain)),
        [
          ui_icon("copy"),
          span(if cell.response is None { "Copy text" } else { "Copy result" }),
        ],
      ),
      if latex != "" {
        button(
          type_="button",
          disabled=model.busy,
          on_click=emit(CopyText(latex)),
          [ui_icon("braces"), span("Copy LaTeX")],
        )
      } else {
        nothing
      },
      if has_details {
        button(
          type_="button",
          disabled=model.busy,
          on_click=emit(OpenInspector(cell.id)),
          [ui_icon("panel-right-open"), span("Details")],
        )
      } else {
        nothing
      },
      button(
        class="danger-command",
        type_="button",
        disabled=model.busy,
        on_click=emit(AskDeleteCell(cell.id)),
        [ui_icon("trash-2"), span("Delete")],
      ),
    ]),
  ])
}

///|
fn block_key_attrs(
  emit : @rabbita.Emit[Msg],
  submit_msg : Msg,
  spellcheck : Bool,
) -> @html.Attrs {
  @html.Attrs::build()
  .spellcheck(spellcheck)
  .autocapitalize(if spellcheck { "sentences" } else { "off" })
  .on_keydown(fn(event) {
    if event.key() == "Enter" && (event.meta_key() || event.ctrl_key()) {
      event.prevent_default()
      emit(submit_msg)
    } else {
      @rabbita.none
    }
  })
}

///|
fn block_editor(
  emit : @rabbita.Emit[Msg],
  model : Model,
  cell : @domain.NotebookCell,
) -> @html.Html {
  let markdown = @domain.cell_kind(cell) is @domain.Markdown
  form(class="block-editor", on_submit=emit(SaveEdit), [
    textarea(
      class="block-editor-input",
      value=model.editing_source,
      rows=if markdown { 6 } else { 3 },
      autofocus=true,
      disabled=model.busy,
      on_input=value => emit(EditSourceChanged(value)),
      attrs=block_key_attrs(emit, SaveEdit, markdown),
      nothing,
    ),
    div(class="block-editor-actions", [
      button(
        class="icon-button",
        type_="button",
        title="Cancel editing",
        disabled=model.busy,
        on_click=emit(CancelEdit),
        [ui_icon("x")],
      ),
      button(
        class="icon-button emphasized-icon",
        type_="submit",
        title=if markdown { "Save text" } else { "Save and evaluate" },
        disabled=model.busy || model.editing_source.trim() == "",
        [ui_icon("check")],
      ),
    ]),
  ])
}

///|
fn math_block_content(model : Model, cell : @domain.NotebookCell) -> @html.Html {
  div(class="math-block-content", [
    pre(class="math-source", cell.source),
    div(class="math-result", [
      match cell.response {
        Some(@domain.Success(result)) => success_output(model, result)
        Some(@domain.Failure(error)) => failure_output(error)
        None =>
          failure_output({ message: "Result unavailable.", phase: "state" })
      },
    ]),
  ])
}

///|
fn markdown_block_content(cell : @domain.NotebookCell) -> @html.Html {
  div(
    class="markdown-output",
    attrs=@html.Attrs::build().data_set("markdown", cell.source),
    cell.source,
  )
}

///|
fn notebook_cell(
  emit : @rabbita.Emit[Msg],
  model : Model,
  cell : @domain.NotebookCell,
) -> @html.Html {
  let kind_class = if @domain.cell_kind(cell) is @domain.Markdown {
    "notebook-cell markdown-cell"
  } else {
    "notebook-cell math-cell"
  }
  section(class=kind_class, [
    if model.editing_cell_id == Some(cell.id) {
      block_editor(emit, model, cell)
    } else if @domain.cell_kind(cell) is @domain.Markdown {
      markdown_block_content(cell)
    } else {
      math_block_content(model, cell)
    },
    if model.editing_cell_id == Some(cell.id) {
      nothing
    } else {
      cell_menu(emit, model, cell)
    },
  ])
}

///|
fn composer_mode_button(
  emit : @rabbita.Emit[Msg],
  model : Model,
  kind : @domain.NotebookCellKind,
  icon_name : String,
  title_text : String,
) -> @html.Html {
  button(
    class=selected_class("composer-mode-button", model.composer_kind == kind),
    type_="button",
    title=title_text,
    disabled=model.busy,
    on_click=emit(SetComposerKind(kind)),
    [ui_icon(icon_name)],
  )
}

///|
fn composer_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  let markdown = model.composer_kind is @domain.Markdown
  form(class="composer", on_submit=emit(Submit), [
    div(class="composer-mode-switch", [
      composer_mode_button(emit, model, @domain.Math, "sigma", "Math block"),
      composer_mode_button(
        emit,
        model,
        @domain.Markdown,
        "pilcrow",
        "Text block",
      ),
    ]),
    textarea(
      id="expression-input",
      class=if markdown {
        "expression-editor is-markdown"
      } else {
        "expression-editor"
      },
      value=model.draft,
      rows=2,
      placeholder=if markdown {
        "Write Markdown"
      } else {
        "Enter an expression"
      },
      disabled=model.busy,
      autofocus=true,
      on_input=value => emit(DraftChanged(value)),
      attrs=block_key_attrs(emit, Submit, markdown),
      nothing,
    ),
    div(class="composer-actions", [
      button(
        class="run-button",
        type_="submit",
        title=if markdown { "Add text block" } else { "Simplify expression" },
        disabled=model.busy || model.draft.trim() == "",
        [ui_icon(if markdown { "plus" } else { "play" })],
      ),
    ]),
  ])
}

///|
fn notebook_document(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  main_(class="notebook-main", [
    div(class="notebook-scroll", [
      div(class="notebook-page", [
        notebook_header(emit, model),
        if model.active.cells.is_empty() {
          div(class="empty-notebook", [
            ui_icon("file-text"),
            span("Start with a thought or an expression"),
          ])
        } else {
          div(
            class="cell-stream",
            model.active.cells.map(cell => notebook_cell(emit, model, cell)),
          )
        },
      ]),
    ]),
    div(class="composer-dock", [
      div(class="composer-shell", [composer_view(emit, model)]),
    ]),
  ])
}

///|
fn find_cell(model : Model, id : String) -> @domain.NotebookCell? {
  for cell in model.active.cells {
    if cell.id == id {
      return Some(cell)
    }
  }
  None
}

///|
fn detail_field(label_text : String, value : String) -> @html.Html {
  section(class="inspector-field", [h3(label_text), pre(value)])
}

///|
fn inspector_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  match model.inspector_cell_id {
    None => nothing
    Some(id) =>
      match find_cell(model, id) {
        None => nothing
        Some(cell) =>
          aside(class="inspector", [
            header(class="inspector-header", [
              div([small("Block details"), h2("Result")]),
              button(
                class="icon-button",
                type_="button",
                title="Close details",
                on_click=emit(CloseInspector),
                [ui_icon("x")],
              ),
            ]),
            div(class="inspector-scroll", [
              detail_field("Input", cell.source),
              match cell.response {
                Some(@domain.Success(result)) =>
                  @html.fragment([
                    detail_field("Parsed", result.parsed),
                    detail_field("Plain output", result.output),
                    detail_field("LaTeX", result.latex),
                    detail_field("Structural form", result.structural),
                  ])
                Some(@domain.Failure(error)) =>
                  @html.fragment([
                    detail_field("Phase", error.phase),
                    detail_field("Error", error.message),
                  ])
                None => detail_field("Content", cell.source)
              },
              section(class="inspector-stats", [
                span("Operation"),
                strong_text(cell.operation),
                span("Elapsed"),
                strong_text("\{cell.elapsed_ms} ms"),
              ]),
            ]),
          ])
      }
  }
}

///|
fn strong_text(value : String) -> @html.Html {
  @html.strong(value)
}

///|
fn segmented_button(
  emit : @rabbita.Emit[Msg],
  label_text : String,
  active : Bool,
  msg : Msg,
) -> @html.Html {
  button(
    class=selected_class("segment-button", active),
    type_="button",
    on_click=emit(msg),
    label_text,
  )
}

///|
fn toggle_control(
  emit : @rabbita.Emit[Msg],
  label_text : String,
  enabled : Bool,
  msg : Msg,
) -> @html.Html {
  button(
    class="toggle-row",
    type_="button",
    attrs=@html.Attrs::build()
      .role("switch")
      .aria_checked(if enabled { "true" } else { "false" }),
    on_click=emit(msg),
    [
      span(label_text),
      span(class=selected_class("toggle-track", enabled), [
        span(class="toggle-knob", ""),
      ]),
    ],
  )
}

///|
fn appearance_settings(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  div(class="settings-pane", [
    header(class="settings-pane-header", [
      h2("Appearance"),
      p("Workspace display"),
    ]),
    section(class="settings-section", [
      label(class="setting-label", "Theme"),
      div(class="segmented-control", [
        segmented_button(
          emit,
          "System",
          model.settings.theme == "system",
          SetTheme("system"),
        ),
        segmented_button(
          emit,
          "Light",
          model.settings.theme == "light",
          SetTheme("light"),
        ),
        segmented_button(
          emit,
          "Dark",
          model.settings.theme == "dark",
          SetTheme("dark"),
        ),
      ]),
    ]),
    section(class="settings-section", [
      label(class="setting-label", "Density"),
      div(class="segmented-control", [
        segmented_button(
          emit,
          "Comfortable",
          model.settings.density == "comfortable",
          SetDensity("comfortable"),
        ),
        segmented_button(
          emit,
          "Compact",
          model.settings.density == "compact",
          SetDensity("compact"),
        ),
      ]),
    ]),
    section(class="settings-section", [
      div(class="setting-label-row", [
        label(class="setting-label", for_="math-scale", "Math size"),
        span("\{model.settings.math_scale}%"),
      ]),
      input(
        input_type=@html.Range,
        id="math-scale",
        class="range-control",
        value=model.settings.math_scale.to_string(),
        min=85,
        max=125,
        step=5,
        on_input=value => emit(SetMathScale(value)),
        nothing,
      ),
    ]),
  ])
}

///|
fn evaluation_settings(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  div(class="settings-pane", [
    header(class="settings-pane-header", [
      h2("Evaluation"),
      p("Expression defaults"),
    ]),
    section(class="settings-section", [
      label(
        class="setting-label",
        for_="default-operation",
        "Default operation",
      ),
      select(id="default-operation", class="select-control", disabled=true, [
        option(value="simplify", selected=true, "Simplify"),
      ]),
    ]),
    section(class="settings-section settings-toggles", [
      toggle_control(
        emit,
        "Relaxed parser",
        model.settings.parser.relaxed,
        ToggleParserRelaxed,
      ),
      toggle_control(
        emit,
        "Implicit multiplication",
        model.settings.parser.implicit_multiplication,
        ToggleImplicitMultiplication,
      ),
      toggle_control(
        emit,
        "Caret as power",
        model.settings.parser.caret_as_power,
        ToggleCaretPower,
      ),
    ]),
  ])
}

///|
fn storage_settings(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  div(class="settings-pane", [
    header(class="settings-pane-header", [
      h2("Storage"),
      p("Local notebook data"),
    ]),
    section(class="settings-section", [
      label(class="setting-label", "Data directory"),
      pre(class="storage-path", model.storage_path),
    ]),
    section(class="settings-section settings-toggles", [
      toggle_control(
        emit,
        "Autosave notebooks",
        model.settings.autosave,
        ToggleAutosave,
      ),
    ]),
    section(class="settings-section action-row", [
      button(
        class="command-button emphasized",
        type_="button",
        disabled=model.busy,
        on_click=emit(ExportBackup),
        [ui_icon("download"), span("Export workspace")],
      ),
    ]),
    section(class="settings-section", [
      label(class="setting-label", for_="backup-json", "Import backup JSON"),
      textarea(
        id="backup-json",
        class="backup-editor",
        value=model.import_text,
        rows=7,
        disabled=model.busy,
        on_input=value => emit(ImportTextChanged(value)),
        nothing,
      ),
      button(
        class="command-button",
        type_="button",
        disabled=model.busy,
        on_click=emit(ImportBackup),
        [ui_icon("upload"), span("Import")],
      ),
    ]),
    section(class="settings-section danger-zone", [
      button(
        class="danger-button",
        type_="button",
        disabled=model.busy,
        on_click=emit(AskConfirm("reset")),
        [ui_icon("rotate-ccw"), span("Reset workspace")],
      ),
    ]),
  ])
}

///|
fn advanced_settings(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  div(class="settings-pane", [
    header(class="settings-pane-header", [
      h2("Advanced"),
      p("Result diagnostics"),
    ]),
    section(class="settings-section settings-toggles", [
      toggle_control(
        emit,
        "Show structural form",
        model.settings.show_structural,
        ToggleStructural,
      ),
    ]),
    section(class="settings-section system-table", [
      span("Engine"),
      strong_text("symbit"),
      span("Storage schema"),
      strong_text("v\{model.settings.schema_version}"),
      span("Renderer"),
      strong_text("KaTeX"),
    ]),
  ])
}

///|
fn settings_content(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  match model.settings_tab {
    "evaluation" => evaluation_settings(emit, model)
    "storage" => storage_settings(emit, model)
    "advanced" => advanced_settings(emit, model)
    _ => appearance_settings(emit, model)
  }
}

///|
fn settings_nav_button(
  emit : @rabbita.Emit[Msg],
  model : Model,
  id : String,
  icon_name : String,
  label_text : String,
) -> @html.Html {
  button(
    class=selected_class("settings-nav-button", model.settings_tab == id),
    type_="button",
    on_click=emit(SelectSettingsTab(id)),
    [ui_icon(icon_name), span(label_text)],
  )
}

///|
fn settings_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  if !model.settings_open {
    nothing
  } else {
    div(class="modal-backdrop", [
      section(class="settings-window", [
        aside(class="settings-nav", [
          header(class="settings-nav-header", [
            h2("Settings"),
            button(
              class="icon-button settings-close-mobile",
              type_="button",
              title="Close settings",
              on_click=emit(CloseSettings),
              [ui_icon("x")],
            ),
          ]),
          div(class="settings-nav-list", [
            settings_nav_button(
              emit, model, "appearance", "palette", "Appearance",
            ),
            settings_nav_button(
              emit, model, "evaluation", "calculator", "Evaluation",
            ),
            settings_nav_button(emit, model, "storage", "database", "Storage"),
            settings_nav_button(emit, model, "advanced", "wrench", "Advanced"),
          ]),
          p(class="settings-version", "SymNote 0.1"),
        ]),
        main_(class="settings-main", [
          button(
            class="icon-button settings-close",
            type_="button",
            title="Close settings",
            on_click=emit(CloseSettings),
            [ui_icon("x")],
          ),
          settings_content(emit, model),
        ]),
      ]),
    ])
  }
}

///|
fn confirmation_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  match model.confirm_action {
    None => nothing
    Some(action) => {
      let (title_text, body_text, command_text) = if action == "reset" {
        ("Reset workspace?", "A backup will be created first.", "Reset")
      } else if action == "delete-cell" {
        let preview = match model.pending_delete_cell_id {
          Some(id) =>
            match find_cell(model, id) {
              Some(cell) => cell.source
              None => "This block"
            }
          None => "This block"
        }
        ("Delete block?", preview, "Delete")
      } else {
        ("Delete notebook?", model.active.title, "Delete")
      }
      div(class="confirm-backdrop", [
        section(class="confirm-dialog", [
          h2(title_text),
          p(body_text),
          div(class="confirm-actions", [
            button(
              class="command-button",
              type_="button",
              on_click=emit(CancelConfirm),
              [ui_icon("x"), span("Cancel")],
            ),
            button(
              class="danger-button",
              type_="button",
              on_click=emit(ConfirmAction),
              [
                ui_icon(
                  if action == "reset" {
                    "rotate-ccw"
                  } else {
                    "trash-2"
                  },
                ),
                span(command_text),
              ],
            ),
          ]),
        ]),
      ])
    }
  }
}

///|
fn notification_view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  div(class="notifications", [
    match model.error {
      Some(message) =>
        div(class="notification error-notification", [
          span(message),
          button(
            class="notification-close",
            type_="button",
            title="Dismiss",
            on_click=emit(DismissError),
            [ui_icon("x")],
          ),
        ])
      None => nothing
    },
    match model.toast {
      Some(message) =>
        div(class="notification toast-notification", [
          span(message),
          button(
            class="notification-close",
            type_="button",
            title="Dismiss",
            on_click=emit(DismissToast),
            [ui_icon("x")],
          ),
        ])
      None => nothing
    },
  ])
}

///|
fn statusbar_view(model : Model) -> @html.Html {
  footer(class="statusbar", [
    div(class="status-left", [
      span(class="status-indicator", ""),
      span("symbit"),
      span(class="status-separator", "/"),
      ui_icon(
        if model.composer_kind is @domain.Markdown {
          "pilcrow"
        } else {
          "sigma"
        },
      ),
      span(
        if model.composer_kind is @domain.Markdown {
          "Text"
        } else {
          "Simplify"
        },
      ),
    ]),
    div(class="status-right", [
      ui_icon("save"),
      span(model.save_state),
      span(class="status-separator", "/"),
      span(model.active.cells.length().to_string()),
    ]),
  ])
}

///|
fn loading_view() -> @html.Html {
  div(class="app-loading", [
    span(class="brand-mark loading-mark", "S"),
    h1("SymNote"),
    p("Opening workspace"),
  ])
}

///|
fn view(emit : @rabbita.Emit[Msg], model : Model) -> @html.Html {
  if !model.ready {
    loading_view()
  } else {
    div(class="app-shell", [
      topbar_view(emit, model),
      div(class="workspace", [
        sidebar_view(emit, model),
        notebook_document(emit, model),
      ]),
      statusbar_view(model),
      inspector_view(emit, model),
      settings_view(emit, model),
      confirmation_view(emit, model),
      notification_view(emit, model),
      if model.sidebar_open {
        div(class="sidebar-scrim", on_click=emit(ToggleSidebar), "")
      } else {
        nothing
      },
    ])
  }
}
