[CmdletBinding()]
param(
    [ValidateSet('Install', 'InstallPackage', 'Task', 'UpdateCompletion')]
    [string]$Action = 'Install',
    [string]$ExpectedUser = '',
    [string]$InstallRoot = '',
    [string]$CompletionVersion = '',
    [string]$ResultPath = '',
    [switch]$Quiet,
    [ValidateSet('Install', 'Remove')]
    [string]$TaskAction = 'Install',
    [switch]$EnableStartup
)

$ErrorActionPreference = 'Stop'
$PxCompletionVersion = if ($CompletionVersion) { $CompletionVersion } else { '6' }
$script:QuietSetup = [bool]$Quiet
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

function Write-LightTunnelSuccess([string]$Text) {
    [Console]::WriteLine(([char]27) + '[38;2;22;198;12m' + $Text + ([char]27) + '[0m')
}
function Write-Title([string]$Text) {
    Write-Host ''
    [Console]::WriteLine(([char]27) + '[94m' + ('=== {0} ===' -f $Text) + ([char]27) + '[0m')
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
        $needsBom = $false
        if (!$Remove -and $updated -ceq $existing) {
            $bytes = [IO.File]::ReadAllBytes($profilePath)
            $needsBom = $bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF
        }
        if ($updated -cne $existing -or $needsBom) {
            [IO.Directory]::CreateDirectory((Split-Path -Parent $profilePath)) | Out-Null
            # Windows PowerShell 5.1 uses the system code page for files without a BOM.
            [IO.File]::WriteAllText($profilePath, $updated, [Text.UTF8Encoding]::new($true))
            $changed.Add($profilePath)
        }
    }
    if (!$script:QuietSetup -and $changed.Count) {
        $verb = if ($Remove) { 'Removed' } else { 'Installed' }
        foreach ($profilePath in $changed) { Write-Host ('{0} px Tab completion: {1}' -f $verb, $profilePath) -ForegroundColor Gray }
    } elseif (!$script:QuietSetup -and $Remove) {
        Write-Host 'No px Tab completion profile entries needed removal.' -ForegroundColor Gray
    } elseif (!$script:QuietSetup) {
        Write-Host 'px Tab completion is already installed.' -ForegroundColor Gray
    }
    if (!$Remove -and $script:PxCompletionText) { . ([scriptblock]::Create($script:PxCompletionText)) }
    if (!$Remove) { $versionPath=Join-Path $root 'runtime\lighttunnel-completion-version.txt';[IO.Directory]::CreateDirectory((Split-Path -Parent $versionPath))|Out-Null;[IO.File]::WriteAllText($versionPath,[string]$PxCompletionVersion,[Text.Encoding]::ASCII) }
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
    if (!$script:QuietSetup) { Write-Host $(if ($Remove) { 'Removed LightTunnel from the current user PATH.' } else { 'Added LightTunnel to the current user PATH.' }) -ForegroundColor Gray }
}

function Set-InstallRoot([string]$InstallRoot) {
    $script:root = [IO.Path]::GetFullPath($InstallRoot)
    $script:manager = Join-Path $script:root 'main.ps1'
    $script:launcher = Join-Path $script:root 'px.cmd'
}

function Get-LightTunnelAppVersion([string]$InstallPath) {
    $mainPath = Join-Path $InstallPath 'main.ps1'
    if (Test-Path -LiteralPath $mainPath -PathType Leaf) {
        $mainText = [IO.File]::ReadAllText($mainPath, [Text.Encoding]::UTF8)
        $match = [regex]::Match($mainText, '(?m)^\s*\$AppVersion\s*=\s*["''](?<version>\d+(?:\.\d+){1,3})["'']')
        if ($match.Success) { return $match.Groups['version'].Value }
    }
    throw '无法从 main.ps1 读取 LightTunnel 应用版本。'
}

