function Complete-PowerName {
    <#
    .SYNOPSIS
        Returns the tab completions for a partly typed alias or scheme name.
    .EXAMPLE
        Complete-PowerName -Word 'STANDBY' -Kind Setting -Subgroup 'SUB_SLEEP'

        Returns a completion result for STANDBYIDLE.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.CompletionResult])]
    param(
        # What is typed so far, possibly with an opening quote.
        [AllowEmptyString()]
        [string]$Word,

        # Alias kinds to offer.
        [AllowEmptyCollection()]
        [string[]]$Kind,

        # Offer only settings in this subgroup (GUID or alias). Ignored when it is not known.
        [string]$Subgroup,

        # Also offer the names of the installed schemes.
        [switch]$SchemeName
    )

    $typed = $Word.Trim("'", '"')
    $ignoreCase = [System.StringComparison]::OrdinalIgnoreCase
    $sub = if ($Subgroup) { [PsPowerCfg.Safe]::ResolveGuid($Subgroup).Value }

    foreach ($a in [PsPowerCfg.PowerApi]::GetAliases()) {
        if ($Kind -notcontains $a.Kind -or -not $a.Alias.StartsWith($typed, $ignoreCase)) { continue }
        if ($sub -and $a.SubgroupGuid -ne $sub) { continue }
        [System.Management.Automation.CompletionResult]::new($a.Alias, $a.Alias, 'ParameterValue', "$($a.Guid)")
    }
    if (-not $SchemeName) { return }
    foreach ($s in [PsPowerCfg.Safe]::GetSchemes().Value) {
        if (-not $s.Name -or -not $s.Name.StartsWith($typed, $ignoreCase)) { continue }
        $text = $s.Name
        if ($text -notmatch '^\w+$') {
            $text = "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent(
                $text) + "'"
        }
        [System.Management.Automation.CompletionResult]::new($text, $s.Name, 'ParameterValue', "$($s.Guid)")
    }
}
