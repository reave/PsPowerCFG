$ErrorActionPreference='Continue'; $PSNativeCommandUseErrorActionPreference=$false
function P { "`n>>> powercfg $args"; powercfg.exe @args 2>&1 | Select-Object -First 45; "exit=$LASTEXITCODE" }
P /listprofiles
P /aliases | sls 'PROFILE|OVERLAY'
P /qp
P /queryprofile SCHEME_BALANCED PROFILE_LOW_LATENCY
P /setacprofileindex SCHEME_BALANCED PROFILE_LOW_LATENCY PROCTHROTTLEMIN 33
P /setdcprofileindex SCHEME_BALANCED PROFILE_LOW_LATENCY PROCTHROTTLEMIN 34
P /setacprofileindex SCHEME_BALANCED PROFILE_LOW_LATENCY STANDBYIDLE 33
P /queryprofile SCHEME_BALANCED PROFILE_LOW_LATENCY
P /queryprofile SCHEME_BALANCED PROFILE_LOW_LATENCY PROCTHROTTLEMIN
P /setacprofileindex OVERLAY_SCHEME_MAX PROFILE_LOW_LATENCY PROCTHROTTLEMIN 35
P /queryprofile OVERLAY_SCHEME_MAX PROFILE_LOW_LATENCY
P /listprofiles
"--- registry"; reg query HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes /s /v ACSettingIndex 2>&1 | sls -Context 1,0 '0x21$|0x23$' | select -First 20
reg query HKLM\SYSTEM\CurrentControlSet\Control\Power /k /f Profile /s | select -First 30
P /q OVERLAY_SCHEME_MAX
P /setacvalueindex OVERLAY_SCHEME_MAX SUB_PROCESSOR PROCTHROTTLEMIN 44
P /q OVERLAY_SCHEME_MAX SUB_PROCESSOR PROCTHROTTLEMIN
P /setacvalueindex OVERLAY_SCHEME_MAX SUB_SLEEP STANDBYIDLE 44
P /help | sls 'overlay|profile'
"--- module"
Import-Module .\PsPowerCFG.psd1
foreach ($o in 'OVERLAY_SCHEME_MAX','OVERLAY_SCHEME_HIGH','OVERLAY_SCHEME_MIN') { "$o"; try { $x=@(Get-PowerSetting -Scheme $o -IncludeHidden -EA Stop); "count $($x.Count)"; $x | group SubgroupAlias | % { "$($_.Name) $($_.Count)" }; $x | ? Alias -eq PROCTHROTTLEMIN | fl AcValue,DcValue } catch { "ERR $_" } }
"cli count"; (powercfg /qh OVERLAY_SCHEME_MAX | sls '^\s+.*GUID: ').Count
Add-Type -Namespace X -Name N -MemberDefinition '[DllImport("powrprof.dll")] public static extern uint PowerReadACDefaultIndex(IntPtr r, ref Guid p, ref Guid s, ref Guid t, out uint v);
[DllImport("powrprof.dll")] public static extern uint PowerReadDCDefaultIndex(IntPtr r, ref Guid p, ref Guid s, ref Guid t, out uint v);'
foreach ($sch in Get-PowerScheme) { $all=@(Get-PowerSetting -Scheme $sch.Guid -IncludeHidden); $err=@{}; $diff=@()
 foreach($s in $all){ $p=$sch.Guid;$a=$s.SubgroupGuid;$b=$s.Guid;[uint32]$v=0;[uint32]$d=0; $rc=[X.N]::PowerReadACDefaultIndex([IntPtr]::Zero,[ref]$p,[ref]$a,[ref]$b,[ref]$v); $rc2=[X.N]::PowerReadDCDefaultIndex([IntPtr]::Zero,[ref]$p,[ref]$a,[ref]$b,[ref]$d); $err["$rc/$rc2"]++; if($rc -eq 0 -and ($v -ne $s.AcValue -or $d -ne $s.DcValue)){$diff+="$($s.Name): $($s.AcValue)/$($s.DcValue) default $v/$d"} }
 "$($sch.Name) n=$($all.Count) rc=$($err.Keys | % {"$_=$($err[$_])"})"; $diff | select -First 8 }
$c=Copy-PowerScheme -Guid 381b4222-f694-41f0-9685-ff5bb260df2e -NewName PsPowerCFGx; $p=$c.Guid;$a=[guid]'238c9fa8-0aad-41ed-83f4-97be242c8f20';$b=[guid]'29f6c1db-86da-48c5-9fdb-f2b67b1f44da';[uint32]$v=0; "copy rc $([X.N]::PowerReadACDefaultIndex([IntPtr]::Zero,[ref]$p,[ref]$a,[ref]$b,[ref]$v)) $v"
Get-PowerScheme | % { $n=$_.Name; Get-PowerSetting -Scheme $_.Guid -IncludeHidden -Name PERSONALITY | % { "$n personality $($_.AcValue) $($_.PossibleValues -join '|')" } }
"--- export/import guid"; $f=Export-PowerScheme -Guid $c.Guid -Path c.pow; Format-Hex $f | select -First 6; $c | Remove-PowerScheme -Confirm:$false; (Import-PowerScheme -Path $f).Guid; "was $($c.Guid)"; (Import-PowerScheme -Path $f -DestinationGuid $c.Guid).Guid
"--- exports"; foreach($f in 'powrprof.dll','powercfg.exe'){ $f; [regex]::Matches([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes("$env:windir\System32\$f")),'Power\w*(Overlay|Profile|Default)\w*').Value | sort -Unique }
"--- trace"; md tr | Out-Null; cd tr; P /energy /trace /duration 5; ls | ft Name,Length; md d2|Out-Null; P /energy /trace /d "$pwd\d2" /duration 5; ls d2 | ft Name,Length; P /energy /trace /xml /d "$pwd\d2" /duration 5; ls d2 | ft Name,Length