function Register-LightTunnelApp([string]$InstallPath) {
    $uninstallScript = Join-Path $InstallPath 'Uninstall.ps1'
    if (!(Test-Path -LiteralPath $uninstallScript -PathType Leaf)) {
        throw '无法注册 LightTunnel：安装目录中缺少 Uninstall.ps1。'
    }
    $keyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\LightTunnel'
    $powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $uninstallCommand = '"{0}" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "{1}"' -f $powerShell, $uninstallScript
    New-Item -Path $keyPath -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'DisplayName' -Value 'LightTunnel' -PropertyType String -Force -ErrorAction Stop | Out-Null
    $appVersion = Get-LightTunnelAppVersion $InstallPath
    New-ItemProperty -Path $keyPath -Name 'DisplayVersion' -Value $appVersion -PropertyType String -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'Publisher' -Value 'TheLIGHT' -PropertyType String -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'InstallLocation' -Value ([IO.Path]::GetFullPath($InstallPath)) -PropertyType String -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'UninstallString' -Value $uninstallCommand -PropertyType String -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'InstallDate' -Value ([DateTime]::Now.ToString('yyyyMMdd')) -PropertyType String -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'NoModify' -Value 1 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -Path $keyPath -Name 'NoRepair' -Value 1 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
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
    param([switch]$noUpdate, [Alias('n', 'no')][switch]$noTest)

    # Validate typed options before PowerShell forwards any unbound options to main.ps1.
    if ($PSBoundParameters.Count -or @($args -like '-*').Count) {
        $typedCommand = $MyInvocation.Statement
        if (!$typedCommand -and $MyInvocation.Line) {
            $offset = [Math]::Max(0, $MyInvocation.OffsetInLine - 1)
            $typedCommand = $MyInvocation.Line.Substring($offset)
        }
        $parsed = [System.Management.Automation.Language.Parser]::ParseInput([string]$typedCommand, [ref]$null, [ref]$null)
        $invocation = $parsed.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst]
        }, $true)
        $commandElement = $null
        $invalidOption = $null
        for ($index = 1; $index -lt $invocation.CommandElements.Count; $index++) {
            $element = $invocation.CommandElements[$index]
            if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                if (!$invalidOption -and $element.ParameterName -notin @('noUpdate', 'noTest')) {
                    $invalidOption = $element.ParameterName
                }
            } elseif (!$commandElement) { $commandElement = $element }
        }
        if ($invalidOption) {
            $commandText = if ($commandElement -is [System.Management.Automation.Language.ConstantExpressionAst]) {
                [string]$commandElement.Value
            } elseif ($commandElement) {
                @($args -notlike '-*') | Select-Object -First 1
            }
            $message = "不接受选项 '-{0}'。输入 ? 或 /? 查看帮助。" -f $invalidOption
            if ($commandText -is [string] -and $commandText.Trim()) {
                $commandText = $commandText.Trim()
                if ($commandText.StartsWith('/')) { $commandText = $commandText.Substring(1) }
                $known = @(& $pxCommandCompleter px Command $commandText $null @{} | ForEach-Object CompletionText)
                if ($known -notcontains $commandText) {
                    $message = "未知命令：'{0}'。输入 ? 或 /? 查看帮助。" -f $commandText
                }
            }
            Write-Host $message -ForegroundColor Red
            $global:LASTEXITCODE = 1
            return
        }
    }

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
    $forward = @(foreach ($argumentValue in $args) {
        if ($argumentValue -is [array]) { $argumentValue -join ',' }
        else { $argumentValue }
    })
    # A called script can inherit the wrapper's unbound arguments via scope.
    $args = @()
    $switches = @{}
    if ($PSBoundParameters.ContainsKey('noUpdate')) { $switches.noUpdate = $noUpdate }
    if ($PSBoundParameters.ContainsKey('noTest')) { $switches.noTest = $noTest }
    $global:LASTEXITCODE = 0
    $previousProcessPolicy = Get-ExecutionPolicy -Scope Process
    try {
        Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction Stop
        & $manager @switches @forward
    } finally {
        Set-ExecutionPolicy -Scope Process -ExecutionPolicy $previousProcessPolicy -Force -ErrorAction SilentlyContinue
    }
}

