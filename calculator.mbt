///|
#derive(Debug)
pub suberror CalcError {
  CalcError(String)
}

///|
pub struct Calculator {}

///|
pub fn Calculator::new() -> Calculator {
  Calculator::{ }
}

///|
pub impl Tool for Calculator with fn name(_self) {
  "calculator"
}

///|
pub impl Tool for Calculator with fn description(_self) {
  "计算四则运算表达式，支持 +、-、*、/、括号和小数。"
}

///|
pub impl Tool for Calculator with fn parameters(_self) {
  {
    "type": "object",
    "properties": {
      "expression": {
        "type": "string",
        "description": "要计算的数学表达式，例如 2+3*4 或 (1+2)*3",
      },
    },
    "required": ["expression"],
  }
}

///|
pub impl Tool for Calculator with fn execute(_self, args) {
  guard args is Object({ "expression": String(expression), .. }) else {
    raise CalcError("参数需要包含 expression 字符串")
  }
  let result = evaluate(expression)
  let integer = result.to_int()
  if result == integer.to_double() {
    integer.to_string()
  } else {
    result.to_string()
  }
}

///|
/// 递归下降解析，expr 处理加减，term 处理乘除，factor 处理数字、括号和负号。
priv struct Parser {
  chars : Iter[Char]
  mut lookahead : Char?
  mut depth : Int32
}

///|
fn Parser::advance(self : Parser) -> Unit {
  self.lookahead = self.chars.next()
}

///|
fn Parser::skip_whitespace(self : Parser) -> Unit {
  while self.lookahead is Some(ch) && ch.is_whitespace() {
    self.advance()
  }
}

///|
fn Parser::number(self : Parser) -> Double raise CalcError {
  let text = StringBuilder()
  while self.lookahead is Some(ch) && (ch.is_digit(10) || ch == '.') {
    text.write_char(ch)
    self.advance()
  }
  guard !text.is_empty() else { raise CalcError("期望数字") }
  @string.parse_double(text.to_string()) catch {
    _ => raise CalcError("无效数字")
  }
}

///|
fn Parser::factor(self : Parser) -> Double raise CalcError {
  guard self.depth < 128 else { raise CalcError("表达式嵌套过深") }
  self.depth += 1
  defer {
    self.depth -= 1
  }
  self.skip_whitespace()
  match self.lookahead {
    Some('-') => {
      self.advance()
      -self.factor()
    }
    Some('(') => {
      self.advance()
      let value = self.expr()
      guard self.lookahead is Some(')') else {
        raise CalcError("缺少右括号")
      }
      self.advance()
      value
    }
    _ => self.number()
  }
}

///|
fn Parser::term(self : Parser) -> Double raise CalcError {
  let mut value = self.factor()
  for ;; {
    self.skip_whitespace()
    match self.lookahead {
      Some('*') => {
        self.advance()
        value = value * self.factor()
      }
      Some('/') => {
        self.advance()
        let divisor = self.factor()
        guard divisor != 0.0 else { raise CalcError("除数为零") }
        value = value / divisor
      }
      _ => break
    }
  }
  value
}

///|
fn Parser::expr(self : Parser) -> Double raise CalcError {
  let mut value = self.term()
  for ;; {
    self.skip_whitespace()
    match self.lookahead {
      Some('+') => {
        self.advance()
        value = value + self.term()
      }
      Some('-') => {
        self.advance()
        value = value - self.term()
      }
      _ => break
    }
  }
  value
}

///|
pub fn evaluate(expression : String) -> Double raise CalcError {
  let chars = expression.iter()
  let parser = Parser::{ chars, lookahead: chars.next(), depth: 0, }
  let result = parser.expr()
  guard parser.lookahead is None else {
    raise CalcError("表达式有多余字符")
  }
  guard result.is_finite() else { raise CalcError("计算结果超出范围") }
  result
}
