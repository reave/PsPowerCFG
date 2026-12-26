function Get-PowerOverlaySetting {
    <#
    .SYNOPSIS
        Body of Get-PowerSetting for overlay schemes: the settings an overlay sets, as
        powercfg /q reports them.
    .DESCRIPTION
        PowerReadACValueIndex succeeds for a value that the overlay does not set and
        returns a default, so the values come from powercfg.exe and everything else from
        powrprof.dll.
    .EXAMPLE
        Get-PowerOverlaySetting -Cmdlet $PSCmdlet -Scheme 'ded574b5-45a0-4f42-8737-46345c09c238'

        Returns the visible settings that OVERLAY_SCHEME_MAX sets.
    #>
    [CmdletBinding()]
    [OutputType([PsPowerCfg.PowerSetting])]
    param(
        # The caller's $PSCmdlet, so errors are attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        # Overlay scheme.
        [Parameter(Mandatory = $true)]
        [guid]$Scheme,

        # Limit to one subgroup.
        [Nullable[guid]]$Subgroup,

        # Limit to one setting. Needs Subgroup.
        [Nullable[guid]]$Setting,

        # Include settings with ATTRIBUTE_HIDE.
        [switch]$IncludeHidden
    )

    $arguments = @('/qh', "$Scheme")
    if ($null -ne $Subgroup) { $arguments += "$Subgroup" }
    if ($null -ne $Setting) { $arguments += "$Setting" }
    # powercfg.exe also fails when the overlay sets nothing.
    $text = Invoke-PowerCfg -Cmdlet $Cmdlet -ArgumentList $arguments -IgnoreExitCode
    foreach ($entry in ConvertFrom-PowerCfgQuery -Text $text) {
        if ($null -eq $entry.AcValue -and $null -eq $entry.DcValue) { continue }
        $r = [PsPowerCfg.Safe]::GetSetting($Scheme, $entry.Group, $entry.Setting)
        if ($r.Failed) {
            $errorId = 'GetPowerSettingFailed'
            $Cmdlet.WriteError((New-NativeErrorRecord -Result $r -ErrorId $errorId -TargetObject $entry.Setting))
            continue
        }
        if ($r.Value.IsHidden -and -not $IncludeHidden -and $null -eq $Setting) { continue }
        [PsPowerCfg.PowerApi]::WithValues($r.Value, $entry.AcValue, $entry.DcValue)
    }
}