$pxCommandCompleter = {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    $slash = $wordToComplete.StartsWith('/')
    $partial = if ($slash) { $wordToComplete.Substring(1) } else { $wordToComplete }
    $commands = @('start','stop','restart','status','list','select','current','spinfo','di','ru','go','logs','sub','sub-add','sub-remove','spinfo-set','test','update','import','recover','edit','?')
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
    $position = @($arguments -notmatch '^-(noUpdate|noTest)$').Count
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
                } elseif ($position -eq 1 -and $arguments[0] -in @('sources','mihomo','lighttunnel')) { $candidates = @('overwrite') }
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
    foreach ($candidate in @($candidates | Select-Object -Unique)) {
        if ($candidate -in @('-noUpdate','-noTest') -and $candidate -in $arguments) { continue }
        if ([string]$candidate -and ([string]$candidate).StartsWith($wordToComplete,[StringComparison]::OrdinalIgnoreCase)) {
            [System.Management.Automation.CompletionResult]::new([string]$candidate,[string]$candidate,'ParameterValue',[string]$candidate)
        }
    }
}
$mainScriptCompleter = {
    param($wordToComplete, $commandAst, $cursorPosition)
    $elements = @($commandAst.CommandElements | ForEach-Object { $_.Extent.Text.Trim('"', "'") })
    $commands = @('start','stop','restart','status','list','select','current','spinfo','spinfo-set','di','ru','go','logs','sub','sub-add','sub-remove','test','update','import','recover','edit','?')
    $candidates = @()
    $isCommandWord = (($elements.Count -le 1) -or ($elements.Count -eq 2 -and $wordToComplete)) -and !$wordToComplete.StartsWith('-')
    if ($isCommandWord) {
        $slash = $wordToComplete.StartsWith('/')
        $partial = if ($slash) { $wordToComplete.Substring(1) } else { $wordToComplete }
        foreach ($name in $commands) { if ($name.StartsWith($partial,[StringComparison]::OrdinalIgnoreCase)) { $candidates += $(if($slash){'/' + $name}else{$name}) } }
    } elseif ($elements.Count -ge 2) {
        $verb = $elements[1].TrimStart('/').ToLowerInvariant()
        $arguments = @($elements | Select-Object -Skip 2)
        if ($wordToComplete -and $arguments.Count -gt 0) { $arguments = @($arguments | Select-Object -First ($arguments.Count - 1)) }
        $position = @($arguments -notmatch '^-(noUpdate|noTest)$').Count
        if ($wordToComplete.StartsWith('-') -and $verb -ne 'update') { $candidates = @('-noUpdate','-noTest') }
        elseif ($position -eq 0) {
            switch ($verb) {
                'list' { $candidates = @('country','type','order','delay') }
                'update' { $candidates = @('all','sources','mihomo','sub','lighttunnel') }
                'select' { $candidates = @('LOW','HIG','NOL','auto') }
                'spinfo-set' { $candidates = @('reset','exp','website','auto') }
                'edit' { $candidates = @('sub','config','merge','script') }
                'logs' { $candidates = @('debug','info','warning','error') }
                { $_ -in @('sub','sub-remove') } {
                    try {
                        $scriptPath = $elements[0]
                        if (!(Test-Path -LiteralPath $scriptPath -PathType Leaf)) { $scriptPath = Join-Path $PWD 'main.ps1' }
                        $catalogPath = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $scriptPath).Path) 'config\subscriptions.json'
                        if (Test-Path -LiteralPath $catalogPath) { $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath,[Text.Encoding]::UTF8)); $count = @($catalog.subscriptions).Count; if ($count -gt 0) { $candidates = @(1..$count | ForEach-Object { [string]$_ }) } }
                    } catch {}
                }
            }
        } elseif ($verb -eq 'update' -and $position -eq 1) {
            if ($arguments[0] -eq 'sub') { $candidates = @('all') } elseif ($arguments[0] -in @('sources','mihomo','lighttunnel')) { $candidates = @('overwrite') }
        } elseif ($verb -eq 'spinfo-set' -and $position -eq 1) {
            $candidates = @('auto'); if ($arguments[0] -eq 'exp') { $candidates += 'never' }
        }
    }
    foreach ($candidate in @($candidates | Select-Object -Unique)) {
        if ([string]$candidate -and ([string]$candidate).StartsWith($wordToComplete,[StringComparison]::OrdinalIgnoreCase)) {
            [System.Management.Automation.CompletionResult]::new([string]$candidate,[string]$candidate,'ParameterValue',[string]$candidate)
        }
    }
}
Register-ArgumentCompleter -CommandName 'main.ps1' -ScriptBlock $mainScriptCompleter
Register-ArgumentCompleter -Native -CommandName px,px.cmd -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $elements = $commandAst.CommandElements
    if ($elements.Count -le 1 -or ($elements.Count -eq 2 -and $wordToComplete)) {
        $candidates = @(& $pxCommandCompleter px Command $wordToComplete $commandAst @{})
    } else {
        $candidates = @(& $pxArgumentCompleter px Argument $wordToComplete $commandAst @{})
        # Only the first positional argument of import takes a filesystem path.
        if ($elements[1].Extent.Text.TrimStart('/') -ieq 'import' -and !$wordToComplete.StartsWith('-') -and
            ($elements.Count -eq 2 -or ($elements.Count -eq 3 -and $wordToComplete))) { return }
    }
    if ($candidates.Count) { $candidates }
    else {
        # Returning no results makes PowerShell fall back to filenames.
        $unchanged = if ($wordToComplete) { $wordToComplete } else { ' ' }
        [System.Management.Automation.CompletionResult]::new($unchanged, $unchanged, 'ParameterValue', '没有匹配的 px 参数')
    }
}
'@
    $script:PxCompletionText = $completionText
    [IO.File]::WriteAllText($launcher, $launcherText, [Text.Encoding]::ASCII)
}

