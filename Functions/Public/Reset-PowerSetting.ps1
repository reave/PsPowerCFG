function Reset-PowerSetting {
    <#
    .SYNOPSIS
        Puts a power setting back to its default AC and DC values.
    .DESCRIPTION
        The defaults come from PowerReadACDefaultIndex and PowerReadDCDefaultIndex, which
        return what Windows, or the driver that installed the setting, registered for the
        scheme. Get-PowerSetting shows them as AcDefaultValue and DcDefaultValue.

        Resets one setting at a time. Restore-DefaultPowerScheme resets a whole scheme.
        Not for overlay schemes, which have no value until one is set.
    .EXAMPLE
        Reset-PowerSetting -Setting STANDBYIDLE

        Puts the sleep timeout of the active scheme back to its default.
    .EXAMPLE
        Get-PowerSetting -Subgroup SUB_BUTTONS | Reset-PowerSetting -WhatIf

        Shows which lid and button settings differ from their defaults.
    .OUTPUTS
        None, or PsPowerCfg.PowerSetting with -PassThru.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'WhatIf/Confirm are forwarded to Set-PowerSetting, which calls ShouldProcess.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PsPowerCfg.PowerSetting])]
    param(
        # Setting GUID or alias.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Guid', 'SettingGuid')]
        [string]$Setting,

        # Subgroup GUID or alias. Found automatically when omitted.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('SubgroupGuid')]
        [string]$Subgroup,

        # Scheme GUID, alias or name. Default: the active scheme.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('SchemeGuid')]
        [string]$Scheme = 'SCHEME_CURRENT',

        # Return the setting after the reset.
        [switch]$PassThru
    )

    process {
        $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
        $query = @{ Scheme = $schemeGuid; Setting = $Setting }
        if ($Subgroup) { $query.Subgroup = $Subgroup }
        $current = $null
        if (-not [PsPowerCfg.PowerApi]::IsOverlayScheme($schemeGuid)) {
            $current = Get-PowerSetting @query
            if (-not $current) { return }
        }
        if (-not $current -or $null -eq $current.AcDefaultValue -or $null -eq $current.DcDefaultValue) {
            $exception = [System.InvalidOperationException]::new(
                "$Setting has no default value in scheme $schemeGuid.")
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'NoDefaultValue',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                    $Setting))
            return
        }
        if ($current.AcValue -eq $current.AcDefaultValue -and $current.DcValue -eq $current.DcDefaultValue) {
            Write-Verbose -Message "$($current.Name) already has its default values."
            if ($PassThru) { $current }
            return
        }
        $params = @{
            Scheme   = $schemeGuid
            Subgroup = $current.SubgroupGuid
            Setting  = $current.Guid
            AcValue  = $current.AcDefaultValue
            DcValue  = $current.DcDefaultValue
            Force    = $true
            PassThru = $PassThru
        }
        foreach ($name in 'WhatIf', 'Confirm') {
            if ($PSBoundParameters.ContainsKey($name)) { $params[$name] = $PSBoundParameters[$name] }
        }
        Set-PowerSetting @params
    }
}
