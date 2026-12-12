<#
vm-turbo.ps1 - tune a macOS VMware Workstation VM and its Windows host for speed,
sized to the host's own CPU and RAM. Run in an elevated PowerShell with the VM powered off.

  .\vm-turbo.ps1 -DryRun              show what would change; changes nothing, no admin needed
  .\vm-turbo.ps1                      apply (backs everything up first)
  .\vm-turbo.ps1 -NoNvme              apply, but keep the system disk on SATA
  .\vm-turbo.ps1 -RemoveStaleVmem     also delete the *.vmem memory files left in the VM folder
  .\vm-turbo.ps1 -Restore             put back the .vmx, VMware config.ini, Defender and power plan
  -VmxPath C:\path\macos.vmx          pick the VM explicitly (default: the macOS VM in VMware's list)

What it changes
  VM (.vmx):  vCPUs = physical cores - 2 (2..8) in one socket; memsize never lowered, raised to
              half of host RAM if that is more (capped at host RAM - 4 GB and 16 GB); no .vmem file
              (mainMem.useNamedFile); no memory trimming or page sharing; system disk SATA -> NVMe.
  Host:       Defender skips the VM folder and vmware-vmx.exe; High performance power plan;
              VMware keeps VM memory in RAM (prefvmx.minVmMemPct = 100).
Not touched: network card (OC4VM uses e1000e on purpose), sound, 3D settings.
#>
[CmdletBinding()]
param(
    [string]$VmxPath,
    [switch]$DryRun,
    [switch]$Restore,
    [switch]$NoNvme,
    [switch]$RemoveStaleVmem
)
$ErrorActionPreference = 'Stop'
$HighPerf = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$VmwareIni = Join-Path $env:ProgramData 'VMware\VMware Workstation\config.ini'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Say($msg) { Write-Host $msg }
function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')
}

# ---------------------------------------------------------------- find the macOS VM
function Find-MacVmx {
    $files = @(Join-Path $env:APPDATA 'VMware\preferences.ini'), (Join-Path $env:APPDATA 'VMware\inventory.vmls')
    $cands = foreach ($f in $files) {
        if (Test-Path $f) {
            Select-String -Path $f -Pattern '"([^"]+\.vmx)"' -AllMatches |
                ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value }
        }
    }
    foreach ($c in ($cands | Select-Object -Unique)) {
        if ((Test-Path $c) -and ((Get-Content $c -Raw) -match '(?m)^guestOS\s*=\s*"darwin')) { return $c }
    }
    return $null
}

if (-not $VmxPath) { $VmxPath = Find-MacVmx }
if (-not $VmxPath -or -not (Test-Path $VmxPath)) { throw "macOS .vmx not found; pass -VmxPath" }
$VmxPath = (Resolve-Path $VmxPath).Path
$VmDir = Split-Path $VmxPath
$BackupDir = Join-Path $VmDir 'vm-turbo-backup'
$StateFile = Join-Path $BackupDir 'state.json'
Say "VM: $VmxPath"

# ---------------------------------------------------------------- is the VM running?
function Test-VmRunning {
    $vmrun = @("${env:ProgramFiles(x86)}\VMware\VMware Workstation\vmrun.exe",
               "$env:ProgramFiles\VMware\VMware Workstation\vmrun.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($vmrun) {
        $list = & $vmrun list 2>$null
        return [bool]($list | Where-Object { $_.Trim() -ieq $VmxPath })
    }
    # fallback: the .vmx lock folder exists only while the VM runs (stale ones are rare)
    return (Test-Path "$VmxPath.lck")
}

