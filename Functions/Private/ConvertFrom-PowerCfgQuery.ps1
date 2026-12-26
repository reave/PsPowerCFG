function ConvertFrom-PowerCfgQuery {
    <#
    .SYNOPSIS
        Reads the settings and their AC and DC values from powercfg /q or /queryprofile output.
    .DESCRIPTION
        Uses only the indentation, the GUIDs and the hexadecimal values, so it does not
        depend on the display language. Two spaces: a subgroup or profile. Four spaces: a
        setting, then after its details the AC value and the DC value, in that order. A
        value line without a number means that the scheme does not set that value.
    .EXAMPLE
        ConvertFrom-PowerCfgQuery -Text (Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList '/q')

        Returns an object with Group, Setting, AcValue and DcValue for each setting.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Output of powercfg.exe.
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $guid = '([0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})'
    $group = $null
    $current = $null
    $valueCount = 0
    foreach ($line in ($Text -split '\r?\n')) {
        if ($line -match "^ {2}\S.*$guid") {
            $group = [guid]$Matches[1]
            $current = $null
        } elseif ($line -match "^ {4}\S.*$guid") {
            $current = [pscustomobject]@{
                Group   = $group
                Setting = [guid]$Matches[1]
                AcValue = $null
                DcValue = $null
            }
            $valueCount = 0
            $current
        } elseif ($current -and $line -match '^ {4}\S') {
            $valueCount++
            $value = $null
            if ($line -match '0x([0-9a-fA-F]{8})\s*$') { $value = [System.Convert]::ToUInt32($Matches[1], 16) }
            if ($valueCount -eq 1) { $current.AcValue = $value }
            if ($valueCount -eq 2) { $current.DcValue = $value }
        }
    }
}
