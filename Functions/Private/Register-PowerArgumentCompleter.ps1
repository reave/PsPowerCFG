function Register-PowerArgumentCompleter {
    <#
    .SYNOPSIS
        Registers tab completion for scheme, subgroup, setting and profile parameters.
    .DESCRIPTION
        Runs once while the module imports. Command names are listed instead of looked up,
        because Get-Command costs import time.
    .EXAMPLE
        Register-PowerArgumentCompleter

        After this, Set-PowerSetting -Setting STANDBY<Tab> completes to STANDBYIDLE.
    #>
    [CmdletBinding()]
    param()

    $settingCommands = @(
        'Get-PowerSetting', 'Set-PowerSetting', 'Reset-PowerSetting', 'Remove-PowerSetting',
        'Set-PowerSettingAttribute'
    )
    $profileCommands = 'Get-PowerProfileSetting', 'Set-PowerProfileSetting'

    $completeScheme = {
        param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
        $null = $commandName, $commandAst, $fakeBoundParameters
        # -Name takes only names; the scheme parameters also take aliases.
        $kinds = if ($parameterName -eq 'Name') { @() } else { 'Scheme', 'OverlayScheme' }
        Complete-PowerName -Word $wordToComplete -Kind $kinds -SchemeName
    }
    foreach ($parameter in 'Scheme', 'ReferenceScheme', 'DifferenceScheme') {
        $commands = switch ($parameter) {
            'Scheme' {
                'Get-PowerSetting', 'Set-PowerSetting', 'Reset-PowerSetting', 'Set-PowerTimeout',
                'Export-PowerBaseline', 'Import-PowerBaseline'
                $profileCommands
            }
            default { 'Compare-PowerScheme' }
        }
        Register-ArgumentCompleter -CommandName $commands -ParameterName $parameter -ScriptBlock $completeScheme
    }
    $nameParams = @{
        CommandName   = 'Get-PowerScheme', 'Set-ActivePowerScheme'
        ParameterName = 'Name'
        ScriptBlock   = $completeScheme
    }
    Register-ArgumentCompleter @nameParams

    Register-ArgumentCompleter -CommandName $settingCommands -ParameterName Subgroup -ScriptBlock {
        param($commandName, $parameterName, $wordToComplete)
        $null = $commandName, $parameterName
        Complete-PowerName -Word $wordToComplete -Kind Subgroup
    }
    Register-ArgumentCompleter -CommandName $settingCommands -ParameterName Setting -ScriptBlock {
        param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
        $null = $commandName, $parameterName, $commandAst
        Complete-PowerName -Word $wordToComplete -Kind Setting -Subgroup "$($fakeBoundParameters['Subgroup'])"
    }
    Register-ArgumentCompleter -CommandName $profileCommands -ParameterName Setting -ScriptBlock {
        param($commandName, $parameterName, $wordToComplete)
        $null = $commandName, $parameterName
        Complete-PowerName -Word $wordToComplete -Kind Setting -Subgroup SUB_PROCESSOR
    }
    Register-ArgumentCompleter -CommandName $profileCommands -ParameterName PpmProfile -ScriptBlock {
        param($commandName, $parameterName, $wordToComplete)
        $null = $commandName, $parameterName
        Complete-PowerName -Word $wordToComplete -Kind Profile
    }
}