# ---------------------------------------------------------------- .vmx helpers
function Read-Lines($path) {
    $l = New-Object 'System.Collections.Generic.List[string]'
    if (Test-Path -LiteralPath $path) { $l.AddRange([string[]](Get-Content -LiteralPath $path)) }
    return ,$l
}
function Read-Vmx { return ,(Read-Lines $VmxPath) }
function Get-VmxValue($lines, $key) {
    $l = $lines | Where-Object { $_ -match "^\s*$([regex]::Escape($key))\s*=" } | Select-Object -First 1
    if ($l -and $l -match '=\s*"?([^"#]*)"?') { return $Matches[1].Trim() }
    return $null
}
function Set-VmxValue($lines, $key, $value) {
    $rx = "^\s*$([regex]::Escape($key))\s*="
    $new = "$key = `"$value`""
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $rx) { $lines[$i] = $new; return } }
    $lines.Add($new)
}
function Remove-VmxKey($lines, $keyPrefix) {
    $rx = "^\s*$([regex]::Escape($keyPrefix))"
    for ($i = $lines.Count - 1; $i -ge 0; $i--) { if ($lines[$i] -match $rx) { $lines.RemoveAt($i) } }
}
function Set-IniValue($path, $key, $value) {
    $lines = Read-Lines $path
    Set-VmxValue $lines $key $value
    [IO.File]::WriteAllLines($path, $lines, $Utf8NoBom)
}

# ---------------------------------------------------------------- restore
if ($Restore) {
    if (-not (Test-Admin)) { throw "Run -Restore from an elevated PowerShell" }
    if (-not (Test-Path $StateFile)) { throw "No backup found in $BackupDir" }
    if (Test-VmRunning) { throw "The VM is running. Shut macOS down first." }
    $st = Get-Content $StateFile -Raw | ConvertFrom-Json
    Copy-Item (Join-Path $BackupDir 'vm.vmx') $VmxPath -Force
    Say "restored .vmx"
    if ($st.IniExisted) { Copy-Item (Join-Path $BackupDir 'config.ini') $VmwareIni -Force; Say "restored VMware config.ini" }
    elseif (Test-Path $VmwareIni) {
        $l = Read-Lines $VmwareIni
        Remove-VmxKey $l 'prefvmx.minVmMemPct'; [IO.File]::WriteAllLines($VmwareIni, $l, $Utf8NoBom)
    }
    foreach ($p in @($st.AddedExclusionPaths))     { if ($p) { Remove-MpPreference -ExclusionPath $p;    Say "Defender: removed exclusion $p" } }
    foreach ($p in @($st.AddedExclusionProcesses)) { if ($p) { Remove-MpPreference -ExclusionProcess $p; Say "Defender: removed exclusion $p" } }
    if ($st.PowerScheme) { powercfg /setactive $st.PowerScheme | Out-Null; Say "power plan restored ($($st.PowerScheme))" }
    Remove-Item $BackupDir -Recurse -Force
    Say "Restore done."
    return
}

# ---------------------------------------------------------------- plan from host resources
$cpu = Get-CimInstance Win32_Processor
$cores = ($cpu | Measure-Object NumberOfCores -Sum).Sum
$threads = ($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum
$hostMB = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
$lines = Read-Vmx

$vcpu = [math]::Max(2, [math]::Min($cores - 2, 8))
$curMem = [int](Get-VmxValue $lines 'memsize')
$halfMB = [int]([math]::Floor($hostMB / 2 / 1024) * 1024)
$capMB = [int]([math]::Floor(($hostMB - 4096) / 1024) * 1024)
# never lower the current size; raise it to half of host RAM, at most host RAM - 4 GB and 16 GB
$mem = [math]::Max($curMem, [math]::Min([math]::Min($halfMB, $capMB), 16384))
$sataDisk = Get-VmxValue $lines 'sata0:0.fileName'
$doNvme = (-not $NoNvme) -and $sataDisk -and -not (Get-VmxValue $lines 'nvme0:0.fileName')

Say "host: $($cpu[0].Name.Trim()), $cores cores / $threads threads, $([math]::Round($hostMB/1024,1)) GB RAM"
Say ("VM now: {0} vCPU, {1} MB RAM, disk on {2}" -f (Get-VmxValue $lines 'numvcpus'), $curMem, $(if ($sataDisk) { 'SATA' } else { 'NVMe/other' }))
Say "plan:"
Say "  numvcpus = $vcpu (one socket)"
Say "  memsize  = $mem MB"
Say "  mainMem.useNamedFile = FALSE, MemTrimRate = 0, sched.mem.pshare.enable = FALSE"
if ($doNvme) { Say "  system disk $sataDisk : SATA -> NVMe" }
Say "  Defender exclusions: $VmDir and vmware-vmx.exe"
Say "  power plan: High performance"
Say "  VMware config.ini: prefvmx.minVmMemPct = 100"
$stale = Get-ChildItem -LiteralPath $VmDir -Filter *.vmem -File -ErrorAction SilentlyContinue
if ($stale) {
    $gb = [math]::Round((($stale | Measure-Object Length -Sum).Sum) / 1GB, 1)
    Say "  .vmem files in the VM folder: $($stale.Count), $gb GB $(if ($RemoveStaleVmem) { '-> delete' } else { '(kept; -RemoveStaleVmem deletes them)' })"
}
if ($DryRun) { Say "Dry run: nothing changed."; return }

if (-not (Test-Admin)) { throw "Run from an elevated PowerShell (Run as administrator)" }
if (Test-VmRunning) { throw "The VM is running. Shut macOS down first (Apple menu -> Shut Down), then run again." }

# ---------------------------------------------------------------- backup (the first one is kept)
New-Item -ItemType Directory -Force $BackupDir | Out-Null
if (-not (Test-Path $StateFile)) {
    Copy-Item $VmxPath (Join-Path $BackupDir 'vm.vmx')
    $iniExisted = Test-Path $VmwareIni
    if ($iniExisted) { Copy-Item $VmwareIni (Join-Path $BackupDir 'config.ini') }
    $scheme = ((powercfg /getactivescheme) -replace '.*GUID:\s*([0-9a-f-]+).*', '$1').Trim()
    $mp = Get-MpPreference
    $st = [ordered]@{
        Date = (Get-Date).ToString('s'); IniExisted = $iniExisted; PowerScheme = $scheme
        AddedExclusionPaths = @(); AddedExclusionProcesses = @()
        HadPathExclusion = [bool]($mp.ExclusionPath -contains $VmDir)
        HadProcExclusion = [bool]($mp.ExclusionProcess -contains 'vmware-vmx.exe')
    }
    $st | ConvertTo-Json | Set-Content -Encoding ascii $StateFile
    Say "backup: $BackupDir"
} else {
    Say "backup already exists in $BackupDir, keeping the original"
}
$st = Get-Content $StateFile -Raw | ConvertFrom-Json

# ---------------------------------------------------------------- .vmx
Set-VmxValue $lines 'numvcpus' $vcpu
Set-VmxValue $lines 'cpuid.coresPerSocket' $vcpu
Remove-VmxKey $lines 'numa.autosize.cookie'
Remove-VmxKey $lines 'numa.autosize.vcpu.maxPerVirtualNode'
Set-VmxValue $lines 'memsize' $mem
Set-VmxValue $lines 'mainMem.useNamedFile' 'FALSE'
Set-VmxValue $lines 'MemTrimRate' '0'
Set-VmxValue $lines 'sched.mem.pshare.enable' 'FALSE'
if ($doNvme) {
    Remove-VmxKey $lines 'sata0:0.'
    Set-VmxValue $lines 'nvme0.present' 'TRUE'
    Set-VmxValue $lines 'nvme0:0.fileName' $sataDisk
    Set-VmxValue $lines 'nvme0:0.present' 'TRUE'
}
[IO.File]::WriteAllLines($VmxPath, $lines, $Utf8NoBom)
Say ".vmx updated"

# ---------------------------------------------------------------- host
if (-not $st.HadPathExclusion -and -not (@($st.AddedExclusionPaths) -contains $VmDir)) {
    Add-MpPreference -ExclusionPath $VmDir; $st.AddedExclusionPaths = @($st.AddedExclusionPaths) + $VmDir
}
if (-not $st.HadProcExclusion -and -not (@($st.AddedExclusionProcesses) -contains 'vmware-vmx.exe')) {
    Add-MpPreference -ExclusionProcess 'vmware-vmx.exe'; $st.AddedExclusionProcesses = @($st.AddedExclusionProcesses) + 'vmware-vmx.exe'
}
$st | ConvertTo-Json | Set-Content -Encoding ascii $StateFile
Say "Defender: VM folder and vmware-vmx.exe excluded from scanning"

if ((powercfg /list) -match $HighPerf) { powercfg /setactive $HighPerf | Out-Null }
else { $g = ((powercfg /duplicatescheme SCHEME_MIN) -replace '.*GUID:\s*([0-9a-f-]+).*', '$1').Trim(); powercfg /setactive $g | Out-Null }
Say "power plan: High performance"

New-Item -ItemType Directory -Force (Split-Path $VmwareIni) | Out-Null
Set-IniValue $VmwareIni 'prefvmx.minVmMemPct' '100'
Say "VMware config.ini: prefvmx.minVmMemPct = 100"

if ($RemoveStaleVmem -and $stale) {
    $stale | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Say "deleted $($_.Name)" }
    Get-ChildItem -LiteralPath $VmDir -Filter *.vmem.lck -Directory | Remove-Item -Recurse -Force
}

Say ""
Say "Done. Start the VM. If macOS does not boot after the disk move: .\vm-turbo.ps1 -Restore"
