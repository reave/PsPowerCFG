#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }
# Run under both editions:
#   powershell.exe -NoProfile -Command "Invoke-Pester -Path .\Tests -Output Detailed"
#   pwsh.exe -NoProfile -Command "Invoke-Pester -Path .\Tests -Output Detailed"

# Write-Host prints the timing lines in Pester's output, where Write-Information
# would be hidden. $isAdmin, $runMutating, $isDisposable, $hasAnalyzer and $queries are used by -Skip
# and -ForEach during discovery, which the analyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

BeforeDiscovery {
    # -Skip is evaluated during discovery, before any BeforeAll runs, so the
    # elevation check has to happen here.
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    # Tests that create/activate/delete schemes only run when opted in.
    $runMutating = $env:PSPOWERCFG_MUTATING -eq '1'
    # Tests that leave something behind that Windows has no way to remove (values in PPM
    # profiles and overlay schemes). Only for a machine that is thrown away afterwards.
    $isDisposable = $isAdmin -and $env:PSPOWERCFG_DISPOSABLE -eq '1'
    # The style test needs PSScriptAnalyzer, which is optional.
    $hasAnalyzer = [bool](Get-Module -ListAvailable -Name PSScriptAnalyzer)
}

BeforeAll {
    $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1'
    Import-Module -Name $manifest -Force -ErrorAction Stop

    # Language-neutral ground truth: GUIDs from powercfg.exe output.
    $script:guidPattern = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
    $script:cliGuids = @(powercfg.exe /list | Select-String -Pattern $script:guidPattern -AllMatches |
            ForEach-Object -Process { [guid]$_.Matches[0].Value })
    $activeLine = powercfg.exe /getactivescheme | Select-String -Pattern $script:guidPattern
    $script:cliActive = [guid]$activeLine.Matches[0].Value
}

AfterAll {
    Remove-Module -Name PsPowerCFG -ErrorAction SilentlyContinue
}

