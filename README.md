# AI 需求确认 · v1.0

让 AI 先整理、归纳并复述需求，再由你决定下一步：

1. **进行执行**：确认后开始任务。
2. **修改并补充**：合并你的修改后重新确认。
3. **AI 自动补充和调整内容**：补全建议，再等你确认。

支持需求版本绑定、暂停恢复、交互模式切换；另附可独立安装的“功能去重与复用”规则。默认每个新需求都确认，同一任务执行中不反复确认。

## 下载与安装

从 [Releases](https://github.com/461777419-dev/yao-ai-/releases/latest) 下载 ZIP 并解压，在目录中打开 PowerShell：

```powershell
# Codex 用户级安装，保留原配置并自动备份
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Target Codex
# 已安装旧版且确认更新技能内容时
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Target Codex -UpdateSkill
# 只读检查安装结果
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Target Codex -Action Diagnose
# 卸载受管理内容，保留其他规则及自定义文件
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Target Codex -Action Uninstall
```

安装后新建聊天测试。默认安装全部组件；`-Component Confirmation` 只装需求确认，`-Component Reuse` 只装功能去重。安装前请检查脚本；更新技能会备份并替换对应文件。

## 其他 AI

用户级安装支持 `Codex`、`ClaudeCode`、`GeminiCLI`。项目级还支持 `Cursor`、`Copilot`、`Windsurf`、`Cline`、`Roo`：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Target Cursor -Scope Project -Root 'D:\MyProject'
```

macOS/Linux 已有 PowerShell 7 时可用 `pwsh -File ./Install.ps1 ...`；否则手动配置即可。

ChatGPT、DeepSeek、豆包等聊天产品，可将 `GLOBAL-RULES.md` 放进其自定义指令；需要去重规则时再加入 `FUNCTION-REUSE.md`。不支持全局指令的平台只能用于当前对话或指定助手，上传 ZIP 不等于全局安装。不同版本的规则入口与支持范围以目标工具为准。

**真实按钮依赖平台提供选择工具；不支持时回复 1/2/3。** 指令不能保证所有模型、模式和旧聊天都自动遵守，也不能修复客户端界面。

## 日常指令

- “暂停等待 / 继续确认 / 重新显示选项 / 取消需求”。无回复活动等待最多两分钟，随后暂停，绝不默认执行。
- “切换为仅复杂任务确认 / 恢复每个需求确认 / 关闭需求确认”，默认只影响当前会话。
- 需求修改后升级修订号，旧选项不会被视为新版授权；此行为由模型遵循规则实现，不是程序级拦截。

## 维护与打包

核心来源为 `GLOBAL-RULES.md`，详细来源为 `workflow-details.md`，`Build.ps1` 生成技能文件。交付统一使用：

```powershell
.\Package.ps1 -OutputPath 'D:\Packages\yao-ai-v1.0.zip'
# 安装逻辑修改后追加 -RunInstallChecks
```

打包前按白名单收录并检查版本、语法、引用与完全重复的规则，生成文件清单和 SHA256；不自动改变语义。检查失败不发布新包，已有同名文件拒绝覆盖。备份、个人配置及临时文件不会上传。

文件级安装、迁移和回滚已验证；各平台真实交互未全面验证，不能承诺 Token 降幅。详见 `VALIDATION.md`。
