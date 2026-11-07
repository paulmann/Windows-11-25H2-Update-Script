<#
.SYNOPSIS
    Unit tests for the architecture detection of Upgrade-Win11-To-25H2.ps1.
.DESCRIPTION
    The script installs an operating-system update, so it is never executed here: its main block has
    no dot-source guard and would exit the host when it is not elevated. The suite extracts the
    Get-OSArchitecture function with the PowerShell parser, replaces Get-WmiObject with a stub and
    exercises the host strings Windows actually reports.
.NOTES
    Run with: Invoke-Pester -Path .\tests -Output Detailed
    Requires Pester 5.1+.
#>

BeforeAll {
    $script:ScriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Upgrade-Win11-To-25H2.ps1'
    if (-not (Test-Path -LiteralPath $script:ScriptPath)) {
        throw "Script not found: $script:ScriptPath"
    }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        $script:ScriptPath,
        [ref]$tokens,
        [ref]$parseErrors
    )

    # The script has no dot-source guard, so only the function under test is loaded.
    $functionAst = $ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq 'Get-OSArchitecture'
        }, $true) | Select-Object -First 1
    if (-not $functionAst) {
        throw 'Get-OSArchitecture is not defined in Upgrade-Win11-To-25H2.ps1'
    }
    . ([scriptblock]::Create($functionAst.Extent.Text))

    # A function wins over a cmdlet in command resolution, so this stub replaces Get-WmiObject.
    function Get-WmiObject {
        param($Class)
        if ($script:StubOsArchitecture -eq 'THROW') {
            throw 'WMI is unavailable'
        }
        [PSCustomObject]@{ OSArchitecture = $script:StubOsArchitecture }
    }

    $script:SavedProcessorArchitecture = $env:PROCESSOR_ARCHITECTURE
}

AfterAll {
    $env:PROCESSOR_ARCHITECTURE = $script:SavedProcessorArchitecture
}

Describe 'Upgrade-Win11-To-25H2.ps1 architecture detection' {
    BeforeEach {
        $script:StubOsArchitecture = '64-bit'
        $env:PROCESSOR_ARCHITECTURE = 'AMD64'
    }

    It 'parses without syntax errors' {
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $script:ScriptPath,
            [ref]$null,
            [ref]$parseErrors
        ) | Out-Null
        $parseErrors.Count | Should -Be 0
    }

    It 'maps the x64 host string to AMD64' {
        $script:StubOsArchitecture = '64-bit'
        Get-OSArchitecture | Should -Be 'AMD64'
    }

    It 'maps "ARM 64-bit Processor" (Snapdragon X) to ARM64' {
        # Regression: *64-bit* used to be tested before *ARM*, so this host was reported as AMD64.
        $script:StubOsArchitecture = 'ARM 64-bit Processor'
        Get-OSArchitecture | Should -Be 'ARM64'
    }

    It 'maps a bare ARM host string to ARM64' {
        $script:StubOsArchitecture = 'ARM64'
        Get-OSArchitecture | Should -Be 'ARM64'
    }

    It 'falls back to PROCESSOR_ARCHITECTURE when WMI reports an unknown string' {
        $script:StubOsArchitecture = '32-bit'
        $env:PROCESSOR_ARCHITECTURE = 'X86'
        Get-OSArchitecture | Should -Be 'X86'
    }

    It 'falls back to PROCESSOR_ARCHITECTURE when WMI is unavailable' {
        $script:StubOsArchitecture = 'THROW'
        $env:PROCESSOR_ARCHITECTURE = 'ARM64'
        Get-OSArchitecture | Should -Be 'ARM64'
    }
}
