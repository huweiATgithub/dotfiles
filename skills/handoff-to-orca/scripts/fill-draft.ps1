# WSL 通过标准输入传入 JSON。只对选定工作区里唯一的空白 Chat 设置一次文本。
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$element = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]::Descendants
$all = [System.Windows.Automation.Condition]::TrueCondition
$placeholder = 'Ask anything, @ to mention files, / for commands'

function Get-OrcaWorkspace {
    $items = $root.FindAll($scope, [System.Windows.Automation.PropertyCondition]::new(
        $element::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))
    $matchesById = @($items | Where-Object {
        $_.Current.AutomationId.StartsWith($prefix) -and $_.Current.AutomationId.EndsWith($suffix)
    })
    if ($matchesById.Count -ne 1) { throw '无法唯一定位 Orca 工作区' }
    return $matchesById[0]
}

function Test-OrcaSelected($item) {
    return $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected
}

function Get-OrcaEditor {
    $ws = Get-OrcaWorkspace
    if (-not (Test-OrcaSelected $ws)) { throw 'Orca 工作区已切换' }
    $visible = $root.FindAll($scope, $all) | Where-Object { -not $_.Current.IsOffscreen }
    $tabs = @($visible | Where-Object { $_.Current.Name.StartsWith('Close tab ') })
    $editors = @($visible | Where-Object {
        $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Edit -and
        $_.Current.Name -ceq $placeholder
    })
    $send = @($visible | Where-Object { $_.Current.Name -ceq 'Send' })
    if ($tabs.Count -ne 1 -or $tabs[0].Current.Name -cne "Close tab $($data.title)" -or
        $editors.Count -ne 1 -or $send.Count -ne 1) {
        throw '无法确认唯一的目标 Chat 和输入框'
    }
    $ed = $editors[0]
    return @{
        Workspace = $ws
        Editor = $ed
        Value = $ed.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        Text = $ed.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern)
        SendButton = $send[0]
    }
}

function Get-OrcaLines([string]$text) {
    # 编辑器可能合并连续空行。保留每一行的内容与顺序。
    return $text.Trim() -creplace '[\r\n]+', [char]10
}

function Set-OrcaDraft {
    $state = Get-OrcaEditor
    if ($state.SendButton.Current.IsEnabled -or $state.Editor.Current.IsPassword -or
        $state.Value.Current.IsReadOnly -or -not $state.Editor.Current.HasKeyboardFocus -or
        $state.Value.Current.Value.Trim() -cne $placeholder -or
        $state.Text.DocumentRange.GetText(-1).Trim() -cne $placeholder -or
        -not (Test-OrcaSelected $state.Workspace)) {
        throw '未确认输入框为空且有焦点，已保留现状'
    }
    $state.Value.SetValue($data.prompt)
    Start-Sleep -Milliseconds 1200
    $after = Get-OrcaEditor
    $expected = Get-OrcaLines $data.prompt
    if (-not $after.SendButton.Current.IsEnabled -or
        (Get-OrcaLines $after.Value.Current.Value) -cne $expected -or
        (Get-OrcaLines $after.Text.DocumentRange.GetText(-1)) -cne $expected) {
        throw '草稿回读未通过，请检查实际内容，勿重复写入'
    }
    'DRAFT_VERIFIED'
}

$data = [Console]::In.ReadToEnd() | ConvertFrom-Json
$repo, $path = $data.worktree -split '::', 2
if (-not $repo -or -not $path -or -not $data.title -or -not $data.prompt) { throw '缺少草稿参数' }
$prefix = "worktree-list-option-project%3Arepo%3A$repo%3Aruntime%3A"
$suffix = '%7C' + [uri]::EscapeDataString($data.worktree)
$windows = @(Get-Process -Name Orca | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
if ($windows.Count -ne 1) { throw '无法唯一定位 Orca 桌面窗口' }
$root = $element::FromHandle($windows[0].MainWindowHandle)
# Electron 初次启用辅助功能时需要先加载控件树。
$null = $root.FindAll($scope, $all)
Start-Sleep -Milliseconds 800
$workspace = Get-OrcaWorkspace
if (-not (Test-OrcaSelected $workspace)) {
    if ($workspace.Current.IsOffscreen) { throw '目标工作区在可视范围外' }
    $workspace.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Milliseconds 1200
}
Set-OrcaDraft
