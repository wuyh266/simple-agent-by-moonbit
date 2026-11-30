///|
/// 与 DeepSeek Chat Completions API 对应的数据类型。
///
/// DeepSeek 使用与 OpenAI 兼容的 API 格式（官方文档：https://api-docs.deepseek.com/zh-cn/）。
/// 请求与响应均为 JSON。工具消息的可选字段按 API 约定单独处理。

///|

///|
/// 一条聊天消息。assistant 可携带调用请求，tool 用 tool_call_id 对应这次调用。
#derive(Debug)
pub(all) struct ChatMessage {
  role : String
  content : String?
  tool_calls : Array[ToolCall]?
  tool_call_id : String?
  reasoning_content : String?
}

///|
pub fn ChatMessage::user(content : String) -> ChatMessage {
  {
    role: "user",
    content: Some(content),
    tool_calls: None,
    tool_call_id: None,
    reasoning_content: None,
  }
}

///|
pub fn ChatMessage::assistant(
  content : String,
  reasoning_content : String?,
) -> ChatMessage {
  {
    role: "assistant",
    content: Some(content),
    tool_calls: None,
    tool_call_id: None,
    reasoning_content,
  }
}

///|
pub fn ChatMessage::assistant_with_tools(
  content : String?,
  reasoning_content : String?,
  tool_calls : Array[ToolCall],
) -> ChatMessage {
  {
    role: "assistant",
    content,
    tool_calls: Some(tool_calls),
    tool_call_id: None,
    reasoning_content,
  }
}

///|
pub fn ChatMessage::tool(call_id : String, content : String) -> ChatMessage {
  {
    role: "tool",
    content: Some(content),
    tool_calls: None,
    tool_call_id: Some(call_id),
    reasoning_content: None,
  }
}

///|
/// 工具调用可以没有正文，此时写出 content: null。省略其他值为 None 的字段。
pub impl ToJson for ChatMessage with fn to_json(self) {
  let fields = Map([("role", Json::string(self.role))])
  match self.content {
    Some(content) => fields.set("content", Json::string(content))
    None if self.tool_calls is Some(_) => fields.set("content", Json::null())
    None => ()
  }
  if self.tool_calls is Some(calls) {
    fields.set("tool_calls", ToJson::to_json(calls))
  }
  if self.tool_call_id is Some(id) {
    fields.set("tool_call_id", Json::string(id))
  }
  if self.reasoning_content is Some(reasoning) {
    fields.set("reasoning_content", Json::string(reasoning))
  }
  Json::object(fields)
}

///|
pub impl @json.FromJson for ChatMessage with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("ChatMessage 需要 JSON 对象")
  }
  guard fields.get("role") is Some(String(role)) else {
    raise context.add_key("role").error("role 需要字符串")
  }
  {
    role,
    content: nullable_field(fields, "content", context),
    tool_calls: nullable_field(fields, "tool_calls", context),
    tool_call_id: nullable_field(fields, "tool_call_id", context),
    reasoning_content: nullable_field(fields, "reasoning_content", context),
  }
}

///|
#derive(FromJson, Debug)
pub(all) struct ToolCall {
  id : String
  function : FunctionCall
}

///|
pub impl ToJson for ToolCall with fn to_json(self) {
  {
    "id": self.id,
    "type": "function",
    "function": ToJson::to_json(self.function),
  }
}

///|
#derive(ToJson, FromJson, Debug)
pub(all) struct FunctionCall {
  name : String
  /// 模型把参数编码成 JSON 字符串，工具执行前再解析。
  arguments : String
}

///|
/// 请求体：POST {base_url}/chat/completions 的 body。
#derive(ToJson, Debug)
pub(all) struct ChatRequest {
  /// 模型名称，例如 deepseek-v4-pro
  model : String
  /// 对话历史（含本轮用户输入）
  messages : Array[ChatMessage]
  /// 是否以 SSE 流式接收回复
  stream : Bool
}

