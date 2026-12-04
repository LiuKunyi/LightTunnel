[CmdletBinding()]
param(
    [ValidateSet('Install', 'Task', 'UpdateCompletion')]
    [string]$Action = 'Install',
    [string]$ExpectedUser = '',
    [string]$InstallRoot = '',
    [string]$CompletionVersion = '',
    [ValidateSet('Install', 'Remove')]
    [string]$TaskAction = 'Install',
    [switch]$EnableStartup
)

$ErrorActionPreference = 'Stop'
$PxCompletionVersion = if ($CompletionVersion) { $CompletionVersion } else { '1.0.0' }
$root = [IO.Path]::GetFullPath($PSScriptRoot)
$manager = Join-Path $root 'main.ps1'
$launcher = Join-Path $root 'px.cmd'
$taskName = 'LightTunnel-TUN'
$legacyTaskName = 'PortableMihomo-TUN'
$beginMarker = '# LightTunnel px completion BEGIN'
$endMarker = '# LightTunnel px completion END'
$legacyBeginMarker = '# Portable Mihomo px completion BEGIN'
$legacyEndMarker = '# Portable Mihomo px completion END'
if ($InstallRoot) {
    $root = [IO.Path]::GetFullPath($InstallRoot)
    $manager = Join-Path $root 'main.ps1'
    $launcher = Join-Path $root 'px.cmd'
}

function Write-Title([string]$Text) {
    Write-Host ''
    Write-Host ('=== {0} ===' -f $Text) -ForegroundColor Cyan
}

function Get-ProfilePaths {
    $documents = [Environment]::GetFolderPath('MyDocuments')
    @(
        [string]$PROFILE,
        (Join-Path $documents 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $documents 'PowerShell\Microsoft.PowerShell_profile.ps1')
    ) | Where-Object { $_ } | Select-Object -Unique
}

function Remove-ProfileMarkerBlock([string]$Text, [string]$Begin, [string]$End, [string]$Path) {
    while ($true) {
        $start = $Text.IndexOf($Begin, [StringComparison]::Ordinal)
        if ($start -lt 0) { return $Text }
        $finish = $Text.IndexOf($End, $start + $Begin.Length, [StringComparison]::Ordinal)
        if ($finish -lt 0) { throw ('PowerShell profile contains an incomplete LightTunnel block: ' + $Path) }
        $finish += $End.Length
        $Text = $Text.Remove($start, $finish - $start)
    }
}

function Set-PxCompletion([switch]$Remove) {
    if (!$Remove -and !$script:PxCompletionText) { throw 'Install.ps1 does not contain the px completion implementation.' }
    $legacyPattern = '(?ms)^# Portable Mihomo px completion\r?\n\$pxApplication = Get-Command[^\r\n]*\r?\nif \(\$pxApplication\) \{\r?\n    \$pxCompletionFile = [^\r\n]*\r?\n    if \(Test-Path[^\r\n]*\r?\n\}\r?\n?'
    $block = $beginMarker + [Environment]::NewLine + ('# LightTunnel px completion version: {0}' -f $PxCompletionVersion) + [Environment]::NewLine + $script:PxCompletionText.Trim() + [Environment]::NewLine + $endMarker
    $changed = New-Object 'System.Collections.Generic.List[string]'
    foreach ($profilePath in (Get-ProfilePaths)) {
        $existing = if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
            [IO.File]::ReadAllText($profilePath, [Text.Encoding]::UTF8)
        } else { '' }
        $updated = Remove-ProfileMarkerBlock $existing $beginMarker $endMarker $profilePath
        $updated = Remove-ProfileMarkerBlock $updated $legacyBeginMarker $legacyEndMarker $profilePath
        $updated = [regex]::Replace($updated, $legacyPattern, '')
        if (!$Remove) {
            $updated = $updated.TrimEnd("`r", "`n") + [Environment]::NewLine + [Environment]::NewLine + $block + [Environment]::NewLine
        } else {
            $updated = $updated.TrimEnd("`r", "`n")
            if ($updated) { $updated += [Environment]::NewLine }
        }
        if ($updated -cne $existing) {
            [IO.Directory]::CreateDirectory((Split-Path -Parent $profilePath)) | Out-Null
            [IO.File]::WriteAllText($profilePath, $updated, [Text.UTF8Encoding]::new($false))
            $changed.Add($profilePath)
        }
    }
    if ($changed.Count) {
        $verb = if ($Remove) { 'Removed' } else { 'Installed' }
        foreach ($profilePath in $changed) { Write-Host ('{0} px Tab completion: {1}' -f $verb, $profilePath) -ForegroundColor Gray }
    } elseif ($Remove) {
        Write-Host 'No px Tab completion profile entries needed removal.' -ForegroundColor Gray
    } else {
        Write-Host 'px Tab completion is already installed.' -ForegroundColor Gray
    }
    if (!$Remove -and $script:PxCompletionText) { . ([scriptblock]::Create($script:PxCompletionText)) }
}

