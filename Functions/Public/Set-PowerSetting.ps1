function Set-PowerSetting {
    <#
    .SYNOPSIS
        Sets a power setting's AC and/or DC value. Equivalent to powercfg /setacvalueindex
        and /setdcvalueindex.
    .DESCRIPTION
        Calls PowerWriteACValueIndex / PowerWriteDCValueIndex. When the scheme is
        the active one, PowerSetActiveScheme is called afterwards so the change
        takes effect immediately (powercfg does the same).

        Values are validated against the setting's range (Minimum..Maximum) or its
        list of possible values. -Force skips that check.

        Warns when Group Policy overrides the setting, because the written value
        will not take effect while the policy applies.

        When both values are given and one write fails, the other is put back.

        On an overlay scheme (OVERLAY_SCHEME_MAX, ...) this runs powercfg.exe, needs an
        elevated session, and supports only processor and graphics settings.
    .EXAMPLE
        Set-PowerSetting -Setting LIDACTION -AcValue 0 -DcValue 1

        Lid close: do nothing on AC, sleep on battery.
    .EXAMPLE
        Get-PowerSetting -Setting PROCTHROTTLEMAX | Set-PowerSetting -DcValue 80

        Caps the processor at 80% of its maximum state on battery, in the active scheme.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PsPowerCfg.PowerSetting])]
    param(
        # Scheme GUID, alias or name. Default: the active scheme.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('SchemeGuid')]
        [string]$Scheme = 'SCHEME_CURRENT',

        # Subgroup GUID or alias. Found automatically when omitted.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('SubgroupGuid')]
        [string]$Subgroup,

        # Setting GUID or alias.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Guid', 'SettingGuid')]
        [string]$Setting,

        # Value (range settings) or possible-value index (index settings) on AC power.
        [uint32]$AcValue,

        # Same, on battery.
        [uint32]$DcValue,

        # Skip range/possible-value validation.
        [switch]$Force,

        # Return the updated setting.
        [switch]$PassThru
    )

    process {
        $setAc = $PSBoundParameters.ContainsKey('AcValue')
        $setDc = $PSBoundParameters.ContainsKey('DcValue')
        if (-not ($setAc -or $setDc)) {
            $exception = [System.ArgumentException]::new('Specify -AcValue, -DcValue or both.')
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'NoValueSpecified',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $null))
        }

        $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
        $setGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Setting -Kind Setting
        if ($Subgroup) {
            $subGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Subgroup -Kind Subgroup
        } else {
            $r = [PsPowerCfg.Safe]::FindSubgroup($schemeGuid, $setGuid)
            if ($r.Failed) {
                $record = New-NativeErrorRecord -Result $r -ErrorId 'PowerSettingNotFound' -TargetObject $Setting
                $PSCmdlet.WriteError($record)
                return
            }
            $subGuid = $r.Value
        }
        if ($null -eq $subGuid) {
            $exception = [System.Management.Automation.ItemNotFoundException]::new(
                "Setting $Setting was not found in scheme $schemeGuid; pass -Subgroup.")
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'PowerSettingNotFound',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                    $Setting))
            return
        }
        $subGuid = [guid]$subGuid

        $isOverlay = [PsPowerCfg.PowerApi]::IsOverlayScheme($schemeGuid)
        if ($isOverlay -and $script:OverlaySubgroups -notcontains $subGuid) {
            $exception = [System.NotSupportedException]::new(
                'Overlay schemes support only settings in SUB_PROCESSOR and SUB_GRAPHICS.')
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'OverlaySettingNotSupported',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $Setting))
            return
        }
        if ($isOverlay) { Assert-IsAdmin -Cmdlet $PSCmdlet }

        $r = [PsPowerCfg.Safe]::GetSetting($schemeGuid, $subGuid, $setGuid)
        if ($r.Failed) {
            $record = New-NativeErrorRecord -Result $r -ErrorId 'PowerSettingNotFound' -TargetObject $Setting
            $PSCmdlet.WriteError($record)
            return
        }
        $current = $r.Value

        if (-not $Force) {
            $pairs = @(
                @{ On = $setAc; Value = $AcValue; Label = 'AcValue' }
                @{ On = $setDc; Value = $DcValue; Label = 'DcValue' }
            )
            foreach ($pair in $pairs) {
                if (-not $pair.On) { continue }
                $v = $pair.Value
                $bad = Get-PowerValueProblem -Setting $current -Value $v
                if ($bad) {
                    $exception = [System.ArgumentOutOfRangeException]::new(
                        $pair.Label,
                        $v,
                        "$($pair.Label) $v for '$($current.Name)' $bad. Use -Force to write it anyway.")
                    $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                            $exception,
                            'PowerSettingValueOutOfRange',
                            [System.Management.Automation.ErrorCategory]::InvalidArgument,
                            $v))
                }
            }
        }

        if (($setAc -and $current.AcPolicyManaged) -or ($setDc -and $current.DcPolicyManaged)) {
            Write-Warning -Message ("'$($current.Name)' is managed by Group Policy; the value is written " +
                'but will not take effect while the policy applies.')
        }

        $what = @()
        if ($setAc) { $what += "AC=$AcValue" }
        if ($setDc) { $what += "DC=$DcValue" }
        $target = "$($current.Name) ($setGuid) in scheme $schemeGuid"
        if (-not $PSCmdlet.ShouldProcess($target, "Set $($what -join ', ')")) { return }

        if ($isOverlay) {
            # powercfg.exe rather than PowerWrite*ValueIndex: what else an overlay write needs
            # is not documented, and the API accepts settings that overlays do not support.
            foreach ($write in @($setAc, '/setacvalueindex', $AcValue), @($setDc, '/setdcvalueindex', $DcValue)) {
                if (-not $write[0]) { continue }
                $arguments = @($write[1], "$schemeGuid", "$subGuid", "$setGuid", "$($write[2])")
                [void](Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList $arguments)
            }
            Update-ActivePowerScheme -Cmdlet $PSCmdlet
            if ($PassThru) { Get-PowerSetting -Scheme $schemeGuid -Subgroup $subGuid -Setting $setGuid }
            return
        }

        $acv = if ($setAc) { [uint32]$AcValue } else { [uint32]0 }
        $dcv = if ($setDc) { [uint32]$DcValue } else { [uint32]0 }
        $r = [PsPowerCfg.Safe]::WriteSettingValues($schemeGuid, $subGuid, $setGuid, $setAc, $acv, $setDc, $dcv)
        if ($r.Failed) {
            $record = New-NativeErrorRecord -Result $r -ErrorId 'SetPowerSettingFailed' -TargetObject $Setting
            $PSCmdlet.WriteError($record)
            return
        }
        if ($PassThru) { $r.Value }
    }
}
