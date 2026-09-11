@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # These are console tools: Write-Host is how they talk to the person running them.
        'PSAvoidUsingWriteHost',
        # Private helpers inside dev scripts (Reset-Staging, ...); -WhatIf/-Confirm would be noise.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
