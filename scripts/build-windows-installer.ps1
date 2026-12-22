#Requires -Version 7
<#
.SYNOPSIS
  Build the Perfalyzer Windows installer (per-user MSI) with the D + DUI/Dew GUI,
  the CLI, vello_bridge.dll, and a Start menu shortcut to perfalyzer-gui.exe.

.DESCRIPTION
  1. Compiles assets\windows\perfalyzer-gui.rc (icon + version info) with the Windows SDK rc.exe.
  2. Builds the CLI (dub -c application) and the GUI (dub -c windowed), release, ldc2.
  3. Stages the files into dist\stage-msi.
  4. Builds dist\Perfalyzer-<version>-x64.msi with WiX.

  This script never installs anything and never touches the Start menu or registry.

.PARAMETER SkipBuild
  Reuse the executables already in bin\.

.PARAMETER VelloBridgeDir
  Folder that holds vello_bridge.lib / vello_bridge.dll.
#>
[CmdletBinding()]
param(
    [string]$Version = "0.2.0",
    [switch]$SkipBuild,
    [string]$VelloBridgeDir = $(if ($env:VELLO_BRIDGE_DIR) { $env:VELLO_BRIDGE_DIR } else { "Z:\code\github.com\dlang-supplemental\vello-d\vello_bridge\target\release" })
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path "$PSScriptRoot\..").Path
$stageDir = Join-Path $repoRoot "dist\stage-msi"
$msiOut   = Join-Path $repoRoot "dist\Perfalyzer-$Version-x64.msi"
$icon     = Join-Path $repoRoot "assets\perfalyzer.ico"

function Find-Rc {
    $kits = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
    $rc = Get-ChildItem $kits -Recurse -Filter rc.exe -ErrorAction SilentlyContinue |
        Where-Object FullName -match '\\x64\\' | Sort-Object FullName -Descending | Select-Object -First 1
    if ($rc) { return $rc.FullName }
    $llvm = Get-Command llvm-rc -ErrorAction SilentlyContinue
    if ($llvm) { return $llvm.Source }
    throw "No resource compiler found (rc.exe from the Windows SDK, or llvm-rc)."
}

Push-Location $repoRoot
try {
    $rcExe = Find-Rc
    $res = Join-Path $repoRoot "assets\windows\perfalyzer-gui.res"
    & $rcExe /nologo /fo $res (Join-Path $repoRoot "assets\windows\perfalyzer-gui.rc")
    if ($LASTEXITCODE -ne 0) { throw "rc.exe failed with exit code $LASTEXITCODE" }

    if (-not $SkipBuild) {
        $env:VELLO_BRIDGE_DIR = $VelloBridgeDir
        & dub build -c application --compiler=ldc2 --build=release
        if ($LASTEXITCODE -ne 0) { throw "CLI build failed with exit code $LASTEXITCODE" }
        & dub build -c windowed --compiler=ldc2 --build=release
        if ($LASTEXITCODE -ne 0) { throw "GUI build failed with exit code $LASTEXITCODE" }
    }

    $gui = Join-Path $repoRoot "bin\perfalyzer-gui.exe"
    $cli = Join-Path $repoRoot "bin\perfalyzer.exe"
    $dll = Join-Path $VelloBridgeDir "vello_bridge.dll"
    foreach ($f in $gui, $cli, $dll, $icon, (Join-Path $repoRoot "LICENSE")) {
        if (-not (Test-Path $f)) { throw "Missing required artifact: $f" }
    }

    if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir }
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
    Copy-Item $gui, $cli, $dll, (Join-Path $repoRoot "LICENSE") -Destination $stageDir -Force

    # The dub windowed build already links perfalyzer-gui.res. Stamp again with rcedit when it
    # is available, so a GUI built before the resource existed still gets the icon.
    $rcedit = Join-Path $env:LOCALAPPDATA "AgentWorkspace\utilities\rcedit\rcedit-x64.exe"
    if (Test-Path $rcedit) {
        & $rcedit (Join-Path $stageDir "perfalyzer-gui.exe") --set-icon $icon
        if ($LASTEXITCODE -ne 0) { throw "rcedit failed with exit code $LASTEXITCODE" }
    }

    $wxs = Join-Path $repoRoot "packaging\wix\Perfalyzer.wxs"
    & wix build $wxs -arch x64 -d "StageDir=$stageDir" -d "IconFile=$icon" -d "ProductVersion=$Version" -o $msiOut
    if ($LASTEXITCODE -ne 0) { throw "wix build failed with exit code $LASTEXITCODE" }

    Write-Host "Built MSI: $msiOut"
}
finally {
    Pop-Location
}
