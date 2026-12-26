$ErrorActionPreference='Continue'
function P { ">>> powercfg $args"; powercfg.exe @args 2>&1 | Select-Object -First 6; "exit=$LASTEXITCODE" }
P /list
foreach($s in 'SCHEME_MIN','SCHEME_MAX','SCHEME_BALANCED'){ P /setdcprofileindex $s PROFILE_ECO PERFEPP 50; $c=[guid]::NewGuid(); $null=powercfg /duplicatescheme $s $c; "copy of $s"; P /setdcprofileindex $c PROFILE_ECO PERFEPP 51; P /setdcprofileindex $c PROFILE_ECO PROCTHROTTLEMIN 51; powercfg /delete $c }
P /setdcprofileindex SCHEME_MIN PROFILE_ECO PROCTHROTTLEMIN 5
powercfg /setactive SCHEME_BALANCED; P /setdcprofileindex SCHEME_CURRENT PROFILE_ECO PERFEPP 52; P /queryprofile SCHEME_CURRENT PROFILE_ECO; $h=[guid]::NewGuid(); $null=powercfg /duplicatescheme SCHEME_MIN $h; powercfg /setactive $h;P /setdcprofileindex $h PROFILE_ECO PERFEPP 53
"--- TEMP test without the fix"
(gc PsPowerCFG.psm1 -raw).Replace('if ($isElevated) { $env:TMP = $env:TEMP = $cacheDir }','') | sc PsPowerCFG.psm1
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
$c=New-PesterConfiguration; $c.Run.Path='.\Tests'; $c.Filter.FullName='*does not compile in*'; $c.Output.Verbosity='Detailed'; Invoke-Pester -Configuration $c
