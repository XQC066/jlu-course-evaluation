# 吉林大学期末评教自动化

[English](#english-summary) · 简体中文

一个基于 Windows UI Automation 的轻量脚本，外加一个 DeepSeek Harness（DSH）skill，用于在用户本人已登录的 Edge 浏览器中批量完成吉林大学教学质量管理平台（`ievaluate.jlu.edu.cn`）的期末教师评价。

默认行为：把每个评分题设为该题的最高分，填写第 8 题建议和高分“评分原因”，提交后自动前进到下一位教师/下一门课程。脚本会在“教学质量总评表”之前停止，也不会点击“忽略问卷”。

> 请在运行前确认：这是你自己的账号，并且你确实希望提交这些评价。**先跑 `-DryRun`，再跑正式流程。**

## 功能

- 自动识别 Edge 窗口，并校验地址栏属于 `ievaluate.jlu.edu.cn`
- 不硬编码满分：从 UI Automation 的 `RangeValue.Maximum` 读取每一题的最高分
- 支持题数不同的表单（如 6 题、7 题）和一门课多位教师
- 自动填写“请输入您的回答”及“评分原因”弹窗
- 自动点击“下一位教师/下一门课程”
- 遇到“教学质量总评表”自动停止
- `-DryRun` 只读识别，不写分、不提交
- Windows PowerShell 5.1 + UI Automation，无需额外 npm/Python 依赖

## 仓库结构

```text
.
├── SKILL.md        # DSH skill 说明（放在技能目录根部时可直接被发现）
├── auto_eval.ps1   # 核心自动化脚本
└── README.md       # 本文件
```

## 环境要求

- Windows 10/11
- Microsoft Edge 已登录吉林大学教学质量管理平台
- Windows PowerShell 5.1（命令中使用 `powershell.exe`）
- 运行脚本时，Edge 当前标签页应处于一条教师评价表单，或处于“提交成功”弹窗
- 不需要把账号密码交给脚本；脚本复用已打开的浏览器会话

## 安装

### 作为 DSH skill 使用

把本仓库放到：

```text
%USERPROFILE%\.dsh\skills\jlu-course-evaluation\
```

确保该目录下直接有 `SKILL.md`、`auto_eval.ps1`（和 `README.md`）。DSH 启动或刷新技能目录后，会以 skill 名 `jlu-course-evaluation` 发现它。

例如（目标目录不存在时）：

```powershell
git clone https://github.com/XQC066/jlu-course-evaluation.git "$env:USERPROFILE\.dsh\skills\jlu-course-evaluation"
```

### 直接使用脚本

克隆或复制仓库后，在仓库目录中运行脚本即可，不需要安装成 DSH skill。

## 使用

1. 在 Edge 中登录平台，进入 **我的任务 → 期末学生评价（校级）**，打开第一条待评教师表单。
2. 先做只读识别：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\auto_eval.ps1" -DryRun
```

预期输出类似：

```text
[19:07:05] 目标窗口：吉林大学-教学质量管理平台 ...
[19:07:05] === 第 1 条教师表单 ===
[19:07:05] 识别到 7 个评分题，满分：20, 15, 15, 20, 10, 10, 10
[19:07:05] DryRun：仅识别，未写入任何分数，未提交。
```

3. 确认无误后正式运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\auto_eval.ps1" -Count 0
```

4. 到 **我的任务** 检查：
   - “期末学生评价（校级）”状态为「已完成」
   - 进度为 `27/27`（以当学期实际数量为准）

## 参数

| 参数 | 说明 |
| --- | --- |
| `-Count 0` | 默认。自动处理后续教师表单，直到没有更多教师表单 |
| `-Count N` | 只处理 N 条，达到后停在提交成功弹窗，不自动点下一条 |
| `-Comment "..."` | 第 8 题“建议/意见”的文本 |
| `-Reason "..."` | 高分时“评分原因”弹窗文本 |
| `-Hwnd 12345` | 指定 Edge 窗口句柄；省略时按窗口标题自动识别 |
| `-DryRun` | 只识别当前表单和各题满分，不写入、不提交 |
| `-TimeoutSeconds 25` | 等待页面、弹窗或下一条按钮的超时秒数 |

默认文本：

```text
Comment: 老师认真负责，课程内容充实，实践收获很大。
Reason:  老师教学认真负责，课程内容丰富，实践指导到位，我收获很大。
```

## 工作原理

1. 通过 UI Automation 找到 Edge 中标题包含“教学质量管理平台”的窗口，并检查当前标签页 URL。
2. 找到当前教师评价表单中的 `Spinner` 控件。
3. 对每个 `Spinner` 读取 `RangeValue.Maximum`，再用 `ValuePattern.SetValue` 写入最大值。
4. 填写第 8 题建议。
5. 触发“提交”。
6. 如果出现“评分原因”弹窗，填写原因并点“确定”。
7. 点击“下一位教师”或“下一门课程”，继续处理下一条。
8. 当页面进入“教学质量总评表”或找不到下一条教师按钮时停止。

## 注意事项

- **只操作自己的账号**。运行前请确认当前 Edge 登录的是你本人的吉林大学账号。
- **不要点击“忽略问卷”**：它是不可逆的。
- 高分提交会触发“评分原因”弹窗；脚本会使用 `-Reason` 的文本。
- 脚本**不会自动处理“教学质量总评表”**；它是另一项任务，遇到时会停止。
- 不支持其它学校或其它平台；网站 UI 改版后按钮名称/控件结构可能变化。
- 使用自动化前，请确认符合学校关于评教的相关规定。

## 已知限制

- 仅支持 Windows 与 Edge。
- 需要用户先打开一条待评教师表单；脚本不会从任务列表自动点进第一条表单。
- 不处理登录、验证码或统一身份认证。
- 只处理教师评价表单，不处理总评表、忽略问卷等其它流程。
- 默认按题取最高分；如需非满分，应修改脚本逻辑并自行确认。

## 故障排查

| 现象 | 处理 |
| --- | --- |
| 未找到平台窗口 | 确认 Edge 已打开，窗口标题包含“教学质量管理平台”；必要时用 `-Hwnd` |
| 当前标签页不是平台 | 切到 `ievaluate.jlu.edu.cn` 的正确标签页后再运行 |
| 未找到教师评价表单 | 先在任务列表打开一条待评教师表单 |
| 找不到下一条按钮 | 检查页面停在“提交成功”“评分原因”还是总评表；不要盲目重试 |
| 任务进度没有全满 | 到“我的任务”核对；检查是否漏掉“下一位教师”或误点“忽略问卷” |

## License

本仓库目前没有附带 `LICENSE` 文件。如计划作为正式开源项目发布，请补充许可证（例如 MIT）。

## English summary

A Windows UI Automation script and a DeepSeek Harness skill for batch-completing Jilin University course evaluations in Edge. It sets each rating item to its per-question maximum, fills required text, handles the high-score reason dialog, advances through teachers and courses, and stops before the overall evaluation form. Run with `-DryRun` first. Requires Windows, Edge logged into `ievaluate.jlu.edu.cn`, and Windows PowerShell 5.1. Use only with your own account and in accordance with your school's evaluation rules.
