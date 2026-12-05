$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath($PSScriptRoot)
$manager = Join-Path $root 'main.ps1'
$setup = Join-Path $root 'Install.ps1'
$keyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\LightTunnel'

function Write-LightTunnelSuccess([string]$Text) {
    [Console]::WriteLine(([char]27) + '[38;2;22;198;12m' + $Text + ([char]27) + '[0m')
}
function Read-YesNo([string]$Prompt) {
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

try {
Write-Host ''
[Console]::WriteLine(([char]27) + '[94m=== LightTunnel 卸载 ===' + ([char]27) + '[0m')
Write-Host ('安装目录：{0}' -f $root)
if (!(Read-YesNo '继续卸载 LightTunnel？')) { Write-Host '已取消卸载。' -ForegroundColor Gray; return }
$keepData = Read-YesNo '保留订阅、配置、缓存和日志？'

if (Test-Path -LiteralPath $manager -PathType Leaf) {
    Write-Host '正在停止 Mihomo…' -ForegroundColor Gray
    & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoLogo -NoProfile -ExecutionPolicy Bypass -File $manager stop
    if ($LASTEXITCODE -ne 0) { throw '停止 Mihomo 失败；为避免遗留 TUN 路由，已中止卸载。' }
}

if (Test-Path -LiteralPath $setup -PathType Leaf) {
    Write-Host '正在移除已注册的管理员任务…' -ForegroundColor Gray
    & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoLogo -NoProfile -ExecutionPolicy Bypass -File $setup -Action Task -InstallRoot $root -TaskAction Remove
    if ($LASTEXITCODE -ne 0) { throw '管理员任务未能移除；为避免遗留高权限任务，已中止卸载。' }
}

$path = [Environment]::GetEnvironmentVariable('Path','User')
$entries = @($path -split ';' | Where-Object { $_.Trim().Trim('"').TrimEnd('\') -ine $root.TrimEnd('\') -and $_.Trim() })
[Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')
if ($env:Path) { $env:Path = (@($env:Path -split ';' | Where-Object { $_.Trim().Trim('"').TrimEnd('\') -ine $root.TrimEnd('\') -and $_.Trim() }) -join ';') }

$documents = [Environment]::GetFolderPath('MyDocuments')
$profiles = @(
    [string]$PROFILE,
    (Join-Path $documents 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
    (Join-Path $documents 'PowerShell\Microsoft.PowerShell_profile.ps1')
) | Where-Object { $_ } | Select-Object -Unique
foreach ($profile in $profiles) {
    if (!(Test-Path -LiteralPath $profile -PathType Leaf)) { continue }
    $text = [IO.File]::ReadAllText($profile, [Text.Encoding]::UTF8)
    $text = [regex]::Replace($text, '(?ms)^# LightTunnel px completion BEGIN\r?\n.*?^# LightTunnel px completion END\r?\n?', '')
    $text = $text.TrimEnd("`r","`n")
    if ($text) { $text += [Environment]::NewLine }
    [IO.File]::WriteAllText($profile, $text, [Text.UTF8Encoding]::new($false))
}

if (Test-Path -LiteralPath $keyPath) { Remove-Item -LiteralPath $keyPath -Recurse -Force }

if ($keepData) {
    foreach ($name in @('main.ps1','mihomo.exe','edit.exe','px.cmd','px-completion.ps1','Install.ps1','Uninstall.ps1','README.md','cleanup-temp.cmd')) {
        Remove-Item -LiteralPath (Join-Path $root $name) -Force -ErrorAction SilentlyContinue
    }
    foreach ($name in @('data','docs','work','outputs')) { Remove-Item -LiteralPath (Join-Path $root $name) -Recurse -Force -ErrorAction SilentlyContinue }
    Write-LightTunnelSuccess ('已卸载程序；用户数据保留在：{0}' -f $root)
} else {
    Set-Location -LiteralPath $env:TEMP
    Remove-Item -LiteralPath $root -Recurse -Force
    Write-LightTunnelSuccess 'LightTunnel 和用户数据均已删除。'
}
Write-LightTunnelSuccess '卸载完成。'
Write-Host '请重新打开 PowerShell 以应用 PATH 和补全变更。' -ForegroundColor Gray
Wait-ForAnyKey
} catch {
    Write-Host ([string]$_.Exception.Message) -ForegroundColor Red
    Wait-ForAnyKey
    exit 1
}
