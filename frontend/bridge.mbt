///|
struct BridgeEnvelope {
  ok : Bool
  value : Json?
  error : String?
} derive(FromJson)

///|
struct BootstrapRequest {
  active_id : String
} derive(ToJson)

///|
struct SimplifyRequest {
  source : String
  parser : @domain.ParserSettings
} derive(ToJson)

///|
struct CreateNotebookRequest {
  title : String
} derive(ToJson)

///|
struct NotebookIdRequest {
  id : String
} derive(ToJson)

///|
struct SaveNotebookRequest {
  notebook : @domain.Notebook
} derive(ToJson)

///|
struct SaveSettingsRequest {
  settings : @domain.AppSettings
} derive(ToJson)

///|
struct ImportBackupRequest {
  content : String
} derive(ToJson)

///|
struct ExportNotebookRequest {
  id : String
  format : String
} derive(ToJson)

///|
struct ImportNotebookRequest {
  filename : String
  content : String
} derive(ToJson)

///|
struct EmptyRequest {} derive(ToJson)

///|
struct NotebookFileSelection {
  cancelled : Bool
  filename : String
  content : String
} derive(FromJson)

///|
struct ExportPathResponse {
  path : String
} derive(FromJson)

///|
extern "js" fn invoke_command_ffi(
  name : String,
  payload : String,
) -> @js.Promise =
  #| (name, payload) => new Promise(resolve => {
  #|   const body = JSON.parse(payload);
  #|   let attempts = 0;
  #|   const maxAttempts = 100;
  #|   const retry = () => {
  #|     attempts += 1;
  #|     if (attempts < maxAttempts) {
  #|       setTimeout(invoke, 50);
  #|       return true;
  #|     }
  #|     return false;
  #|   };
  #|   const invoke = () => {
  #|     const root = globalThis.__MoonBit__;
  #|     const api = root?.symnote?.[name];
  #|     if (typeof root?.core?.invokeOp !== "function" || typeof api !== "function") {
  #|       if (!retry()) {
  #|         resolve(JSON.stringify({ ok: false, error: `Command ${name} is unavailable.` }));
  #|       }
  #|       return;
  #|     }
  #|     Promise.resolve()
  #|       .then(() => api(body))
  #|       .then(
  #|         value => resolve(JSON.stringify({ ok: true, value })),
  #|         error => {
  #|           const message = String(error?.message ?? error);
  #|           if (message.includes("not available") && retry()) {
  #|             return;
  #|           }
  #|           resolve(JSON.stringify({ ok: false, error: message }));
  #|         },
  #|       );
  #|   };
  #|   invoke();
  #| })

///|
extern "js" fn pick_notebook_file_ffi() -> @js.Promise =
  #| () => new Promise((resolve, reject) => {
  #|   const input = document.createElement("input");
  #|   input.type = "file";
  #|   input.accept = ".symnote.json,.md,.markdown,application/json,text/markdown";
  #|   input.style.display = "none";
  #|   document.body.appendChild(input);
  #|   let settled = false;
  #|   const finish = value => {
  #|     if (settled) return;
  #|     settled = true;
  #|     input.remove();
  #|     resolve(JSON.stringify(value));
  #|   };
  #|   input.addEventListener("cancel", () => {
  #|     finish({ cancelled: true, filename: "", content: "" });
  #|   }, { once: true });
  #|   input.addEventListener("change", async () => {
  #|     const file = input.files?.[0];
  #|     if (!file) {
  #|       finish({ cancelled: true, filename: "", content: "" });
  #|       return;
  #|     }
  #|     if (file.size > 16 * 1024 * 1024) {
  #|       input.remove();
  #|       reject(new Error("Notebook files must be smaller than 16 MB."));
  #|       return;
  #|     }
  #|     try {
  #|       finish({ cancelled: false, filename: file.name, content: await file.text() });
  #|     } catch (error) {
  #|       input.remove();
  #|       reject(new Error(`Could not read ${file.name}: ${String(error?.message ?? error)}`));
  #|     }
  #|   }, { once: true });
  #|   input.click();
  #| })

///|
extern "js" fn browser_now_ffi() -> Double = "() => Date.now()"

///|
extern "js" fn copy_text_ffi(text : String) -> Unit =
  #| text => { void navigator.clipboard?.writeText(text); }

///|
extern "js" fn schedule_close_open_details_ffi() -> Unit =
  #| () => setTimeout(() => {
  #|   document.querySelectorAll("details[open]").forEach(node => { node.open = false; });
  #| }, 0)

