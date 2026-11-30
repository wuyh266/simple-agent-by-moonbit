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

name = "wuyh266/simple-agent"

version = "0.1.0"

readme = "README.mbt.md"

repository = ""

license = "Apache-2.0"

keywords = [ ]

preferred_target = "native"

description = "一个初学者做的简易版本的agent,没有长短期记忆和记忆管理，也没有RAG之类的巴拉巴拉"

import {
  "moonbitlang/async@0.22.11",
  "moonbit-community/tty@0.6.2",
}
