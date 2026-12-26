function Set-PowerProfileSetting {
    <#
    .SYNOPSIS
        Sets the AC and/or DC value of a processor setting in a PPM profile. Equivalent to
        powercfg /setacprofileindex and /setdcprofileindex.
    .DESCRIPTION
        Runs powercfg.exe, because there is no public Win32 API for profiles, and reads the
        value back to confirm it. powercfg.exe accepts values out of range and settings
        that are not processor settings. This function refuses both.

        powercfg.exe accepts profile values only for the Balanced scheme and its copies, and
        for overlay schemes. Requires an elevated session.

        Windows has no option to remove a value from a profile. Note the current value with
        Get-PowerProfileSetting first.
    .EXAMPLE
        Set-PowerProfileSetting -PpmProfile PROFILE_ECO -Setting PERFEPP -DcValue 90

        Makes EcoQos work prefer efficiency more strongly on battery, in the active scheme.
    .OUTPUTS
        None, or PsPowerCfg.PowerProfileSetting with -PassThru.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PsPowerCfg.PowerProfileSetting')]
    param(
        # Profile GUID, alias or name.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('ProfileGuid')]
        [string]$PpmProfile,

        # Processor setting: GUID or alias.
        [Parameter(Mandatory = $true, Position = 1, ValueFromPipelineByPropertyName = $true)]
        [Alias('Guid', 'SettingGuid')]
        [string]$Setting,

        # Value on AC power.
        [uint32]$AcValue,

        # Value on battery.
        [uint32]$DcValue,

        # Power or overlay scheme: GUID, alias or name. Default: the active scheme.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('SchemeGuid')]
        [string]$Scheme = 'SCHEME_CURRENT',

        # Return the setting after the change.
        [switch]$PassThru
    )

    process {
        $writes = @(
            if ($PSBoundParameters.ContainsKey('AcValue')) {
                @{ Option = '/setacprofileindex'; Property = 'AcValue'; Value = $AcValue }
            }
            if ($PSBoundParameters.ContainsKey('DcValue')) {
                @{ Option = '/setdcprofileindex'; Property = 'DcValue'; Value = $DcValue }
            }
        )
        if (-not $writes.Count) {
            $exception = [System.ArgumentException]::new('Specify -AcValue, -DcValue or both.')
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'NoValueSpecified',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $null))
        }

        $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
        $profileGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $PpmProfile -Kind Profile
        $setGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Setting -Kind Setting
        $r = [PsPowerCfg.Safe]::GetSetting($schemeGuid, $script:ProcessorSubgroup, $setGuid)
        if ($r.Failed) {
            $exception = [System.ArgumentException]::new(
                "$Setting is not a processor setting on this computer. Profiles support only SUB_PROCESSOR.",
                $r.Error)
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'ProfileSettingNotSupported',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $Setting))
            return
        }
        foreach ($write in $writes) {
            $bad = Get-PowerValueProblem -Setting $r.Value -Value $write.Value
            if (-not $bad) { continue }
            $exception = [System.ArgumentOutOfRangeException]::new(
                $write.Property, $write.Value, "$($write.Property) $($write.Value) for '$($r.Value.Name)' $bad.")
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'PowerSettingValueOutOfRange',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $write.Value))
            return
        }

        Assert-IsAdmin -Cmdlet $PSCmdlet
        $what = @(foreach ($write in $writes) { "$($write.Property)=$($write.Value)" }) -join ', '
        $target = "$($r.Value.Name) ($setGuid) in profile $PpmProfile of scheme $schemeGuid"
        if (-not $PSCmdlet.ShouldProcess($target, "Set $what")) { return }
        foreach ($write in $writes) {
            $arguments = @($write.Option, "$schemeGuid", "$profileGuid", "$setGuid", "$($write.Value)")
            # The read below finds a failed write and explains it better than powercfg.exe,
            # which says only "Invalid Parameters".
            $write.Output = Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList $arguments -IgnoreExitCode
        }
        Update-ActivePowerScheme -Cmdlet $PSCmdlet

        $after = Get-PowerProfileSetting -Scheme $schemeGuid -PpmProfile $profileGuid -Setting $setGuid
        foreach ($write in $writes) {
            if ($after -and $after.($write.Property) -eq $write.Value) { continue }
            $exception = [System.InvalidOperationException]::new(
                "powercfg $($write.Option) did not set the value. It accepts profile values only for the " +
                'Balanced scheme, its copies and overlay schemes. ' + "$($write.Output)".Trim())
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'SetPowerProfileSettingFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidResult,
                    $setGuid))
            return
        }
        if ($PassThru) { $after }
    }
}