Describe 'Module' {
    It 'loads the native type' {
        'PsPowerCfg.PowerApi' -as [type] | Should -Not -BeNullOrEmpty
    }

    It 're-imports without recompiling or throwing' {
        $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1'
        { Import-Module -Name $manifest -Force -ErrorAction Stop } | Should -Not -Throw
    }

    It 'exports exactly the manifest functions' {
        $cmds = (Get-Command -Module PsPowerCFG -CommandType Function).Name | Sort-Object
        $expected = @(
            'Get-PowerScheme', 'Get-ActivePowerScheme', 'Set-ActivePowerScheme', 'Copy-PowerScheme',
            'Rename-PowerScheme', 'Remove-PowerScheme', 'Import-PowerScheme', 'Export-PowerScheme',
            'Restore-DefaultPowerScheme',
            'Export-SystemPowerReport', 'Export-SystemSleepDiagnostics', 'Export-SrumDb',
            'Get-PowerSetting', 'Set-PowerSetting', 'Set-PowerTimeout', 'Remove-PowerSetting',
            'Set-PowerSettingAttribute',
            'Reset-PowerSetting', 'Compare-PowerScheme', 'Export-PowerBaseline', 'Import-PowerBaseline',
            'Get-PowerProfile', 'Get-PowerProfileSetting', 'Set-PowerProfileSetting',
            'Export-EnergyTrace', 'Use-PowerRequest',
            'Get-PowerAlias', 'Get-PowerSecurityDescriptor', 'Set-PowerSecurityDescriptor',
            'Get-PowerCapability', 'Get-PowerDevice', 'Enable-PowerDeviceWake', 'Disable-PowerDeviceWake',
            'Get-PowerLastWake', 'Get-PowerHibernate', 'Set-PowerHibernate', 'Get-PowerBatteryState',
            'Export-EnergyReport', 'Export-BatteryReport', 'Export-PowerProvisioningXml',
            'Get-PowerRequest', 'Get-PowerWakeTimer',
            'Get-PowerRequestOverride', 'Set-PowerRequestOverride', 'Remove-PowerRequestOverride')
        $cmds | Should -Be ($expected | Sort-Object)
    }

    It 'exports names with the casing the manifest lists' {
        # Command names are case-insensitive, so the test above passes on case alone.
        # This one checks the casing users see in Get-Command and tab completion.
        $manifest = Import-PowerShellDataFile -Path (Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1')
        foreach ($name in $manifest.FunctionsToExport) {
            (Get-Command -Name $name -Module PsPowerCFG).Name | Should -BeExactly $name
        }
    }

    It 'keeps the Get-PowerSchemes alias' {
        (Get-Alias -Name Get-PowerSchemes).ResolvedCommandName | Should -Be 'Get-PowerScheme'
    }
}

Describe 'Code style' -Tag 'Style' -Skip:(-not $hasAnalyzer) {
    It 'passes PSScriptAnalyzer with the repository settings' {
        # A separate process of the same edition: inside Pester, with the module imported, the
        # analyzer's own command lookup fails intermittently.
        $exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $check = Join-Path -Path $PSScriptRoot -ChildPath 'Invoke-StyleCheck.ps1'
        $report = & $exe -NoProfile -File $check 2>&1 | ForEach-Object -Process { "$_" }
        $report | Should -BeNullOrEmpty
        $LASTEXITCODE | Should -Be 0
    }
}

Describe 'Get-PowerScheme' {
    It 'returns the same scheme GUIDs as powercfg /list' {
        $native = @((Get-PowerScheme).Guid | Sort-Object)
        $native | Should -Be @($script:cliGuids | Sort-Object)
    }

    It 'marks exactly one scheme active, matching powercfg /getactivescheme' {
        $active = @(Get-PowerScheme | Where-Object -Property IsActive)
        $active.Count | Should -Be 1
        $active[0].Guid | Should -Be $script:cliActive
    }

    It 'returns non-empty names' {
        Get-PowerScheme | ForEach-Object -Process { $_.Name | Should -Not -BeNullOrEmpty }
    }

    It 'exposes the legacy ID alias property' {
        $s = Get-PowerScheme | Select-Object -First 1
        $s.ID | Should -Be $s.Guid
    }

    It 'filters by wildcard name' {
        $first = Get-PowerScheme | Select-Object -First 1
        $pattern = $first.Name.Substring(0, [Math]::Min(3, $first.Name.Length)) + '*'
        (Get-PowerScheme -Name $pattern).Guid | Should -Contain $first.Guid
    }

    It 'accepts GUIDs from the pipeline' {
        $first = Get-PowerScheme | Select-Object -First 1
        ($first | Get-PowerScheme).Guid | Should -Be $first.Guid
    }

    It 'writes a non-terminating error for an unknown GUID' {
        $r = Get-PowerScheme -Guid ([guid]::NewGuid()) -ErrorVariable err -ErrorAction SilentlyContinue
        $r | Should -BeNullOrEmpty
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerSchemeNotFound*'
    }

    It 'is fast (100 calls well under a powercfg spawn each)' {
        $null = Get-PowerScheme
        $sw = [Diagnostics.Stopwatch]::StartNew()
        for ($i = 0; $i -lt 100; $i++) { $null = Get-PowerScheme }
        $sw.Stop()
        Write-Host -Object ('    Get-PowerScheme x100: {0} ms' -f $sw.ElapsedMilliseconds)
        $sw.ElapsedMilliseconds | Should -BeLessThan 2000
    }
}

Describe 'Get-ActivePowerScheme' {
    It 'matches powercfg /getactivescheme' {
        (Get-ActivePowerScheme).Guid | Should -Be $script:cliActive
    }

    It 'reports IsActive' {
        (Get-ActivePowerScheme).IsActive | Should -BeTrue
    }
}

Describe 'Scheme management' -Tag 'Mutating' -Skip:(-not $runMutating) {
    BeforeAll {
        $script:originalActive = [PsPowerCfg.PowerApi]::GetActiveScheme()
        $script:created = [System.Collections.Generic.List[guid]]::new()
        $tmpName = 'PsPowerCFG-scheme-' + [guid]::NewGuid().ToString('N')
        $script:tmp = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath $tmpName
        [void][IO.Directory]::CreateDirectory($script:tmp)
        $script:source = Get-ActivePowerScheme
    }
    AfterAll {
        [PsPowerCfg.PowerApi]::SetActiveScheme($script:originalActive)
        $builtIn = @(
            [guid]'381b4222-f694-41f0-9685-ff5bb260df2e', [guid]'8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c',
            [guid]'a1841308-3541-4fab-bc81-f71556f20b4a', [guid]'e9a42b02-d5df-448d-aa00-03f14749eb61')
        # Only ever delete schemes this suite named; never a built-in GUID.
        $leftovers = [PsPowerCfg.PowerApi]::GetSchemes() | Where-Object -FilterScript {
            $_.Name -like 'PsPowerCFG*' -and $builtIn -notcontains $_.Guid -and $_.Guid -ne $script:originalActive
        }
        foreach ($s in $leftovers) {
            try {
                [PsPowerCfg.PowerApi]::DeleteScheme($s.Guid)
            } catch {
                Write-Warning -Message "cleanup $($s.Name): $($_.Exception.Message)"
            }
        }
        Remove-Item -LiteralPath $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'Copy-PowerScheme duplicates with a new name and description' {
        $copy = $script:source | Copy-PowerScheme -NewName 'PsPowerCFG test copy' -Description 'temporary'
        $script:created.Add($copy.Guid)
        $copy.Guid | Should -Not -Be $script:source.Guid
        $copy.Name | Should -Be 'PsPowerCFG test copy'
        $copy.Description | Should -Be 'temporary'
        (Get-PowerScheme).Guid | Should -Contain $copy.Guid
    }

    It 'Copy-PowerScheme honors -DestinationGuid' {
        $dest = [guid]::NewGuid()
        $copy = Copy-PowerScheme -Guid $script:source.Guid -DestinationGuid $dest -NewName 'PsPowerCFG test dest'
        $script:created.Add($copy.Guid)
        $copy.Guid | Should -Be $dest
        $copy.Name | Should -Be 'PsPowerCFG test dest'
    }

    It 'Rename-PowerScheme changes the name' {
        $r = Rename-PowerScheme -Guid $script:created[0] -NewName 'PsPowerCFG renamed' -PassThru
        $r.Name | Should -Be 'PsPowerCFG renamed'
        (powercfg.exe /list | Out-String) | Should -Match 'PsPowerCFG renamed'
    }

    It 'Set-ActivePowerScheme activates by GUID and by name' {
        Set-ActivePowerScheme -Guid $script:created[0]
        (Get-ActivePowerScheme).Guid | Should -Be $script:created[0]
        $p = Set-ActivePowerScheme -Name $script:source.Name -PassThru
        $p.Guid | Should -Be $script:source.Guid
        $p.IsActive | Should -BeTrue
    }

    It 'Remove-PowerScheme refuses the active scheme' {
        $active = (Get-ActivePowerScheme).Guid
        Remove-PowerScheme -Guid $active -Confirm:$false -ErrorVariable err -ErrorAction SilentlyContinue
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerSchemeIsActive*'
    }

    It 'Remove-PowerScheme -WhatIf deletes nothing' {
        Remove-PowerScheme -Guid $script:created[0] -WhatIf
        (Get-PowerScheme).Guid | Should -Contain $script:created[0]
    }

    It 'Export-PowerScheme writes a .pow file' -Skip:(-not $isAdmin) {
        $f = Export-PowerScheme -Guid $script:created[0] -Path (Join-Path -Path $script:tmp -ChildPath 'x.pow')
        $f | Should -BeOfType [IO.FileInfo]
        $f.Length | Should -BeGreaterThan 0
    }

    It 'Import-PowerScheme round-trips an export' -Skip:(-not $isAdmin) {
        $pow = Join-Path -Path $script:tmp -ChildPath 'x.pow'
        $s = Import-PowerScheme -Path $pow -NewName 'PsPowerCFG imported'
        $script:created.Add($s.Guid)
        $s.Name | Should -Be 'PsPowerCFG imported'
        (Get-PowerScheme).Guid | Should -Contain $s.Guid
    }

    It 'Import-PowerScheme -OriginalGuid brings a deleted scheme back under its own GUID' -Skip:(-not $isAdmin) {
        $c = Copy-PowerScheme -Guid $script:source.Guid -NewName 'PsPowerCFG original guid'
        $file = Join-Path -Path $script:tmp -ChildPath "backup-$($c.Guid).pow"
        $null = Export-PowerScheme -Guid $c.Guid -Path $file
        Remove-PowerScheme -Guid $c.Guid -Confirm:$false
        (Get-Item -LiteralPath $file | Import-PowerScheme -OriginalGuid).Guid | Should -Be $c.Guid
        (powercfg.exe /list | Out-String) | Should -Match $c.Guid
        Remove-PowerScheme -Guid $c.Guid -Confirm:$false

        $noGuid = Join-Path -Path $script:tmp -ChildPath 'noguid.pow'
        [IO.File]::Copy($file, $noGuid)
        { Import-PowerScheme -Path $noGuid -OriginalGuid -ErrorAction Stop } |
            Should -Throw -ErrorId 'NoGuidInFileName,Import-PowerScheme'
    }

    It 'Remove-PowerScheme deletes from the pipeline' {
        $victim = Copy-PowerScheme -Guid $script:source.Guid -NewName 'PsPowerCFG delete me'
        $script:created.Add($victim.Guid)
        $victim | Remove-PowerScheme -Confirm:$false
        (Get-PowerScheme).Guid | Should -Not -Contain $victim.Guid
    }

    It 'Export-PowerScheme and Restore -All throw ElevationRequired when not elevated' -Skip:$isAdmin {
        $pow = Join-Path -Path $script:tmp -ChildPath 'n.pow'
        { Export-PowerScheme -Guid $script:source.Guid -Path $pow } |
            Should -Throw -ErrorId 'ElevationRequired,Export-PowerScheme'
        { Restore-DefaultPowerScheme -All -WhatIf } |
            Should -Throw -ErrorId 'ElevationRequired,Restore-DefaultPowerScheme'
    }

    It 'Remove-PowerScheme refuses a built-in scheme without -Force' {
        $builtInGuids = @(
            [guid]'381b4222-f694-41f0-9685-ff5bb260df2e'
            [guid]'8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            [guid]'a1841308-3541-4fab-bc81-f71556f20b4a'
        )
        $builtIn = Get-PowerScheme |
            Where-Object -FilterScript { -not $_.IsActive -and $_.Guid -in $builtInGuids } |
            Select-Object -First 1
        if (-not $builtIn) { Set-ItResult -Skipped -Because 'no inactive built-in scheme'; return }
        Remove-PowerScheme -Guid $builtIn.Guid -Confirm:$false -ErrorVariable err -ErrorAction SilentlyContinue
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerSchemeIsBuiltIn*'
        (Get-PowerScheme).Guid | Should -Contain $builtIn.Guid
    }

    It 'Restore-DefaultPowerScheme requires -All for the full reset' {
        $sets = (Get-Command -Name Restore-DefaultPowerScheme).ParameterSets.Name
        $sets | Should -Not -Contain '__AllParameterSets'
        { Restore-DefaultPowerScheme -Confirm:$false -ErrorAction Stop } | Should -Throw
    }

    It 'Restore-DefaultPowerScheme -All -WhatIf changes nothing and writes no backup' -Skip:(-not $isAdmin) {
        $before = @((Get-PowerScheme).Guid | Sort-Object)
        $out = Restore-DefaultPowerScheme -All -BackupPath (Join-Path -Path $script:tmp -ChildPath 'bk') -WhatIf
        $out | Should -BeNullOrEmpty
        Test-Path -Path (Join-Path -Path $script:tmp -ChildPath 'bk') | Should -BeFalse
        @((Get-PowerScheme).Guid | Sort-Object) | Should -Be $before
    }
}

Describe 'Get-PowerAlias' {
    It 'loads the alias table' {
        @(Get-PowerAlias).Count | Should -BeGreaterThan 150
    }
    It 'classifies subgroups and settings' {
        (Get-PowerAlias -Name SUB_SLEEP).Kind | Should -Be 'Subgroup'
        $s = Get-PowerAlias -Name STANDBYIDLE
        $s.Kind | Should -Be 'Setting'
        $s.SubgroupGuid | Should -Be ([guid]'238c9fa8-0aad-41ed-83f4-97be242c8f20')
    }
    It 'matches every alias powercfg /aliases prints' {
        $cli = powercfg.exe /aliases | ForEach-Object -Process {
            if ($_ -match '^\s*([0-9a-f-]{36})\s+(\S+)\s*$') {
                [pscustomobject]@{ Guid = [guid]$Matches[1]; Alias = $Matches[2] }
            }
        }
        $ours = @{}
        Get-PowerAlias | ForEach-Object -Process { $ours[$_.Alias] = $_.Guid }
        foreach ($c in $cli) { $ours[$c.Alias] | Should -Be $c.Guid -Because $c.Alias }
    }
}

Describe 'Get-PowerSetting' {
    BeforeAll {
        $script:active = [PsPowerCfg.PowerApi]::GetActiveScheme()
        $script:all = @(Get-PowerSetting -IncludeHidden)

        # powercfg /qh blocks: GUID line, then values; the last two 0x.. values
        # in each setting block are AC and DC. Language-neutral.
        $script:cli = @{}
        $current = $null
        foreach ($line in (powercfg.exe /qh $script:active)) {
            $g = [regex]::Matches($line, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')
            if ($g.Count -and $line -match '^\s{4}\S') {
                $current = [guid]$g[0].Value
                $script:cli[$current] = [System.Collections.Generic.List[uint32]]::new()
                continue
            }
            if ($g.Count) { $current = $null; continue }
            if ($current -and $line -match '0x([0-9a-fA-F]{8})\s*$') {
                $script:cli[$current].Add([Convert]::ToUInt32($Matches[1], 16))
            }
        }
    }

    It 'returns visible settings by default and more with -IncludeHidden' {
        $visible = @(Get-PowerSetting)
        $visible.Count | Should -BeGreaterThan 5
        $visible | ForEach-Object -Process { $_.IsHidden | Should -BeFalse }
        $script:all.Count | Should -BeGreaterOrEqual $visible.Count
    }

    It 'covers the same settings as powercfg /qh' {
        @($script:all.Guid | Sort-Object -Unique) | Should -Be @($script:cli.Keys | Sort-Object)
    }

    It 'reports the same AC/DC values as powercfg /qh' {
        foreach ($s in $script:all) {
            $vals = $script:cli[$s.Guid]
            if ($vals.Count -lt 2) { continue }
            $s.AcValue | Should -Be $vals[$vals.Count - 2] -Because "$($s.Name) AC"
            $s.DcValue | Should -Be $vals[$vals.Count - 1] -Because "$($s.Name) DC"
        }
    }

    It 'finds the subgroup from a setting alias' {
        $s = Get-PowerSetting -Setting STANDBYIDLE
        $s.SubgroupAlias | Should -Be 'SUB_SLEEP'
        $s.IsRange | Should -BeTrue
        $s.Units | Should -Not -BeNullOrEmpty
    }

    It 'describes index settings with possible values' {
        $s = Get-PowerSetting -Subgroup SUB_BUTTONS -Setting PBUTTONACTION
        $s.IsRange | Should -BeFalse
        $s.PossibleValues.Count | Should -BeGreaterThan 1
        $s.AcValueName | Should -Not -BeNullOrEmpty
    }

    It 'accepts scheme aliases, names and pipeline input' {
        $balanced = [guid]'381b4222-f694-41f0-9685-ff5bb260df2e'
        (Get-PowerSetting -Scheme SCHEME_BALANCED -Setting STANDBYIDLE).SchemeGuid | Should -Be $balanced
        $p = Get-PowerScheme | Select-Object -First 1
        (Get-PowerSetting -Scheme $p.Name -Setting VIDEOIDLE).SchemeGuid | Should -Be $p.Guid
        ($p | Get-PowerSetting -Setting VIDEOIDLE).SchemeGuid | Should -Be $p.Guid
    }

    It 'filters by -Name on name or alias' {
        (Get-PowerSetting -Name 'VIDEOIDLE').Alias | Should -Be 'VIDEOIDLE'
    }

    It 'throws UnknownSetting for garbage' {
        { Get-PowerSetting -Setting 'NOT_A_SETTING' } | Should -Throw -ErrorId 'UnknownSetting,Get-PowerSetting'
    }

    It 'is fast (full /qh equivalent)' {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $null = Get-PowerSetting -IncludeHidden
        $sw.Stop()
        $cliSw = [Diagnostics.Stopwatch]::StartNew()
        $null = powercfg.exe /qh
        $cliSw.Stop()
        $timing = '    Get-PowerSetting -IncludeHidden: {0} ms ({1} settings); powercfg /qh: {2} ms' -f
        $sw.ElapsedMilliseconds, $script:all.Count, $cliSw.ElapsedMilliseconds
        Write-Host -Object $timing
        $sw.ElapsedMilliseconds | Should -BeLessThan 5000
    }
}

Describe 'Get-PowerSecurityDescriptor' {
    It 'matches powercfg /getsecuritydescriptor for <_>' -ForEach @(
        'ActionSetActive'
        'ActionCreate'
        'ActionDefault'
    ) {
        $cli = (powercfg.exe /getsecuritydescriptor $_ | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { Set-ItResult -Skipped -Because "powercfg failed: $cli"; return }
        (Get-PowerSecurityDescriptor -Action $_).Sddl | Should -Be $cli
    }
    It 'matches powercfg for the active scheme' {
        $g = [PsPowerCfg.PowerApi]::GetActiveScheme()
        $cli = (powercfg.exe /getsecuritydescriptor $g | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { Set-ItResult -Skipped -Because "powercfg failed: $cli"; return }
        (Get-PowerSecurityDescriptor -Guid $g).Sddl | Should -Be $cli
    }
    # CONSOLELOCK ships with its own descriptor under
    # HKLM\SYSTEM\CurrentControlSet\Control\Power\SecurityDescriptors, unlike
    # most settings, which fall back to the Default one. Matching it shows we
    # read the setting's descriptor rather than echoing the scheme's.
    It 'matches powercfg for a setting with its own descriptor (CONSOLELOCK)' {
        $cli = (powercfg.exe /getsecuritydescriptor 0e796bdb-100d-47d6-a2d5-f7d2daa51f51 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { Set-ItResult -Skipped -Because "powercfg failed: $cli"; return }
        (Get-PowerSecurityDescriptor -Guid CONSOLELOCK).Sddl | Should -Be $cli
    }
}

Describe 'Setting changes' -Tag 'Mutating' -Skip:(-not $runMutating) {
    BeforeAll {
        $script:originalActive = [PsPowerCfg.PowerApi]::GetActiveScheme()
        $script:copy = Copy-PowerScheme -Guid $script:originalActive -NewName 'PsPowerCFG settings test'
    }
    AfterAll {
        [PsPowerCfg.PowerApi]::SetActiveScheme($script:originalActive)
        $leftovers = Get-PowerScheme |
            Where-Object -FilterScript { $_.Name -like 'PsPowerCFG*' -and $_.Guid -ne $script:originalActive }
        foreach ($s in $leftovers) {
            try {
                [PsPowerCfg.PowerApi]::DeleteScheme($s.Guid)
            } catch {
                Write-Warning -Message $_.Exception.Message
            }
        }
    }

    It 'Set-PowerSetting writes AC and DC values (verified with powercfg)' {
        $r = Set-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE -AcValue 1234 -DcValue 600 -PassThru
        $r.AcValue | Should -Be 1234
        $r.DcValue | Should -Be 600
        $q = powercfg.exe /q $script:copy.Guid SUB_SLEEP STANDBYIDLE | Out-String
        $q | Should -Match '0x000004d2'
        $q | Should -Match '0x00000258'
    }

    It 'Set-PowerSetting rejects out-of-range values unless -Force' {
        $s = Get-PowerSetting -Scheme $script:copy.Guid -Subgroup SUB_BUTTONS -Setting PBUTTONACTION
        { Set-PowerSetting -Scheme $script:copy.Guid -Setting PBUTTONACTION -AcValue 999 } |
            Should -Throw -ErrorId 'PowerSettingValueOutOfRange,Set-PowerSetting'
        $after = Get-PowerSetting -Scheme $script:copy.Guid -Subgroup SUB_BUTTONS -Setting PBUTTONACTION
        $after.AcValue | Should -Be $s.AcValue
    }

    It 'Set-PowerSetting -WhatIf writes nothing' {
        Set-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE -AcValue 42 -WhatIf
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE).AcValue | Should -Be 1234
    }

    It 'Set-PowerTimeout converts minutes to seconds' {
        $r = Set-PowerTimeout -Scheme $script:copy.Guid -Type Monitor -AcMinutes 7 -DcMinutes 3 -PassThru
        $r.AcValue | Should -Be 420
        $r.DcValue | Should -Be 180
    }

    It 'Set-PowerSetting on the active scheme applies immediately' {
        Set-ActivePowerScheme -Guid $script:copy.Guid
        Set-PowerTimeout -Type Disk -AcMinutes 11
        (powercfg.exe /q SCHEME_CURRENT SUB_DISK DISKIDLE | Out-String) | Should -Match '0x00000294'
        Set-ActivePowerScheme -Guid $script:originalActive
    }

    It 'Reset-PowerSetting puts the default values back' {
        $before = Get-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE
        $before.AcDefaultValue | Should -Not -BeNullOrEmpty
        Set-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE -AcValue 4321 -DcValue 4322
        Reset-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE -WhatIf
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE).AcValue | Should -Be 4321
        $r = Reset-PowerSetting -Scheme $script:copy.Guid -Setting STANDBYIDLE -PassThru
        $r.AcValue | Should -Be $before.AcDefaultValue
        $r.DcValue | Should -Be $before.DcDefaultValue
        $q = powercfg.exe /q $script:copy.Guid SUB_SLEEP STANDBYIDLE | Out-String
        $q | Should -Match ('0x{0:x8}' -f $before.AcDefaultValue)
    }

    It 'finds and corrects drift from a baseline file' {
        $file = Join-Path -Path $TestDrive -ChildPath 'baseline.json'
        (Export-PowerBaseline -Scheme $script:copy.Guid -Path $file).FullName | Should -Be $file
        [IO.File]::ReadAllBytes($file)[0] | Should -Be ([byte][char]'{')
        Compare-PowerScheme -BaselinePath $file -DifferenceScheme $script:copy.Guid | Should -BeNullOrEmpty

        $old = Get-PowerSetting -Scheme $script:copy.Guid -Setting VIDEOIDLE
        Set-PowerSetting -Scheme $script:copy.Guid -Setting VIDEOIDLE -AcValue 77
        $d = @(Compare-PowerScheme -BaselinePath $file -DifferenceScheme $script:copy.Guid)
        $d.Count | Should -Be 1
        $d[0].Status | Should -Be 'Different'
        $d[0].Alias | Should -Be 'VIDEOIDLE'
        $d[0].ReferenceAcValue | Should -Be $old.AcValue
        $d[0].DifferenceAcValue | Should -Be 77

        Import-PowerBaseline -Path $file -Scheme $script:copy.Guid -WhatIf
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting VIDEOIDLE).AcValue | Should -Be 77
        $changed = @(Import-PowerBaseline -Path $file -Scheme $script:copy.Guid -PassThru)
        $changed.Count | Should -Be 1
        Compare-PowerScheme -BaselinePath $file -DifferenceScheme $script:copy.Guid | Should -BeNullOrEmpty
    }

    It 'Import-PowerBaseline refuses a value out of range, writes the rest, and obeys -Force' {
        $file = Join-Path -Path $TestDrive -ChildPath 'range.json'
        $null = Export-PowerBaseline -Scheme $script:copy.Guid -Path $file
        $baseline = [IO.File]::ReadAllText($file) | ConvertFrom-Json
        ($baseline.Settings | Where-Object -Property Alias -EQ -Value 'PBUTTONACTION').AcValue = 999
        ($baseline.Settings | Where-Object -Property Alias -EQ -Value 'VIDEOIDLE').AcValue = 78
        [IO.File]::WriteAllText($file, ($baseline | ConvertTo-Json -Depth 4))
        $params = @{ Path = $file; Scheme = $script:copy.Guid }

        Import-PowerBaseline @params -ErrorVariable err -ErrorAction SilentlyContinue
        "$($err.FullyQualifiedErrorId)" | Should -BeLike '*PowerSettingValueOutOfRange*'
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting VIDEOIDLE).AcValue | Should -Be 78
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting PBUTTONACTION).AcValue | Should -Not -Be 999
        # Windows refuses an index that does not exist. Without elevation it reports success and
        # keeps the old value, which must be an error as well.
        Import-PowerBaseline @params -Force -ErrorVariable err -ErrorAction SilentlyContinue
        "$($err.FullyQualifiedErrorId)" | Should -BeLike '*SetPowerSettingFailed*'
        (Get-PowerSetting -Scheme $script:copy.Guid -Setting PBUTTONACTION).AcValue | Should -Not -Be 999
    }

    It 'Set-PowerSetting -Force writes a number out of range or reports that it did not' {
        $where = @{ Scheme = $script:copy.Guid; Setting = 'PROCTHROTTLEMIN' }
        Set-PowerSetting @where -AcValue 150 -Force -ErrorVariable err -ErrorAction SilentlyContinue
        $after = (Get-PowerSetting @where).AcValue
        Write-Host "    PROCTHROTTLEMIN 150 -Force: value $after, error '$err'"
        ($after -eq 150) | Should -Be ($err.Count -eq 0)
    }

    It 'Import-PowerBaseline skips a setting that this computer does not have, with a warning' {
        $file = Join-Path -Path $TestDrive -ChildPath 'foreign.json'
        $foreign = [guid]::NewGuid()
        $setting = @{
            SubgroupGuid = '238c9fa8-0aad-41ed-83f4-97be242c8f20'
            Guid         = "$foreign"
            Name         = 'Foreign'
            Alias        = $null
            AcValue      = 1
            DcValue      = 2
        }
        [IO.File]::WriteAllText($file, (@{ FormatVersion = 1; Settings = @($setting) } | ConvertTo-Json -Depth 4))
        $params = @{ Path = $file; Scheme = $script:copy.Guid }
        Import-PowerBaseline @params -WarningVariable warned -WarningAction SilentlyContinue
        "$warned" | Should -BeLike '1 setting(s)*skipped*'
        $d = Compare-PowerScheme -BaselinePath $file -DifferenceScheme $script:copy.Guid
        ($d | Where-Object -FilterScript { $_.Guid -eq $foreign }).Status | Should -Be 'MissingInDifference'
    }

    It 'Set-PowerSettingAttribute toggles ATTRIBUTE_HIDE and restores it' -Skip:(-not $isAdmin) {
        $target = Get-PowerSetting -Setting PERFBOOSTMODE -IncludeHidden
        $was = $target.IsHidden
        try {
            Set-PowerSettingAttribute -Setting PERFBOOSTMODE -Hidden (-not $was)
            (Get-PowerSetting -Setting PERFBOOSTMODE -IncludeHidden).IsHidden | Should -Be (-not $was)
        } finally {
            Set-PowerSettingAttribute -Setting PERFBOOSTMODE -Hidden $was
        }
        (Get-PowerSetting -Setting PERFBOOSTMODE -IncludeHidden).IsHidden | Should -Be $was
    }

    It 'Remove-PowerSetting refuses built-in settings without -Force' -Skip:(-not $isAdmin) {
        $removeParams = @{
            Subgroup      = 'SUB_SLEEP'
            Setting       = 'STANDBYIDLE'
            Confirm       = $false
            ErrorVariable = 'err'
            ErrorAction   = 'SilentlyContinue'
        }
        Remove-PowerSetting @removeParams
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerSettingIsBuiltIn*'
        (Get-PowerSetting -Setting STANDBYIDLE) | Should -Not -BeNullOrEmpty
    }

    It 'Set-PowerSecurityDescriptor rejects invalid SDDL and honors -WhatIf' -Skip:(-not $isAdmin) {
        $before = (Get-PowerSecurityDescriptor -Action ActionSetActive).Sddl
        $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
        Set-PowerSecurityDescriptor -Action ActionSetActive -Sddl 'not sddl' @quiet
        $err[0].FullyQualifiedErrorId | Should -BeLike 'InvalidSddl*'
        Set-PowerSecurityDescriptor -Action ActionSetActive -Sddl 'O:BAG:SYD:P(A;CI;KA;;;BA)' -WhatIf
        (Get-PowerSecurityDescriptor -Action ActionSetActive).Sddl | Should -Be $before
    }
}

Describe 'Error reporting' {
    # A .NET exception caught inside a function still lands in the caller's
    # -ErrorVariable, so native failures must not throw into PowerShell code.
    It 'writes exactly one error for a native failure (Set-ActivePowerScheme)' {
        $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
        Set-ActivePowerScheme -Guid ([guid]::NewGuid()) -Confirm:$false @quiet
        $err.Count | Should -Be 1
        $err[0].FullyQualifiedErrorId | Should -BeLike 'SetActivePowerSchemeFailed*'
    }
    It 'writes exactly one error for a native failure (Get-PowerSetting)' {
        Get-PowerSetting -Scheme ([guid]::NewGuid().ToString()) -ErrorVariable err -ErrorAction SilentlyContinue
        $err.Count | Should -Be 1
    }
    It 'functions reach powrprof.dll only through PsPowerCfg.Safe' {
        # These PowerApi methods do not call Windows, so they have no native failure to report.
        $allowed = 'GetAliases', 'GetAliasName', 'ValidateSddl', 'IsOverlayScheme', 'WithValues'
        $folder = Join-Path -Path $PSScriptRoot -ChildPath '..\Functions'
        $calls = Get-ChildItem -Path $folder -Recurse -Filter *.ps1 |
            Select-String -Pattern 'PowerApi\]::(\w+)' -AllMatches
        $bad = foreach ($c in $calls) {
            foreach ($m in $c.Matches) {
                if ($allowed -notcontains $m.Groups[1].Value) { "$($c.Filename):$($c.LineNumber) $($m.Value)" }
            }
        }
        $bad | Should -BeNullOrEmpty
    }
    It 'Set-PowerTimeout names its own parameters when no value is given' {
        { Set-PowerTimeout -Type Standby } | Should -Throw -ExpectedMessage '*-AcMinutes*-DcMinutes*'
    }
    It 'undoes the earlier steps of a change that fails halfway' {
        $log = [System.Collections.Generic.List[string]]::new()
        $steps = [Action[]]@(
            { $log.Add('write AC') }
            { $log.Add('write DC'); throw 'denied' }
        )
        $undo = [Action[]]@(
            { $log.Add('undo AC') }
            { $log.Add('undo DC') }
        )
        $r = [PsPowerCfg.Safe]::RunWithRollback($steps, $undo)
        $log -join ', ' | Should -Be 'write AC, write DC, undo AC'
        $r.Failed | Should -BeTrue
        $r.Error.Message | Should -BeLike '*denied*were undone*'
    }
    It 'says so when the undo fails too' {
        $steps = [Action[]]@(
            { $null = 1 }
            { throw 'denied' }
        )
        $undo = [Action[]]@(
            { throw 'locked' }
            { $null = 1 }
        )
        $r = [PsPowerCfg.Safe]::RunWithRollback($steps, $undo)
        $r.Error.Message | Should -BeLike '*denied*still in place*locked*'
    }
    It 'returns the rest and one error for each unreadable setting' -Skip:(-not $isDisposable) {
        # A setting that is registered with a range but without any value.
        $broken = [guid]::NewGuid()
        $sleep = '238c9fa8-0aad-41ed-83f4-97be242c8f20'
        $key = "SYSTEM\CurrentControlSet\Control\Power\PowerSettings\$sleep\$broken"
        $created = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($key)
        try {
            $created.SetValue('FriendlyName', 'PsPowerCFG broken setting')
            $created.SetValue('ValueMin', 0, 'DWord')
            $created.SetValue('ValueMax', 5, 'DWord')
            $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
            $settings = @(Get-PowerSetting -Subgroup SUB_SLEEP -IncludeHidden @quiet)
        } finally {
            $created.Dispose()
            [Microsoft.Win32.Registry]::LocalMachine.DeleteSubKeyTree($key)
        }
        $settings.Alias | Should -Contain 'STANDBYIDLE'
        $settings.Alias | Should -Contain 'HIBERNATEIDLE'
        $err.Count | Should -Be 1
        $err[0].TargetObject | Should -Be $broken
    }
}

Describe 'Power baseline files' {
    It 'rejects <Case> with InvalidPowerBaseline' -ForEach @(
        @{ Case = 'text that is not JSON'; Text = 'hello' }
        @{ Case = 'other JSON'; Text = '{"a":1}' }
        @{ Case = 'a newer format'; Text = '{"FormatVersion":2,"Settings":[]}' }
        @{ Case = 'a file without settings'; Text = '{"FormatVersion":1}' }
        @{ Case = 'a setting without a GUID'; Text = '{"FormatVersion":1,"Settings":[{"Guid":"x"}]}' }
    ) {
        $file = Join-Path -Path $TestDrive -ChildPath 'bad.json'
        [IO.File]::WriteAllText($file, $Text)
        { Compare-PowerScheme -BaselinePath $file } |
            Should -Throw -ErrorId 'InvalidPowerBaseline,Compare-PowerScheme'
        { Import-PowerBaseline -Path $file } |
            Should -Throw -ErrorId 'InvalidPowerBaseline,Import-PowerBaseline'
    }
    It 'reports a missing file' {
        { Compare-PowerScheme -BaselinePath (Join-Path -Path $TestDrive -ChildPath 'none.json') } |
            Should -Throw -ErrorId 'PowerBaselineNotFound,Compare-PowerScheme'
    }
}

Describe 'PPM profiles' {
    BeforeAll {
        $script:cliProfiles = @(powercfg.exe /listprofiles |
                Select-String -Pattern "^\S.*?($script:guidPattern)" |
                ForEach-Object -Process { [guid]$_.Matches[0].Groups[1].Value })
    }
    It 'Get-PowerProfile lists the profiles of powercfg /listprofiles' {
        $ours = @(Get-PowerProfile)
        $ours.Count | Should -BeGreaterThan 0
        ($ours.Guid | Sort-Object) -join ',' | Should -Be (($script:cliProfiles | Sort-Object) -join ',')
        $ours.Name | Should -Not -Contain ''
        (Get-PowerProfile -Name PROFILE_ECO).Alias | Should -Be 'PROFILE_ECO'
    }
    It 'reports a scheme that does not exist, and a profile name that is not known' {
        $unknown = [guid]::NewGuid()
        { Get-PowerProfileSetting -PpmProfile PROFILE_ECO -Scheme $unknown -ErrorAction Stop } |
            Should -Throw -ErrorId 'PowerSchemeNotFound,Get-PowerProfileSetting'
        { Get-PowerProfileSetting -PpmProfile nonsense } |
            Should -Throw -ErrorId 'UnknownProfile,Get-PowerProfileSetting'
    }
    It 'Set-PowerProfileSetting refuses what powercfg accepts but Windows does not support' {
        $eco = @{ PpmProfile = 'PROFILE_ECO'; ErrorAction = 'Stop' }
        { Set-PowerProfileSetting @eco -Setting PERFEPP -AcValue 999 } |
            Should -Throw -ErrorId 'PowerSettingValueOutOfRange,Set-PowerProfileSetting'
        { Set-PowerProfileSetting @eco -Setting STANDBYIDLE -AcValue 1 } |
            Should -Throw -ErrorId 'ProfileSettingNotSupported,Set-PowerProfileSetting'
        { Set-PowerProfileSetting @eco -Setting PERFEPP } |
            Should -Throw -ErrorId 'NoValueSpecified,Set-PowerProfileSetting'
    }
    It 'Set-PowerProfileSetting throws ElevationRequired when not elevated' -Skip:$isAdmin {
        { Set-PowerProfileSetting -PpmProfile PROFILE_ECO -Setting PERFEPP -DcValue 91 } |
            Should -Throw -ErrorId 'ElevationRequired,Set-PowerProfileSetting'
    }
    It 'Set-PowerProfileSetting writes a value (verified with powercfg)' -Skip:(-not $isDisposable) {
        $where = @{ Scheme = 'SCHEME_BALANCED'; PpmProfile = 'PROFILE_ECO'; Setting = 'PERFEPP' }
        $before = Get-PowerProfileSetting @where
        Set-PowerProfileSetting @where -DcValue 91 -WhatIf
        (Get-PowerProfileSetting @where).DcValue | Should -Be $before.DcValue
        $r = Set-PowerProfileSetting @where -DcValue 91 -PassThru
        $r.DcValue | Should -Be 91
        $r.AcValue | Should -Be $before.AcValue
        (powercfg.exe /queryprofile SCHEME_BALANCED PROFILE_ECO PERFEPP | Out-String) | Should -Match '0x0000005b'

        # powercfg answers "Invalid Parameters" for any scheme that is not based on Balanced.
        $where.Scheme = 'SCHEME_MIN'
        { Set-PowerProfileSetting @where -DcValue 91 -ErrorAction Stop } |
            Should -Throw -ErrorId 'SetPowerProfileSettingFailed,Set-PowerProfileSetting'
    }
    It 'Get-PowerProfileSetting returns the values that powercfg /queryprofile prints' {
        # After the write test, so that CI has a value to compare on Windows Server too, where
        # a clean installation has none.
        $compared = 0
        foreach ($p in Get-PowerProfile) {
            $text = powercfg.exe /queryprofile SCHEME_BALANCED $p.Guid
            $hex = @($text | Select-String -Pattern '^ {4}\S.*0x([0-9a-f]{8})\s*$' |
                    ForEach-Object -Process { [Convert]::ToUInt32($_.Matches[0].Groups[1].Value, 16) })
            $ours = @($p | Get-PowerProfileSetting -Scheme SCHEME_BALANCED |
                    ForEach-Object -Process { $_.AcValue; $_.DcValue } |
                    Where-Object -FilterScript { $null -ne $_ })
            $ours -join ',' | Should -Be ($hex -join ',') -Because $p.Name
            $compared += $ours.Count
        }
        if (-not $compared) { Set-ItResult -Skipped -Because 'Balanced has no profile values here' }
    }
}

Describe 'Overlay schemes' {
    It 'Get-PowerSetting returns the values that powercfg /qh prints for <_>' -ForEach @(
        'OVERLAY_SCHEME_MAX', 'OVERLAY_SCHEME_HIGH', 'OVERLAY_SCHEME_MIN') {
        $hex = @(powercfg.exe /qh $_ | Select-String -Pattern '^ {4}\S.*0x([0-9a-f]{8})\s*$' |
                ForEach-Object -Process { [Convert]::ToUInt32($_.Matches[0].Groups[1].Value, 16) })
        $ours = @(Get-PowerSetting -Scheme $_ -IncludeHidden |
                ForEach-Object -Process { $_.AcValue; $_.DcValue } |
                Where-Object -FilterScript { $null -ne $_ })
        $ours -join ',' | Should -Be ($hex -join ',')
    }
    It 'Set-PowerSetting refuses a setting that overlays do not support' {
        { Set-PowerSetting -Scheme OVERLAY_SCHEME_MAX -Setting STANDBYIDLE -AcValue 1 -ErrorAction Stop } |
            Should -Throw -ErrorId 'OverlaySettingNotSupported,Set-PowerSetting'
    }
    It 'Reset-PowerSetting says that an overlay has no defaults' {
        { Reset-PowerSetting -Scheme OVERLAY_SCHEME_MAX -Setting PERFEPP -ErrorAction Stop } |
            Should -Throw -ErrorId 'NoDefaultValue,Reset-PowerSetting'
    }
    It 'Set-PowerSetting throws ElevationRequired when not elevated' -Skip:$isAdmin {
        { Set-PowerSetting -Scheme OVERLAY_SCHEME_MAX -Setting PERFEPP -AcValue 13 } |
            Should -Throw -ErrorId 'ElevationRequired,Set-PowerSetting'
    }
    It 'Set-PowerSetting writes a processor setting (verified with powercfg)' -Skip:(-not $isDisposable) {
        $params = @{ Scheme = 'OVERLAY_SCHEME_MAX'; Setting = 'PERFEPP' }
        (Set-PowerSetting @params -AcValue 13 -PassThru).AcValue | Should -Be 13
        (powercfg.exe /qh OVERLAY_SCHEME_MAX SUB_PROCESSOR PERFEPP | Out-String) | Should -Match '0x0000000d'
    }
}

Describe 'Use-PowerRequest' {
    It 'returns the output of the script block and passes its error on' {
        Use-PowerRequest -ScriptBlock { 1 + 1 } | Should -Be 2
        { Use-PowerRequest -ScriptBlock { throw 'inner' } } | Should -Throw -ExpectedMessage 'inner'
    }
    It 'holds the requests only while the script block runs' -Skip:(-not $isAdmin) {
        $reason = 'PsPowerCFG test ' + [guid]::NewGuid().ToString('N')
        $during = Use-PowerRequest -Type System, Display -Reason $reason -ScriptBlock {
            powercfg.exe /requests | Out-String
        }
        [regex]::Matches($during, $reason).Count | Should -Be 2
        (powercfg.exe /requests | Out-String) | Should -Not -Match $reason
        try { Use-PowerRequest -Reason $reason -ScriptBlock { throw 'inner' } } catch { $null = $_ }
        (powercfg.exe /requests | Out-String) | Should -Not -Match $reason
    }
}

Describe 'Tab completion' {
    BeforeAll {
        $script:complete = {
            param([string]$Line)
            (TabExpansion2 -inputScript $Line -cursorColumn $Line.Length).CompletionMatches.CompletionText
        }
    }
    It 'completes <Line> to <Expected>' -ForEach @(
        @{ Line = 'Set-PowerSetting -Setting standbyi'; Expected = 'STANDBYIDLE' }
        @{ Line = 'Get-PowerSetting -Subgroup SUB_SL'; Expected = 'SUB_SLEEP' }
        @{ Line = 'Reset-PowerSetting -Scheme SCHEME_BAL'; Expected = 'SCHEME_BALANCED' }
        @{ Line = 'Get-PowerProfileSetting -PpmProfile PROFILE_LOW'; Expected = 'PROFILE_LOWLATENCY' }
        @{ Line = 'Compare-PowerScheme -DifferenceScheme SCHEME_CUR'; Expected = 'SCHEME_CURRENT' }
    ) {
        & $script:complete $Line | Should -Contain $Expected
    }
    It 'offers only the settings of -Subgroup' {
        $found = & $script:complete 'Get-PowerSetting -Subgroup SUB_SLEEP -Setting '
        $found | Should -Contain 'STANDBYIDLE'
        $found | Should -Not -Contain 'VIDEOIDLE'
    }
    It 'offers installed scheme names, quoted when they need it' {
        foreach ($s in Get-PowerScheme) {
            $expected = $s.Name
            if ($expected -notmatch '^\w+$') { $expected = "'" + $expected.Replace("'", "''") + "'" }
            & $script:complete 'Set-ActivePowerScheme -Name ' | Should -Contain $expected
            & $script:complete "Get-PowerSetting -Scheme '$($s.Name.Substring(0, 3))" | Should -Contain $expected
        }
    }
}

Describe 'Get-PowerCapability' {
    BeforeAll {
        $script:caps = Get-PowerCapability
        $script:cliA = (powercfg.exe /availablesleepstates | Out-String)
        # The available block runs from the first line up to the "not available" header, which
        # is the first line when nothing is available. English output only.
        $script:english = $script:cliA -match 'sleep states are (not )?available'
        if ($script:english) {
            $script:available = ($script:cliA -split 'sleep states are not available')[0]
        }
    }
    It 'returns the full SYSTEM_POWER_CAPABILITIES buffer' {
        $script:caps | Should -BeOfType ([PsPowerCfg.PowerCapabilities])
        $script:caps.Raw.Length | Should -Be 76
    }
    It 'reports HiberFilePresent the same as the file system' {
        $file = [IO.Path]::Combine($env:SystemDrive + '\', 'hiberfil.sys')
        $script:caps.HiberFilePresent | Should -Be ([IO.File]::Exists($file))
    }
    It 'agrees with powercfg /availablesleepstates on <Label>' -ForEach @(
        @{ Label = 'S1'; Property = 'StandbyS1'; Pattern = 'S1' }
        @{ Label = 'S2'; Property = 'StandbyS2'; Pattern = 'S2' }
        @{ Label = 'S3'; Property = 'StandbyS3'; Pattern = 'S3' }
        @{ Label = 'S0 low power idle'; Property = 'StandbyS0LowPowerIdle'; Pattern = 'S0 Low Power Idle' }
        @{ Label = 'Hybrid sleep'; Property = 'HybridSleep'; Pattern = 'Hybrid Sleep' }
        @{ Label = 'Fast startup'; Property = 'FastStartup'; Pattern = 'Fast Startup' }
    ) {
        if (-not $script:english) { Set-ItResult -Skipped -Because 'powercfg output is not English'; return }
        $expected = $script:available -match $Pattern
        $script:caps.$Property | Should -Be $expected -Because "powercfg /a said:`n$script:cliA"
    }
    It 'agrees with powercfg /availablesleepstates on Hibernate (supported and turned on)' {
        if (-not $script:english) { Set-ItResult -Skipped -Because 'powercfg output is not English'; return }
        $ours = $script:caps.HibernateSupported -and (Get-PowerHibernate).Enabled
        $expected = $script:available -match '(?m)^\s*Hibernate'
        $ours | Should -Be $expected -Because "powercfg /a said:`n$script:cliA"
    }
}

Describe 'Get-PowerBatteryState' {
    It 'returns a state that agrees with the capabilities on battery presence' {
        $b = Get-PowerBatteryState
        $b | Should -BeOfType ([PsPowerCfg.PowerBatteryState])
        $b.BatteryPresent | Should -Be (Get-PowerCapability).SystemBatteriesPresent
        if (-not $b.BatteryPresent) { $b.Percent | Should -BeNullOrEmpty }
    }
}

Describe 'Get-PowerDevice' {
    BeforeDiscovery {
        $queries = @(
            @{ Query = 'WakeFromS1Supported'; Flag = 'wake_from_S1_supported' }
            @{ Query = 'WakeFromS2Supported'; Flag = 'wake_from_S2_supported' }
            @{ Query = 'WakeFromS3Supported'; Flag = 'wake_from_S3_supported' }
            @{ Query = 'WakeFromAny'; Flag = 'wake_from_any' }
            @{ Query = 'S1Supported'; Flag = 'S1_supported' }
            @{ Query = 'S2Supported'; Flag = 'S2_supported' }
            @{ Query = 'S3Supported'; Flag = 'S3_supported' }
            @{ Query = 'S4Supported'; Flag = 'S4_supported' }
            @{ Query = 'WakeProgrammable'; Flag = 'wake_programmable' }
            @{ Query = 'WakeArmed'; Flag = 'wake_armed' }
            @{ Query = 'AllDevices'; Flag = 'all_devices' }
        )
    }
    It 'matches powercfg /devicequery <Flag>' -ForEach $queries {
        $cli = @(powercfg.exe /devicequery $Flag |
                ForEach-Object -Process { $_.Trim() } |
                Where-Object -FilterScript { $_ -and $_ -ne 'NONE' })
        if ($LASTEXITCODE -ne 0) { Set-ItResult -Skipped -Because "powercfg failed: $cli"; return }
        # powercfg pads some names with trailing spaces; the API returns
        # them the same way, so trim both sides before comparing.
        $ours = @(Get-PowerDevice -Query $Query |
                ForEach-Object -Process { $_.Name.Trim() } |
                Where-Object -FilterScript { $_ })
        ($ours | Sort-Object) -join "`n" | Should -Be (($cli | Sort-Object) -join "`n")
    }
    It 'marks armed devices as programmable' {
        foreach ($d in Get-PowerDevice -Query WakeArmed) {
            $d.WakeArmed | Should -BeTrue
            $d.WakeProgrammable | Should -BeTrue -Because $d.Name
        }
    }
    It 'Enable-PowerDeviceWake throws ElevationRequired when not elevated' -Skip:$isAdmin {
        { Enable-PowerDeviceWake -Name 'x' } | Should -Throw -ErrorId 'ElevationRequired,Enable-PowerDeviceWake'
    }
    It 'Disable-PowerDeviceWake -WhatIf changes nothing' -Skip:(-not $isAdmin) {
        $armed = @(Get-PowerDevice -Query WakeArmed)
        if (-not $armed.Count) { Set-ItResult -Skipped -Because 'no wake-armed devices'; return }
        $armed[0] | Disable-PowerDeviceWake -WhatIf
        (Get-PowerDevice -Query WakeArmed | ForEach-Object -MemberName Name) | Should -Contain $armed[0].Name
    }
    It 'reports a missing device as PowerDeviceNotFound' -Skip:(-not $isAdmin) {
        $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
        Disable-PowerDeviceWake -Name 'PsPowerCFG no such device' -Confirm:$false @quiet
        $err.Count | Should -Be 1
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerDeviceNotFound*'
    }
}

Describe 'Device wake changes' -Tag 'Mutating' -Skip:(-not ($runMutating -and $isAdmin)) {
    It 'disarms and re-arms a wake-armed device (verified with powercfg)' {
        $armed = @(Get-PowerDevice -Query WakeArmed)
        if (-not $armed.Count) { Set-ItResult -Skipped -Because 'no wake-armed devices'; return }
        $name = $armed[0].Name
        $armedNow = { @(powercfg.exe /devicequery wake_armed | ForEach-Object -Process { $_.Trim() }) }
        try {
            $d = Disable-PowerDeviceWake -Name $name -Confirm:$false -PassThru -ErrorAction Stop
            $d.WakeArmed | Should -BeFalse
            & $armedNow | Should -Not -Contain $name
        } finally {
            Enable-PowerDeviceWake -Name $name -Confirm:$false -ErrorAction SilentlyContinue
            if ((& $armedNow) -notcontains $name) {
                powercfg.exe /deviceenableawake $name | Out-Null
            }
        }
        & $armedNow | Should -Contain $name
    }
}

Describe 'Get-PowerLastWake' {
    It 'returns the newest Power-Troubleshooter wake event' {
        $ours = @(Get-PowerLastWake)
        $filter = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1 }
        $theirs = @(Get-WinEvent -FilterHashtable $filter -MaxEvents 1 -ErrorAction SilentlyContinue)
        $ours.Count | Should -Be $theirs.Count
        if (-not $theirs.Count) { Set-ItResult -Skipped -Because 'no wake events in the System log'; return }
        $ours[0].PSObject.TypeNames | Should -Contain 'PsPowerCfg.PowerWakeEvent'
        $ours[0].TimeCreated | Should -Be $theirs[0].TimeCreated
        $ours[0].WakeTime | Should -Not -BeNullOrEmpty
        $ours[0].WakeTime | Should -BeGreaterOrEqual $ours[0].SleepTime
    }
    It 'returns -Count events newest first' {
        $events = @(Get-PowerLastWake -Count 3)
        $events.Count | Should -BeLessOrEqual 3
        for ($i = 1; $i -lt $events.Count; $i++) {
            $events[$i - 1].TimeCreated | Should -BeGreaterOrEqual $events[$i].TimeCreated
        }
    }
}

Describe 'Hibernate' {
    It 'Get-PowerHibernate agrees with the file system' {
        $h = Get-PowerHibernate
        $file = [IO.Path]::Combine($env:SystemDrive + '\', 'hiberfil.sys')
        $h.HiberFilePresent | Should -Be ([IO.File]::Exists($file))
        if ($h.HiberFilePresent) { $h.HiberFileSize | Should -BeGreaterThan 0 }
    }
    It 'Set-PowerHibernate throws ElevationRequired when not elevated' -Skip:$isAdmin {
        { Set-PowerHibernate -Disable } | Should -Throw -ErrorId 'ElevationRequired,Set-PowerHibernate'
    }
    It 'Set-PowerHibernate -WhatIf changes nothing' -Skip:(-not $isAdmin) {
        $before = Get-PowerHibernate
        if ($before.Enabled) { Set-PowerHibernate -Disable -WhatIf } else { Set-PowerHibernate -Enable -WhatIf }
        (Get-PowerHibernate).Enabled | Should -Be $before.Enabled
    }
}

Describe 'Power requests and wake timers' {
    Context 'not elevated' -Skip:$isAdmin {
        It '<Command> throws ElevationRequired' -ForEach @(
            @{ Command = 'Get-PowerRequest' }
            @{ Command = 'Get-PowerWakeTimer' }
        ) {
            { & $Command } | Should -Throw -ErrorId "ElevationRequired,$Command"
        }
    }

    Context 'elevated' -Skip:(-not $isAdmin) {
        BeforeAll {
            # Test-only helpers: hold a power request and a resumable timer
            # in this process so there is something known to find.
            Add-Type -Namespace PsPowerCfgTest -Name Native -MemberDefinition @'
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
public struct REASON_CONTEXT { public uint Version; public uint Flags; public string SimpleReasonString; }
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr PowerCreateRequest(ref REASON_CONTEXT c);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool PowerSetRequest(IntPtr h, int t);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool PowerClearRequest(IntPtr h, int t);
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern IntPtr CreateWaitableTimerW(IntPtr a, bool manualReset, string name);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool SetWaitableTimer(IntPtr h, ref long due, int period, IntPtr r, IntPtr a, bool resume);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool CancelWaitableTimer(IntPtr h);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool CloseHandle(IntPtr h);
'@
            $script:exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
            $script:reason = 'PsPowerCFG test ' + [guid]::NewGuid().ToString('N').Substring(0, 8)
            $ctx = New-Object -TypeName PsPowerCfgTest.Native+REASON_CONTEXT
            $ctx.Version = 0; $ctx.Flags = 1; $ctx.SimpleReasonString = $script:reason
            $script:request = [PsPowerCfgTest.Native]::PowerCreateRequest([ref]$ctx)
            [void][PsPowerCfgTest.Native]::PowerSetRequest($script:request, 0)   # Display
            [void][PsPowerCfgTest.Native]::PowerSetRequest($script:request, 1)   # System

            $script:timer = [PsPowerCfgTest.Native]::CreateWaitableTimerW([IntPtr]::Zero, $true, $null)
            $due = -72000000000L   # 2 hours, relative
            $script:timerDue = [datetime]::Now.AddHours(2)
            $zero = [IntPtr]::Zero
            [void][PsPowerCfgTest.Native]::SetWaitableTimer($script:timer, [ref]$due, 0, $zero, $zero, $true)
            # The call succeeds without wake support, and only the last error says so.
            $script:timerError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        }
        AfterAll {
            foreach ($t in 0, 1) { [void][PsPowerCfgTest.Native]::PowerClearRequest($script:request, $t) }
            [void][PsPowerCfgTest.Native]::CloseHandle($script:request)
            [void][PsPowerCfgTest.Native]::CancelWaitableTimer($script:timer)
            [void][PsPowerCfgTest.Native]::CloseHandle($script:timer)
        }

        It 'Get-PowerRequest finds this process''s display and system requests with their reason' {
            $mine = @(Get-PowerRequest | Where-Object -FilterScript { $_.Reason -eq $script:reason })
            ($mine.Type | Sort-Object) -join ',' | Should -Be 'Display,System'
            foreach ($r in $mine) {
                $r.CallerType | Should -Be 'Process'
                $r.Path | Should -Be $script:exe
            }
        }
        It 'Get-PowerRequest -Type filters' {
            $isMine = { $_.Reason -eq $script:reason }
            @(Get-PowerRequest -Type System | Where-Object -FilterScript $isMine).Count | Should -Be 1
            @(Get-PowerRequest -Type AwayMode | Where-Object -FilterScript $isMine).Count | Should -Be 0
        }
        It 'Get-PowerWakeTimer finds this process''s timer' {
            $notSupported = 50
            if ($script:timerError -eq $notSupported) {
                Set-ItResult -Skipped -Because 'this computer has no wake timer support'; return
            }
            $mine = @(Get-PowerWakeTimer | Where-Object -FilterScript { $_.Path -eq $script:exe })
            $unparsed = @(Get-PowerWakeTimer | Where-Object -FilterScript { -not $_.OwnerType })
            if (-not $mine.Count -and $unparsed.Count) {
                Set-ItResult -Skipped -Because 'powercfg output is not English'; return
            }
            $mine.Count | Should -BeGreaterOrEqual 1
            $mine[0].OwnerType | Should -Be 'Process'
            [math]::Abs(($mine[0].Expires - $script:timerDue).TotalMinutes) | Should -BeLessThan 3
        }
    }
}

Describe 'Request overrides' {
    BeforeAll {
        function script:Get-CliOverride {
            [CmdletBinding()]
            [OutputType([string])]
            param()

            $known = 'DISPLAY', 'SYSTEM', 'AWAYMODE', 'EXECUTION'
            $section = $null
            foreach ($line in powercfg.exe /requestsoverride) {
                if ($line -match '^\[(SERVICE|PROCESS|DRIVER)\]$') { $section = $Matches[1]; continue }
                if (-not $line.Trim() -or -not $section) { continue }
                $tokens = [Collections.Generic.List[string]]($line.Trim() -split ' ')
                $types = [Collections.Generic.List[string]]::new()
                while ($tokens.Count -gt 1 -and $known -contains $tokens[$tokens.Count - 1]) {
                    $types.Insert(0, $tokens[$tokens.Count - 1]); $tokens.RemoveAt($tokens.Count - 1)
                }
                '{0}|{1}|{2}' -f $section, ($tokens -join ' '), ($types -join ' ')
            }
        }
        function script:Get-OurOverride {
            [CmdletBinding()]
            [OutputType([string])]
            param()

            foreach ($o in Get-PowerRequestOverride) {
                $types = foreach ($request in $o.Request) { $request.ToUpperInvariant() }
                '{0}|{1}|{2}' -f $o.CallerType.ToUpperInvariant(), $o.Name, ($types -join ' ')
            }
        }
    }
    It 'Get-PowerRequestOverride matches powercfg /requestsoverride' {
        $expected = (@(Get-CliOverride) | Sort-Object) -join "`n"
        (@(Get-OurOverride) | Sort-Object) -join "`n" | Should -Be $expected
    }
    It 'Set-PowerRequestOverride throws ElevationRequired when not elevated' -Skip:$isAdmin {
        { Set-PowerRequestOverride -CallerType Process -Name x.exe -Request Display } |
            Should -Throw -ErrorId 'ElevationRequired,Set-PowerRequestOverride'
    }
    It 'Set-PowerRequestOverride -WhatIf writes nothing' -Skip:(-not $isAdmin) {
        Set-PowerRequestOverride -CallerType Process -Name 'PsPowerCFG-whatif.exe' -Request Display -WhatIf
        Get-PowerRequestOverride -Name 'PsPowerCFG-whatif.exe' | Should -BeNullOrEmpty
    }
}

Describe 'Request override changes' -Tag 'Mutating' -Skip:(-not ($runMutating -and $isAdmin)) {
    BeforeAll { $script:fake = 'PsPowerCFG-test.exe' }
    AfterAll {
        if (Get-PowerRequestOverride -CallerType Process -Name $script:fake) {
            powercfg.exe /requestsoverride process $script:fake | Out-Null
        }
    }
    It 'sets, replaces and removes an override on a fake process (verified with powercfg)' {
        $fake = @{ CallerType = 'Process'; Name = $script:fake }
        $o = Set-PowerRequestOverride @fake -Request Display, Execution -Confirm:$false -PassThru
        $o.Mask | Should -Be 9
        $line = "(?m)^$([regex]::Escape($script:fake)) DISPLAY EXECUTION\s*$"
        (powercfg.exe /requestsoverride | Out-String) | Should -Match $line

        (Set-PowerRequestOverride @fake -Request System -Confirm:$false -PassThru).Request | Should -Be 'System'

        Remove-PowerRequestOverride -CallerType Process -Name $script:fake -Confirm:$false
        Get-PowerRequestOverride -CallerType Process -Name $script:fake | Should -BeNullOrEmpty
        (powercfg.exe /requestsoverride | Out-String) | Should -Not -Match ([regex]::Escape($script:fake))
    }
    It 'Remove-PowerRequestOverride reports a missing override once' {
        $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
        Remove-PowerRequestOverride -CallerType Process -Name 'PsPowerCFG-none.exe' -Confirm:$false @quiet
        $err.Count | Should -Be 1
        $err[0].FullyQualifiedErrorId | Should -BeLike 'PowerRequestOverrideNotFound*'
    }
}

Describe 'Export-BatteryReport' {
    BeforeAll {
        $tmpName = 'PsPowerCFG-tests-' + [guid]::NewGuid().ToString('N')
        $script:bout = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath $tmpName
        [void][IO.Directory]::CreateDirectory($script:bout)
    }
    AfterAll {
        Remove-Item -LiteralPath $script:bout -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'writes XML and reformats it to HTML' {
        try {
            $path = Join-Path -Path $script:bout -ChildPath 'battery'
            $x = Export-BatteryReport -FormatXml -OutFile $path -ErrorAction Stop
        } catch {
            $noBattery = -not (Get-PowerCapability).SystemBatteriesPresent
            if ($_.FullyQualifiedErrorId -like 'PowerCfgFailed*' -and $noBattery) {
                Set-ItResult -Skipped -Because "no battery: $($_.Exception.Message)"; return
            }
            throw
        }
        $x.Extension | Should -Be '.xml'
        $h = Export-BatteryReport -ReformatXml -FilePath $x.FullName
        $h.Extension | Should -Be '.html'
        $h.Exists | Should -BeTrue
    }
}

Describe 'Report functions' {
    BeforeAll {
        $tmpName = 'PsPowerCFG-tests-' + [guid]::NewGuid().ToString('N')
        $script:out = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath $tmpName
        [void][IO.Directory]::CreateDirectory($script:out)
    }
    AfterAll {
        Remove-Item -LiteralPath $script:out -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'not elevated' -Skip:$isAdmin {
        It 'Export-SystemPowerReport throws ElevationRequired' {
            $path = Join-Path -Path $script:out -ChildPath 'x.html'
            { Export-SystemPowerReport -OutFile $path } |
                Should -Throw -ErrorId 'ElevationRequired,Export-SystemPowerReport'
        }
    }

    Context 'elevated' -Skip:(-not $isAdmin) {
        It 'Export-SystemPowerReport writes HTML and returns FileInfo' -Tag 'Client' {
            $f = Export-SystemPowerReport -OutFile (Join-Path -Path $script:out -ChildPath 'spr') -Duration 1
            $f | Should -BeOfType [IO.FileInfo]
            $f.Extension | Should -Be '.html'
            $f.Exists | Should -BeTrue
        }

        It 'Export-SystemPowerReport XML round-trips through -ReformatXml' -Tag 'Client' {
            $path = Join-Path -Path $script:out -ChildPath 'spr.xml'
            $x = Export-SystemPowerReport -FormatXml -OutFile $path -Duration 1
            $x.Extension | Should -Be '.xml'
            $h = Export-SystemPowerReport -ReformatXml -FilePath $x.FullName
            $h.FullName | Should -Be ([IO.Path]::ChangeExtension($x.FullName, '.html'))
            $h.Exists | Should -BeTrue
        }

        It 'Export-SystemSleepDiagnostics writes HTML, or fails loudly where Windows deprecated it' {
            try {
                $path = Join-Path -Path $script:out -ChildPath 'ssd.html'
                $f = Export-SystemSleepDiagnostics -OutFile $path -ErrorAction Stop
                $f.Exists | Should -BeTrue
            } catch {
                $_.FullyQualifiedErrorId | Should -BeLike 'ReportNotCreated*'
                $_.Exception.Message | Should -BeLike '*powercfg said:*'
                $because = "powercfg /systemsleepdiagnostics is deprecated on this build: $($_.Exception.Message)"
                Set-ItResult -Skipped -Because $because
            }
        }

        It 'Export-SrumDb writes CSV by default' -Tag 'Client' {
            $f = Export-SrumDb -OutFile (Join-Path -Path $script:out -ChildPath 'srum')
            $f.Extension | Should -Be '.csv'
            $f.Exists | Should -BeTrue
        }

        It 'Export-EnergyReport writes HTML' {
            $f = Export-EnergyReport -OutFile (Join-Path -Path $script:out -ChildPath 'energy') -Duration 5
            $f.Extension | Should -Be '.html'
            $f.Exists | Should -BeTrue
        }

        It 'Export-EnergyTrace writes the trace under the name it was given and leaves nothing else' {
            $folder = Join-Path -Path $script:out -ChildPath 'trace'
            $f = Export-EnergyTrace -Duration 1 -OutFile (Join-Path -Path $folder -ChildPath 'idle.etl')
            $f.Length | Should -BeGreaterThan 1000
            (Get-ChildItem -LiteralPath $folder).Name | Should -Be 'idle.etl'
        }
        It 'stopping the pipeline stops powercfg.exe' {
            $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1'
            $out = Join-Path -Path $script:out -ChildPath 'stopped.html'
            $ps = [PowerShell]::Create()
            try {
                $null = $ps.AddScript({
                        param($Manifest, $Out)
                        Import-Module -Name $Manifest
                        Export-EnergyReport -Duration 60 -OutFile $Out
                    }).AddArgument($manifest).AddArgument($out)
                $null = $ps.BeginInvoke()
                $watch = [Diagnostics.Stopwatch]::StartNew()
                while (-not (Get-Process -Name powercfg -ErrorAction SilentlyContinue)) {
                    if ($watch.Elapsed.TotalSeconds -gt 30) {
                        throw "powercfg did not start: $($ps.Streams.Error)"
                    }
                    Start-Sleep -Milliseconds 100
                }
                Start-Sleep -Seconds 2
                $watch.Restart()
                $ps.Stop()
                $watch.Elapsed.TotalSeconds | Should -BeLessThan 10
            } finally {
                $ps.Dispose()
            }
            Get-Process -Name powercfg -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
            # The next trace must work, so nothing of the stopped one is left running.
            $next = Join-Path -Path $script:out -ChildPath 'next.html'
            (Export-EnergyReport -Duration 1 -OutFile $next).Length | Should -BeGreaterThan 0
        }
        It 'Export-PowerProvisioningXml writes XML with the given name' {
            $path = Join-Path -Path $script:out -ChildPath 'pxml'
            $f = Export-PowerProvisioningXml -OutFile $path -Name 'PsPowerCFG.Test' -Version '1.2'
            $f.Extension | Should -Be '.xml'
            $x = [xml][IO.File]::ReadAllText($f.FullName)
            $x.OuterXml | Should -Match 'PsPowerCFG\.Test'
        }

        It 'resolves relative paths against $PWD, not the process directory' -Tag 'Client' {
            Push-Location -Path $script:out
            try {
                $f = Export-SystemPowerReport -OutFile 'rel.html' -Duration 1
                $f.DirectoryName | Should -Be $script:out.TrimEnd('\')
            } finally { Pop-Location }
        }
    }
}

# These replace powercfg.exe and the elevation check with mocks, so they run in any session.
Describe 'Output files' {
    BeforeAll {
        $tmpName = 'PsPowerCFG-output-' + [guid]::NewGuid().ToString('N')
        $script:files = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath $tmpName
        [void][IO.Directory]::CreateDirectory($script:files)
        Mock -CommandName Assert-IsAdmin -ModuleName PsPowerCFG
    }
    AfterAll {
        Remove-Item -LiteralPath $script:files -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'powercfg exits 0 without writing a file' {
        BeforeAll {
            Mock -CommandName Invoke-PowerCfg -ModuleName PsPowerCFG -MockWith { 'This option is deprecated.' }
            $script:balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
        }
        It '<Command> fails instead of returning the file from an earlier run' -ForEach @(
            @{ Command = 'Export-SystemSleepDiagnostics'; File = 'a.html'; ErrorId = 'ReportNotCreated' }
            @{ Command = 'Export-SrumDb'; File = 'a.csv'; ErrorId = 'ReportNotCreated' }
            @{ Command = 'Export-PowerProvisioningXml'; File = 'a.xml'; ErrorId = 'ReportNotCreated' }
            @{ Command = 'Export-PowerScheme'; File = 'a.pow'; ErrorId = 'ExportNotCreated' }
        ) {
            $path = Join-Path -Path $script:files -ChildPath $File
            [IO.File]::WriteAllText($path, 'earlier run')
            $params = @{ OutFile = $path }
            if ($Command -eq 'Export-PowerScheme') { $params = @{ Path = $path; Guid = $script:balanced } }
            $failure = { & $Command @params } | Should -Throw -ErrorId "$ErrorId,$Command" -PassThru
            $failure.Exception.Message | Should -BeLike '*powercfg said: This option is deprecated.*'
            [IO.File]::ReadAllText($path) | Should -Be 'earlier run'
            @(Get-ChildItem -LiteralPath $script:files -Filter '*.tmp*').Count | Should -Be 0
        }
    }

    Context 'Export-PowerScheme with several schemes' {
        BeforeAll {
            # Stands in for powercfg /export <file> <guid>: the file holds the GUID it was asked for.
            Mock -CommandName Invoke-PowerCfg -ModuleName PsPowerCFG -MockWith {
                [IO.File]::WriteAllText($ArgumentList[1], $ArgumentList[2])
            }
            $script:source = Get-ActivePowerScheme
            # The copy keeps the source name, so two schemes compete for one default file name.
            $script:pair = @($script:source)
            if ($env:PSPOWERCFG_MUTATING -eq '1') { $script:pair += $script:source | Copy-PowerScheme }
        }
        AfterAll {
            if ($script:pair.Count -gt 1) { $script:pair[1] | Remove-PowerScheme -Confirm:$false }
        }
        BeforeEach {
            $script:dir = Join-Path -Path $script:files -ChildPath ([guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($script:dir)
            Push-Location -LiteralPath $script:dir
        }
        AfterEach { Pop-Location }

        It 'writes one file per piped scheme' {
            $schemes = @(Get-PowerScheme)
            if ($schemes.Count -lt 2) { Set-ItResult -Skipped -Because 'only one scheme exists'; return }
            $out = @($schemes | Export-PowerScheme)
            $out.Count | Should -Be $schemes.Count
            @($out.FullName | Sort-Object -Unique).Count | Should -Be $schemes.Count
            $written = foreach ($f in $out) { [IO.File]::ReadAllText($f.FullName) }
            ($written | Sort-Object) -join ',' | Should -Be (($schemes.Guid.Guid | Sort-Object) -join ',')
        }
        It 'refuses to write a second scheme over the first when -Path is given' {
            if ($script:pair.Count -lt 2) { Set-ItResult -Skipped -Because 'needs PSPOWERCFG_MUTATING=1'; return }
            $quiet = @{ ErrorVariable = 'err'; ErrorAction = 'SilentlyContinue' }
            $out = @($script:pair | Export-PowerScheme -Path 'one.pow' @quiet)
            $out.Count | Should -Be 1
            $err.Count | Should -Be 1
            $err[0].FullyQualifiedErrorId | Should -BeLike 'ExportPathReused*'
            [IO.File]::ReadAllText($out[0].FullName) | Should -Be $script:pair[0].Guid.Guid
        }
    }
}

Describe 'Native cache' {
    It 'an elevated import ignores a DLL planted in the per-user cache' -Skip:(-not $isAdmin) {
        # The planted DLL has the exact name an import looks for, and a type that says it was loaded.
        # %LOCALAPPDATA% is writable without elevation, so an elevated session must not trust it.
        $exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1'
        $script = @'
$ErrorActionPreference = 'Stop'
$native = [IO.Path]::Combine([IO.Path]::GetDirectoryName('MANIFEST'), 'Native', 'PsPowerCfg.Native.cs')
$sha = [Security.Cryptography.SHA256]::Create()
$bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText($native)))
$hash = [BitConverter]::ToString($bytes, 0, 8).Replace('-', '').ToLowerInvariant()
$edition = if ($PSVersionTable.PSEdition -eq 'Core') { 'core' } else { 'desktop' }
$clr = [Environment]::Version
$dir = [IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'), 'PsPowerCFG', 'cache')
[void][IO.Directory]::CreateDirectory($dir)
$dll = [IO.Path]::Combine($dir, "PsPowerCfg.Native.$hash.$edition$($clr.Major).$($clr.Minor).dll")
$saved = "$dll.saved"
if ([IO.File]::Exists($dll)) { [IO.File]::Move($dll, $saved) }
$code = 'namespace PsPowerCfg { public static class PowerApi { public static string LoadedSourceHash; ' +
    'public static string Planted = "yes"; } }'
$child = 'Import-Module MANIFEST; $t = [PsPowerCfg.PowerApi]; ' +
    'if ($t.GetField(''Planted'')) { ''PLANTED'' } else { ''CLEAN'' }'
try {
    Add-Type -TypeDefinition $code -OutputAssembly $dll -OutputType Library
    & 'EXE' -NoProfile -Command $child 2>&1 | ForEach-Object { "$_" }
} finally {
    [IO.File]::Delete($dll)
    if ([IO.File]::Exists($saved)) { [IO.File]::Move($saved, $dll) }
}
'@
        $script = $script.Replace('MANIFEST', [IO.Path]::GetFullPath($manifest)).Replace('EXE', $exe)
        $file = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "$([guid]::NewGuid().ToString('N')).ps1"
        [IO.File]::WriteAllText($file, $script)
        try {
            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File $file 2>&1 | Out-String
        } finally {
            [IO.File]::Delete($file)
        }
        $output.Trim() | Should -Be 'CLEAN'
    }

    It 'an elevated import does not compile in %TEMP%' -Skip:(-not $isAdmin) {
        # A changed copy of the module, so the import has to compile. %TEMP% does not exist, so
        # it fails if the compiler uses it. Only 5.1 runs a separate compiler that does.
        $copy = Join-Path -Path $TestDrive -ChildPath 'PsPowerCFG'
        $root = [IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '..'))
        $null = New-Item -Path $copy -ItemType Directory
        $items = 'Functions', 'Native', 'PsPowerCFG.psd1', 'PsPowerCFG.psm1', 'PsPowerCFG.format.ps1xml'
        foreach ($item in $items) {
            Copy-Item -Path (Join-Path -Path $root -ChildPath $item) -Destination $copy -Recurse
        }
        $source = [IO.Path]::Combine($copy, 'Native', 'PsPowerCfg.Native.cs')
        [IO.File]::AppendAllText($source, "// $([guid]::NewGuid())")
        $command = @(
            "`$env:TEMP = `$env:TMP = 'C:\does\not\exist'"
            "Import-Module '$copy\PsPowerCFG.psd1'"
            "'LOCATION=' + [PsPowerCfg.PowerApi].Assembly.Location"
            '$env:TEMP'
        ) -join '; '
        $exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $output = (& $exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String) -replace '\s'
        $pattern = '^LOCATION=(.+\.dll)C:\\does\\not\\exist$'
        $output | Should -Match $pattern
        [IO.File]::Delete([regex]::Match($output, $pattern).Groups[1].Value)
    }

    Context 'elevated cache folder' -Skip:(-not $isAdmin) {
        BeforeAll {
            $script:adminCache = Join-Path -Path $env:ProgramData -ChildPath 'PsPowerCFG'
            $manifest = [IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '..\PsPowerCFG.psd1'))
            $command = "Import-Module '$manifest'; 'LOCATION=' + [PsPowerCfg.PowerApi].Assembly.Location"
            $exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
            $script:import = { & $exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String }
        }
        It 'loads the DLL from a folder only Administrators and SYSTEM can access' {
            (& $script:import) -replace '\s' | Should -BeLike "LOCATION=$script:adminCache\PsPowerCfg.Native.*.dll"
            $sids = (Get-Acl -LiteralPath $script:adminCache).GetAccessRules(
                $true, $true, [Security.Principal.SecurityIdentifier]).IdentityReference.Value
            ($sids | Sort-Object -Unique) -join ',' | Should -Be 'S-1-5-18,S-1-5-32-544'
        }
        It 'warns and compiles in memory when another account has access to the folder' {
            $null = icacls.exe $script:adminCache /grant '*S-1-5-32-545:(OI)(CI)M'
            try {
                $output = & $script:import
            } finally {
                $null = icacls.exe $script:adminCache /remove '*S-1-5-32-545'
            }
            $output | Should -Match 'not using the cache'
            $output | Should -Match 'LOCATION=\s*$'
        }
    }
}
