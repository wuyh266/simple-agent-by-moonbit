///|
fn seed_completed_round(context : ContextState, number : Int32) -> Unit {
  let marker = "round-\{number}-marker"
  context.push_user(marker)
  if number == 6 {
    context.history.push(
      ChatMessage::assistant_with_tools(None, Some("keep-this-reasoning"), [
        { id: "old-tool", function: { name: "calculator", arguments: "{}", }, },
      ]),
    )
    context.history.push(ChatMessage::tool("old-tool", "42"))
  }
  context.history.push(ChatMessage::assistant("completed \{marker}", None))
}

///|
fn messages_from_request(request : Json) -> Array[ChatMessage] raise {
  guard request is { "messages": messages, .. } else {
    fail("HTTP request should contain messages")
  }
  @json.from_json(messages)
}

///|
async test "rolling summary keeps tool pairs and falls back on invalid JSON fields" {
  @async.with_task_group() <| group => {
    let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
    let port = server.addr.port()
    let requests : Array[Json] = []
    let replies = [
      "{\"goal\":\"initial goal\",\"constraints\":[\"keep\"],\"progress\":[\"done\"],\"open_tasks\":[]}",
      "{\"goal\":\"incomplete summary\"}", "{\"goal\":\"updated goal\",\"constraints\":[\"keep\"],\"progress\":[\"done\"],\"open_tasks\":[]}",
    ]
    let mut summary_requests = 0
    group.spawn_bg(no_wait=true) <| () => {
      server.run_forever((_, reader, connection) => {
        let request : Json = reader.read_all().json()
        requests.push(request)
        connection.send_response(200, "OK")
        if request
          is { "response_format": { "type": String("json_object"), .. }, .. } {
          let reply = replies[summary_requests]
          summary_requests += 1
          let response : Json = {
            "choices": [
              {
                "finish_reason": "stop",
                "message": { "content": Json::string(reply) },
              },
            ],
          }
          connection.write(response.stringify())
        } else {
          let answer =
            #|data: {"choices":[{"delta":{"content":"model answer"},"finish_reason":"stop"}]}
            #|
            #|data: [DONE]
            #|
            #|
          connection.write(answer)
        }
        connection.end_response()
      })
    }
    let config : Config = {
      base_url: "http://127.0.0.1:\{port}",
      api_key: "test-key",
      model: "mock-model",
    }
    let context = ContextState::new()
    let toolbox = ToolBox::new()
    for number in 0..<7 {
      seed_completed_round(context, number)
    }
    context.push_user("round-7-marker")
    assert_eq(
      context.run_agent(config, toolbox, on_event=_ => ()),
      "model answer",
    )
    assert_eq(requests.length(), 1)

    context.push_user("round-8-marker")
    context.run_agent(config, toolbox, on_event=_ => ()) |> ignore
    assert_eq(requests.length(), 3)
    assert_true(context.compacted is Some({ end_index: 8, .. }))
    let first_summary = messages_from_request(requests[1])[0].content.unwrap()
    assert_true(first_summary.contains("round-0-marker"))
    assert_true(first_summary.contains("round-3-marker"))
    assert_true(!first_summary.contains("round-4-marker"))
    let first_window = messages_from_request(requests[2])
    assert_true(first_window[0].content.unwrap().contains("initial goal"))
    assert_eq(first_window[1].content, Some("round-4-marker"))
    assert_eq(first_window[6].tool_calls.unwrap()[0].id, "old-tool")
    assert_eq(first_window[6].reasoning_content, Some("keep-this-reasoning"))
    assert_eq(first_window[7].tool_call_id, Some("old-tool"))
    assert_eq(
      first_window[first_window.length() - 1].content,
      Some("round-8-marker"),
    )

    for number in 9..<12 {
      seed_completed_round(context, number)
    }
    context.push_user("round-12-marker")
    assert_eq(
      context.run_agent(config, toolbox, on_event=_ => ()),
      "model answer",
    )
    assert_eq(requests.length(), 5)
    assert_true(context.compacted is Some({ end_index: 8, .. }))
    let rolling_summary = messages_from_request(requests[3])[0].content.unwrap()
    assert_true(rolling_summary.contains("initial goal"))
    assert_true(rolling_summary.contains("round-4-marker"))
    assert_true(!rolling_summary.contains("round-0-marker"))
    assert_true(!rolling_summary.contains("keep-this-reasoning"))
    let fallback_window = messages_from_request(requests[4])
    assert_true(fallback_window[0].content.unwrap().contains("initial goal"))
    assert_eq(fallback_window[1].content, Some("round-4-marker"))

    context.push_user("round-13-marker")
    context.run_agent(config, toolbox, on_event=_ => ()) |> ignore
    assert_eq(requests.length(), 7)
    let updated_window = messages_from_request(requests[6])
    assert_true(updated_window[0].content.unwrap().contains("updated goal"))
    assert_eq(updated_window[1].content, Some("round-9-marker"))
    assert_eq(context.history[0].content, Some("round-0-marker"))
    assert_eq(
      context.history[context.history.length() - 1].content,
      Some("model answer"),
    )
  }
}
