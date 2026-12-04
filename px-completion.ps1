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
    # Run in the current PowerShell process. Spawning powershell.exe here adds
    # startup latency and can make the terminal flash before the command runs.
    $global:LASTEXITCODE = 0
    & $manager @forward
}

Register-ArgumentCompleter -CommandName px -ParameterName Command -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

    $slash = $wordToComplete.StartsWith('/')
    $partial = if ($slash) { $wordToComplete.Substring(1) } else { $wordToComplete }
    $commands = @(
        'start', 'stop', 'restart', 'status', 'list', 'select', 'current', 'spinfo', 'di', 'ru', 'go', 'logs',
        'sub', 'sub-add', 'sub-remove', 'spinfo-set', 'test', 'check', 'update', 'import', 'recover', 'edit', '?'
    )
    foreach ($name in $commands) {
        if ($name.StartsWith($partial, [StringComparison]::OrdinalIgnoreCase)) {
            $completion = if ($slash) { '/' + $name } else { $name }
            [System.Management.Automation.CompletionResult]::new(
                $completion, $completion, 'ParameterValue', $completion
            )
        }
    }
}

# Prevent PowerShell from falling back to file-name completion after the command.
# Offer known subcommands and subscription ordinals where they are useful.
$pxArgumentCompleter = {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

    $tokens = @($commandAst.CommandElements | ForEach-Object { $_.Extent.Text.Trim('"', "'") })
    if ($tokens.Count -lt 2) { return }
    $verb = $tokens[1].TrimStart('/')
    $arguments = @($tokens | Select-Object -Skip 2)
    if ($wordToComplete -and $arguments.Count -gt 0) { $arguments = @($arguments | Select-Object -First ($arguments.Count - 1)) }
    $position = $arguments.Count
    $candidates = @()

    if ($wordToComplete.StartsWith('-') -and $verb -ne 'update') {
        $candidates = @('-noUpdate', '-noTest')
    } else { switch ($verb.ToLowerInvariant()) {
        'list' {
            if ($position -eq 0) { $candidates = @('country', 'type', 'order', 'delay') }
        }
        'update' {
            if ($position -eq 0) { $candidates = @('all', 'sources', 'mihomo', 'sub') }
            elseif ($position -eq 1 -and $arguments[0] -eq 'sub') {
                $candidates = @('all')
                $pxApp = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($pxApp) {
                    $catalogPath = Join-Path (Split-Path -Parent $pxApp.Source) 'config\subscriptions.json'
                    if (Test-Path -LiteralPath $catalogPath) {
                        try {
                            $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath, [Text.Encoding]::UTF8))
                            $count = @($catalog.subscriptions).Count
                            if ($count -gt 0) { $candidates += @(1..$count | ForEach-Object { [string]$_ }) }
                        } catch {}
                    }
                }
            }
        }
        'sub' {
            if ($position -eq 0) {
                $pxApp = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($pxApp) {
                    $catalogPath = Join-Path (Split-Path -Parent $pxApp.Source) 'config\subscriptions.json'
                    if (Test-Path -LiteralPath $catalogPath) {
                        try {
                            $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath, [Text.Encoding]::UTF8))
                            $count = @($catalog.subscriptions).Count
                            if ($count -gt 0) { $candidates = @(1..$count | ForEach-Object { [string]$_ }) }
                        } catch {}
                    }
                }
            }
        }
        'sub-remove' {
            if ($position -eq 0) {
                $pxApp = Get-Command -Name 'px.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($pxApp) {
                    $catalogPath = Join-Path (Split-Path -Parent $pxApp.Source) 'config\subscriptions.json'
                    if (Test-Path -LiteralPath $catalogPath) {
                        try { $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($catalogPath, [Text.Encoding]::UTF8));$count = @($catalog.subscriptions).Count;if ($count -gt 0) { $candidates = @(1..$count | ForEach-Object { [string]$_ }) } } catch {}
                    }
                }
            }
        }
        'select' { if ($position -eq 0) { $candidates = @('LOW', 'HIG', 'NOL', 'auto') } }
        'logs' { if ($position -eq 0) { $candidates = @('debug', 'info', 'warning', 'error') } }
        'edit' { if ($position -eq 0) { $candidates = @('sub', 'config', 'merge', 'script') } }
        'spinfo-set' {
            if ($position -eq 0) { $candidates = @('reset', 'exp', 'website', 'auto') }
            elseif ($position -eq 1 -and $arguments[0] -in @('reset', 'exp', 'website')) { $candidates = @('auto'); if ($arguments[0] -eq 'exp') { $candidates += 'never' } }
        }
        default { $candidates = @() }
    } }
    if (@($candidates).Count -eq 0 -and !$wordToComplete -and $verb -ne 'update') { $candidates = @('-noUpdate', '-noTest') }

    foreach ($candidate in @($candidates | Select-Object -Unique)) {
        if ([string]$candidate -and ([string]$candidate).StartsWith($wordToComplete, [StringComparison]::OrdinalIgnoreCase)) {
            [System.Management.Automation.CompletionResult]::new(
                [string]$candidate, [string]$candidate, 'ParameterValue', [string]$candidate
            )
        }
    }
}
Register-ArgumentCompleter -CommandName px -ParameterName Argument -ScriptBlock $pxArgumentCompleter
Register-ArgumentCompleter -CommandName px -ParameterName Remaining -ScriptBlock $pxArgumentCompleter
