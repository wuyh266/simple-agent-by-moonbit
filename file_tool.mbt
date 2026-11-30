///|
pub struct FileTool {
  dir : String
}

///|
pub fn FileTool::new(dir : String) -> FileTool {
  { dir, }
}

///|
pub impl Tool for FileTool with fn name(_self) {
  "file_io"
}

///|
pub impl Tool for FileTool with fn description(_self) {
  "读取或新建 UTF-8 文本文件。写入时需要 content。"
}

///|
pub impl Tool for FileTool with fn parameters(_self) {
  {
    "type": "object",
    "properties": {
      "operation": { "type": "string", "enum": ["read", "write"] },
      "name": {
        "type": "string",
        "description": "文件名，例如 demo.md、data.json 或 sales.csv。可用英文字母、数字、下划线、连字符和点，点不能在首尾。省略扩展名时使用 .txt。",
      },
      "content": { "type": "string", "description": "写入时提供的正文" },
    },
    "required": ["operation", "name"],
  }
}

///|
pub impl Tool for FileTool with fn execute(self, args) {
  guard args
    is Object({ "operation": String(operation), "name": String(name), .. }) else {
    return "错误：需要 operation 和 name 字符串"
  }

  let valid_characters = name
    .iter()
    .all(ch => {
      ch.is_ascii_alphabetic() || ch.is_ascii_digit() || ch is ('_' | '-' | '.')
    })
  guard !name.is_empty() &&
    !name.has_prefix(".") &&
    !name.has_suffix(".") &&
    valid_characters else {
    return "错误：name 只允许英文字母、数字、下划线、连字符和点，且不能以点开头或结尾"
  }

  guard @fs.kind(self.dir, follow_symlink=false) is Directory else {
    return "错误：工具目录必须是普通目录"
  }

  let suffix = if name.contains(".") { "" } else { ".txt" }
  let filename = "\{name}\{suffix}"
  let path = "\{self.dir}/\{filename}"

  match operation {
    "read" => {
      guard @fs.kind(path, follow_symlink=false) is Regular else {
        return "错误：只能读取普通文件"
      }
      let content = @fs.read_file(path).text()
      Json::string(content).stringify()
    }
    "write" => {
      guard args is Object({ "content": String(content), .. }) else {
        return "错误：write 需要 content 字符串"
      }
      @fs.write_file(path, content, create_mode=@fs.CreateMode::CreateNew)
      "已创建 \{filename}"
    }
    _ => "错误：operation 只支持 read 和 write"
  }
}
