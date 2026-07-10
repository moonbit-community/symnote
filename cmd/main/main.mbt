///|
fn app_entry_path() -> String {
  if @fs.path_exists("symnote/app/bundle.html") {
    "symnote/app/bundle.html"
  } else if @fs.path_exists("SymNote/app/bundle.html") {
    "SymNote/app/bundle.html"
  } else if @fs.path_exists("symgui/app/bundle.html") {
    "symgui/app/bundle.html"
  } else {
    "app/bundle.html"
  }
}

///|
async fn main {
  @proton.asset(
    "SymNote",
    app_entry_path(),
    width=1240,
    height=820,
    debug=true,
    resizable=true,
  )
  .extension(@commands.extension())
  .run_or_abort()
}
