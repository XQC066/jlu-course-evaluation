<#
.SYNOPSIS
    吉林大学教学质量管理平台（ievaluate.jlu.edu.cn）期末教师评价自动化。

.DESCRIPTION
    使用 Windows UI Automation 操作当前已登录的 Edge 窗口，不依赖鼠标模拟。
    每个评分项都会设为该题的 RangeValue 最大值（满分）。
    自动填写第 8 题建议、处理高分「评分原因」弹窗，并点击「下一位教师/下一门课程」。
    当页面进入「教学质量总评表」或没有下一条教师表单时自动停止，不会自动填写总评表。
    不会点击「忽略问卷」（不可逆）。

.PARAMETER Count
    要处理的教师表单数量。0 表示一直处理到没有教师表单为止（默认）。

.PARAMETER Comment
    教师评价第 8 题（建议/意见）的文本。

.PARAMETER Reason
    高分「评分原因」弹窗的文本。

.PARAMETER Hwnd
    Edge 主窗口句柄；0 表示按窗口标题自动查找。

.PARAMETER DryRun
    只识别当前表单并打印各题满分，不写入任何分数，也不提交。

.PARAMETER TimeoutSeconds
    等待页面、弹窗或下一条按钮的最长秒数，默认 25 秒。

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\auto_eval.ps1 -Count 0

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\auto_eval.ps1 -DryRun

.NOTES
    仅用于用户本人的吉林大学评教账号；运行前必须得到用户明确授权。
    需要 Windows PowerShell 5.1（powershell.exe）与已打开的 Edge。
#>
[CmdletBinding()]
param(
    [int]$Count = 0,
    [string]$Comment = "老师认真负责，课程内容充实，实践收获很大。",
    [string]$Reason = "老师教学认真负责，课程内容丰富，实践指导到位，我收获很大。",
    [int]$Hwnd = 0,
    [switch]$DryRun,
    [int]$TimeoutSeconds = 25
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$CT = [System.Windows.Automation.ControlType]

function Write-Log([string]$Message) {
    Write-Output ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message)
}

function New-Cond([object]$Property, [object]$Value) {
    New-Object System.Windows.Automation.PropertyCondition($Property, $Value)
}

function Get-EdgeWindow {
    param([int]$Handle)

    if ($Handle -ne 0) {
        $byHwnd = $AE::RootElement.FindFirst($TS::Children, (New-Cond $AE::NativeWindowHandleProperty $Handle))
        if ($byHwnd) { return $byHwnd }
        throw "未找到句柄为 $Handle 的窗口。"
    }

    $windows = $AE::RootElement.FindAll($TS::Children, (New-Cond $AE::ControlTypeProperty $CT::Window))
    foreach ($w in $windows) {
        $name = $w.Current.Name
        if ($name -and $name -match '教学质量管理平台|ievaluate\.jlu\.edu\.cn') {
            return $w
        }
    }
    throw "未找到「吉林大学-教学质量管理平台」的 Edge 窗口。请先在 Edge 中打开并登录平台。"
}

function Get-Document([object]$Root) {
    $Root.FindFirst($TS::Descendants, (New-Cond $AE::ControlTypeProperty $CT::Document))
}

function Find-Button([object]$Root, [string]$NormalizedName) {
    $buttons = $Root.FindAll($TS::Descendants, (New-Cond $AE::ControlTypeProperty $CT::Button))
    foreach ($b in $buttons) {
        $name = $b.Current.Name
        if ($name -and (($name -replace '\s', '') -eq $NormalizedName)) {
            return $b
        }
    }
    return $null
}

function Invoke-Button([object]$Button) {
    $p = $Button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $p.Invoke()
}

function Set-Value([object]$Element, [string]$Value) {
    $p = $Element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    $p.SetValue($Value)
}

function Get-AddressBarValue([object]$Edge) {
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Cond $AE::ControlTypeProperty $CT::Edit),
        (New-Cond $AE::NameProperty '地址和搜索栏')
    )
    $bar = $Edge.FindFirst($TS::Descendants, $cond)
    if (-not $bar) { return $null }
    $vp = $bar.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    return $vp.Current.Value
}

function Test-TotalEvaluationForm([object]$Edge) {
    $texts = $Edge.FindAll($TS::Descendants, (New-Cond $AE::ControlTypeProperty $CT::Text))
    foreach ($t in $texts) {
        $name = $t.Current.Name
        if ($name -and $name -like '*教学质量总评表*') { return $true }
    }
    return $false
}

