function Import-PowerBaseline {
    <#
    .SYNOPSIS
        Applies the values in a baseline file to a scheme.
    .DESCRIPTION
        Compares the scheme with the file and writes only the settings that differ.
        Settings in the file that this computer does not have are skipped with one warning.
        Settings that are not in the file are left alone.

        A value out of range is an error for that setting, and the others are still written.
        -Force tries to write it anyway, but Windows itself refuses some values.
    .EXAMPLE
        Import-PowerBaseline -Path .\baseline.json -WhatIf

        Shows what would change in the active scheme.
    .EXAMPLE
        Import-PowerBaseline -Path .\baseline.json -PassThru

        Corrects the drift in the active scheme and returns the settings it changed.
    .OUTPUTS
        None, or PsPowerCfg.PowerSetting with -PassThru.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'WhatIf/Confirm are forwarded to Set-PowerSetting, which calls ShouldProcess.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PsPowerCfg.PowerSetting])]
    param(
        # A file written by Export-PowerBaseline.
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Path,

        # Scheme to change: GUID, alias or name. Default: the active scheme.
        [string]$Scheme = 'SCHEME_CURRENT',

        # Also write values that are out of range or not in the list of possible values.
        [switch]$Force,

        # Return the settings that were changed.
        [switch]$PassThru
    )

    # Checks the file here, so a bad one is an error of this command.
    $null = Read-PowerBaseline -Cmdlet $PSCmdlet -Path $Path
    $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
    $common = @{ Scheme = $schemeGuid; Force = $Force; PassThru = $PassThru }
    foreach ($name in 'WhatIf', 'Confirm') {
        if ($PSBoundParameters.ContainsKey($name)) { $common[$name] = $PSBoundParameters[$name] }
    }
    $missing = 0
    foreach ($d in @(Compare-PowerScheme -BaselinePath $Path -DifferenceScheme $schemeGuid)) {
        if ($d.Status -eq 'MissingInReference') { continue }
        $isOverlay = [PsPowerCfg.PowerApi]::IsOverlayScheme($schemeGuid)
        # An overlay leaves out what it does not set, so there "missing" can be written.
        if ($d.Status -eq 'MissingInDifference' -and -not $isOverlay) { $missing++; continue }
        $values = @{}
        if ($null -ne $d.ReferenceAcValue) { $values.AcValue = $d.ReferenceAcValue }
        if ($null -ne $d.ReferenceDcValue) { $values.DcValue = $d.ReferenceDcValue }
        if (-not $values.Count) { continue }
        # An error in one setting must not keep the others from being corrected.
        try {
            Set-PowerSetting -Subgroup $d.SubgroupGuid -Setting $d.Guid @values @common
        } catch {
            $PSCmdlet.WriteError($_)
        }
    }
    if ($missing) {
        Write-Warning -Message ("$missing setting(s) in $Path do not exist on this computer and were skipped. " +
            'Compare-PowerScheme lists them as MissingInDifference.')
    }
}