///|
pub extend ChatRequest with @json.ToJson::{to_json}

///|
/// 带工具定义的 Chat Completions 请求。
#derive(ToJson)
priv struct ToolRequest {
  model : String
  messages : Array[ChatMessage]
  tools : Array[Json]
  stream : Bool
}

///|
/// 响应中 assistant 回复的 message 部分。
#derive(Debug)
pub struct ResponseMessage {
  role : String?
  /// 最终回答正文
  content : String?
  /// 思考模式下的思维链内容（与 content 同级，默认开启思考模式时返回）
  reasoning_content : String?
  tool_calls : Array[ToolCall]?
}

///|
pub impl @json.FromJson for ResponseMessage with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("ResponseMessage 需要 JSON 对象")
  }
  {
    role: nullable_field(fields, "role", context),
    content: nullable_field(fields, "content", context),
    reasoning_content: nullable_field(fields, "reasoning_content", context),
    tool_calls: nullable_field(fields, "tool_calls", context),
  }
}

///|
/// choices 数组元素。
#derive(FromJson, Debug)
pub struct Choice {
  message : ResponseMessage
  /// 结束原因：stop / length / tool_calls 等
  finish_reason : String?
}

///|
/// 响应体：chat/completions 的返回 JSON。
#derive(FromJson, Debug)
pub struct ChatResponse {
  choices : Array[Choice]
}

///|
/// 流式响应的增量。DeepSeek 可能省略字段，也可能显式返回 null。
#derive(Debug)
pub struct StreamDelta {
  content : String?
  reasoning_content : String?
  tool_calls : Array[StreamToolCall]?
}

///|
pub impl @json.FromJson for StreamDelta with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("StreamDelta 需要 JSON 对象")
  }
  {
    content: nullable_field(fields, "content", context),
    reasoning_content: nullable_field(fields, "reasoning_content", context),
    tool_calls: nullable_field(fields, "tool_calls", context),
  }
}

///|
/// 同一个 index 的片段合起来才是一条完整的调用。
#derive(Debug)
pub struct StreamToolCall {
  index : Int32
  id : String?
  function : StreamFunctionCall?
}

///|
pub impl @json.FromJson for StreamToolCall with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("StreamToolCall 需要 JSON 对象")
  }
  guard fields.get("index") is Some(index) else {
    raise context.add_key("index").error("工具调用片段缺少 index")
  }
  {
    index: @json.from_json(index, path=context.add_key("index")),
    id: nullable_field(fields, "id", context),
    function: nullable_field(fields, "function", context),
  }
}

///|
#derive(Debug)
pub struct StreamFunctionCall {
  name : String?
  arguments : String?
}

///|
pub impl @json.FromJson for StreamFunctionCall with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("StreamFunctionCall 需要 JSON 对象")
  }
  {
    name: nullable_field(fields, "name", context),
    arguments: nullable_field(fields, "arguments", context),
  }
}

///|
fn[T : @json.FromJson] nullable_field(
  fields : Map[String, Json],
  key : String,
  context : @json.DecodeContext,
) -> T? raise @json.JsonDecodeError {
  match fields.get(key) {
    None | Some(Null) => None
    Some(value) => Some(@json.from_json(value, path=context.add_key(key)))
  }
}

///|
#derive(Debug)
pub struct StreamChoice {
  delta : StreamDelta
  finish_reason : String?
}

///|
pub impl @json.FromJson for StreamChoice with fn from_json(json, context) {
  guard json is Object(fields) else {
    raise context.error("StreamChoice 需要 JSON 对象")
  }
  guard fields.get("delta") is Some(delta) else {
    raise context.add_key("delta").error("流式回复缺少 delta")
  }
  {
    delta: @json.from_json(delta, path=context.add_key("delta")),
    finish_reason: nullable_field(fields, "finish_reason", context),
  }
}

///|
/// 单个 SSE data 行中的回复块。
#derive(FromJson, Debug)
pub struct StreamChunk {
  choices : Array[StreamChoice]
}
