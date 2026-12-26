Import-Module PSScriptAnalyzer
$s=(Resolve-Path PSScriptAnalyzerSettings.psd1).Path; $f=(Resolve-Path Tests\PsPowerCFG.Tests.ps1).Path
$rules=(Get-ScriptAnalyzerRule).RuleName
"rules $($rules.Count)"
foreach($i in 1..4){ $e=$null; $t=[Diagnostics.Stopwatch]::StartNew(); $r=@(Invoke-ScriptAnalyzer -Path $f -Settings $s -ErrorVariable e -EA SilentlyContinue); "all-rules run$i findings=$($r.Count) errors=$($e.Count) $($t.ElapsedMilliseconds)ms :: $("$($e|select -First 1)" -replace '\s+',' ')" }
foreach($i in 1..3){ $t=[Diagnostics.Stopwatch]::StartNew(); $n=0;$c=0;$bad=@(); foreach($x in $rules){ $e=$null; $c+=@(Invoke-ScriptAnalyzer -Path $f -Settings $s -IncludeRule $x -ErrorVariable e -EA SilentlyContinue).Count; if($e){$n++;$bad+="$x : $("$($e[0])" -replace '\s+',' ')"} }; "serial run$i findings=$c rulesWithErrors=$n $($t.ElapsedMilliseconds)ms"; $bad }
