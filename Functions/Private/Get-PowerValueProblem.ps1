function Get-PowerValueProblem {
    <#
    .SYNOPSIS
        Says why a value is not valid for a setting, or returns nothing when it is.
    .EXAMPLE
        Get-PowerValueProblem -Setting $setting -Value 999

        Returns 'must be between 0 and 100 %' for a percentage setting.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The setting the value is for.
        [Parameter(Mandatory = $true)]
        [PsPowerCfg.PowerSetting]$Setting,

        # The value to check.
        [Parameter(Mandatory = $true)]
        [uint32]$Value
    )

    if ($Setting.IsRange) {
        $belowMin = $null -ne $Setting.Minimum -and $Value -lt $Setting.Minimum
        $aboveMax = $null -ne $Setting.Maximum -and $Value -gt $Setting.Maximum
        if ($belowMin -or $aboveMax) {
            "must be between $($Setting.Minimum) and $($Setting.Maximum) $($Setting.Units)"
        }
    } elseif ($Setting.PossibleValues.Count -and $Value -ge $Setting.PossibleValues.Count) {
        $choices = foreach ($pv in $Setting.PossibleValues) { "$($pv.Index) ($($pv.Name))" }
        'must be one of: ' + ($choices -join ', ')
    }
}
