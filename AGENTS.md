# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project.

You can browse and install extra skills here:
<https://github.com/moonbitlang/skills>

## Project Structure

- MoonBit packages are organized per directory; each directory contains a
  `moon.pkg` file listing its dependencies. Each package has its files and
  blackbox test files (ending in `_test.mbt`) and whitebox test files (ending in
  `_wbtest.mbt`).

- In the toplevel directory, there is a `moon.mod` file listing module
  metadata.

## Coding convention

- MoonBit code is organized in block style, each block is separated by `///|`,
  the order of each block is irrelevant. In some refactorings, you can process
  block by block independently.

- Try to keep deprecated blocks in file called `deprecated.mbt` in each
  directory.

## Tooling

- `moon fmt` is used to format your code properly.

- `moon ide` provides project navigation helpers like `peek-def`, `outline`, and
  `find-references`. See $moonbit-agent-guide for details.

- `moon info` is used to update the generated interface of the package, each
  package has a generated interface file `.mbti`, it is a brief formal
  description of the package. If nothing in `.mbti` changes, this means your
  change does not bring the visible changes to the external package users, it is
  typically a safe refactoring.

- In the last step, run `moon info && moon fmt` to update the interface and
  format the code. Check the diffs of `.mbti` file to see if the changes are
  expected.

- Run `moon test` to check tests pass. MoonBit supports snapshot testing; when
  changes affect outputs, run `moon test --update` to refresh snapshots.

- Prefer `assert_eq` or `assert_true(pattern is Pattern(...))` for results that
  are stable or very unlikely to change. For snapshot tests that record
  structured debugging output, derive `Debug` and use `debug_inspect`, rather
  than deriving `Show` for debugging. For solid, well-defined results (e.g.
  scientific computations), prefer assertion tests. You can use
  `moon coverage analyze > uncovered.log` to see which parts of your code are
  not covered by tests.

## Native Proton Commands

SymNote uses the published `justjavac/proton` package for native desktop windows;
there is no local framework workspace member. On macOS, run native GUI commands
with clang and the miniconda Python library paths:

Install and assemble the CEF runtime once from the Moon workspace root. Running
the setup from `symnote/` will not see the workspace-level `.mooncakes` directory:

```bash
moon install justjavac/proton_cli@0.1.5
$HOME/.moon/bin/proton_cli cef setup
```

This writes the shared runtime and active manifest under the workspace-level
`.proton/` directory.

```bash
MOON_CC=clang \
PATH=$HOME/miniconda3/bin:$PATH \
LIBRARY_PATH=$HOME/miniconda3/lib \
DYLD_LIBRARY_PATH=$HOME/miniconda3/lib \
moon -C symnote run cmd/main --target native
```

Use the same environment for native checks/tests that may touch the broader
workspace. The miniconda paths keep native Symbit builds aligned with the
Python toolchain and ensure embedded Python tests can find `libpython3.12`.