function Wait-TeacherForm {
    param([object]$Edge, [int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)

    while ((Get-Date) -lt $deadline) {
        $doc = Get-Document $Edge
        if ($doc) {
            $spinners = $doc.FindAll($TS::Descendants, (New-Cond $AE::ControlTypeProperty $CT::Spinner))
            $submit = Find-Button $doc '提交'
            if ($spinners -and $spinners.Count -ge 1 -and $submit) {
                return [pscustomobject]@{ Document = $doc; Spinners = $spinners; Submit = $submit }
            }
        }
        if (Test-TotalEvaluationForm $Edge) {
            return [pscustomobject]@{ TotalForm = $true }
        }
        Start-Sleep -Milliseconds 250
    }
    return $null
}

function Wait-ReasonModal {
    param([object]$Edge, [int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Cond $AE::ControlTypeProperty $CT::Window),
        (New-Cond $AE::NameProperty '评分原因')
    )
    while ((Get-Date) -lt $deadline) {
        $doc = Get-Document $Edge
        if ($doc) {
            $modal = $doc.FindFirst($TS::Descendants, $cond)
            if ($modal) { return $modal }
        }
        Start-Sleep -Milliseconds 250
    }
    return $null
}

function Wait-NextOrTotal {
    param([object]$Edge, [int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $next = Find-Button $Edge '下一位教师'
        if (-not $next) { $next = Find-Button $Edge '下一门课程' }
        if ($next) { return [pscustomobject]@{ NextButton = $next } }
        if (Test-TotalEvaluationForm $Edge) { return [pscustomobject]@{ TotalForm = $true } }
        Start-Sleep -Milliseconds 250
    }
    return $null
}

$edge = Get-EdgeWindow -Handle $Hwnd
$url = Get-AddressBarValue $edge
if ($url -and $url -notmatch 'ievaluate\.jlu\.edu\.cn') {
    throw "当前 Edge 标签页不是吉林大学教学质量管理平台：$url"
}
Write-Log "目标窗口：$($edge.Current.Name)"

if (-not $DryRun) {
    $resume = Find-Button $edge '下一位教师'
    if (-not $resume) { $resume = Find-Button $edge '下一门课程' }
    if ($resume) {
        Write-Log "检测到上一条提交成功弹窗，点击：$($resume.Current.Name -replace '\s', '')"
        Invoke-Button $resume
        Start-Sleep -Milliseconds 1800
    }
}

$processed = 0
$index = 0
while ($true) {
    $index++
    if ($Count -gt 0 -and $index -gt $Count) { break }

    Write-Log "=== 第 $index 条教师表单 ==="
    $form = Wait-TeacherForm -Edge $edge -Seconds $TimeoutSeconds
    if (-not $form) {
        if (Test-TotalEvaluationForm $edge) {
            Write-Log "已到达「教学质量总评表」，停止，不会自动填写该表。"
            break
        }
        if ($DryRun) {
            Write-Log "DryRun：当前页面未识别到教师评价表单（可能位于任务列表或其它页面）。"
            break
        }
        throw "未找到教师评价表单。请确认已登录、已打开待评教的教师表单，并检查 Edge 窗口。"
    }
    if ($form.TotalForm) {
        Write-Log "已到达「教学质量总评表」，停止，不会自动填写该表。"
        break
    }

    $maxima = @()
    foreach ($spinner in $form.Spinners) {
        $rv = $spinner.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern)
        $maxima += [int]$rv.Current.Maximum
    }
    Write-Log "识别到 $($form.Spinners.Count) 个评分题，满分：$($maxima -join ', ')"

    if ($DryRun) {
        Write-Log "DryRun：仅识别，未写入任何分数，未提交。"
        break
    }

    foreach ($spinner in $form.Spinners) {
        $rv = $spinner.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern)
        $max = [int]$rv.Current.Maximum
        Set-Value $spinner ([string]$max)
    }
    Write-Log "所有评分题已设为该题满分"

    $editCond = New-Object System.Windows.Automation.AndCondition(
        (New-Cond $AE::ControlTypeProperty $CT::Edit),
        (New-Cond $AE::NameProperty '请输入您的回答')
    )
    $textarea = $form.Document.FindFirst($TS::Descendants, $editCond)
    if ($textarea) {
        Set-Value $textarea $Comment
        Write-Log "已填写第8题建议"
    } else {
        Write-Log "警告：未找到第8题建议输入框"
    }

    Start-Sleep -Milliseconds 300
    Invoke-Button $form.Submit
    Write-Log "已点击提交"

    $modal = Wait-ReasonModal -Edge $edge -Seconds 15
    if ($modal) {
        $reasonEdit = $modal.FindFirst($TS::Descendants, (New-Cond $AE::ControlTypeProperty $CT::Edit))
        if (-not $reasonEdit) { throw "「评分原因」弹窗中未找到输入框。" }
        Set-Value $reasonEdit $Reason
        $ok = Find-Button $modal '确定'
        if (-not $ok) { throw "「评分原因」弹窗中未找到「确定」按钮。" }
        Invoke-Button $ok
        Write-Log "已填写评分原因并确认"
    } else {
        Write-Log "未出现「评分原因」弹窗，继续检查结果"
    }

    $processed++

    if ($Count -gt 0 -and $index -ge $Count) {
        Write-Log "已达到指定数量 $Count，停止（不点击下一条）。"
        break
    }

    $after = Wait-NextOrTotal -Edge $edge -Seconds $TimeoutSeconds
    if (-not $after) {
        throw "提交后未找到「下一位教师/下一门课程」，也未进入「教学质量总评表」。请检查页面。"
    }
    if ($after.TotalForm) {
        Write-Log "所有教师表单已处理完毕，页面自动进入「教学质量总评表」，停止。"
        break
    }
    Write-Log "点击：$($after.NextButton.Current.Name -replace '\s', '')"
    Invoke-Button $after.NextButton
    Start-Sleep -Milliseconds 1800
}

Write-Log "本次共提交 $processed 条教师评价。"
Write-Log "请到「我的任务」确认「期末学生评价（校级）」显示「已完成」，并核对进度为 27/27（以当学期实际数量为准）。"
