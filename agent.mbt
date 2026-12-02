///|
let max_tool_steps : Int32 = 5

///|
#derive(Debug)
pub suberror MaxStepsExceeded

///|
/// 终端可用这些事件逐段显示思考、正文、工具调用和工具结果。
pub(all) enum AgentEvent {
  Reasoning(String)
  Content(String)
  ToolCall(String, String)
  ToolResult(String)
}

///|
/// history 最后一条是本轮用户输入。收到最终回答后，将本轮消息一并写入历史。
pub async fn run_agent(
  config : Config,
  history : Array[ChatMessage],
  toolbox : ToolBox,
  on_event~ : async (AgentEvent) -> Unit,
) -> String {
  run_agent_with_pending(config, history, history.copy(), toolbox, on_event~)
}

///|
/// 在第一条模型请求前压缩已完成的旧对话。
pub async fn ContextState::run_agent(
  self : ContextState,
  config : Config,
  toolbox : ToolBox,
  on_event~ : async (AgentEvent) -> Unit,
) -> String {
  self.maybe_compact(config)
  let pending = self.request_messages()
  run_agent_with_pending(config, self.history, pending, toolbox, on_event~)
}

///|
async fn run_agent_with_pending(
  config : Config,
  history : Array[ChatMessage],
  pending : Array[ChatMessage],
  toolbox : ToolBox,
  on_event~ : async (AgentEvent) -> Unit,
) -> String {
  let tools = toolbox.schemas()
  let start = pending.length()
  for _ in 0..<max_tool_steps {
    let message = chat_complete_tool_stream(config, pending, tools, on_event~)
    pending.push(message)
    match message.tool_calls {
      None | Some([]) => {
        history.append(pending[start:])
        return message.content.unwrap_or("")
      }
      Some(calls) =>
        for call in calls {
          on_event(ToolCall(call.function.name, call.function.arguments))
          let result = execute_call(toolbox, call)
          on_event(ToolResult(result))
          pending.push(ChatMessage::tool(call.id, result))
        }
    }
  }
  raise MaxStepsExceeded
}

///|
/// 把工具错误也交回模型，让它能修正参数或向用户解释。
async fn execute_call(toolbox : ToolBox, call : ToolCall) -> String {
  guard toolbox.get(call.function.name) is Some(tool) else {
    return "错误：未找到工具 \{call.function.name}"
  }
  try {
    let args = @json.parse(call.function.arguments)
    tool.execute(args)
  } catch {
    CalcError(message) => "错误：\{message}"
    err => "错误：\{err.to_string()}"
  }
}
