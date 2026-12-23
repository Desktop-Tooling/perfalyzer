#Requires -Version 7
<#
.SYNOPSIS
  Read a Perfalyzer MSI's tables without installing it (read-only; no Start menu or registry changes).

.EXAMPLE
  pwsh scripts\inspect-msi.ps1 dist\Perfalyzer-0.2.0-x64.msi
#>
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$MsiPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$msi = (Resolve-Path $MsiPath).Path
$q = [string][char]96

$installer = New-Object -ComObject WindowsInstaller.Installer
$db = $installer.GetType().InvokeMember("OpenDatabase", "InvokeMethod", $null, $installer, @($msi, 0))

function Read-Table([string]$sql) {
    $view = $db.GetType().InvokeMember("OpenView", "InvokeMethod", $null, $db, @($sql))
    $view.GetType().InvokeMember("Execute", "InvokeMethod", $null, $view, $null) | Out-Null
    $rows = [System.Collections.Generic.List[string]]::new()
    while ($true) {
        $rec = $view.GetType().InvokeMember("Fetch", "InvokeMethod", $null, $view, $null)
        if ($null -eq $rec) { break }
        $n = $rec.GetType().InvokeMember("FieldCount", "GetProperty", $null, $rec, $null)
        $vals = for ($i = 1; $i -le $n; $i++) { $rec.GetType().InvokeMember("StringData", "GetProperty", $null, $rec, @($i)) }
        $rows.Add(($vals -join " | "))
    }
    $view.GetType().InvokeMember("Close", "InvokeMethod", $null, $view, $null) | Out-Null
    return , $rows
}

function Q([string]$name) { return $q + $name + $q }

"== Property =="
foreach ($row in (Read-Table ("SELECT " + (Q 'Property') + ", " + (Q 'Value') + " FROM " + (Q 'Property')))) {
    if ($row -match '^(ProductName|ProductVersion|Manufacturer|ALLUSERS|MSIINSTALLPERUSER|UpgradeCode|ARPPRODUCTICON|ARPINSTALLLOCATION) ') { $row }
}
"== Directory =="
Read-Table ("SELECT " + (Q 'Directory') + ", " + (Q 'Directory_Parent') + ", " + (Q 'DefaultDir') + " FROM " + (Q 'Directory'))
"== Component =="
Read-Table ("SELECT " + (Q 'Component') + ", " + (Q 'Directory_') + ", " + (Q 'Attributes') + ", " + (Q 'KeyPath') + " FROM " + (Q 'Component'))
"== File =="
Read-Table ("SELECT " + (Q 'File') + ", " + (Q 'Component_') + ", " + (Q 'FileName') + ", " + (Q 'FileSize') + " FROM " + (Q 'File'))
"== Shortcut =="
Read-Table ("SELECT " + (Q 'Shortcut') + ", " + (Q 'Directory_') + ", " + (Q 'Name') + ", " + (Q 'Component_') + ", " + (Q 'Target') + ", " + (Q 'Arguments') + ", " + (Q 'Icon_') + ", " + (Q 'WkDir') + " FROM " + (Q 'Shortcut'))
"== Icon =="
Read-Table ("SELECT " + (Q 'Name') + " FROM " + (Q 'Icon'))
"== Registry =="
Read-Table ("SELECT " + (Q 'Registry') + ", " + (Q 'Root') + ", " + (Q 'Key') + ", " + (Q 'Name') + ", " + (Q 'Value') + ", " + (Q 'Component_') + " FROM " + (Q 'Registry'))
