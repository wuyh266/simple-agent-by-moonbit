///|
/// 黑盒测试：通过 @simple-agent 导入，验证库的公开 API。

///|

///|
/// 测试 ChatRequest 序列化为 DeepSeek API 期望的 JSON。
test "ChatRequest 序列化为 API 请求 JSON" {
  let request = @simple-agent.ChatRequest::{
    model: "deepseek-v4-pro",
    messages: [
      {
        role: "system",
        content: Some("你是一个助手"),
        tool_calls: None,
        tool_call_id: None,
        reasoning_content: None,
      },
      @simple-agent.ChatMessage::user("你好"),
    ],
    stream: false,
  }
  // 用 JSON 字面量构造期望值，避免字符串拼接的脆弱性
  let expected : Json = {
    "model": "deepseek-v4-pro",
    "messages": [
      { "role": "system", "content": "你是一个助手" },
      { "role": "user", "content": "你好" },
    ],
    "stream": false,
  }
  assert_eq(request.to_json(), expected)
}

///|
test "StreamChunk 解析思考和正文增量" {
  let thinking : @simple-agent.StreamChunk = @json.from_json({
    "choices": [
      {
        "delta": {
          "content": null,
          "reasoning_content": "让我想想",
          "tool_calls": null,
        },
        "finish_reason": null,
      },
    ],
  })
  assert_eq(thinking.choices[0].delta.content, None)
  assert_eq(thinking.choices[0].delta.reasoning_content, Some("让我想想"))
  assert_true(thinking.choices[0].delta.tool_calls is None)

  let answer : @simple-agent.StreamChunk = @json.from_json({
    "choices": [{ "delta": { "content": "你好", "reasoning_content": null } }],
  })
  assert_eq(answer.choices[0].delta.content, Some("你好"))
  assert_eq(answer.choices[0].delta.reasoning_content, None)

  let role_only : @simple-agent.StreamChunk = @json.from_json({
    "choices": [{ "delta": { "role": "assistant" } }],
  })
  assert_eq(role_only.choices[0].delta.content, None)
  assert_eq(role_only.choices[0].delta.reasoning_content, None)
}

///|
test "工具调用和工具结果按调用 ID 写入对话" {
  let request = @simple-agent.ChatRequest::{
    model: "deepseek-v4-pro",
    messages: [
      @simple-agent.ChatMessage::assistant_with_tools(
        None,
        Some("先算一下"),
        [
          {
            id: "call_1",
            function: {
              name: "calculator",
              arguments: "{\"expression\":\"2+3*4\"}",
            },
          },
        ],
      ),
      @simple-agent.ChatMessage::tool("call_1", "14"),
    ],
    stream: true,
  }
  let expected : Json = {
    "model": "deepseek-v4-pro",
    "messages": [
      {
        "role": "assistant",
        "content": null,
        "reasoning_content": "先算一下",
        "tool_calls": [
          {
            "id": "call_1",
            "type": "function",
            "function": {
              "name": "calculator",
              "arguments": "{\"expression\":\"2+3*4\"}",
            },
          },
        ],
      },
      { "role": "tool", "tool_call_id": "call_1", "content": "14" },
    ],
    "stream": true,
  }
  assert_eq(request.to_json(), expected)
  let message : @simple-agent.ChatMessage = @json.from_json({
    "role": "assistant",
    "content": null,
    "tool_calls": null,
    "reasoning_content": null,
  })
  assert_eq(message.content, None)
  assert_true(message.tool_calls is None)
}

///|
test "解析工具调用的增量字段" {
  let chunk : @simple-agent.StreamChunk = @json.from_json({
    "choices": [
      {
        "delta": {
          "tool_calls": [
            {
              "index": 1,
              "id": null,
              "function": { "name": null, "arguments": "3*4\"}" },
            },
            { "index": 0, "id": "call_1", "function": null },
          ],
        },
        "finish_reason": "tool_calls",
      },
    ],
  })
  match chunk.choices[0].delta.tool_calls {
    Some([first, second]) => {
      assert_eq(first.index, 1)
      assert_eq(first.id, None)
      assert_eq(first.function.unwrap().arguments, Some("3*4\"}"))
      assert_eq(second.id, Some("call_1"))
      assert_true(second.function is None)
    }
    _ => abort("应解析出两个调用片段")
  }
  assert_eq(chunk.choices[0].finish_reason, Some("tool_calls"))
}

///|
async test "计算器支持优先级、括号、负数和小数" {
  let toolbox = @simple-agent.ToolBox::new()
  toolbox.register(@simple-agent.Calculator::new())
  guard toolbox.get("calculator") is Some(calculator) else {
    abort("计算器应注册到工具箱")
  }
  assert_eq(calculator.execute({ "expression": "123 * 456" }), "56088")
  assert_eq(calculator.execute({ "expression": "2+3*4" }), "14")
  assert_eq(calculator.execute({ "expression": "-(2+3)*4" }), "-20")
  assert_eq(calculator.execute({ "expression": "10 / 4" }), "2.5")
}

///|
test "计算器拒绝不完整表达式和除零" {
  let zero = try {
    ignore(@simple-agent.evaluate("123/0"))
    ""
  } catch {
    @simple-agent.CalcError(message) => message
  }
  assert_eq(zero, "除数为零")
  let invalid = try {
    ignore(@simple-agent.evaluate("(2+3"))
    ""
  } catch {
    @simple-agent.CalcError(message) => message
  }
  assert_eq(invalid, "缺少右括号")
}

///|
test "LineEditor 逐轮清空输入" {
  let editor = @simple-agent.LineEditor::new()
  editor.push('你')
  editor.push('好')
  assert_eq(editor.content(), "你好")
  assert_true(editor.backspace())
  assert_eq(editor.content(), "你")
  editor.clear()
  assert_true(editor.is_empty())
  assert_false(editor.backspace())
  editor.push('新')
  assert_eq(editor.content(), "新")
}

///|
/// 测试 ChatResponse 反序列化：模拟真实响应（含多余字段，验证会被安全忽略）。
test "ChatResponse 解析 DeepSeek 真实响应格式" {
  let json : Json = {
    "id": "chatcmpl-mock-123",
    "object": "chat.completion",
    "created": 1789000000,
    "model": "deepseek-v4-pro",
    "choices": [
      {
        "index": 0,
        "message": {
          "role": "assistant",
          "content": "你好！",
          "reasoning_content": "用户打了个招呼",
        },
        "finish_reason": "stop",
      },
    ],
    "usage": {
      "prompt_tokens": 10,
      "completion_tokens": 20,
      "total_tokens": 30,
    },
  }
  let response : @simple-agent.ChatResponse = @json.from_json(json)
  match response.choices {
    [choice, ..] => {
      assert_eq(choice.message.content, Some("你好！"))
      assert_eq(choice.message.reasoning_content, Some("用户打了个招呼"))
      assert_eq(choice.finish_reason, Some("stop"))
    }
    _ => abort("解析结果应包含一条 choice")
  }
}

///|
/// 测试 ChatResponse 反序列化：可选字段缺失时解析为 None。
test "ChatResponse 解析缺省字段" {
  let json : Json = {
    "choices": [
      {
        "message": { "role": "assistant", "content": "回复" },
        "finish_reason": "stop",
      },
    ],
  }
  let response : @simple-agent.ChatResponse = @json.from_json(json)
  match response.choices {
    [choice, ..] => {
      assert_eq(choice.message.content, Some("回复"))
      assert_eq(choice.message.reasoning_content, None)
    }
    _ => abort("解析结果应包含一条 choice")
  }
}
