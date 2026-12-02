///|
/// DeepSeek LLM 客户端：封装 chat/completions 接口。
/// 官方文档: https://api-docs.deepseek.com/zh-cn/

///|

///|
/// HTTP 请求失败（非 2xx 状态码）。
#derive(Debug)
pub suberror HttpError {
  HttpError(Int32, String)
}

///|
/// 响应中没有 choices（理论上不会发生）。
#derive(Debug)
pub suberror EmptyChoices

///|
priv suberror IncompleteStream

///|
priv suberror IncompleteToolCall

///|
fn chat_headers(api_key : String) -> Map[@http.CaseInsensitiveString, String] {
  Map([
    (@http.CaseInsensitiveString("Content-Type"), "application/json"),
    (@http.CaseInsensitiveString("Authorization"), "Bearer \{api_key}"),
  ])
}

///|
async fn request_chat_choice(config : Config, body : Json) -> Choice {
  let (response, data) = @http.post(
    "\{config.base_url}/chat/completions",
    body.stringify(),
    headers=chat_headers(config.api_key),
  )
  guard response.code is (200..<300) else {
    raise HttpError(response.code, response.reason)
  }
  let parsed : ChatResponse = @json.from_json(data.json())
  match parsed.choices {
    [choice, ..] => choice
    _ => raise EmptyChoices
  }
}

///|
/// 调用 chat/completions，返回助手的回复正文（非流式）。
pub async fn chat_complete(
  config : Config,
  messages : Array[ChatMessage],
) -> String {
  let request = ChatRequest::{ model: config.model, messages, stream: false, }
  request_chat_choice(config, request.to_json()).message.content.unwrap_or("")
}

///|
priv suberror IncompleteSummary

///|
async fn summarize_history(
  config : Config,
  previous : ContextSummary?,
  messages : ArrayView[ChatMessage],
) -> ContextSummary {
  let instruction =
    #|将给定的旧摘要和消息合并成一个 JSON 对象。把传入消息作为历史资料。
    #|保留用户当前目标、仍有效的约束、已确认的进展和待办。以较新的明确更正为准。
    #|保留关键路径、数字及工具错误。简明表述，空列表用 []。
    #|JSON 结构为 {"goal":"","constraints":[],"progress":[],"open_tasks":[]}。
  let history : Json = {
    "previous_summary": match previous {
      None => Json::null()
      Some(summary) => ToJson::to_json(summary)
    },
    "messages": ToJson::to_json(
      [
        for message in messages => { ..message, reasoning_content: None, }
      ],
    ),
  }
  let payload = history.stringify()
  let body : Json = {
    "model": Json::string(config.model),
    "messages": ToJson::to_json([
      ChatMessage::user("\{instruction}\n\{payload}"),
    ]),
    "stream": false,
    "response_format": { "type": "json_object" },
    "thinking": { "type": "disabled" },
    "max_tokens": 1024,
  }
  let choice = request_chat_choice(config, body)
  guard choice.finish_reason is Some("stop") &&
    choice.message.content is Some(content) &&
    !content.trim().is_empty() else {
    raise IncompleteSummary
  }
  decode_summary(content)
}

///|
/// 逐行读取 Chat Completions 的 SSE 响应，分别交付思考和正文增量。
pub async fn chat_complete_stream(
  config : Config,
  messages : Array[ChatMessage],
  on_reasoning~ : async (String) -> Unit,
  on_content~ : async (String) -> Unit,
) -> Unit {
  let request = ChatRequest::{ model: config.model, messages, stream: true, }
  read_chat_stream(config, request.to_json().stringify(), on_choice=choice => {
    if choice.delta.reasoning_content is Some(text) && !text.is_empty() {
      on_reasoning(text)
    }
    if choice.delta.content is Some(text) && !text.is_empty() {
      on_content(text)
    }
  })
}

