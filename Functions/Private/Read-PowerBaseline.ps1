function Read-PowerBaseline {
    <#
    .SYNOPSIS
        Reads and checks a file written by Export-PowerBaseline.
    .EXAMPLE
        $settings = Read-PowerBaseline -Cmdlet $PSCmdlet -Path 'C:\Temp\baseline.json'

        Returns the settings in the file: SubgroupGuid, Guid, Name, Alias, AcValue and DcValue.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The caller's $PSCmdlet, so errors are attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        # Path of the baseline file.
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $full = $Cmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not [System.IO.File]::Exists($full)) {
        $exception = [System.IO.FileNotFoundException]::new("Power baseline not found: $full", $full)
        $Cmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                $exception,
                'PowerBaselineNotFound',
                [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                $full))
    }
    $result = $null
    $problem = $null
    try {
        $data = [System.IO.File]::ReadAllText($full) | ConvertFrom-Json -ErrorAction Stop
        # Strict mode: reading a property that the file does not have throws.
        if ($data.FormatVersion -ne 1) {
            $problem = "FormatVersion is $($data.FormatVersion), and this module reads version 1."
        } elseif (-not $data.Settings) {
            $problem = 'It has no settings.'
        } else {
            $result = foreach ($s in $data.Settings) {
                [pscustomobject]@{
                    SubgroupGuid = [guid]$s.SubgroupGuid
                    Guid         = [guid]$s.Guid
                    Name         = $s.Name
                    Alias        = $s.Alias
                    AcValue      = if ($null -ne $s.AcValue) { [uint32]$s.AcValue } else { $null }
                    DcValue      = if ($null -ne $s.DcValue) { [uint32]$s.DcValue } else { $null }
                }
            }
        }
    } catch {
        $problem = $_.Exception.Message
    }
    if ($problem) {
        $exception = [System.IO.InvalidDataException]::new("$full is not a power baseline: $problem")
        $Cmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                $exception,
                'InvalidPowerBaseline',
                [System.Management.Automation.ErrorCategory]::InvalidData,
                $full))
    }
    $result
}
