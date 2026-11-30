///|
/// 白盒测试：可访问包内实现。

///|

///|
/// 测试 env_or：环境变量存在时取其值，缺失时回退到默认值。
test "env_or 回退到默认值" {
  // 先清掉可能存在的环境变量，避免环境污染
  @env.unset_env_var("SIMPLE_AGENT_TEST_KEY")
  let fallback = env_or("SIMPLE_AGENT_TEST_KEY", "默认值")
  assert_eq(fallback, "默认值")
  // 设置后应取到实际值
  @env.set_env_var("SIMPLE_AGENT_TEST_KEY", "实际值")
  let actual = env_or("SIMPLE_AGENT_TEST_KEY", "默认值")
  assert_eq(actual, "实际值")
  @env.unset_env_var("SIMPLE_AGENT_TEST_KEY")
}

///|
/// 测试 load_dotenv：能正确解析 KEY=VALUE、注释与空行。
async test "load_dotenv 解析 .env 格式" {
  // 构造一个临时 .env 内容并写入
  let content = "# 这是注释\nDEEPSEEK_BASE_URL=https://api.deepseek.com\n\nDEEPSEEK_MODEL=deepseek-v4-flash\n"
  @fs.write_file(
    ".env.test",
    content,
    create_mode=@fs.CreateMode::CreateOrTruncate,
  )
  // 加载并校验
  load_dotenv(path=".env.test")
  assert_eq(@env.get_env_var("DEEPSEEK_MODEL"), Some("deepseek-v4-flash"))
  assert_eq(
    @env.get_env_var("DEEPSEEK_BASE_URL"),
    Some("https://api.deepseek.com"),
  )
  // 清理
  @fs.remove(".env.test")
}
