///|
/// name、description 和 parameters 告诉模型如何请求执行这个工具。
/// execute 接收解码后的参数，由本地程序执行。
pub(open) trait Tool {
  fn name(Self) -> String
  fn description(Self) -> String
  fn parameters(Self) -> Json
  async fn execute(Self, Json) -> String raise
}

///|
/// 工具箱用同一个注册表声明工具和查找工具。
pub struct ToolBox {
  tools : Map[String, &Tool]
}

///|
pub fn ToolBox::new() -> ToolBox {
  { tools: Map([]), }
}

///|
pub fn ToolBox::register(self : ToolBox, tool : &Tool) -> Unit {
  self.tools.set(tool.name(), tool)
}

///|
pub fn ToolBox::get(self : ToolBox, name : String) -> &Tool? {
  self.tools.get(name)
}

///|
pub fn ToolBox::schemas(self : ToolBox) -> Array[Json] {
  [
    for _, tool in self.tools => {
      {
        "type": "function",
        "function": {
          "name": tool.name(),
          "description": tool.description(),
          "parameters": tool.parameters(),
        },
      }
    }
  ]
}
