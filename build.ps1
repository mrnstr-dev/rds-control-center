[CmdletBinding()]
param([switch]$Msi)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or -not [Environment]::Is64BitProcess) { throw 'Use 64-bit Windows PowerShell 5.1.' }
$source = Join-Path $PSScriptRoot 'RDSManager.ps1'
$icon = Join-Path $PSScriptRoot 'RDSManager.ico'
$dist = Join-Path $PSScriptRoot 'dist'
$exe = Join-Path $dist 'RDSManager.exe'
$msiFile = Join-Path $dist 'RDSControlCenter-5.0.1-RC2-x64.msi'
$tokens = $null; $errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if ($errors.Count -gt 0) { throw ($errors | Out-String) }
if (-not (Get-Module -ListAvailable ps2exe | Where-Object Version -eq ([version]'1.0.18'))) { throw 'Install ps2exe 1.0.18 explicitly before building.' }
Import-Module ps2exe -RequiredVersion 1.0.18 -Force -ErrorAction Stop
if ($Msi) {
    $wix = Get-Command wix.exe -ErrorAction SilentlyContinue
    if ($wix) { $wixPath = $wix.Source } else { $wixPath = Join-Path $env:USERPROFILE '.dotnet\tools\wix.exe' }
    if (-not (Test-Path -LiteralPath $wixPath -PathType Leaf)) { throw 'WiX CLI not found. See README.md.' }
    $wv = & $wixPath --version
    if ($LASTEXITCODE -ne 0 -or ([string]$wv) -notmatch '^5\.0\.2(?:[+\s-]|$)') { throw "Expected WiX 5.0.2, got $wv" }
}
[void](New-Item -ItemType Directory -Path $dist -Force)
if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
Invoke-ps2exe -InputFile $source -OutputFile $exe -IconFile $icon -NoConsole -STA -x64 -Title 'RDS & FSLogix Control Center v5.0-RC2' -Company 'IT Administration Tools' -Version '5.0.1.0' -ErrorAction Stop
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'EXE was not created.' }
# PE validation: AMD64, PE32+, Windows GUI.
$b = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($b,60)
if ([BitConverter]::ToUInt32($b,$pe) -ne 0x4550 -or [BitConverter]::ToUInt16($b,$pe+4) -ne 0x8664 -or [BitConverter]::ToUInt16($b,$pe+24) -ne 0x20b -or [BitConverter]::ToUInt16($b,$pe+24+68) -ne 2) { throw 'EXE is not x64 GUI.' }
Get-FileHash -LiteralPath $source,$exe -Algorithm SHA256
if ($Msi) {
    if (Test-Path -LiteralPath $msiFile) { Remove-Item -LiteralPath $msiFile -Force }
    Push-Location $PSScriptRoot
    try { & $wixPath build -arch x64 -o $msiFile (Join-Path $PSScriptRoot 'installer\Package.wxs'); if ($LASTEXITCODE -ne 0) { throw "WiX failed: $LASTEXITCODE" } } finally { Pop-Location }
    if (-not (Test-Path -LiteralPath $msiFile -PathType Leaf)) { throw 'MSI was not created.' }
    Get-FileHash -LiteralPath $msiFile -Algorithm SHA256
}
