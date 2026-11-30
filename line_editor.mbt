///|
pub struct LineEditor {
  chars : Array[Char]
}

///|
pub fn LineEditor::new() -> LineEditor {
  { chars: [], }
}

///|
pub fn LineEditor::push(self : LineEditor, c : Char) -> Unit {
  self.chars.push(c)
}

///|
pub fn LineEditor::backspace(self : LineEditor) -> Bool {
  match self.chars.pop() {
    Some(_) => true
    None => false
  }
}

///|
pub fn LineEditor::is_empty(self : LineEditor) -> Bool {
  self.chars.is_empty()
}

///|
pub fn LineEditor::content(self : LineEditor) -> String {
  String::from_array(self.chars)
}

///|
/// 提交后清空当前输入行。
pub fn LineEditor::clear(self : LineEditor) -> Unit {
  self.chars.clear()
}
