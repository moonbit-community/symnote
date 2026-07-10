///|
test "simplify source combines like terms" {
  match @symnote.simplify_source("x + x") {
    @domain.Success(result) => {
      assert_true(result.output.contains("2"))
      assert_true(result.output.contains("x"))
      assert_true(result.latex.contains("2"))
    }
    @domain.Failure(error) => abort(error.message)
  }
}

///|
test "simplify source reports parse errors" {
  match @symnote.simplify_source("x +") {
    @domain.Success(result) => abort(result.output)
    @domain.Failure(error) => {
      assert_eq(error.phase, "parse")
      assert_true(error.message.length() > 0)
    }
  }
}

///|
test "simplify source rejects empty input" {
  match @symnote.simplify_source("   ") {
    @domain.Success(result) => abort(result.output)
    @domain.Failure(error) => assert_eq(error.phase, "input")
  }
}

///|
test "parser settings control relaxed syntax" {
  let strict : @domain.ParserSettings = {
    relaxed: false,
    implicit_multiplication: false,
    caret_as_power: false,
  }
  match @symnote.simplify_source_with_settings("2x", strict) {
    @domain.Success(result) => abort(result.output)
    @domain.Failure(error) => assert_eq(error.phase, "parse")
  }
  match @symnote.simplify_source("2x") {
    @domain.Success(result) => assert_true(result.output.contains("x"))
    @domain.Failure(error) => abort(error.message)
  }
}
