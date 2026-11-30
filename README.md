# simple-agent

**用 MoonBit 写的命令行 Agent，支持 DeepSeek 流式回复和本地工具调用。** 在终端里可以看到模型发出的工具名和参数、程序执行的结果，以及模型据此生成的回答。

[终端演示](#终端演示) · [快速开始](#快速开始) · [执行流程](#执行流程) · [源码导览](#源码导览)

## 终端演示

```text
User>请用计算器计算 (12 + 3) * 4
工具调用> calculator({"expression":"(12 + 3) * 4"})
工具结果> 60
模型回复> (12 + 3) × 4 = 60。
```

| 工具 | 能做什么 | 参数示例 |
| --- | --- | --- |
| `calculator` | 解析四则运算，支持括号、负数和小数 | `{"expression":"(12 + 3) * 4"}` |
| `file_io` | 在 `agent-files/` 中读取或新建 UTF-8 文本文件 | `{"operation":"write","name":"guide.md","content":"# MoonBit 笔记"}` |

可以先输入「把 `# MoonBit 笔记` 写进 `guide.md`」，再输入「读一下 `guide.md`」。文件保存在 `agent-files/guide.md`。文件名可带 `.md`、`.json`、`.csv` 等扩展名，短名默认补 `.txt`。写入采用新建模式，重复演示时可以换一个文件名。

## 快速开始

**1. 准备工具链与密钥。** 安装 MoonBit 工具链，并在 DeepSeek 开放平台获取 API Key。 [MoonBit 安装](https://www.moonbitlang.cn/download/) · [DeepSeek 开放平台](https://platform.deepseek.com/)

**2. 创建本地配置与文件目录。** 在仓库根目录的 PowerShell 中运行以下命令。

```powershell
if (-not (Test-Path -LiteralPath .env)) {
  Copy-Item -LiteralPath .env.example -Destination .env
}
if (-not (Test-Path -LiteralPath agent-files)) {
  New-Item -ItemType Directory -Path agent-files | Out-Null
}
```

把自己的密钥填到 `.env` 的 `DEEPSEEK_API_KEY`。示例文件预设了 API 地址和模型，切换模型时可以调整 `DEEPSEEK_MODEL`。读取的文件内容会作为工具结果发给模型，演示时请使用示例文本。 [配置模板](.env.example) · [DeepSeek API 文档](https://api-docs.deepseek.com/zh-cn/)

**3. 启动终端应用。** 在提示符 `User>` 后输入问题，按 Enter 发送。回复期间按 Ctrl+C 可中断本轮，等待输入时按 Ctrl+C 或 Ctrl+D 退出。

```powershell
moon run cmd/main --target native
```

## 执行流程

```mermaid
sequenceDiagram
    participant CLI as 终端
    participant A as Agent
    participant M as DeepSeek
    participant T as 本地工具
    CLI->>A: 提交问题
    loop 收到最终回答前，最多 5 次模型请求
        A->>M: 对话历史与工具定义
        M-->>A: SSE 回复片段
        A-->>CLI: 实时显示思考与正文
        opt 收到工具调用
            A->>T: 拼完整参数后执行工具
            T-->>A: 返回结果
            Note over A,M: 下一次请求携带工具结果和 tool_call_id
        end
    end
    A-->>CLI: 回到输入提示符
```

- **拼接流式工具调用。** 同一次回复中可能交错返回多个调用片段。客户端按 `index` 合并调用 ID、工具名和参数，收到 `[DONE]` 后再执行。每条结果通过 `tool_call_id` 对应原调用。
- **提交当前轮次。** 助手消息和工具结果先积累在本轮的临时消息列表中，收到最终回答后再合入进程内的对话历史。
- **用同一个注册表声明和执行工具。** `Tool` 接口提供名称、描述、参数 Schema 和异步执行方法。`ToolBox` 既生成发给模型的工具定义，也在收到调用后按名称找到实现。

## 源码导览

顺着一次输入读代码，可以从终端入口跟到模型和本地工具。

| 文件 | 职责 |
| --- | --- |
| [cmd/main/main.mbt](cmd/main/main.mbt) | 读取终端输入，注册工具，展示流式事件和处理中断 |
| [agent.mbt](agent.mbt) | 管理对话上下文，执行工具，把结果交回模型 |
| [llm.mbt](llm.mbt) · [types.mbt](types.mbt) | 发送 Chat Completions 请求，解析 SSE 和 JSON 消息 |
| [tools.mbt](tools.mbt) | 工具接口、注册表和参数 Schema |
| [calculator.mbt](calculator.mbt) · [file_tool.mbt](file_tool.mbt) | 递归下降解析算术表达式，以及校验文件名并读写文本 |

## 测试

```powershell
moon test --target native
```

用例覆盖请求序列化、流式增量解析、工具调用 ID、计算器的运算优先级与除零、输入编辑以及配置加载。 [黑盒测试](simple-agent_test.mbt) · [白盒测试](simple-agent_wbtest.mbt)

## 参考与许可

项目以 MoonBit Agent 系列为学习参考，采用 Apache-2.0 许可。 [参考课程](https://www.bilibili.com/video/BV1oQeM6uEMb/) · [LICENSE](LICENSE)