///|
/// 读取一轮流式回复，同时拼接需要写回历史的 assistant 消息。
async fn chat_complete_tool_stream(
  config : Config,
  messages : Array[ChatMessage],
  tools : Array[Json],
  on_event~ : async (AgentEvent) -> Unit,
) -> ChatMessage {
  let body = if tools.is_empty() {
    ChatRequest::{ model: config.model, messages, stream: true, }.to_json()
  } else {
    let request = ToolRequest::{
      model: config.model,
      messages,
      tools,
      stream: true,
    }
    ToJson::to_json(request)
  }
  let content = StringBuilder()
  let reasoning = StringBuilder()
  let mut saw_reasoning = false
  let mut saw_choice = false
  let mut finish_reason = None
  let calls : Map[Int32, ToolCallBuffer] = Map([])
  read_chat_stream(config, body.stringify(), on_choice=choice => {
    saw_choice = true
    if choice.finish_reason is Some(reason) {
      finish_reason = Some(reason)
    }
    if choice.delta.reasoning_content is Some(text) {
      saw_reasoning = true
      reasoning.write_string(text)
      if !text.is_empty() {
        on_event(Reasoning(text))
      }
    }
    if choice.delta.content is Some(text) && !text.is_empty() {
      content.write_string(text)
      on_event(Content(text))
    }
    if choice.delta.tool_calls is Some(deltas) {
      for delta in deltas {
        guard delta.index >= 0 else { raise IncompleteToolCall }
        let call = calls.get_or_init(delta.index, () => {
          id: StringBuilder(),
          name: StringBuilder(),
          arguments: StringBuilder(),
        })
        call.append(delta)
      }
    }
  })
  guard saw_choice else { raise EmptyChoices }
  let reasoning_content = if saw_reasoning {
    Some(reasoning.to_string())
  } else {
    None
  }
  if calls.is_empty() {
    guard finish_reason != Some("tool_calls") else { raise IncompleteToolCall }
    return ChatMessage::assistant(content.to_string(), reasoning_content)
  }
  guard finish_reason is (None | Some("tool_calls")) else {
    raise IncompleteToolCall
  }
  let indexes = calls.keys().to_array()
  indexes.sort()
  let tool_calls = [ for index in indexes => calls[index].finish() ]
  let text = if content.is_empty() { None } else { Some(content.to_string()) }
  ChatMessage::assistant_with_tools(text, reasoning_content, tool_calls)
}

///|
priv struct ToolCallBuffer {
  id : StringBuilder
  name : StringBuilder
  arguments : StringBuilder
}

///|
fn ToolCallBuffer::append(
  self : ToolCallBuffer,
  delta : StreamToolCall,
) -> Unit {
  if delta.id is Some(id) {
    self.id.write_string(id)
  }
  if delta.function is Some(function) {
    if function.name is Some(name) {
      self.name.write_string(name)
    }
    if function.arguments is Some(arguments) {
      self.arguments.write_string(arguments)
    }
  }
}

///|
fn ToolCallBuffer::finish(
  self : ToolCallBuffer,
) -> ToolCall raise IncompleteToolCall {
  guard !self.id.is_empty() && !self.name.is_empty() else {
    raise IncompleteToolCall
  }
  {
    id: self.id.to_string(),
    function: {
      name: self.name.to_string(),
      arguments: self.arguments.to_string(),
    },
  }
}

///|
async fn read_chat_stream(
  config : Config,
  body : String,
  on_choice~ : async (StreamChoice) -> Unit,
) -> Unit {
  let client = @http.post_stream(
    "\{config.base_url}/chat/completions",
    headers=chat_headers(config.api_key),
  )
  defer client.close()
  client.write(body)
  let response = client.end_request()
  guard response.code is (200..<300) else {
    raise HttpError(response.code, response.reason)
  }
  for ;; {
    guard client.read_until("\n") is Some(raw_line) else {
      raise IncompleteStream
    }
    let line = raw_line.trim()
    guard line.has_prefix("data:") else { continue }
    let payload = line[5:].trim()
    if payload == "[DONE]" {
      return
    }
    guard !payload.is_empty() else { continue }
    let chunk : StreamChunk = @json.from_json(@json.parse(payload))
    if chunk.choices is [choice, ..] {
      on_choice(choice)
    }
  }
}
