param([string]$Mode)
if(-not $Mode){ $exe=(Get-Process -Id $PID).Path; "cmd source: $env:PSModulePath"
 foreach($m in 'full','prime','serialfirst'){ foreach($i in 1..4){ $t=[Diagnostics.Stopwatch]::StartNew(); "$m $i $($t=[Diagnostics.Stopwatch]::StartNew(); (& $exe -NoProfile -File $PSCommandPath -Mode $m 2>&1 | Out-String) -replace '\s+',' ') $($t.ElapsedMilliseconds)ms" } }
 return }
Import-Module PSScriptAnalyzer
$s=(Resolve-Path PSScriptAnalyzerSettings.psd1).Path; $f=(Resolve-Path Tests\PsPowerCFG.Tests.ps1).Path
$e=$null
if($Mode -eq 'prime'){ $e0=$null; $null=Invoke-ScriptAnalyzer -ScriptDefinition 'Get-Date' -IncludeRule PSUseCorrectCasing -Settings $s -ErrorVariable e0 -EA SilentlyContinue; "primeErr=$($e0.Count)" }
if($Mode -eq 'serialfirst'){ foreach($x in 'PSUseCorrectCasing','PSAvoidUsingCmdletAliases','PSAvoidUsingPositionalParameters','PSUseCmdletCorrectly','PSShouldProcess'){ $e0=$null; $null=Invoke-ScriptAnalyzer -Path $f -IncludeRule $x -Settings $s -ErrorVariable e0 -EA SilentlyContinue; "$x=$($e0.Count)" } }
$null=Invoke-ScriptAnalyzer -Path $f -Settings $s -ErrorVariable e -EA SilentlyContinue; "errors=$($e.Count) $("$($e|select -First 1)".Substring(0,[Math]::Min(60,"$($e|select -First 1)".Length)))"
if($e){ $x=$e[0]; "TARGET $($x.TargetObject) ID $($x.FullyQualifiedErrorId) STACK $("$($x.Exception.StackTrace)".Substring(0,[Math]::Min(900,"$($x.Exception.StackTrace)".Length)))" }
