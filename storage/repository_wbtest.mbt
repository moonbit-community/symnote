///|
test "staged import rolls back files committed before a later failure" {
  let root = "/tmp/symnote-import-rollback-test-\{now_millis()}"
  @fs.create_dir(root)
  let first_destination = root + "/first.json"
  let first_stage = first_destination + ".import"
  let failing_destination = root + "/missing/second.json"
  let failing_stage = root + "/second.import"
  @fs.write_string_to_file(first_destination, "old")
  @fs.write_string_to_file(first_stage, "new")
  @fs.write_string_to_file(failing_stage, "second")
  let staged : Array[(String, String)] = [
    (first_stage, first_destination),
    (failing_stage, failing_destination),
  ]
  try commit_staged_import(staged, []) catch {
    _ => ()
  } noraise {
    _ => fail("expected the second staged replacement to fail")
  }
  assert_eq(@fs.read_file_to_string(first_destination), "old")
  assert_false(@fs.path_exists(first_stage))
  assert_false(@fs.path_exists(failing_stage))
  @fs.remove_file(first_destination)
  @fs.remove_dir(root)
}

///|
test "empty SymNote directory does not hide a legacy workspace" {
  let base = "/tmp/symnote-brand-root-test-\{now_millis()}"
  let legacy = base + "/SymGUI"
  let current = base + "/SymNote"
  @fs.create_dir(base)
  @fs.create_dir(legacy)
  @fs.create_dir(current)
  @fs.write_string_to_file(legacy + "/settings.json", "{}")
  assert_eq(branded_data_root(base), legacy)
  @fs.write_string_to_file(current + "/settings.json", "{}")
  assert_eq(branded_data_root(base), current)
  @fs.remove_file(current + "/settings.json")
  @fs.remove_file(legacy + "/settings.json")
  @fs.remove_dir(current)
  @fs.remove_dir(legacy)
  @fs.remove_dir(base)
}