function Read-InstallRoot {
    # When the installer is launched from an existing LightTunnel directory,
    # reuse that directory so it can configure a copied installation in place.
    $runningFromInstall = (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'main.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Uninstall.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'px.cmd') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'config\config.yaml') -PathType Leaf)
    if (!$InstallRoot -and $runningFromInstall) {
        return [IO.Path]::GetFullPath($PSScriptRoot)
    }
    if ($InstallRoot) { return [IO.Path]::GetFullPath($InstallRoot) }

    $defaultPath = Join-Path $env:ProgramFiles 'LightTunnel'
    while ($true) {
        $answer = (Read-Host ('安装目录（直接回车使用 {0}）' -f $defaultPath)).Trim().Trim('"')
        if (!$answer) { $answer = $defaultPath }
        try { $candidate = [IO.Path]::GetFullPath($answer) } catch { Write-Host '路径无效，请重新输入。' -ForegroundColor Yellow; continue }
        if ($candidate -match '^[A-Za-z]:\\?$') { Write-Host '请指定一个文件夹，不要选择磁盘根目录。' -ForegroundColor Yellow; continue }
        if (!(Test-Path -LiteralPath $candidate -PathType Container)) { return $candidate }
        $entries = @(Get-ChildItem -LiteralPath $candidate -Force -ErrorAction Stop)
        if (!$entries.Count) { return $candidate }
        $isLightTunnel = (Test-Path -LiteralPath (Join-Path $candidate 'main.ps1') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $candidate 'config\config.yaml') -PathType Leaf)
        $hasRetainedLightTunnelData = (Test-Path -LiteralPath (Join-Path $candidate 'config\config.yaml') -PathType Leaf) -and (
            (Test-Path -LiteralPath (Join-Path $candidate 'config\subscriptions.json') -PathType Leaf) -or
            (Test-Path -LiteralPath (Join-Path $candidate 'config\countries.json') -PathType Leaf) -or
            (Test-Path -LiteralPath (Join-Path $candidate 'config\nodes.yaml') -PathType Leaf)
        )
        if ($isLightTunnel -or $hasRetainedLightTunnelData) {
            $prompt = if ($isLightTunnel) { '该目录已有 LightTunnel；安装程序会保留订阅、节点、覆写、runtime 和 logs。继续覆盖程序文件？(y/n)' } else { '该目录包含卸载后保留的 LightTunnel 配置；将保留现有配置并补齐程序文件。继续安装？(y/n)' }
            $answer = (Read-Host $prompt).Trim().ToLowerInvariant()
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

function Install-LightTunnelPackage([string]$SelectedRoot) {
    $cabinet = Get-InstallCabinet
    $runningFromInstall = (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'main.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Uninstall.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'px.cmd') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'config\config.yaml') -PathType Leaf)
    if (!$cabinet -and !$runningFromInstall) {
        throw '未找到 Sources.cab。请将 Install.ps1 与 Sources.cab 放在同一目录后重新运行。'
    }
    $installRoot = if ($SelectedRoot) { [IO.Path]::GetFullPath($SelectedRoot) } else { Read-InstallRoot }
    if (Test-PathUnderDirectory $installRoot $env:ProgramFiles) {
        if ($ExpectedUser -and ![string]::Equals($ExpectedUser, [Security.Principal.WindowsIdentity]::GetCurrent().Name, [StringComparison]::OrdinalIgnoreCase)) {
            throw ('UAC 切换到了账户 {0}，而当前 Windows 用户是 {1}。请用当前用户的管理员账户授权后重试。' -f [Security.Principal.WindowsIdentity]::GetCurrent().Name, $ExpectedUser)
        }
        if (!(Test-Administrator)) {
            throw '安装到 Program Files 需要由安装向导请求管理员权限。'
        }
    }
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
        $preserveExistingConfig = Test-Path -LiteralPath (Join-Path $installRoot 'config\config.yaml') -PathType Leaf
        [IO.Directory]::CreateDirectory($installRoot) | Out-Null
        foreach ($file in (Get-ChildItem -LiteralPath $sourceRoot -File -Recurse -Force)) {
            $relative = $file.FullName.Substring($sourceRoot.TrimEnd('\').Length).TrimStart('\')
            if (Test-InstallPrivatePath $relative) { continue }
            $relativeForMatch = $relative.Replace('\','/')
            $destination = Join-Path $installRoot $relative
            if ([string]::Equals([IO.Path]::GetFullPath($file.FullName), [IO.Path]::GetFullPath($destination), [StringComparison]::OrdinalIgnoreCase)) { continue }
            if (($installExists -or $preserveExistingConfig) -and (Test-Path -LiteralPath $destination -PathType Leaf) -and $relativeForMatch -match '^(?i)config/(config\.yaml|merge\.yaml|override\.ps1)$') { continue }
            if ($installExists -and (Test-Path -LiteralPath $destination -PathType Leaf) -and $relativeForMatch -match '^(?i)(mihomo\.exe|edit\.exe|data/(geoip|geosite)\.dat)$') { continue }
            [IO.Directory]::CreateDirectory((Split-Path -Parent $destination)) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $destination -Force -ErrorAction Stop
        }
        $installerSource = $PSCommandPath
        if ($installerSource -and (Test-Path -LiteralPath $installerSource -PathType Leaf)) {
            $installerDestination = Join-Path $installRoot 'Install.ps1'
            if (![string]::Equals([IO.Path]::GetFullPath($installerSource), [IO.Path]::GetFullPath($installerDestination), [StringComparison]::OrdinalIgnoreCase)) {
                Copy-Item -LiteralPath $installerSource -Destination $installerDestination -Force -ErrorAction Stop
            }
        }
        Set-InstallRoot $installRoot
        Install-PxLaunchFiles
        if (Test-PathUnderDirectory $installRoot $env:ProgramFiles) {
            $writeIdentity = if ($ExpectedUser) { $ExpectedUser } else { [Security.Principal.WindowsIdentity]::GetCurrent().Name }
            Grant-LightTunnelDataAccess $installRoot $writeIdentity
        }
    } finally {
        if ($extractRoot) { Remove-Item -LiteralPath $extractRoot -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-InstallWizard {
    Write-Title 'LightTunnel 安装'
    $previousQuiet = $script:QuietSetup
    $script:QuietSetup = $true
    try {
        $installRoot = Read-InstallRoot
        if (Get-InstallCabinet) {
            $configurePx = $true
        } else {
            $configurePx = Read-InstallerYesNo '是否将 px 添加到当前用户 PATH 并启用 Tab 补全？'
        }
        $enableStartup = Read-InstallerYesNo ('是否添加登录自启任务 {0}（登录后自动启动 Mihomo TUN）？' -f $taskName)
        $installNeedsElevation = (Test-PathUnderDirectory $installRoot $env:ProgramFiles) -and !(Test-Administrator)
        if ($installNeedsElevation) {
            Write-Host '安装到 Program Files 需要管理员权限，正在请求 UAC…' -ForegroundColor Gray
            Invoke-ElevatedInstallPackage $installRoot $enableStartup
        } else {
            Install-LightTunnelPackage -SelectedRoot $installRoot
        }
        Set-InstallRoot $installRoot
        Install-PxLaunchFiles
        Register-LightTunnelApp $installRoot
        if ($configurePx) {
            Update-CurrentUserPath
            Set-PxCompletion
            Broadcast-EnvironmentChange
            Write-LightTunnelSuccess '已添加 px 到当前用户 PATH，并启用 Tab 补全。'
        } else {
            Write-Host '已跳过 px PATH 和 Tab 补全配置。' -ForegroundColor Gray
        }
        if ($enableStartup) {
            if ($installNeedsElevation) {
                Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'LightTunnel\logs\install-task.err.log') -Force -ErrorAction SilentlyContinue
                Write-LightTunnelSuccess ('已添加登录后自动启动任务：{0}（任务计划程序库）。' -f $taskName)
            } else {
                try {
                    Invoke-ElevatedTaskAction Install
                    Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'LightTunnel\logs\install-task.err.log') -Force -ErrorAction SilentlyContinue
                    Write-LightTunnelSuccess ('已添加登录后自动启动任务：{0}（任务计划程序库）。' -f $taskName)
                } catch {
                    $taskError = $_.Exception.Message
                    try {
                        $taskErrorLog = Save-StartupTaskFailure $taskError
                        Write-Host ('开机启动设置失败：' + $taskError) -ForegroundColor Red
                        Write-Host ('错误已保存到：' + $taskErrorLog) -ForegroundColor Gray
                    } catch { Write-Host ('开机启动设置失败：' + $taskError) -ForegroundColor Red }
                    [void](Read-Host '按 Enter 查看安装结果')
                }
            }
        } else {
            Write-Host '已跳过登录后自动启动。' -ForegroundColor Gray
        }
        if ($configurePx) { Write-LightTunnelSuccess '安装完成。LightTunnel 已添加到 Windows“已安装的应用”。重新打开 PowerShell 后运行 px start。' }
        else { Write-LightTunnelSuccess '安装完成。LightTunnel 已添加到 Windows“已安装的应用”。未配置 px；可在安装目录运行 .\main.ps1 start。' }
        Wait-ForAnyKey
    } finally { $script:QuietSetup = $previousQuiet }
}

function Invoke-ElevatedInstallPackage([string]$TargetRoot, [bool]$SetupStartup) {
    $caller = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $resultPath = Join-Path $env:TEMP ('LightTunnel-install-result-' + [guid]::NewGuid().ToString('N') + '.json')
    $startupArg = if ($SetupStartup) { ' -EnableStartup' } else { '' }
    $arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action InstallPackage -InstallRoot "{1}" -ExpectedUser "{2}" -ResultPath "{3}" -Quiet{4}' -f $PSCommandPath, $TargetRoot, $caller, $resultPath, $startupArg
    try {
        $child = Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $arguments -Wait -PassThru
        $installResult = $null
        if (Test-Path -LiteralPath $resultPath -PathType Leaf) {
            try { $installResult = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($resultPath,[Text.Encoding]::UTF8)) -ErrorAction Stop } catch {}
        }
        if ($child.ExitCode -ne 0 -or !$installResult -or !$installResult.success) {
            $reason = if ($installResult -and $installResult.message) { [string]$installResult.message } else { '提权进程未返回成功结果。' }
            throw ('安装未完成：{0}' -f $reason)
        }
    } finally { Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue }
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
    if (!$Quiet) { Write-LightTunnelSuccess 'LightTunnel 已更新，并已应用到当前 PowerShell 会话。' }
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

function Test-PathUnderDirectory([string]$Path, [string]$Directory) {
    if (!$Path -or !$Directory) { return $false }
    try {
        $fullPath = [IO.Path]::GetFullPath($Path).TrimEnd('\')
        $fullDirectory = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
        return [string]::Equals($fullPath, $fullDirectory, [StringComparison]::OrdinalIgnoreCase) -or
            $fullPath.StartsWith(($fullDirectory + '\'), [StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
}

function Grant-LightTunnelDataAccess([string]$InstallPath, [string]$Identity) {
    if (!(Test-Administrator)) { throw '设置 Program Files 中的安装目录权限需要管理员权限。' }
    $account = New-Object System.Security.Principal.NTAccount($Identity)
    $sid = $account.Translate([Security.Principal.SecurityIdentifier])
    $icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
    $grant = ('*{0}:(OI)(CI)M' -f $sid.Value)
    $aclOutput = @(& $icacls $InstallPath /grant $grant /T /Q 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $details = ($aclOutput | ForEach-Object { $_.ToString().Trim() } | Where-Object { $_ }) -join ' '
        throw ('无法为当前用户设置安装目录写入权限。' + $(if ($details) { ' ' + $details } else { '' }))
    }
}

function Read-InstallerYesNo([string]$Prompt) {
    while ($true) {
        $answer = (Read-Host ($Prompt + ' (y/n)')).Trim().ToLowerInvariant()
        if ($answer -in @('y','yes')) { return $true }
        if ($answer -in @('n','no')) { return $false }
        Write-Host '请输入 y 或 n。' -ForegroundColor Yellow
    }
}

function Wait-ForAnyKey([string]$Prompt = '按任意键退出。') {
    Write-Host $Prompt -NoNewline -ForegroundColor Gray
    try { [void][Console]::ReadKey($true); Write-Host '' }
    catch { try { [void](Read-Host) } catch {} }
}

function Save-StartupTaskFailure([string]$Message) {
    $logPath = Join-Path $env:LOCALAPPDATA 'LightTunnel\logs\install-task.err.log'
    [IO.Directory]::CreateDirectory((Split-Path -Parent $logPath)) | Out-Null
    $entry = '[{0}] {1}{2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message, [Environment]::NewLine
    [IO.File]::WriteAllText($logPath, $entry, [Text.UTF8Encoding]::new($false))
    return $logPath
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
        $resultPath = Join-Path $env:TEMP ('LightTunnel-task-result-' + [guid]::NewGuid().ToString('N') + '.json')
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action Task -InstallRoot "{1}" -ExpectedUser "{2}" -TaskAction {3} -ResultPath "{4}" -Quiet{5}' -f $PSCommandPath, $root, $caller, $TaskAction, $resultPath, $startupArg
        Write-Host '需要管理员权限来设置登录启动任务，正在请求 UAC…' -ForegroundColor Gray
        try {
            $child = Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $arguments -Wait -PassThru
            $taskResult = $null
            if (Test-Path -LiteralPath $resultPath -PathType Leaf) {
                try { $taskResult = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($resultPath,[Text.Encoding]::UTF8)) -ErrorAction Stop } catch {}
            }
            if ($child.ExitCode -ne 0 -or !$taskResult -or !$taskResult.success) {
                $reason = if ($taskResult -and $taskResult.message) { [string]$taskResult.message } else { '提权进程未返回成功结果。' }
                throw ('登录启动任务未完成：{0}' -f $reason)
            }
        } finally { Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue }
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
    $scheduledAction = New-ScheduledTaskAction -Execute $powerShell -Argument $taskArgs -WorkingDirectory $root
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $caller
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $taskName -Action $scheduledAction -Trigger $trigger -Principal $principal -Settings $settings -Description 'Start LightTunnel Mihomo TUN when this user logs on.' -Force | Out-Null
    if ($oldTask) { Unregister-ScheduledTask -TaskName $legacyTaskName -Confirm:$false }
    $registeredTask = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
    if (!(Test-TaskOwnedByThisFolder $registeredTask)) { throw '登录启动任务创建后校验失败。' }
    if (!$script:QuietSetup) { Write-LightTunnelSuccess "登录后将自动启动 LightTunnel。" }
}

function Invoke-Action([string]$SelectedAction) {
    switch ($SelectedAction) {
        'Install' { Invoke-InstallWizard }
        'InstallPackage' {
            Install-LightTunnelPackage -SelectedRoot $InstallRoot
            if ($EnableStartup) { Invoke-ElevatedTaskAction Install }
        }
        'Task' { Invoke-ElevatedTaskAction $TaskAction }
        'UpdateCompletion' { Invoke-UpdateCompletion }
    }
}

try {
    Invoke-Action $Action
    if ($ResultPath) {
        $resultJson = ConvertTo-Json -InputObject @{ success = $true; message = '' } -Compress
        [IO.File]::WriteAllText($ResultPath, $resultJson, [Text.UTF8Encoding]::new($false))
    }
} catch {
    $errorMessage = $_.Exception.Message
    if ($ResultPath) {
        try {
            $resultJson = ConvertTo-Json -InputObject @{ success = $false; message = $errorMessage } -Compress
            [IO.File]::WriteAllText($ResultPath, $resultJson, [Text.UTF8Encoding]::new($false))
        } catch {}
    }
    Write-Host ('LightTunnel 设置失败：' + $errorMessage) -ForegroundColor Red
    $global:LASTEXITCODE = 1
    if ($ResultPath) { exit 1 }
    if ($Action -eq 'UpdateCompletion') { throw }
    try { [void](Read-Host '按 Enter 返回终端') } catch {}
}
