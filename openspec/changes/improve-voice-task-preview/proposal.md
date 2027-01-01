# Proposal

**V2 · 语音预览、改口、多任务与可选精修**　《ToWork 架构评审与演进方案》§2.3、§2.4 P1-2/P1-3

## Why

边说边看的识别文字已经可用，用户仍需在录音中纠正日期或一次说出多项。精修失败不应影响已记下的内容。

## What Changes

- 在部分转写上展示候选事项，支持改口、拆分和仅对时间歧义追问。
- 仅在用户选择且符合账户限制时发起模型精修，分类、步骤和拆分均需可见建议。
- 用固定语料分别评估写入成功和一次正确，防止重放产生重复任务。

## Capabilities

### New Capabilities

- `voice-task-preview` 规定候选与最终提交的区别、歧义处理和精修授权。

### Modified Capabilities

## Impact

涉及快记用例、语音反馈、`AgentToolRegistry`、提案审批与模型传输。保持对话语音、账户授权、记忆暂停和现有取消语义。

建议由语音、Agent负责。前置条件为V1（`capture-todos-offline`）。
