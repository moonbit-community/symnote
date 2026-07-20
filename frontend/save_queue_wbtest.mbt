///|
fn queued_notebook(id : String, title : String) -> @domain.Notebook {
  @domain.new_notebook(id, 1L, title~)
}

///|
fn test_emit() -> @rabbita.Emit[Msg] {
  _ => @rabbita.none
}

///|
test "save queue serializes writes and keeps the newest pending snapshot" {
  let first : PendingNotebookSave = {
    notebook: queued_notebook("note", "First"),
    revision: 1,
  }
  let second : PendingNotebookSave = {
    notebook: queued_notebook("note", "Second"),
    revision: 2,
  }
  let third : PendingNotebookSave = {
    notebook: queued_notebook("note", "Third"),
    revision: 3,
  }
  let (start_first, queue) = save_queue_push(empty_save_queue(), first)
  assert_eq(start_first.unwrap().revision, 1)
  assert_true(queue.in_flight)
  let (start_second, queue) = save_queue_push(queue, second)
  assert_true(start_second is None)
  let (start_third, queue) = save_queue_push(queue, third)
  assert_true(start_third is None)
  assert_eq(queue.pending.unwrap().revision, 3)
  let (start_latest, queue) = save_queue_complete(queue)
  assert_eq(start_latest.unwrap().revision, 3)
  assert_true(queue.in_flight)
  assert_true(queue.pending is None)
  let (finished, queue) = save_queue_complete(queue)
  assert_true(finished is None)
  assert_false(queue.in_flight)
}

///|
test "unsaved notebook state blocks navigation" {
  assert_false(notebook_is_unsaved(default_model()))
  assert_true(notebook_is_unsaved({ ..default_model(), save_state: "Unsaved" }))
  assert_true(
    notebook_is_unsaved({ ..default_model(), save_state: "Save failed" }),
  )
}

///|
test "busy exchange operations reject notebook mutations and duplicates" {
  let locked = {
    ..default_model(),
    ready: true,
    busy: true,
    save_state: "Exporting",
  }
  let (_, after_title) = update(test_emit(), TitleChanged("Changed"), locked)
  assert_eq(after_title.active.title, locked.active.title)
  assert_eq(after_title.revision, locked.revision)
  let (_, after_pin) = update(test_emit(), TogglePin, locked)
  assert_eq(after_pin.active.pinned, locked.active.pinned)
  let (_, after_export) = update(
    test_emit(),
    ExportNotebook("markdown"),
    locked,
  )
  assert_true(after_export.busy)
  assert_eq(after_export.save_state, "Exporting")
}
