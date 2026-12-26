function Get-PowerSetting {
    <#
    .SYNOPSIS
        Gets power settings and their AC/DC values. Equivalent to powercfg /query and /qh.
    .DESCRIPTION
        Reads settings directly from powrprof.dll: PowerEnumerate for subgroups and
        settings, PowerReadACValueIndex/PowerReadDCValueIndex for values,
        PowerReadValueMin/Max/Increment/UnitsSpecifier for range settings,
        PowerReadPossibleFriendlyName for index settings, PowerReadSettingAttributes
        for visibility and PowerSettingAccessCheck for Group Policy overrides.

        -Scheme, -Subgroup and -Setting take a GUID or a powercfg alias
        (SCHEME_CURRENT, SUB_SLEEP, STANDBYIDLE, ...). -Scheme also takes a scheme
        name. Hidden settings are skipped unless -IncludeHidden (like /qh).

        For an overlay scheme (OVERLAY_SCHEME_MAX, ...) only the settings that the overlay
        sets are returned, and a value it does not set is $null. This runs powercfg.exe,
        because the API returns defaults without saying so.
    .EXAMPLE
        Get-PowerSetting -Subgroup SUB_SLEEP

        Lists the visible sleep settings of the active scheme with their AC and DC values.
    .EXAMPLE
        Get-PowerSetting -Setting STANDBYIDLE | Select-Object -Property Name, AcValue, DcValue, Units

        Shows the sleep-after timeout of the active scheme, in seconds.
    .EXAMPLE
        Get-PowerScheme | Get-PowerSetting -Name '*lid*'

        Shows the lid settings of every scheme.
    .EXAMPLE
        Get-PowerSetting -IncludeHidden | Where-Object -Property AcPolicyManaged

        Settings that Group Policy currently overrides.
    .OUTPUTS
        PsPowerCfg.PowerSetting
    #>
    [CmdletBinding()]
    [OutputType([PsPowerCfg.PowerSetting])]
    param(
        # Scheme GUID, alias or name. Default: the active scheme. Accepts Guid from
        # Get-PowerScheme objects on the pipeline.
        [Parameter(Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('SchemeGuid', 'Guid')]
        [string]$Scheme = 'SCHEME_CURRENT',

        # Limit to one subgroup.
        [Parameter(Position = 1)]
        [string]$Subgroup,

        # Limit to one setting. The subgroup is found automatically when omitted.
        [Parameter(Position = 2)]
        [string]$Setting,

        # Filter by setting name or alias. Wildcards are supported.
        [SupportsWildcards()]
        [string[]]$Name,

        # Include settings with ATTRIBUTE_HIDE.
        [switch]$IncludeHidden
    )

    process {
        $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
        $subGuid = $null
        if ($Subgroup) {
            $subGuid = [Nullable[guid]](Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Subgroup -Kind Subgroup)
        }
        $setGuid = $null
        if ($Setting) {
            $setGuid = [Nullable[guid]](Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Setting -Kind Setting)
        }

        if ($null -ne $setGuid -and $null -eq $subGuid) {
            $r = [PsPowerCfg.Safe]::FindSubgroup($schemeGuid, $setGuid)
            if ($r.Failed) {
                $record = New-NativeErrorRecord -Result $r -ErrorId 'PowerSettingNotFound' -TargetObject $Setting
                $PSCmdlet.WriteError($record)
                return
            }
            $subGuid = $r.Value
            if ($null -eq $subGuid) {
                $exception = [System.Management.Automation.ItemNotFoundException]::new(
                    "Setting $Setting was not found in scheme $schemeGuid.")
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $exception,
                        'PowerSettingNotFound',
                        [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                        $Setting))
                return
            }
        }

        if ([PsPowerCfg.PowerApi]::IsOverlayScheme($schemeGuid)) {
            $overlayParams = @{
                Cmdlet        = $PSCmdlet
                Scheme        = $schemeGuid
                Subgroup      = $subGuid
                Setting       = $setGuid
                IncludeHidden = $IncludeHidden
            }
            $settings = @(Get-PowerOverlaySetting @overlayParams)
        } else {
            $r = [PsPowerCfg.Safe]::GetSettings($schemeGuid, $subGuid, $setGuid, $IncludeHidden.IsPresent)
            if ($r.Failed) {
                $errorId = 'GetPowerSettingFailed'
                $record = New-NativeErrorRecord -Result $r -ErrorId $errorId -TargetObject $schemeGuid
                $PSCmdlet.WriteError($record)
                return
            }
            foreach ($failure in $r.Value.Failures) {
                $failed = if ($null -ne $failure.Setting) { $failure.Setting } else { $failure.Subgroup }
                $failureParams = @{
                    Exception    = $failure.Error
                    ErrorId      = 'GetPowerSettingFailed'
                    TargetObject = $failed
                }
                $record = New-NativeErrorRecord @failureParams
                $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new(
                    "Could not read $failed in subgroup $($failure.Subgroup): $($failure.Error.Message)")
                $PSCmdlet.WriteError($record)
            }
            $settings = $r.Value.Settings
        }

        if (-not $Name) {
            $settings
            return
        }
        $ignoreCase = [System.Management.Automation.WildcardOptions]::IgnoreCase
        $patterns = foreach ($n in $Name) {
            [System.Management.Automation.WildcardPattern]::new($n, $ignoreCase)
        }
        foreach ($s in $settings) {
            foreach ($p in $patterns) {
                if ($p.IsMatch($s.Name) -or ($s.Alias -and $p.IsMatch($s.Alias))) { $s; break }
            }
        }
    }
}
