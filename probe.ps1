$ErrorActionPreference='Continue'; $PSNativeCommandUseErrorActionPreference=$false
function P { "`n>>> powercfg $args"; powercfg.exe @args 2>&1 | Select-Object -First 14; "exit=$LASTEXITCODE" }
$s='381b4222-f694-41f0-9685-ff5bb260df2e';$pg='336c7511-f109-4172-bb3a-3ea51f815ada';$hd='b025fe59-79f4-4e38-b142-bcc62c7ecc32';$e='36687f9e-e3a5-4dbf-b1dc-15eb381c6863'
P /setdcprofileindex $s PROFILE_ECO PERFEPP 91
P /setdcprofileindex $s $pg PERFEPP 92
P /setdcprofileindex $s PROFILE_ECO $e 93
P /setdcprofileindex $s $pg SUB_PROCESSOR PERFEPP 94
P /setdcprofileindex $s PROFILE_ECO SUB_PROCESSOR PERFEPP 95
P /setdcprofileindex $s "{$pg}" PERFEPP 96
P /setdcprofileindex $s $hd PERFEPP 97
P /setdcprofileindex SCHEME_CURRENT PROFILE_ECO PERFEPP 98
P /setdcprofileindex SCHEME_CURRENT PROFILE_ECO PROCTHROTTLEMIN 12
P /queryprofile $s PROFILE_ECO
P /queryprofile $s $pg
P /queryprofile $s PROFILE_ECO PERFEPP
P /queryprofile $s PROFILE_ECO $e
P /queryprofile $s $pg $e
P /queryprofile $s
P /queryprofile
P /queryprofile $s $hd
"--- alias EPP"; powercfg /aliases | sls 'epp|PROFILE'
"--- etw"; logman query -ets | Out-File a.txt; $j=Start-Process powercfg.exe '/energy /duration 40' -PassThru -WindowStyle Hidden; sleep 4; logman query -ets | Out-File b.txt; Compare-Object (gc a.txt) (gc b.txt) | ft -auto | out-string -width 200
$j.Kill(); sleep 1; "after kill"; Compare-Object (gc a.txt) (logman query -ets) | ft -auto | out-string -width 200
P /energy /duration 1
foreach($n in (Compare-Object (gc a.txt) (logman query -ets) | ? SideIndicator -eq '=>' | % { ($_.InputObject -split '\s{2,}')[0] })){ "stop [$n]"; logman query $n -ets; logman stop $n -ets }
P /energy /duration 1
"--- broken settings"
Import-Module .\PsPowerCFG.psd1
$root='HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\238c9fa8-0aad-41ed-83f4-97be242c8f20'
$b0=@(Get-PowerSetting -Subgroup SUB_SLEEP -IncludeHidden).Count; "base $b0"
$i=0
foreach($v in 'empty','name','name+range','badvalue'){ $i++; $g="aaaaaaaa-0000-0000-0000-00000000000$i"; $k="$root\$g"; $null=New-Item $k
 if($v -ne 'empty'){ $null=New-ItemProperty $k FriendlyName -Value "Broken $v"; $null=New-ItemProperty $k Attributes -Value 0 -PropertyType DWord }
 if($v -eq 'name+range'){ $null=New-ItemProperty $k ValueMin -Value 0 -PropertyType DWord; $null=New-ItemProperty $k ValueMax -Value 5 -PropertyType DWord }
 if($v -eq 'badvalue'){ $null=New-Item "$k\DefaultPowerSchemeValues\$s" -Force; $null=New-ItemProperty "$k\DefaultPowerSchemeValues\$s" ACSettingIndex -Value 'text' }
 $err=$null; $x=@(Get-PowerSetting -Subgroup SUB_SLEEP -IncludeHidden -Scheme $s -ErrorVariable err -ErrorAction SilentlyContinue); "$v count=$($x.Count) errors=$($err.Count) $err"; $x | ? {"$($_.Guid)" -eq $g} | fl | out-string
 P /qh $s SUB_SLEEP $g
 Remove-Item $k -Recurse }
