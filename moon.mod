// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html
//
// To add a dependency, run this command in your terminal:
//   moon add moonbitlang/x
//
// Or manually declare it in `import`, for example:
// import {
//   "moonbitlang/x@0.4.6",
// }

name = "CAIMEOX/symnote"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/moonbit-community/symnote"

license = "Apache-2.0"

keywords = [ "symbolic-math", "notebook", "desktop" ]

description = "A local-first symbolic mathematics notebook powered by Symbit"

import {
  "CAIMEOX/symbit@0.5.10",
  "justjavac/ffi@0.2.1",
  "justjavac/proton@0.1.9",
  "moonbit-community/rabbita@0.12.3",
  "moonbitlang/async@0.19.4",
  "moonbitlang/x@0.4.43",
}
