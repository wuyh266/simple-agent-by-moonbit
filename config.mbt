///|
/// 配置加载：从 .env 文件读取 DeepSeek API 的密钥与模型设置。

///|

///|
/// DeepSeek API 连接配置。
pub struct Config {
  /// API 基础地址（OpenAI 兼容格式的 base_url，见官方文档）
  base_url : String
  /// 在 platform.deepseek.com 申请到的 API Key
  api_key : String
  /// 模型名称，如 deepseek-v4-pro / deepseek-v4-flash
  model : String
}

///|
/// 读取环境变量，缺省时使用默认值。
fn env_or(name : String, default : String) -> String {
  match @env.get_env_var(name) {
    Some(v) => v
    None => default
  }
}

///|
/// 从 .env 文件加载环境变量（dotenv 风格）。
///
/// 文件格式：每行 `KEY=VALUE`，空行与 `#` 开头的注释会被忽略。
/// 文件不存在时静默跳过（例如生产环境已通过其他方式设置好环境变量）。
pub async fn load_dotenv(path? : String = ".env") -> Unit {
  let content = @fs.read_file(path).text() catch { _ => return }
  for line in content.split("\n") {
    let line = line.trim()
    // 跳过空行与注释行
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    // 按第一个 = 分割成 KEY / VALUE
    let pos = match line.find("=") {
      Some(p) => p
      None => continue
    }
    let key = line[:pos].trim().to_owned()
    let value = line[pos + 1:line.length()].trim().to_owned()
    if !key.is_empty() {
      @env.set_env_var(key, value)
    }
  }
}

///|
/// 从环境变量构造 Config，未设置时使用官方默认值。
pub fn config_from_env() -> Config {
  {
    base_url: env_or("DEEPSEEK_BASE_URL", "https://api.deepseek.com"),
    api_key: env_or("DEEPSEEK_API_KEY", ""),
    model: env_or("DEEPSEEK_MODEL", "deepseek-v4-pro"),
  }
}
