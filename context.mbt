///|
#derive(FromJson, ToJson)
priv struct ContextSummary {
  goal : String
  constraints : Array[String]
  progress : Array[String]
  open_tasks : Array[String]
}

///|
fn decode_summary(content : String) -> ContextSummary raise {
  @json.from_json(@json.parse(content))
}

///|
/// end_index 指向原始历史中第一条尚未被摘要覆盖的消息。
priv struct CompactedHistory {
  summary : ContextSummary
  end_index : Int32
}

///|
/// 每个 CLI 会话持有一份完整历史和最近一次有效的压缩结果。
pub struct ContextState {
  priv history : Array[ChatMessage]
  priv mut compacted : CompactedHistory?
}

///|
pub fn ContextState::new() -> ContextState {
  { history: [], compacted: None, }
}

///|
pub fn ContextState::push_user(self : ContextState, content : String) -> Unit {
  self.history.push(ChatMessage::user(content))
}

///|
let compaction_trigger_turns = 8

///|
let recent_turns_to_keep = 4

///|
let summary_size_limit = 4096

///|
let summary_timeout_ms = 15000

///|
/// 用已写回的最终 assistant 消息标记一轮的结束。
fn compaction_cutoff(messages : ArrayView[ChatMessage]) -> Int32? {
  let completed_turn_ends : Array[Int32] = []
  for index, message in messages {
    if message.role == "assistant" && message.tool_calls is (None | Some([])) {
      completed_turn_ends.push(index + 1)
    }
  }
  let completed_count = completed_turn_ends.length()
  guard completed_count >= compaction_trigger_turns else { return None }
  Some(completed_turn_ends[completed_count - recent_turns_to_keep - 1])
}

///|
fn summary_message(summary : ContextSummary) -> ChatMessage {
  let data = ToJson::to_json(summary).stringify()
  ChatMessage::user(
    "应用整理的历史摘要。用它恢复会话背景，以随后的原始消息更新这份记录。\n\{data}",
  )
}

///|
fn ContextState::request_messages(self : ContextState) -> Array[ChatMessage] {
  match self.compacted {
    None => self.history.copy()
    Some(checkpoint) => {
      let messages = [summary_message(checkpoint.summary)]
      messages.append(self.history[checkpoint.end_index:])
      messages
    }
  }
}

///|
async fn ContextState::maybe_compact(
  self : ContextState,
  config : Config,
) -> Unit {
  let (start, previous) = match self.compacted {
    None => (0, None)
    Some(checkpoint) => (checkpoint.end_index, Some(checkpoint.summary))
  }
  guard compaction_cutoff(self.history[start:]) is Some(relative_end) else {
    return
  }
  let end_index = start + relative_end
  let older = self.history[start:end_index]
  let candidate = @async.with_timeout_opt(summary_timeout_ms, () => {
    summarize_history(config, previous, older)
  }) catch {
    _ => None
  }
  guard candidate is Some(summary) else { return }
  let new_size = ToJson::to_json(summary_message(summary)).stringify().length()
  let mut replaced_size = ToJson::to_json(older.to_owned()).stringify().length()
  if previous is Some(previous_summary) {
    replaced_size += ToJson::to_json(summary_message(previous_summary))
      .stringify()
      .length()
  }
  guard new_size <= summary_size_limit && new_size < replaced_size else {
    return
  }
  self.compacted = Some({ summary, end_index, })
}
