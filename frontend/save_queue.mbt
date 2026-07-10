///|
struct PendingNotebookSave {
  notebook : @domain.Notebook
  revision : Int
} derive(Eq)

///|
struct SaveQueue {
  in_flight : Bool
  pending : PendingNotebookSave?
} derive(Eq)

///|
fn empty_save_queue() -> SaveQueue {
  { in_flight: false, pending: None }
}

///|
fn save_queue_push(
  queue : SaveQueue,
  save : PendingNotebookSave,
) -> (PendingNotebookSave?, SaveQueue) {
  if queue.in_flight {
    (None, { ..queue, pending: Some(save) })
  } else {
    (Some(save), { in_flight: true, pending: None })
  }
}

///|
fn save_queue_complete(queue : SaveQueue) -> (PendingNotebookSave?, SaveQueue) {
  match queue.pending {
    Some(save) => (Some(save), { in_flight: true, pending: None })
    None => (None, empty_save_queue())
  }
}
