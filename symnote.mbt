///|
fn parse_error_message(error : @symparse.ParseError) -> String {
  match error {
    UnexpectedChar(span~, ch) =>
      "Unexpected character '\{ch}' at \{span.start}."
    UnexpectedToken(span~, expected, actual) =>
      "Expected \{expected}, got \{actual} at \{span.start}."
    UnexpectedEof(span~, expected) =>
      "Expected \{expected} at end of input \{span.start}."
    InvalidNumber(span~, text) => "Invalid number '\{text}' at \{span.start}."
    UnsupportedConstruct(span~, message) => "\{message} at \{span.start}."
  }
}

///|
fn parser_transformations(
  settings : @domain.ParserSettings,
) -> Array[@symparse.Transformation] {
  let transformations = @symparse.standard_transformations()
  if settings.caret_as_power {
    transformations.push(@symparse.Transformation::ConvertXor)
  }
  if settings.implicit_multiplication {
    transformations.push(
      @symparse.Transformation::ImplicitMultiplicationApplication,
    )
  }
  if settings.relaxed {
    transformations.push(@symparse.Transformation::ConvertEqualsSigns)
  }
  transformations
}

///|
pub fn simplify_source_with_settings(
  source : String,
  parser : @domain.ParserSettings,
) -> @domain.SimplifyResponse {
  let input = source.trim().to_owned()
  if input == "" {
    return @domain.Failure({
      message: "Enter an expression to simplify.",
      phase: "input",
    })
  }
  try
    @symparse.parse_expr_with_transformations(
      input,
      parser_transformations(parser),
    )
  catch {
    error =>
      @domain.Failure({ message: parse_error_message(error), phase: "parse" })
  } noraise {
    parsed => {
      let simplified = @symsimplify.simplify(parsed)
      @domain.Success({
        input,
        parsed: @symbit.pretty_string(parsed),
        output: @symbit.pretty_string(simplified),
        latex: @symprint.latex(simplified),
        structural: to_repr(simplified).to_string(),
      })
    }
  }
}

///|
pub fn simplify_source(source : String) -> @domain.SimplifyResponse {
  simplify_source_with_settings(source, @domain.default_settings().parser)
}
