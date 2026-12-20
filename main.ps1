param(
  [Parameter(Position=0,DontShow=$true)]
  [ArgumentCompleter({
    param($commandName,$parameterName,$wordToComplete,$commandAst,$fakeBoundParameter)
    $commands=@('start','stop','restart','status','list','select','current','spinfo','spinfo-set','di','ru','go','logs','sub','sub-add','sub-remove','test','update','import','recover','edit','?')
    $slash=$wordToComplete.StartsWith('/');$partial=if($slash){$wordToComplete.Substring(1)}else{$wordToComplete}
    foreach($name in $commands){if($name.StartsWith($partial,[StringComparison]::OrdinalIgnoreCase)){$completion=if($slash){'/'+$name}else{$name};[System.Management.Automation.CompletionResult]::new($completion,$completion,'ParameterValue',$completion)}}
  })]
  [string]$Command = '',
  [Parameter(Position=1,DontShow=$true)][object]$Target,
  [Parameter(Position=2,DontShow=$true)][string]$Name,
  [switch]$noUpdate,
  [switch]$noTest,
  [Parameter(DontShow=$true)][switch]$SubscriptionPrepared,
  [Parameter(DontShow=$true)][switch]$NoElevation,
  [Parameter(DontShow=$true)][switch]$ElevatedChild,
  [Parameter(DontShow=$true)][string]$ElevationResultPath,
  [Parameter(DontShow=$true)][string]$ElevationProgressPath,
  [Parameter(DontShow=$true)][switch]$MonthlyWorker
)
$Command=$Command.Trim()
if($Command.StartsWith('/')){$Command=$Command.Substring(1)}
if($Target -is [array]){$Target=(@($Target|ForEach-Object{[string]$_}) -join ',')}elseif($null -ne $Target){$Target=[string]$Target}
if($Command -eq '?'){$Command='?'}
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$script:ElevationRequested=$false
$script:ElevationResultMessage=$null
$script:UpdateFinalMessage=$null
$script:ShowWaitProgress=($Command -in @('start','stop','restart','sub','sub-add','sub-remove','list','select','current','spinfo','update','test'))
$script:StaticProgress=$false
$script:ProgressMessage='正在处理'
$script:ProgressFrame=0
$script:ProgressLineWidth=0
$script:ProgressLineActive=$false
$script:ProgressLineStartLeft=$null
$script:ProgressLineStartTop=$null
$script:ProgressControlCModeSet=$false
$script:ProgressControlCModeOld=$false
$script:PendingProgressKeys=New-Object 'System.Collections.Generic.Queue[System.ConsoleKeyInfo]'
$script:ProgressHandoffActive=$false
$script:ProgressNeedsNewLine=$false
$script:ProgressCursorHidden=$false
$script:ProgressCursorWasVisible=$true
$script:SilentAutoUpdate=$false
$script:StartupWarnings=[Collections.Generic.List[string]]::new()
$script:NoUpdate=[bool]$NoUpdate
$script:NoTest=[bool]$NoTest
$script:SubscriptionPrepared=[bool]$SubscriptionPrepared
$Root=[IO.Path]::GetFullPath($PSScriptRoot)
if(!(Test-Path -LiteralPath (Join-Path $Root 'config\config.yaml') -PathType Leaf)){$parentRoot=Split-Path -Parent $Root;if(Test-Path -LiteralPath (Join-Path $parentRoot 'config\config.yaml') -PathType Leaf){$Root=[IO.Path]::GetFullPath($parentRoot)}}
$AppVersion='1.2.0'
$LightTunnelVersionInfoUrl='https://raw.githubusercontent.com/LiuKunyi/LightTunnel/refs/heads/main/version-info'
$LightTunnelMainUrl='https://raw.githubusercontent.com/LiuKunyi/LightTunnel/refs/heads/main/main.ps1'
$LightTunnelInstallerUrl='https://raw.githubusercontent.com/LiuKunyi/LightTunnel/refs/heads/main/Install.ps1'
$Core=Join-Path $Root 'mihomo.exe'
$DataDir=Join-Path $Root 'data'
$null=[IO.Directory]::CreateDirectory($DataDir)
$ConfigTemplate=Join-Path $Root 'config\config.yaml'
$CountryDataFile=Join-Path $Root 'config\countries.json'
$Config=Join-Path $Root 'runtime\config.yaml'
$Nodes=Join-Path $Root 'config\nodes.yaml'
$LegacyCacheFile=Join-Path $Root 'runtime\subscription.yaml'
$CacheFile=$LegacyCacheFile
$SubscriptionsFile=Join-Path $Root 'config\subscriptions.json'
$UpdatedFile=Join-Path $Root 'runtime\subscription-updated.txt'
$SourceHashFile=Join-Path $Root 'runtime\subscription-source.sha256'
$PidFile=Join-Path $Root 'runtime\mihomo.pid'
$MainProxyPortFile=Join-Path $Root 'runtime\main-proxy-port.txt'
$MainDirectPortFile=Join-Path $Root 'runtime\main-direct-port.txt'
$SelectionFile=Join-Path $Root 'runtime\selected-nodes.json'
$ModeFile=Join-Path $Root 'runtime\selected-mode.json'
$AutoUpdateStateFile=Join-Path $Root 'runtime\auto-update.json'
$AutoUpdateLockFile=Join-Path $Root 'runtime\auto-update.lock'
$SubscriptionDataDir=Join-Path $Root 'runtime\subscriptions'
$Api='http://127.0.0.1:19090'
$script:ControllerClient=$null
$script:InteractivePageActive=$false
$script:InteractiveResult=$null
$script:ConsoleOutputHandle=[IntPtr]::Zero
$script:ConsoleOutputMode=[uint32]0
$script:LogsPageCancelled=$false
$script:ConsoleInputModeWasSet=$false
$script:ConsoleInputModeOld=$false

function Start-InteractivePage{
 if($Host.Name -ne 'ConsoleHost'){throw '交互页面需要在 Windows PowerShell/PowerShell 终端中运行。'}
 if(-not ('PortableMihomoConsole' -as [type])){
  $consoleTypeSource=@'
using System;
using System.Runtime.InteropServices;
public static class PortableMihomoConsole {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr GetStdHandle(int nStdHandle);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
}
'@
  Add-Type -TypeDefinition $consoleTypeSource | Out-Null
 }
 $handle=[PortableMihomoConsole]::GetStdHandle(-11);[uint32]$mode=0
 if($handle -eq [IntPtr]::Zero -or -not [PortableMihomoConsole]::GetConsoleMode($handle,[ref]$mode)){throw '无法启用终端临时页面；请在 Windows Terminal 或 Windows PowerShell 控制台中运行。'}
 if(-not [PortableMihomoConsole]::SetConsoleMode($handle,($mode -bor [uint32]4))){throw '当前终端不支持无滚动历史的交互页面。请使用 Windows Terminal 或 Windows PowerShell 控制台。'}
 $script:ConsoleOutputHandle=$handle;$script:ConsoleOutputMode=$mode
 try{$script:ConsoleInputModeOld=[Console]::TreatControlCAsInput;[Console]::TreatControlCAsInput=$true;$script:ConsoleInputModeWasSet=$true;[Console]::Write(([char]27)+'[?1049h'+([char]27)+'[2J'+([char]27)+'[H');$script:InteractivePageActive=$true}catch{if($script:ConsoleInputModeWasSet){[Console]::TreatControlCAsInput=$script:ConsoleInputModeOld;$script:ConsoleInputModeWasSet=$false};[void][PortableMihomoConsole]::SetConsoleMode($handle,$mode);throw}
}
function Stop-InteractivePage{
 if(!$script:InteractivePageActive){return}
 try{[Console]::Write(([char]27)+'[?1049l')}finally{
  [void][PortableMihomoConsole]::SetConsoleMode($script:ConsoleOutputHandle,$script:ConsoleOutputMode);$script:InteractivePageActive=$false;if($script:ConsoleInputModeWasSet){try{[Console]::TreatControlCAsInput=$script:ConsoleInputModeOld}catch{};$script:ConsoleInputModeWasSet=$false}
  if($script:LogsPageCancelled){try{[Console]::Write("`r")}catch{}}
  $script:LogsPageCancelled=$false
 }
}
function Get-InputDisplayWidth([string]$Text){$width=0;for($i=0;$i -lt $Text.Length;$i++){$ch=$Text[$i];if([char]::IsHighSurrogate($ch) -and $i+1 -lt $Text.Length -and [char]::IsLowSurrogate($Text[$i+1])){$width+=2;$i++}elseif([int]$ch -gt 255){$width+=2}else{$width++}};return $width}
function Set-InputCursor([int]$StartLeft,[int]$StartTop,[int]$Cells,[int]$Columns){$absolute=$StartLeft+$Cells;$row=$StartTop+[int][Math]::Floor($absolute/$Columns);$col=$absolute%$Columns;[Console]::SetCursorPosition($col,$row)}
function Redraw-InteractiveInput([string]$Text,[int]$Cursor,[int]$StartLeft,[int]$StartTop,[int]$PreviousWidth,[int]$Columns,[bool]$Selected=$false){
 $available=[Math]::Max(1,$Columns-$StartLeft-1);$prefix=$Text.Substring(0,[Math]::Min($Cursor,$Text.Length));$cursorCells=Get-InputDisplayWidth $prefix;$scrollCells=[Math]::Max(0,$cursorCells-$available+1);$slice=[Text.StringBuilder]::new();$cell=0;$visibleStart=0;$visibleCells=0
 for($i=0;$i -lt $Text.Length;$i++){$length=1;$charWidth=if([int]$Text[$i] -gt 255){2}else{1};if([char]::IsHighSurrogate($Text[$i]) -and $i+1 -lt $Text.Length -and [char]::IsLowSurrogate($Text[$i+1])){$length=2;$charWidth=2};$nextCell=$cell+$charWidth;if($nextCell -gt $scrollCells -and $cell -lt ($scrollCells+$available) -and ($visibleCells+$charWidth) -le $available){if($visibleCells -eq 0){$visibleStart=$cell};$null=$slice.Append($Text.Substring($i,$length));$visibleCells+=$charWidth};$cell=$nextCell;$i+=$length-1}
 $display=$slice.ToString();try{if($Selected -and $display){$display=([char]27)+'[7m'+$display+([char]27)+'[0m'};[Console]::SetCursorPosition($StartLeft,$StartTop);[Console]::Write($display)}catch{}
 # Keep long input on one visible row. This avoids viewport scrolling and
 # stale cursor coordinates in classic Windows Console windows.
 if($PreviousWidth -gt $visibleCells){$tail=$PreviousWidth-$visibleCells;try{[Console]::SetCursorPosition($StartLeft+$visibleCells,$StartTop);[Console]::Write(' '*$tail)}catch{}}
 $cursorColumn=[Math]::Min($available-1,[Math]::Max(0,$cursorCells-$visibleStart));try{[Console]::SetCursorPosition($StartLeft+$cursorColumn,$StartTop)}catch{}
 return $visibleCells
}
function Read-InteractiveLine([string]$Prompt,[string]$InitialValue=''){
 Write-InteractiveHost ($Prompt+': ') Gray -NoNewline;$startLeft=[Console]::CursorLeft;$startTop=[Console]::CursorTop;$columns=0;try{$columns=[Console]::WindowWidth}catch{};if($columns -lt 20){try{$columns=[int]$Host.UI.RawUI.WindowSize.Width}catch{}};if($columns -lt 20){try{$columns=[Console]::BufferWidth}catch{}};if($columns -lt 20){$columns=120};$text=[Text.StringBuilder]::new();$undo=[Collections.Generic.Stack[object]]::new();if($InitialValue){$null=$text.Append($InitialValue)};$cursor=$text.Length;$selected=$false;$pendingKeys=New-Object 'System.Collections.Generic.Queue[System.ConsoleKeyInfo]';while($script:PendingProgressKeys.Count){$pendingKeys.Enqueue($script:PendingProgressKeys.Dequeue())};$shownWidth=Redraw-InteractiveInput $text.ToString() $cursor $startLeft $startTop 0 $columns $selected
 while($true){$key=if($pendingKeys.Count){$pendingKeys.Dequeue()}else{[Console]::ReadKey($true)};$control=(($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0)
  if($control -and $key.Key -eq [ConsoleKey]::C){throw [System.OperationCanceledException]::new('操作已取消。')}
  if($control -and $key.Key -eq [ConsoleKey]::A){$selected=($text.Length -gt 0);$cursor=$text.Length}
  elseif($control -and $key.Key -eq [ConsoleKey]::Z){if($undo.Count){$state=$undo.Pop();$text.Clear()|Out-Null;$null=$text.Append([string]$state.Text);$cursor=[int]$state.Cursor};$selected=$false}
  elseif($control -and $key.Key -eq [ConsoleKey]::V){try{if($env:WT_SESSION -and ![Console]::KeyAvailable){$paste=[string](Get-Clipboard -Raw -ErrorAction Stop);$paste=($paste -split "`r?`n",2)[0].Trim();if($paste){$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});if($selected){$text.Clear()|Out-Null;$cursor=0;$selected=$false};$text.Insert($cursor,$paste)|Out-Null;$cursor+=$paste.Length}}}catch{}}
  elseif($key.Key -eq [ConsoleKey]::Enter){$available=[Math]::Max(1,$columns-$startLeft-1);$endCells=Get-InputDisplayWidth $text.ToString();$endColumn=[Math]::Min($available-1,$endCells);try{[Console]::SetCursorPosition($startLeft+$endColumn,$startTop)}catch{};[Console]::Write("`r`n");return $text.ToString()}
  elseif($key.Key -eq [ConsoleKey]::Backspace){if($selected){$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});$text.Clear()|Out-Null;$cursor=0;$selected=$false}elseif($cursor -gt 0){$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});$remove=1;if($cursor -ge 2 -and [char]::IsLowSurrogate($text[$cursor-1]) -and [char]::IsHighSurrogate($text[$cursor-2])){$remove=2};$text.Remove($cursor-$remove,$remove)|Out-Null;$cursor-=$remove}}
  elseif($key.Key -eq [ConsoleKey]::Delete){if($selected){$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});$text.Clear()|Out-Null;$cursor=0;$selected=$false}elseif($cursor -lt $text.Length){$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});$remove=1;if($cursor+1 -lt $text.Length -and [char]::IsHighSurrogate($text[$cursor]) -and [char]::IsLowSurrogate($text[$cursor+1])){$remove=2};$text.Remove($cursor,$remove)|Out-Null}}
  elseif($key.Key -eq [ConsoleKey]::LeftArrow){if($selected){$cursor=0;$selected=$false}elseif($cursor -gt 0){$cursor--;if($cursor -gt 0 -and [char]::IsLowSurrogate($text[$cursor]) -and [char]::IsHighSurrogate($text[$cursor-1])){$cursor--}}}
  elseif($key.Key -eq [ConsoleKey]::RightArrow){if($selected){$cursor=$text.Length;$selected=$false}elseif($cursor -lt $text.Length){if($cursor+1 -lt $text.Length -and [char]::IsHighSurrogate($text[$cursor]) -and [char]::IsLowSurrogate($text[$cursor+1])){$cursor+=2}else{$cursor++}}}
  elseif($key.Key -eq [ConsoleKey]::Home){$cursor=0;$selected=$false}
  elseif($key.Key -eq [ConsoleKey]::End){$cursor=$text.Length;$selected=$false}
  elseif(!$control -and (($key.Modifiers -band [ConsoleModifiers]::Alt) -eq 0) -and ![char]::IsControl($key.KeyChar)){$insert=[Text.StringBuilder]::new();$null=$insert.Append($key.KeyChar);while([Console]::KeyAvailable){$nextKey=[Console]::ReadKey($true);$nextControl=(($nextKey.Modifiers -band [ConsoleModifiers]::Control) -ne 0);$nextAlt=(($nextKey.Modifiers -band [ConsoleModifiers]::Alt) -ne 0);if(!$nextControl -and !$nextAlt -and ![char]::IsControl($nextKey.KeyChar)){$null=$insert.Append($nextKey.KeyChar)}else{$pendingKeys.Enqueue($nextKey);break}};$undo.Push([pscustomobject]@{Text=$text.ToString();Cursor=$cursor});if($selected){$text.Clear()|Out-Null;$cursor=0;$selected=$false};$batch=$insert.ToString();$text.Insert($cursor,$batch)|Out-Null;$cursor+=$batch.Length}
  $shownWidth=Redraw-InteractiveInput $text.ToString() $cursor $startLeft $startTop $shownWidth $columns $selected
 }
}
function Write-InteractiveHost([string]$Text,[string]$Color='Gray',[switch]$NoNewline){if(!$script:InteractivePageActive){Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline;return};$code=switch($Color){'Green'{'92'}'Blue'{'94'}'Gray'{'37'}'Cyan'{'96'}'DarkCyan'{'36'}'DarkGray'{'90'}'Yellow'{'93'}'Red'{'91'}default{'39'}};[Console]::Write(([char]27)+'['+$code+'m'+$Text+([char]27)+'[0m');if(!$NoNewline){[Console]::Write("`r`n")}}
function Write-TitleText([string]$Text,[switch]$NoNewline){[Console]::Write(([char]27)+'[94m'+$Text+([char]27)+'[0m');if(!$NoNewline){[Console]::Write("`r`n")}}
function Write-LightGrayText([string]$Text){[Console]::Write(([char]27)+'[37m'+$Text+([char]27)+'[0m'+"`r`n")}
function Invoke-InteractivePage([scriptblock]$Action){$script:InteractiveResult=$null;Clear-OperationProgress;Start-InteractivePage;try{$null=& $Action}catch [System.Management.Automation.PipelineStoppedException]{$script:InteractiveResult='操作已取消。'}catch [System.OperationCanceledException]{$script:InteractiveResult='操作已取消。'}finally{Clear-OperationProgress;Stop-InteractivePage};Write-ViewFallbackNotice;if($script:InteractiveResult -eq 'NODE_CHANGED'){$g=Get-Api '/proxies/PROXY';Write-NodeStatusLine '已切换到：' ([string]$g.now);return};if($script:InteractiveResult -eq 'NODE_SAVED'){Say-Success ('已选择节点：{0}；核心未运行，start 后生效。' -f (Format-NodeName $script:LastSelectedNodeName));return};if($script:InteractiveResult -eq 'SUB_SWITCHED'){Write-SubscriptionSwitchSuccess $script:SelectedSubscriptionName;return};if($script:InteractiveResult -eq 'SUB_REMOVED_SWITCHED'){Say ('已删除订阅：{0}。' -f $script:RemovedSubscriptionName);Write-SubscriptionSwitchSuccess $script:SubscriptionAutoSwitchedName;return};if($script:InteractiveResult -eq 'SUB_ALREADY_ACTIVE'){Write-Host ('当前订阅已是：{0}' -f $script:SelectedSubscriptionName);return};if($script:InteractiveResult -eq 'SUB_UPDATE_OUTCOMES'){Write-SubscriptionOutcomes $script:SubscriptionOutcomeItems;return};if($script:InteractiveResult){$r=$script:InteractiveResult;if($r -match '订阅更新失败'){Write-StatusMessage $r 'Red'}elseif($r -match '^已切换到：') {Complete-Success $r}elseif($r -match '^(已切换到|已添加订阅|已选择订阅|当前已使用订阅|订阅.*更新完成|已恢复服务商|官网地址已|重置时间已改为|到期时间已改为)'){Say-Success $r}else{Say $r}}}
function Invoke-InteractiveProgressOperation([scriptblock]$Action){$resumePage=$script:InteractivePageActive;if($resumePage){Stop-InteractivePage};try{return (& $Action)}finally{Clear-OperationProgress;if($resumePage){Start-InteractivePage}}}
function Enable-ProgressControlC{if($script:ProgressControlCModeSet){return};try{$script:ProgressControlCModeOld=[Console]::TreatControlCAsInput;[Console]::TreatControlCAsInput=$true;$script:ProgressControlCModeSet=$true}catch{}}
function Restore-ProgressControlC{if(!$script:ProgressControlCModeSet){return};try{[Console]::TreatControlCAsInput=$script:ProgressControlCModeOld}catch{};$script:ProgressControlCModeSet=$false}
function Check-ProgressControlC{if(!$script:ProgressControlCModeSet){return};try{while([Console]::KeyAvailable){$key=[Console]::ReadKey($true);if(($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0 -and $key.Key -eq [ConsoleKey]::C){throw [System.OperationCanceledException]::new('操作已取消。')};$script:PendingProgressKeys.Enqueue($key)}}catch [System.OperationCanceledException]{throw}catch{}}

function U([string]$s){ConvertFrom-Json ('"'+$s+'"')}
$CodeName=[ordered]@{}
$CountryDisplayName=@{}
$CountryWords=@{}
$script:CountryDataLoaded=$false
function Initialize-CountryData{
 if($script:CountryDataLoaded){return}
 if(!(Test-Path -LiteralPath $CountryDataFile -PathType Leaf)){throw 'Missing config\countries.json.'}
 try{$countryData=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($CountryDataFile,[Text.Encoding]::UTF8));foreach($item in @($countryData.countries)){$code=([string]$item.code).ToUpperInvariant();if($code -notmatch '^[A-Z]{2}$'){continue};$CodeName[$code]=[string]$item.name;$CountryDisplayName[$code]=[string]$item.fullName;foreach($alias in @($item.aliases)){if($alias){$CountryWords[[string]$alias]=$code}}};$script:CountryDataLoaded=$true}catch{throw 'config\countries.json is invalid; repair the country/region map.'}
}
function Set-ElevationStage([string]$Message){if(!$ElevatedChild -or !$ElevationProgressPath){return};try{$stage=[pscustomobject]@{stage=$Message;time=[datetime]::UtcNow.ToString('o')};[IO.Directory]::CreateDirectory((Split-Path -Parent $ElevationProgressPath))|Out-Null;[IO.File]::WriteAllText($ElevationProgressPath,(ConvertTo-Json -InputObject $stage -Compress),[Text.UTF8Encoding]::new($false))}catch{}}
function Write-ProgressLine([string]$Message,[string]$Frame){
 if($ElevatedChild){return};Enable-ProgressControlC;if($script:ProgressNeedsNewLine){try{[Console]::WriteLine()}catch{Write-Host ''};$script:ProgressNeedsNewLine=$false};Check-ProgressControlC;if(!$script:ProgressCursorHidden){try{$script:ProgressCursorWasVisible=[Console]::CursorVisible;[Console]::CursorVisible=$false;$script:ProgressCursorHidden=$true}catch{}}
 if(!$script:ProgressLineActive){try{$script:ProgressLineStartLeft=[Console]::CursorLeft;$script:ProgressLineStartTop=[Console]::CursorTop}catch{$script:ProgressLineStartLeft=0;$script:ProgressLineStartTop=0}}
  $startLeft=[int]$script:ProgressLineStartLeft;$startTop=[int]$script:ProgressLineStartTop;$maxWidth=119;try{$bufferRemaining=[Console]::BufferWidth-$startLeft-1;$windowColumn=$startLeft-[Console]::WindowLeft;$windowRemaining=[Console]::WindowWidth-$windowColumn-1;$maxWidth=[Math]::Max(1,[Math]::Min(119,[Math]::Min($bufferRemaining,$windowRemaining)))}catch{try{$maxWidth=[Math]::Max(1,[Math]::Min(119,[Console]::WindowWidth-$startLeft-1))}catch{}}
 $builder=[Text.StringBuilder]::new();$content=('{0} {1}' -f $Message,$Frame);$width=0;foreach($ch in $content.ToCharArray()){$charWidth=if([int]$ch -gt 255){2}else{1};if($width+$charWidth -gt $maxWidth){break};$null=$builder.Append($ch);$width+=$charWidth}
  $padding=[Math]::Min([Math]::Max(0,$maxWidth-$width),[Math]::Max(0,$script:ProgressLineWidth-$width));try{[Console]::SetCursorPosition($startLeft,$startTop);[Console]::Write($builder.ToString()+(' '*$padding))}catch{try{[Console]::Write(([char]13+$builder.ToString()+(' '*$padding)))}catch{Write-Host ([char]13+$builder.ToString()+(' '*$padding)) -NoNewline}};$script:ProgressLineWidth=$width+$padding;$script:ProgressLineActive=$true
}
function Set-OperationStage([string]$Message){
 if($script:SilentAutoUpdate){if($ElevatedChild){$script:ProgressMessage='正在启动 Mihomo';Set-ElevationStage $script:ProgressMessage}elseif($script:ShowWaitProgress){Pulse-OperationProgress};return}
 if($ElevatedChild){$script:ProgressMessage=$Message;Set-ElevationStage $Message;return}
 if($script:StaticProgress){$script:ProgressMessage=$Message;try{[Console]::WriteLine(('正在处理：{0}' -f $Message))}catch{Write-Host ('正在处理：{0}' -f $Message)};return}
 $script:ProgressMessage=$Message;if($script:ShowWaitProgress){Pulse-OperationProgress}
}
function Pulse-OperationProgress{if($ElevatedChild -or !$script:ShowWaitProgress){return};if($script:LastFrameTime -and $script:ProgressLineActive -and $script:LastFrameMessage -eq $script:ProgressMessage -and ([datetime]::UtcNow-$script:LastFrameTime).TotalMilliseconds -lt 55){return};$script:LastFrameTime=[datetime]::UtcNow;$script:LastFrameMessage=$script:ProgressMessage;$frames=@('|','/','-','\');$frame=$frames[$script:ProgressFrame%$frames.Count];$script:ProgressFrame++;Write-ProgressLine $script:ProgressMessage $frame}
function Wait-WithProgress([int]$Milliseconds,[int]$Interval=100){if($Milliseconds -le 0){return};if($ElevatedChild -or !$script:ShowWaitProgress){Start-Sleep -Milliseconds $Milliseconds;return};$timer=[Diagnostics.Stopwatch]::StartNew();while($timer.ElapsedMilliseconds -lt $Milliseconds){$remaining=$Milliseconds-[int]$timer.ElapsedMilliseconds;if($remaining -le 0){break};Start-Sleep -Milliseconds ([Math]::Min($Interval,$remaining));if($timer.ElapsedMilliseconds -lt $Milliseconds){Pulse-OperationProgress}}}
function Clear-OperationProgress{if($ElevatedChild -or !$script:ShowWaitProgress){return};if($script:ProgressLineActive){$startLeft=[int]$script:ProgressLineStartLeft;$startTop=[int]$script:ProgressLineStartTop;try{[Console]::SetCursorPosition($startLeft,$startTop);[Console]::Write((' '*$script:ProgressLineWidth));[Console]::SetCursorPosition($startLeft,$startTop)}catch{$clear=[char]13+(' '*$script:ProgressLineWidth)+[char]13;try{[Console]::Write($clear)}catch{Write-Host $clear -NoNewline}};$script:ProgressLineWidth=0;$script:ProgressLineActive=$false;$script:ProgressLineStartLeft=$null;$script:ProgressLineStartTop=$null};if($script:ProgressCursorHidden){try{[Console]::CursorVisible=$script:ProgressCursorWasVisible}catch{};$script:ProgressCursorHidden=$false};Restore-ProgressControlC;$script:ProgressHandoffActive=$false}
function Save-ElevationResult([bool]$Success,[string]$Message){if(!$ElevatedChild -or !$ElevationResultPath){return};$result=[pscustomobject]@{success=$Success;message=$Message};try{[IO.Directory]::CreateDirectory((Split-Path -Parent $ElevationResultPath))|Out-Null;[IO.File]::WriteAllText($ElevationResultPath,(ConvertTo-Json -InputObject $result -Compress),[Text.UTF8Encoding]::new($false))}catch{}}
function Say([string]$s){if($ElevatedChild){Set-ElevationStage $s;return};Write-Host $s}
function Normalize-ErrorDetail([string]$Text){if($null -eq $Text){return ''};return [regex]::Replace($Text.Trim(),'[。；;.!?！？\s]+$','')}
function Write-TerminalColorText([string]$Text,[string]$Color='Gray',[switch]$NoNewline){
 if($Color -eq '#16C60C'){
  try{
   if($Host.Name -eq 'ConsoleHost' -and -not [Console]::IsOutputRedirected){
    if(-not ('PortableMihomoConsole' -as [type])){$consoleTypeSource=@'
using System;
using System.Runtime.InteropServices;
public static class PortableMihomoConsole {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr GetStdHandle(int nStdHandle);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
}
'@;Add-Type -TypeDefinition $consoleTypeSource|Out-Null}
    $handle=[PortableMihomoConsole]::GetStdHandle(-11);[uint32]$mode=0
    if($handle -ne [IntPtr]::Zero -and [PortableMihomoConsole]::GetConsoleMode($handle,[ref]$mode) -and [PortableMihomoConsole]::SetConsoleMode($handle,($mode -bor [uint32]4))){try{[Console]::Write(([char]27)+'[38;2;22;198;12m'+$Text+([char]27)+'[0m');if(!$NoNewline){[Console]::Write("`r`n")};return}finally{[void][PortableMihomoConsole]::SetConsoleMode($handle,$mode)}}
   }
  }catch{}
  Write-Host $Text -ForegroundColor Green -NoNewline:$NoNewline;return
 }
 Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline
}
function Write-StatusMessage([string]$Text,[string]$Color='Gray'){if($Color -eq 'Red'){Write-Host $Text -ForegroundColor Red;return};$separator=$Text.IndexOf('：');if($separator -lt 0){$separator=$Text.IndexOf(':')};if($separator -gt 0){Write-TerminalColorText $Text.Substring(0,$separator+1) $Color -NoNewline;Write-Host $Text.Substring($separator+1)}else{Write-TerminalColorText $Text $Color}}
function Say-Success([string]$s){if($ElevatedChild){Set-ElevationStage $s;return};Clear-OperationProgress;Write-StatusMessage $s '#16C60C'}
function Complete-Success([string]$s){if($ElevatedChild){Save-ElevationResult $true $s;return};Clear-OperationProgress;Write-StatusMessage $s '#16C60C'}
function Set-UpdateFinalMessage([string]$Message){$script:UpdateFinalMessage=$Message}
function Show-UpdateFinalMessage([string]$Message){
 if(!$Message){return};Clear-OperationProgress
 if($script:UpdateCheckOnly -and $Message -notmatch '已是最新。$'){Write-Host $Message;return}
 $lines=@($Message -split "`r?`n");$multiLine=($lines.Count -gt 1);if($multiLine){Write-Host ''}
 foreach($line in $lines){
  if($line -eq '更新成功：'){Write-TerminalColorText $line '#16C60C'}
  elseif($line -eq '更新失败：'){Write-Host $line -ForegroundColor Red}
  elseif($line.EndsWith('已是最新。')){Write-Host $line -ForegroundColor Yellow}
  elseif($line -like '* 订阅更新成功。'){$phrase=' 订阅更新成功。';$nameLength=$line.Length-$phrase.Length;Write-Host $line.Substring(0,$nameLength) -NoNewline;Write-TerminalColorText ' 订阅更新成功' '#16C60C' -NoNewline;Write-Host '。'}
  elseif($line -like '* 订阅更新失败。'){$phrase=' 订阅更新失败。';$nameLength=$line.Length-$phrase.Length;Write-Host $line.Substring(0,$nameLength) -NoNewline;Write-Host ' 订阅更新失败' -NoNewline -ForegroundColor Red;Write-Host '。'}
  elseif($line -match '^(更新成功|更新完成|更新失败)：(.*)$'){$label=$Matches[1];$rest=$Matches[2];$color=if($label -eq '更新失败'){'Red'}else{'#16C60C'};Write-TerminalColorText ($label+'：') $color -NoNewline;Write-Host $rest}
  else{Write-Host $line}
 }
 if($multiLine){Write-Host ''}
}
function Show-Help{
 Write-TitleText '用法';Write-Host '  px <命令> [参数] [选项]';Write-Host '  px';Write-Host '    不带命令时显示程序与 Mihomo 版本。';Write-Host ''
 Write-TitleText '命令'
 $entries=@(
  @('start','启动 Mihomo 核心和 TUN。'),
  @('stop','停止 Mihomo，并检查网络恢复。'),
  @('restart','重启 Mihomo。'),
  @('status','查看运行状态、TUN 状态和配置路径。'),
  @('list [country|type|order|delay]','列出节点；不输入参数默认为 order。'),
  @('select [序号|代码,序号|auto]','切换节点；auto 测速后自动选择延迟最低的节点，不能与 -noTest 同用。'),
  @('current','查看当前模式、节点和延迟。'),
  @('spinfo','查看当前订阅的用量、期限和官网地址。'),
  @('spinfo-set <auto|reset|exp|website> [值|auto]','设置订阅信息；exp 可输入日期或 never，reset 输入日期,周期天数。'),
  @('di','切换到全局直连模式。'),
  @('ru','切换到规则分流模式。'),
  @('go','切换到全局代理模式。'),
  @('logs [级别,...]','查看日志；级别为 debug、info、warning、error，省略时显示全部。'),
  @('sub [序号]','查看订阅并交互切换；指定序号可直接切换。'),
  @('sub-add [订阅地址] [名称]','添加订阅；链接请用引号包裹。省略参数时交互输入。'),
  @('sub-remove [序号]','删除订阅；省略序号时交互选择，删除前会确认。'),
  @('test','检查配置、分流规则和 DNS。'),
  @('update','更新订阅、规则资源、Mihomo 内核、Microsoft Edit 和 LightTunnel。'),
  @('update sub [序号[,序号...]|all]','更新指定订阅；可用逗号指定多个序号。'),
  @('update sources [overwrite]','检查并自动更新规则资源；加 overwrite 强制覆盖最新版。'),
  @('update mihomo [overwrite]','检查并自动更新 Mihomo 内核；加 overwrite 强制覆盖最新版。'),
  @('update lighttunnel [overwrite]','检查并自动更新 LightTunnel 与补全；加 overwrite 强制覆盖最新版。'),
  @('import <本地 YAML> [名称]','导入本地 Mihomo 节点配置。'),
  @('edit sub [序号]','编辑订阅目录 JSON，或指定订阅的节点文件。'),
  @('edit config','编辑基础 Mihomo 配置文件 config\config.yaml。'),
  @('edit merge','编辑通用 Mihomo Merge 覆写。'),
  @('edit script', '编辑 PowerShell 脚本覆写。'),
  @('recover','清理遗留 TUN 路由。'),
  @('?','显示此帮助。')
 )
 foreach($entry in $entries){Write-Host ('  '+$entry[0]);Write-Host ('    '+$entry[1])}
 Write-Host '';Write-TitleText '选项'
 Write-Host '  -noUpdate';Write-Host '    跳过当前命令中的订阅、规则资源和内核更新。'
 Write-Host '  -noTest';Write-Host '    跳过延迟测试和延迟显示；list delay 不接受此选项。'
 Write-Host ''
 Write-TitleText '说明';Write-Host '  update 不接受 -noUpdate 或 -noTest。';Write-Host '  spinfo-set reset 输入 YYYYMMDD[HH[mm[ss]]],周期天数；到重置日后按周期自动顺延，且不超过到期日。';Write-Host '  spinfo-set exp 输入 YYYYMMDD[HH[mm[ss]]]；输入 never 可移除到期限制。';Write-Host '  spinfo-set auto 恢复官网、重置和到期信息自动获取；reset/exp/website 后加 auto 可单独恢复。';Write-Host '  订阅及本地导入名称最多 22 个显示字符。交互操作按 Ctrl+C 取消。';Write-Host '  每月 15 日，启动时会静默检查规则资源、Mihomo 内核和 Microsoft Edit；错过后在下次 start 补查。'
}
function Ensure-Admin([string]$ChildTarget){
 $admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
 if($admin){return};if($NoElevation){throw 'This operation requires Administrator. Open PowerShell as Administrator.'}
 $runtimeDir=Join-Path $Root 'runtime';$token=[guid]::NewGuid().ToString('N');$resultPath=Join-Path $runtimeDir ('elevation-{0}.json' -f $token);$progressPath=Join-Path $runtimeDir ('elevation-{0}.status.json' -f $token)
 $childArgs=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"{0}"' -f $PSCommandPath),'-Command',('"{0}"' -f $Command),'-ElevatedChild','-ElevationResultPath',('"{0}"' -f $resultPath),'-ElevationProgressPath',('"{0}"' -f $progressPath));if($NoUpdate){$childArgs+='-NoUpdate'};if($NoTest){$childArgs+='-NoTest'};if($Command -in @('start','sub') -and $script:SubscriptionPrepared){$childArgs+='-SubscriptionPrepared'};$childTargetValue=$ChildTarget;if(!$childTargetValue){$childTargetValue=$Target};if($childTargetValue){$childArgs+=@('-Target',('"{0}"' -f $childTargetValue))}
 $child=$null;$isProgress=$script:ShowWaitProgress;$isStatic=$script:StaticProgress;$frameIndex=0;$stage='正在请求管理员权限';$lastPrintedStage='';if(!$isProgress){if($isStatic){[Console]::WriteLine($stage)}else{Say $stage};$lastPrintedStage=$stage}
 try{
 if($Name){$childArgs+=@('-Name',('"{0}"' -f $Name))};$child=Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $childArgs -PassThru;$stage='管理员权限已确认，等待操作完成'
  while($true){
   if(Test-Path $resultPath){try{$result=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($resultPath,[Text.Encoding]::UTF8));break}catch{Start-Sleep -Milliseconds 100;continue}}
   if($child.HasExited){Start-Sleep -Milliseconds 250;if(Test-Path $resultPath){continue};throw ("管理员子进程已退出，代码 {0}，但没有返回结果。" -f $child.ExitCode)}
    if(Test-Path $progressPath){try{$progress=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($progressPath,[Text.Encoding]::UTF8));if($progress.stage){$stage=[string]$progress.stage}}catch{}}
    if($isProgress){$frames=@('|','/','-','\');$frame=$frames[$frameIndex%$frames.Count];$frameIndex++;Write-ProgressLine $stage $frame}elseif($isStatic -and $stage -ne $lastPrintedStage){[Console]::WriteLine($stage);$lastPrintedStage=$stage}
   Start-Sleep -Milliseconds 75
  }
   if($isProgress){Clear-OperationProgress}
  $script:ElevationResultMessage=[string]$result.message;if(!$result.success){throw $script:ElevationResultMessage}
  }catch{if($isProgress){Clear-OperationProgress};$detail=Normalize-ErrorDetail ([string]$_.Exception.Message);if($_.Exception -is [System.OperationCanceledException] -or $_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $detail -match '(?i)操作已被用户取消|操作已取消|用户取消'){throw [System.OperationCanceledException]::new('操作已取消。')};throw ("管理员操作失败：{0}。" -f $detail)}finally{Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue;Remove-Item -LiteralPath $progressPath -Force -ErrorAction SilentlyContinue;try{$child.Dispose()}catch{}}
 $script:ElevationRequested=$true;if($script:InteractivePageActive){$script:InteractiveResult=$script:ElevationResultMessage}
}
function Save-SubscriptionCatalog($catalog){
 [IO.Directory]::CreateDirectory((Split-Path -Parent $SubscriptionsFile))|Out-Null;$json=ConvertTo-Json -InputObject $catalog -Depth 8;$tempPath=$SubscriptionsFile+'.pending-'+[guid]::NewGuid().ToString('N')
 try{[IO.File]::WriteAllText($tempPath,$json,[Text.UTF8Encoding]::new($false));if(Test-Path -LiteralPath $SubscriptionsFile -PathType Leaf){try{[IO.File]::Replace($tempPath,$SubscriptionsFile,$null)}catch{Move-Item -LiteralPath $tempPath -Destination $SubscriptionsFile -Force -ErrorAction Stop}}else{[IO.File]::Move($tempPath,$SubscriptionsFile)}}finally{if(Test-Path -LiteralPath $tempPath){Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue}}
}
function Get-SubscriptionCatalog{
 if(Test-Path $SubscriptionsFile){try{$catalog=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($SubscriptionsFile,[Text.Encoding]::UTF8))}catch{throw 'config\subscriptions.json is invalid JSON; repair or restore this private file.'};if($null -eq $catalog.subscriptions){$catalog.subscriptions=@()};return $catalog}
 $catalog=[pscustomobject]@{version=1;activeId='';subscriptions=@()};Save-SubscriptionCatalog $catalog;return $catalog
}
function Set-ObjectValue($object,[string]$name,$value){$property=$object.PSObject.Properties[$name];if($property){$property.Value=$value}else{$object|Add-Member -MemberType NoteProperty -Name $name -Value $value}}
function Get-SourceValue{$catalog=Get-SubscriptionCatalog;$active=Get-ActiveSubscription $catalog;if($active){if($active.url){return ([string]$active.url).Trim()};if($active.path){$p=[string]$active.path;if([IO.Path]::IsPathRooted($p)){return $p};return [IO.Path]::GetFullPath((Join-Path $Root $p))}};if(@($catalog.subscriptions).Count){return ([string]$catalog.subscriptions[0].url).Trim()};return ''}
function Get-ActiveNodePath{$catalog=Get-SubscriptionCatalog;$active=Get-ActiveSubscription $catalog;if($active -and $active.path){$p=[string]$active.path;if([IO.Path]::IsPathRooted($p)){return $p};return (Join-Path $Root $p)};$source=Get-SourceValue;if($source -match '^https?://'){$null=Set-SubscriptionCachePath $source;return $script:CacheFile};return $Nodes}
function Get-YamlTopLevelBlocks([string]$Yaml){$lines=@($Yaml -split "`r?`n");$blocks=@{};for($i=0;$i -lt $lines.Length;$i++){if($lines[$i] -match '^(?<key>[A-Za-z0-9_-]+)\s*:(?<inline>.*)$'){$key=[string]$Matches.key;$start=$i;$end=$i+1;while($end -lt $lines.Length -and ($lines[$end] -match '^\s' -or $lines[$end] -match '^\s*(#|$)')){$end++};$body=@();if($end -gt ($start+1)){$body=@($lines[($start+1)..($end-1)])};$blocks[$key]=[pscustomobject]@{Key=$key;Header=$lines[$start];Body=$body;Start=$start;End=$end}}};return $blocks}
function Get-YamlBlockItems($Block){if(!$Block){return @()};$inline=[regex]::Replace([string]$Block.Header,'^[^:]+:\s*','').Trim();if($inline -match '^(?:\[\s*\]|\{\s*\})?(?:\s*#.*)?$'){$data=@($Block.Body|Where-Object{$_ -match '^\s+(?:-\s+|[A-Za-z0-9_-]+\s*:)' });if(!$data.Count){return @()};return @($Block.Body)};if($inline){throw ('merge.yaml 中的 {0} 必须使用多行 YAML 格式。' -f $Block.Key)};$data=@($Block.Body|Where-Object{$_ -match '^\s+(?:-\s+|[A-Za-z0-9_-]+\s*:)' });if(!$data.Count){return @()};return @($Block.Body)}
function Merge-YamlTopLevelSection([string]$Yaml,[string]$Target,[string[]]$Items,[switch]$Prepend){if(!$Items -or !$Items.Count){return $Yaml};$lines=[Collections.Generic.List[string]]::new();foreach($line in ($Yaml -split "`r?`n")){$lines.Add($line)};$start=-1;for($i=0;$i -lt $lines.Count;$i++){if($lines[$i] -match ('^'+[regex]::Escape($Target)+'\s*:')){$start=$i;break}};if($start -lt 0){if($lines.Count -and $lines[$lines.Count-1] -ne ''){$lines.Add('')};$lines.Add(('{0}:' -f $Target));$lines.AddRange([string[]]$Items);return ($lines -join [Environment]::NewLine)};$header=$lines[$start];if($header -match '^\S+\s*:\s*(?:\[\s*\]|\{\s*\})\s*(?:#.*)?$'){$lines[$start]=('{0}:' -f $Target)}elseif($header -match '^\S+\s*:\s*\S') {throw ('现有配置的 {0} 段不是可合并的多行格式。' -f $Target)};$end=$start+1;while($end -lt $lines.Count -and ($lines[$end] -match '^\s' -or $lines[$end] -match '^\s*(#|$)')){$end++};$insertAt=if($Prepend){$start+1}else{$end};$lines.InsertRange($insertAt,[string[]]$Items);return ($lines -join [Environment]::NewLine)}
function Set-YamlTopLevelSection([string]$Yaml,$Block){$lines=[Collections.Generic.List[string]]::new();foreach($line in ($Yaml -split "`r?`n")){$lines.Add($line)};$start=-1;for($i=0;$i -lt $lines.Count;$i++){if($lines[$i] -match ('^'+[regex]::Escape([string]$Block.Key)+'\s*:')){$start=$i;break}};$replacement=@($Block.Header)+@($Block.Body);if($start -lt 0){if($lines.Count -and $lines[$lines.Count-1] -ne ''){$lines.Add('')};$lines.AddRange([string[]]$replacement);return ($lines -join [Environment]::NewLine)};$end=$start+1;while($end -lt $lines.Count -and ($lines[$end] -match '^\s' -or $lines[$end] -match '^\s*(#|$)')){$end++};$lines.RemoveRange($start,$end-$start);$lines.InsertRange($start,[string[]]$replacement);return ($lines -join [Environment]::NewLine)}
function Invoke-MergeOverride([string]$Yaml,[string]$MergePath){if(!(Test-Path -LiteralPath $MergePath -PathType Leaf)){return $Yaml};$merge=[IO.File]::ReadAllText($MergePath,[Text.Encoding]::UTF8);$blocks=Get-YamlTopLevelBlocks $merge;$operations=@('prepend-rules','prepend-rule-providers','prepend-proxies','prepend-proxy-providers','prepend-proxy-groups','append-rules','append-rule-providers','append-proxies','append-proxy-providers','append-proxy-groups');foreach($operation in $operations){$block=$blocks[$operation];if(!$block){continue};$items=Get-YamlBlockItems $block;if(!$items.Count){continue};$prepend=$operation.StartsWith('prepend-');$target=$operation.Substring($operation.IndexOf('-')+1);$Yaml=Merge-YamlTopLevelSection $Yaml $target $items -Prepend:$prepend};$protected=@('rules','proxies','proxy-groups','proxy-providers','tun','external-controller','external-controller-tls','external-controller-pipe','external-doh-server','secret','allow-lan','bind-address','port','mixed-port','socks-port','redir-port','tproxy-port','mode');foreach($key in $blocks.Keys){if($key -in $operations){continue};if($key -in $protected){throw ('merge.yaml 不能直接覆写由工具管理的 {0} 段；请使用 prepend/append 规则、代理或代理组。' -f $key)};$Yaml=Set-YamlTopLevelSection $Yaml $blocks[$key]};return $Yaml}
function Get-PrimaryProxyGroupName([string]$Yaml){$blocks=Get-YamlTopLevelBlocks $Yaml;$block=$blocks['proxy-groups'];if(!$block){return 'PROXY'};$text=@($block.Body) -join [Environment]::NewLine;$matches=[regex]::Matches($text,'(?ms)^\s*-\s*name:\s*(?<name>[^\r\n#]+)(?<body>.*?)(?=^\s*-\s*name:|\z)');foreach($match in $matches){$body=[string]$match.Groups['body'].Value;if($body -match '(?m)^\s+use\s*:\s*(?:subscription\s*(?:#.*)?$|\r?\n\s+-\s*subscription\s*(?:#.*)?$)'){$name=$match.Groups['name'].Value.Trim();if($name.StartsWith('"')){try{$name=[string](ConvertFrom-Json -InputObject $name)}catch{$name=$name.Trim('"')}}elseif($name.StartsWith("'")){$name=$name.Substring(1,$name.Length-2).Replace("''","'")};if($name){return $name}}};foreach($match in $matches){$name=$match.Groups['name'].Value.Trim();if($name -eq 'PROXY'){return $name}};return 'PROXY'}
function Normalize-ProxyAliases([string]$Yaml,[string]$ProxyGroupName){if(!$ProxyGroupName){$ProxyGroupName='PROXY'};$lines=@($Yaml -split "`r?`n");$section='';for($i=0;$i -lt $lines.Length;$i++){if($lines[$i] -match '^(?<key>[A-Za-z0-9_-]+)\s*:'){$section=$Matches.key;continue};if($section -eq 'rules' -and $lines[$i] -match '^\s+-\s*'){$lines[$i]=[regex]::Replace($lines[$i],'(?i)(?<=,)proxy(?=,|["'']?\s*(?:#.*)?$)',[System.Text.RegularExpressions.MatchEvaluator]{param($m)$ProxyGroupName})}elseif($section -eq 'proxy-groups' -and $lines[$i] -match '^(?<prefix>\s*-\s*)(?<quote>["'']?)(?i:proxy)\k<quote>(?<suffix>\s*(?:#.*)?)$'){$lines[$i]=$Matches.prefix+$Matches.quote+$ProxyGroupName+$Matches.quote+$Matches.suffix}elseif($section -eq 'dns' -and $lines[$i] -match '(?i)#proxy(?=["'']?\s*(?:#.*)?$)'){$lines[$i]=[regex]::Replace($lines[$i],'(?i)#proxy(?=["'']?\s*(?:#.*)?$)','#'+$ProxyGroupName)}};return ($lines -join [Environment]::NewLine)}
function Ensure-SubscriptionDnsBootstrap([string]$Yaml,[string]$Source){if($Source -notmatch '^https?://'){return $Yaml};try{$hostName=([uri]$Source).IdnHost.ToLowerInvariant()}catch{return $Yaml};if(!$hostName -or $hostName -match '^[0-9.]+$' -or $hostName.Contains(':')){return $Yaml};$lines=[Collections.Generic.List[string]]::new();foreach($line in ($Yaml -split "`r?`n")){$lines.Add($line)};$dnsStart=-1;for($i=0;$i -lt $lines.Count;$i++){if($lines[$i] -match '^dns\s*:'){$dnsStart=$i;break}};if($dnsStart -lt 0){return $Yaml};$dnsEnd=$dnsStart+1;while($dnsEnd -lt $lines.Count -and ($lines[$dnsEnd] -match '^\s' -or $lines[$dnsEnd] -match '^\s*(#|$)')){$dnsEnd++};$policyStart=-1;for($i=$dnsStart+1;$i -lt $dnsEnd;$i++){if($lines[$i] -match '^\s{2}nameserver-policy\s*:'){$policyStart=$i;break}};$entryPattern='(?i)^\s{4}["'']?'+[regex]::Escape($hostName)+'["'']?\s*:';if($policyStart -ge 0){for($i=$policyStart+1;$i -lt $dnsEnd;$i++){if($lines[$i] -match $entryPattern){return $Yaml}};$insert=@(('    ''{0}'':' -f $hostName),'      - system');$lines.InsertRange($policyStart+1,[string[]]$insert)}else{$insert=@('  nameserver-policy:',('    ''{0}'':' -f $hostName),'      - system');$lines.InsertRange($dnsEnd,[string[]]$insert)};return ($lines -join [Environment]::NewLine)}
function Add-SubscriptionMainProxyConfig([string]$Yaml,[string]$Source){if($Source -notmatch '^https?://'){return $Yaml};try{$hostName=([uri]$Source).IdnHost.ToLowerInvariant()}catch{return $Yaml};if(!$hostName -or $hostName -match '^[0-9.]+$' -or $hostName.Contains(':')){return $Yaml};$proxyGroup=Get-PrimaryProxyGroupName $Yaml;if(!$proxyGroup){$proxyGroup='PROXY'};$rule=('  - DOMAIN,{0},{1}' -f $hostName,$proxyGroup);if($Yaml -notmatch ('(?im)^\s*-\s*DOMAIN\s*,\s*'+[regex]::Escape($hostName)+'\s*,')){$Yaml=[regex]::Replace($Yaml,'(?m)^rules\s*:\s*$',('rules:'+ [Environment]::NewLine+$rule),1)};$port=Get-FreeTcpPort;$script:BuildMainProxyPort=$port;if($Yaml -match '(?m)^mixed-port\s*:'){$Yaml=[regex]::Replace($Yaml,'(?m)^mixed-port\s*:.*$','mixed-port: '+$port,1)}else{$Yaml=[regex]::Replace($Yaml,'(?m)^mode\s*:',('mixed-port: '+$port+[Environment]::NewLine+'mode:'),1)};if($Yaml -match '(?m)^allow-lan\s*:'){$Yaml=[regex]::Replace($Yaml,'(?m)^allow-lan\s*:.*$','allow-lan: false',1)}else{$Yaml='allow-lan: false'+[Environment]::NewLine+$Yaml};if($Yaml -match '(?m)^bind-address\s*:'){$Yaml=[regex]::Replace($Yaml,'(?m)^bind-address\s*:.*$','bind-address: 127.0.0.1',1)}else{$Yaml=[regex]::Replace($Yaml,'(?m)^mode\s*:',('bind-address: 127.0.0.1'+[Environment]::NewLine+'mode:'),1)};return $Yaml}
function Apply-PortableOverrides([string]$Yaml,$Profile,[string]$Source){$mergePath=Join-Path $Root 'config\merge.yaml';$Yaml=Invoke-MergeOverride $Yaml $mergePath;$proxyGroup=Get-PrimaryProxyGroupName $Yaml;$scriptPath=Join-Path $Root 'config\override.ps1';if(Test-Path -LiteralPath $scriptPath -PathType Leaf){try{$sourceText=[IO.File]::ReadAllText($scriptPath,[Text.Encoding]::UTF8);if($sourceText.Trim()){if($sourceText -match '(?m)^\s*function\s+main\s*\(\s*config\s*,' -or $sourceText -match '\btypeof\s+config\b|\bmodule\.exports\b|=>|!=='){throw '检测到 Clash Verge JavaScript 覆写脚本；config\override.ps1 仅支持 PowerShell 覆写。请将规则写入 config\merge.yaml，或改写为 PowerShell 脚本。'};$overrideBlock=[scriptblock]::Create($sourceText);$result=@(& $overrideBlock -ConfigYaml $Yaml -ProxyGroupName $proxyGroup -SubscriptionName ([string]$Profile.name));if($result.Count -ne 1 -or $result[0] -isnot [string]){throw '覆写脚本必须返回且只返回一段配置文本。'};$Yaml=[string]$result[0]}}catch{throw ('覆写脚本执行失败：{0}' -f $_.Exception.Message)}};$proxyGroup=Get-PrimaryProxyGroupName $Yaml;$Yaml=Normalize-ProxyAliases $Yaml $proxyGroup;$Yaml=Ensure-SubscriptionDnsBootstrap $Yaml $Source;return $Yaml}
 function Get-NonNodeNamePattern{$p=@('^\s*(?:(?:套餐\s*)?(?:expires?|expiration|expiry|expire\s*date|reset(?:\s*time)?|traffic(?:\s*(?:stats|usage|remaining|used|total))?|used(?:\s*(?:traffic|data))?|total(?:\s*(?:traffic|data))?|remaining|到期(?:时间)?|过期(?:时间)?|重置(?:时间)?|剩余(?:流量)?|总(?:流量|共)|已用(?:流量)?|流量(?:统计|使用|剩余|重置|到期)?))(?:\s*(?:[:：=]|$)|\s*\d)','^\s*\d+\s*(?:天|days?|d)(?:\s*(?:后|以后|之后))?\s*(?:重置|到期|过期|reset|expire|expiration|expiry)','^\s*(?:剩余|还剩|剩下|还有)\s*\d+\s*(?:天|days?|d)\s*(?:后\s*)?(?:重置|到期|过期|reset|expire|expiration|expiry)','^\s*(?:距离\s*)?(?:下次|下一次)?(?:重置(?:时间)?|到期(?:时间)?|过期(?:时间)?|reset(?:\s*time)?|expire|expiration|expiry)\s*(?:倒计时|剩余|还剩|剩下|还有|in)?\s*[:：=]?\s*\d+\s*(?:天|days?|d)','^\s*(?:超时.*(?:重新导入|重新获取|重试)|请.*(?:仔细)?(?:阅读|查看).*(?:文档|教程|说明))');return '(?i)(?:'+($p -join '|')+')'}
 function ConvertFrom-EncodedNodeName([string]$Name){if([string]::IsNullOrEmpty($Name)){return $Name};$hash=$Name.LastIndexOf('#');if($hash -ge 0 -and $hash -lt ($Name.Length-1)){$prefix=$Name.Substring(0,$hash+1);$fragment=$Name.Substring($hash+1)}else{$prefix='';$fragment=$Name};try{if($fragment -match '%[0-9A-Fa-f]{2}'){$fragment=[uri]::UnescapeDataString($fragment)};if($fragment -match '[\u3400-\u9fff]' -and $fragment.Contains('+')){$fragment=$fragment.Replace('+',' ')};return $prefix+$fragment}catch{return $Name}}
function Add-SubscriptionDirectListener([string]$Yaml) {
 $port=Get-FreeTcpPort
 while($port -eq $script:BuildMainProxyPort){$port=Get-FreeTcpPort}
 $listener=@(
  '  - name: lighttunnel-subscription-direct'
  '    type: http'
  '    listen: 127.0.0.1'
  "    port: $port"
  '    proxy: DIRECT'
 )
 return (Merge-YamlTopLevelSection $Yaml 'listeners' $listener)
}
function Save-SubscriptionListenerPorts([string]$Yaml) {
 $proxyPort=[regex]::Match($Yaml,'(?m)^mixed-port\s*:[ \t]*(\d+)')
 $directPort=[regex]::Match($Yaml,'(?m)^  - name: lighttunnel-subscription-direct\r?\n    type: http\r?\n    listen: 127\.0\.0\.1\r?\n    port: (\d+)')
 foreach($entry in @(@{Path=$MainProxyPortFile;Match=$proxyPort},@{Path=$MainDirectPortFile;Match=$directPort})){
  if($entry.Match.Success){[IO.File]::WriteAllText($entry.Path,$entry.Match.Groups[1].Value,[Text.Encoding]::ASCII)}
  else{Remove-Item -LiteralPath $entry.Path -Force -ErrorAction SilentlyContinue}
 }
}
function Get-SubscriptionDirectProxyUrl {
 if(!(Test-Path -LiteralPath $MainDirectPortFile -PathType Leaf)){return ''}
 try{
  $port=[int][IO.File]::ReadAllText($MainDirectPortFile).Trim()
  if($port -ge 1 -and $port -le 65535 -and (Test-MihomoApi)){return ('http://127.0.0.1:{0}' -f $port)}
 }catch [System.OperationCanceledException]{throw}catch [System.Management.Automation.PipelineStoppedException]{throw}catch{}
 return ''
}
function Build-RuntimeConfig([switch]$UseLocalNodes){
 $script:BuildMainProxyPort=0
 if(!(Test-Path $ConfigTemplate)){throw 'Missing config\config.yaml template.'};$profile=if($script:ConfigProfileOverride){$script:ConfigProfileOverride}else{Get-ActiveSubscription};$source=if($script:ConfigProfileOverride -and $profile.path){$rel=[string]$profile.path;if([IO.Path]::IsPathRooted($rel)){$rel}else{[IO.Path]::GetFullPath((Join-Path $Root $rel))}}else{Get-SourceValue}
  $exclude=Get-NonNodeNamePattern;$excludeJson=ConvertTo-Json -InputObject $exclude -Compress
 if($source -match '^https?://' -and !$UseLocalNodes){$cachePath=Set-SubscriptionCachePath $source;$provider=@('    type: file',('    path: {0}' -f (ConvertTo-Json -InputObject $cachePath -Compress)),"    exclude-filter: $excludeJson",'    health-check:','      enable: false') -join "`n"}
  else{$localPath=if($profile -and $profile.path){$rel=[string]$profile.path;$full=if([IO.Path]::IsPathRooted($rel)){[IO.Path]::GetFullPath($rel)}else{[IO.Path]::GetFullPath((Join-Path $Root $rel))};$prefix=$Root.TrimEnd('\')+'\';if(!$full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw '本地订阅文件必须放在便携项目目录内。'};$full}else{$Nodes};$localPathYaml=ConvertTo-Json -InputObject $localPath -Compress;$provider=@('    type: file',('    path: {0}' -f $localPathYaml),"    exclude-filter: $excludeJson",'    health-check:','      enable: false') -join "`n"}
 $yaml=[IO.File]::ReadAllText($ConfigTemplate,[Text.Encoding]::UTF8);$marker='    # @SUBSCRIPTION_PROVIDER@';if(!$yaml.Contains($marker)){throw 'Subscription provider marker is missing from config\config.yaml.'}
 $yaml=$yaml.Replace($marker,$provider);$dnsMarker='    # @SUBSCRIPTION_DNS_BOOTSTRAP@';if(!$yaml.Contains($dnsMarker)){throw 'Subscription DNS bootstrap marker is missing from config\config.yaml.'}
 $bootstrap='';if($source -match '^https?://'){try{$uri=[uri]$source;$hostName=$uri.IdnHost.ToLowerInvariant();if($hostName -and $hostName -notmatch '^[0-9.]+$' -and $hostName -notmatch ':'){$bootstrap=@("    '$hostName':",'      - system') -join "`n"}}catch{}}
 $yaml=$yaml.Replace($dnsMarker,$bootstrap);$yaml=Apply-PortableOverrides $yaml $profile $source
 if($source -match '^https?://'){
  if(!$UseLocalNodes){$yaml=Add-SubscriptionMainProxyConfig $yaml $source}
  $yaml=Add-SubscriptionDirectListener $yaml
 }
 [IO.Directory]::CreateDirectory((Join-Path $Root 'runtime'))|Out-Null;[IO.File]::WriteAllText($Config,$yaml,[Text.UTF8Encoding]::new($false));return $source
}
function Invoke-ControllerRequest([string]$Base,[string]$Path,[string]$Method,[int]$TimeoutSeconds,$Body=$null){
 if(!$script:ControllerClient){
  Add-Type -AssemblyName System.Net.Http
  $handler=[Net.Http.HttpClientHandler]::new()
  $handler.UseProxy=$false
  $handler.AllowAutoRedirect=$false
  $script:ControllerClient=[Net.Http.HttpClient]::new($handler)
 }
 $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method),($Base+$Path))
 $cancel=[Threading.CancellationTokenSource]::new()
 $response=$null
 try{
  if($null -ne $Body){
   $json=ConvertTo-Json -InputObject $Body -Depth 12 -Compress
   $request.Content=[Net.Http.StringContent]::new($json,[Text.Encoding]::UTF8,'application/json')
  }
  $cancel.CancelAfter([int](1000*[Math]::Max(1,$TimeoutSeconds)))
  $pending=$script:ControllerClient.SendAsync($request,$cancel.Token)
  while(!$pending.IsCompleted -and !([IAsyncResult]$pending).AsyncWaitHandle.WaitOne(85)){
   if($cancel.IsCancellationRequested){throw 'Mihomo API 请求超时。'}
   if($script:ProgressLineActive){Pulse-OperationProgress}
  }
  if($pending.IsCanceled){throw 'Mihomo API 请求超时。'}
  $response=$pending.GetAwaiter().GetResult()
  $null=$response.EnsureSuccessStatusCode()
  if($Method -ne 'GET'){return $true}
  $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
  ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString($bytes))
 }finally{
  $cancel.Cancel();$cancel.Dispose()
  if($response){$response.Dispose()}
  $request.Dispose()
 }
}
function Get-Api([string]$path,[int]$TimeoutSeconds=5){
 if($path -eq '/version'){
  # Avoid Windows TCP refusal retries while the controller is offline.
  $probe=[Net.Sockets.TcpClient]::new()
  try{
   $connect=$probe.BeginConnect([Net.IPAddress]::Loopback,([uri]$Api).Port,$null,$null)
   if(!$connect.AsyncWaitHandle.WaitOne(80)){throw 'timeout'}
   $probe.EndConnect($connect)
  }catch{throw 'Mihomo 未启动，请先运行 px start。'}finally{$probe.Dispose()}
 }
 try{Invoke-ControllerRequest $Api $path GET $TimeoutSeconds}
 catch [OperationCanceledException]{throw}
 catch{if($_.Exception.Message -like '*请求超时*'){throw};throw 'Mihomo 未启动，请先运行 px start。'}
}
function Set-Api([string]$path,[string]$method,$body,[int]$TimeoutSeconds=15){
 $null=Invoke-ControllerRequest $Api $path $method $TimeoutSeconds $body
}
function Wait-CoreController($Process){
 $watch=[Diagnostics.Stopwatch]::StartNew()
 while(!$Process.HasExited -and $watch.ElapsedMilliseconds -lt 15000){
  try{if((Get-Api '/version' 1).version){return $true}}catch [OperationCanceledException]{throw}catch{}
  Wait-WithProgress 150 75
 }
 return $false
}

function Get-InfoField($info,[string[]]$names){if($null -eq $info){return $null};foreach($property in $info.PSObject.Properties){if($names -contains $property.Name -and $null -ne $property.Value -and [string]$property.Value -ne ''){return $property.Value}};return $null}
function Format-QuotaBytes($value){if($null -eq $value){return '未提供'};try{$number=[double]$value}catch{return '未提供'};if($number -lt 0){return '未提供'};$units=@('B','KB','MB','GB','TB','PB');$i=0;while($number -ge 1024 -and $i -lt ($units.Count-1)){$number=$number/1024;$i++};if($i -eq 0){return ('{0:N0} {1}' -f $number,$units[$i])};return ('{0:N2} {1}' -f $number,$units[$i])}
function Format-QuotaDate($value){if($null -eq $value -or [string]$value -eq ''){return $null};try{if($value -is [datetime]){return $value.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')};$text=([string]$value).Trim();if($text -match '^\d+(?:\.\d+)?$'){$number=[double]::Parse($text,[Globalization.CultureInfo]::InvariantCulture);if($number -le 0){return $null};if($number -gt 1000000000000){$number=$number/1000};return [DateTimeOffset]::FromUnixTimeSeconds([long][Math]::Floor($number)).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')};return [DateTimeOffset]::Parse($text,[Globalization.CultureInfo]::InvariantCulture).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};return $null}}
function Get-QuotaCachePath{$source=Get-SourceValue;$key=if($source){Get-SourceFingerprint $source}else{(Get-SubscriptionCatalog).activeId};if(!$key){return $null};$dir=Join-Path $Root 'runtime\subscription-info';[IO.Directory]::CreateDirectory($dir)|Out-Null;return (Join-Path $dir ($key+'.json'))}
function Save-QuotaSnapshot($info,$providerUpdated){$upload=Get-InfoField $info @('Upload','upload');$download=Get-InfoField $info @('Download','download');$total=Get-InfoField $info @('Total','total');$expire=Get-InfoField $info @('Expire','expire','Expires','expires');$reset=Get-InfoField $info @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset');$meaningful=$false;foreach($v in @($upload,$download,$total,$expire,$reset)){if($null -ne $v -and [string]$v -ne '' -and ([string]$v -ne '0' -or ($v -eq $expire))){$meaningful=$true}};if(!$meaningful){return $false};$stamp=[datetime]::UtcNow.ToString('o');$snapshot=[pscustomobject]@{Upload=$upload;Download=$download;Total=$total;Expire=$expire;Reset=$reset;ProviderUpdatedAt=$providerUpdated;CapturedAt=$stamp};$path=Get-QuotaCachePath;if($path){[IO.Directory]::CreateDirectory((Split-Path -Parent $path))|Out-Null;[IO.File]::WriteAllText($path,(ConvertTo-Json -InputObject $snapshot -Compress),[Text.UTF8Encoding]::new($false))};try{$catalog=Get-SubscriptionCatalog;$profile=Get-ActiveSubscription $catalog;if($profile){Set-ObjectValue $profile 'quotaInfo' $snapshot;Set-ObjectValue $profile 'infoUpdatedAt' $stamp;Set-ObjectValue $profile 'lastSuccess' $stamp;Set-ObjectValue $profile 'lastError' '';Save-SubscriptionCatalog $catalog}}catch{};return $true}
function Invoke-MainCoreSubscriptionUpdate($profile,[int]$TimeoutSeconds,[string]$ProgressLabel,[switch]$KeepProgress){$result=[pscustomobject]@{Eligible=$false;Success=$false};if(!$profile -or [string]$profile.url -notmatch '^https?://'){return $result};$port=0;try{if(Test-Path -LiteralPath $MainProxyPortFile){$port=[int]([IO.File]::ReadAllText($MainProxyPortFile).Trim())}}catch{};if($port -lt 1 -or $port -gt 65535 -or (Get-CurrentMode) -ne 'rule'){return $result};try{$liveProvider=Get-Api '/providers/proxies/subscription' 3;if([string]$liveProvider.vehicleType -ne 'File'){return $result}}catch{return $result};$result.Eligible=$true;$url=[string]$profile.url;$updateId=[guid]::NewGuid().ToString('N');$temp=$CacheFile+'.main-proxy-download-'+$updateId;$backup=$CacheFile+'.main-proxy-backup-'+$updateId;$restoreTemp=$CacheFile+'.main-proxy-restore-'+$updateId;$hadCache=Test-Path -LiteralPath $CacheFile;$backupReady=$false;$preserveBackup=$false
 try{
  $ua='mihomo';try{$version=[string](Get-Api '/version' 2).version;if($version -match '(\d+\.\d+(?:\.\d+)*)'){$ua='mihomo/'+$Matches[1]}}catch{}
  $task={param($requestUrl,$proxyUrl,$outputPath,$timeoutSec,$userAgent)[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;$request=[Net.HttpWebRequest]::Create($requestUrl);$request.Method='GET';$request.Proxy=[Net.WebProxy]::new($proxyUrl);$request.UserAgent=$userAgent;$request.Accept='*/*';$request.Timeout=[Math]::Max(1,$timeoutSec)*1000;$request.ReadWriteTimeout=[Math]::Max(1,$timeoutSec)*1000;$request.AllowAutoRedirect=$true;$response=$null;$inputStream=$null;$outputStream=$null;try{$response=$request.GetResponse();$inputStream=$response.GetResponseStream();$outputStream=[IO.File]::Open($outputPath,[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::None);$inputStream.CopyTo($outputStream);$outputStream.Flush();return [pscustomobject]@{Length=(Get-Item -LiteralPath $outputPath).Length;UserInfo=[string]$response.Headers['subscription-userinfo']}}finally{if($outputStream){$outputStream.Dispose()};if($inputStream){$inputStream.Dispose()};if($response){$response.Dispose()}}}
  $download=Invoke-BackgroundWithProgress $task $ProgressLabel @($url,('http://127.0.0.1:{0}' -f $port),$temp,$TimeoutSeconds,$ua) -KeepProgress:$KeepProgress;if(!$download -or [long]$download.Length -lt 128){throw '主 Mihomo 代理没有返回有效订阅数据。'};$metadata=$null;try{$metadata=Get-SubscriptionDocumentMetadata $temp ([DateTimeOffset]::Now)}catch{}
  if($hadCache){$originalLength=(Get-Item -LiteralPath $CacheFile).Length;Copy-Item -LiteralPath $CacheFile -Destination $backup -Force -ErrorAction Stop;if(!(Test-Path -LiteralPath $backup -PathType Leaf) -or (Get-Item -LiteralPath $backup).Length -ne $originalLength){throw '无法创建完整的订阅缓存备份，已保留原缓存。'};$backupReady=$true};Move-Item -LiteralPath $temp -Destination $CacheFile -Force -ErrorAction Stop
  Set-Api '/providers/proxies/subscription' 'PUT' $null $TimeoutSeconds;$provider=Get-Api '/providers/proxies/subscription' $TimeoutSeconds;if(@($provider.proxies).Count -eq 0){throw '主 Mihomo 未能加载更新后的订阅节点。'}
  $info=[ordered]@{};if($profile.quotaInfo){foreach($property in $profile.quotaInfo.PSObject.Properties){$info[$property.Name]=$property.Value}};if($download.UserInfo){foreach($match in [regex]::Matches([string]$download.UserInfo,'(?i)(upload|download|total|expire|reset)=([0-9]+)')){$info[$match.Groups[1].Value]=$match.Groups[2].Value}};$freshMetadata=($metadata -and ($metadata.Reset -or $metadata.Expire -or $metadata.Website -or $null -ne $metadata.Remaining));if($download.UserInfo -or $freshMetadata){$mergedInfo=Merge-SubscriptionDocumentMetadata ([pscustomobject]$info) $metadata;if($mergedInfo){$null=Save-QuotaSnapshot $mergedInfo ([datetime]::UtcNow.ToString('o'))}}
  $latest=Get-SubscriptionCatalog;$stored=@($latest.subscriptions|Where-Object{[string]$_.id -eq [string]$profile.id}|Select-Object -First 1);if($stored.Count){$stamp=[datetime]::UtcNow.ToString('o');Set-ObjectValue $stored[0] 'lastSuccess' $stamp;Set-ObjectValue $stored[0] 'lastError' '';Save-SubscriptionCatalog $latest}
  $script:MainSubscriptionProviderReloaded=$true;$result.Success=$true;return $result
 }catch{$wasCancelled=($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]);
  if($hadCache){
   if($backupReady -and (Test-Path -LiteralPath $backup)){try{Copy-Item -LiteralPath $backup -Destination $restoreTemp -Force -ErrorAction Stop;Move-Item -LiteralPath $restoreTemp -Destination $CacheFile -Force -ErrorAction Stop;Set-Api '/providers/proxies/subscription' 'PUT' $null 5}catch{$preserveBackup=$true}}
  }elseif(Test-Path -LiteralPath $CacheFile){Remove-Item -LiteralPath $CacheFile -Force -ErrorAction SilentlyContinue;try{Set-Api '/providers/proxies/subscription' 'PUT' $null 5}catch{}}
  if($wasCancelled){throw};return $result
 }finally{Remove-Item -LiteralPath $temp,$restoreTemp -Force -ErrorAction SilentlyContinue;if(!$preserveBackup){Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue}}
}
function Write-WebsiteLink([string]$Website){
 if([string]::IsNullOrWhiteSpace($Website)){Write-Host '官网地址：服务商未提供';return}
 $label=$Website.Trim();$uri=$null;$href=''
 if([uri]::TryCreate($label,[UriKind]::Absolute,[ref]$uri)){if($uri.Scheme -in @('http','https') -and $uri.Host){$href=$uri.AbsoluteUri}}
 elseif($label -match '^(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d+)?(?:/[^\s]*)?$'){$href='https://'+$label}
 $supportsLinks=(!$Host.UI.RawUI -or $env:WT_SESSION -or $env:TERM_PROGRAM -in @('vscode','WezTerm') -or $env:TERM -match '(?i)xterm|screen|tmux|ansi')
 Write-Host '官网地址：' -NoNewline
 if($href -and $supportsLinks -and ![Console]::IsOutputRedirected){$esc=[string][char]27;$open=$esc+']8;;'+$href+$esc+'\';$close=$esc+']8;;'+$esc+'\';[Console]::Write($open+$label+$close);[Console]::WriteLine()}else{Write-Host $label}
}
function Show-Quota{
 Clear-OperationProgress
 $profile=Get-ActiveSubscription;$name='当前订阅';if($profile -and $profile.name){$name=[string]$profile.name};$info=$null;$providerUpdated=$null;$cached=$false
 if($profile -and $profile.quotaInfo){$info=$profile.quotaInfo;$providerUpdated=if($profile.infoUpdatedAt){$profile.infoUpdatedAt}else{$profile.quotaInfo.ProviderUpdatedAt}}
 if(!$info){try{$path=Get-QuotaCachePath;if($path -and (Test-Path -LiteralPath $path)){$info=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path,[Text.Encoding]::UTF8));$providerUpdated=$info.ProviderUpdatedAt;$cached=$true}}catch{$info=$null}}
 $nodeMetadata=Get-ActiveSubscriptionNodeMetadata;$info=Add-NodeMetadataToInfo $info $nodeMetadata;$website=if($profile -and $profile.website){[string]$profile.website}else{[string](Get-InfoField $info @('Website','website','OfficialSite','officialSite','official_site','Site','site'))}
 Write-TitleText ("服务商信息：{0}" -f $name)
 Write-WebsiteLink $website
 if(!$info){Write-Host '流量用量：服务商未提供'}
 $upload=Get-InfoField $info @('Upload','upload');$download=Get-InfoField $info @('Download','download');$total=Get-InfoField $info @('Total','total');$expire=if($profile -and $profile.expireOverride){$profile.expireOverride}else{Get-InfoField $info @('Expire','expire','Expires','expires')};$reset=if($profile -and $profile.resetOverride){Get-EffectiveResetDate $profile $info}else{Get-InfoField $info @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset')}
  $hasTraffic=$false;foreach($v in @($upload,$download,$total)){if($null -ne $v -and [string]$v -ne ''){$hasTraffic=$true}};if($info -and $hasTraffic){Write-Host ("上传：{0}    下载：{1}" -f (Format-QuotaBytes $upload),(Format-QuotaBytes $download));try{$totalNumber=[double]$total;$uploadNumber=[double]$upload;$downloadNumber=[double]$download;if($totalNumber -gt 0){$uploadNumber=Get-QuotaBytesNumber $upload;$downloadNumber=Get-QuotaBytesNumber $download;if($null -ne $uploadNumber -and $null -ne $downloadNumber){$usedNumber=$uploadNumber+$downloadNumber;$remainingNumber=[Math]::Max([double]0,$totalNumber-$usedNumber);$units=@('B','KB','MB','GB','TB','PB');$unitIndex=0;$totalScaled=$totalNumber;$usedScaled=$usedNumber;while($totalScaled -ge 1024 -and $unitIndex -lt ($units.Count-1)){$totalScaled=$totalScaled/1024;$usedScaled=$usedScaled/1024;$unitIndex++};$remainingText=if($remainingNumber -le 0){'已用尽'}else{'剩 '+(Format-QuotaBytes $remainingNumber)};Write-Host ("总流量：{0:N2} {2} / {1:N2} {2}（{3}）" -f $usedScaled,$totalScaled,$units[$unitIndex],$remainingText)}else{Write-Host ("总流量：{0}" -f (Format-QuotaBytes $totalNumber))}}else{Write-Host '总流量/剩余：服务商未提供总量或为不限量套餐'}}catch{Write-Host '总流量/剩余：服务商未提供有效数据'}}elseif($info){$remainingValue=Get-InfoField $info @('Remaining','remaining','TrafficRemaining','traffic_remaining');$remainingNumber=Get-QuotaBytesNumber $remainingValue;if($null -ne $remainingNumber){$remainingText=if($remainingNumber -le 0){'已用尽'}else{Format-QuotaBytes $remainingNumber};Write-Host ('剩余流量：{0}' -f $remainingText)}else{Write-Host '流量用量：服务商未提供'}}
 $subscriptionStatus=Get-SubscriptionStatusParts $profile $info;$resetDate=Format-QuotaDate $subscriptionStatus.Reset;$expireDate=Format-QuotaDate $expire;$expireDisplay=if($subscriptionStatus.Permanent){'永不到期'}elseif($expireDate){$expireDate}elseif($null -eq $expire -or [string]$expire -eq ''){'服务商未提供'}else{'日期格式无法识别'};if(!$subscriptionStatus.Permanent){$resetDisplay=if($resetDate){$resetDate+(Get-RemainingDaySuffix $subscriptionStatus.Reset)}else{'服务商未提供'};Write-Host ("重置时间：{0}" -f $resetDisplay)};$expireDisplaySuffix=if(!$subscriptionStatus.Permanent -and $expireDate){$expireDate+(Get-RemainingDaySuffix $expire)}else{$expireDisplay};Write-Host ("到期时间：{0}" -f $expireDisplaySuffix)
 if($cached){$captured=Format-QuotaDate $info.CapturedAt;if(!$captured){$captured=[string]$info.CapturedAt};Write-Host ("信息更新时间：{0}（本地缓存）" -f $captured) -ForegroundColor DarkGray}elseif($providerUpdated){$updated=Format-QuotaDate $providerUpdated;if($updated){Write-Host ("订阅信息更新时间：{0}" -f $updated) -ForegroundColor DarkGray}}
}
function Get-LogLevels([string]$value){
 if([string]::IsNullOrWhiteSpace($value)){return @()}
 $valid=@('debug','info','warning','error');$levels=[Collections.Generic.List[string]]::new()
 foreach($part in $value.Split(',')){$level=$part.Trim().ToLowerInvariant();if(!$level -or $level -notin $valid){throw '日志等级无效。可用等级：debug, info, warning, error。多个等级用逗号分隔。'};if(!$levels.Contains($level)){$levels.Add($level)}}
 return $levels.ToArray()
}
function Get-LogsInputState([ConsoleKeyInfo]$key,[bool]$paused,[int]$scrollOffset,[int]$lineCount,[int]$height){
 $cancel=$false;$redraw=$false;$step=[Math]::Max(1,$height-3);$maxOffset=[Math]::Max(0,$lineCount-$step);$ctrl=(($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0)
 if($ctrl -and $key.Key -eq [ConsoleKey]::C){$cancel=$true}
 elseif($ctrl -and $key.Key -eq [ConsoleKey]::S){$paused=$true;$redraw=$true}
 elseif($ctrl -and $key.Key -eq [ConsoleKey]::Q){$paused=$false;$scrollOffset=0;$redraw=$true}
  else{switch($key.Key){([ConsoleKey]::UpArrow){$scrollOffset=[Math]::Min($maxOffset,$scrollOffset+1);$redraw=$true}([ConsoleKey]::DownArrow){$scrollOffset=[Math]::Max(0,$scrollOffset-1);$redraw=$true}([ConsoleKey]::PageUp){$scrollOffset=[Math]::Min($maxOffset,$scrollOffset+$step);$redraw=$true}([ConsoleKey]::PageDown){$scrollOffset=[Math]::Max(0,$scrollOffset-$step);$redraw=$true}([ConsoleKey]::Home){$scrollOffset=$maxOffset;$redraw=$true}([ConsoleKey]::End){$scrollOffset=0;$redraw=$true}}}
 return [pscustomobject]@{Cancel=$cancel;Paused=$paused;ScrollOffset=$scrollOffset;Redraw=$redraw}
}
function Limit-LogText([string]$Text,[int]$MaxCells){
 $builder=[Text.StringBuilder]::new();$cells=0;$index=0
 while($index -lt $Text.Length){$token=$Text[$index].ToString();$charWidth=if([int]$Text[$index] -gt 255){2}else{1};if([char]::IsHighSurrogate($Text[$index]) -and $index+1 -lt $Text.Length -and [char]::IsLowSurrogate($Text[$index+1])){$token=$Text.Substring($index,2);$charWidth=2;$index++};if($cells+$charWidth -gt $MaxCells){if($cells -lt $MaxCells){$null=$builder.Append('…')};break};$null=$builder.Append($token);$cells+=$charWidth;$index++}
 return $builder.ToString()
}
function Add-LogsRow([Text.StringBuilder]$Builder,[int]$row,[string]$text,[string]$color,[int]$width){$text=Limit-LogText $text ([Math]::Max(1,$width-1));$code=switch($color){'DarkCyan'{'36'}'Blue'{'94'}'DarkGray'{'90'}'Gray'{'37'}'Cyan'{'96'}'Yellow'{'93'}'Red'{'91'}default{'37'}};$esc=[char]27;$null=$Builder.Append(("{0}[{1};1H{0}[2K{0}[{2}m{3}{0}[0m" -f $esc,$row,$code,$text))}
function Get-LogsStatus([int]$lineCount,[int]$scrollOffset,[bool]$paused,[int]$visibleRows){$end=[Math]::Max(0,$lineCount-$scrollOffset);$first=[Math]::Max(1,$end-$visibleRows+1);$last=[Math]::Min($lineCount,$end);$view=if($lineCount){"第 {0}-{1} 条，共 {2} 条" -f $first,$last,$lineCount}else{'等待日志'};$mode=if($paused){'已暂停 | '}elseif($scrollOffset -gt 0){'查看历史 | '}else{''};return ("{0}{1} | ↑/↓ 滚动 PgUp/PgDn 翻页 Home/End 首尾 Ctrl+S 暂停 Ctrl+Q 恢复 Ctrl+C 返回" -f $mode,$view)}
function Write-LogsPage([System.Collections.Generic.List[object]]$lines,[int]$scrollOffset,[bool]$paused,[string]$filterLabel){
 $height=25;$width=120;try{$height=[Math]::Max(8,[Console]::WindowHeight);$width=[Math]::Max(40,[Console]::WindowWidth)}catch{}
 $visibleRows=[Math]::Max(1,$height-3);$maxOffset=[Math]::Max(0,$lines.Count-$visibleRows);$scrollOffset=[Math]::Min($scrollOffset,$maxOffset);$first=[Math]::Max(0,$lines.Count-$visibleRows-$scrollOffset);$last=[Math]::Min($lines.Count,$first+$visibleRows)
 $frame=[Text.StringBuilder]::new();Add-LogsRow $frame 1 '日志' Blue $width;Add-LogsRow $frame 2 ("等级：{0}" -f $filterLabel) DarkGray $width
 for($row=0;$row -lt $visibleRows;$row++){$lineIndex=$first+$row;if($lineIndex -lt $last){$line=$lines[$lineIndex];Add-LogsRow $frame (3+$row) ("[{0}] {1}" -f $line.Level,[string]$line.Text) ([string]$line.Color) $width}else{Add-LogsRow $frame (3+$row) '' Gray $width}}
 Add-LogsRow $frame $height (Get-LogsStatus $lines.Count $scrollOffset $paused $visibleRows) DarkGray $width;[Console]::Write($frame.ToString())
}
function Show-Logs([string]$filterText){
 $levels=@(Get-LogLevels $filterText);$null=Get-Api '/version'
 $wsUri=($Api -replace '^https://','wss://' -replace '^http://','ws://')+'/logs';$socket=[System.Net.WebSockets.ClientWebSocket]::new();$buffer=New-Object byte[] 8192;$message=New-Object Text.StringBuilder;$oldTreatControlC=[Console]::TreatControlCAsInput;$oldCursorVisible=$true;$lines=[Collections.Generic.List[object]]::new();$maxLines=5000;$scrollOffset=0;$paused=$false;$redraw=$true;$forceRedraw=$true;$lastRedraw=[datetime]::MinValue;$redrawInterval=200
 $filterLabel=if($levels.Count){$levels -join ','}else{'全部'}
 try{
   [Console]::TreatControlCAsInput=$true;try{$oldCursorVisible=[Console]::CursorVisible;[Console]::CursorVisible=$false}catch{};$socket.ConnectAsync([uri]$wsUri,[Threading.CancellationToken]::None).GetAwaiter().GetResult()
  while($socket.State -eq [System.Net.WebSockets.WebSocketState]::Open){
    if([Console]::KeyAvailable){$key=[Console]::ReadKey($true);$height=25;try{$height=[Math]::Max(8,[Console]::WindowHeight)}catch{};$inputState=Get-LogsInputState $key $paused $scrollOffset $lines.Count $height;$paused=$inputState.Paused;$scrollOffset=$inputState.ScrollOffset;if($inputState.Redraw){$redraw=$true;$forceRedraw=$true};if($inputState.Cancel){$socket.Abort();$script:LogsPageCancelled=$true;$script:InteractiveResult='日志查看已退出。';break}}
    if($redraw -and ($forceRedraw -or $lastRedraw -eq [datetime]::MinValue -or ([datetime]::UtcNow-$lastRedraw).TotalMilliseconds -ge $redrawInterval)){Write-LogsPage $lines $scrollOffset $paused $filterLabel;$redraw=$false;$forceRedraw=$false;$lastRedraw=[datetime]::UtcNow}
   $segment=[ArraySegment[byte]]::new($buffer);$receive=$socket.ReceiveAsync($segment,[Threading.CancellationToken]::None);$cancel=$false
   while(!$receive.IsCompleted){
     if([Console]::KeyAvailable){$key=[Console]::ReadKey($true);$height=25;try{$height=[Math]::Max(8,[Console]::WindowHeight)}catch{};$inputState=Get-LogsInputState $key $paused $scrollOffset $lines.Count $height;$paused=$inputState.Paused;$scrollOffset=$inputState.ScrollOffset;if($inputState.Redraw){$redraw=$true;$forceRedraw=$true};if($inputState.Cancel){$cancel=$true;break}}
     if($redraw -and ($forceRedraw -or $lastRedraw -eq [datetime]::MinValue -or ([datetime]::UtcNow-$lastRedraw).TotalMilliseconds -ge $redrawInterval)){Write-LogsPage $lines $scrollOffset $paused $filterLabel;$redraw=$false;$forceRedraw=$false;$lastRedraw=[datetime]::UtcNow}
    Start-Sleep -Milliseconds 40
   }
   if($cancel){$socket.Abort();$script:LogsPageCancelled=$true;$script:InteractiveResult='日志查看已退出。';break}
   $frame=$receive.GetAwaiter().GetResult();if($frame.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close){break}
   if($frame.Count -gt 0){$null=$message.Append([Text.Encoding]::UTF8.GetString($buffer,0,$frame.Count))};if(!$frame.EndOfMessage){continue}
   $raw=$message.ToString();$null=$message.Clear();if(!$raw){continue}
   try{$entry=ConvertFrom-Json -InputObject $raw;$level=([string]$entry.type).ToLowerInvariant();$payload=[string]$entry.payload;if(!$payload){$payload=$raw}}catch{$level='info';$payload=$raw}
   if($levels.Count -and $level -notin $levels){continue}
   $color=switch($level){'error'{'Red'}'warning'{'Yellow'}'debug'{'DarkGray'}'info'{'Gray'}default{'Gray'}};if($payload.Length -gt 4000){$payload=$payload.Substring(0,4000)+'… [截断]'}
    foreach($part in ($payload -split "`r?`n")){if($paused -or $scrollOffset -gt 0){$scrollOffset++};$lines.Add([pscustomobject]@{Level=$level;Text=$part;Color=$color});while($lines.Count -gt $maxLines){$lines.RemoveAt(0);if($scrollOffset -gt 0){$scrollOffset--}}}
    if(!$paused -and $scrollOffset -eq 0){$redraw=$true}
  }
  }catch [System.OperationCanceledException]{$script:InteractiveResult='日志查看已退出。'}finally{[Console]::TreatControlCAsInput=$oldTreatControlC;try{[Console]::CursorVisible=$oldCursorVisible}catch{};try{$socket.Dispose()}catch{}}
}

function Reload-ActiveConfiguration([string]$Stage='正在重载 Mihomo 配置'){
 if(!(Test-MihomoApi)){return $false};Set-OperationStage $Stage;$configPath=[IO.Path]::GetFullPath($Config);Set-Api '/configs?force=true' 'PUT' @{path=$configPath;payload=''} 20;Save-SubscriptionListenerPorts ([IO.File]::ReadAllText($configPath,[Text.Encoding]::UTF8))
 $records=@();$runtime=$null;for($i=0;$i -lt 40;$i++){try{$runtime=Get-Api '/configs' 3;$records=@(Get-NodeRecords);if($records.Count){break}}catch{};Wait-WithProgress 250}
 if(!$records.Count){throw 'Mihomo 重载配置后没有加载到可用节点。'};if(!$runtime.tun.enable){Set-Api '/configs' 'PATCH' @{tun=@{enable=$true}} 10;$tunReady=$false;for($i=0;$i -lt 20;$i++){try{$runtime=Get-Api '/configs' 2;if($runtime.tun.enable){$tunReady=$true;break}}catch{};Wait-WithProgress 250};if(!$tunReady){throw '配置已重载，但 TUN 未能恢复启用。'}}
 Apply-ModeToCore (Get-PreferredMode);Set-PreferredStartupNode $records;$script:GeoConfigReloaded=$true;return $true
}
function Get-ModeLabel([string]$Mode){switch($Mode.ToLowerInvariant()){'direct'{'直连'}'global'{'全局'}default{'规则'}}}
function Get-PreferredMode{if(Test-Path -LiteralPath $ModeFile){try{$data=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($ModeFile,[Text.Encoding]::UTF8));$mode=([string]$data.mode).ToLowerInvariant();if($mode -in @('direct','rule','global')){return $mode}}catch{}};return 'rule'}
function Save-PreferredMode([string]$Mode){[IO.Directory]::CreateDirectory((Split-Path -Parent $ModeFile))|Out-Null;[IO.File]::WriteAllText($ModeFile,(ConvertTo-Json -InputObject ([pscustomobject]@{mode=$Mode}) -Compress),[Text.UTF8Encoding]::new($false))}
function Apply-ModeToCore([string]$Mode){if($Mode -notin @('direct','rule','global')){throw '未知运行模式。'};Set-Api '/configs' 'PATCH' @{mode=$Mode};if($Mode -eq 'global'){$group=Get-Api '/proxies/GLOBAL';$available=@($group.all);if($available -notcontains 'PROXY'){throw 'GLOBAL 组中没有 PROXY 出口，无法启用全局代理。'};if([string]$group.now -ne 'PROXY'){Set-Api '/proxies/GLOBAL' 'PUT' @{name='PROXY'};$check=Get-Api '/proxies/GLOBAL';if([string]$check.now -ne 'PROXY'){throw '无法将 GLOBAL 组切换到 PROXY。'}}}}
function Set-ModeCommand([string]$Mode){$Mode=$Mode.ToLowerInvariant();if($Mode -notin @('direct','rule','global')){throw '无效的模式设置。'};$running=Test-MihomoApi;if($running){$previous='rule';try{$previous=([string](Get-Api '/configs').mode).ToLowerInvariant()}catch{};try{Apply-ModeToCore $Mode}catch{try{Apply-ModeToCore $previous}catch{};throw};Save-PreferredMode $Mode;Say-Success ('已切换到{0}模式。' -f (Get-ModeLabel $Mode))}else{Save-PreferredMode $Mode;Say-Success ('已设置为{0}模式；下次 start 时生效。' -f (Get-ModeLabel $Mode))}}
function Get-CurrentMode{if(Test-MihomoApi){try{$mode=([string](Get-Api '/configs').mode).ToLowerInvariant();if($mode -in @('direct','rule','global')){return $mode}}catch{}};return (Get-PreferredMode)}
function Get-ActiveSubscription($catalog){if(!$catalog){$catalog=Get-SubscriptionCatalog};$found=@($catalog.subscriptions|Where-Object{[string]$_.id -eq [string]$catalog.activeId}|Select-Object -First 1);if($found.Count){return $found[0]};return $null}
function Get-ActiveSubscriptionId{$c=Get-SubscriptionCatalog;$s=Get-ActiveSubscription $c;if($s){return [string]$s.id};return 'default'}
function Test-MihomoApi{try{$null=Get-Api '/version' 1;return $true}catch{return $false}}
function Test-ManagedMihomoProcess($Process){if(!$Process){return $false};try{$actual=[IO.Path]::GetFullPath([string]$Process.Path);$expected=[IO.Path]::GetFullPath($Core);return [string]::Equals($actual,$expected,[StringComparison]::OrdinalIgnoreCase)}catch{return $false}}
function Test-NonNodeEntry([string]$name){$plainName=[regex]::Replace($name,'^\s*(?:\uD83C[\uDDE6-\uDDFF]\uD83C[\uDDE6-\uDDFF]\s*)+','');$parts=@($plainName -split '[｜|]'|ForEach-Object{$_.Trim()});if(($parts.Count -gt 1 -and @($parts|Where-Object{$_ -match '(?i)^(官网|官网地址|官方网站|官方网址|官方|official|official\s+(?:website|site)|website)$'}).Count) -or $plainName -match '(?i)^(官网|官网地址|官方网站|官方网址|official(?:\s+(?:website|site))?|website)\s*[:：=]'){return $true};if($plainName -match '(?i)(?:无限\s*流量|unlimited\s*traffic)'){return $false};return ($plainName -match (Get-NonNodeNamePattern))}
function Get-RelativeServiceDate([string]$Name,[ValidateSet('reset','expire')][string]$Kind,$CapturedAt){
 $searchName=$Name
 if($Kind -eq 'reset'){$searchName=[regex]::Replace($searchName,'(?i)(每\s*\d+\s*(?:天|days?|d)\s*(?:重置|reset)?|(?:重置|reset)\s*周期\s*[:：=]?\s*\d+\s*(?:天|days?|d)|周期\s*[:：=]?\s*\d+\s*(?:天|days?|d)|every\s+\d+\s+days?)',' ')}
 $patterns=if($Kind -eq 'reset'){@('(?i)(?<days>\d+)\s*(?:天|days?|d)\s*(?:后|以后|之后)\s*(?:进行)?(?:重置|reset)','(?i)(?:剩余|还剩|剩下|还有)\s*(?<days>\d+)\s*(?:天|days?|d)\s*(?:后\s*)?(?:重置|reset)','(?i)(?:距离\s*)?(?:下次|下一次)?(?:重置(?:时间)?|reset(?:\s*time)?)\s*(?:(?:倒计时|剩余|还剩|剩下|还有|in)\s*)?[:：=]?\s*(?<days>\d+)\s*(?:天|days?|d)\s*(?:后|以后|之后)?','(?i)reset(?:\s*time)?\s+in\s+(?<days>\d+)\s+days?')}else{@('(?i)(?<days>\d+)\s*(?:天|days?|d)\s*(?:后|以后|之后)\s*(?:到期|过期|expire|expires?|expiration|expiry)','(?i)(?:剩余|还剩|剩下|还有)\s*(?<days>\d+)\s*(?:天|days?|d)\s*(?:后\s*)?(?:到期|过期|expire|expires?|expiration|expiry)','(?i)(?:距离\s*)?(?:到期(?:时间)?|过期(?:时间)?|expires?|expiration|expiry)\s*(?:(?:倒计时|剩余|还剩|剩下|还有|in)\s*)?[:：=]?\s*(?<days>\d+)\s*(?:天|days?|d)\s*(?:后|以后|之后)?','(?i)(?:expire|expires?|expiration|expiry)\s+in\s+(?<days>\d+)\s+days?')}
 foreach($pattern in $patterns){$match=[regex]::Match($searchName,$pattern);if($match.Success){$days=[int]$match.Groups['days'].Value;if($days -lt 0 -or $days -gt 36500){return $null};$anchor=Convert-QuotaDateTime $CapturedAt;if(!$anchor){$anchor=[DateTimeOffset]::Now};return $anchor.AddDays($days)}}
 if($Kind -eq 'expire' -and $searchName -match '(?i)(到期|过期|有效期|有效期限|expires?|expiration|expiry)' -and $searchName -match '(?i)(?:剩余|还剩|剩下|还有)\s*(?<days>\d+)\s*(?:天|days?|d)'){$days=[int]$Matches.days;if($days -le 36500){$anchor=Convert-QuotaDateTime $CapturedAt;if(!$anchor){$anchor=[DateTimeOffset]::Now};return $anchor.AddDays($days)}}
 return $null
}
 function Get-SubscriptionMetadataFromNames([string[]]$Names,$CapturedAt=$null){$website='';$reset=$null;$expire=$null;$remaining=$null;$resetWasRelative=$false;$datePattern='(?<date>\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}(?:日)?(?:[ T]\d{1,2}:\d{2}(?::\d{2})?)?)';foreach($raw in $Names){$name=ConvertFrom-EncodedNodeName ([string]$raw);if(!$name){continue};if($null -eq $remaining){$quotaMatch=[regex]::Match($name,'(?i)(?:剩余\s*(?:流量|traffic|data)?|(?:traffic|data)\s*remaining|remaining\s*(?:traffic|data)?)\s*[:：=]?\s*(?<amount>\d+(?:\.\d+)?)\s*(?<unit>B|KB|KIB|MB|MIB|GB|GIB|TB|TIB|PB|PIB)\b');if($quotaMatch.Success){$number=[double]::Parse($quotaMatch.Groups['amount'].Value,[Globalization.CultureInfo]::InvariantCulture);$unit=$quotaMatch.Groups['unit'].Value.ToUpperInvariant();$power=switch -Regex ($unit){'^(B)$'{0};'^(KB|KIB)$'{1};'^(MB|MIB)$'{2};'^(GB|GIB)$'{3};'^(TB|TIB)$'{4};default{5}};$remaining=$number*[Math]::Pow(1024,$power)}};if(!$website -and $name -match '(?i)官网|官方网站|官方网址|official|website'){$siteMatch=[regex]::Match($name,'(?i)(?:https?://)?(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}(?:/[^\s｜|，,]*)?');if($siteMatch.Success){$website=$siteMatch.Value.TrimEnd('.',',','，','|','｜')}};if(!$reset){$resetMatch=[regex]::Match($name,'(?i)(?:重置(?:时间)?|reset(?:\s*time)?)\s*[:：=]?\s*'+$datePattern);if($resetMatch.Success){$parsed=Convert-QuotaDateTime $resetMatch.Groups['date'].Value;if($parsed){$reset=$parsed.ToString('o')}};if(!$reset){$relative=Get-RelativeServiceDate $name 'reset' $CapturedAt;if($relative){$reset=$relative.ToString('o');$resetWasRelative=$true}}};if(!$expire){$expireMatch=[regex]::Match($name,'(?i)(?:到期(?:时间)?|过期(?:时间)?|expires?|expiration|expiry)\s*[:：=]?\s*'+$datePattern);if($expireMatch.Success){$parsed=Convert-QuotaDateTime $expireMatch.Groups['date'].Value;if($parsed){$expire=$parsed.ToString('o')}};if(!$expire){$relative=Get-RelativeServiceDate $name 'expire' $CapturedAt;if($relative){$expire=$relative.ToString('o')}}}};if($resetWasRelative -and $reset -and $expire){$resetDate=Convert-QuotaDateTime $reset;$expiryDate=Convert-QuotaDateTime $expire;if($resetDate -and $expiryDate -and $resetDate.Date -eq $expiryDate.Date){$reset=$expiryDate.ToString('o')}};return [pscustomobject]@{Website=$website;Reset=$reset;Expire=$expire;Remaining=$remaining}}
function Get-SubscriptionDocumentMetadata([string]$Path,$CapturedAt=$null){$names=New-Object 'System.Collections.Generic.List[string]';try{$section=Get-ProxySection $Path;$yaml=$section.Lines -join [Environment]::NewLine;$pattern='(?im)(?:^|[,{\s])name\s*:\s*("(?:[^"\\]|\\.)*"|''(?:[^'']|'''')*''|[^,}\r\n]+)';foreach($match in [regex]::Matches($yaml,$pattern)){$value=$match.Groups[1].Value.Trim().TrimEnd(',').Trim();if($value.StartsWith('"')){try{$value=[string](ConvertFrom-Json -InputObject $value)}catch{$value=$value.Trim('"')}}elseif($value.StartsWith("'")){$value=$value.Substring(1,$value.Length-2).Replace("''","'")};if($value){$names.Add($value)}}}catch{try{$text=[IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8);$decoded=ConvertFrom-Base64Text $text;if($decoded.Success){$text=$decoded.Text};foreach($line in ($text -split "`r?`n")){if($line -match '^\s*(?:ss|ssr|vmess|vless|trojan|hysteria2?|tuic|anytls)://'){ $hash=$line.LastIndexOf('#');if($hash -ge 0 -and $hash -lt ($line.Length-1)){$names.Add($line.Substring($hash+1))}}}}catch{}};if(!$names.Count){return [pscustomobject]@{Website='';Reset=$null;Expire=$null;Remaining=$null}};return Get-SubscriptionMetadataFromNames $names.ToArray() $CapturedAt}
function Merge-SubscriptionDocumentMetadata($Info,$Metadata){$fields=[ordered]@{};if($Info){foreach($property in $Info.PSObject.Properties){$fields[$property.Name]=$property.Value}};$current=[pscustomobject]$fields;$oldReset=Get-InfoField $current @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset');$oldExpire=Get-InfoField $current @('Expire','expire','Expires','expires');$metaReset=if($Metadata){$Metadata.Reset}else{$null};$metaExpire=if($Metadata){$Metadata.Expire}else{$null};$oldExpireDate=Convert-QuotaDateTime $oldExpire;$metaExpireDate=Convert-QuotaDateTime $metaExpire;if($metaExpire){if($oldExpireDate -and $metaExpireDate -and $metaExpireDate.TimeOfDay -eq [TimeSpan]::Zero -and $oldExpireDate.TimeOfDay -ne [TimeSpan]::Zero){$metaExpire=$metaExpireDate.Add($oldExpireDate.TimeOfDay).ToString('o')};$fields['Expire']=$metaExpire};$expiryForReset=if($metaExpire){$metaExpire}else{$oldExpire};$expiryDate=Convert-QuotaDateTime $expiryForReset;$oldResetDate=Convert-QuotaDateTime $oldReset;$metaResetDate=Convert-QuotaDateTime $metaReset;if($metaReset){if($metaResetDate -and $metaResetDate.TimeOfDay -eq [TimeSpan]::Zero){if($oldResetDate -and $oldResetDate.Date -eq $metaResetDate.Date -and $oldResetDate.TimeOfDay -ne [TimeSpan]::Zero){$metaReset=$metaResetDate.Add($oldResetDate.TimeOfDay).ToString('o')}elseif($expiryDate -and $expiryDate.Date -eq $metaResetDate.Date){$metaReset=$expiryDate.ToString('o')}};$fields['Reset']=$metaReset};if($Metadata){if($Metadata.Website){$fields['Website']=$Metadata.Website};if($null -ne $Metadata.Remaining){$fields['Remaining']=$Metadata.Remaining}};if(!$fields.Count){return $null};$merged=[pscustomobject]$fields;$finalReset=Convert-QuotaDateTime (Get-InfoField $merged @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset'));$finalExpire=Convert-QuotaDateTime (Get-InfoField $merged @('Expire','expire','Expires','expires'));if($finalReset -and $finalExpire -and $finalReset -gt $finalExpire){$fields['Reset']=$finalExpire.ToString('o')};return [pscustomobject]$fields}
function Get-NodeRecordsFromNames([string[]]$Names,[string]$CurrentName=''){
 Initialize-CountryData
 $records=[Collections.Generic.List[object]]::new();$counts=@{}
 foreach($rawName in $Names){$name=[string]$rawName;if(!$name -or (Test-NonNodeEntry $name)){continue};$code=$null;$number=$null
  $fm=[regex]::Match($name,'\uD83C[\uDDE6-\uDDFF]\uD83C[\uDDE6-\uDDFF]');if($fm.Success){$a=[char]([char]::ConvertToUtf32($fm.Value,0)-0x1F1E6+65);$b=[char]([char]::ConvertToUtf32($fm.Value,2)-0x1F1E6+65);$fc=[string]$a+[string]$b;if($CodeName.Contains($fc)){$code=$fc}}
  if(!$code){foreach($word in ($CountryWords.Keys|Sort-Object { $_.Length } -Descending)){if($name.IndexOf($word,[StringComparison]::OrdinalIgnoreCase) -ge 0){$code=$CountryWords[$word];break}}}
  if(!$code){foreach($c in ($CountryDisplayName.Keys|Sort-Object{ $CountryDisplayName[$_].Length } -Descending)){$countryText=$CountryDisplayName[$c];if($countryText -and $name.IndexOf($countryText,[StringComparison]::OrdinalIgnoreCase) -ge 0){$code=$c;break}}}
  if(!$code){foreach($c in ($CodeName.Keys|Where-Object{$_ -ne 'OT'}|Sort-Object{ $CodeName[$_].Length } -Descending)){$countryText=$CodeName[$c];if($countryText -and $name.IndexOf($countryText,[StringComparison]::OrdinalIgnoreCase) -ge 0){$code=$c;break}}}
  if(!$code){foreach($c in ($CodeName.Keys|Where-Object{$_ -ne 'OT'})){if($name -match "(?i)(?<![A-Z])$c(?:\d{1,3})?(?![A-Z])"){$code=$c;break}}};if(!$code){$code='OT'}
  if($name -match "(?i)(?<![A-Z])$code[-_ ]?(?<n>\d{1,3})(?!\d)"){$number=[int]$Matches.n}else{if($code -ne 'OT' -and $name -match '(?<!\d)(?<n>\d{1,3})(?!\d)'){$number=[int]$Matches.n}}
  if(!$counts.ContainsKey($code)){$counts[$code]=0};$counts[$code]++;$records.Add([pscustomobject]@{Name=$name;Code=$code;Country=$CodeName[$code];Number=$number;HasExplicitNumber=($null -ne $number);Ordinal=$counts[$code];Now=($CurrentName -eq $name);Category=(Get-NodeCategory $name)})
 }
 return @($records)
}
function Get-SubscriptionResetPeriodDays([string[]]$Names){
 $patterns=@('(?i)(?:每|every\s*)\s*(?<days>\d+)\s*(?:天|days?|d)\s*(?:重置|reset)?','(?i)(?:重置|reset)(?:周期|period)?\s*[:：=]?\s*(?<days>\d+)\s*(?:天|days?|d)','(?i)周期\s*[:：=]?\s*(?<days>\d+)\s*(?:天|days?|d)')
 foreach($raw in $Names){$name=ConvertFrom-EncodedNodeName ([string]$raw);foreach($pattern in $patterns){$match=[regex]::Match($name,$pattern);if($match.Success){$days=[int]$match.Groups['days'].Value;if($days -gt 0 -and $days -le 36500){return $days}}}}
 return 0
}
function Get-ResetDateFromPeriod([int]$PeriodDays,$ExpiryValue,$CapturedAt){
 if($PeriodDays -le 0){return $null};$now=[DateTimeOffset]::Now;$expiry=Convert-QuotaDateTime $ExpiryValue
 if($expiry){if($expiry -le $now){return $null};$candidate=$expiry;while($candidate.AddDays(-$PeriodDays) -gt $now){$candidate=$candidate.AddDays(-$PeriodDays)};return $candidate}
 $candidate=Convert-QuotaDateTime $CapturedAt;if(!$candidate){$candidate=$now};while($candidate -le $now){$candidate=$candidate.AddDays($PeriodDays)};return $candidate
}
function Get-OfflineNodeRecords{
 $path=Get-ActiveNodePath;if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw '当前订阅没有本地节点缓存；请先运行 update 或 start。'};$section=Get-ProxySection $path;$content=@($section.Lines|Select-Object -Skip 1);$names=New-Object 'System.Collections.Generic.List[string]';$allNames=New-Object 'System.Collections.Generic.List[string]';$entryIndent=$null;$entryLines=New-Object 'System.Collections.Generic.List[string]'
   $flush={if($entryLines.Count){$entryText=$entryLines -join [Environment]::NewLine;$match=[regex]::Match($entryText,'(?im)(?:^|[,{\s])name\s*:\s*("(?:[^"\\]|\\.)*"|''(?:[^'']|'''')*''|[^,}\r\n]+)');if($match.Success){$value=$match.Groups[1].Value.Trim().TrimEnd(',').Trim();if($value.StartsWith('"')){try{$value=[string](ConvertFrom-Json -InputObject $value)}catch{$value=$value.Trim('"')}}elseif($value.StartsWith("'")){$value=$value.Substring(1,$value.Length-2).Replace("''","'")};if($value -and !$allNames.Contains($value)){$allNames.Add($value)};if($value -and !(Test-NonNodeEntry $value) -and !$names.Contains($value)){$names.Add($value)}};$entryLines.Clear()}}
  foreach($line in $content){if($null -eq $entryIndent -and $line -match '^(\s*)-\s*'){$entryIndent=$Matches[1]};if($null -ne $entryIndent -and $line -match ('^'+[regex]::Escape($entryIndent)+'-\s*')){& $flush};if($null -ne $entryIndent -and ($line -match ('^'+[regex]::Escape($entryIndent)+'-\s*') -or $entryLines.Count)){$entryLines.Add($line)}};& $flush
 $capturedAt=$null;try{$capturedAt=[DateTimeOffset]([IO.File]::GetLastWriteTime($path));if($capturedAt.Year -lt 2000){$capturedAt=$null}}catch{};if(!$capturedAt){try{$profile=Get-ActiveSubscription;if($profile -and $profile.lastSuccess){$capturedAt=Convert-QuotaDateTime $profile.lastSuccess}}catch{}}
 $script:SubscriptionNodeMetadata=Get-SubscriptionMetadataFromNames $allNames.ToArray() $capturedAt
 $resetPeriod=Get-SubscriptionResetPeriodDays $allNames.ToArray();$hasExplicitResetDate=$false;foreach($rawName in $allNames){$decodedName=ConvertFrom-EncodedNodeName ([string]$rawName);if($decodedName -match '(?i)(?:重置(?:时间)?|reset(?:\s*time)?)\s*[:：=]?\s*\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}'){$hasExplicitResetDate=$true;break}}
 if($resetPeriod -gt 0 -and !$hasExplicitResetDate){$activeProfile=Get-ActiveSubscription;$expiryAnchor=$null;$manualExpiry=$false;if($activeProfile){if($activeProfile.expireOverride){$manualExpiry=$true;if([string]$activeProfile.expireOverride -ine 'never'){$expiryAnchor=$activeProfile.expireOverride}}else{$expiryAnchor=Get-InfoField $activeProfile.quotaInfo @('Expire','expire','Expires','expires')}};if(!$manualExpiry -and !(Convert-QuotaDateTime $expiryAnchor)){try{$quotaPath=Get-QuotaCachePath;if($quotaPath -and (Test-Path -LiteralPath $quotaPath)){$quotaInfo=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($quotaPath,[Text.Encoding]::UTF8));$expiryAnchor=Get-InfoField $quotaInfo @('Expire','expire','Expires','expires')}}catch{}};if(!$manualExpiry -and !(Convert-QuotaDateTime $expiryAnchor)){$expiryAnchor=$script:SubscriptionNodeMetadata.Expire};$calculatedReset=Get-ResetDateFromPeriod $resetPeriod $expiryAnchor $capturedAt;if($calculatedReset){$script:SubscriptionNodeMetadata.Reset=$calculatedReset.ToString('o')}}
 if(!$names.Count){throw '当前订阅缓存中没有识别到节点名称。'};$saved=Get-SelectedNodeMap;$id=Get-ActiveSubscriptionId;$prop=$saved.nodes.PSObject.Properties[$id];$current=if($prop){[string]$prop.Value}else{''};return @(Get-NodeRecordsFromNames $names.ToArray() $current)
}
function Get-ActiveSubscriptionNodeMetadata{$script:SubscriptionNodeMetadata=[pscustomobject]@{Website='';Reset=$null;Expire=$null};try{$null=Get-OfflineNodeRecords}catch{};return $script:SubscriptionNodeMetadata}
 function Add-NodeMetadataToInfo($Info,$Metadata){$fields=[ordered]@{};if($Info){foreach($property in $Info.PSObject.Properties){$fields[$property.Name]=$property.Value}};if($Metadata){$current=[pscustomobject]$fields;$resetValue=Get-InfoField $current @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset');if((!$resetValue -or !(Convert-QuotaDateTime $resetValue)) -and $Metadata.Reset){$fields['Reset']=$Metadata.Reset};$current=[pscustomobject]$fields;$expireValue=Get-InfoField $current @('Expire','expire','Expires','expires');if((!$expireValue -or (!(Convert-QuotaDateTime $expireValue) -and [string]$expireValue -ne '0')) -and $Metadata.Expire){$fields['Expire']=$Metadata.Expire};if(!(Get-InfoField ([pscustomobject]$fields) @('Website','website','OfficialSite','officialSite','official_site','Site','site')) -and $Metadata.Website){$fields['Website']=$Metadata.Website};if($null -eq (Get-InfoField ([pscustomobject]$fields) @('Remaining','remaining','TrafficRemaining','traffic_remaining')) -and $null -ne $Metadata.Remaining){$fields['Remaining']=$Metadata.Remaining}};if(!$fields.Count){return $null};return [pscustomobject]$fields}
function Get-NodeRecords{
 try{$all=Get-Api '/proxies';$group=$all.proxies.PROXY;if($null -eq $group){throw '本机 API 中没有 PROXY 选择组。'};$names=New-Object 'System.Collections.Generic.List[string]';foreach($rawName in @($group.all)){$entry=$all.proxies.$rawName;if($rawName -in @('DIRECT','REJECT','PASS','COMPATIBLE') -or ($entry -and $entry.type -match 'Selector|URLTest|Fallback|LoadBalance|Relay|Direct|Reject')){continue};$names.Add([string]$rawName)};return @(Get-NodeRecordsFromNames $names.ToArray() ([string]$group.now))}catch{if(Test-MihomoApi){throw};return @(Get-OfflineNodeRecords)}
}
 function Format-NodeName([string]$name){$name=ConvertFrom-EncodedNodeName $name;return [regex]::Replace($name,'\uD83C[\uDDE6-\uDDFF]\uD83C[\uDDE6-\uDDFF]','').Trim()}
function Test-LegacyConsole{ return ($Host.Name -eq 'ConsoleHost' -and [string]::IsNullOrEmpty($env:WT_SESSION)) }
function Format-Ordinal([int]$number){return ('({0})' -f $number)}
function Invoke-BackgroundWithProgress([scriptblock]$Task,[string]$Message,[object[]]$Arguments=@(),[switch]$KeepProgress){$worker=[powershell]::Create();$handle=$null;try{$null=$worker.AddScript($Task.ToString());foreach($argument in $Arguments){$null=$worker.AddArgument($argument)};Set-OperationStage $Message;$handle=$worker.BeginInvoke();while(!$handle.IsCompleted -and !$handle.AsyncWaitHandle.WaitOne(85)){Pulse-OperationProgress};$result=$worker.EndInvoke($handle);if($worker.Streams.Error.Count){return $null};return $result}finally{if($handle -and !$handle.IsCompleted){try{$worker.Stop()}catch{}};try{$worker.Dispose()}catch{};if($KeepProgress){$script:ProgressHandoffActive=$true}else{Clear-OperationProgress}}}
function Get-LightTunnelRequestRoutes([string]$Url){
 $routes=New-Object 'System.Collections.Generic.List[object]';$uri=$null;try{$uri=[uri]$Url}catch{return @([pscustomobject]@{ProxyUrl=''})}
 try{$context=Get-MainCoreSubscriptionContext;if($context.Eligible -and $context.ProxyUrl){$routes.Add([pscustomobject]@{ProxyUrl=[string]$context.ProxyUrl})}}catch{}
 try{$systemProxy=[Net.WebRequest]::DefaultWebProxy;if($systemProxy -and !$systemProxy.IsBypassed($uri)){$proxyUri=$systemProxy.GetProxy($uri);if($proxyUri -and $proxyUri.AbsoluteUri -ne $uri.AbsoluteUri -and !@($routes|Where-Object ProxyUrl -eq $proxyUri.AbsoluteUri).Count){$routes.Add([pscustomobject]@{ProxyUrl=$proxyUri.AbsoluteUri})}}}catch{}
 if(!@($routes|Where-Object{$_.ProxyUrl -eq ''}).Count){$routes.Add([pscustomobject]@{ProxyUrl=''})};return @($routes.ToArray())
}
function Get-HttpTextWithProgress([string]$Url,[string]$Message,[int]$TimeoutSec=30){
 $routes=@(Get-LightTunnelRequestRoutes $Url);$lastError='网络请求未成功。';$task={param($requestUrl,$proxyUrl,$timeout)$ProgressPreference='SilentlyContinue';$response=$null;$reader=$null;try{[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;$request=[Net.HttpWebRequest]::Create($requestUrl);$request.Method='GET';$request.UserAgent='LightTunnel/1.2.0';$request.Headers['Cache-Control']='no-cache';$request.Timeout=[Math]::Max(1,$timeout)*1000;$request.ReadWriteTimeout=[Math]::Max(1,$timeout)*1000;$request.AllowAutoRedirect=$true;if($proxyUrl){$request.Proxy=[Net.WebProxy]::new($proxyUrl)}else{$request.Proxy=$null};$response=$request.GetResponse();$reader=[IO.StreamReader]::new($response.GetResponseStream(),[Text.Encoding]::UTF8);return [pscustomobject]@{ok=$true;content=$reader.ReadToEnd();error=''}}catch{return [pscustomobject]@{ok=$false;content='';error=[string]$_.Exception.Message}}finally{if($reader){$reader.Dispose()};if($response){$response.Dispose()}}}
 $attemptTimeout=[Math]::Max(8,[int][Math]::Ceiling($TimeoutSec/[double][Math]::Max(1,$routes.Count)));foreach($route in $routes){$result=Invoke-BackgroundWithProgress $task $Message @($Url,[string]$route.ProxyUrl,$attemptTimeout) -KeepProgress;if($result -and $result.ok){return [string]$result.content};if($result -and $result.error){$lastError=[string]$result.error}};throw $lastError
}
function Save-HttpFileWithProgress([string]$Url,[string]$Path,[string]$Message,[int]$TimeoutSec=45){
 $routes=@(Get-LightTunnelRequestRoutes $Url);$lastError='文件下载未成功。';$null=[IO.Directory]::CreateDirectory((Split-Path $Path));$task={param($requestUrl,$outputPath,$proxyUrl,$timeout)$ProgressPreference='SilentlyContinue';$response=$null;$inputStream=$null;$outputStream=$null;try{[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;$request=[Net.HttpWebRequest]::Create($requestUrl);$request.Method='GET';$request.UserAgent='LightTunnel/1.2.0';$request.Headers['Cache-Control']='no-cache';$request.Timeout=[Math]::Max(1,$timeout)*1000;$request.ReadWriteTimeout=[Math]::Max(1,$timeout)*1000;$request.AllowAutoRedirect=$true;if($proxyUrl){$request.Proxy=[Net.WebProxy]::new($proxyUrl)}else{$request.Proxy=$null};$response=$request.GetResponse();$inputStream=$response.GetResponseStream();$outputStream=[IO.File]::Open($outputPath,[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::None);$inputStream.CopyTo($outputStream);$outputStream.Flush();return [pscustomobject]@{ok=($outputStream.Length -gt 0);error=''}}catch{return [pscustomobject]@{ok=$false;error=[string]$_.Exception.Message}}finally{if($outputStream){$outputStream.Dispose()};if($inputStream){$inputStream.Dispose()};if($response){$response.Dispose()}}}
 $attemptTimeout=[Math]::Max(8,[int][Math]::Ceiling($TimeoutSec/[double][Math]::Max(1,$routes.Count)));foreach($route in $routes){Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue;$result=Invoke-BackgroundWithProgress $task $Message @($Url,$Path,[string]$route.ProxyUrl,$attemptTimeout) -KeepProgress;if($result -and $result.ok -and (Test-Path -LiteralPath $Path) -and (Get-Item -LiteralPath $Path).Length -gt 0){return};if($result -and $result.error){$lastError=[string]$result.error}};Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue;throw $lastError
}
function Get-GroupDelays{if($script:NoTest){return $null};try{$url=[uri]::EscapeDataString("http://cp.cloudflare.com/generate_204");Set-OperationStage "正在测延迟";Get-Api ("/group/PROXY/delay?url={0}&timeout=5000" -f $url) 35}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};return $null}finally{Clear-OperationProgress}}
function Get-NodeDelay([string]$name){if($script:NoTest){return $null};try{Set-OperationStage "正在测延迟";$value=(Get-Api "/proxies/PROXY/delay?url=http%3A%2F%2Fcp.cloudflare.com%2Fgenerate_204&timeout=5000" 12).delay;if($value){return [int]$value}}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw}}finally{Clear-OperationProgress};return $null}
function Write-DelayText($delay){if($script:NoTest){return};if($null -eq $delay -or [int]$delay -le 0){Write-Host '--ms' -NoNewline -ForegroundColor DarkGray;return};$ms=[int]$delay;$color=if($ms -le 150){'Green'}elseif($ms -le 350){'Yellow'}else{'Red'};Write-Host ("{0}ms" -f $ms) -NoNewline -ForegroundColor $color}
function Get-DelayValue($delays,[string]$name){if($null -eq $delays){return $null};$p=$delays.PSObject.Properties[$name];if($null -eq $p){return $null};try{return [int]$p.Value}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};return $null}}
function Get-NodeCategory([string]$name){
 $s=$name.ToLowerInvariant()
 if($s -match '高倍率|高倍|倍率高|高速|不限速|high[\s_-]*(?:rate|tier|speed)?|premium|\bhi\b|\bhigh\b'){return 'HIGH'}
 if($s -match '低倍率|低倍|倍率低|低速|低流量|low[\s_-]*(?:rate|tier|speed)?|省流|\blo\b|\blow\b'){return 'LOW'}
 $numberMatch=[regex]::Match($s,'(?:倍率|rate|ratio)\s*[:：=*x×]?\s*(?<n>\d+(?:\.\d+)?)|(?<n>\d+(?:\.\d+)?)\s*(?:倍|x|×)(?=$|[^a-z])|(?:^|[\s|,，])(?:\*|×|x)\s*(?<n>\d+(?:\.\d+)?)\b')
 if($numberMatch.Success){$multiplier=[double]::Parse($numberMatch.Groups['n'].Value,[Globalization.CultureInfo]::InvariantCulture);if($multiplier -gt 1){return 'HIGH'};if($multiplier -lt 1){return 'LOW'}}
 return 'NORMAL'
}
function Get-NodeTypeLabel([string]$category){switch($category){'HIGH'{'高倍率节点'}'LOW'{'低倍率节点'}default{'正常倍率节点'}}}
function Get-NodeTypeCode([string]$category){switch($category.ToUpperInvariant()){'HIGH'{'HIG'}'LOW'{'LOW'}default{'NOL'}}}
function Get-NodeCategoryFromCode([string]$code){switch($code.ToUpperInvariant()){'HIG'{'HIGH'}'LOW'{'LOW'}'NOL'{'NORMAL'}default{$null}}}
function Get-OrdinalDisplayWidth([string]$text){if($text.Length -eq 1){$code=[int][char]$text[0];if($code -ge 0x2460 -and $code -le 0x2473){return 1};if(($code -ge 0x3251 -and $code -le 0x325F) -or ($code -ge 0x32B1 -and $code -le 0x32BF)){return 2}};return $text.Length}
function Show-NodeRows([object[]]$records,$delays,[int]$OrdinalColumnWidth=0){$n=0;$ordinalWidth=if($OrdinalColumnWidth -gt 0){$OrdinalColumnWidth}else{Get-OrdinalDisplayWidth (Format-Ordinal $records.Count)};foreach($r in $records){$n++;if($r.Now){[Console]::Write(([char]27)+'[92m* '+([char]27)+'[0m')}else{Write-Host '  ' -NoNewline};$ordinal=Format-Ordinal $n;$width=Get-OrdinalDisplayWidth $ordinal;$left=[Math]::Ceiling(($ordinalWidth-$width)/2);$right=$ordinalWidth-$width-$left;Write-Host ((' '*$left)+$ordinal) -NoNewline -ForegroundColor DarkGray;$gap=2+$right;Write-Host ((' '*$gap)+(Format-NodeName $r.Name)) -NoNewline -ForegroundColor Gray;if(!$script:NoTest){Write-Host '  ' -NoNewline};$delay=Get-DelayValue $delays $r.Name;Write-DelayText $delay;Write-Host ''}}
function Show-DelayNodeRows([object[]]$rows,$delays){$delayWidth=5;$ordinalWidth=1;foreach($row in $rows){$delay=Get-DelayValue $delays $row.Record.Name;$delayText=if($null -eq $delay -or $delay -le 0){'--ms'}else{('{0}ms' -f $delay)};$delayWidth=[Math]::Max($delayWidth,(Get-TextDisplayWidth $delayText));$ordinalWidth=[Math]::Max($ordinalWidth,(Get-OrdinalDisplayWidth (Format-Ordinal ($row.Index+1))))};foreach($row in $rows){$delay=Get-DelayValue $delays $row.Record.Name;$delayText=if($null -eq $delay -or $delay -le 0){'--ms'}else{('{0}ms' -f $delay)};$left=[Math]::Floor(($delayWidth-(Get-TextDisplayWidth $delayText))/2);Write-Host (' '*[Math]::Max(0,$left)) -NoNewline;Write-DelayText $delay;$right=$delayWidth-(Get-TextDisplayWidth $delayText)-$left;Write-Host ((' '*[Math]::Max(0,$right+2))) -NoNewline;$ordinal=Format-Ordinal ($row.Index+1);$ordWidth=Get-OrdinalDisplayWidth $ordinal;$ordLeft=[Math]::Ceiling(($ordinalWidth-$ordWidth)/2);Write-Host ((' '*[Math]::Max(0,$ordLeft))+$ordinal) -NoNewline -ForegroundColor DarkGray;$ordRight=$ordinalWidth-$ordWidth-$ordLeft;Write-Host ((' '*[Math]::Max(0,$ordRight+2))+(Format-NodeName $row.Record.Name)) -ForegroundColor Gray}}
function Show-Nodes([string]$mode='order'){$wasNoTest=$script:NoTest;$running=Test-MihomoApi;if(!$running){$script:NoTest=$true;if($mode -eq 'delay'){Say '核心未运行，无法测延迟，以下按订阅顺序列出。';$mode='order'}};try{if($running -and !$script:NoTest){Set-OperationStage '正在测延迟'};$records=@(Get-NodeRecords);if(!$records.Count){Clear-OperationProgress;Say '没有可用节点。';return};$ordinalColumnWidth=Get-OrdinalDisplayWidth (Format-Ordinal $records.Count);$delays=Get-GroupDelays;if(!$running -or $script:NoTest){Clear-OperationProgress};switch($mode.ToLowerInvariant()){'country'{foreach($g in ($records|Group-Object Code)){$country=$CountryDisplayName[$g.Name];if(!$country){$country=$CodeName[$g.Name]};Write-TitleText $country -NoNewline;Write-LightGrayText (' ({0})' -f $g.Name);Show-NodeRows @($g.Group) $delays $ordinalColumnWidth}}'type'{foreach($category in @('HIGH','NORMAL','LOW')){$subset=@($records|Where-Object Category -eq $category);if($subset.Count){Write-TitleText (Get-NodeTypeLabel $category) -NoNewline;Write-LightGrayText (' ({0})：' -f (Get-NodeTypeCode $category));Show-NodeRows $subset $delays $ordinalColumnWidth}}}'delay'{$rows=@();for($i=0;$i -lt $records.Count;$i++){$delay=Get-DelayValue $delays $records[$i].Name;$sortKey=if($null -eq $delay -or $delay -le 0){[int]::MaxValue}else{[int]$delay};$rows+=,[pscustomobject]@{Record=$records[$i];Index=$i;SortKey=$sortKey}};$sorted=@($rows|Sort-Object SortKey,Index);Show-DelayNodeRows $sorted $delays}default{Show-NodeRows $records $delays}}}finally{$script:NoTest=$wasNoTest}}
function Get-TextDisplayWidth([string]$text){$width=0;foreach($ch in $text.ToCharArray()){if([int]$ch -gt 255){$width+=2}else{$width++}};return $width}
function Write-ChoiceParts([string]$label,[string]$code,[int]$count,[bool]$active){if($active){Write-InteractiveHost '*' Green -NoNewline}else{Write-InteractiveHost ' ' Gray -NoNewline};Write-InteractiveHost ' ' Gray -NoNewline;Write-InteractiveHost $label Gray -NoNewline;Write-InteractiveHost (" ({0})" -f $code) Cyan -NoNewline;Write-InteractiveHost ("  [{0}]" -f $count) DarkGray -NoNewline}
function Show-CountryChoices([object[]]$records,[int]$Page=0){
 $items=@();foreach($g in ($records|Group-Object Code|Sort-Object Name)){$country=$CountryDisplayName[$g.Name];if(!$country){$country=$CodeName[$g.Name]};$items+=,[pscustomobject]@{Label=$country;Code=$g.Name;Count=$g.Count;Active=(@($g.Group|Where-Object Now).Count -gt 0)}}
 $categories=@();foreach($category in @('LOW','HIGH','NORMAL')){$count=@($records|Where-Object Category -eq $category).Count;if($count){$categories+=,[pscustomobject]@{Category=$category;Count=$count}}}
 $windowWidth=80;$windowHeight=25;try{$windowWidth=[Console]::WindowWidth;$windowHeight=[Console]::WindowHeight}catch{try{$windowWidth=[int]$Host.UI.RawUI.WindowSize.Width;$windowHeight=[int]$Host.UI.RawUI.WindowSize.Height}catch{}};$columns=[Math]::Max(30,[int]($windowWidth/2)-2);$countryRows=[Math]::Max(1,$windowHeight-$categories.Count-5);$canPairAll=$true;foreach($item in $items){$itemText=('{0}{1} ({2})  [{3}]' -f $(if($item.Active){'* '}else{'  '}),$item.Label,$item.Code,$item.Count);if((Get-TextDisplayWidth $itemText) -ge ($columns-18)){$canPairAll=$false;break}};$pageSize=$countryRows;if($canPairAll){$pageSize*=2};$pageCount=[Math]::Max(1,[int][Math]::Ceiling($items.Count/[double]$pageSize));if($Page -lt 0 -or $Page -ge $pageCount){$Page=0};$pageItems=@($items|Select-Object -Skip ($Page*$pageSize) -First $pageSize)
 Write-InteractiveHost '可用国家：' Blue;if($pageCount -gt 1){Write-InteractiveHost ('（{0}/{1}）' -f ($Page+1),$pageCount) DarkGray};$i=0
 while($i -lt $pageItems.Count){$left=$pageItems[$i];$leftMarker=if($left.Active){'* '}else{'  '};$leftText=('{0}{1} ({2})  [{3}]' -f $leftMarker,$left.Label,$left.Code,$left.Count);Write-ChoiceParts $left.Label $left.Code $left.Count $left.Active;$i++;if($canPairAll -and $i -lt $pageItems.Count){$right=$pageItems[$i];$padding=[Math]::Max(3,$columns-(Get-TextDisplayWidth $leftText));Write-Host (' '*$padding) -NoNewline;Write-ChoiceParts $right.Label $right.Code $right.Count $right.Active;$i++};Write-Host ''}
 if($categories.Count){Write-Host '';Write-InteractiveHost '节点类型：' Blue;foreach($item in $categories){Write-ChoiceParts (Get-NodeTypeLabel $item.Category) (Get-NodeTypeCode $item.Category) $item.Count $false;Write-Host ''}}
 return [pscustomobject]@{Page=$Page;PageCount=$pageCount}
}
function Show-NodeRecords([object[]]$records,$delays){$ordinalColumnWidth=Get-OrdinalDisplayWidth (Format-Ordinal $records.Count);$groups=@($records|Group-Object Code);foreach($g in $groups){$country=$CountryDisplayName[$g.Name];if(!$country){$country=$CodeName[$g.Name]};if(!$country){$country='其他地区'};Write-TitleText ($country+'：');Show-NodeRows @($g.Group) $delays $ordinalColumnWidth}}
function Show-ServerChoices([object[]]$choices){$i=0;$hasParenthesized=($choices.Count -gt 20);$ordinalWidth=Get-OrdinalDisplayWidth (Format-Ordinal $choices.Count);foreach($r in $choices){$i++;if($r.Now){Write-InteractiveHost '* ' Green -NoNewline}else{Write-InteractiveHost '  ' Gray -NoNewline};$ordinal=Format-Ordinal $i;$width=Get-OrdinalDisplayWidth $ordinal;$left=[Math]::Ceiling(($ordinalWidth-$width)/2);$right=$ordinalWidth-$width-$left;Write-InteractiveHost ((' '*$left)+$ordinal) DarkGray -NoNewline;$gap=2+$right;Write-InteractiveHost ((' '*$gap)+(Format-NodeName $r.Name)) Gray;}}
function Select-Server([object[]]$choices,[string]$heading=''){if(!$choices.Count){throw '该选择下没有可用节点。'};Clear-Host;if($heading){Write-InteractiveHost $heading Blue};Show-ServerChoices $choices;while($true){$inputValue=(Read-InteractiveLine '输入序号，输入 0 返回上一页').Trim();if($inputValue -eq '0'){return $false};if($inputValue -notmatch '^\d+$'){Write-InteractiveHost '输入无效，请重新输入。' Red;continue};$number=[int]$inputValue;if($number -lt 1 -or $number -gt $choices.Count){Write-InteractiveHost '序号不存在，请重新输入。' Red;continue};Set-NodeRecord $choices[$number-1] -Interactive;return $true}}
function Select-Node([string]$target){
 $records=@(Get-NodeRecords);if(!$records.Count){throw '没有可用节点。'}
 if($target -ieq 'auto'){if($script:NoTest){throw "命令 'select auto' 不接受参数 '-noTest'。"};if(!(Test-MihomoApi)){throw 'select auto 需要运行中的 Mihomo 才能测速。'};$delays=Get-GroupDelays;$ranked=@();for($i=0;$i -lt $records.Count;$i++){$delay=Get-DelayValue $delays $records[$i].Name;if($null -ne $delay -and $delay -gt 0){$ranked+=,[pscustomobject]@{Record=$records[$i];Delay=[int]$delay;Index=$i}}};if(!$ranked.Count){throw '没有节点测出有效延迟，未切换节点。'};$best=$ranked|Sort-Object Delay,Index|Select-Object -First 1;Set-NodeRecord $best.Record -MeasuredDelay ([int]$best.Delay);return}
 if($target){$choices=@();if($target -match '^\d+$'){$i=[int]$target;if($i -lt 1 -or $i -gt $records.Count){throw '节点序号不存在。'};$choices=@($records[$i-1])}
  elseif($target -match '^(?<c>[A-Z]{2}),(?<n>\d+)$'){$code=$Matches.c;$number=[int]$Matches.n;$choices=@($records|Where-Object Code -eq $code);if($number -lt 1 -or $number -gt $choices.Count){throw '该国家的节点序号不存在。'};$choices=@($choices[$number-1])}
  elseif($target -match '^(?<c>LOW|HIG|NOL),(?<n>\d+)$'){$category=Get-NodeCategoryFromCode $Matches.c;$number=[int]$Matches.n;$choices=@($records|Where-Object Category -eq $category);if($number -lt 1 -or $number -gt $choices.Count){throw '该节点类型的序号不存在。'};$choices=@($choices[$number-1])}
  elseif($target -match '^(LOW|HIG|NOL)$'){$category=Get-NodeCategoryFromCode $Matches[1];$choices=@($records|Where-Object Category -eq $category);if(!$choices.Count){throw '该类型没有可用节点。'};$done=Select-Server $choices ((Get-NodeTypeLabel $category)+' ('+(Get-NodeTypeCode $category)+')：');return}
  else{throw 'select 参数无效，可用格式：select 5、select TW,3、select LOW,1、select HIG,1 或 select NOL,1。'};Set-NodeRecord $choices[0];return}
 $page=0;while($true){Clear-Host;$pageInfo=Show-CountryChoices $records $page;$page=$pageInfo.Page;while($true){$prompt=if($pageInfo.PageCount -gt 1){'请输入国家代码或节点类型代码（N 下一页 / P 上一页）'}else{'请输入国家代码或节点类型代码'};$selection=(Read-InteractiveLine $prompt).Trim().ToUpperInvariant();if($pageInfo.PageCount -gt 1 -and $selection -eq 'N'){$page=[Math]::Min($page+1,$pageInfo.PageCount-1);break};if($pageInfo.PageCount -gt 1 -and $selection -eq 'P'){$page=[Math]::Max(0,$page-1);break};$category=Get-NodeCategoryFromCode $selection;if($category){$choices=@($records|Where-Object Category -eq $category);if($choices.Count){break};Write-InteractiveHost '该类型没有可用节点，请重新输入。' Red;continue};if($selection -match '^[A-Z]{2}$'){$choices=@($records|Where-Object Code -eq $selection);if($choices.Count){break};Write-InteractiveHost '国家代码不存在，请重新输入。' Red;continue};Write-InteractiveHost '输入无效，请输入两位国家代码或 LOW、HIG、NOL。' Red};if($selection -in @('N','P') -and $pageInfo.PageCount -gt 1){continue};if($selection -match '^[A-Z]{2}$'){$country=$CountryDisplayName[$selection];if(!$country){$country=$CodeName[$selection]};if($choices.Count -eq 1){Set-NodeRecord $choices[0] -Interactive;return};$done=Select-Server $choices ($country+'服务器：');if($done){return};continue};$done=Select-Server $choices ((Get-NodeTypeLabel $category)+' ('+(Get-NodeTypeCode $category)+')：');if($done){return}}
}
function Get-SelectedNodeMap{if(Test-Path $SelectionFile){try{return (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($SelectionFile,[Text.Encoding]::UTF8)))}catch{}};return [pscustomobject]@{nodes=[pscustomobject]@{}}}
function Save-SelectedNode([string]$name){$data=Get-SelectedNodeMap;$id=Get-ActiveSubscriptionId;$props=[ordered]@{};foreach($p in $data.nodes.PSObject.Properties){$props[$p.Name]=$p.Value};$props[$id]=$name;$data=[pscustomobject]@{version=1;nodes=[pscustomobject]$props};[IO.Directory]::CreateDirectory((Split-Path $SelectionFile))|Out-Null;[IO.File]::WriteAllText($SelectionFile,(ConvertTo-Json -InputObject $data -Depth 5),[Text.UTF8Encoding]::new($false))}
function Write-NodeStatusLine([string]$Prefix,[string]$Name,$KnownDelay=$null){$canShowDelay=(!$script:NoTest -and (Test-MihomoApi));$delay=$KnownDelay;if($canShowDelay -and $null -eq $delay){$delay=Get-NodeDelay $Name};Clear-OperationProgress;if($Prefix -eq '已切换到：'){Write-TerminalColorText $Prefix '#16C60C' -NoNewline}else{Write-Host $Prefix -NoNewline -ForegroundColor Gray};Write-Host (Format-NodeName $Name) -NoNewline -ForegroundColor Gray;if($canShowDelay){Write-Host '  ' -NoNewline;Write-DelayText $delay};Write-Host ''}
function Get-SubscriptionSwitchNode{$name='';$delay=$null;$running=Test-MihomoApi;if($running){try{$group=Get-Api '/proxies/PROXY';$name=[string]$group.now;if($name -and !$script:NoTest){$delay=Get-NodeDelay $name}}catch{}};if(!$name){try{$records=@(Get-OfflineNodeRecords);$selected=@($records|Where-Object Now|Select-Object -First 1);if($selected.Count){$name=[string]$selected[0].Name}elseif($records.Count){$name=[string]$records[0].Name}}catch{}};if(!$name){$name='核心未运行'};return [pscustomobject]@{Name=$name;Delay=$delay;TestEnabled=($running -and !$script:NoTest)}}
function Write-SubscriptionSwitchSuccess([string]$SubscriptionName){$node=Get-SubscriptionSwitchNode;$message=('已切换到：{0}（{1}' -f $SubscriptionName,(Format-NodeName $node.Name));if($node.TestEnabled){$delayText=if($null -ne $node.Delay -and [int]$node.Delay -gt 0){'{0}ms' -f [int]$node.Delay}else{'--ms'};$message+=('  {0}' -f $delayText)};$message+='）';if($ElevatedChild){Save-ElevationResult $true $message;return};Clear-OperationProgress;Write-TerminalColorText '已切换到：' '#16C60C' -NoNewline;Write-Host $SubscriptionName -NoNewline -ForegroundColor Gray;Write-Host '（' -NoNewline -ForegroundColor Gray;Write-Host (Format-NodeName $node.Name) -NoNewline -ForegroundColor Gray;if($node.TestEnabled){Write-Host '  ' -NoNewline -ForegroundColor Gray;Write-DelayText $node.Delay};Write-Host '）' -ForegroundColor Gray}
function Set-NodeRecord($node,[switch]$Interactive,[switch]$Quiet,$MeasuredDelay=$null){$running=Test-MihomoApi;if($running){Set-Api '/proxies/PROXY' 'PUT' @{name=$node.Name}};Save-SelectedNode $node.Name;$script:LastSelectedNodeName=[string]$node.Name;if($Interactive){Clear-Host;$script:InteractiveResult=if($running){'NODE_CHANGED'}else{'NODE_SAVED'}}elseif(!$Quiet){if($running){Write-NodeStatusLine '已切换到：' ([string]$node.Name) $MeasuredDelay}else{Say-Success ('已选择节点：{0}；核心未运行，start 后生效。' -f (Format-NodeName ([string]$node.Name)))}}}
function Set-PreferredStartupNode([object[]]$records){if(!$records.Count){return};$saved=Get-SelectedNodeMap;$id=Get-ActiveSubscriptionId;$prop=$saved.nodes.PSObject.Properties[$id];$name=if($prop){[string]$prop.Value}else{''};$node=@($records|Where-Object Name -eq $name|Select-Object -First 1);if(!$node.Count){$node=@($records|Select-Object -First 1)};Set-NodeRecord $node[0] -Quiet}
function Update-ConnectedFileProvider($profile,[int]$TimeoutSeconds=7){if(Is-ImportedSubscription $profile){return $false};$result=Update-RemoteSubscriptions @($profile) $TimeoutSeconds;if(!$result.Success){return $false};$null=Set-SubscriptionCachePath ([string]$profile.url);Import-CachedNodes $CacheFile;Set-Api '/providers/proxies/subscription' 'PUT' $null $TimeoutSeconds;$records=@(Get-NodeRecords);if(!$records.Count){throw '订阅刷新后没有可用节点。'};Set-PreferredStartupNode $records;return $true}
function Set-NodeById([string]$id){$node=@(Get-NodeRecords|Where-Object Name -eq $id);if($node.Count){Set-NodeRecord $node[0]}}
function ConvertFrom-Base64Text([string]$Raw){$compact=$Raw -replace '\s','';$urlSafe=$compact -match '[-_]';$hadPadding=$compact.EndsWith('=');if($compact.Length -lt 16 -or $compact -notmatch '^[A-Za-z0-9+/=_-]+$' -or ($compact.Length%4 -eq 1)){return [pscustomobject]@{Success=$false;Text=$null;UrlSafe=$urlSafe;HadPadding=$hadPadding}};try{$normalized=$compact.Replace('-','+').Replace('_','/');switch($normalized.Length%4){2{$normalized+='=='}3{$normalized+='='}};$bytes=[Convert]::FromBase64String($normalized);$decoded=(New-Object System.Text.UTF8Encoding($false,$true)).GetString($bytes).TrimStart([char]0xFEFF);return [pscustomobject]@{Success=$true;Text=$decoded;UrlSafe=$urlSafe;HadPadding=$hadPadding}}catch{return [pscustomobject]@{Success=$false;Text=$null;UrlSafe=$urlSafe;HadPadding=$hadPadding}}}
function Get-ProxySectionFromLines([string[]]$lines){$contentStart=-1
 for($i=0;$i -lt $lines.Length;$i++){if($lines[$i] -match '^proxies\s*:\s*(?:#.*)?$'){$contentStart=$i+1;break}}
 if($contentStart -lt 0){return $null}
 $contentEnd=$lines.Length;for($i=$contentStart;$i -lt $lines.Length;$i++){if($lines[$i] -match '^\S' -and $lines[$i] -notmatch '^\s*(#|$)'){$contentEnd=$i;break}}
 $content=@();if($contentEnd -gt $contentStart){$content=@($lines[$contentStart..($contentEnd-1)])}
 $firstEntry=@($content|Where-Object{$_ -match '^\s+-\s*(?:\{|[A-Za-z_][\w-]*\s*:)' }|Select-Object -First 1);if(!$firstEntry.Count){throw '没有找到有效节点项；proxies 段可能为空或使用了不支持的格式。'};$indent=[regex]::Match($firstEntry[0],'^\s*').Value;$entryPattern='^'+[regex]::Escape($indent)+'-\s*(?:\{|[A-Za-z_][\w-]*\s*:)';$entries=@($content|Where-Object{$_ -match $entryPattern})
 if(!$entries.Count){throw '没有找到有效节点项；proxies 段可能为空或使用了不支持的格式。'}
 return [pscustomobject]@{Lines=(@('proxies:')+$content);Count=$entries.Count}
}
function Get-ProxySection([string]$Path){$lines=[IO.File]::ReadAllLines($Path,[Text.Encoding]::UTF8);$section=Get-ProxySectionFromLines $lines;if($section){return $section};$decoded=ConvertFrom-Base64Text ([IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8));if($decoded.Success){$section=Get-ProxySectionFromLines @($decoded.Text -split "`r?`n");if($section){return $section}};throw '没有找到顶层 proxies: 节点段。文件不是可识别的 Mihomo YAML 或 Base64 编码 YAML。'}
function Import-CachedNodes([string]$source){$section=Get-ProxySection $source;[IO.Directory]::CreateDirectory((Split-Path $Nodes))|Out-Null;[IO.File]::WriteAllLines($Nodes,$section.Lines,[Text.UTF8Encoding]::new($false))}
function Invoke-WithMihomoSafePaths([scriptblock]$Action){$previous=$env:SAFE_PATHS;$paths=@();if($previous){$paths=@($previous -split ';'|ForEach-Object{$_.Trim()}|Where-Object{$_})};$rootPath=$Root.TrimEnd('\');if(!(@($paths|Where-Object{[string]::Equals($_.TrimEnd('\'),$rootPath,[StringComparison]::OrdinalIgnoreCase)}).Count)){$paths+= $rootPath};$env:SAFE_PATHS=$paths -join ';';try{& $Action}finally{if($null -eq $previous){Remove-Item Env:\SAFE_PATHS -ErrorAction SilentlyContinue}else{$env:SAFE_PATHS=$previous}}}
function Invoke-CoreConfigTest([string]$ConfigPath,[switch]$QuietSuccess,[switch]$KeepProgress){$out=Join-Path $Root 'logs\config-check.out.log';$err=Join-Path $Root 'logs\config-check.err.log';foreach($file in @($out,$err)){Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue};$argsLine='-t -d "{0}" -f "{1}"' -f $DataDir,$ConfigPath;$task={param($corePath,$argumentLine,$workingDir,$stdoutPath,$stderrPath)$p=Start-Process -FilePath $corePath -ArgumentList $argumentLine -WorkingDirectory $workingDir -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath;return [int]$p.ExitCode};$exitCode=Invoke-WithMihomoSafePaths { Invoke-BackgroundWithProgress $task '正在校验 Mihomo 配置' @($Core,$argsLine,$Root,$out,$err) -KeepProgress:$KeepProgress };if($null -eq $exitCode -or [int]$exitCode -ne 0){$diagnostic=[Collections.Generic.List[string]]::new();foreach($logPath in @($out,$err)){if(Test-Path -LiteralPath $logPath){foreach($line in @(Get-Utf8Tail $logPath 40)){if($line -and $line.Trim()){$diagnostic.Add([string]$line)}}}};$source=Get-SourceValue;if($source){for($i=0;$i -lt $diagnostic.Count;$i++){$diagnostic[$i]=$diagnostic[$i].Replace($source,'[subscription URL redacted]')}};if($diagnostic.Count){[IO.File]::WriteAllText($err,($diagnostic -join [Environment]::NewLine)+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))};throw 'Mihomo 配置检查失败，详情已写入 logs\config-check.err.log。'};if(!$QuietSuccess -and !$script:InteractivePageActive){Say-Success 'Mihomo 配置检查通过。'}}
function Import-Nodes([string]$source,[string]$name){
 if(!$source){$source=(Read-InteractiveLine '请输入本地节点文件路径').Trim()};if(!$name){$name=(Read-InteractiveLine '请输入订阅名称').Trim()};Test-SubscriptionName $name
 $path=[IO.Path]::GetFullPath($source);if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw '找不到指定的本地节点文件。'};$section=Get-ProxySection $path;$id=[guid]::NewGuid().ToString('N');[IO.Directory]::CreateDirectory($SubscriptionDataDir)|Out-Null;$relative='runtime/subscriptions/local-'+$id+'.yaml';$dest=Join-Path $Root $relative;$profile=[pscustomobject]@{id=$id;name=$name;kind='local';imported=$true;path=$relative;lastError=''}
 try{[IO.File]::WriteAllLines($dest,$section.Lines,[Text.UTF8Encoding]::new($false));$script:ConfigProfileOverride=$profile;Build-RuntimeConfig|Out-Null;Invoke-CoreConfigTest $Config} catch{Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue;throw} finally{$script:ConfigProfileOverride=$null}
 $catalog=Get-SubscriptionCatalog;$catalog.subscriptions=@($catalog.subscriptions)+@($profile);Save-SubscriptionCatalog $catalog;$message="已导入 $($section.Count) 个节点，订阅名：$name。";if($script:InteractivePageActive){$script:InteractiveResult=$message}else{Say-Success $message}
}
function Invoke-Check([switch]$UseLocalNodes,[switch]$QuietSuccess,[switch]$KeepProgress){
 if(!(Test-Path $Core)){throw '未找到 mihomo.exe。'};$nodePath=Get-ActiveNodePath;if(!(Test-Path $nodePath)){throw '未找到当前订阅节点文件。'};Build-RuntimeConfig -UseLocalNodes:$UseLocalNodes|Out-Null;Invoke-CoreConfigTest $Config -QuietSuccess:$QuietSuccess -KeepProgress:$KeepProgress
}
function Get-LastUpdate{if(!(Test-Path $UpdatedFile)){return [datetime]::MinValue};try{return [datetime]::Parse((Get-Content $UpdatedFile -Raw).Trim()).ToUniversalTime()}catch{return [datetime]::MinValue}}
function Set-LastUpdate{[IO.File]::WriteAllText($UpdatedFile,[datetime]::UtcNow.ToString('o'),[Text.Encoding]::ASCII)}
function Get-SourceFingerprint([string]$source){$sha=[Security.Cryptography.SHA256]::Create();try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function Get-SavedSourceFingerprint{if(Test-Path $SourceHashFile){return (Get-Content -LiteralPath $SourceHashFile -Raw -ErrorAction SilentlyContinue).Trim()};return ''}
function Set-SavedSourceFingerprint([string]$source){[IO.File]::WriteAllText($SourceHashFile,(Get-SourceFingerprint $source),[Text.Encoding]::ASCII)}
function Set-SubscriptionCachePath([string]$source){if($source -match '^https?://'){$hash=Get-SourceFingerprint $source;$catalog=Get-SubscriptionCatalog;$profile=@($catalog.subscriptions|Where-Object{[string]$_.url -ceq $source}|Select-Object -First 1);$id=if($profile.Count){[string]$profile[0].id}elseif($script:CacheProfileIdOverride){[string]$script:CacheProfileIdOverride}else{$hash};if($id -notmatch '^[A-Za-z0-9_-]{1,80}$'){$id=$hash};$dir=Join-Path $Root 'runtime\subscriptions';[IO.Directory]::CreateDirectory($dir)|Out-Null;$path=Join-Path $dir ($id+'.yaml');$legacy=Join-Path (Join-Path $Root 'runtime\airports') ($hash+'.yaml');if(!(Test-Path $path) -and (Test-Path $legacy)){Copy-Item -LiteralPath $legacy -Destination $path -Force};if(!(Test-Path $path) -and (Test-Path $LegacyCacheFile) -and ((Get-SavedSourceFingerprint) -eq $hash)){Copy-Item -LiteralPath $LegacyCacheFile -Destination $path -Force};$script:CacheFile=$path;return $path};$script:CacheFile=$LegacyCacheFile;return $LegacyCacheFile}
function Get-CacheWriteTime{if(Test-Path $CacheFile){return (Get-Item $CacheFile).LastWriteTimeUtc};return [datetime]::MinValue}
function Wait-ProviderRefresh([datetime]$Deadline){
  Set-OperationStage '正在更新订阅';do{$remaining=[Math]::Max(1,[int][Math]::Ceiling(($Deadline-[datetime]::UtcNow).TotalSeconds));try{$p=Get-Api '/providers/proxies/subscription' $remaining;if(@($p.proxies).Count -gt 0){if($p.subscriptionInfo){$null=Save-QuotaSnapshot $p.subscriptionInfo $p.updatedAt};return $p}}catch{};if([datetime]::UtcNow -lt $Deadline){Pulse-OperationProgress;Start-Sleep -Milliseconds 150}}while([datetime]::UtcNow -lt $Deadline)
 throw 'Mihomo 未确认订阅已更新；旧节点仍保留，请检查网络后重试。'
}
function Invoke-SubscriptionUpdate([switch]$Quiet,[int]$TimeoutSeconds=50,[string]$ProgressLabel='正在更新订阅',[switch]$KeepProgress){
 $catalog=Get-SubscriptionCatalog;$profile=Get-ActiveSubscription $catalog;$source=Get-SourceValue;if(!$source){if(!$Quiet){Say '没有可更新的活动订阅。'};return $false}
 if($profile -and (Is-ImportedSubscription $profile)){$file=Get-ActiveNodePath;if(!(Test-Path -LiteralPath $file)){throw '本地导入订阅文件不存在。'};$running=$false;try{$null=Get-Api '/version';$running=$true}catch{};if($running){Set-Api '/providers/proxies/subscription' 'PUT' $null;$check=Get-Api '/providers/proxies/subscription';if(@($check.proxies).Count -eq 0){throw 'Mihomo 未能重新加载本地订阅。'}};Set-LastUpdate;Set-ObjectValue $profile 'lastSuccess' ([datetime]::UtcNow.ToString('o'));Set-ObjectValue $profile 'lastError' '';Save-SubscriptionCatalog $catalog;if(!$Quiet){Say-Success ('本地订阅“{0}”已检查。' -f $profile.name)};return $true}
 if($source -notmatch '^https?://'){$null=Import-Nodes $source;$running=$false;try{$null=Get-Api '/version';$running=$true}catch{};if($running){Set-Api '/providers/proxies/subscription' 'PUT' $null;$localProvider=Get-Api '/providers/proxies/subscription';if(@($localProvider.proxies).Count -eq 0){throw 'Mihomo 未能重新加载本地订阅。'}};Set-LastUpdate;Set-SavedSourceFingerprint $source;if(!$Quiet){Say-Success '本地订阅文件已检查。'};return $true}
 $null=Set-SubscriptionCachePath $source;$running=$false;try{$null=Get-Api '/version';$running=$true}catch{};$script:MainSubscriptionProviderReloaded=$false;$result=$null
 if($running -and $TimeoutSeconds -le 7){
  $mainResult=Invoke-MainCoreSubscriptionUpdate $profile $TimeoutSeconds $ProgressLabel -KeepProgress:$KeepProgress
  if($mainResult.Eligible){
   if($mainResult.Success){$result=[pscustomobject]@{Success=1;SucceededProfiles=@($profile)}}
   else{
    $directDeadline=[datetime]::UtcNow.AddSeconds($TimeoutSeconds)
    try{
     $result=Invoke-MainCoreSubscriptionPass @($profile) $TimeoutSeconds 'direct' $ProgressLabel
    }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{}
    $remainingSeconds=[int][Math]::Floor(($directDeadline-[datetime]::UtcNow).TotalSeconds)
    if((!$result -or $result.Failed) -and $remainingSeconds -gt 0){
     # Keep Mihomo's parser available for subscriptions supplied as share links.
     $result=Invoke-RemoteSubscriptionPass @($profile) $remainingSeconds 'direct' $ProgressLabel -KeepProgress:$KeepProgress
    }
    if(!$result){$result=[pscustomobject]@{Success=0;SucceededProfiles=@()}}
   }
  }
 }
 if(!$result){$result=Update-RemoteSubscriptions @($profile) $TimeoutSeconds $ProgressLabel -KeepProgress:$KeepProgress};if($result.Success -lt 1){throw '订阅更新失败：代理和直连方式均未获取到有效节点。'}
 if($running -and !$script:MainSubscriptionProviderReloaded){
  $null=Reload-UpdatedActiveProvider @($result.SucceededProfiles) $TimeoutSeconds
 }
 Set-LastUpdate;Set-SavedSourceFingerprint $source;if(!$Quiet){Say-Success '订阅更新完成。'};return $true
}
function Get-FreeTcpPort{ $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);try{$listener.Start();return [int]$listener.LocalEndpoint.Port}finally{$listener.Stop()} }
function Install-SubscriptionCacheAtomically([string]$SourcePath,[string]$DestinationPath){
 if(!(Test-Path -LiteralPath $SourcePath -PathType Leaf)){throw 'Mihomo 未生成订阅缓存文件。'}
 $directory=Split-Path -Parent $DestinationPath;[IO.Directory]::CreateDirectory($directory)|Out-Null
 $stagedPath=Join-Path $directory (([IO.Path]::GetFileName($DestinationPath))+'.pending-'+[guid]::NewGuid().ToString('N'))
 try{
  Copy-Item -LiteralPath $SourcePath -Destination $stagedPath -Force
  if((Get-Item -LiteralPath $stagedPath).Length -le 0){throw 'Mihomo 生成的订阅缓存为空。'}
  if(Test-Path -LiteralPath $DestinationPath -PathType Leaf){try{[IO.File]::Replace($stagedPath,$DestinationPath,$null)}catch{Move-Item -LiteralPath $stagedPath -Destination $DestinationPath -Force -ErrorAction Stop}}
  else{[IO.File]::Move($stagedPath,$DestinationPath)}
 }finally{if(Test-Path -LiteralPath $stagedPath){Remove-Item -LiteralPath $stagedPath -Force -ErrorAction SilentlyContinue}}
}
function Get-Utf8Tail([string]$Path,[int]$Count=30){try{$lines=[IO.File]::ReadAllLines($Path,[Text.Encoding]::UTF8);$start=[Math]::Max(0,$lines.Length-$Count);if($start -ge $lines.Length){return @()};return ,@($lines[$start..($lines.Length-1)])}catch{return @()}}

function New-UpdaterGeoAssets([string]$Destination){foreach($name in @('GeoIP.dat','GeoSite.dat')){$source=Join-Path $DataDir $name;if(!(Test-Path -LiteralPath $source -PathType Leaf)){continue};$target=Join-Path $Destination $name;try{New-Item -ItemType HardLink -Path $target -Target $source -ErrorAction Stop|Out-Null}catch{Copy-Item -LiteralPath $source -Destination $target -Force -ErrorAction Stop}}}
function Invoke-RemoteSubscriptionPass([object[]]$profiles,[int]$TimeoutSeconds=25,[string]$Route='direct',[string]$ProgressLabel='正在更新订阅',[switch]$KeepProgress){
 $targets=@($profiles|Where-Object{$_ -and [string]$_.url -match '^https?://'});if(!$targets.Count){return [pscustomobject]@{Success=0;Failed=0;Skipped=0}};if(!(Test-Path -LiteralPath $Core)){throw '未找到 mihomo.exe，无法通过 Mihomo 更新订阅。'}
  $tempDir=Join-Path $Root 'runtime\subscription-updater';[IO.Directory]::CreateDirectory($tempDir)|Out-Null;$runId=[guid]::NewGuid().ToString('N');$dataDir=Join-Path $tempDir ('data-'+$runId);[IO.Directory]::CreateDirectory($dataDir)|Out-Null;New-UpdaterGeoAssets $dataDir;$configPath=Join-Path $tempDir ('config-'+$runId+'.yaml');$stdout=Join-Path $tempDir ('updater-'+$runId+'.out.log');$stderr=Join-Path $tempDir ('updater-'+$runId+'.err.log');$process=$null;$catalog=Get-SubscriptionCatalog;$jobMap=@();$oldCacheFile=$script:CacheFile
 try{
   $providers=New-Object 'System.Collections.Generic.List[string]';$keys=New-Object 'System.Collections.Generic.List[string]';$hosts=New-Object 'System.Collections.Generic.List[string]';$exclude=Get-NonNodeNamePattern;$excludeJson=ConvertTo-Json -InputObject $exclude -Compress;$index=0
    $seedPath=Join-Path $dataDir 'seed.yaml';$seedProfile=Get-ActiveSubscription $catalog;$seedSource='';$seedSection=$null
    if($Route -eq 'proxy'){
     if($seedProfile){if($seedProfile.url){$null=Set-SubscriptionCachePath ([string]$seedProfile.url);$seedSource=$script:CacheFile}elseif($seedProfile.path){$seedSource=Get-ActiveNodePath}}
     $seedCandidates=@($seedSource,$Nodes)|Where-Object{$_}|Select-Object -Unique
     foreach($candidatePath in $seedCandidates){if(!(Test-Path -LiteralPath $candidatePath -PathType Leaf)){continue};try{$candidateSection=Get-ProxySection $candidatePath;if($candidateSection.Count -gt 0){$seedSection=$candidateSection;break}}catch{}}
     if(!$seedSection){throw '代理方式更新找不到可用的本地节点缓存；将尝试直连更新。'}
     [IO.File]::WriteAllLines($seedPath,$seedSection.Lines,[Text.UTF8Encoding]::new($false))
    }else{[IO.File]::WriteAllText($seedPath,"proxies: []`n",[Text.UTF8Encoding]::new($false))}
   # Mihomo initializes HTTP providers during core startup. Select a cached node
   # in the provider itself, before the first request, instead of switching the
   # PROXY group after startup (which was too late and caused DNS/proxy loops).
   $updaterProxy='DIRECT'
   if($Route -eq 'proxy'){
    $seedText=[IO.File]::ReadAllText($seedPath,[Text.Encoding]::UTF8);$saved=Get-SelectedNodeMap;$activeId=Get-ActiveSubscriptionId;$selection=$saved.nodes.PSObject.Properties[$activeId];$wanted=if($selection){[string]$selection.Value}else{''};$cachedNames=New-Object 'System.Collections.Generic.List[string]'
    foreach($match in [regex]::Matches($seedText,'(?m)^\s*(?:-\s*)?(?:\{\s*)?name:\s*(?<name>''(?:[^'']|'''')*''|"(?:[^"]|"")*"|[^,}\r\n#]+)')){$candidate=$match.Groups['name'].Value.Trim();if($candidate.StartsWith('"') -and $candidate.EndsWith('"')){try{$candidate=[string](ConvertFrom-Json -InputObject $candidate)}catch{$candidate=$candidate.Trim('"')}}elseif($candidate.StartsWith("'") -and $candidate.EndsWith("'")){$candidate=$candidate.Substring(1,$candidate.Length-2).Replace("''","'")};if($candidate -and $candidate -notmatch $exclude -and !$cachedNames.Contains($candidate)){$cachedNames.Add($candidate)}}
    if($wanted -and $cachedNames.Contains($wanted)){$updaterProxy=$wanted}elseif($cachedNames.Count){$updaterProxy=$cachedNames[0]}else{throw '代理方式更新需要至少一个已缓存节点；请先成功更新一次订阅或执行直连更新。'}
   }elseif($Route -eq 'direct'){
    $directUrl=Get-SubscriptionDirectProxyUrl
    if($directUrl){
     $updaterProxy='lighttunnel-direct-upstream'
     $directPort=([uri]$directUrl).Port
     $seed=@('proxies:',"  - name: $updaterProxy",'    type: http','    server: 127.0.0.1',"    port: $directPort")
     [IO.File]::WriteAllLines($seedPath,[string[]]$seed,[Text.UTF8Encoding]::new($false))
    }
   }
   # Put cached nodes in the main config, so provider startup can resolve the
   # selected proxy before file providers initialize. Keep the seed provider
   # empty to avoid loading duplicate node names into the PROXY group.
   [IO.File]::WriteAllText((Join-Path $dataDir 'empty.yaml'),"proxies: []`n",[Text.UTF8Encoding]::new($false));$seedProvider=@('    type: file','    path: ./empty.yaml','    health-check:','      enable: false')
   foreach($profile in $targets){$index++;$key='update_{0}' -f $index;$null=Set-SubscriptionCachePath ([string]$profile.url);$destinationCache=$script:CacheFile;$tempCacheDir=Join-Path $dataDir 'subscriptions';[IO.Directory]::CreateDirectory($tempCacheDir)|Out-Null;$tempCache=Join-Path $tempCacheDir (Split-Path -Leaf $destinationCache);$providerPath='./subscriptions/'+(Split-Path -Leaf $tempCache);$providerPathYaml=ConvertTo-Json -InputObject $providerPath -Compress;$urlJson=ConvertTo-Json -InputObject ([string]$profile.url) -Compress;$providers.Add(('  {0}:' -f $key));$providers.Add('    type: http');$providers.Add(('    url: {0}' -f $urlJson));$providers.Add(('    path: {0}' -f $providerPathYaml));$providers.Add('    interval: 86400');$providers.Add(('    proxy: {0}' -f (ConvertTo-Json -InputObject $updaterProxy -Compress)));$providers.Add('    health-check:');$providers.Add('      enable: false');$keys.Add($key);try{$hostName=([uri][string]$profile.url).IdnHost.ToLowerInvariant();if($hostName -and $hostName -notmatch '^[0-9.]+$' -and $hostName -notmatch ':' -and !$hosts.Contains($hostName)){$hosts.Add($hostName)}}catch{};$jobMap+=,[pscustomobject]@{Profile=$profile;Key=$key;Path=$destinationCache;TempPath=$tempCache}}
  $yaml=[IO.File]::ReadAllText($ConfigTemplate,[Text.Encoding]::UTF8);$marker='    # @SUBSCRIPTION_PROVIDER@';if(!$yaml.Contains($marker)){throw 'Subscription provider marker is missing from config\config.yaml.'};$providerEntries=@($seedProvider)+@($providers.ToArray());$yaml=$yaml.Replace($marker,($providerEntries -join [Environment]::NewLine));$rootProxySection=[IO.File]::ReadAllText($seedPath,[Text.Encoding]::UTF8).TrimEnd();if(!$rootProxySection.StartsWith('proxies:')){throw '无法从缓存订阅构造代理出口。'};$yaml=$yaml.Replace('proxy-providers:',($rootProxySection+[Environment]::NewLine+'proxy-providers:'));if($Route -eq 'proxy'){$proxyJson=ConvertTo-Json -InputObject $updaterProxy -Compress;$yaml=$yaml.Replace('      - REJECT',('      - REJECT'+[Environment]::NewLine+'      - '+$proxyJson))};$dnsMarker='    # @SUBSCRIPTION_DNS_BOOTSTRAP@';if(!$yaml.Contains($dnsMarker)){throw 'Subscription DNS bootstrap marker is missing from config\config.yaml.'};$bootstrapEntries=New-Object 'System.Collections.Generic.List[string]';foreach($hostName in $hosts){$bootstrapEntries.Add(("    '{0}':" -f $hostName));$bootstrapEntries.Add('      - system')};$yaml=$yaml.Replace($dnsMarker,($bootstrapEntries -join [Environment]::NewLine))
   $policyBlock='';if($bootstrapEntries.Count){$policyBlock='  nameserver-policy:'+[Environment]::NewLine+($bootstrapEntries -join [Environment]::NewLine)+[Environment]::NewLine};$yaml=[regex]::Replace($yaml,'(?ms)^  nameserver-policy:\r?\n.*?(?=^[A-Za-z0-9_-]+\s*:|\z)',[System.Text.RegularExpressions.MatchEvaluator]{param($m)$policyBlock},1);$yaml=[regex]::Replace($yaml,'(?ms)^rules:\r?\n.*?(?=^[A-Za-z0-9_-]+\s*:|\z)','rules:'+ [Environment]::NewLine+'  - MATCH,DIRECT'+[Environment]::NewLine,1)
   $apiPort=Get-FreeTcpPort;$dnsPort=Get-FreeTcpPort;$yaml=[regex]::Replace($yaml,'(?m)^external-controller:\s*127\.0\.0\.1:\d+','external-controller: 127.0.0.1:'+ $apiPort);$yaml=[regex]::Replace($yaml,'(?m)^  listen:\s*127\.0\.0\.1:\d+','  listen: 127.0.0.1:'+ $dnsPort,1);$yaml=[regex]::Replace($yaml,'(?m)(^tun:\r?\n\s+enable:\s*)true','$1false');$yaml=[regex]::Replace($yaml,'(?m)^  (?:proxy-server-nameserver|direct-nameserver):\r?\n',{param($m)$m.Value+'    - system'+[Environment]::NewLine});$yaml=[regex]::Replace($yaml,'(?m)^  direct-nameserver-follow-policy:\s*false','  direct-nameserver-follow-policy: true');[IO.File]::WriteAllText($configPath,$yaml,[Text.UTF8Encoding]::new($false))
   $deadline=[datetime]::UtcNow.AddSeconds($TimeoutSeconds);Set-OperationStage $ProgressLabel;$argumentLine='-d "{0}" -f "{1}"' -f $dataDir,$configPath;$process=Start-Process -FilePath $Core -ArgumentList $argumentLine -WorkingDirectory $Root -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr;$apiBase='http://127.0.0.1:{0}' -f $apiPort;$readyDeadline=[datetime]::UtcNow.AddSeconds([Math]::Min(15,$TimeoutSeconds));if($readyDeadline -gt $deadline){$readyDeadline=$deadline};$ready=$false
  while([datetime]::UtcNow -lt $readyDeadline){if($process.HasExited){break};try{$null=Invoke-ControllerRequest $apiBase '/version' 'GET' 1;$ready=$true;break}catch{};Pulse-OperationProgress;Start-Sleep -Milliseconds 150};if(!$ready){$reason='本机控制端口未就绪';$tail='';try{$stderrTail=Get-Utf8Tail $stderr 30|Out-String;$stdoutTail=Get-Utf8Tail $stdout 30|Out-String;$tail=('ExitCode: {0}{1}{2}{3}{4}' -f $(if($process.HasExited){$process.ExitCode}else{'running'}),[Environment]::NewLine,$stdoutTail,[Environment]::NewLine,$stderrTail);if($tail -match '(?i)address already in use|only one usage of each socket address'){$reason='临时 DNS 或控制端口被占用'}elseif($tail -match '(?i)yaml|unmarshal|decode|proxy provider|provider.*not found|path is not subpath'){$reason='临时订阅配置不兼容'}elseif($process.HasExited){$reason='Mihomo 核心启动失败'};$safeTail=$tail;foreach($targetProfile in $targets){if($targetProfile.url){$safeTail=$safeTail.Replace([string]$targetProfile.url,'[subscription URL redacted]')}};$diagnosticPath=Join-Path $tempDir 'last-error.log';[IO.File]::WriteAllText($diagnosticPath,$safeTail,[Text.UTF8Encoding]::new($false))}catch{};throw ('Mihomo 订阅更新进程未能启动：{0}。诊断日志：runtime\subscription-updater\last-error.log' -f $reason)}
   $requests=New-Object 'System.Collections.Generic.List[object]'
   foreach($job in $jobMap){
    $initial=$null
    try{$remainingSeconds=[Math]::Max(1,[int][Math]::Ceiling(($deadline-[datetime]::UtcNow).TotalSeconds));$initial=Invoke-ControllerRequest $apiBase ('/providers/proxies/'+[uri]::EscapeDataString($job.Key)) 'GET' $remainingSeconds}catch{}
    $initialCount=0;if($initial){$initialCount=@($initial.proxies).Count}
    if($initialCount -gt 0){$requests.Add([pscustomobject]@{Job=$job;Request=$null;Async=$null;Done=$true;Success=$true;Info=$initial.subscriptionInfo;Error=''});continue}
    try{$request=[Net.HttpWebRequest]::Create($apiBase+'/providers/proxies/'+[uri]::EscapeDataString($job.Key));$request.Proxy=$null;$request.Method='PUT';$request.Timeout=$TimeoutSeconds*1000;$request.ReadWriteTimeout=$TimeoutSeconds*1000;$async=$request.BeginGetResponse($null,$null);$requests.Add([pscustomobject]@{Job=$job;Request=$request;Async=$async;Done=$false;Success=$false;Info=$null;Error=''})}catch{$requests.Add([pscustomobject]@{Job=$job;Request=$null;Async=$null;Done=$true;Success=$false;Info=$null;Error='Mihomo 请求更新失败'})}
   }
   $pending=$true;while($pending -and [datetime]::UtcNow -lt $deadline){$pending=$false;foreach($item in $requests){if($item.Done){continue};if($item.Async.AsyncWaitHandle.WaitOne(0)){try{$response=$item.Request.EndGetResponse($item.Async);$response.Dispose();$provider=Invoke-ControllerRequest $apiBase ('/providers/proxies/'+[uri]::EscapeDataString($item.Job.Key)) 'GET' ([Math]::Max(1,[int][Math]::Ceiling(($deadline-[datetime]::UtcNow).TotalSeconds)));if(@($provider.proxies).Count -gt 0){$item.Success=$true;$item.Info=$provider.subscriptionInfo}else{$item.Error='服务商未返回可用节点'}}catch{$detail=[string]$_.Exception.Message;$inner=$_.Exception;while($inner.InnerException){$inner=$inner.InnerException};if($inner -is [Net.WebException] -and $inner.Response){try{$responseStream=$inner.Response.GetResponseStream();$reader=[IO.StreamReader]::new($responseStream);try{$body=$reader.ReadToEnd()}finally{$reader.Dispose()};if($body){$detail+='；响应：'+$body}}catch{}};foreach($targetProfile in $targets){if($targetProfile.url){$detail=$detail.Replace([string]$targetProfile.url,'[subscription URL redacted]')}};$item.Error=$detail};$item.Done=$true}else{$pending=$true}};if($pending){Pulse-OperationProgress;Start-Sleep -Milliseconds 100}}
  foreach($item in $requests){if(!$item.Done){try{$item.Request.Abort()}catch{};$item.Done=$true;$item.Error='Mihomo 拉取超时'}}
  $success=0;$failed=0;$failedProfiles=@();$succeededProfiles=@();foreach($item in $requests){$profile=@($catalog.subscriptions|Where-Object{[string]$_.id -eq [string]$item.Job.Profile.id}|Select-Object -First 1);if($item.Success){if(Test-Path -LiteralPath $item.Job.TempPath){$metadata=Get-SubscriptionDocumentMetadata $item.Job.TempPath ([DateTimeOffset]::Now);$item.Info=Merge-SubscriptionDocumentMetadata $item.Info $metadata;if($item.Info){Set-ObjectValue $item.Job.Profile 'quotaInfo' $item.Info;Set-ObjectValue $item.Job.Profile 'infoUpdatedAt' ([datetime]::UtcNow.ToString('o'))};Install-SubscriptionCacheAtomically $item.Job.TempPath $item.Job.Path};$success++;$succeededProfiles+=,$item.Job.Profile;$stamp=[datetime]::UtcNow.ToString('o');Set-ObjectValue $item.Job.Profile 'lastSuccess' $stamp;Set-ObjectValue $item.Job.Profile 'lastError' '';if($item.Info){Set-ObjectValue $item.Job.Profile 'infoUpdatedAt' $stamp;Set-ObjectValue $item.Job.Profile 'quotaInfo' $item.Info};if($profile.Count){Set-ObjectValue $profile[0] 'lastSuccess' $stamp;Set-ObjectValue $profile[0] 'lastError' '';if($item.Info){Set-ObjectValue $profile[0] 'infoUpdatedAt' $stamp;Set-ObjectValue $profile[0] 'quotaInfo' $item.Info}}}else{$failed++;$failedProfiles+=,$item.Job.Profile;if($profile.Count){Set-ObjectValue $profile[0] 'lastError' $(if($item.Error){$item.Error}else{'Mihomo 拉取失败'})}}}
   if($failed){$diagnostic=@();foreach($item in $requests){if(!$item.Success){$detail=if($item.Error){[string]$item.Error}else{'Unknown update failure'};$diagnostic+=('{0} route; {1}: {2}' -f $Route,$item.Job.Profile.name,$detail)}};$diagnosticPath=Join-Path $tempDir 'last-error.log';[IO.File]::AppendAllText($diagnosticPath,(($diagnostic -join [Environment]::NewLine)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false));foreach($logFile in @($stdout,$stderr)){if(Test-Path -LiteralPath $logFile){$tail=@(Get-Utf8Tail $logFile 30);foreach($targetProfile in $targets){if($targetProfile.url){for($i=0;$i -lt $tail.Count;$i++){$tail[$i]=$tail[$i].Replace([string]$targetProfile.url,'[subscription URL redacted]')}}};if($tail.Count){[IO.File]::AppendAllText($diagnosticPath,(($tail -join [Environment]::NewLine)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))}}}};Save-SubscriptionCatalog $catalog;return [pscustomobject]@{Success=$success;Failed=$failed;Skipped=0;FailedProfiles=@($failedProfiles);SucceededProfiles=@($succeededProfiles)}
 }finally{if($requests){foreach($item in $requests){if(!$item.Done -and $item.Request){try{$item.Request.Abort()}catch{}}}};if($process -and !$process.HasExited){Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue;try{$process.WaitForExit(3000)}catch{}};$script:CacheFile=$oldCacheFile;foreach($file in @($configPath,$stdout,$stderr)){if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue}};if(Test-Path -LiteralPath $dataDir){Remove-Item -LiteralPath $dataDir -Recurse -Force -ErrorAction SilentlyContinue};if($KeepProgress){$script:ProgressHandoffActive=$true}else{Clear-OperationProgress}}
}
function Get-SubscriptionUpdateKey($profile){$id=[string]$profile.id;if($id){return ('id:'+ $id)};return ('url:'+([string]$profile.url).Trim().ToLowerInvariant())}
function Merge-SubscriptionUpdateResults([object[]]$Targets,[object[]]$Results){$successKeys=@{};foreach($result in $Results){foreach($profile in @($result.SucceededProfiles)){if($profile){$successKeys[(Get-SubscriptionUpdateKey $profile)]=$true}}};$successProfiles=@();$failedProfiles=@();foreach($profile in $Targets){if($successKeys.ContainsKey((Get-SubscriptionUpdateKey $profile))){$successProfiles+=,$profile}else{$failedProfiles+=,$profile}};return [pscustomobject]@{Success=$successProfiles.Count;Failed=$failedProfiles.Count;Skipped=0;FailedProfiles=$failedProfiles;SucceededProfiles=$successProfiles}}
function Get-MainCoreSubscriptionContext{
 $context=[pscustomobject]@{Eligible=$false;ProxyUrl='';UserAgent='mihomo'}
 $port=0;try{if(Test-Path -LiteralPath $MainProxyPortFile){$port=[int]([IO.File]::ReadAllText($MainProxyPortFile).Trim())}}catch{}
 if($port -lt 1 -or $port -gt 65535){return $context}

 try{$coreVersion=Get-Api '/version' 2}catch{return $context}
 $mode='rule';try{$mode=([string](Get-Api '/configs' 3).mode).ToLowerInvariant()}catch{return $context};$proxyMode=($mode -eq 'rule')
 if($mode -eq 'global'){try{$proxyMode=([string](Get-Api '/proxies/GLOBAL' 3).now -eq 'PROXY')}catch{}}
 if(!$proxyMode){return $context}
 try{$provider=Get-Api '/providers/proxies/subscription' 3;if([string]$provider.vehicleType -ne 'File'){return $context}}catch{return $context}
 try{$version=[string]$coreVersion.version;if($version -match '(\d+\.\d+(?:\.\d+)*)'){$context.UserAgent='mihomo/'+$Matches[1]}}catch{}
 $context.ProxyUrl=('http://127.0.0.1:{0}' -f $port);$context.Eligible=$true;return $context
}
function Invoke-MainCoreSubscriptionPass([object[]]$profiles,[int]$TimeoutSeconds=7,[string]$Route='proxy',[string]$ProgressLabel='正在更新订阅'){
 $targets=@($profiles|Where-Object{$_ -and [string]$_.url -match '^https?://'});$empty=[pscustomobject]@{Eligible=$false;Success=0;Failed=0;SucceededProfiles=@();FailedProfiles=@()};if(!$targets.Count){return $empty}
 $context=if($Route -eq 'proxy'){Get-MainCoreSubscriptionContext}else{[pscustomobject]@{Eligible=$true;ProxyUrl=(Get-SubscriptionDirectProxyUrl);UserAgent='mihomo'}}
 if(!$context.Eligible){return $empty}
 $proxyUrl=$context.ProxyUrl;$userAgent=if($context.UserAgent){$context.UserAgent}else{'mihomo'}
 $tempDir=Join-Path $Root 'runtime\subscription-updater';[IO.Directory]::CreateDirectory($tempDir)|Out-Null;$oldCacheFile=$script:CacheFile;$catalog=Get-SubscriptionCatalog;$jobs=New-Object 'System.Collections.Generic.List[object]';$workers=New-Object 'System.Collections.Generic.List[object]';$succeededProfiles=@();$failedProfiles=@();$script:LastMainSubscriptionPassErrors=@();$pool=$null
 $downloadTask={
  param([string]$RequestUrl,[string]$ProxyUrl,[string]$OutputPath,[int]$TimeoutSec,[string]$Agent)
  $response=$null;$inputStream=$null;$outputStream=$null
  try{
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;[Net.ServicePointManager]::DefaultConnectionLimit=16
   $request=[Net.HttpWebRequest]::Create($RequestUrl);$request.Method='GET';$request.UserAgent=$Agent;$request.Accept='*/*';$request.Timeout=[Math]::Max(1,$TimeoutSec)*1000;$request.ReadWriteTimeout=[Math]::Max(1,$TimeoutSec)*1000;$request.AllowAutoRedirect=$true;$request.AutomaticDecompression=([Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate)
   if($ProxyUrl){$request.Proxy=[Net.WebProxy]::new($ProxyUrl)}else{$request.Proxy=$null}
   $response=$request.GetResponse();$inputStream=$response.GetResponseStream();$outputStream=[IO.File]::Open($OutputPath,[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::None);$inputStream.CopyTo($outputStream);$outputStream.Flush();$length=$outputStream.Length;$userInfo=[string]$response.Headers['subscription-userinfo'];$contentDisposition=[string]$response.Headers['Content-Disposition'];$profileTitle=[string]$response.Headers['profile-title'];return [pscustomobject]@{Success=$true;Length=[long]$length;UserInfo=$userInfo;ContentDisposition=$contentDisposition;ProfileTitle=$profileTitle;Error=''}
  }catch{return [pscustomobject]@{Success=$false;Length=0;UserInfo='';Error=[string]$_.Exception.Message}}
  finally{if($outputStream){$outputStream.Dispose()};if($inputStream){$inputStream.Dispose()};if($response){$response.Dispose()}}
 }
 try{
  Set-OperationStage $ProgressLabel;$maximumWorkers=[Math]::Min(8,$targets.Count);$pool=[System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1,$maximumWorkers);$pool.Open();$deadline=[datetime]::UtcNow.AddSeconds([Math]::Max(1,$TimeoutSeconds))
  foreach($profile in $targets){$null=Set-SubscriptionCachePath ([string]$profile.url);$cachePath=$script:CacheFile;$tempPath=Join-Path $tempDir ('main-{0}.download' -f [guid]::NewGuid().ToString('N'));$worker=[PowerShell]::Create();$worker.RunspacePool=$pool;$null=$worker.AddScript($downloadTask.ToString()).AddArgument([string]$profile.url).AddArgument([string]$proxyUrl).AddArgument([string]$tempPath).AddArgument([int]$TimeoutSeconds).AddArgument([string]$userAgent);$handle=$worker.BeginInvoke();$job=[pscustomobject]@{Profile=$profile;CachePath=$cachePath;TempPath=$tempPath;Worker=$worker;Handle=$handle;Done=$false;Result=$null};$jobs.Add($job);$workers.Add($worker)}
  $pending=$true
  while($pending -and [datetime]::UtcNow -lt $deadline){$pending=$false;foreach($job in $jobs){if($job.Done){continue};if($job.Handle.IsCompleted){try{$output=@($job.Worker.EndInvoke($job.Handle));if($output.Count){$job.Result=$output[$output.Count-1]}}catch{$job.Result=[pscustomobject]@{Success=$false;Length=0;UserInfo='';Error=[string]$_.Exception.Message}};$job.Done=$true}else{$pending=$true}};if($pending){Pulse-OperationProgress;Start-Sleep -Milliseconds 75}}
  foreach($job in $jobs){if(!$job.Done){try{$job.Worker.Stop()}catch{};$job.Result=[pscustomobject]@{Success=$false;Length=0;UserInfo='';Error='订阅请求超时'};$job.Done=$true}}
  foreach($job in $jobs){$errorText='';$valid=$false
   try{if($job.Result -and $job.Result.Success -and [long]$job.Result.Length -ge 128 -and (Test-Path -LiteralPath $job.TempPath -PathType Leaf)){$section=Get-ProxySection $job.TempPath;$valid=($section.Count -gt 0)};if(!$valid){$errorText=if($job.Result -and $job.Result.Error){[string]$job.Result.Error}else{'订阅内容无效或没有可用节点'}}}catch{$errorText=[string]$_.Exception.Message}
   $stored=@($catalog.subscriptions|Where-Object{(Get-SubscriptionUpdateKey $_) -eq (Get-SubscriptionUpdateKey $job.Profile)}|Select-Object -First 1)
   if($valid){try{$metadata=Get-SubscriptionDocumentMetadata $job.TempPath ([DateTimeOffset]::Now);Install-SubscriptionCacheAtomically $job.TempPath $job.CachePath;$stamp=[datetime]::UtcNow.ToString('o');if(!$stored.Count){$suggestedName=Get-SubscriptionNameFromResponseHeaders ([string]$job.Result.ContentDisposition) ([string]$job.Result.ProfileTitle);if($suggestedName){$job.Profile|Add-Member -NotePropertyName SuggestedName -NotePropertyValue $suggestedName -Force}};$succeededProfiles+=,$job.Profile;$info=[ordered]@{};if($job.Profile.quotaInfo){foreach($property in $job.Profile.quotaInfo.PSObject.Properties){$info[$property.Name]=$property.Value}};if($job.Result.UserInfo){foreach($match in [regex]::Matches([string]$job.Result.UserInfo,'(?i)(upload|download|total|expire|reset)=([0-9]+)')){$info[$match.Groups[1].Value]=$match.Groups[2].Value}};$mergedInfo=Merge-SubscriptionDocumentMetadata ([pscustomobject]$info) $metadata;Set-ObjectValue $job.Profile 'lastSuccess' $stamp;Set-ObjectValue $job.Profile 'lastError' '';if($mergedInfo){Set-ObjectValue $job.Profile 'quotaInfo' $mergedInfo;Set-ObjectValue $job.Profile 'infoUpdatedAt' $stamp};if($stored.Count){Set-ObjectValue $stored[0] 'lastSuccess' $stamp;Set-ObjectValue $stored[0] 'lastError' '';if($mergedInfo){Set-ObjectValue $stored[0] 'quotaInfo' $mergedInfo;Set-ObjectValue $stored[0] 'infoUpdatedAt' $stamp}}}catch{$valid=$false;$errorText=[string]$_.Exception.Message}}
   if(!$valid){$failedProfiles+=,$job.Profile;if($job.Profile.url){$errorText=$errorText.Replace([string]$job.Profile.url,'[subscription URL redacted]')};$script:LastMainSubscriptionPassErrors+=('{0}: {1}' -f [string]$job.Profile.name,$errorText);if($stored.Count){Set-ObjectValue $stored[0] 'lastError' $errorText}}
  }
  if($catalog){Save-SubscriptionCatalog $catalog};return [pscustomobject]@{Eligible=($Route -ne 'proxy' -or $context.Eligible);Success=$succeededProfiles.Count;Failed=$failedProfiles.Count;SucceededProfiles=@($succeededProfiles);FailedProfiles=@($failedProfiles)}
 }finally{
  foreach($job in $jobs){if($job.Handle -and !$job.Handle.IsCompleted){try{$job.Worker.Stop()}catch{}}};foreach($worker in $workers){try{$worker.Dispose()}catch{}};if($pool){try{$pool.Close();$pool.Dispose()}catch{}};foreach($job in $jobs){if($job.TempPath -and (Test-Path -LiteralPath $job.TempPath)){Remove-Item -LiteralPath $job.TempPath -Force -ErrorAction SilentlyContinue}};$script:CacheFile=$oldCacheFile
 }
}
function Update-RemoteSubscriptions([object[]]$profiles,[int]$TimeoutSeconds=50,[string]$ProgressLabel='正在更新订阅',[switch]$KeepProgress){
 $targets=@();$targetKeys=@{};foreach($profile in @($profiles|Where-Object{$_ -and [string]$_.url -match '^https?://'})){$key=Get-SubscriptionUpdateKey $profile;if(!$targetKeys.ContainsKey($key)){$targetKeys[$key]=$true;$targets+=,$profile}};if(!$targets.Count){return [pscustomobject]@{Success=0;Failed=0;Skipped=0;FailedProfiles=@();SucceededProfiles=@()}}
 Set-OperationStage $ProgressLabel
 $tempDir=Join-Path $Root 'runtime\subscription-updater';[IO.Directory]::CreateDirectory($tempDir)|Out-Null;Remove-Item -LiteralPath (Join-Path $tempDir 'last-error.log') -Force -ErrorAction SilentlyContinue
 $phaseTimeout=if($TimeoutSeconds -le 7){7}else{[Math]::Max(1,[int][Math]::Ceiling($TimeoutSeconds/2))}
  $results=New-Object 'System.Collections.Generic.List[object]';$mainErrors=New-Object 'System.Collections.Generic.List[string]';$proxyResult=$null;$mainPass=$false
  try{$proxyResult=Invoke-MainCoreSubscriptionPass $targets $phaseTimeout 'proxy' $ProgressLabel;$mainPass=[bool]$proxyResult.Eligible;if($mainPass){$results.Add($proxyResult);foreach($line in @($script:LastMainSubscriptionPassErrors)){$mainErrors.Add([string]$line)}}}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$mainPass=$false}
  if(!$mainPass){try{$proxyResult=Invoke-RemoteSubscriptionPass $targets $phaseTimeout 'proxy' $ProgressLabel -KeepProgress;$results.Add($proxyResult)}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$detail=[string]$_.Exception.Message;foreach($targetProfile in $targets){if($targetProfile.url){$detail=$detail.Replace([string]$targetProfile.url,'[subscription URL redacted]')}};[IO.File]::AppendAllText((Join-Path $tempDir 'last-error.log'),("proxy setup: {0}{1}" -f $detail,[Environment]::NewLine),[Text.UTF8Encoding]::new($false));$proxyResult=[pscustomobject]@{Success=0;Failed=$targets.Count;Skipped=0;FailedProfiles=@($targets);SucceededProfiles=@()};$results.Add($proxyResult)}}
  $remaining=@($proxyResult.FailedProfiles)
  if($remaining.Count -and $mainPass){$directResult=$null;try{$directResult=Invoke-MainCoreSubscriptionPass $remaining $phaseTimeout 'direct' $ProgressLabel;$results.Add($directResult);foreach($line in @($script:LastMainSubscriptionPassErrors)){$mainErrors.Add([string]$line)}}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$directResult=[pscustomobject]@{Success=0;Failed=$remaining.Count;FailedProfiles=@($remaining);SucceededProfiles=@()};$results.Add($directResult)};$remaining=@($directResult.FailedProfiles)}
  elseif($remaining.Count){$directResult=$null;try{$directResult=Invoke-RemoteSubscriptionPass $remaining $phaseTimeout 'direct' $ProgressLabel -KeepProgress;$results.Add($directResult)}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$detail=[string]$_.Exception.Message;foreach($targetProfile in $remaining){if($targetProfile.url){$detail=$detail.Replace([string]$targetProfile.url,'[subscription URL redacted]')}};[IO.File]::AppendAllText((Join-Path $tempDir 'last-error.log'),("direct setup: {0}{1}" -f $detail,[Environment]::NewLine),[Text.UTF8Encoding]::new($false));$directResult=[pscustomobject]@{Success=0;Failed=$remaining.Count;FailedProfiles=@($remaining);SucceededProfiles=@()};$results.Add($directResult)};$remaining=@($directResult.FailedProfiles)}
  if($mainPass -and $remaining.Count){$fallbackProxy=$null;try{$fallbackProxy=Invoke-RemoteSubscriptionPass $remaining $phaseTimeout 'proxy' $ProgressLabel -KeepProgress;$results.Add($fallbackProxy)}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$fallbackProxy=[pscustomobject]@{Success=0;Failed=$remaining.Count;FailedProfiles=@($remaining);SucceededProfiles=@()};$results.Add($fallbackProxy)};$remaining=@($fallbackProxy.FailedProfiles);if($remaining.Count){try{$fallbackDirect=Invoke-RemoteSubscriptionPass $remaining $phaseTimeout 'direct' $ProgressLabel -KeepProgress;$results.Add($fallbackDirect)}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};$fallbackDirect=[pscustomobject]@{Success=0;Failed=$remaining.Count;FailedProfiles=@($remaining);SucceededProfiles=@()};$results.Add($fallbackDirect)}}}
  $merged=Merge-SubscriptionUpdateResults $targets @($results.ToArray());if($merged.Failed -and $mainErrors.Count){[IO.File]::AppendAllText((Join-Path $tempDir 'last-error.log'),(($mainErrors.ToArray() -join [Environment]::NewLine)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))};if(!$merged.Failed){Remove-Item -LiteralPath (Join-Path $tempDir 'last-error.log') -Force -ErrorAction SilentlyContinue};if(!$KeepProgress){Clear-OperationProgress};return $merged
}
function Reload-UpdatedActiveProvider([object[]]$SucceededProfiles,[int]$TimeoutSeconds=7){$script:SubscriptionReloadNotice='';if(!(Test-MihomoApi)){return $true};$catalog=Get-SubscriptionCatalog;$active=Get-ActiveSubscription $catalog;if(!$active -or (Is-ImportedSubscription $active)){return $true};$wasUpdated=@($SucceededProfiles|Where-Object{([string]$_.id -and [string]$_.id -eq [string]$active.id) -or (!$_.id -and [string]$_.url -ceq [string]$active.url)}).Count -gt 0;if(!$wasUpdated){return $true};try{$provider=Get-Api '/providers/proxies/subscription' 5;if([string]$provider.vehicleType -ne 'File'){$script:SubscriptionReloadNotice='订阅缓存已更新；运行中的旧版 HTTP provider 未重载，请执行 restart 应用新配置。';return $false};$lastError=$null;for($attempt=1;$attempt -le 3;$attempt++){try{Set-Api '/providers/proxies/subscription' 'PUT' $null $TimeoutSeconds;$loaded=Get-Api '/providers/proxies/subscription' $TimeoutSeconds;if(@($loaded.proxies).Count -eq 0){throw 'Mihomo provider 重载后没有可用节点。'};return $true}catch{$lastError=$_.Exception;if($attempt -lt 3){Start-Sleep -Milliseconds (200*$attempt)}}};throw $lastError}catch{$script:SubscriptionReloadNotice=('订阅缓存已更新，但 Mihomo 未能重载当前节点：{0}' -f $_.Exception.Message);return $false}}
function Refresh-AllSubscriptions{
 $script:SubscriptionReloadNotice='';if($script:NoUpdate){return [pscustomobject]@{Success=0;Failed=0;Skipped=0}};$catalog=Get-SubscriptionCatalog;$remote=@($catalog.subscriptions|Where-Object{$_ -and !(Is-ImportedSubscription $_) -and [string]$_.url -match '^https?://'});if(!$remote.Count){return [pscustomobject]@{Success=0;Failed=0;Skipped=@($catalog.subscriptions|Where-Object{Is-ImportedSubscription $_}).Count}};$result=Update-RemoteSubscriptions $remote 7;if(@($result.FailedProfiles).Count){$latest=Get-SubscriptionCatalog;foreach($failedProfile in $result.FailedProfiles){$item=@($latest.subscriptions|Where-Object{[string]$_.id -eq [string]$failedProfile.id}|Select-Object -First 1);if($item.Count){Set-ObjectValue $item[0] 'lastError' '订阅更新失败'}};Save-SubscriptionCatalog $latest};$null=Reload-UpdatedActiveProvider @($result.SucceededProfiles) 7;return $result
}
function Write-ViewFallbackNotice{
 if(!$script:ViewRefreshFailed -and !$script:ViewReloadNotice){return}
 Clear-OperationProgress
 if($script:ViewRefreshFailed){Write-Host '当前订阅更新失败，继续显示 Mihomo 已加载的信息。' -ForegroundColor Gray}
 else{Write-Host $script:ViewReloadNotice -ForegroundColor Gray}
 $script:ViewRefreshFailed=$false;$script:ViewReloadNotice=''
}
function Refresh-ActiveSubscriptionForView([string]$ProgressLabel='正在更新订阅'){
 $script:ViewRefreshFailed=$false;$script:ViewReloadNotice='';$script:SubscriptionReloadNotice=''
 if($script:NoUpdate){return $false}
 try{
  $updated=Invoke-SubscriptionUpdate -Quiet -TimeoutSeconds 7 -ProgressLabel $ProgressLabel -KeepProgress
  $script:ViewReloadNotice=$script:SubscriptionReloadNotice
  return [bool]$updated
 }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
  Clear-OperationProgress;$script:ViewRefreshFailed=$true;return $false
 }
}
function Write-SubscriptionOutcomes([object[]]$items){
 if($script:InteractivePageActive){$script:SubscriptionOutcomeItems=@($items);$script:InteractiveResult='SUB_UPDATE_OUTCOMES';return}
 $wrote=$false;foreach($group in @(@{Status='success';Label='订阅更新成功';Color='#16C60C'},@{Status='failed';Label='订阅更新失败';Color='Red'},@{Status='skipped';Label='跳过';Color='Gray'})){$matches=@($items|Where-Object Status -eq $group.Status);if(!$matches.Count){continue};if($wrote){Write-Host '； ' -NoNewline};for($i=0;$i -lt $matches.Count;$i++){if($i){Write-Host ' ' -NoNewline};Write-Host ('“{0}”' -f $matches[$i].Name) -NoNewline};Write-Host ' ' -NoNewline;Write-TerminalColorText $group.Label $group.Color -NoNewline;Write-Host '。' -NoNewline;$wrote=$true};Write-Host ''
}
function Read-UpdateSubscriptionSelection{
 $catalog=Get-SubscriptionCatalog;$items=@($catalog.subscriptions);if(!$items.Count){throw '当前没有订阅。'}
 Show-SubscriptionChoices $catalog
 while($true){$target=(Read-InteractiveLine '输入订阅序号（可用逗号分隔），输入 a 更新全部').Trim().ToLowerInvariant();if($target -eq 'a' -or $target -eq 'all'){return 'all'};$tokens=@($target -split ',');$valid=$true;foreach($token in $tokens){$value=$token.Trim();if($value -notmatch '^\d+$' -or [int]$value -lt 1 -or [int]$value -gt $items.Count){$valid=$false;break}};if($valid){return $target};Write-InteractiveHost '序号无效，请重新输入。' Red}
}
function Update-Subscriptions([string]$target){
 $catalog=Get-SubscriptionCatalog;$items=@($catalog.subscriptions);if(!$items.Count){throw '当前没有订阅。'}
 if($target -eq 'all'){$selected=@($items)}else{$selected=@();$seen=@{};foreach($token in @($target -split ',')){$numberText=$token.Trim();if($numberText -notmatch '^\d+$' -or [int]$numberText -lt 1 -or [int]$numberText -gt $items.Count){throw '订阅序号无效。请输入序号或逗号分隔的序号列表。'};$number=[int]$numberText;if(!$seen.ContainsKey($number)){$selected+=,$items[$number-1];$seen[$number]=$true}}}
  $script:SubscriptionReloadNotice='';$remote=@($selected|Where-Object{!(Is-ImportedSubscription $_)});$result=[pscustomobject]@{Success=0;Failed=0;SucceededProfiles=@();FailedProfiles=@()};if($remote.Count){$result=Update-RemoteSubscriptions $remote 50};$reloadOk=Reload-UpdatedActiveProvider @($result.SucceededProfiles) 7;$successIds=@($result.SucceededProfiles|ForEach-Object{[string]$_.id});$failedIds=@($result.FailedProfiles|ForEach-Object{[string]$_.id});$outcomes=@();foreach($item in $selected){$status=if(Is-ImportedSubscription $item){'skipped'}elseif($successIds -contains [string]$item.id){'success'}else{'failed'};$outcomes+=,[pscustomobject]@{Name=[string]$item.name;Status=$status}};Write-SubscriptionOutcomes $outcomes;if(!$reloadOk -and $script:SubscriptionReloadNotice){Write-StatusMessage $script:SubscriptionReloadNotice 'Yellow'}
}
function Start-Core([switch]$UseCachedSubscription,[switch]$StartupMaintenanceDone){
 $script:GeoConfigReloaded=$false
 $catalog=Get-SubscriptionCatalog
 if(@($catalog.subscriptions).Count -eq 0){
  Invoke-InteractivePage {Add-SubscriptionInteractive $catalog '' ''}
  $catalog=Get-SubscriptionCatalog
  if(@($catalog.subscriptions).Count -eq 0){throw '尚未添加订阅，无法启动。'}
  # Adding a remote subscription fetches and validates its nodes before it is saved.
  $script:SubscriptionPrepared=$true
 }

 # Return immediately when this instance is already healthy; avoid rebuilding configs,
 # refreshing subscriptions, and checking startup assets on an already running core.
  $existing=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1
  if($existing){if(Test-MihomoApi){Say ("Already running (PID {0})." -f $existing.Id);return};throw ("检测到 Mihomo 进程（PID {0}），但本机 API 无响应。为避免重复启动，请先运行 px stop，再运行 px start。" -f $existing.Id)}
 $apiLive=$false
 try{$null=Get-Api '/version';$apiLive=$true}catch{}
 if($apiLive){Say 'Mihomo is already running; local API responded.';return}

 # Elevate before doing network work or writing generated configs. The parent process
 # therefore does not repeat this work before handing execution to the elevated child.
 Ensure-Admin
 if($script:ElevationRequested){return}

 Install-PendingMihomoCore
 Set-OperationStage '检查 Mihomo 内核文件'
 Ensure-StartupAssets

 Set-OperationStage '准备 Mihomo 启动配置'

  $geoIpPath=Join-Path $DataDir 'GeoIP.dat';$geoSitePath=Join-Path $DataDir 'GeoSite.dat'
 $missingGeoIp=!(Test-StartupAsset $geoIpPath);$missingGeoSite=!(Test-StartupAsset $geoSitePath);$missingEdit=!(Test-StartupAsset $EditExe)

 $useLocalNodes=$false
 if($UseCachedSubscription){
  $cachedSource=Get-SourceValue
  if($cachedSource -match '^https?://'){
   $null=Set-SubscriptionCachePath $cachedSource
   if(!(Test-Path -LiteralPath $CacheFile)){throw '当前订阅没有本地节点缓存，无法先连接再更新。'}
   Import-CachedNodes $CacheFile
   $useLocalNodes=$true
  }
 }
 if($script:NoUpdate -and !$useLocalNodes){
  $cachedSource=Get-SourceValue
  if($cachedSource -match '^https?://'){
   $null=Set-SubscriptionCachePath $cachedSource
   if(!(Test-Path -LiteralPath $CacheFile)){throw '已使用 -noUpdate，但当前订阅没有本地缓存；请先运行 update。'}
   Import-CachedNodes $CacheFile
   $useLocalNodes=$true
  }
 }

 $source=Build-RuntimeConfig -UseLocalNodes:$useLocalNodes
 if(!$script:NoUpdate -and !$script:SubscriptionPrepared -and $source -match '^https?://' -and !$useLocalNodes){
  try{Invoke-SubscriptionUpdate -Quiet -KeepProgress|Out-Null}
  catch{
   if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw}
   if(Test-Path -LiteralPath $CacheFile){Import-CachedNodes $CacheFile;$useLocalNodes=$true;Write-Host '在线更新失败，使用本地订阅缓存启动。' -ForegroundColor Gray}
   else{throw}
  }
 }
 Set-OperationStage '准备 Mihomo 启动配置'
 $nodeFile=if($useLocalNodes){$Nodes}elseif($source -match '^https?://'){$CacheFile}else{Get-ActiveNodePath}
 $nodeCount=0;if(Test-Path -LiteralPath $nodeFile){try{$nodeSection=Get-ProxySection $nodeFile;$nodeCount=[int]$nodeSection.Count}catch{}};if($nodeCount -lt 1){throw '没有可用节点，请更新订阅或检查本地导入文件。'}

 # Another manager instance may have started while assets or subscription were prepared.
  $existing=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1
  if($existing){if(Test-MihomoApi){Say ("Already running (PID {0})." -f $existing.Id);return};throw ("准备启动时发现 Mihomo 进程（PID {0}），但本机 API 无响应；未启动第二个核心。请先运行 px stop，再运行 px start。" -f $existing.Id)}
 try{$null=Get-Api '/version';Say 'Mihomo is already running; local API responded.';return}catch{}

 $startupConfig=Join-Path $Root 'runtime\startup-config.yaml'
 $startupYaml=[IO.File]::ReadAllText($Config,[Text.Encoding]::UTF8)
 $deferredYaml=[regex]::Replace($startupYaml,'(?m)(^tun:\r?\n\s+enable:\s*)true','$1false')
 if($deferredYaml -eq $startupYaml){throw '无法延后启用 TUN。'}
 if($missingGeoIp -or $missingGeoSite){$deferredYaml=Remove-MissingGeoRules $deferredYaml $missingGeoIp $missingGeoSite}
 [IO.File]::WriteAllText($startupConfig,$deferredYaml,[Text.UTF8Encoding]::new($false))
 Set-OperationStage '检查 Mihomo 配置'
 Invoke-CoreConfigTest $startupConfig -QuietSuccess -KeepProgress

 Set-OperationStage '启动 Mihomo 核心'
  $arg='-d "{0}" -f "{1}"' -f $DataDir,$startupConfig
  $p=Invoke-WithMihomoSafePaths { Start-Process -FilePath $Core -ArgumentList $arg -WorkingDirectory $Root -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Root 'logs\mihomo.out.log') -RedirectStandardError (Join-Path $Root 'logs\mihomo.err.log') }
 [IO.File]::WriteAllText($PidFile,[string]$p.Id,[Text.Encoding]::ASCII);Save-SubscriptionListenerPorts $deferredYaml

 Set-OperationStage '等待 Mihomo API 就绪'
  $ready=Wait-CoreController $p
 if(!$ready){if(!$p.HasExited){Stop-Process $p.Id -Force -ErrorAction SilentlyContinue};throw 'Mihomo API 未能启动，请查看 logs\mihomo.err.log。'}

 Set-OperationStage '等待订阅节点加载'
 $records=@()
 for($i=0;$i -lt 10;$i++){
  try{$records=@(Get-NodeRecords);if($records.Count){break}}catch{}
  if($p.HasExited){break}
  Wait-WithProgress 1000 80
 }
 if(!$records.Count -and $source -match '^https?://' -and !$useLocalNodes -and (Test-Path -LiteralPath $CacheFile)){
  Write-Host '订阅节点未加载，正在使用本地缓存重试。' -ForegroundColor Gray
  if(!$p.HasExited){Stop-Process $p.Id -Force -ErrorAction SilentlyContinue}
  Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
  Import-CachedNodes $CacheFile
  $useLocalNodes=$true
  Build-RuntimeConfig -UseLocalNodes|Out-Null
  $startupYaml=[IO.File]::ReadAllText($Config,[Text.Encoding]::UTF8)
  $deferredYaml=[regex]::Replace($startupYaml,'(?m)(^tun:\r?\n\s+enable:\s*)true','$1false')
  if($deferredYaml -eq $startupYaml){throw '无法延后启用 TUN。'}
  [IO.File]::WriteAllText($startupConfig,$deferredYaml,[Text.UTF8Encoding]::new($false))
  Set-OperationStage '检查本地订阅缓存配置'
  Invoke-CoreConfigTest $startupConfig -QuietSuccess -KeepProgress
  Set-OperationStage '使用本地订阅缓存重新启动核心'
   $p=Invoke-WithMihomoSafePaths { Start-Process -FilePath $Core -ArgumentList $arg -WorkingDirectory $Root -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Root 'logs\mihomo.out.log') -RedirectStandardError (Join-Path $Root 'logs\mihomo.err.log') }
  [IO.File]::WriteAllText($PidFile,[string]$p.Id,[Text.Encoding]::ASCII);Save-SubscriptionListenerPorts $deferredYaml
  Set-OperationStage '等待本地缓存核心 API 就绪'
  $ready=Wait-CoreController $p
  if(!$ready){if(!$p.HasExited){Stop-Process $p.Id -Force -ErrorAction SilentlyContinue};throw '本地缓存核心 API 未能启动，请查看 logs\mihomo.err.log。'}
  Set-OperationStage '等待本地缓存节点加载'
  $records=@()
  for($i=0;$i -lt 20;$i++){
   try{$records=@(Get-NodeRecords);if($records.Count){break}}catch{}
   if($p.HasExited){break}
   Wait-WithProgress 1000 80
  }
 }
 if(!$records.Count){
  $diag='接口诊断不可用'
  try{$v=Get-Api '/version';$provider=Get-Api '/providers/proxies/subscription';$all=Get-Api '/proxies';$group=$all.proxies.PROXY;$diag=('API {0}，订阅节点 {1}，代理组节点 {2}' -f $v.version,@($provider.proxies).Count,@($group.all).Count)}catch{}
  Stop-Process $p.Id -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
  throw ("核心已启动但没有加载到可用节点（{0}），TUN 未启用。请检查 logs\mihomo.err.log。" -f $diag)
 }
 Set-PreferredStartupNode $records
 try{Apply-ModeToCore (Get-PreferredMode)}catch{if(!$p.HasExited){Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue};Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue;throw ('无法应用已保存的运行模式：{0}' -f $_.Exception.Message)}

 Set-OperationStage '启用 TUN 并等待路由初始化'
 $cfg=$null
 try{
  $script:ProgressHandoffActive=$true
  Set-Api '/configs' 'PATCH' @{tun=@{enable=$true}}
  for($i=0;$i -lt 40;$i++){
   try{$cfg=Get-Api '/configs';if($cfg.tun.enable){break}}catch{}
   if($p.HasExited){break}
   Wait-WithProgress 250
  }
 }finally{$script:ProgressHandoffActive=$false}
 if(!$cfg -or !$cfg.tun.enable){Stop-Process $p.Id -Force -ErrorAction SilentlyContinue;Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue;Restore-StaleTunRoutes;throw 'TUN 启用失败，核心已停止并检查残留路由；请查看 logs\mihomo.err.log。'}

 # The core is now routing traffic, so missing optional assets can be fetched
 # through the proxy. Keep startup alive if GitHub is unavailable.
 if(!$StartupMaintenanceDone -and !$script:NoUpdate){

  $geoIpReady=Test-StartupAsset $geoIpPath;$geoSiteReady=Test-StartupAsset $geoSitePath
  if(!$geoIpReady -or !$geoSiteReady){
   try{Update-OfficialSources -MissingOnly|Out-Null}catch{}
   $geoIpReady=Test-StartupAsset $geoIpPath;$geoSiteReady=Test-StartupAsset $geoSitePath
   if(!$geoIpReady -or !$geoSiteReady){$script:StartupWarnings.Add('无法获取规则资源文件（GeoIP.dat / GeoSite.dat），本次启动继续使用可用规则；其余未匹配流量仍代理。')}
  }
  if(!(Test-StartupAsset $EditExe)){
   try{$editPlan=Get-OfficialEditPlan -Quiet;Update-OfficialEdit $editPlan|Out-Null}catch{}
   if(!(Test-StartupAsset $EditExe)){$script:StartupWarnings.Add('无法获取 edit.exe；Mihomo 已正常启动。')}
  }
  if(($missingGeoIp -or $missingGeoSite) -and $geoIpReady -and $geoSiteReady -and !$script:GeoConfigReloaded){try{Reload-ActiveConfiguration '正在加载规则资源'|Out-Null}catch{$script:StartupWarnings.Add('规则资源文件已下载，但当前核心未能重载规则；建议执行 restart 后重新加载。')}}
 }
 elseif(!$StartupMaintenanceDone -and $script:NoUpdate){
  if($missingGeoIp -or $missingGeoSite){$script:StartupWarnings.Add('缺少规则资源文件；由于指定了 -noUpdate，本次未下载，未匹配流量仍走代理。')}
  if($missingEdit){$script:StartupWarnings.Add('缺少 edit.exe；由于指定了 -noUpdate，本次未下载。')}
 }
 if($source -match '^https?://'){Set-SavedSourceFingerprint $source}
 $script:LastStartPid=$p.Id
}
function Restore-StaleTunRoutes{
 $routeTask={
  param([string]$SystemRoot)
  $route=Join-Path $SystemRoot 'System32\route.exe';$removed4=$false;$removed6=$false
  $v4=(& $route -4 print 0.0.0.0 2>&1|Out-String)
  if($v4 -match '198\.18\.0\.2'){$out=& $route -4 delete 0.0.0.0 mask 0.0.0.0 198.18.0.2 2>&1;if($LASTEXITCODE -ne 0){return [pscustomobject]@{Success=$false;Error=("Could not remove stale Mihomo IPv4 route: {0}" -f ($out -join ' '));Removed4=$false;Removed6=$false;V4=$v4;V6=''}};$removed4=$true}
  $v6=(& $route -6 print ::/0 2>&1|Out-String)
  if($v6 -match 'fdfe:dcba:9876::2'){$out=& $route -6 delete ::/0 fdfe:dcba:9876::2 2>&1;if($LASTEXITCODE -ne 0){return [pscustomobject]@{Success=$false;Error=("Could not remove stale Mihomo IPv6 route: {0}" -f ($out -join ' '));Removed4=$removed4;Removed6=$false;V4=$v4;V6=$v6}};$removed6=$true}
  $v4=(& $route -4 print 0.0.0.0 2>&1|Out-String);$v6=(& $route -6 print ::/0 2>&1|Out-String)
  return [pscustomobject]@{Success=$true;Error='';Removed4=$removed4;Removed6=$removed6;V4=$v4;V6=$v6}
 }
 if($script:ShowWaitProgress -and !$ElevatedChild){$result=Invoke-BackgroundWithProgress $routeTask '正在恢复 Windows 网络路由' @($env:SystemRoot) -KeepProgress}else{$result=& $routeTask $env:SystemRoot}
 if(!$result){throw '无法读取 Windows 网络路由。'};if(!$result.Success){throw [string]$result.Error}
 if($result.V4 -match '198\.18\.0\.2' -or $result.V6 -match 'fdfe:dcba:9876::2'){throw 'A Mihomo default route remains. Restart Windows or remove the Meta Tunnel default route in an Administrator PowerShell.'}
 $flushTask={try{Clear-DnsClientCache;return $true}catch{return $false}}
 if($script:ShowWaitProgress -and !$ElevatedChild){$dnsFlushed=Invoke-BackgroundWithProgress $flushTask $script:ProgressMessage @() -KeepProgress}else{$dnsFlushed=& $flushTask}
 # The caller prints the single user-facing completion message. Keep route
 # cleanup details out of the progress stream so completed steps do not linger.
}
function Stop-Core{
 $id=$null;$p=$null;if(Test-Path $PidFile){try{$id=[int](Get-Content $PidFile -Raw)}catch{}};if($id){$p=Get-Process -Id $id -ErrorAction SilentlyContinue;if(!(Test-ManagedMihomoProcess $p)){$id=$null;$p=$null}};if(!$id){$p=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{Test-ManagedMihomoProcess $_}|Select-Object -First 1;if($p){$id=$p.Id}}
 Ensure-Admin;if($script:ElevationRequested){return};if(!$id){Remove-Item $PidFile,$MainProxyPortFile,$MainDirectPortFile -Force -ErrorAction SilentlyContinue;Restore-StaleTunRoutes;return};$p=Get-Process -Id $id -ErrorAction SilentlyContinue;if(!(Test-ManagedMihomoProcess $p)){Remove-Item $PidFile,$MainProxyPortFile,$MainDirectPortFile -Force -ErrorAction SilentlyContinue;Restore-StaleTunRoutes;return}
 Set-OperationStage '停止 TUN 并关闭 Mihomo 核心'
 try{$script:ProgressHandoffActive=$true;Set-Api '/configs' 'PATCH' @{tun=@{enable=$false}};for($n=0;$n -lt 15;$n++){Wait-WithProgress 100;if(!(Get-Api '/configs' 1).tun.enable){break}}}catch{Say 'Mihomo 控制接口无响应，正在强制关闭核心。'}finally{$script:ProgressHandoffActive=$false};Stop-Process $id -Force -ErrorAction SilentlyContinue
 Set-OperationStage '等待 Mihomo 退出';for($i=0;$i -lt 20;$i++){if($p.WaitForExit(80)){break};Pulse-OperationProgress};Remove-Item $PidFile,$MainProxyPortFile,$MainDirectPortFile -Force -ErrorAction SilentlyContinue;Set-OperationStage '正在恢复 Windows 网络路由';Restore-StaleTunRoutes
}
function Is-ImportedSubscription($profile){return (!$profile.url -and $profile.path)}
function Get-SubscriptionListSuffix($profile){if(!$profile.quotaInfo){return ''};$stamp=Convert-QuotaDateTime $profile.infoUpdatedAt;if(!$stamp -or ([DateTimeOffset]::Now-$stamp).TotalHours -gt 48){return ''};$parts=Get-SubscriptionStatusParts $profile $profile.quotaInfo;$visible=@($parts.Parts|Where-Object{$_ -ne '永不到期'});if($visible.Count){return ('（{0}）' -f ($visible -join '，'))};return ''}
function Show-SubscriptionChoices($catalog,[switch]$ShowStatus){Write-InteractiveHost '订阅：' Blue;$items=@($catalog.subscriptions);$ordinalWidth=Get-OrdinalDisplayWidth (Format-Ordinal $items.Count);for($i=0;$i -lt $items.Count;$i++){$item=$items[$i];$active=([string]$item.id -eq [string]$catalog.activeId);if($active){Write-InteractiveHost '*' Green -NoNewline}else{Write-InteractiveHost ' ' Gray -NoNewline};$ordinal=Format-Ordinal ($i+1);$ordinalTextWidth=Get-OrdinalDisplayWidth $ordinal;$ordinalPad=[Math]::Max(0,$ordinalWidth-$ordinalTextWidth);$ordinalLeft=[Math]::Ceiling($ordinalPad/2);$ordinalRight=$ordinalPad-$ordinalLeft;Write-InteractiveHost (' '+(' '*$ordinalLeft)+$ordinal+(' '*$ordinalRight)+'  ') DarkGray -NoNewline;$local=Is-ImportedSubscription $item;$nameColor=if($local){'DarkGray'}else{'Gray'};Write-InteractiveHost ([string]$item.name) $nameColor -NoNewline;if($local){Write-InteractiveHost ' *' DarkGray -NoNewline};if($ShowStatus){$suffix=Get-SubscriptionListSuffix $item;if($suffix){Write-InteractiveHost $suffix DarkGray -NoNewline}};if($item.lastError){Write-InteractiveHost ' ×' Red -NoNewline};Write-Host ''}}
function Get-SubscriptionNameFromResponseHeaders([string]$ContentDisposition,[string]$ProfileTitle){
 $candidate=''
 if($ContentDisposition){
  $match=[regex]::Match($ContentDisposition,'(?i)(?:^|;)\s*filename\*\s*=\s*(?<value>[^;]+)')
  if($match.Success){$candidate=$match.Groups['value'].Value.Trim().Trim('"');$candidate=[regex]::Replace($candidate,"^[^']*''",'');try{$candidate=[uri]::UnescapeDataString($candidate)}catch{}}
   if(!$candidate){$match=[regex]::Match($ContentDisposition,'(?i)(?:^|;)\s*filename\s*=\s*(?:"(?<quoted>[^"]*)"|(?<plain>[^;]+))');if($match.Success){if($match.Groups['quoted'].Success){$candidate=$match.Groups['quoted'].Value}else{$candidate=$match.Groups['plain'].Value.Trim().Trim('"')};if($candidate -match '%[0-9a-f]{2}'){try{$candidate=[uri]::UnescapeDataString($candidate)}catch{}}}}
 }
 if(!$candidate -and $ProfileTitle){$candidate=$ProfileTitle.Trim().Trim('"');if($candidate -match '(?i)^base64:'){$encoded=$candidate.Substring(7);try{$candidate=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded))}catch{$candidate=''}};if($candidate -match '%[0-9a-f]{2}'){try{$candidate=[uri]::UnescapeDataString($candidate)}catch{}}}
 if(!$candidate){return ''}
 $candidate=$candidate -replace '[\\/:*?"<>|]',' ';$candidate=($candidate -replace '[\x00-\x1f]','').Trim().TrimEnd('.')
 $candidate=[regex]::Replace($candidate,'(?i)\.(?:yaml|yml|json|txt|conf|conf5|zip)$','')
 if($candidate -match '[\u3400-\u9fff]' -and $candidate.Contains('+')){$candidate=$candidate.Replace('+',' ')}
 return $candidate.Trim()
}
function Get-SubscriptionNameSuggestion([string]$Url){
 $suggestion='';$routes=New-Object 'System.Collections.Generic.List[object]';$uri=$null;try{$uri=[uri]$Url}catch{}
 if($uri){
  try{$context=Get-MainCoreSubscriptionContext;if($context.Eligible -and $context.ProxyUrl){$routes.Add([pscustomobject]@{ProxyUrl=[string]$context.ProxyUrl})}}catch{}
  try{$systemProxy=[Net.WebRequest]::DefaultWebProxy;if($systemProxy -and !$systemProxy.IsBypassed($uri)){$proxyUri=$systemProxy.GetProxy($uri);if($proxyUri -and $proxyUri.AbsoluteUri -ne $uri.AbsoluteUri -and !@($routes|Where-Object ProxyUrl -eq $proxyUri.AbsoluteUri).Count){$routes.Add([pscustomobject]@{ProxyUrl=$proxyUri.AbsoluteUri})}}}catch{}
  if(!@($routes|Where-Object{$_.ProxyUrl -eq ''}).Count){$routes.Add([pscustomobject]@{ProxyUrl=''})}
  $task={param([string]$RequestUrl,[string]$ProxyUrl)
   $response=$null;try{[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;$request=[Net.HttpWebRequest]::Create($RequestUrl);$request.Method='GET';$request.UserAgent='clash-verge/v1.0.0';$request.Timeout=2500;$request.ReadWriteTimeout=2500;$request.AllowAutoRedirect=$true;if($ProxyUrl){$request.Proxy=[Net.WebProxy]::new($ProxyUrl)}else{$request.Proxy=$null};$response=$request.GetResponse();return [pscustomobject]@{ContentDisposition=[string]$response.Headers['Content-Disposition'];ProfileTitle=[string]$response.Headers['profile-title']}}
   catch{return $null}finally{if($response){$response.Dispose()}}
  }
  foreach($route in $routes){$headers=$null;try{$headers=Invoke-BackgroundWithProgress $task '正在下载订阅' @($Url,[string]$route.ProxyUrl) -KeepProgress}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw}};if($headers){$suggestion=Get-SubscriptionNameFromResponseHeaders ([string]$headers.ContentDisposition) ([string]$headers.ProfileTitle);if($suggestion){break};break}}
 }
 if($suggestion){return $suggestion};if(!$uri){return ''}
 try{foreach($pair in ($uri.Query.TrimStart('?') -split '&')){if(!$pair){continue};$parts=$pair -split '=',2;$key=[uri]::UnescapeDataString($parts[0].Replace('+',' '));if($key -match '^(?i:name|remark|title|profile|filename)$' -and $parts.Count -gt 1){$value=[uri]::UnescapeDataString($parts[1].Replace('+',' '));if($value -and $value -notmatch '^[A-Za-z0-9_-]{24,}$'){$suggestion=$value;break}}}}catch{}
 if(!$suggestion){$segment=($uri.AbsolutePath.TrimEnd('/') -split '/')[-1];try{$segment=[uri]::UnescapeDataString($segment)}catch{};if($segment -and $segment -notmatch '(?i)^(?:sub|subscribe|subscription|api|index|download|[A-Za-z0-9_-]{24,})$'){$suggestion=$segment}}
 if(!$suggestion){$suggestion=$uri.IdnHost};$suggestion=[regex]::Replace($suggestion,'(?i)\.(?:yaml|yml|json|txt|conf|zip)$','');$suggestion=($suggestion -replace '[\\/:*?"<>|]',' ').Trim().TrimEnd('.');return $suggestion
}
function Read-SubscriptionUrl{
 # Keep URL entry in the same interactive page. Read-Host temporarily left the
 # alternate screen in Windows PowerShell 5.1, causing a visible screen flash.
 return (Read-InteractiveLine '请输入订阅地址').Trim()
}
function Test-SubscriptionName([string]$name){if(!$name){throw '订阅名称不能为空。'};if((Get-TextDisplayWidth $name) -gt 22){throw '订阅名称最多 22 个显示字符。'};if(@((Get-SubscriptionCatalog).subscriptions|Where-Object{[string]$_.name -eq $name}).Count){throw '订阅名称已存在，请使用不同名称。'}}
function Add-SubscriptionInteractive{param($catalog,[string]$url,[string]$name)
 if($script:NoUpdate){throw '添加远程订阅必须先获取节点；请移除 -noUpdate 后重试。'}
 $url=([string]$url).Trim();$name=([string]$name).Trim();if($name){Test-SubscriptionName $name}
  $id=[guid]::NewGuid().ToString('N');$profile=[pscustomobject]@{id=$id;name=$(if($name){$name}else{'临时订阅'});url='';lastError=''};$oldCacheId=$script:CacheProfileIdOverride;$script:CacheProfileIdOverride=$id;$suggestedName=''
  try{while($true){if(!$url){$url=Read-SubscriptionUrl};$url=$url.Trim();$parsed=$null;if(![uri]::TryCreate($url,[UriKind]::Absolute,[ref]$parsed) -or $parsed.Scheme -notin @('http','https')){Write-InteractiveHost '订阅地址无效，请重新输入。' Red;$url='';continue};if(@((Get-SubscriptionCatalog).subscriptions|Where-Object{[string]$_.url -ceq $url}).Count){Write-InteractiveHost '这个订阅地址已经添加，请换一个地址。' Red;$url='';continue};$profile.url=$url;$result=$null;try{$result=Invoke-InteractiveProgressOperation {Set-OperationStage '正在下载订阅';$download=Update-RemoteSubscriptions @($profile) 50 '正在下载订阅' -KeepProgress;if(!$name -and $download.Success -gt 0){$suggestion='';foreach($succeeded in @($download.SucceededProfiles|Select-Object -First 1)){if($succeeded -and $succeeded.SuggestedName){$suggestion=[string]$succeeded.SuggestedName}};if(!$suggestion){$suggestion=Get-SubscriptionNameSuggestion $url};$download|Add-Member -NotePropertyName SuggestedName -NotePropertyValue $suggestion -Force};$download}}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw}};if($result -and $result.Success -gt 0){$suggestedName=[string]$result.SuggestedName;break};Write-InteractiveHost '订阅获取失败，请重新输入订阅地址。' Red;$url='';$suggestedName=''}}finally{$script:CacheProfileIdOverride=$oldCacheId}
   if(!$name){$initialName=$suggestedName;while($true){$name=(Read-InteractiveLine '请输入订阅名称' $initialName).Trim();try{Test-SubscriptionName $name;break}catch{Write-InteractiveHost $_.Exception.Message Red;$initialName=''}}}else{Test-SubscriptionName $name};$profile.name=$name;$freshCatalog=Get-SubscriptionCatalog;$freshCatalog.subscriptions=@($freshCatalog.subscriptions)+@($profile);$activeExists=@($freshCatalog.subscriptions|Where-Object{[string]$_.id -eq [string]$freshCatalog.activeId}).Count -gt 0;if(!$activeExists){$freshCatalog.activeId=$id};Save-SubscriptionCatalog $freshCatalog;$script:InteractiveResult=("已添加订阅：{0}。" -f $name)
}
function Remove-SubscriptionFileWithin([string]$Path,[string]$AllowedDirectory){if(!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)){return $true};try{$full=[IO.Path]::GetFullPath($Path);$directory=[IO.Path]::GetFullPath($AllowedDirectory).TrimEnd('\')+'\';if(!$full.StartsWith($directory,[StringComparison]::OrdinalIgnoreCase)){return $false};Remove-Item -LiteralPath $full -Force -ErrorAction Stop;return $true}catch{return $false}}
function Remove-SubscriptionOwnedData($catalog,$profile){$failed=New-Object 'System.Collections.Generic.List[string]';$id=[string]$profile.id;$url=([string]$profile.url).Trim();$otherProfiles=@($catalog.subscriptions|Where-Object{[string]$_.id -ne $id});$sameSource=$false;if($url){$sameSource=(@($otherProfiles|Where-Object{([string]$_.url).Trim() -ceq $url}).Count -gt 0)}
 $dataRoot=Join-Path $Root 'runtime\subscriptions';if(Is-ImportedSubscription $profile){$path=[string]$profile.path;if($path){if(![IO.Path]::IsPathRooted($path)){$path=Join-Path $Root $path};if(!(Remove-SubscriptionFileWithin $path $dataRoot)){$failed.Add('本地节点文件')}}}
 elseif($url -match '^https?://'){$hash=Get-SourceFingerprint $url;if(!$sameSource){$oldCache=$script:CacheFile;try{$null=Set-SubscriptionCachePath $url;$cache=$script:CacheFile}finally{$script:CacheFile=$oldCache};$candidates=@($cache,(Join-Path $dataRoot ($hash+'.yaml')),(Join-Path (Join-Path $Root 'runtime\airports') ($hash+'.yaml')));$seen=@{};foreach($candidate in $candidates){if($candidate -and !$seen.ContainsKey($candidate.ToLowerInvariant())){$seen[$candidate.ToLowerInvariant()]=$true;$allowed=if([IO.Path]::GetFullPath($candidate).StartsWith([IO.Path]::GetFullPath((Join-Path $Root 'runtime\airports')).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){Join-Path $Root 'runtime\airports'}else{$dataRoot};if(!(Remove-SubscriptionFileWithin $candidate $allowed)){$failed.Add([IO.Path]::GetFileName($candidate))}}};$legacyFingerprint='';if(Test-Path -LiteralPath $SourceHashFile){$legacyFingerprint=(Get-Content -LiteralPath $SourceHashFile -Raw -ErrorAction SilentlyContinue).Trim()};if($legacyFingerprint -eq $hash -and !(Remove-SubscriptionFileWithin $LegacyCacheFile (Join-Path $Root 'runtime'))){$failed.Add('旧版订阅缓存')}}}
 $source=if($url){$url}elseif($profile.path){$path=[string]$profile.path;if(![IO.Path]::IsPathRooted($path)){$path=Join-Path $Root $path};[IO.Path]::GetFullPath($path)}else{$id};$infoKey=Get-SourceFingerprint $source;$infoPath=Join-Path (Join-Path $Root 'runtime\subscription-info') ($infoKey+'.json');if(!$sameSource -and !(Remove-SubscriptionFileWithin $infoPath (Join-Path $Root 'runtime\subscription-info'))){$failed.Add('订阅用量缓存')}
 $selection=Get-SelectedNodeMap;$selectionProps=[ordered]@{};foreach($prop in $selection.nodes.PSObject.Properties){if([string]$prop.Name -ne $id){$selectionProps[$prop.Name]=$prop.Value}};if($selection.nodes.PSObject.Properties[$id]){try{[IO.File]::WriteAllText($SelectionFile,(ConvertTo-Json -InputObject ([pscustomobject]@{version=1;nodes=[pscustomobject]$selectionProps}) -Depth 5),[Text.UTF8Encoding]::new($false))}catch{$failed.Add('节点选择记录')}}
 return @($failed.ToArray())
}
function Remove-SubscriptionInteractive{param($catalog,[string]$Target='');$items=@($catalog.subscriptions);if(!$items.Count){throw '当前没有可删除的订阅。'};$selected=$null
 if($Target){if($Target -notmatch '^\d+$'){throw "sub-remove 的参数必须是订阅序号。"};$index=[int]$Target;if($index -lt 1 -or $index -gt $items.Count){throw '订阅序号不存在。'};$selected=$items[$index-1]}
 else{Show-SubscriptionChoices $catalog;while($true){$choice=(Read-InteractiveLine '请输入要删除的序号').Trim();if($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $items.Count){Write-InteractiveHost '序号无效，请重新输入。' Red;continue};$selected=$items[[int]$choice-1];break}}
 Write-InteractiveHost ("将删除订阅：{0}" -f [string]$selected.name) Gray;Write-InteractiveHost '本地缓存也会被删除。' Yellow
 $answer=(Read-InteractiveLine '确认删除？(y/n)').Trim().ToLowerInvariant();if($answer -notin @('y','yes')){$script:InteractiveResult='已取消。';return}
 $script:SubscriptionAutoSwitchedName='';$script:RemovedSubscriptionName=[string]$selected.name;$script:PromptAddAfterRemove=$false
 $remaining=@($items|Where-Object{[string]$_.id -ne [string]$selected.id});$isActive=([string]$selected.id -eq [string]$catalog.activeId)
 if($isActive -and $remaining.Count){
  $next=$remaining[0];$nextIndex=0;for($i=0;$i -lt $items.Count;$i++){if([string]$items[$i].id -eq [string]$next.id){$nextIndex=$i+1;break}}
  if($nextIndex -lt 1){throw '找不到要自动切换到的订阅；原订阅仍保留。'}
  Stop-InteractivePage
  Switch-Subscription $catalog $nextIndex -PostConnectRefresh
  $script:SubscriptionAutoSwitchedName=[string]$next.name
  $catalog=Get-SubscriptionCatalog
 }
 $failed=@(Remove-SubscriptionOwnedData $catalog $selected);$catalog.subscriptions=@($catalog.subscriptions|Where-Object{[string]$_.id -ne [string]$selected.id});$activeStillExists=@($catalog.subscriptions|Where-Object{[string]$_.id -eq [string]$catalog.activeId}).Count -gt 0;if(!$activeStillExists){if($catalog.subscriptions.Count){$catalog.activeId=[string]$catalog.subscriptions[0].id}else{$catalog.activeId=''}};Save-SubscriptionCatalog $catalog
 $message="已删除订阅：$($selected.name)。";if($failed.Count){$message+=' 以下文件未能清理：'+($failed -join '、')+'。'}
 if($script:SubscriptionAutoSwitchedName){$script:InteractiveResult='SUB_REMOVED_SWITCHED'}else{$script:InteractiveResult=$message}
  if(!$catalog.subscriptions.Count){$script:PromptAddAfterRemove=$true;$script:InteractiveResult=$message}
}
function Switch-Subscription($catalog,[int]$index,[switch]$PostConnectRefresh){
 $items=@($catalog.subscriptions);if($index -lt 1 -or $index -gt $items.Count){throw '订阅序号不存在。'};$selected=$items[$index-1];$script:SelectedSubscriptionName=[string]$selected.name
 if([string]$selected.id -eq [string]$catalog.activeId){$script:InteractiveResult='SUB_ALREADY_ACTIVE';return}
 $oldId=[string]$catalog.activeId;$wasRunning=Test-MihomoApi;$preUpdateSucceeded=$false;$reloadAttempted=$false
  Set-OperationStage '正在切换订阅'
 if($PostConnectRefresh -and !$script:NoUpdate -and !$script:SubscriptionPrepared -and !(Is-ImportedSubscription $selected)){$preResult=Update-RemoteSubscriptions @($selected) 7 '正在更新订阅';$preUpdateSucceeded=($preResult.Success -gt 0)}else{$preUpdateSucceeded=([bool]$script:SubscriptionPrepared -and !$selected.lastError)}
 $targetCacheReady=$false;if(!(Is-ImportedSubscription $selected)){$null=Set-SubscriptionCachePath ([string]$selected.url);$targetCacheReady=Test-Path -LiteralPath $CacheFile;if(!$targetCacheReady){throw '目标订阅没有可用节点缓存，无法切换。'}}else{$localTarget=[string]$selected.path;if(![IO.Path]::IsPathRooted($localTarget)){$localTarget=Join-Path $Root $localTarget};if(!(Test-Path -LiteralPath $localTarget -PathType Leaf)){throw '目标本地订阅文件不存在，无法切换。'}}
 $catalog=Get-SubscriptionCatalog;$selectedFresh=@($catalog.subscriptions|Where-Object{[string]$_.id -eq [string]$selected.id}|Select-Object -First 1);if(!$selectedFresh.Count){throw '目标订阅已不存在，无法切换。'};$selected=$selectedFresh[0];$script:SelectedSubscriptionName=[string]$selected.name;$catalog.activeId=[string]$selected.id;Save-SubscriptionCatalog $catalog
 try{
  if($wasRunning){
   Build-RuntimeConfig|Out-Null;Invoke-CoreConfigTest $Config -QuietSuccess
    $reloadAttempted=$true;Reload-ActiveConfiguration '正在应用订阅配置'|Out-Null;$script:SubscriptionReloadNotice=''
   if($PostConnectRefresh -and !$script:NoUpdate -and !(Is-ImportedSubscription $selected) -and !$preUpdateSucceeded){try{$null=Update-ConnectedFileProvider $selected 7}catch{Set-ObjectValue $selected 'lastError' '切换后刷新订阅失败';Save-SubscriptionCatalog $catalog}}
  }else{
   if($PostConnectRefresh -and !$script:NoUpdate -and !(Is-ImportedSubscription $selected) -and !$preUpdateSucceeded){$postResult=Update-RemoteSubscriptions @($selected) 7 '正在更新订阅';if($postResult.Success -lt 1 -and !(Test-Path -LiteralPath $CacheFile)){throw '订阅更新失败且没有可用缓存，未切换订阅。'}}
  }
  $script:InteractiveResult='SUB_SWITCHED'
 }catch{
  $failure=Normalize-ErrorDetail ([string]$_.Exception.Message);$rollbackError='';$catalog=Get-SubscriptionCatalog;$catalog.activeId=$oldId;Save-SubscriptionCatalog $catalog
  try{Build-RuntimeConfig|Out-Null;if($wasRunning -and $reloadAttempted){Reload-ActiveConfiguration '正在恢复原订阅配置'|Out-Null}}catch{$rollbackError=Normalize-ErrorDetail ([string]$_.Exception.Message)}
  if($rollbackError){throw ("订阅切换失败：{0}；恢复原订阅配置也失败：{1}" -f $failure,$rollbackError)}
  throw ("订阅切换失败：{0}。已恢复原订阅。" -f $failure)
 }
}
function Manage-Subscriptions([string]$operation,[string]$target,[string]$name,[switch]$PostConnectRefresh){$catalog=Get-SubscriptionCatalog;$items=@($catalog.subscriptions);if($operation -eq 'sub-add'){Add-SubscriptionInteractive -catalog $catalog -url $target -name $name;return};if($operation -eq 'sub-remove'){Remove-SubscriptionInteractive $catalog ([string]$target);return};if(!$items.Count){throw '当前没有订阅。运行 sub-add 添加订阅。'};if($target){if($target -notmatch '^\d+$'){throw 'sub 后只输入订阅序号，或不带参数进入交互选择。'};Switch-Subscription $catalog ([int]$target) -PostConnectRefresh:$PostConnectRefresh;return};Show-SubscriptionChoices $catalog -ShowStatus;while($true){$choice=(Read-InteractiveLine '请输入订阅序号').Trim();if($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $items.Count){Write-InteractiveHost '序号无效，请重新输入。' Red;continue};Stop-InteractivePage;Switch-Subscription $catalog ([int]$choice) -PostConnectRefresh:$script:SubscriptionPrepared;return}}
function Show-Status{
 $process=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1
 $version=$null;try{$version=Get-Api '/version' 3}catch{}
 if(!$version){if($process){Write-Host ('运行状态：核心进程运行中（PID {0}），本地 API 无响应' -f $process.Id)}else{Write-Host '运行状态：未运行'};Write-Host ('配置路径：{0}' -f $Config);return}

 $pidText=if($process){[string]$process.Id}else{'外部核心'}
 Write-Host ('运行状态：运行中（PID {0}）' -f $pidText)
 Write-Host ('内核版本：{0}' -f $version.version)
 try{
  $runtimeConfig=Get-Api '/configs' 3;$mode=([string]$runtimeConfig.mode).ToLowerInvariant();Write-Host ('运行模式：{0}' -f (Get-ModeLabel $mode));$tunState=if($runtimeConfig.tun.enable){'已启用'}else{'未启用'};$stack=[string]$runtimeConfig.tun.stack;if(!$stack){$stack='默认'};Write-Host ('TUN：{0}（{1}）' -f $tunState,$stack)
  $nodeName='未知';if($mode -eq 'direct'){$nodeName='直连'}elseif($mode -eq 'global'){$globalGroup=Get-Api '/proxies/GLOBAL' 3;$globalName=[string]$globalGroup.now;if($globalName -eq 'DIRECT'){$nodeName='直连'}elseif($globalName -eq 'PROXY'){$nodeName=[string](Get-Api '/proxies/PROXY' 3).now}else{$nodeName=$globalName}}else{$nodeName=[string](Get-Api '/proxies/PROXY' 3).now};Write-Host ('当前节点：{0}' -f (Format-NodeName $nodeName))
 }catch{Write-Host ('运行配置：读取失败（{0}）' -f $_.Exception.Message)}
 try{$catalog=Get-SubscriptionCatalog;$profile=Get-ActiveSubscription $catalog;if($profile){Write-Host ('当前订阅：{0}' -f $profile.name)}}catch{}
 Write-Host ('配置路径：{0}' -f $Config)
}
function Get-CurrentSubscriptionInfo{$profile=Get-ActiveSubscription;$info=if($profile){$profile.quotaInfo}else{$null};$updated=if($profile){$profile.infoUpdatedAt}else{$null};if(!$info){try{$path=Get-QuotaCachePath;if($path -and (Test-Path -LiteralPath $path)){$info=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path,[Text.Encoding]::UTF8));$updated=$info.ProviderUpdatedAt}}catch{}};$metadata=Get-ActiveSubscriptionNodeMetadata;$info=Add-NodeMetadataToInfo $info $metadata;return [pscustomobject]@{Info=$info;Updated=$updated}}
function Get-QuotaBytesNumber($value){try{$number=[double]$value;if($number -ge 0){return $number}}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw}};return $null}
function Format-ShortBytes([double]$bytes){$units=@('B','KB','MB','GB','TB');$i=0;while($bytes -ge 1024 -and $i -lt ($units.Count-1)){$bytes=$bytes/1024;$i++};$fmt=if($i -lt 2){'{0:N0}{1}'}else{'{0:N2}{1}'};return ($fmt -f $bytes,$units[$i])}
function Convert-QuotaDateTime($value){if($null -eq $value -or [string]$value -eq ''){return $null};try{if($value -is [datetime]){return [DateTimeOffset]$value};$text=([string]$value).Trim();if($text -match '^\d+(?:\.\d+)?$'){$n=[double]::Parse($text,[Globalization.CultureInfo]::InvariantCulture);if($n -le 0){return $null};if($n -gt 1000000000000){$n=$n/1000};return [DateTimeOffset]::FromUnixTimeSeconds([long][Math]::Floor($n))};return [DateTimeOffset]::Parse($text,[Globalization.CultureInfo]::InvariantCulture)}catch{if($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]){throw};return $null}}
function Get-RemainingDaySuffix($value){$date=Convert-QuotaDateTime $value;if(!$date){return ''};$days=if($date -le [DateTimeOffset]::Now){0}else{[Math]::Ceiling(($date-[DateTimeOffset]::Now).TotalDays)};return ('（剩 {0} 天）' -f $days)}
function Get-NextResetDateCandidate($profile,$info){$value=if($profile -and $profile.resetOverride){$profile.resetOverride}else{Get-InfoField $info @('Reset','reset','ResetAt','reset_at','ResetTime','reset_time','NextReset','next_reset')};$date=Convert-QuotaDateTime $value;if(!$date){return $null};$period=0;if($profile -and $profile.resetOverride -and $profile.resetPeriodDays){try{$period=[int]$profile.resetPeriodDays}catch{}};if($profile -and $profile.resetOverride -and $period -gt 0 -and $date -le [DateTimeOffset]::Now){$elapsed=([DateTimeOffset]::Now-$date).TotalDays;$cycles=[Math]::Floor($elapsed/$period)+1;$date=$date.AddDays($cycles*$period)};return $date}
 function Get-EffectiveResetDate($profile,$info){$date=Get-NextResetDateCandidate $profile $info;if(!$date){return $null};$expiryValue=if($profile -and $profile.expireOverride){$profile.expireOverride}else{Get-InfoField $info @('Expire','expire','Expires','expires')};$expiry=Convert-QuotaDateTime $expiryValue;if($expiry -and $date -gt $expiry){$date=$expiry};return $date.ToString('o')}
 function Get-SubscriptionStatusParts($profile,$info){if(!$info -and $profile -and $profile.quotaInfo){$info=$profile.quotaInfo};$parts=[Collections.Generic.List[string]]::new();$upload=Get-QuotaBytesNumber (Get-InfoField $info @('Upload','upload'));$download=Get-QuotaBytesNumber (Get-InfoField $info @('Download','download'));$total=Get-QuotaBytesNumber (Get-InfoField $info @('Total','total'));if($null -ne $total -and $total -gt 0 -and $null -ne $upload -and $null -ne $download){$remaining=[Math]::Max([double]0,$total-$upload-$download);if($remaining -le 0){$parts.Add('已用尽')}else{$parts.Add('剩'+(Format-ShortBytes $remaining))}}else{$explicitRemaining=Get-QuotaBytesNumber (Get-InfoField $info @('Remaining','remaining','TrafficRemaining','traffic_remaining'));if($null -ne $explicitRemaining){if($explicitRemaining -le 0){$parts.Add('已用尽')}else{$parts.Add('剩'+(Format-ShortBytes $explicitRemaining))}}}
 $expireValue=$null;$manual=$false;if($profile -and $profile.expireOverride){$expireValue=$profile.expireOverride;$manual=$true}else{$expireValue=Get-InfoField $info @('Expire','expire','Expires','expires')};if($null -ne $expireValue -and [string]$expireValue -ne ''){if((!$manual -and [string]$expireValue -eq '0') -or ($manual -and [string]$expireValue -ieq 'never')){$parts.Add('永不到期')}else{$date=Convert-QuotaDateTime $expireValue;if($date){if($date -le [DateTimeOffset]::Now){$parts.Add('已到期')}else{$days=[Math]::Ceiling(($date-[DateTimeOffset]::Now).TotalDays);$parts.Add("${days}天后到期")}}}}
 $reset=Get-EffectiveResetDate $profile $info;$permanent=($parts -contains '永不到期');if($parts.Count -and $parts[0] -like '剩*' -and !$permanent -and $reset){$resetDate=Convert-QuotaDateTime $reset;if($resetDate -and $resetDate -gt [DateTimeOffset]::Now){$resetDays=[Math]::Max(1,[Math]::Ceiling(($resetDate-[DateTimeOffset]::Now).TotalDays));$parts.Insert(1,("${resetDays}天后重置"))}}
 return [pscustomobject]@{Parts=$parts.ToArray();Permanent=$permanent;Reset=$reset}}
function Write-SubscriptionInfoLine($profile,$info){$label=if($profile -and $profile.name){[string]$profile.name}else{'当前订阅'};$status=Get-SubscriptionStatusParts $profile $info;Write-Host '当前订阅：' -NoNewline -ForegroundColor Gray;Write-Host $label -NoNewline -ForegroundColor Gray;$visibleParts=@($status.Parts|Where-Object{$_ -ne '永不到期'});if($visibleParts.Count){Write-Host ('（{0}）' -f ($visibleParts -join '，')) -NoNewline -ForegroundColor Gray};Write-Host ''}
function Write-CurrentNodeLine([string]$Prefix,[string]$Name,$Delay,[switch]$ShowDelay){Write-Host $Prefix -NoNewline -ForegroundColor Gray;Write-Host (Format-NodeName $Name) -NoNewline -ForegroundColor Gray;if($ShowDelay -and !$script:NoTest){Write-Host '  ' -NoNewline;Write-DelayText $Delay};Write-Host ''}
function Show-CurrentNode{$running=Test-MihomoApi;if($running -and !$script:NoTest){Set-OperationStage '正在测延迟'};$profile=Get-ActiveSubscription;$snap=Get-CurrentSubscriptionInfo;$mode=Get-CurrentMode;$label=Get-ModeLabel $mode;$name='';$delay=$null;$showDelay=$false;if($mode -eq 'direct'){$name='直连'}elseif($running){if($mode -eq 'global'){$global=Get-Api '/proxies/GLOBAL';if([string]$global.now -eq 'DIRECT'){$name='直连'}elseif([string]$global.now -eq 'PROXY'){$nodeGroup=Get-Api '/proxies/PROXY';$name=[string]$nodeGroup.now;$delay=Get-NodeDelay $name;$showDelay=$true}else{$name=[string]$global.now}}else{$nodeGroup=Get-Api '/proxies/PROXY';$name=[string]$nodeGroup.now;$delay=Get-NodeDelay $name;$showDelay=$true}}else{try{$records=@(Get-OfflineNodeRecords);$selected=@($records|Where-Object Now|Select-Object -First 1);$name=if($selected.Count){[string]$selected[0].Name}else{[string]$records[0].Name}}catch{$name='核心未运行'}};Clear-OperationProgress;if(!$name){$name='核心未运行'};Write-Host '当前模式：' -NoNewline -ForegroundColor Gray;Write-Host $label -ForegroundColor Gray;Write-CurrentNodeLine '当前节点：' $name $delay -ShowDelay:$showDelay;if($profile -or $snap.Info){Write-SubscriptionInfoLine $profile $snap.Info}}
function Show-ConnectedSummary{$profile=Get-ActiveSubscription;$snap=Get-CurrentSubscriptionInfo;$g=Get-Api '/proxies/PROXY';$name=[string]$g.now;$delay=Get-NodeDelay $name;$status=Get-SubscriptionStatusParts $profile $snap.Info;Clear-OperationProgress;Write-TerminalColorText '已连上：' '#16C60C' -NoNewline;Write-Host (Format-NodeName $name) -NoNewline -ForegroundColor Gray;if(!$script:NoTest){Write-Host '  ' -NoNewline;Write-DelayText $delay};$parts=@($status.Parts|Where-Object{$_ -ne '永不到期'});if($parts.Count -and $profile){Write-Host ('（{0}，{1}）' -f $profile.name,($parts -join '，')) -ForegroundColor Gray}else{Write-Host ''}}
function Show-StartupWarnings([string]$ElevatedMessage){$warnings=@($script:StartupWarnings);if($ElevatedMessage){$warnings+=@($ElevatedMessage -split "`r?`n"|Where-Object{$_ -match '^无法获取|^缺少规则资源文件|^缺少 edit\.exe'})};foreach($warning in @($warnings|Select-Object -Unique)){Write-StatusMessage $warning 'Yellow'}}
function Convert-PartialDateInput([string]$value){if($value -notmatch '^(?:\d{8}|\d{10}|\d{12}|\d{14})$'){throw '请输入 8、10、12 或 14 位数字：YYYYMMDD[HH[mm[ss]]]。'};$year=[int]$value.Substring(0,4);$month=[int]$value.Substring(4,2);$day=[int]$value.Substring(6,2);$hour=0;$minute=0;$second=0;if($value.Length -ge 10){$hour=[int]$value.Substring(8,2)};if($value.Length -ge 12){$minute=[int]$value.Substring(10,2)};if($value.Length -ge 14){$second=[int]$value.Substring(12,2)};try{return [datetime]::new($year,$month,$day,$hour,$minute,$second,[DateTimeKind]::Local)}catch{throw '日期或时间无效。'}}
function Convert-ResetDateInput([string]$value){if($value -notmatch '^(?<date>\d{8}|\d{10}|\d{12}|\d{14}),(?<days>[1-9]\d{0,4})$'){throw '格式应为 YYYYMMDD[HH[mm[ss]]],天数，例如 20260909,30。'};$dateText=$Matches.date;$periodDays=[int]$Matches.days;if($periodDays -gt 36500){throw '重置周期不能超过 36500 天。'};$date=Convert-PartialDateInput $dateText;return [pscustomobject]@{Date=$date;PeriodDays=$periodDays}}
function Set-SubscriptionDateInteractive([string]$kind,[string]$action){
 $catalog=Get-SubscriptionCatalog;$profile=Get-ActiveSubscription $catalog;if(!$profile){throw '当前没有活动订阅。'}
 if($kind -eq 'auto'){foreach($key in @('resetOverride','resetPeriodDays','expireOverride','website')){$profile.PSObject.Properties.Remove($key)};Save-SubscriptionCatalog $catalog;$script:InteractiveResult='已恢复订阅信息自动获取。';return}
 if($action -ieq 'never'){if($kind -ne 'exp'){throw 'never 只能用于 spinfo-set exp never。'};$answer=(Read-InteractiveLine '要将到期时间设为永不到期吗？(y/n)').Trim().ToLowerInvariant();if($answer -notin @('y','yes')){$script:InteractiveResult='已取消。';return};Set-ObjectValue $profile 'expireOverride' 'never';Save-SubscriptionCatalog $catalog;$script:InteractiveResult='到期限制已移除。';return}
 if($action -ieq 'auto'){$keys=switch($kind){'reset'{@('resetOverride','resetPeriodDays')};'exp'{@('expireOverride')};'website'{@('website')};default{throw 'spinfo-set 自动获取参数只能是 reset、exp 或 website。'}};foreach($key in $keys){$profile.PSObject.Properties.Remove($key)};Save-SubscriptionCatalog $catalog;$label=switch($kind){'reset'{'重置时间'};'exp'{'到期时间'};'website'{'官网地址'}};$script:InteractiveResult=('已恢复{0}自动获取。' -f $label);return}
 if($kind -eq 'website'){$providedValue=-not [string]::IsNullOrWhiteSpace($action);while($true){$website=if($providedValue){([string]$action).Trim()}else{(Read-InteractiveLine '请输入官网地址（http:// 或 https://）').Trim()};$uri=$null;$validUri=[uri]::TryCreate($website,[UriKind]::Absolute,[ref]$uri);if($validUri -and $uri.Scheme -in @('http','https') -and $uri.Host){break};if($providedValue){throw '官网地址无效，请输入完整的 http:// 或 https:// 地址。'};Write-InteractiveHost '官网地址无效，请输入完整的 http:// 或 https:// 地址。' Red};$question="要将官网地址设置为 $website 吗？(y/n)";$answer=(Read-InteractiveLine $question).Trim().ToLowerInvariant();if($answer -notin @('y','yes')){$script:InteractiveResult='已取消。';return};Set-ObjectValue $profile 'website' $website;$script:InteractiveResult='官网地址已设置。';Save-SubscriptionCatalog $catalog;return}
 if($kind -notin @('reset','exp')){throw 'spinfo-set 参数只能是 reset、exp、website 或 auto。'}
 $info=$profile.quotaInfo;if(!$info){try{$provider=Get-Api '/providers/proxies/subscription';$info=$provider.subscriptionInfo}catch{}};$info=Add-NodeMetadataToInfo $info (Get-ActiveSubscriptionNodeMetadata);$date=$null;$periodDays=0;$neverExpiration=$false;$providedValue=-not [string]::IsNullOrWhiteSpace($action)
 while($true){$prompt=if($kind -eq 'reset'){'请输入重置时间和周期（YYYYMMDD[HH[mm[ss]]],天数，例如 20260909,30）'}else{'请输入到期时间（YYYYMMDD[HH[mm[ss]]]；输入 never 移除到期限制）'};$value=if($providedValue){$action.Trim()}else{(Read-InteractiveLine $prompt).Trim()};try{if($kind -eq 'reset'){$parsed=Convert-ResetDateInput $value;$date=$parsed.Date;$periodDays=$parsed.PeriodDays;$expireValue=if($profile.expireOverride){$profile.expireOverride}else{Get-InfoField $info @('Expire','expire','Expires','expires')};$expireDate=Convert-QuotaDateTime $expireValue;$resetProfile=[pscustomobject]@{resetOverride=$date.ToString('o');resetPeriodDays=$periodDays};$nextReset=Get-NextResetDateCandidate $resetProfile $info;if($expireDate -and $nextReset -gt $expireDate){throw '下一次重置时间不能晚于订阅到期时间。'}}elseif($value -ieq 'never'){$neverExpiration=$true;$date=$null}else{$date=Convert-PartialDateInput $value;$existingReset=Get-NextResetDateCandidate $profile $info;if($existingReset -and [DateTimeOffset]$existingReset -gt [DateTimeOffset]$date){throw '新的到期时间不能早于下一次重置时间。'}};break}catch{if($providedValue){throw};Write-InteractiveHost $_.Exception.Message Red}}
 $confirmText=if($neverExpiration){'永不到期'}else{$date.ToString('yyyy年M月d日 H:mm')};$question=if($kind -eq 'reset'){"要更改重置时间为 $confirmText，并每 $periodDays 天自动顺延吗？(y/n)"}elseif($neverExpiration){'要将到期时间设为永不到期吗？(y/n)'}else{"要更改到期时间为 $confirmText 吗？(y/n)"};$answer=(Read-InteractiveLine $question).Trim().ToLowerInvariant();if($answer -notin @('y','yes')){$script:InteractiveResult='已取消。';return};$property=if($kind -eq 'reset'){'resetOverride'}else{'expireOverride'};$storedDate=if($neverExpiration){'never'}else{$date.ToString('o')};Set-ObjectValue $profile $property $storedDate;if($kind -eq 'reset'){Set-ObjectValue $profile 'resetPeriodDays' $periodDays};Save-SubscriptionCatalog $catalog;$script:InteractiveResult=if($kind -eq 'reset'){('重置时间已改为 {0}，每 {1} 天顺延。' -f $confirmText,$periodDays)}elseif($neverExpiration){'到期限制已移除。'}else{('到期时间已改为 {0}。' -f $confirmText)}
}
function Test-Routing{
  $completed=$false
 try{
  Invoke-Check -QuietSuccess -KeepProgress
   if($script:NoTest){Clear-OperationProgress;Write-TerminalColorText 'Mihomo 配置检查通过。' '#16C60C';return}
  $proxy=Get-Api '/proxies/PROXY' 3;$nodeName=[string]$proxy.now;if(!$nodeName){throw 'PROXY 组没有当前节点，请先选择节点。'}
  $checks=@(
   @{Name='入口延迟';Group='PROXY';Url='http://cp.cloudflare.com/generate_204';Entry=$true},
   @{Name='百度（直连）';Group='DIRECT';Url='https://www.baidu.com/'},
   @{Name='哔哩哔哩（直连）';Group='DIRECT';Url='https://www.bilibili.com/'},
   @{Name='Google（代理）';Group='PROXY';Url='https://www.google.com/generate_204'},
   @{Name='YouTube（代理）';Group='PROXY';Url='https://www.youtube.com/generate_204'},
   @{Name='Netflix（代理）';Group='PROXY';Url='https://www.netflix.com/'},
   @{Name='Microsoft（代理）';Group='PROXY';Url='https://www.microsoft.com/'},
   @{Name='OneDrive（代理）';Group='PROXY';Url='https://onedrive.live.com/'},
   @{Name='GitHub（代理）';Group='PROXY';Url='https://github.com/'}
  )
  $activeMode=Get-CurrentMode;if($activeMode -in @('direct','global')){$routeGroup='DIRECT';$routeLabel='直连';if($activeMode -eq 'global'){$routeGroup='GLOBAL';$globalGroup=Get-Api '/proxies/GLOBAL' 3;if([string]$globalGroup.now -ne 'DIRECT'){$routeLabel='代理'}};foreach($check in $checks){if($check.Entry){continue};$check.Name=$check.Name -replace '（(?:直连|代理)）$','';$check.Name+='（'+$routeLabel+'）';$check.Group=$routeGroup}}
  $requests=@(foreach($check in $checks){$probeUrl=[uri]::EscapeDataString($check.Url);[pscustomobject]@{Name=$check.Name;Group=$check.Group;Url=$probeUrl;Entry=[bool]$check.Entry}})
  $requestJson=ConvertTo-Json -InputObject $requests -Compress
  $task={param($apiBase,$json)$ProgressPreference='SilentlyContinue';$items=ConvertFrom-Json -InputObject $json;$results=New-Object System.Collections.ArrayList;foreach($item in $items){$path='/proxies/{0}/delay?url={1}&timeout=7000' -f $item.Group,$item.Url;$delay=0;try{$response=Invoke-RestMethod -Uri ($apiBase+$path) -TimeoutSec 7 -UseBasicParsing;$delay=[int]$response.delay}catch{};[void]$results.Add([pscustomobject]@{Name=[string]$item.Name;Entry=[bool]$item.Entry;Delay=$delay})};return @($results.ToArray())}
  $results=@(Invoke-BackgroundWithProgress $task '正在测延迟' @($Api,$requestJson));$resultByName=@{};foreach($item in $results){$resultByName[[string]$item.Name]=$item};$entryResult=$resultByName['入口延迟'];$failed=0;$nameColumnWidth=0;foreach($check in @($checks|Where-Object{!$_.Entry})){$nameColumnWidth=[Math]::Max($nameColumnWidth,(Get-TextDisplayWidth $check.Name))}
  Write-Host '';Write-TerminalColorText 'Mihomo 配置检查通过。' '#16C60C';Write-Host '';Write-Host ('节点名称：{0}' -f (Format-NodeName $nodeName));Write-Host '入口延迟： ' -NoNewline -ForegroundColor Blue;if($entryResult -and $entryResult.Delay -gt 0){Write-DelayText $entryResult.Delay}else{Write-Host '测速失败' -NoNewline -ForegroundColor Red};Write-Host '';Write-Host '';Write-TitleText '出口延迟：'
  foreach($check in @($checks|Where-Object{!$_.Entry})){$item=$resultByName[[string]$check.Name];$ms=if($item){[int]$item.Delay}else{0};Write-Host ('  '+$check.Name) -NoNewline;$padding=[Math]::Max(2,$nameColumnWidth-(Get-TextDisplayWidth $check.Name)+2);Write-Host (' '*$padding) -NoNewline;if($ms -gt 0){Write-DelayText $ms}else{Write-Host '测速失败' -NoNewline -ForegroundColor Red;$failed++};Write-Host ''}
   if($failed){Write-StatusMessage ('test 未完成：{0} 个网站出口测速失败。' -f $failed) 'Red';$global:LASTEXITCODE=1;$completed=$true;return}
  Write-TerminalColorText '出口延迟测试通过。' '#16C60C'
   $completed=$true
 }finally{Clear-OperationProgress;if($completed){Write-Host ''}}
}
function Show-AppInfo{
 $version='核心版本未知';if(Test-Path -LiteralPath $Core){try{$version=((& $Core -v 2>$null|Out-String).Trim() -split "`r?`n")[0]}catch{}}
 Write-TitleText ('LightTunnel {0}' -f $AppVersion);Write-Host $version;Write-Host 'Copyright (C) TheLIGHT 2026'
}
function Get-OfficialJson([string]$url){
 $cacheDir=Join-Path $Root 'runtime\github-api-cache';[IO.Directory]::CreateDirectory($cacheDir)|Out-Null;$sha=[Security.Cryptography.SHA256]::Create();try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($url))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()};$cachePath=Join-Path $cacheDir ($key+'.json')
 $request={param($apiUrl)
  $ProgressPreference='SilentlyContinue';[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
  try{$value=Invoke-RestMethod -Uri $apiUrl -Headers @{'User-Agent'='LightTunnel/1.2.0';'Accept'='application/vnd.github+json'} -TimeoutSec 30;return [pscustomobject]@{ok=$true;value=$value;status=200;error=''}}catch{
   $status=0;$detail=$_.Exception.Message;$body='';try{$status=[int]$_.Exception.Response.StatusCode;$stream=$_.Exception.Response.GetResponseStream();if($stream){$reader=[IO.StreamReader]::new($stream);$body=$reader.ReadToEnd();$reader.Dispose()}}catch{};if($body){$detail=$body}
   if($status -eq 403 -and $apiUrl -match '^https://api\.github\.com/repos/(?<repo>[^/]+/[^/]+)/releases/latest$'){$repoName=$Matches.repo;try{$page=Invoke-WebRequest -UseBasicParsing -Uri ('https://github.com/'+$repoName+'/releases/latest') -TimeoutSec 25 -MaximumRedirection 10;$tag='';if($page.BaseResponse.ResponseUri.AbsoluteUri -match '/releases/tag/(?<tag>[^/?#]+)'){$tag=[uri]::UnescapeDataString($Matches.tag)};if(!$tag -and $page.Content -match '(?i)"tag_name"\s*:\s*"(?<tag>[^"\s]+)"'){$tag=$Matches.tag};$assetList=[Collections.Generic.List[object]]::new();$assetPattern='(?i)href="(?<href>/'+[regex]::Escape($repoName)+'/releases/download/[^"?#]+)"';foreach($item in [regex]::Matches([string]$page.Content,$assetPattern)){$href=[System.Net.WebUtility]::HtmlDecode($item.Groups['href'].Value);$assetList.Add([pscustomobject]@{name=[uri]::UnescapeDataString(($href -split '/')[-1]);browser_download_url=('https://github.com'+$href);digest=''})};if($tag -and $assetList.Count){return [pscustomobject]@{ok=$true;value=[pscustomobject]@{tag_name=$tag;assets=@($assetList.ToArray())};status=200;error=''}}}catch{}}
   return [pscustomobject]@{ok=$false;value=$null;status=$status;error=$detail}
  }
 }
 $requestStage=if($script:ProgressMessage){$script:ProgressMessage}else{'正在检查更新'};$result=Invoke-BackgroundWithProgress $request $requestStage @($url)
 if($result -and $result.ok){$json=ConvertTo-Json -InputObject $result.value -Depth 100;[IO.File]::WriteAllText($cachePath,$json,[Text.UTF8Encoding]::new($false));return $result.value}
 if($result -and $result.status -eq 403 -and (Test-Path -LiteralPath $cachePath) -and ((Get-Date)-(Get-Item -LiteralPath $cachePath).LastWriteTime).TotalMinutes -lt 30){return (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($cachePath,[Text.Encoding]::UTF8)))}
 if($result){throw $result.error};throw 'GitHub 更新检查后台请求没有返回结果。'
}
function Save-VerifiedDownload([string]$url,[string]$destination,[string]$digest,[string]$ProgressLabel='正在下载文件',[switch]$KeepProgress){$part=$destination+'.download';try{$task={param($downloadUrl,$outputFile)$ProgressPreference='SilentlyContinue';[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri $downloadUrl -OutFile $outputFile -UseBasicParsing -TimeoutSec 180 -Headers @{ 'User-Agent'='LightTunnel/1.2.0' };return (Get-Item -LiteralPath $outputFile).Length};$length=Invoke-BackgroundWithProgress $task $ProgressLabel @($url,$part) -KeepProgress:$KeepProgress;if($null -eq $length -or [long]$length -lt 1024){throw '下载文件为空或过小。'};if($digest -match '^sha256:([a-fA-F0-9]{64})$'){$expected=$Matches[1].ToLowerInvariant();$sha=[Security.Cryptography.SHA256]::Create();try{$actual=([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($part)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()};if($actual -ne $expected){throw 'SHA-256 校验失败。'}};Move-Item -LiteralPath $part -Destination $destination -Force}finally{Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue}}
function Get-FileSha256([string]$Path){$sha=[Security.Cryptography.SHA256]::Create();try{return ([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($Path)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function Update-OfficialSources([switch]$Force,[switch]$MissingOnly){
  $stage=if($MissingOnly){'正在获取缺失规则资源'}elseif($Force){'正在获取最新版规则资源'}else{'正在检查官方规则资源'};Set-OperationStage $stage;[IO.Directory]::CreateDirectory($DataDir)|Out-Null;$release=Get-OfficialJson 'https://api.github.com/repos/MetaCubeX/meta-rules-dat/releases/latest';$assets=@($release.assets);$targets=@(@{Pattern='(?i)^geoip\.dat$';Path=(Join-Path $DataDir 'GeoIP.dat');Label='GeoIP'},@{Pattern='(?i)^geosite\.dat$';Path=(Join-Path $DataDir 'GeoSite.dat');Label='GeoSite'});$changed=0;$skipped=0
 foreach($target in $targets){if($MissingOnly -and (Test-Path -LiteralPath $target.Path -PathType Leaf) -and (Get-Item -LiteralPath $target.Path).Length -gt 0){$skipped++;continue};$asset=@($assets|Where-Object name -match $target.Pattern|Select-Object -First 1);if(!$asset.Count){throw ('官方数据发布中缺少 {0}。' -f [IO.Path]::GetFileName($target.Path))};$digest=[string]$asset[0].digest;$expected=if($digest -match '^sha256:([a-fA-F0-9]{64})$'){$Matches[1].ToLowerInvariant()}else{''};if(!$MissingOnly -and !$Force -and $expected -and (Test-Path -LiteralPath $target.Path) -and (Get-FileSha256 $target.Path) -eq $expected){$skipped++;continue};$label='正在下载 {0} 规则' -f $target.Label;Save-VerifiedDownload ([string]$asset[0].browser_download_url) $target.Path $digest $label -KeepProgress;$changed++}
  $reloaded=$false;if($changed -gt 0 -and (Test-StartupAsset (Join-Path $DataDir 'GeoIP.dat')) -and (Test-StartupAsset (Join-Path $DataDir 'GeoSite.dat')) -and (Test-MihomoApi)){$reloaded=Reload-ActiveConfiguration '正在加载规则资源'}
 return [pscustomobject]@{Updated=$changed;Skipped=$skipped;Reloaded=$reloaded}
}
function Get-OfficialCorePlan([switch]$Quiet,[switch]$Force){if(!$Quiet){$stage=if($Force){'正在获取最新版 Mihomo 内核'}else{'正在检查 Mihomo 内核版本'};Set-OperationStage $stage};$release=Get-OfficialJson 'https://api.github.com/repos/MetaCubeX/mihomo/releases/latest';$tag=[string]$release.tag_name;if(!$tag){throw '官方 Mihomo 未返回最新版本号。'};$asset=@($release.assets|Where-Object{$_.name -match '^mihomo-windows-amd64-compatible-.*\.zip$'}|Select-Object -First 1);if(!$asset.Count){$asset=@($release.assets|Where-Object{$_.name -match '^mihomo-windows-amd64-.*\.zip$'}|Select-Object -First 1)};if(!$asset.Count){throw '官方 Mihomo 发布中没有 Windows x64 压缩包。'}
 $currentText='';if(!$Force -and (Test-Path -LiteralPath $Core)){try{$currentText=(& $Core -v 2>$null|Out-String).Trim()}catch{}};$currentVersion=$null;$latestVersion=$null;if($currentText -match '(?i)v(?<v>\d+\.\d+\.\d+)'){try{$currentVersion=[version]$Matches.v}catch{}};if($tag -match '(?i)v?(?<v>\d+\.\d+\.\d+)'){try{$latestVersion=[version]$Matches.v}catch{}};$isLatest=(!$Force -and $currentVersion -and $latestVersion -and $currentVersion -ge $latestVersion)
 return [pscustomobject]@{Release=$release;Tag=$tag;Asset=$asset[0];CurrentText=$currentText;CurrentVersion=$currentVersion;LatestVersion=$latestVersion;IsLatest=[bool]$isLatest}
}
function Read-MihomoExecutableVersion([string]$Path) {
 $text=(& $Path -v 2>&1|Out-String).Trim()
 if($LASTEXITCODE -ne 0 -or $text -notmatch '(?i)\bMihomo\b.*?\bv(?<v>\d+\.\d+\.\d+)\b'){throw 'Mihomo 内核未通过版本检查。'}
 return [pscustomobject]@{Number=[version]$Matches.v;Text=($text -split '\r?\n')[0]}
}
function Install-MihomoExecutable([string]$Candidate,[version]$Version) {
 $running=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1
 if($running){throw '更新核心前需要停止 Mihomo。'}
 $backup=Join-Path $Root 'runtime\mihomo.previous.exe'
 $hadCore=Test-Path -LiteralPath $Core -PathType Leaf
 if($hadCore){Move-Item -LiteralPath $Core -Destination $backup -Force -ErrorAction Stop}
 try{
  Copy-Item -LiteralPath $Candidate -Destination $Core -ErrorAction Stop
  $installed=Read-MihomoExecutableVersion $Core
  if($installed.Number -ne $Version){throw '新内核版本与待安装版本不一致。'}
  return [pscustomobject]@{Updated=$true;Version=$installed.Text}
 }catch{
  if(Test-Path -LiteralPath $Core){Remove-Item -LiteralPath $Core -Force}
  if($hadCore){Move-Item -LiteralPath $backup -Destination $Core -Force -ErrorAction Stop}
  throw
 }
}
function Update-OfficialCore($plan,[switch]$Force,[switch]$StageOnly) {
 if(!$plan){$plan=Get-OfficialCorePlan -Force:$Force}
 if($plan.IsLatest -and !$Force){return [pscustomobject]@{Updated=$false;Version=$plan.CurrentText}}
 $runtime=Join-Path $Root 'runtime'
 $stage=Join-Path $runtime ('mihomo-update-'+[guid]::NewGuid().ToString('N'))
 $zip=Join-Path $stage 'download.zip'
 $extract=Join-Path $stage 'files'
 try{
  [IO.Directory]::CreateDirectory($extract)|Out-Null
  Save-VerifiedDownload ([string]$plan.Asset.browser_download_url) $zip ([string]$plan.Asset.digest) '正在下载 Mihomo 内核' -KeepProgress
  Set-OperationStage '正在解压 Mihomo 内核'
  Expand-Archive -LiteralPath $zip -DestinationPath $extract
  $candidates=Get-ChildItem -LiteralPath $extract -Filter '*.exe' -File -Recurse|Where-Object{$_.Name -match '^(?i:mihomo)(?:-windows-amd64(?:-compatible)?)?\.exe$'}|Sort-Object @{Expression={if($_.Name -eq 'mihomo.exe'){0}else{1}}}
  $candidate=$null
  foreach($item in $candidates){
   try{$found=Read-MihomoExecutableVersion $item.FullName}catch{continue}
   if($found.Number -eq $plan.LatestVersion){$candidate=$item;break}
  }
  if(!$candidate){throw '官方压缩包中没有找到与发行版本一致的 Mihomo Windows x64 内核。'}
  if($StageOnly){
   $pending=Join-Path $runtime 'mihomo.pending.exe'
   Move-Item -LiteralPath $candidate.FullName -Destination $pending -Force -ErrorAction Stop
   return [pscustomobject]@{Updated=$false;Pending=$true;Version=$found.Text}
  }
  return (Install-MihomoExecutable $candidate.FullName $found.Number)
 }finally{
  $stageItem=Get-Item -LiteralPath $stage -ErrorAction SilentlyContinue
  if($stageItem -and $stageItem.Parent.FullName -eq $runtime -and $stageItem.Name -match '^mihomo-update-[0-9a-f]{32}$'){
   Remove-Item -LiteralPath $stageItem.FullName -Recurse -Force -ErrorAction SilentlyContinue
  }
 }
}
function Install-PendingMihomoCore {
 if($script:NoUpdate){return}
 $state=Get-AutoUpdateState
 $pending=Join-Path $Root 'runtime\mihomo.pending.exe'
 if(!$state.pendingCore -and !(Test-Path -LiteralPath $pending -PathType Leaf)){return}
 Set-OperationStage '正在安装待更新的 Mihomo 内核'
 $oldSilent=$script:SilentAutoUpdate
 try{
  if(Test-Path -LiteralPath $pending -PathType Leaf){
   try{$staged=Read-MihomoExecutableVersion $pending}catch{
    Remove-Item -LiteralPath $pending -Force -ErrorAction Stop
    throw
   }
   $current=$null
   if(Test-Path -LiteralPath $Core -PathType Leaf){try{$current=Read-MihomoExecutableVersion $Core}catch{}}
   if(!$current -or $staged.Number -gt $current.Number){
    $result=Install-MihomoExecutable $pending $staged.Number
    Write-AutoUpdateLog ('已应用待更新内核：{0}' -f $result.Version)
   }
   Remove-Item -LiteralPath $pending -Force -ErrorAction Stop
  }else{
   # Older installs may have a pending flag but no staged binary.
   return # Background maintenance recovers a missing staged binary.

  }
  $state.pendingCore=$false
  Save-AutoUpdateState $state
 }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
  Write-AutoUpdateLog ('待更新内核安装失败：'+$_.Exception.Message)
 }finally{$script:SilentAutoUpdate=$oldSilent}
}
$EditExe=Join-Path $Root 'edit.exe'
function Get-OfficialEditPlan([switch]$Quiet){if(!$Quiet){Set-OperationStage '正在检查 Microsoft Edit 版本'};$release=Get-OfficialJson 'https://api.github.com/repos/microsoft/edit/releases/latest';$tag=[string]$release.tag_name;if(!$tag){throw 'Microsoft Edit 未返回最新版本号。'};$asset=@($release.assets|Where-Object{$_.name -match '^edit-\d+(?:\.\d+){1,2}-x86_64-windows\.zip$'}|Select-Object -First 1);if(!$asset.Count){throw 'Microsoft Edit 发布中没有 Windows x64 压缩包。'};$latestVersion=$null;if($tag -match '(?i)v?(?<v>\d+(?:\.\d+){1,2})'){try{$latestVersion=[version]$Matches.v}catch{}};if(!$latestVersion){throw 'Microsoft Edit 发布版本号格式无效。'};$currentText='';$currentVersion=$null;if(Test-Path -LiteralPath $EditExe){try{$currentText=(& $EditExe --version 2>&1|Out-String).Trim()}catch{};if($currentText -match '(?i)(?<v>\d+\.\d+\.\d+)'){try{$currentVersion=[version]$Matches.v}catch{}};if(!$currentVersion){try{$fileVersion=[Diagnostics.FileVersionInfo]::GetVersionInfo($EditExe).ProductVersion;if($fileVersion -match '(?<v>\d+\.\d+\.\d+)'){$currentVersion=[version]$Matches.v;$currentText=$fileVersion}}catch{}}};$isLatest=($currentVersion -and $currentVersion -ge $latestVersion);return [pscustomobject]@{Release=$release;Tag=$tag;Asset=$asset[0];CurrentText=$currentText;CurrentVersion=$currentVersion;LatestVersion=$latestVersion;IsLatest=[bool]$isLatest;Present=(Test-Path -LiteralPath $EditExe)}}
function Update-OfficialEdit($plan){if(!$plan){$plan=Get-OfficialEditPlan};if($plan.IsLatest){return [pscustomobject]@{Updated=$false;Pending=$false;Version=$plan.CurrentText}};if($plan.Present -and !$plan.CurrentVersion){throw '无法读取项目内 edit.exe 的版本，已保留该文件；请确认它是 Microsoft Edit。'};$running=Get-Process edit -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $EditExe}|Select-Object -First 1;if($running){return [pscustomobject]@{Updated=$false;Pending=$true;Version=$plan.CurrentText}};$zip=Join-Path $Root 'runtime\edit-update.zip';$stage=Join-Path $Root 'runtime\edit-update-stage';$backup=Join-Path $Root 'edit.previous.exe';[IO.Directory]::CreateDirectory((Split-Path $zip))|Out-Null
 try{Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue;[IO.Directory]::CreateDirectory($stage)|Out-Null;Set-OperationStage ('正在下载 Microsoft Edit {0}' -f $plan.Tag);Save-VerifiedDownload ([string]$plan.Asset.browser_download_url) $zip ([string]$plan.Asset.digest) '正在下载 Microsoft Edit' -KeepProgress;Set-OperationStage '正在解压 Microsoft Edit';Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force;$candidates=@(Get-ChildItem -LiteralPath $stage -Filter 'edit.exe' -Recurse|Select-Object -First 1);if(!$candidates.Count){throw 'Microsoft Edit 官方压缩包中没有 edit.exe。'};$candidate=$candidates[0].FullName;$verify=(& $candidate --version 2>&1|Out-String).Trim();if($LASTEXITCODE -ne 0 -or $verify -notmatch '(?i)edit' -or $verify -notmatch [regex]::Escape(([string]$plan.LatestVersion))){throw '下载的 edit.exe 未通过版本检查。'};if(Test-Path $backup){Remove-Item $backup -Force -ErrorAction SilentlyContinue};if(Test-Path $EditExe){Move-Item -LiteralPath $EditExe -Destination $backup -Force};try{Copy-Item -LiteralPath $candidate -Destination $EditExe -Force;$installed=(& $EditExe --version 2>&1|Out-String).Trim();if($LASTEXITCODE -ne 0 -or $installed -notmatch [regex]::Escape(([string]$plan.LatestVersion))){throw '新 edit.exe 无法正常运行。'}}catch{if(Test-Path $EditExe){Remove-Item $EditExe -Force -ErrorAction SilentlyContinue};if(Test-Path $backup){Move-Item -LiteralPath $backup -Destination $EditExe -Force};throw};return [pscustomobject]@{Updated=$true;Pending=$false;Version=(($installed -split "`r?`n")[0])}
 }finally{Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue;Remove-Item -LiteralPath ($zip+'.download') -Force -ErrorAction SilentlyContinue;Remove-Item -LiteralPath ($zip+'.bak') -Force -ErrorAction SilentlyContinue;Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}
}
function Test-StartupAsset([string]$Path){if(!(Test-Path -LiteralPath $Path -PathType Leaf)){return $false};try{return ((Get-Item -LiteralPath $Path).Length -gt 0)}catch{return $false}}
function Remove-EmptyStartupAsset([string]$Path){if((Test-Path -LiteralPath $Path -PathType Leaf) -and (Get-Item -LiteralPath $Path).Length -eq 0){Remove-Item -LiteralPath $Path -Force}}
function Remove-MissingGeoRules([string]$Yaml,[bool]$MissingGeoIp,[bool]$MissingGeoSite){
 if($MissingGeoIp){$Yaml=[regex]::Replace($Yaml,'(?m)^\s*- GEOIP,CN,DIRECT,no-resolve\r?\n','')}
 if($MissingGeoSite){
  $Yaml=[regex]::Replace($Yaml,'(?m)^\s*- GEOSITE,CN,DIRECT\r?\n','')
  $lines=@($Yaml -split "`r?`n");$kept=[Collections.Generic.List[string]]::new()
  for($i=0;$i -lt $lines.Count;$i++){
   if($lines[$i] -match "^    'geosite:(?:cn|geolocation-!cn)'\s*:"){$i++;while($i -lt $lines.Count -and $lines[$i] -match '^      -\s'){$i++};$i--;continue}
   $kept.Add($lines[$i])
  }
  $Yaml=$kept -join [Environment]::NewLine
  $lines=@($Yaml -split "`r?`n");$policy=-1;for($i=0;$i -lt $lines.Count;$i++){if($lines[$i] -match '^  nameserver-policy:\s*$'){$policy=$i;break}}
  if($policy -ge 0){$hasEntry=$false;for($i=$policy+1;$i -lt $lines.Count;$i++){if($lines[$i] -match '^  [A-Za-z0-9_-]+\s*:'){break};if($lines[$i] -match '^    \S'){$hasEntry=$true;break}};if(!$hasEntry){$lines=[Collections.Generic.List[string]]::new([string[]]$lines);$lines.RemoveAt($policy);$Yaml=$lines -join [Environment]::NewLine}}
 }
 return $Yaml
}
function Ensure-StartupAssets{
 Set-OperationStage '检查启动所需文件'
 if(!(Test-StartupAsset $Core)){
  Remove-EmptyStartupAsset $Core
  try{$plan=Get-OfficialCorePlan -Quiet -Force;Update-OfficialCore $plan -Force|Out-Null}
  catch{$detail=[string]$_.Exception.Message;if($detail -match '(?i)无法连接到远程服务器|unable to connect to the remote server|remote name could not be resolved|name or service not known|connection timed out'){throw '无法连接到远程服务器且缺少内核文件。'};throw}
  if(!(Test-StartupAsset $Core)){throw '无法连接到远程服务器且缺少内核文件。'}
 }
}
function Get-AlibabaBeijingTime{
 $epoch=[datetime]::SpecifyKind([datetime]::new(1900,1,1,0,0,0),[DateTimeKind]::Utc)
 foreach($server in @('ntp.aliyun.com','ntp1.aliyun.com','ntp2.aliyun.com')){$udp=$null;try{$udp=[Net.Sockets.UdpClient]::new();$udp.Client.ReceiveTimeout=900;$udp.Client.SendTimeout=900;$udp.Connect($server,123);$request=New-Object byte[] 48;$request[0]=0x1B;$null=$udp.Send($request,$request.Length);$remote=[Net.IPEndPoint]::new([Net.IPAddress]::Any,0);$response=$udp.Receive([ref]$remote);if($response.Length -lt 48){continue};$mode=$response[0] -band 7;$stratum=[int]$response[1];if($mode -notin @(4,5) -or $stratum -lt 1 -or $stratum -gt 15){continue};$seconds=([int64]$response[40] -shl 24) -bor ([int64]$response[41] -shl 16) -bor ([int64]$response[42] -shl 8) -bor [int64]$response[43];$fraction=([int64]$response[44] -shl 24) -bor ([int64]$response[45] -shl 16) -bor ([int64]$response[46] -shl 8) -bor [int64]$response[47];$utc=$epoch.AddSeconds($seconds).AddSeconds($fraction/4294967296.0);return [TimeZoneInfo]::ConvertTimeFromUtc($utc,[TimeZoneInfo]::FindSystemTimeZoneById('China Standard Time'))}catch{}finally{if($udp){$udp.Dispose()}}}
 return $null
}
function Get-AutoUpdateState{if(Test-Path -LiteralPath $AutoUpdateStateFile){try{$state=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($AutoUpdateStateFile,[Text.Encoding]::UTF8));if($null -eq $state.PSObject.Properties['pendingEdit']){$state|Add-Member -MemberType NoteProperty -Name pendingEdit -Value $false};return $state}catch{}};return [pscustomobject]@{lastCheckedMonth='';pendingCore=$false;pendingEdit=$false}}
function Get-AutoUpdatePeriod([datetime]$BeijingTime){if($BeijingTime.Day -ge 15){return $BeijingTime.ToString('yyyy-MM')};return $BeijingTime.AddMonths(-1).ToString('yyyy-MM')}
function Save-AutoUpdateState($state){[IO.Directory]::CreateDirectory((Split-Path -Parent $AutoUpdateStateFile))|Out-Null;[IO.File]::WriteAllText($AutoUpdateStateFile,(ConvertTo-Json -InputObject $state -Depth 5),[Text.UTF8Encoding]::new($false))}
function Write-AutoUpdateLog([string]$message){try{$path=Join-Path $Root 'logs\auto-update.log';[IO.Directory]::CreateDirectory((Split-Path -Parent $path))|Out-Null;$stamp=[datetime]::Now.ToString('yyyy-MM-dd HH:mm:ss');[IO.File]::AppendAllText($path,('[{0}] {1}{2}' -f $stamp,$message,[Environment]::NewLine),[Text.Encoding]::UTF8)}catch{}}
function Test-MonthlyMaintenanceDue {
 if($script:NoUpdate){return $false}
 $state=Get-AutoUpdateState
 $period=Get-AutoUpdatePeriod ([datetime]::UtcNow.AddHours(8))
 return ($state.pendingEdit -or ($state.pendingCore -and ![IO.File]::Exists((Join-Path $Root 'runtime\mihomo.pending.exe'))) -or $state.lastCheckedMonth -ne $period)
}
function Start-MonthlyMaintenance {
 if($ElevatedChild -or $script:NoUpdate){return}
 try{
  if(!(Test-MonthlyMaintenanceDue)){return}
  $engine=if($PSVersionTable.PSEdition -eq 'Core'){'pwsh.exe'}else{'powershell.exe'}
  $arguments='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -MonthlyWorker' -f (Join-Path $Root 'main.ps1')
  Start-Process -FilePath (Join-Path $PSHOME $engine) -ArgumentList $arguments -WorkingDirectory $Root -WindowStyle Hidden -ErrorAction Stop
  Write-Host '已启动后台自动更新检查。' -ForegroundColor DarkGray
 }catch{Write-AutoUpdateLog $_.Exception.Message;Write-Host '未能启动后台自动更新检查。' -ForegroundColor Yellow}
}
function Invoke-MonthlyWorker {
 $lock=$null
 try{
  [IO.Directory]::CreateDirectory((Split-Path $AutoUpdateLockFile))|Out-Null
  $lock=[IO.File]::Open($AutoUpdateLockFile,'OpenOrCreate','ReadWrite','None')
  if(Test-MonthlyMaintenanceDue){
   Write-AutoUpdateLog '开始后台自动更新检查。'
   Invoke-MonthlyAutoUpdate
  }
 }catch{Write-AutoUpdateLog $_.Exception.Message}finally{if($lock){$lock.Dispose()}}
}
function Invoke-MonthlyAutoUpdate {
 if($script:NoUpdate){return}
 $oldSilent=$script:SilentAutoUpdate
 if(!$oldSilent -and $script:ShowWaitProgress){$script:ProgressMessage='正在启动 Mihomo'}
 $script:SilentAutoUpdate=$true
 try{
  $state=Get-AutoUpdateState
  if($state.pendingEdit){
   try{
    $editResult=Update-OfficialEdit (Get-OfficialEditPlan -Quiet)
    if(!$editResult.Pending){$state.pendingEdit=$false;Save-AutoUpdateState $state}
   }catch{Write-AutoUpdateLog ('待更新 Microsoft Edit 安装失败：'+$_.Exception.Message)}
  }
  $now=Get-AlibabaBeijingTime
  if(!$now){Write-AutoUpdateLog '阿里云 NTP 不可用，本次跳过月度自动检查。';return}
  $month=Get-AutoUpdatePeriod $now
  $due=([string]$state.lastCheckedMonth -ne $month)
  $pending=Join-Path $Root 'runtime\mihomo.pending.exe'
  $recoverPending=$state.pendingCore -and !(Test-Path -LiteralPath $pending -PathType Leaf)
  if(!$due -and !$recoverPending){return}
  $complete=$true
  if($due){
   try{
    $sources=Update-OfficialSources
    Write-AutoUpdateLog ('规则资源更新 {0} 个，已是最新 {1} 个。' -f $sources.Updated,$sources.Skipped)
   }catch{$complete=$false;Write-AutoUpdateLog ('月度规则资源检查失败：'+$_.Exception.Message)}
  }
  try{
   $plan=Get-OfficialCorePlan -Quiet
   if(!$plan.IsLatest){
    $running=Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1
    if($running -or $MonthlyWorker){
     $staged=$null
     if(Test-Path -LiteralPath $pending -PathType Leaf){try{$staged=Read-MihomoExecutableVersion $pending}catch{}}
     if(!$staged -or $staged.Number -lt $plan.LatestVersion){$null=Update-OfficialCore $plan -StageOnly}
     $state.pendingCore=$true
     Write-AutoUpdateLog '新版 Mihomo 已下载，下次启动核心前安装。'
    }else{
     $result=Update-OfficialCore $plan
     $state.pendingCore=$false
     Write-AutoUpdateLog ('内核已更新：'+$result.Version)
    }
   }else{$state.pendingCore=$false}
   Save-AutoUpdateState $state
  }catch{$complete=$false;Write-AutoUpdateLog ('月度内核检查失败：'+$_.Exception.Message)}
  if($due){
   if(!$state.pendingEdit){
    try{
     $edit=Update-OfficialEdit (Get-OfficialEditPlan -Quiet)
     $state.pendingEdit=[bool]$edit.Pending
    }catch{$complete=$false;Write-AutoUpdateLog ('月度 Microsoft Edit 检查失败：'+$_.Exception.Message)}
   }
   if($complete){$state.lastCheckedMonth=$month;Write-AutoUpdateLog ('月度检查完成（{0}）。' -f $month)}
   Save-AutoUpdateState $state
  }
 }catch{Write-AutoUpdateLog ('月度自动更新失败：'+$_.Exception.Message)}finally{$script:SilentAutoUpdate=$oldSilent}
}
function ConvertTo-LightTunnelVersion([string]$Text) {
 if($Text -notmatch '^\d+(?:\.\d+){0,3}$'){throw ('无效的 LightTunnel 版本号：'+$Text)}
 $parts=@($Text.Split('.'));while($parts.Count -lt 3){$parts+= '0'}
 return [version]($parts -join '.')
}
function Get-LightTunnelVersionInfo {
 [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
 $text=Get-HttpTextWithProgress $LightTunnelVersionInfoUrl '正在检查 LightTunnel 更新' 15
 try{$obj=ConvertFrom-Json -InputObject $text -ErrorAction Stop;$main=[string]$obj.main;$completion=[string]$obj.completion}catch{$main='';$completion='';foreach($line in ($text -split "`r?`n")){if($line -match '^\s*(?:main|main\.ps1)\s*[:=]\s*["'']?(?<v>\d+(?:\.\d+){1,3})'){$main=$Matches.v};if($line -match '^\s*(?:completion|install|Install\.ps1)\s*[:=]\s*["'']?(?<v>\d+(?:\.\d+){1,3})'){$completion=$Matches.v}}}
 if(!$main -or !$completion){throw 'GitHub version-info 格式无效；需要 main 与 completion 两个版本号。'}
 try{$mainVersion=ConvertTo-LightTunnelVersion $main;$completionVersion=ConvertTo-LightTunnelVersion $completion}catch{throw 'GitHub version-info 中的版本号无效。'}
 return [pscustomobject]@{Main=$mainVersion;Completion=$completionVersion;CompletionText=$completion}
}
function Get-PxCompletionVersionText {
 $versionPath=Join-Path $Root 'runtime\lighttunnel-completion-version.txt';if(Test-Path -LiteralPath $versionPath){try{$value=[IO.File]::ReadAllText($versionPath,[Text.Encoding]::ASCII).Trim();if($value -match '^\d+(?:\.\d+){0,3}$'){return $value}}catch{}}
 foreach($profile in @([string]$PROFILE,(Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),(Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Microsoft.PowerShell_profile.ps1'))){if(Test-Path -LiteralPath $profile){$body=[IO.File]::ReadAllText($profile,[Text.Encoding]::UTF8);if($body -match '(?m)^# LightTunnel px completion version: (?<v>\d+(?:\.\d+){0,3})$'){return $Matches.v};if($body.Contains('# LightTunnel px completion BEGIN') -and $body.Contains('# LightTunnel px completion END') -and $body -match 'Register-ArgumentCompleter\s+-CommandName\s+px'){return '1.0.0'}}}
 return '0'
}
function Get-PxCompletionVersion {return (ConvertTo-LightTunnelVersion (Get-PxCompletionVersionText))}
function Sync-LightTunnelDisplayVersion([string]$Version) {
 $key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\LightTunnel'
 if(!(Test-Path -LiteralPath $key)){return}
 $entry=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
 if(!$entry.InstallLocation){return}
 $registeredRoot=[IO.Path]::GetFullPath([string]$entry.InstallLocation).TrimEnd('\')
 if($registeredRoot -ine $Root.TrimEnd('\') -or [string]$entry.DisplayVersion -eq $Version){return}
 Set-ItemProperty -LiteralPath $key -Name DisplayVersion -Value $Version -ErrorAction Stop
}
function Update-LightTunnelCompletion($Latest) {
 $runtime=Join-Path $Root 'runtime'
 $id=[guid]::NewGuid().ToString('N')
 $temp=Join-Path $runtime "Install.$id.update.ps1"
 $receipt=Join-Path $runtime "completion.$id.json"
 $backup=Join-Path $runtime "Install.$id.previous.ps1"
 $installer=Join-Path $Root 'Install.ps1'
 $marker=Join-Path $runtime 'lighttunnel-completion-version.txt'
 $previousMarker=if(Test-Path -LiteralPath $marker){,[IO.File]::ReadAllBytes($marker)}else{$null}
 $previousExit=$global:LASTEXITCODE
 $hadInstaller=Test-Path -LiteralPath $installer
 $installedCandidate=$false
 try{
  Save-HttpFileWithProgress $LightTunnelInstallerUrl $temp '正在下载 LightTunnel 更新' 45
  $parseErrors=$null
  [System.Management.Automation.Language.Parser]::ParseFile($temp,[ref]$null,[ref]$parseErrors)|Out-Null
  if($parseErrors.Count){throw '下载的 Install.ps1 语法检查失败。'}
  $body=[IO.File]::ReadAllText($temp,[Text.Encoding]::UTF8)
  $match=[regex]::Match($body,'(?m)^\$PxCompletionVersion\s*=.*?else\s*\{\s*["''](?<v>\d+(?:\.\d+){0,3})["'']\s*\}')
  if($body -notmatch "'UpdateCompletion'" -or !$match.Success -or (ConvertTo-LightTunnelVersion $match.Groups['v'].Value) -ne $Latest.Completion){throw 'Install.ps1 补全版本与 version-info 不一致，或不支持更新补全。'}
  if($hadInstaller){Move-Item -LiteralPath $installer -Destination $backup -ErrorAction Stop}
  Move-Item -LiteralPath $temp -Destination $installer -ErrorAction Stop
  $installedCandidate=$true
  $global:LASTEXITCODE=0
  & $installer -Action UpdateCompletion -InstallRoot $Root -CompletionVersion $Latest.CompletionText -ResultPath $receipt -Quiet *> $null
  $installExit=$global:LASTEXITCODE
  $result=if(Test-Path -LiteralPath $receipt){ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($receipt,[Text.Encoding]::UTF8))}
  if($installExit -ne 0 -or !$result -or $result.success -ne $true){
   $detail=if($result -and $result.message){[string]$result.message}else{'安装器未返回成功结果。'}
   throw $detail
  }
  if(!(Test-Path -LiteralPath $marker) -or [IO.File]::ReadAllText($marker).Trim() -ne $Latest.CompletionText){throw '安装器未写入正确的补全版本。'}
  Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
 }catch{
  if($installedCandidate){Remove-Item -LiteralPath $installer -Force -ErrorAction Stop}
  if(Test-Path -LiteralPath $backup){Move-Item -LiteralPath $backup -Destination $installer -Force -ErrorAction Stop}
  if($installedCandidate){
   if($null -ne $previousMarker){[IO.File]::WriteAllBytes($marker,$previousMarker)}
   else{Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue}
  }
  throw
 }finally{
  $global:LASTEXITCODE=$previousExit
  Remove-Item -LiteralPath $temp,$receipt -Force -ErrorAction SilentlyContinue
 }
}
function Invoke-LightTunnelSelfUpdate([switch]$Overwrite) {
 $latest=Get-LightTunnelVersionInfo
 $currentMain=[version]$AppVersion
 $installedCompletion=ConvertTo-LightTunnelVersion (Get-PxCompletionVersionText)
 $success=[Collections.Generic.List[string]]::new()
 $failures=[Collections.Generic.List[string]]::new()
 $status=[Collections.Generic.List[string]]::new()
 if($latest.Main -gt $currentMain -or ($Overwrite -and $latest.Main -eq $currentMain)){
  $temp=Join-Path $Root ('runtime\main.'+[guid]::NewGuid().ToString('N')+'.update')
  $backup=Join-Path $Root 'runtime\main.ps1.previous'
  $installedMain=Join-Path $Root 'main.ps1'
  try{
   [IO.Directory]::CreateDirectory((Split-Path -Parent $temp))|Out-Null
   Save-HttpFileWithProgress $LightTunnelMainUrl $temp '正在下载 LightTunnel 更新' 45
   $parseErrors=$null
   [System.Management.Automation.Language.Parser]::ParseFile($temp,[ref]$null,[ref]$parseErrors)|Out-Null
   if($parseErrors.Count){throw '下载的主程序语法检查失败。'}
   $body=[IO.File]::ReadAllText($temp,[Text.Encoding]::UTF8)
   $match=[regex]::Match($body,'(?m)^\$AppVersion\s*=\s*["''](?<v>\d+(?:\.\d+){1,3})["'']')
   if(!$match.Success -or [version]$match.Groups['v'].Value -ne $latest.Main){throw '主程序版本与 version-info 不一致。'}
   if((Get-FileSha256 $temp) -ne (Get-FileSha256 $installedMain)){
    Move-Item -LiteralPath $installedMain -Destination $backup -Force -ErrorAction Stop
    try{Move-Item -LiteralPath $temp -Destination $installedMain -ErrorAction Stop}
    catch{Move-Item -LiteralPath $backup -Destination $installedMain -Force -ErrorAction Stop;throw}
    $currentMain=$latest.Main
    $success.Add(('LightTunnel 主程序已更新至 {0}。' -f $currentMain))
   }elseif($Overwrite){$status.Add(('LightTunnel 主程序文件已是 {0}。' -f $currentMain))}
  }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
   $failures.Add(('LightTunnel 主程序更新失败：{0}。' -f (Normalize-ErrorDetail $_.Exception.Message)))
  }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
 }elseif($latest.Main -lt $currentMain){
  $status.Add(('LightTunnel 主程序本地版本 {0} 高于远程版本 {1}。' -f $currentMain,$latest.Main))
 }
 try{Sync-LightTunnelDisplayVersion ([string]$currentMain)}
 catch{$failures.Add(('Windows 已安装应用版本登记更新失败：{0}。' -f (Normalize-ErrorDetail $_.Exception.Message)))}

 if($latest.Completion -gt $installedCompletion -or ($Overwrite -and $latest.Completion -eq $installedCompletion)){
  try{
   [IO.Directory]::CreateDirectory((Join-Path $Root 'runtime'))|Out-Null
   Update-LightTunnelCompletion $latest
   $success.Add(('px Tab 补全已更新至版本 {0}。' -f $latest.CompletionText))
  }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
   $failures.Add(('px Tab 补全更新失败：{0}。' -f (Normalize-ErrorDetail $_.Exception.Message)))
  }
 }elseif($latest.Completion -lt $installedCompletion){
  $status.Add(('px Tab 补全本地版本高于远程版本 {0}。' -f $latest.CompletionText))
 }
 if(!$success.Count -and !$failures.Count -and !$status.Count){$status.Add('LightTunnel 已是最新。')}
 return [pscustomobject]@{SuccessLines=$success.ToArray();FailureLines=$failures.ToArray();StatusLines=$status.ToArray()}
}
function Format-LightTunnelUpdateResult($Result) {
 $lines=[Collections.Generic.List[string]]::new()
 if($Result.SuccessLines.Count){$lines.Add('更新成功：');$lines.AddRange([string[]]$Result.SuccessLines)}
 if($Result.FailureLines.Count){if($lines.Count){$lines.Add('')};$lines.Add('更新失败：');$lines.AddRange([string[]]$Result.FailureLines)}
 if($Result.StatusLines.Count){if($lines.Count){$lines.Add('')};$lines.AddRange([string[]]$Result.StatusLines)}
 return ($lines -join [Environment]::NewLine)
}
function Invoke-UpdateCommand([string]$subcommand,[string]$argument){
 if(!$subcommand){$subcommand='all'};$normalized=$subcommand.ToLowerInvariant();$script:UpdateCheckOnly=$false
 if($normalized -notin @('sources','mihomo','lighttunnel')){Invoke-UpdateCommandLegacy $subcommand $argument;return}
 $overwrite=($argument -ieq 'overwrite');if($argument -and !$overwrite){throw ("命令 'update {0}' 只接受参数 'overwrite'。输入 ? 或 /? 查看帮助。" -f $normalized)}
 $script:UpdateFinalMessage=$null;$script:UpdateHadFailure=$false
 if($normalized -eq 'sources'){
  try{
   $sources=if($overwrite){Update-OfficialSources -Force}else{Update-OfficialSources}
   if($overwrite){Set-UpdateFinalMessage '更新成功：规则资源文件已覆盖。'}
   elseif($sources.Updated -gt 0){Set-UpdateFinalMessage '更新成功：规则资源文件已更新。'}
   else{$script:UpdateCheckOnly=$true;Set-UpdateFinalMessage '规则资源文件已是最新。'}
  }catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;Set-UpdateFinalMessage '更新失败：规则资源文件更新失败。'}
  return
 }
 if($normalized -eq 'mihomo'){
  $restartCore=$false
  try{
   $plan=if($overwrite){Get-OfficialCorePlan -Force}else{Get-OfficialCorePlan}
   if(!$overwrite -and $plan.IsLatest){$script:UpdateCheckOnly=$true;Set-UpdateFinalMessage 'Mihomo 内核已是最新。';return}
   if(Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1){Ensure-Admin;if($script:ElevationRequested){return};Stop-Core *> $null;$restartCore=$true}
   $core=Update-OfficialCore $plan -Force:$overwrite
   if($overwrite){Set-UpdateFinalMessage ('更新成功：Mihomo 内核已覆盖至 {0}。' -f $core.Version)}else{Set-UpdateFinalMessage ('更新成功：Mihomo 内核已更新至 {0}。' -f $core.Version)}
  }catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;Set-UpdateFinalMessage '更新失败：Mihomo 内核更新失败。'}
  finally{if($restartCore){try{Start-Core *> $null}catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;$script:UpdateFinalMessage += "`n核心重新启动失败。"}}}
  return
 }
 try{
  $result=Invoke-LightTunnelSelfUpdate -Overwrite:$overwrite
  $script:UpdateFinalMessage=Format-LightTunnelUpdateResult $result
  if($result.FailureLines.Count){$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1}
 }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
  $script:UpdateHadFailure=$true;$global:LASTEXITCODE=1
  $script:UpdateFinalMessage=('更新失败：LightTunnel 版本检查失败：{0}。' -f (Normalize-ErrorDetail $_.Exception.Message))
 }
}
function Invoke-UpdateCommandLegacy([string]$subcommand,[string]$argument){
 if(!$subcommand){$subcommand='all'}
 $normalized=$subcommand.ToLowerInvariant();if($normalized -eq 'sub'){$target=$argument;if(!$target){$script:PendingUpdateTarget=$null;Invoke-InteractivePage {$script:PendingUpdateTarget=Read-UpdateSubscriptionSelection};$target=$script:PendingUpdateTarget;if(!$target){return}};Update-Subscriptions $target;return}
 if($normalized -notin @('all','sources','mihomo')){throw "命令 'update' 不接受参数 '$subcommand'。输入 ? 或 /? 查看帮助。"}
 $restartCore=$false;$script:UpdateFinalMessage=$null;$script:UpdateHadFailure=$false
 if($normalized -eq 'sources'){
  try{$sources=Update-OfficialSources -Force;if($sources.Updated){Set-UpdateFinalMessage '更新成功：规则资源文件已更新。'}else{Set-UpdateFinalMessage '规则资源文件已是最新。'}}catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;Set-UpdateFinalMessage '更新失败：规则资源文件更新失败。'}
  return
 }
 if($normalized -eq 'mihomo'){
  try{$corePlan=Get-OfficialCorePlan -Force;if(Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1){Ensure-Admin;if($script:ElevationRequested){return};Stop-Core *> $null;$restartCore=$true};$core=Update-OfficialCore $corePlan -Force;if($core.Updated){Set-UpdateFinalMessage ('更新成功：Mihomo 内核已更新至 {0}。' -f $core.Version)}else{Set-UpdateFinalMessage 'Mihomo 内核已是最新。'}}catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;Set-UpdateFinalMessage '更新失败：Mihomo 内核更新失败。'}finally{if($restartCore){try{Start-Core *> $null}catch{$script:UpdateHadFailure=$true;$global:LASTEXITCODE=1;$script:UpdateFinalMessage += "`n核心重新启动失败。"}}}
  return
 }

  $catalog=Get-SubscriptionCatalog;$remote=@($catalog.subscriptions|Where-Object{$_ -and !(Is-ImportedSubscription $_) -and [string]$_.url -match '^https?://'});$skippedProfiles=@($catalog.subscriptions|Where-Object{Is-ImportedSubscription $_});$result=[pscustomobject]@{Success=0;Failed=0;SucceededProfiles=@();FailedProfiles=@()};$activeReloadOk=$true
  if($remote.Count){try{$result=Update-RemoteSubscriptions $remote 50;$activeReloadOk=Reload-UpdatedActiveProvider @($result.SucceededProfiles) 7}catch{$result=[pscustomobject]@{Success=0;Failed=$remote.Count;SucceededProfiles=@();FailedProfiles=@($remote)};$script:UpdateHadFailure=$true}}
  $subscriptionLines=[Collections.Generic.List[string]]::new();$successLines=[Collections.Generic.List[string]]::new();$failureLines=[Collections.Generic.List[string]]::new();$neutralLines=[Collections.Generic.List[string]]::new();if(!$activeReloadOk -and $script:SubscriptionReloadNotice){$failureLines.Add($script:SubscriptionReloadNotice);$script:UpdateHadFailure=$true}
 if($remote.Count){$successIds=@($result.SucceededProfiles|ForEach-Object{[string]$_.id});$successNames=@($remote|Where-Object{$successIds -contains [string]$_.id}|ForEach-Object{'“{0}”' -f $_.name});$failureNames=@($remote|Where-Object{$successIds -notcontains [string]$_.id}|ForEach-Object{'“{0}”' -f $_.name});if($successNames.Count){$subscriptionLines.Add(($successNames -join ' ')+' 订阅更新成功。')};if($failureNames.Count){$subscriptionLines.Add(($failureNames -join ' ')+' 订阅更新失败。');$script:UpdateHadFailure=$true}};if($skippedProfiles.Count){$skippedNames=@($skippedProfiles|ForEach-Object{'“{0}”' -f $_.name});$subscriptionLines.Add(($skippedNames -join ' ')+' 跳过。')};if(!$remote.Count -and !$skippedProfiles.Count){$subscriptionLines.Add('没有可更新的订阅')}
 try{$sources=Update-OfficialSources;if($sources.Updated){$successLines.Add('规则资源文件已更新。')}else{$neutralLines.Add('规则资源文件已是最新。')}}catch{$failureLines.Add('规则资源文件更新失败。');$script:UpdateHadFailure=$true}
 try{
  $lightTunnel=Invoke-LightTunnelSelfUpdate
  $successLines.AddRange([string[]]$lightTunnel.SuccessLines)
  $failureLines.AddRange([string[]]$lightTunnel.FailureLines)
  $neutralLines.AddRange([string[]]$lightTunnel.StatusLines)
  if($lightTunnel.FailureLines.Count){$script:UpdateHadFailure=$true}
 }catch [System.Management.Automation.PipelineStoppedException]{throw}catch [System.OperationCanceledException]{throw}catch{
  $failureLines.Add(('LightTunnel 版本检查失败：{0}。' -f (Normalize-ErrorDetail $_.Exception.Message)));$script:UpdateHadFailure=$true
 }
 try{
  Set-OperationStage '正在检查 Mihomo 内核版本';$corePlan=Get-OfficialCorePlan -Quiet
  if(!$corePlan.IsLatest -and (Get-Process mihomo -ErrorAction SilentlyContinue|Where-Object{$_.Path -eq $Core}|Select-Object -First 1)){
   Ensure-Admin 'mihomo'
   if(!$script:ElevationRequested){Stop-Core *> $null;$restartCore=$true}
  }
  if($script:ElevationRequested){
   $coreMessage=[string]$script:ElevationResultMessage
   if($coreMessage.StartsWith('更新成功：')){$successLines.Add($coreMessage.Substring('更新成功：'.Length))}
   elseif($coreMessage.StartsWith('更新失败：')){$failureLines.Add($coreMessage.Substring('更新失败：'.Length));$script:UpdateHadFailure=$true}
   elseif($coreMessage){$neutralLines.Add($coreMessage)}
   else{throw '管理员子进程未返回内核更新结果。'}
  }else{
   $core=Update-OfficialCore $corePlan
   if($core.Updated){$successLines.Add(('Mihomo 内核已更新至 {0}。' -f $core.Version))}else{$neutralLines.Add('Mihomo 内核已是最新。')}
  }
 }catch{$failureLines.Add('Mihomo 内核更新失败。');$script:UpdateHadFailure=$true}
 try{Set-OperationStage '正在检查 Microsoft Edit 版本';$editPlan=Get-OfficialEditPlan -Quiet;$editResult=Update-OfficialEdit $editPlan;$state=Get-AutoUpdateState;$state.pendingEdit=[bool]$editResult.Pending;Save-AutoUpdateState $state;if($editResult.Pending){$neutralLines.Add('Microsoft Edit 正在使用，待下次启动更新。')}elseif($editResult.Updated){$successLines.Add(('Microsoft Edit 已更新至 {0}。' -f $editResult.Version))}else{$neutralLines.Add('Microsoft Edit 已是最新。')}}catch{$failureLines.Add('Microsoft Edit 更新失败。');$script:UpdateHadFailure=$true}
 if($restartCore){try{Start-Core *> $null}catch{$failureLines.Add('Mihomo 核心重新启动失败');$script:UpdateHadFailure=$true}}
 $lines=[Collections.Generic.List[string]]::new();foreach($line in $subscriptionLines){$lines.Add($line)};if($successLines.Count){if($lines.Count){$lines.Add('')};$lines.Add('更新成功：');foreach($line in $successLines){$lines.Add($line)}};if($failureLines.Count){if($lines.Count){$lines.Add('')};$lines.Add('更新失败：');foreach($line in $failureLines){$lines.Add($line)}};if($neutralLines.Count){if($lines.Count){$lines.Add('')};foreach($line in $neutralLines){$lines.Add($line)}};$script:UpdateFinalMessage=$lines -join [Environment]::NewLine;if($script:UpdateHadFailure){$global:LASTEXITCODE=1}
 if($script:ElevationRequested){$script:ElevationResultMessage=$script:UpdateFinalMessage}
}
function Get-SubscriptionTextKind([string]$Text){$value=$Text.TrimStart([char]0xFEFF);if($value -match '(?m)^\s*proxies\s*:'){return 'yaml'};if($value -match '(?im)^\s*(?:ss|ssr|vmess|vless|trojan|hysteria2|hy2|anytls|tuic|socks5?|https?)://'){return 'links'};return ''}
function Convert-SubscriptionLinkFragments([string]$Text,[switch]$Encode){$pattern='(?im)^(?<prefix>\s*(?:ss|ssr|vmess|vless|trojan|hysteria2|hy2|anytls|tuic|socks5?|https?)://[^#\r\n]*#)(?<fragment>[^\r\n]*)';$result=[regex]::Replace($Text,$pattern,[System.Text.RegularExpressions.MatchEvaluator]{param($match)$fragment=[string]$match.Groups['fragment'].Value;if($Encode){$converted=[uri]::EscapeDataString($fragment)}else{if($fragment -match '%[0-9A-Fa-f]{2}'){$fragment=[uri]::UnescapeDataString($fragment)};if($fragment -match '[\u3400-\u9fff]' -and $fragment.Contains('+')){$fragment=$fragment.Replace('+',' ')};$converted=$fragment};return [string]$match.Groups['prefix'].Value+$converted});return [pscustomobject]@{Text=$result;Changed=($result -cne $Text)}}
function Read-SubscriptionEditDocument([string]$Path){
 $raw=[IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8);$base64=ConvertFrom-Base64Text $raw;$kind=if($base64.Success){Get-SubscriptionTextKind $base64.Text}else{''};if(!$kind){$kind=Get-SubscriptionTextKind $raw;if($kind -eq 'links'){$display=Convert-SubscriptionLinkFragments $raw;return [pscustomobject]@{IsBase64=$false;Text=$display.Text;Kind=$kind;UrlSafe=$false;HadPadding=$true;FragmentsEncoded=[bool]$display.Changed}};return [pscustomobject]@{IsBase64=$false;Text=$raw;Kind=$kind;UrlSafe=$false;HadPadding=$true;FragmentsEncoded=$false}}
 $text=$base64.Text;$fragmentsEncoded=$false;if($kind -eq 'links'){$display=Convert-SubscriptionLinkFragments $text;$text=$display.Text;$fragmentsEncoded=[bool]$display.Changed};return [pscustomobject]@{IsBase64=$true;Text=$text;Kind=$kind;UrlSafe=$base64.UrlSafe;HadPadding=$base64.HadPadding;FragmentsEncoded=$fragmentsEncoded}
}
function Test-SubscriptionEditDocument([string]$Path,[string]$Kind){
 if($Kind -eq 'yaml'){try{$section=Get-ProxySection $Path;return ($section.Count -gt 0)}catch{return $false}}
 if($Kind -eq 'links'){$text=[IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8);return ([regex]::Matches($text,'(?im)^\s*(?:ss|ssr|vmess|vless|trojan|hysteria2|hy2|anytls|tuic|socks5?|https?)://').Count -gt 0)}
 return $false
}
function Invoke-EditCommand([string]$target,[string]$argument){
 if(!$target){throw "命令 'edit' 缺少目标。可用：sub、config、merge、script。输入 ? 或 /? 查看帮助。"}
 $path=$null
 switch($target.ToLowerInvariant()){
  'sub'{
  if(!$argument){$path=$SubscriptionsFile}
    else{if($argument -notmatch '^\d+$'){throw "命令 'edit sub' 的参数必须是订阅序号。"};$catalog=Get-SubscriptionCatalog;$items=@($catalog.subscriptions);$index=[int]$argument;if($index -lt 1 -or $index -gt $items.Count){throw '订阅序号不存在。'};$profile=$items[$index-1];if($profile.url){$null=Set-SubscriptionCachePath ([string]$profile.url);$path=$script:CacheFile}elseif($profile.path){$path=[string]$profile.path;if(![IO.Path]::IsPathRooted($path)){$path=Join-Path $Root $path}}else{throw '该订阅没有可编辑的原始文件。'} }
  }
  'config'{$path=$ConfigTemplate}
  'merge'{$path=Join-Path $Root 'config\merge.yaml'}
   'script'{$candidates=@((Join-Path $Root 'config\override.ps1'),(Join-Path $Root 'override.ps1'));$path=@($candidates|Where-Object{Test-Path -LiteralPath $_ -PathType Leaf}|Select-Object -First 1);if(!$path){throw '没有找到 PowerShell 覆写脚本；支持 config\override.ps1 或项目根目录下的 override.ps1。Clash Verge JavaScript 脚本不受支持。'}}
  default{throw "未知编辑目标 '$target'。可用：sub、config、merge、script。"}
 }
  if($path -is [array]){$path=[string]$path[0]};if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw ('文件不存在：{0}' -f $path)}
  $editPath=$path;$base64Document=$null;$tempEditPath=$null;$tempEncodedPath=$null
   if($target -ieq 'sub' -and $argument){$base64Document=Read-SubscriptionEditDocument $path;if($base64Document.IsBase64 -or $base64Document.FragmentsEncoded){$tempEditPath=Join-Path (Split-Path -Parent $path) ('edit-sub-'+[guid]::NewGuid().ToString('N')+'.txt');[IO.File]::WriteAllText($tempEditPath,$base64Document.Text,[Text.UTF8Encoding]::new($false));$editPath=$tempEditPath}}
 $editor=Join-Path $Root 'edit.exe'
 if(!(Test-Path -LiteralPath $editor -PathType Leaf)){
  $editor=$null
  $systemEdit=Join-Path $env:WINDIR 'System32\edit.exe'
  if(Test-Path -LiteralPath $systemEdit -PathType Leaf){$editor=$systemEdit}
  if(!$editor){$command=Get-Command 'edit.exe' -CommandType Application -ErrorAction SilentlyContinue|Select-Object -First 1;if($command){$editor=[string]$command.Source}}
  if(!$editor){$where=Join-Path $env:WINDIR 'System32\where.exe';if(Test-Path -LiteralPath $where){$located=@(& $where 'edit.exe' 2>$null);foreach($candidate in $located){if($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)){$editor=[string]$candidate;break}}}}
  if(!$editor){$notepad=Join-Path $env:WINDIR 'System32\notepad.exe';if(Test-Path -LiteralPath $notepad -PathType Leaf){$editor=$notepad}else{$command=Get-Command 'notepad.exe' -CommandType Application -ErrorAction SilentlyContinue|Select-Object -First 1;if($command){$editor=[string]$command.Source}}}
 }
 if(!$editor){throw '未找到项目或系统 edit.exe，也未找到 notepad.exe。'}
  try{
   if([IO.Path]::GetFileName($editor) -ieq 'notepad.exe'){Start-Process -FilePath $editor -ArgumentList ('"{0}"' -f $editPath) -Wait}else{& $editor $editPath}
    if($base64Document -and ($base64Document.IsBase64 -or $base64Document.FragmentsEncoded)){$edited=[IO.File]::ReadAllText($tempEditPath,[Text.Encoding]::UTF8);$edited=$edited.TrimStart([char]0xFEFF);if($base64Document.FragmentsEncoded){$encodedFragments=Convert-SubscriptionLinkFragments $edited -Encode;$edited=$encodedFragments.Text};$newKind=Get-SubscriptionTextKind $edited;if($newKind -ne $base64Document.Kind -or !(Test-SubscriptionEditDocument $tempEditPath $newKind)){throw '编辑后的订阅格式或节点内容无效；原文件未更改。'};$tempEncodedPath=$tempEditPath+'.encoded';if($base64Document.IsBase64){$encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($edited));if($base64Document.UrlSafe){$encoded=$encoded.Replace('+','-').Replace('/','_')};if(!$base64Document.HadPadding){$encoded=$encoded.TrimEnd('=')};[IO.File]::WriteAllText($tempEncodedPath,$encoded,[Text.Encoding]::ASCII)}else{[IO.File]::WriteAllText($tempEncodedPath,$edited,[Text.UTF8Encoding]::new($false))};Install-SubscriptionCacheAtomically $tempEncodedPath $path}
  }finally{foreach($tempFile in @($tempEditPath,$tempEncodedPath)){if($tempFile -and (Test-Path -LiteralPath $tempFile)){Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue}}}
  if($target -ieq 'sub' -and $argument -and $profile -and (Test-MihomoApi)){$active=Get-ActiveSubscription;if($active -and [string]$active.id -eq [string]$profile.id){$reloaded=Reload-UpdatedActiveProvider @($profile) 7;if(!$reloaded -and $script:SubscriptionReloadNotice){Write-StatusMessage $script:SubscriptionReloadNotice 'Yellow'}}}
}
try{if($MonthlyWorker){Invoke-MonthlyWorker;return}
 if(!$Command){Show-AppInfo;return}
 $known=@('start','stop','restart','status','list','select','current','spinfo','spinfo-set','di','ru','go','logs','test','import','update','recover','sub','sub-add','sub-remove','edit','?')
 if($Command -notin $known){throw ("未知命令：'{0}'。输入 ? 或 /? 查看帮助。" -f $Command)}
 if($ElevatedChild -and $Command -eq 'sub' -and !$Target){throw '管理员子进程未收到订阅序号，已中止切换。请重新运行 sub 并选择序号。'}
 $noArgs=@('start','stop','restart','status','current','spinfo','di','ru','go','test','recover','?')
 if($Command -in $noArgs -and $Target){throw ("命令 '{0}' 不接受参数。输入 ? 或 /? 查看帮助。" -f $Command)}
 if(@($args).Count -gt 0){throw ("命令 '{0}' 收到多余参数。输入 ? 或 /? 查看帮助。" -f $Command)}
 if($Command -eq 'sub' -and $Target -and $Target -notmatch '^\d+$'){throw '命令参数无效。输入 ? 或 /? 查看帮助。'}
 if($Command -eq 'logs' -and $Target){$null=Get-LogLevels $Target}
 if($Command -eq 'update' -and ($NoUpdate -or $NoTest)){throw "命令 'update' 不接受参数 '-noUpdate' 或 '-noTest'。输入 ? 或 /? 查看帮助。"}
  if($Command -eq 'spinfo-set'){if(!$Target){throw 'spinfo-set 需要 reset、exp、website 或 auto。'};if([string]$Target -notin @('reset','exp','website','auto')){throw 'spinfo-set 参数只能是 reset、exp、website 或 auto。'}}
 if($Command -eq 'list' -and $Target -and [string]$Target -notin @('country','type','order','delay')){throw "命令 'list' 不接受参数 '$Target'。可用 country、type、order、delay。输入 ? 或 /? 查看帮助。"}
 if($Command -eq 'list' -and [string]$Target -eq 'delay' -and $NoTest){throw "命令 'list delay' 不接受参数 '-noTest'。输入 ? 或 /? 查看帮助。"}
 if($Command -eq 'select' -and [string]$Target -ieq 'auto' -and $NoTest){throw "命令 'select auto' 不接受参数 '-noTest'。输入 ? 或 /? 查看帮助。"}
  if($Name -and $Command -notin @('import','sub-add','update','edit','spinfo-set')){throw ("命令 '{0}' 不接受参数 '{1}'。输入 ? 或 /? 查看帮助。" -f $Command,$Name)}
 if($Name -and $Command -eq 'update' -and [string]$Target -ne 'sub' -and !(([string]$Target -in @('sources','mihomo','lighttunnel')) -and ([string]$Name -ieq 'overwrite'))){throw ("命令 'update' 不接受参数 '{0}'。输入 ? 或 /? 查看帮助。" -f $Name)}
 switch($Command){
  '?' { Show-Help }
  'import' { if($Target -and $Name){Import-Nodes $Target $Name}else{Invoke-InteractivePage {Import-Nodes $Target $Name}} }
  'start' { Start-Core *> $null;if($ElevatedChild){$message=$script:StartupWarnings -join [Environment]::NewLine;Save-ElevationResult $true $message}elseif($script:ElevationRequested){Show-ConnectedSummary;Start-MonthlyMaintenance;Show-StartupWarnings $script:ElevationResultMessage}else{Show-ConnectedSummary;Start-MonthlyMaintenance;Show-StartupWarnings ''} }
  'stop' { Stop-Core *> $null;if($ElevatedChild){Save-ElevationResult $true 'Mihomo 已停止。'}elseif($script:ElevationRequested){Clear-OperationProgress;Write-Host $script:ElevationResultMessage}else{Clear-OperationProgress;Write-Host 'Mihomo 已停止。'} }
  'recover' { Ensure-Admin *> $null;if($ElevatedChild){Restore-StaleTunRoutes *> $null;Save-ElevationResult $true '路由清理已完成。'}elseif($script:ElevationRequested){Clear-OperationProgress;Write-Host $script:ElevationResultMessage}else{Restore-StaleTunRoutes *> $null;Clear-OperationProgress;Write-Host '路由清理已完成。'} }
  'restart' { Stop-Core *> $null;if($script:ElevationRequested){Show-ConnectedSummary;Start-MonthlyMaintenance;Show-StartupWarnings $script:ElevationResultMessage;return};Start-Core *> $null;if($ElevatedChild){$message=$script:StartupWarnings -join [Environment]::NewLine;Save-ElevationResult $true $message}else{Show-ConnectedSummary;Start-MonthlyMaintenance;Show-StartupWarnings ''} }
  'status' { Show-Status }
  'di' { Set-ModeCommand 'direct' }
  'ru' { Set-ModeCommand 'rule' }
  'go' { Set-ModeCommand 'global' }
  'list' { $null=Refresh-ActiveSubscriptionForView;Write-ViewFallbackNotice;if(!$Target){$Target='order'};Show-Nodes ([string]$Target) }
  'select' { if($Target -and [string]$Target -match '^(LOW|HIG|NOL)$'){Invoke-InteractivePage { Select-Node ([string]$Target)}}elseif($Target){Select-Node ([string]$Target)}else{Invoke-InteractivePage { Select-Node }} }
  'current' { $null=Refresh-ActiveSubscriptionForView '正在获取订阅信息';Write-ViewFallbackNotice;Show-CurrentNode }
  'spinfo' { $null=Refresh-ActiveSubscriptionForView '正在获取订阅信息';Write-ViewFallbackNotice;Show-Quota }
  'logs' { Invoke-InteractivePage { Show-Logs $Target } }
   'spinfo-set' { if(!$Target){throw 'spinfo-set 需要 reset、exp、website 或 auto。'};if(([string]$Target -ieq 'auto') -or ([string]$Name -ieq 'auto') -or (([string]$Target -ieq 'exp') -and ([string]$Name -ieq 'never'))){Set-SubscriptionDateInteractive ([string]$Target) ([string]$Name);if($script:InteractiveResult){Say $script:InteractiveResult}}else{Invoke-InteractivePage { Set-SubscriptionDateInteractive ([string]$Target) ([string]$Name) }} }
   'sub' { if($Target){Manage-Subscriptions 'sub' $Target -PostConnectRefresh;if($script:ElevationRequested){Complete-Success $script:ElevationResultMessage}elseif($script:InteractiveResult -eq 'SUB_SWITCHED'){Write-SubscriptionSwitchSuccess $script:SelectedSubscriptionName}elseif($script:InteractiveResult -eq 'SUB_ALREADY_ACTIVE'){Write-Host ('当前订阅已是：{0}' -f $script:SelectedSubscriptionName)}elseif($script:InteractiveResult){Complete-Success $script:InteractiveResult}}else{$null=Refresh-AllSubscriptions;$script:SubscriptionPrepared=$true;Invoke-InteractivePage { Manage-Subscriptions 'sub' $Target };if($script:InteractiveResult -ne '操作已取消。' -and $script:SubscriptionReloadNotice){Write-StatusMessage $script:SubscriptionReloadNotice 'Yellow'}} }
  'sub-add' { Invoke-InteractivePage { Manage-Subscriptions -operation 'sub-add' -target ([string]$Target) -name ([string]$Name) } }
  'sub-remove' { Invoke-InteractivePage { Manage-Subscriptions 'sub-remove' $Target };if($script:PromptAddAfterRemove){$script:PromptAddAfterRemove=$false;Invoke-InteractivePage { Manage-Subscriptions 'sub-add' '' '' }} }
  'test' { Test-Routing }
  'update' { Invoke-UpdateCommand ([string]$Target) $Name;if($ElevatedChild){if($script:UpdateFinalMessage){Save-ElevationResult $true $script:UpdateFinalMessage}else{Save-ElevationResult $true '更新完成。'}}elseif($script:ElevationRequested){Show-UpdateFinalMessage $script:ElevationResultMessage}elseif($script:UpdateFinalMessage){Show-UpdateFinalMessage $script:UpdateFinalMessage} }
  'edit' { Invoke-EditCommand ([string]$Target) ([string]$Name) }
 }
}catch{
 $cancelled=($_.Exception -is [System.OperationCanceledException] -or $_.Exception -is [System.Management.Automation.PipelineStoppedException] -or [string]$_.FullyQualifiedErrorId -match '(?i)PipelineStopped|OperationCanceled');if($cancelled){if($ElevatedChild){try{Save-ElevationResult $false '操作已取消。'}catch{};exit 130};Clear-OperationProgress;Write-Host '操作已取消。';$global:LASTEXITCODE=130;return}
 try{$errLog=Join-Path $Root 'logs\mihomo-manager.err.log';[IO.Directory]::CreateDirectory((Split-Path -Parent $errLog))|Out-Null;[IO.File]::AppendAllText($errLog,('[{0}] {1}{2}' -f [datetime]::Now.ToString('yyyy-MM-dd HH:mm:ss'),$_.Exception.Message,[Environment]::NewLine),[Text.Encoding]::UTF8)}catch{}
 if($ElevatedChild){try{Save-ElevationResult $false $_.Exception.Message}catch{};exit 1}
 Clear-OperationProgress;$errorMessage=[string]$_.Exception.Message;if($errorMessage -match '^未知命令：'){Write-Host $errorMessage -ForegroundColor Red}else{Write-StatusMessage $errorMessage 'Red'};$global:LASTEXITCODE=1;return
}

finally{if($script:ControllerClient){$script:ControllerClient.Dispose();$script:ControllerClient=$null}}
