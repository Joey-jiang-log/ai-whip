# 催AI (ai-whip)

只做一件事的 macOS 极简菜单栏小工具：**按一下快捷键，原地把你说给 AI 的普通需求转译成「骂 AI / 催 AI」的口语施压版**。平时安静驻留在顶部菜单栏，不需要打开任何主窗口，也不用点按钮。

## 一键安装（无需安装包，本机源码 20 秒编译）

直接打开 Mac 的「终端」，粘贴执行这一行命令（全仓纯 Swift 文本源码，本机现编、不会被系统报「已损坏」）：

```bash
curl -fsSL https://raw.githubusercontent.com/Joey-jiang-log/ai-whip/main/install.sh | bash
```

> 系统要求：macOS 13+，以及系统自带编译工具（若未装过，系统会提示或可先执行 `xcode-select --install`）。

## 核心交互

1. 在任意 AI 工具（Cursor、Antigravity、ChatGPT / Claude / DeepSeek 网页、Codex、Warp、Terminal / iTerm2 等）的输入框里正常打字。
2. **只按 1 个键——单按右 `⌥`（`右⌥`）**：
   - **原地替换**：自动把你打的客气需求转译成口语化催办/开骂版本并直接填回输入框（保留剪贴板原内容、代码块和 `/fix` 等斜杠指令）。
   - **连按换一句**：对当前话术不够解气时，再按一次 **`右⌥`** 会基于你的**原始输入**换一句全新措辞，绝不套娃二次加工。
   - **空框直接开骂**：懒得打字时，在空输入框里按 **`右⌥`** 直接填入一句现成催办/开骂话术。
3. **按 2 个键——`⇧ + 右⌥`**：瞬间升级一档火力（`职场催办 → 毒舌监工 → 红温咆哮 → PUA 老板`）并基于原话重译。

> 也可在菜单栏面板里切换为极简两键组合 **`⌥↩`**、**`⌃↩`** 或 **`⌃⌥↩`**。

## 首次使用权限说明

macOS 要求跨应用读取与回填输入框时必须有一次 **「辅助功能 (Accessibility)」** 授权：
- 首次启动 `催AI` 会自动弹出引导，点 **「打开辅助功能设置」** 并勾选 `催AI` 即可。
- 若后续重装/更新，系统设置里开关虽看着开启但仍提示未授权时，请在「辅助功能」里选中 `催AI` 点左下角 `-` 移除后重新添加勾选。

## 常用配置（点击菜单栏闪电图标或双击 App 呼出面板）

- **四档火力**：`职场催办` / `毒舌监工` / `红温咆哮` / `PUA 老板`
- **快捷键预设**：`单按 右⌥`（默认）、`⌥↩`、`⌃↩`、`⌃⌥↩`
- **转译后自动回车发送**：默认关闭防误发，可按习惯开启
- **开机自动启动**：支持一键开启
- **离线毫秒级本地引擎 + 可选模型改写**：默认纯本地离线转译（<5ms、零费用）；如需大模型重写，可在「进阶」里填入 OpenAI 兼容接口（超时自动回退本地）

## 手动克隆构建与测试

```bash
# 仅构建当前芯片原生版到 dist/催AI.app
bash scripts/build-macos.sh --native

# 或构建 arm64 + x86_64 通用版
bash scripts/build-macos.sh

# 运行单元测试
swiftc -parse-as-library -framework Foundation \
  Sources/Models.swift \
  Sources/RewriteEngine.swift \
  Tests/RewriteEngineTests.swift \
  -o /tmp/ai-whip-tests && /tmp/ai-whip-tests && rm -f /tmp/ai-whip-tests
```
