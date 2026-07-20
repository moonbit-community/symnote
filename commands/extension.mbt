///|
struct EmptyPayload {} derive(FromJson)

///|
struct BootstrapPayload {
  active_id : String
} derive(FromJson)

///|
struct SimplifyPayload {
  source : String
  parser : @domain.ParserSettings
} derive(FromJson)

///|
struct CreateNotebookPayload {
  title : String
} derive(FromJson)

///|
struct NotebookIdPayload {
  id : String
} derive(FromJson)

///|
struct SaveNotebookPayload {
  notebook : @domain.Notebook
} derive(FromJson)

///|
struct SaveSettingsPayload {
  settings : @domain.AppSettings
} derive(FromJson)

///|
struct ImportBackupPayload {
  content : String
} derive(FromJson)

///|
struct ExportNotebookPayload {
  id : String
  format : String
} derive(FromJson)

///|
struct ImportNotebookPayload {
  filename : String
  content : String
} derive(FromJson)

///|
struct ExportPathResponse {
  path : String
} derive(ToJson)

///|
fn[T] command_result(action : () -> T raise) -> Result[T, String] {
  try action() catch {
    error => Err(error.to_string())
  } noraise {
    value => Ok(value)
  }
}

///|
pub fn extension() -> @proton_extension.Extension {
  let spec = @proton_command.AppCommandExtensionSpec::new(
    "CAIMEOX/symnote",
    "symnote",
    [
      @proton_command.AppCommandApiDescriptor::new("bootstrap"),
      @proton_command.AppCommandApiDescriptor::new("simplify"),
      @proton_command.AppCommandApiDescriptor::new("createNotebook"),
      @proton_command.AppCommandApiDescriptor::new("loadNotebook"),
      @proton_command.AppCommandApiDescriptor::new("saveNotebook"),
      @proton_command.AppCommandApiDescriptor::new("deleteNotebook"),
      @proton_command.AppCommandApiDescriptor::new("saveSettings"),
      @proton_command.AppCommandApiDescriptor::new("exportNotebook"),
      @proton_command.AppCommandApiDescriptor::new("importNotebook"),
      @proton_command.AppCommandApiDescriptor::new("exportBackup"),
      @proton_command.AppCommandApiDescriptor::new("importBackup"),
      @proton_command.AppCommandApiDescriptor::new("resetStorage"),
    ],
    fn(context) {
      context.op_result("bootstrap", fn(payload : BootstrapPayload) {
        command_result(() => @storage.bootstrap(active_id=payload.active_id))
      })
      context.op("simplify", fn(payload : SimplifyPayload) {
        @symnote.simplify_source_with_settings(payload.source, payload.parser)
      })
      context.op_result("createNotebook", fn(payload : CreateNotebookPayload) {
        command_result(() => @storage.create_notebook(title=payload.title))
      })
      context.op_result("loadNotebook", fn(payload : NotebookIdPayload) {
        command_result(() => @storage.load_notebook(payload.id))
      })
      context.op_result("saveNotebook", fn(payload : SaveNotebookPayload) {
        command_result(() => @storage.save_notebook(payload.notebook))
      })
      context.op_result("deleteNotebook", fn(payload : NotebookIdPayload) {
        command_result(() => @storage.delete_notebook(payload.id))
      })
      context.op_result("saveSettings", fn(payload : SaveSettingsPayload) {
        command_result(() => @storage.save_settings(payload.settings))
      })
      context.op_result("exportNotebook", fn(payload : ExportNotebookPayload) {
        command_result(() => ExportPathResponse::{
          path: @storage.export_notebook(payload.id, payload.format),
        })
      })
      context.op_result("importNotebook", fn(payload : ImportNotebookPayload) {
        command_result(() => {
          @storage.import_notebook(payload.filename, payload.content)
        })
      })
      context.op_result("exportBackup", fn(_payload : EmptyPayload) {
        command_result(() => ExportPathResponse::{
          path: @storage.export_backup(),
        })
      })
      context.op_result("importBackup", fn(payload : ImportBackupPayload) {
        command_result(() => @storage.import_backup(payload.content))
      })
      context.op_result("resetStorage", fn(_payload : EmptyPayload) {
        command_result(() => @storage.reset_storage())
      })
      Ok(())
    },
  )
  @proton_extension.from_command_spec(spec)
}
