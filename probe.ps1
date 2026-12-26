$ErrorActionPreference='Continue'; $PSNativeCommandUseErrorActionPreference=$false
function P { "`n>>> powercfg $args"; powercfg.exe @args 2>&1 | Select-Object -First 30; "exit=$LASTEXITCODE" }
powercfg /? | sls 'over|prof|trace'
P /queryprofile SCHEME_BALANCED PROFILE_LOWLATENCY
P /qp
P /setacprofileindex SCHEME_BALANCED PROFILE_LOWLATENCY PROCTHROTTLEMIN 33
P /setdcprofileindex SCHEME_BALANCED PROFILE_LOWLATENCY PROCTHROTTLEMIN 34
P /setacprofileindex SCHEME_BALANCED PROFILE_LOWLATENCY STANDBYIDLE 33
P /setacprofileindex SCHEME_BALANCED PROFILE_LOWLATENCY PROCTHROTTLEMIN 999
P /queryprofile SCHEME_BALANCED PROFILE_LOWLATENCY PROCTHROTTLEMIN
P /setacprofileindex OVERLAY_SCHEME_MAX PROFILE_ECO PROCTHROTTLEMIN 35
P /queryprofile OVERLAY_SCHEME_MAX PROFILE_ECO
$c=[guid]::NewGuid(); powercfg /duplicatescheme SCHEME_BALANCED $c; P /queryprofile $c PROFILE_LOWLATENCY PROCTHROTTLEMIN; P /setacprofileindex $c PROFILE_ECO PROCTHROTTLEMIN 37
"--- registry profile"; reg query HKLM\SYSTEM\CurrentControlSet\Control\Power\Profile /s 2>&1 | select -First 30
P /setacvalueindex OVERLAY_SCHEME_MAX SUB_PROCESSOR PROCTHROTTLEMIN 44
"--- vals"; foreach($v in '0x21','0x22','0x23','0x25','0x2c'){ "== $v"; $k=''; foreach($l in (reg query HKLM\SYSTEM\CurrentControlSet\Control\Power /s)){ if($l -match '^HKEY'){$k=$l} elseif($l -match "\s$v`$"){ "$k :: $l" } } }
"--- overlay tree"; reg query HKLM\SYSTEM\CurrentControlSet\Control\Power\User /s | sls 'ded574b5' | select -First 20
P /q OVERLAY_SCHEME_MAX
Import-Module .\PsPowerCFG.psd1
"--- module overlay write"; [PsPowerCfg.PowerApi]::WriteDcValue([guid]'ded574b5-45a0-4f42-8737-46345c09c238',[guid]'54533251-82be-4824-96c1-47b60b740d00',[guid]'893dee8e-2bef-41e0-89c6-b55d0929964c',45); P /q OVERLAY_SCHEME_MAX SUB_PROCESSOR PROCTHROTTLEMIN
try{[PsPowerCfg.PowerApi]::WriteAcValue([guid]'ded574b5-45a0-4f42-8737-46345c09c238',[guid]'238c9fa8-0aad-41ed-83f4-97be242c8f20',[guid]'29f6c1db-86da-48c5-9fdb-f2b67b1f44da',45);'unsupported write OK'}catch{"unsupported write: $_"}; P /q OVERLAY_SCHEME_MAX SUB_SLEEP
"--- wsl"; powercfg /availablesleepstates
