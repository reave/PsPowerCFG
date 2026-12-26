function Import-PowerScheme {
    <#
    .SYNOPSIS
        Imports a power scheme from a .pow file. Equivalent to powercfg /import.
    .DESCRIPTION
        Calls PowerImportPowerScheme. Requires an elevated session.
    .EXAMPLE
        Import-PowerScheme -Path C:\Temp\scheme.pow -NewName 'Imported'

        Imports the scheme under a new GUID, names it Imported, and returns it.
    .EXAMPLE
        Get-ChildItem -Path D:\Backup\*.pow | Import-PowerScheme -OriginalGuid

        Imports every backup under the GUID in its file name, so scripts that refer to
        that GUID keep working.
    .OUTPUTS
        PsPowerCfg.PowerScheme
    #>
    [CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Destination')]
    [OutputType([PsPowerCfg.PowerScheme])]
    param(
        # Path to a .pow file created by Export-PowerScheme or powercfg /export.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('FullName')]
        [string]$Path,

        # GUID for the imported scheme. A new GUID is generated when omitted.
        [Parameter(ParameterSetName = 'Destination')]
        [guid]$DestinationGuid,

        # Use the GUID at the end of the file name, as Restore-DefaultPowerScheme -All writes
        # its backups (<name>-<GUID>.pow).
        [Parameter(Mandatory = $true, ParameterSetName = 'Original')]
        [switch]$OriginalGuid,

        # Rename the imported scheme.
        [ValidateNotNullOrEmpty()]
        [string]$NewName
    )

    begin {
        Assert-IsAdmin -Cmdlet $PSCmdlet
    }

    process {
        $full = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not [System.IO.File]::Exists($full)) {
            $exception = [System.IO.FileNotFoundException]::new("Power scheme file not found: $full", $full)
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'PowerSchemeFileNotFound',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                    $full))
            return
        }
        $destination = $null
        if ($PSBoundParameters.ContainsKey('DestinationGuid')) { $destination = [Nullable[guid]]$DestinationGuid }
        if ($OriginalGuid) {
            $baseName = [System.IO.Path]::GetFileNameWithoutExtension($full)
            $parsed = [guid]::Empty
            $tail = $baseName.Substring([Math]::Max(0, $baseName.Length - 36))
            if (-not [guid]::TryParseExact($tail, 'D', [ref]$parsed)) {
                $exception = [System.ArgumentException]::new(
                    "The file name does not end with a scheme GUID: $full. Use -DestinationGuid instead.")
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $exception,
                        'NoGuidInFileName',
                        [System.Management.Automation.ErrorCategory]::InvalidArgument,
                        $full))
                return
            }
            $destination = [Nullable[guid]]$parsed
        }
        if (-not $PSCmdlet.ShouldProcess($full, 'Import power scheme')) { return }
        $name = if ($NewName) { $NewName } else { $null }
        $r = [PsPowerCfg.Safe]::ImportScheme($full, $destination, $name)
        if ($r.Failed) {
            $record = New-NativeErrorRecord -Result $r -ErrorId 'ImportPowerSchemeFailed' -TargetObject $full
            $PSCmdlet.WriteError($record)
            return
        }
        $r.Value
    }
}
