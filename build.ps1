$ErrorActionPreference = 'Stop'
$tokens = $null; $parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'RDSManager.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw ($parseErrors | Out-String) }
if (-not (Get-Module -ListAvailable -Name ps2exe)) { Install-Module -Name ps2exe -Scope CurrentUser -Force }
Invoke-ps2exe -InputFile (Join-Path $PSScriptRoot 'RDSManager.ps1') -OutputFile (Join-Path $PSScriptRoot 'RDSManager.exe') -IconFile (Join-Path $PSScriptRoot 'RDSManager.ico') -NoConsole -STA -Title 'RDS & FSLogix Control Center v5.0-dev' -Company 'IT Administration Tools' -Version '5.0.0.0'