function Update-CurrentUserPath([switch]$Remove) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @($userPath -split ';' | ForEach-Object { $_.Trim().Trim('"').TrimEnd('\') } | Where-Object { $_ })
    $normalizedRoot = $root.TrimEnd('\')
    if ($Remove) {
        $entries = @($entries | Where-Object { ![string]::Equals($_, $normalizedRoot, [StringComparison]::OrdinalIgnoreCase) })
    } elseif (!(@($entries | Where-Object { [string]::Equals($_, $normalizedRoot, [StringComparison]::OrdinalIgnoreCase) }).Count)) {
        $entries += $normalizedRoot
    }
    $newPath = $entries -join ';'
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    $processEntries = @($env:Path -split ';' | Where-Object { $_ })
    if ($Remove) {
        $processEntries = @($processEntries | Where-Object { ![string]::Equals($_.Trim().Trim('"').TrimEnd('\'), $normalizedRoot, [StringComparison]::OrdinalIgnoreCase) })
    } elseif (!(@($processEntries | Where-Object { [string]::Equals($_.Trim().Trim('"').TrimEnd('\'), $normalizedRoot, [StringComparison]::OrdinalIgnoreCase) }).Count)) {
        $processEntries += $normalizedRoot
    }
    $env:Path = $processEntries -join ';'
    Write-Host $(if ($Remove) { 'Removed LightTunnel from the current user PATH.' } else { 'Added LightTunnel to the current user PATH.' }) -ForegroundColor Gray
}

function Set-InstallRoot([string]$InstallRoot) {
    $script:root = [IO.Path]::GetFullPath($InstallRoot)
    $script:manager = Join-Path $script:root 'main.ps1'
    $script:launcher = Join-Path $script:root 'px.cmd'
}

function Install-PxLaunchFiles {
    $launcher = Join-Path $root 'px.cmd'
    $launcherText = @'
@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0main.ps1" %*
exit /b %errorlevel%
'@
    $completionText = @'
# Loaded from a PowerShell profile by Install.ps1.
function global:px {
    param(
        [Parameter(Position = 0)]
        [string]$Command,
        [Parameter(Position = 1)]
        [string]$Argument,
        [Parameter(Position = 2, ValueFromRemainingArguments = $true)]
        [string[]]$Remaining,
        [switch]$NoUpdate,
        [switch]$NoTest
    )

    $pxCommand = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$pxCommand) {
        Write-Error 'px.cmd is not on PATH. Run Install.ps1 to configure PATH and Tab completion.'
        return
    }
    $manager = Join-Path (Split-Path -Parent $pxCommand.Source) 'main.ps1'
    if (!(Test-Path -LiteralPath $manager -PathType Leaf)) {
        Write-Error ('main.ps1 was not found beside px.cmd: ' + $manager)
        return
    }
    $forward = @()
    if ($PSBoundParameters.ContainsKey('Command')) { $forward += $Command }
    if ($PSBoundParameters.ContainsKey('Argument')) { $forward += $Argument }
    if ($Remaining) { $forward += $Remaining }
    if ($NoUpdate) { $forward += '-noUpdate' }
    if ($NoTest) { $forward += '-noTest' }
    $global:LASTEXITCODE = 0
    & $manager @forward
}

Register-ArgumentCompleter -CommandName px -ParameterName Command -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    $slash = $wordToComplete.StartsWith('/')
    $partial = if ($slash) { $wordToComplete.Substring(1) } else { $wordToComplete }
    $commands = @('start','stop','restart','status','list','select','current','spinfo','di','ru','go','logs','sub','sub-add','sub-remove','spinfo-set','test','check','update','import','recover','edit','?')
    foreach ($name in $commands) {
        if ($name.StartsWith($partial, [StringComparison]::OrdinalIgnoreCase)) {
            $completionValue = if ($slash) { '/' + $name } else { $name }
            [System.Management.Automation.CompletionResult]::new($completionValue, $completionValue, 'ParameterValue', $completionValue)
        }
    }
}

$pxArgumentCompleter = {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    $tokens = @($commandAst.CommandElements | ForEach-Object { $_.Extent.Text.Trim('"', "'") })
    if ($tokens.Count -lt 2) { return }
    $verb = $tokens[1].TrimStart('/')
    $arguments = @($tokens | Select-Object -Skip 2)
    if ($wordToComplete -and $arguments.Count -gt 0) { $arguments = @($arguments | Select-Object -First ($arguments.Count - 1)) }
    $position = $arguments.Count
    $candidates = @()
    if ($wordToComplete.StartsWith('-') -and $verb -ne 'update') { $candidates = @('-noUpdate','-noTest') }
    else {
        switch ($verb.ToLowerInvariant()) {
            'list' { if ($position -eq 0) { $candidates = @('country','type','order','delay') } }
            'update' {
                if ($position -eq 0) { $candidates = @('all','sources','mihomo','sub','lighttunnel') }
                elseif ($position -eq 1 -and $arguments[0] -eq 'sub') {
                    $candidates = @('all')
                    $pxApp = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($pxApp) { $catalogPath = Join-Path (Split-Path -Parent $pxApp.Source) 'config\subscriptions.json'; if (Test-Path -LiteralPath $catalogPath) { try { $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath,[Text.Encoding]::UTF8));$count = @($catalog.subscriptions).Count;if ($count -gt 0) { $candidates += @(1..$count | ForEach-Object { [string]$_ }) } } catch {} } }
                }
            }
            { $_ -in @('sub','sub-remove') } {
                if ($position -eq 0) {
                    $pxApp = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($pxApp) { $catalogPath = Join-Path (Split-Path -Parent $pxApp.Source) 'config\subscriptions.json'; if (Test-Path -LiteralPath $catalogPath) { try { $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath,[Text.Encoding]::UTF8));$count = @($catalog.subscriptions).Count;if ($count -gt 0) { $candidates = @(1..$count | ForEach-Object { [string]$_ }) } } catch {} } }
                }
            }
            'select' { if ($position -eq 0) { $candidates = @('LOW','HIG','NOL','auto') } }
            'logs' { if ($position -eq 0) { $candidates = @('debug','info','warning','error') } }
            'edit' { if ($position -eq 0) { $candidates = @('sub','config','merge','script') } }
            'spinfo-set' { if ($position -eq 0) { $candidates = @('reset','exp','website','auto') } elseif ($position -eq 1 -and $arguments[0] -in @('reset','exp','website')) { $candidates = @('auto'); if ($arguments[0] -eq 'exp') { $candidates += 'never' } } }
        }
    }
    if (@($candidates).Count -eq 0 -and !$wordToComplete -and $verb -ne 'update') { $candidates = @('-noUpdate','-noTest') }
    foreach ($candidate in @($candidates | Select-Object -Unique)) { if ([string]$candidate -and ([string]$candidate).StartsWith($wordToComplete,[StringComparison]::OrdinalIgnoreCase)) { [System.Management.Automation.CompletionResult]::new([string]$candidate,[string]$candidate,'ParameterValue',[string]$candidate) } }
}
Register-ArgumentCompleter -CommandName px -ParameterName Argument -ScriptBlock $pxArgumentCompleter
Register-ArgumentCompleter -CommandName px -ParameterName Remaining -ScriptBlock $pxArgumentCompleter
'@
    $script:PxCompletionText = $completionText
    [IO.File]::WriteAllText($launcher, $launcherText, [Text.Encoding]::ASCII)
}

function Read-InstallRoot {
    $defaultPath = Join-Path $env:LOCALAPPDATA 'Programs\LightTunnel'
    while ($true) {
        $answer = (Read-Host ('安装目录（直接回车使用 {0}）' -f $defaultPath)).Trim().Trim('"')
        if (!$answer) { $answer = $defaultPath }
        try { $candidate = [IO.Path]::GetFullPath($answer) } catch { Write-Host '路径无效，请重新输入。' -ForegroundColor Yellow; continue }
        if ($candidate -match '^[A-Za-z]:\\?$') { Write-Host '请指定一个文件夹，不要选择磁盘根目录。' -ForegroundColor Yellow; continue }
        if (!(Test-Path -LiteralPath $candidate -PathType Container)) { return $candidate }
        $entries = @(Get-ChildItem -LiteralPath $candidate -Force -ErrorAction Stop)
        if (!$entries.Count) { return $candidate }
        $isLightTunnel = (Test-Path -LiteralPath (Join-Path $candidate 'main.ps1') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $candidate 'config\config.yaml') -PathType Leaf)
        if ($isLightTunnel) {
            $answer = (Read-Host '该目录已有 LightTunnel；安装程序会保留订阅、节点、覆写、runtime 和 logs。继续覆盖程序文件？(y/n)').Trim().ToLowerInvariant()
            if ($answer -in @('y','yes')) { return $candidate }
            continue
        }
        Write-Host '目标目录非空且不是 LightTunnel 安装目录，请选择其他目录。' -ForegroundColor Yellow
    }
}

function Get-InstallCabinet {
    $cabinets = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'LightTunnel*.cab' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
    if (!$cabinets.Count) { $cabinets = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cab' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending) }
    if (!$cabinets.Count) { return $null }
    return $cabinets[0].FullName
}

function Test-InstallPrivatePath([string]$RelativePath) {
    $normalized = $RelativePath.Replace('\','/').TrimStart('/')
    if ($normalized -match '^(?i)(runtime|logs|work|outputs|\.git)/' -or $normalized -match '(?i)\.lnk$') { return $true }
    if ($normalized -match '^(?i)config/(subscriptions\.json|nodes\.yaml)$' -or $normalized -match '^(?i)data/cache\.db$') { return $true }
    return $false
}

function Install-LightTunnelPackage {
    $installRoot = Read-InstallRoot
    $cabinet = Get-InstallCabinet
    $extractRoot = $null
    try {
        $sourceRoot = $PSScriptRoot
        if ($cabinet) {
            $expandExe = Join-Path $env:SystemRoot 'System32\expand.exe'
            if (!(Test-Path -LiteralPath $expandExe -PathType Leaf)) { throw '未找到 Windows 自带的 expand.exe，无法解压 CAB。' }
            $extractRoot = Join-Path $env:TEMP ('LightTunnel-install-' + [guid]::NewGuid().ToString('N'))
            [IO.Directory]::CreateDirectory($extractRoot) | Out-Null
            & $expandExe $cabinet '-F:*' $extractRoot | Out-Null
            if ($LASTEXITCODE -ne 0) { throw ('CAB 解压失败，expand.exe 退出码：{0}' -f $LASTEXITCODE) }
            $mainFiles = @(Get-ChildItem -LiteralPath $extractRoot -Filter 'main.ps1' -File -Recurse | Where-Object {
                (Test-Path -LiteralPath (Join-Path $_.DirectoryName 'config\config.yaml') -PathType Leaf) -and
                (Test-Path -LiteralPath (Join-Path $_.DirectoryName 'config\countries.json') -PathType Leaf)
            })
            if ($mainFiles.Count -ne 1) { throw 'CAB 内容结构无效；需要唯一一套 main.ps1、config\config.yaml 和 config\countries.json。' }
            $sourceRoot = $mainFiles[0].DirectoryName
        }
        foreach ($required in @('main.ps1','Uninstall.ps1','config\config.yaml','config\countries.json')) {
            if (!(Test-Path -LiteralPath (Join-Path $sourceRoot $required) -PathType Leaf)) {
                throw ('安装源缺少必要文件：{0}' -f $required)
            }
        }
        $installExists = (Test-Path -LiteralPath (Join-Path $installRoot 'main.ps1') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $installRoot 'config\config.yaml') -PathType Leaf)
        [IO.Directory]::CreateDirectory($installRoot) | Out-Null
        foreach ($file in (Get-ChildItem -LiteralPath $sourceRoot -File -Recurse -Force)) {
            $relative = $file.FullName.Substring($sourceRoot.TrimEnd('\').Length).TrimStart('\')
            if (Test-InstallPrivatePath $relative) { continue }
            $relativeForMatch = $relative.Replace('\','/')
            $destination = Join-Path $installRoot $relative
            if ([string]::Equals([IO.Path]::GetFullPath($file.FullName), [IO.Path]::GetFullPath($destination), [StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($installExists -and (Test-Path -LiteralPath $destination -PathType Leaf) -and $relativeForMatch -match '^(?i)config/(config\.yaml|merge\.yaml|override\.ps1)$') { continue }
            if ($installExists -and (Test-Path -LiteralPath $destination -PathType Leaf) -and $relativeForMatch -match '^(?i)(mihomo\.exe|edit\.exe|data/(geoip|geosite)\.dat)$') { continue }
            [IO.Directory]::CreateDirectory((Split-Path -Parent $destination)) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $destination -Force -ErrorAction Stop
        }
        Set-InstallRoot $installRoot
        Install-PxLaunchFiles
        if ($cabinet) { Write-Host ('已从本地 CAB 安装到：{0}' -f $root) -ForegroundColor Green }
        else { Write-Host ('已从项目目录安装到：{0}' -f $root) -ForegroundColor Green }
    } finally {
        if ($extractRoot) { Remove-Item -LiteralPath $extractRoot -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-InstallWizard {
    Write-Title 'LightTunnel 安装'
    Install-LightTunnelPackage
    Update-CurrentUserPath
    Set-PxCompletion
    Broadcast-EnvironmentChange
    Set-UninstallRegistration
    Write-Host 'px PATH 和 PowerShell Tab 补全已配置；重新打开 PowerShell 后生效。' -ForegroundColor Gray
    $startup = (Read-Host '是否设置为登录 Windows 后自动启动 Mihomo TUN？(y/n)').Trim().ToLowerInvariant()
    $script:EnableStartupForTask = ($startup -in @('y','yes'))
    if ($startup -in @('y','yes')) {
        try { Invoke-ElevatedTaskAction Install } catch { Write-Host ('开机启动设置失败：' + $_.Exception.Message) -ForegroundColor Red }
    } else { Write-Host '已跳过登录后自动启动。' -ForegroundColor Gray }
    Write-Host '安装完成。请重新打开 PowerShell，然后运行 px start。' -ForegroundColor Green
}

function Invoke-UpdateCompletion {
    if (!$InstallRoot) {
        $pxCommand = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pxCommand) { Set-InstallRoot (Split-Path -Parent $pxCommand.Source) }
    }
    if (!$InstallRoot -and !(Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue)) { throw '找不到已安装的 px.cmd；请通过 Install.ps1 安装后再更新补全。' }
    Install-PxLaunchFiles
    Set-PxCompletion
    Broadcast-EnvironmentChange
    Write-Host 'LightTunnel 已更新，并已应用到当前 PowerShell 会话。' -ForegroundColor Green
}

function Set-UninstallRegistration {
    $keyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\LightTunnel'
    New-Item -Path $keyPath -Force | Out-Null
    $powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $uninstaller = Join-Path $root 'Uninstall.ps1'
    if (!(Test-Path -LiteralPath $uninstaller -PathType Leaf)) { throw '安装包缺少 Uninstall.ps1。' }
    New-ItemProperty -LiteralPath $keyPath -Name DisplayName -Value 'LightTunnel' -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name DisplayVersion -Value '1.0.0' -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name Publisher -Value 'TheLIGHT' -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name InstallLocation -Value $root -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name DisplayIcon -Value (Join-Path $root 'mihomo.exe') -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name UninstallString -Value ('"{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}"' -f $powerShell,$uninstaller) -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -LiteralPath $keyPath -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null
    Write-Host '已注册到 Windows“已安装的应用”列表。' -ForegroundColor Gray
}

function Broadcast-EnvironmentChange {
    $source = @'
using System;
using System.Runtime.InteropServices;
public static class LightTunnelEnvironmentBroadcast {
    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
}
'@
    try {
        if (-not ('LightTunnelEnvironmentBroadcast' -as [type])) { Add-Type -TypeDefinition $source -ErrorAction Stop }
        $result = [UIntPtr]::Zero
        [void][LightTunnelEnvironmentBroadcast]::SendMessageTimeout([IntPtr](-1), 0x001A, [UIntPtr]::Zero, 'Environment', 0x0002, 5000, [ref]$result)
    } catch { Write-Verbose ('Environment broadcast skipped: ' + $_.Exception.Message) }
}

function Test-Administrator {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-TaskOwnedByThisFolder($Task) {
    if (!$Task) { return $false }
    $expected = [IO.Path]::GetFullPath($manager)
    foreach ($taskAction in @($Task.Actions)) {
        $arguments = [string]$taskAction.Arguments
        if ($arguments.IndexOf($expected, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}

function Invoke-ElevatedTaskAction([ValidateSet('Install', 'Remove')][string]$TaskAction) {
    $caller = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if (!(Test-Administrator)) {
        $enableStartup = [bool]($EnableStartup -or $script:EnableStartupForTask)
        $startupArg = if ($enableStartup) { ' -EnableStartup' } else { '' }
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action Task -InstallRoot "{1}" -ExpectedUser "{2}" -TaskAction {3}{4}' -f $PSCommandPath, $root, $caller, $TaskAction, $startupArg
        Write-Host '需要管理员权限来设置登录启动任务，正在请求 UAC…' -ForegroundColor Gray
        $child = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments -Wait -PassThru
        if ($child.ExitCode -ne 0) { throw '登录启动任务未完成；请查看管理员窗口中的错误信息。' }
        return
    }
    if ($ExpectedUser -and ![string]::Equals($ExpectedUser, $caller, [StringComparison]::OrdinalIgnoreCase)) {
        throw ("UAC 切换到了账户 {0}，而当前 Windows 用户是 {1}。为避免任务装到错误账户，请用当前 Windows 管理员账户重新运行 Install.ps1。" -f $caller, $ExpectedUser)
    }
    Import-Module ScheduledTasks -ErrorAction Stop
    if ($TaskAction -eq 'Remove') {
        foreach ($name in @($taskName, $legacyTaskName)) {
            $task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
            if ($task -and (Test-TaskOwnedByThisFolder $task)) {
                Unregister-ScheduledTask -TaskName $name -Confirm:$false
                Write-Host ('Removed logon task: ' + $name) -ForegroundColor Gray
            }
        }
        return
    }
    if (!(Test-Path -LiteralPath $manager -PathType Leaf)) { throw 'main.ps1 was not found beside Install.ps1.' }
    $powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $principal = New-ScheduledTaskPrincipal -UserId $caller -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $oldTask = Get-ScheduledTask -TaskName $legacyTaskName -ErrorAction SilentlyContinue
    if ($oldTask -and !(Test-TaskOwnedByThisFolder $oldTask)) {
        throw 'A PortableMihomo-TUN task points to a different folder; it was left unchanged.'
    }
    $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if ($existing -and !(Test-TaskOwnedByThisFolder $existing)) {
        throw 'A LightTunnel-TUN task points to a different folder; it was left unchanged.'
    }
    $taskArgs = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" start' -f $manager
    $taskAction = New-ScheduledTaskAction -Execute $powerShell -Argument $taskArgs -WorkingDirectory $root
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $caller
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $taskName -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -Description 'Start LightTunnel Mihomo TUN when this user logs on.' -Force | Out-Null
    if ($oldTask) { Unregister-ScheduledTask -TaskName $legacyTaskName -Confirm:$false }
    Write-Host "LightTunnel will start at this user's next Windows logon." -ForegroundColor Green
}

function Invoke-Action([string]$SelectedAction) {
    switch ($SelectedAction) {
        'Install' { Invoke-InstallWizard }
        'Task' { Invoke-ElevatedTaskAction $TaskAction }
        'UpdateCompletion' { Invoke-UpdateCompletion }
    }
}

try {
    Invoke-Action $Action
} catch {
    Write-Host ('LightTunnel 设置失败：' + $_.Exception.Message) -ForegroundColor Red
    $global:LASTEXITCODE = 1
    exit 1
}
