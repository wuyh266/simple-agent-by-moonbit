///|
/// 设为 true 只显示最终回答，设为 false 显示思考、工具调用和流式正文。
let final_answer_only = true

///|
async fn main {
  @lib.load_dotenv()
  let config = @lib.config_from_env()
  let tty = @tty.Tty::open()
  defer @async.protect_from_cancel(() => tty.close())
  tty.with_raw_mode(() => run_chat_loop(tty, config))
}

///|
/// The Windows console writer handles UTF-8 independently of the code page.
async fn write_terminal(tty : @tty.Tty, text : String) -> Unit {
  if @async.platform is Windows {
    @stdio.stdout.write(text)
  } else {
    tty.write_string(text)
  }
}

///|
priv enum StreamOutcome {
  Done
  Interrupted
  Failed(String)
}

///|
async fn run_chat_loop(tty : @tty.Tty, config : @lib.Config) -> Unit {
  write_terminal(tty, "====这是一个moonbit写的简单的小agent=====\r\n")
  write_terminal(
    tty, "输入问题后按 Enter 发送，按 Ctrl+C  退出，回复期间 Ctrl+C 中断本轮\r\n",
  )
  let editor = @lib.LineEditor::new()
  let context = @lib.ContextState::new()
  let toolbox = @lib.ToolBox::new()
  toolbox.register(@lib.Calculator::new())
  toolbox.register(@lib.FileTool::new("agent-files"))
  for ;; {
    write_terminal(tty, "User>")
    match read_line(tty, editor) {
      None => break
      Some(line) => {
        write_terminal(tty, "\r\n")
        editor.clear()
        if line.is_empty() {
          continue
        }
        context.push_user(line)
        if !final_answer_only {
          write_terminal(tty, "模型正在回复。。。\r\n")
        }
        match stream_reply(tty, config, context, toolbox) {
          Done => write_terminal(tty, "\r\n\r\n")
          Interrupted =>
            write_terminal(
              tty, "\r\n已中断，本轮回复未保存到上下文\r\n\r\n",
            )
          Failed(message) =>
            write_terminal(tty, "\r\n调用失败：\{message}\r\n\r\n")
        }
      }
    }
  }
  write_terminal(tty, "\r\nsee you next time")
}

///|
/// 按显示设置输出本轮回复，并允许 Ctrl+C 取消整轮。
async fn stream_reply(
  tty : @tty.Tty,
  config : @lib.Config,
  context : @lib.ContextState,
  toolbox : @lib.ToolBox,
) -> StreamOutcome {
  let default_color = "\u{1b}[39m"
  let reasoning_color = "\u{1b}[90m"
  let tool_color = "\u{1b}[96m"
  let mut current_color = default_color
  // 颜色和正文通过同一个终端写入函数，确保显示顺序。
  defer @async.protect_from_cancel(() => write_terminal(tty, default_color))

  // 在连续增量之间记住 CR，避免把跨块的 CRLF 重复转换。
  let mut previous_cr = false
  let write_delta : async (String, String) -> Unit = (text, color) => {
    if current_color != color {
      write_terminal(tty, color)
      current_color = color
    }
    let display = StringBuilder()
    for ch in text.iter() {
      if ch == '\n' && !previous_cr {
        display.write_char('\r')
      }
      display.write_char(ch)
      previous_cr = ch == '\r'
    }
    write_terminal(tty, display.to_string())
  }

  let request : async () -> StreamOutcome = () => {
    let mut new_reply = true
    try {
      let answer = context.run_agent(config, toolbox, on_event=event => {
        guard !final_answer_only else { return }
        match event {
          Reasoning(text) => write_delta(text, reasoning_color)
          Content(text) => {
            if new_reply {
              write_delta("\r\n模型回复> ", default_color)
              new_reply = false
            }
            write_delta(text, default_color)
          }
          ToolCall(name, args) =>
            write_delta("\r\n工具调用> \{name}(\{args})", tool_color)
          ToolResult(result) => {
            write_delta("\r\n工具结果> \{result}\r\n", reasoning_color)
            new_reply = true
          }
        }
      })
      if final_answer_only {
        write_delta(answer, default_color)
      }
      Done
    } catch {
      @lib.HttpError(code, reason) => Failed("HTTP \{code} \{reason}")
      @lib.MaxStepsExceeded => Failed("工具调用循环已达到 5 轮")
      err => Failed(err.to_string())
    }
  }
  let interrupt : async () -> StreamOutcome = () => {
    for ;; {
      match tty.read_event() {
        @tty.Event::Input(@input.InputEvent::Key(key)) if key.kind is Press &&
          key.modifiers.ctrl() &&
          key.code is @input.KeyCode::Char('c') => break Interrupted
        _ => ()
      }
    }
  }
  @async.any([request, interrupt])
}

///|
async fn read_line(tty : @tty.Tty, editor : @lib.LineEditor) -> String? {
  for ;; {
    match tty.read_event() {
      @tty.Event::Input(@input.InputEvent::Key(key)) if key.kind is Press =>
        if key.modifiers.ctrl() {
          match key.code {
            @input.KeyCode::Char('c') | @input.KeyCode::Char('d') => return None
            _ => ()
          }
        } else {
          match key.code {
            @input.KeyCode::Char(c) => {
              editor.push(c)
              write_terminal(tty, c.to_string())
            }
            @input.KeyCode::Enter => return Some(editor.content())
            @input.KeyCode::Backspace =>
              if editor.backspace() {
                write_terminal(tty, "\u{8} \u{8}")
              }
            _ => ()
          }
        }
      _ => ()
    }
  }
}