///|
extern "js" fn apply_preferences_ffi(
  theme : String,
  density : String,
  math_scale : Int,
) -> Unit =
  #| (theme, density, mathScale) => {
  #|   const root = document.documentElement;
  #|   root.dataset.theme = theme;
  #|   root.dataset.density = density;
  #|   root.style.setProperty("--math-scale", `${mathScale / 100}`);
  #| }

///|
fn browser_now() -> Int64 {
  browser_now_ffi().to_int64()
}

///|
async fn[Request : ToJson, Response : FromJson] invoke_command(
  name : String,
  payload : Request,
) -> Result[Response, String] noraise {
  let raw_result : Result[@js.Value, String] = try
    invoke_command_ffi(name, payload.to_json().stringify()).wait()
  catch {
    error => Err(error.to_string())
  } noraise {
    value => Ok(value)
  }
  let raw_value = match raw_result {
    Ok(value) => value
    Err(error) => return Err("Command \{name} failed: \{error}")
  }
  let raw : String = raw_value.cast()
  try {
    let envelope : BridgeEnvelope = @json.from_json(@json.parse(raw))
    if !envelope.ok {
      Err(envelope.error.unwrap_or("Command failed."))
    } else {
      match envelope.value {
        Some(value) =>
          Ok(@json.from_json(value)) catch {
            error => Err("Invalid response from \{name}: \{error}")
          }
        None => Err("Command \{name} returned no value.")
      }
    }
  } catch {
    error => Err("Could not decode \{name}: \{error}")
  }
}

///|
async fn bridge_bootstrap(
  active_id : String,
) -> Result[@domain.BootstrapState, String] noraise {
  invoke_command("bootstrap", BootstrapRequest::{ active_id, })
}

///|
async fn bridge_simplify(
  source : String,
  parser : @domain.ParserSettings,
) -> Result[@domain.SimplifyResponse, String] noraise {
  invoke_command("simplify", SimplifyRequest::{ source, parser })
}

///|
async fn bridge_create_notebook(
  title : String,
) -> Result[@domain.Notebook, String] noraise {
  invoke_command("createNotebook", CreateNotebookRequest::{ title, })
}

///|
async fn bridge_load_notebook(
  id : String,
) -> Result[@domain.Notebook, String] noraise {
  invoke_command("loadNotebook", NotebookIdRequest::{ id, })
}

///|
async fn bridge_save_notebook(
  notebook : @domain.Notebook,
) -> Result[@domain.Notebook, String] noraise {
  invoke_command("saveNotebook", SaveNotebookRequest::{ notebook, })
}

///|
async fn bridge_delete_notebook(
  id : String,
) -> Result[@domain.BootstrapState, String] noraise {
  invoke_command("deleteNotebook", NotebookIdRequest::{ id, })
}

///|
async fn bridge_save_settings(
  settings : @domain.AppSettings,
) -> Result[@domain.AppSettings, String] noraise {
  invoke_command("saveSettings", SaveSettingsRequest::{ settings, })
}

///|
async fn bridge_export_notebook(
  id : String,
  format : String,
) -> Result[String, String] noraise {
  let response : Result[ExportPathResponse, String] = invoke_command(
    "exportNotebook",
    ExportNotebookRequest::{ id, format },
  )
  match response {
    Ok(value) => Ok(value.path)
    Err(error) => Err(error)
  }
}

///|
async fn bridge_import_notebook(
  filename : String,
  content : String,
) -> Result[@domain.Notebook, String] noraise {
  invoke_command("importNotebook", ImportNotebookRequest::{ filename, content })
}

///|
async fn bridge_pick_notebook_file() -> Result[NotebookFileSelection, String] noraise {
  let raw_result : Result[@js.Value, String] = try
    pick_notebook_file_ffi().wait()
  catch {
    error => Err(error.to_string())
  } noraise {
    value => Ok(value)
  }
  let raw_value = match raw_result {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let raw : String = raw_value.cast()
  Ok(@json.from_json(@json.parse(raw))) catch {
    error => Err("Could not read the selected notebook: \{error}")
  }
}

///|
async fn bridge_export_backup() -> Result[String, String] noraise {
  let response : Result[ExportPathResponse, String] = invoke_command(
    "exportBackup",
    EmptyRequest::{  },
  )
  match response {
    Ok(value) => Ok(value.path)
    Err(error) => Err(error)
  }
}

///|
async fn bridge_import_backup(
  content : String,
) -> Result[@domain.BootstrapState, String] noraise {
  invoke_command("importBackup", ImportBackupRequest::{ content, })
}

///|
async fn bridge_reset_storage() -> Result[@domain.BootstrapState, String] noraise {
  invoke_command("resetStorage", EmptyRequest::{  })
}
