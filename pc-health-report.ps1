param(
    [string]$OutputPath = ""
)

$ErrorActionPreference = "SilentlyContinue"

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $PSScriptRoot "pc-health-report.html"
}

function HtmlEscape {
    param([object]$Value)
    if ($null -eq $Value) { return "" }
    return [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function New-Check {
    param(
        [string]$Area,
        [string]$Name,
        [string]$Current,
        [string]$Target,
        [string]$Delta,
        [ValidateSet("Good","Needs Improvement","Bad","Unknown")]
        [string]$Status,
        [string]$Fix,
        [int]$Weight = 1
    )

    [pscustomobject]@{
        Area = $Area
        Name = $Name
        Current = $Current
        Target = $Target
        Delta = $Delta
        Status = $Status
        Fix = $Fix
        Weight = $Weight
    }
}

function Format-Bytes {
    param([double]$Bytes)
    if ($Bytes -ge 1TB) { return ("{0:N1} TB" -f ($Bytes / 1TB)) }
    if ($Bytes -ge 1GB) { return ("{0:N1} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MB" -f ($Bytes / 1MB)) }
    return ("{0:N0} bytes" -f $Bytes)
}

function Get-StatusClass {
    param([string]$Status)
    switch ($Status) {
        "Good" { "good" }
        "Needs Improvement" { "warn" }
        "Bad" { "bad" }
        default { "unknown" }
    }
}

$checks = New-Object System.Collections.Generic.List[object]
$now = Get-Date

$os = Get-CimInstance Win32_OperatingSystem
$computer = Get-CimInstance Win32_ComputerSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$logicalDisks = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"
$systemDrive = $logicalDisks | Where-Object { $_.DeviceID -eq $env:SystemDrive }
$physicalDisk = Get-PhysicalDisk | Select-Object -First 1

$totalRam = [double]$computer.TotalPhysicalMemory
$freeRam = [double]$os.FreePhysicalMemory * 1KB
$freeRamPercent = if ($totalRam -gt 0) { [math]::Round(($freeRam / $totalRam) * 100, 1) } else { 0 }
$ramGb = [math]::Round($totalRam / 1GB, 1)
$freeRamGb = [math]::Round($freeRam / 1GB, 1)

if ($ramGb -ge 15.5) {
    $checks.Add((New-Check "Hardware" "Installed memory" "$ramGb GB installed" "16 GB ideal, 8 GB minimum" "Meets ideal target" "Good" "No RAM upgrade needed for normal use." 2))
} elseif ($ramGb -ge 7.5) {
    $checks.Add((New-Check "Hardware" "Installed memory" "$ramGb GB installed" "16 GB ideal, 8 GB minimum" ("{0:N1} GB below ideal" -f (16 - $ramGb)) "Needs Improvement" "8 GB is usable, but 16 GB would help multitasking and modern apps." 2))
} else {
    $checks.Add((New-Check "Hardware" "Installed memory" "$ramGb GB installed" "8 GB minimum" ("{0:N1} GB below minimum" -f (8 - $ramGb)) "Bad" "Upgrade RAM before doing heavier automation or browser-based work." 3))
}

if ($freeRamPercent -ge 25) {
    $checks.Add((New-Check "Performance" "Available memory now" "$freeRamGb GB free ($freeRamPercent%)" "At least 25% free" "On target" "Good" "Memory pressure is not currently a problem." 2))
} elseif ($freeRamPercent -ge 15) {
    $checks.Add((New-Check "Performance" "Available memory now" "$freeRamGb GB free ($freeRamPercent%)" "At least 25% free" ("{0:N1}% below target" -f (25 - $freeRamPercent)) "Needs Improvement" "Close unused apps before opening heavy tools like Codex." 2))
} else {
    $checks.Add((New-Check "Performance" "Available memory now" "$freeRamGb GB free ($freeRamPercent%)" "At least 15% free" ("{0:N1}% below minimum" -f (15 - $freeRamPercent)) "Bad" "Restart or close apps; consider more RAM if this happens often." 3))
}

$logicalProcessors = [int]$cpu.NumberOfLogicalProcessors
$cores = [int]$cpu.NumberOfCores
if ($cores -ge 4) {
    $checks.Add((New-Check "Hardware" "Processor capacity" "$($cpu.Name) ($cores cores / $logicalProcessors threads)" "4+ cores preferred" "On target" "Good" "CPU is adequate for general automation." 2))
} elseif ($logicalProcessors -ge 4) {
    $checks.Add((New-Check "Hardware" "Processor capacity" "$($cpu.Name) ($cores cores / $logicalProcessors threads)" "4+ physical cores preferred" "Below modern comfort target" "Needs Improvement" "Keep background apps low; CPU upgrades may not be practical on this platform." 2))
} else {
    $checks.Add((New-Check "Hardware" "Processor capacity" "$($cpu.Name) ($cores cores / $logicalProcessors threads)" "4+ threads minimum" "Below minimum" "Bad" "Use lighter tools or upgrade the machine for modern workloads." 3))
}

if ($physicalDisk) {
    $mediaType = [string]$physicalDisk.MediaType
    $health = [string]$physicalDisk.HealthStatus
    if ($mediaType -eq "SSD") {
        $checks.Add((New-Check "Storage" "System drive media" "$($physicalDisk.FriendlyName) ($mediaType)" "SSD" "On target" "Good" "Storage type is good." 3))
    } elseif ($mediaType -eq "HDD") {
        $checks.Add((New-Check "Storage" "System drive media" "$($physicalDisk.FriendlyName) ($mediaType)" "SSD" "One storage generation behind target" "Needs Improvement" "Upgrade Windows drive to a SATA SSD for the biggest speed improvement." 3))
    } else {
        $checks.Add((New-Check "Storage" "System drive media" "$($physicalDisk.FriendlyName) ($mediaType)" "SSD preferred" "Cannot fully classify" "Unknown" "If this is an HDD, an SSD upgrade will help a lot." 2))
    }

    if ($health -eq "Healthy") {
        $checks.Add((New-Check "Storage" "Drive health" $health "Healthy" "On target" "Good" "No drive health issue reported by Windows." 3))
    } else {
        $checks.Add((New-Check "Storage" "Drive health" $health "Healthy" "Not healthy" "Bad" "Back up important files and replace the drive if health does not return to healthy." 3))
    }
}

if ($systemDrive) {
    $freePercent = [math]::Round(($systemDrive.FreeSpace / $systemDrive.Size) * 100, 1)
    $freeText = "$(Format-Bytes $systemDrive.FreeSpace) free of $(Format-Bytes $systemDrive.Size) ($freePercent%)"
    if ($freePercent -ge 20) {
        $checks.Add((New-Check "Storage" "System drive free space" $freeText "20%+ free" "On target" "Good" "No cleanup needed for space." 2))
    } elseif ($freePercent -ge 10) {
        $checks.Add((New-Check "Storage" "System drive free space" $freeText "20%+ free" ("{0:N1}% below target" -f (20 - $freePercent)) "Needs Improvement" "Remove large unused files and empty downloads/temp folders." 2))
    } else {
        $checks.Add((New-Check "Storage" "System drive free space" $freeText "10% minimum" ("{0:N1}% below minimum" -f (10 - $freePercent)) "Bad" "Free disk space soon; Windows and updates can slow down badly below 10%." 3))
    }
}

$powerSchemeText = (powercfg /GETACTIVESCHEME) -join " "
if ($powerSchemeText -match "High performance") {
    $checks.Add((New-Check "Performance" "Power plan" "High performance" "High performance" "On target" "Good" "Keep this plan if the PC stays plugged in." 2))
} elseif ($powerSchemeText -match "Balanced") {
    $checks.Add((New-Check "Performance" "Power plan" "Balanced" "High performance for desktops" "One plan below target" "Needs Improvement" "Switch to High performance when responsiveness matters." 2))
} else {
    $checks.Add((New-Check "Performance" "Power plan" $powerSchemeText "High performance for desktops" "Unknown plan" "Unknown" "Review power settings if the PC feels sluggish." 1))
}

$pageFile = Get-CimInstance Win32_PageFileUsage | Select-Object -First 1
if ($pageFile) {
    $usagePercent = if ($pageFile.AllocatedBaseSize -gt 0) { [math]::Round(($pageFile.CurrentUsage / $pageFile.AllocatedBaseSize) * 100, 1) } else { 0 }
    if ($usagePercent -lt 20) {
        $checks.Add((New-Check "Performance" "Pagefile pressure" "$($pageFile.CurrentUsage) MB used of $($pageFile.AllocatedBaseSize) MB ($usagePercent%)" "Below 20%" "On target" "Good" "Pagefile usage is low." 2))
    } elseif ($usagePercent -lt 50) {
        $checks.Add((New-Check "Performance" "Pagefile pressure" "$($pageFile.CurrentUsage) MB used of $($pageFile.AllocatedBaseSize) MB ($usagePercent%)" "Below 20%" ("{0:N1}% above target" -f ($usagePercent - 20)) "Needs Improvement" "Close memory-heavy apps; more RAM may help if this repeats." 2))
    } else {
        $checks.Add((New-Check "Performance" "Pagefile pressure" "$($pageFile.CurrentUsage) MB used of $($pageFile.AllocatedBaseSize) MB ($usagePercent%)" "Below 50%" ("{0:N1}% above warning limit" -f ($usagePercent - 50)) "Bad" "High pagefile usage means RAM pressure; restart/close apps or upgrade RAM." 3))
    }
}

$mp = Get-MpComputerStatus
if ($mp) {
    if ($mp.RealTimeProtectionEnabled -and $mp.AntivirusEnabled) {
        $checks.Add((New-Check "Security" "Defender real-time protection" "Enabled" "Enabled" "On target" "Good" "Keep antivirus enabled." 3))
    } else {
        $checks.Add((New-Check "Security" "Defender real-time protection" "Disabled" "Enabled" "Below target" "Bad" "Turn Microsoft Defender real-time protection back on." 3))
    }

    $sigAge = ($now - $mp.AntivirusSignatureLastUpdated).TotalDays
    if ($sigAge -le 2) {
        $checks.Add((New-Check "Security" "Defender intelligence age" "$([math]::Round($sigAge,1)) days old" "2 days or newer" "On target" "Good" "No action needed." 2))
    } else {
        $checks.Add((New-Check "Security" "Defender intelligence age" "$([math]::Round($sigAge,1)) days old" "2 days or newer" "$([math]::Round($sigAge - 2,1)) days older than target" "Needs Improvement" "Run Windows Update or Defender intelligence update." 2))
    }
}

$pendingReboot = Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"
if ($pendingReboot) {
    $checks.Add((New-Check "Updates" "Pending restart" "Restart required" "No pending restart" "Restart required" "Needs Improvement" "Restart when convenient to finish updates." 2))
} else {
    $checks.Add((New-Check "Updates" "Pending restart" "No restart flag found" "No pending restart" "On target" "Good" "No update restart is currently flagged." 2))
}

$pendingUpdateCount = $null
try {
    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $result = $searcher.Search("IsInstalled=0 and IsHidden=0")
    $pendingUpdateCount = $result.Updates.Count
} catch {
    $pendingUpdateCount = $null
}

if ($null -ne $pendingUpdateCount) {
    if ($pendingUpdateCount -eq 0) {
        $checks.Add((New-Check "Updates" "Pending Windows updates" "0 pending" "0 pending" "On target" "Good" "Windows Update has no visible pending updates." 2))
    } elseif ($pendingUpdateCount -le 3) {
        $checks.Add((New-Check "Updates" "Pending Windows updates" "$pendingUpdateCount pending" "0 pending" "$pendingUpdateCount above target" "Needs Improvement" "Install updates during downtime; expect the HDD to feel busy." 2))
    } else {
        $checks.Add((New-Check "Updates" "Pending Windows updates" "$pendingUpdateCount pending" "0 pending" "$pendingUpdateCount above target" "Bad" "Set aside time for updates and restart afterward." 2))
    }
} else {
    $checks.Add((New-Check "Updates" "Pending Windows updates" "Could not query" "0 pending" "Unknown" "Unknown" "Open Windows Update manually to confirm pending updates." 1))
}

$startup = Get-CimInstance Win32_StartupCommand
$startupCount = ($startup | Measure-Object).Count
if ($startupCount -le 5) {
    $checks.Add((New-Check "Startup" "Startup item count" "$startupCount items" "5 or fewer" "On target" "Good" "Startup load is reasonable." 2))
} elseif ($startupCount -le 8) {
    $checks.Add((New-Check "Startup" "Startup item count" "$startupCount items" "5 or fewer" "$($startupCount - 5) above target" "Needs Improvement" "Disable apps that do not need to open at login." 2))
} else {
    $checks.Add((New-Check "Startup" "Startup item count" "$startupCount items" "5 or fewer" "$($startupCount - 5) above target" "Bad" "Trim startup apps; this strongly affects older HDD systems." 3))
}

$edgeStartup = $startup | Where-Object { $_.Name -like "MicrosoftEdgeAutoLaunch*" -or $_.Command -match "msedge.exe.*win-session-start" }
if ($edgeStartup) {
    $checks.Add((New-Check "Startup" "Edge auto-launch" "Enabled" "Disabled" "Enabled when target is disabled" "Needs Improvement" "Disable Edge startup to reduce login load." 2))
} else {
    $checks.Add((New-Check "Startup" "Edge auto-launch" "Disabled/not found" "Disabled" "On target" "Good" "No action needed." 2))
}

$oneDriveStartup = $startup | Where-Object { $_.Name -eq "OneDrive" -or $_.Command -match "OneDrive.exe" }
if ($oneDriveStartup) {
    $checks.Add((New-Check "Startup" "OneDrive startup" "Enabled" "Enabled if you rely on sync; disabled if not" "Depends on use" "Needs Improvement" "Keep enabled for backup/sync. Disable only if you do not need automatic OneDrive sync." 1))
} else {
    $checks.Add((New-Check "Startup" "OneDrive startup" "Disabled/not found" "User preference" "On target if you do not use sync" "Good" "Open OneDrive manually when sync is needed." 1))
}

$services = Get-Service WSearch,SysMain,BITS,DoSvc,DiagTrack,Spooler
foreach ($svc in $services) {
    $target = switch ($svc.Name) {
        "WSearch" { "Running only if fast search matters" }
        "SysMain" { "Optional on HDD; monitor disk usage" }
        "BITS" { "Running/Manual is normal" }
        "DoSvc" { "Running/Manual is normal" }
        "DiagTrack" { "Optional; not performance critical" }
        "Spooler" { "Running only if printing is used" }
        default { "Review" }
    }
    $fix = switch ($svc.Name) {
        "WSearch" { "If disk is often busy and file search is unimportant, reduce indexing." }
        "SysMain" { "If HDD activity is high after boot, test disabling SysMain." }
        "BITS" { "Leave enabled for updates." }
        "DoSvc" { "Leave enabled for updates, or tune Delivery Optimization settings." }
        "DiagTrack" { "Can be disabled by advanced users, but it is not the first thing to change." }
        "Spooler" { "Disable only if you never print." }
        default { "Review service." }
    }
    $checks.Add((New-Check "Services" $svc.DisplayName "$($svc.Status) / $($svc.StartType)" $target "Configured" "Unknown" $fix 1))
}

$codexProcesses = Get-Process | Where-Object { $_.Name -match "^Codex$|^codex$|^msedgewebview2$" }
$codexMemMb = [math]::Round((($codexProcesses | Measure-Object WorkingSet64 -Sum).Sum) / 1MB, 1)
$codexCount = ($codexProcesses | Measure-Object).Count
if ($codexCount -eq 0) {
    $checks.Add((New-Check "Apps" "Codex process load" "Not running" "Run when needed" "No active load" "Good" "No Codex background load detected." 1))
} elseif ($codexMemMb -lt 1000) {
    $checks.Add((New-Check "Apps" "Codex process load" "$codexCount processes, $codexMemMb MB memory" "Under 1000 MB while idle" "On target" "Good" "Keeping Codex open is fine if the system remains responsive." 1))
} else {
    $checks.Add((New-Check "Apps" "Codex process load" "$codexCount processes, $codexMemMb MB memory" "Under 1000 MB while idle" "$([math]::Round($codexMemMb - 1000,1)) MB above target" "Needs Improvement" "Restart Codex if it feels slow or memory grows unusually high." 1))
}

$defragTask = Get-ScheduledTask -TaskPath "\Microsoft\Windows\Defrag\" -TaskName "ScheduledDefrag"
$defragInfo = Get-ScheduledTaskInfo -TaskPath "\Microsoft\Windows\Defrag\" -TaskName "ScheduledDefrag"
if ($defragTask -and $defragTask.State -ne "Disabled") {
    $lastRun = $defragInfo.LastRunTime
    if ($lastRun.Year -gt 2000) {
        $ageDays = [math]::Round(($now - $lastRun).TotalDays, 1)
        if ($ageDays -le 30) {
            $checks.Add((New-Check "Storage" "Scheduled drive optimization" "Last ran $ageDays days ago" "Within 30 days" "On target" "Good" "Scheduled optimization is active." 1))
        } else {
            $checks.Add((New-Check "Storage" "Scheduled drive optimization" "Last ran $ageDays days ago" "Within 30 days" "$([math]::Round($ageDays - 30,1)) days overdue" "Needs Improvement" "Open Defragment and Optimize Drives and confirm scheduled optimization." 1))
        }
    } else {
        $checks.Add((New-Check "Storage" "Scheduled drive optimization" "No real last-run time found" "Runs periodically" "No recent run recorded" "Needs Improvement" "Open Defragment and Optimize Drives; run Analyze/Optimize manually if needed." 1))
    }
} else {
    $checks.Add((New-Check "Storage" "Scheduled drive optimization" "Disabled/not found" "Enabled" "Below target" "Needs Improvement" "Enable scheduled drive optimization." 1))
}

$scoreWeights = 0
$scoreEarned = 0
foreach ($check in $checks) {
    $scoreWeights += $check.Weight
    switch ($check.Status) {
        "Good" { $scoreEarned += (100 * $check.Weight) }
        "Needs Improvement" { $scoreEarned += (60 * $check.Weight) }
        "Unknown" { $scoreEarned += (50 * $check.Weight) }
        "Bad" { $scoreEarned += (20 * $check.Weight) }
    }
}
$score = if ($scoreWeights -gt 0) { [math]::Round($scoreEarned / $scoreWeights) } else { 0 }
$scoreStatus = if ($score -ge 85) { "Good" } elseif ($score -ge 65) { "Needs Improvement" } else { "Bad" }

$summary = $checks | Group-Object Status | ForEach-Object { [pscustomobject]@{Status=$_.Name; Count=$_.Count} }
$topFixes = $checks |
    Where-Object { $_.Status -in @("Bad","Needs Improvement") } |
    Sort-Object @{Expression={ if ($_.Status -eq "Bad") { 0 } else { 1 } }}, @{Expression="Weight";Descending=$true} |
    Select-Object -First 6

$rows = foreach ($check in $checks) {
    $class = Get-StatusClass $check.Status
    "<tr><td>$(HtmlEscape $check.Area)</td><td>$(HtmlEscape $check.Name)</td><td>$(HtmlEscape $check.Current)</td><td>$(HtmlEscape $check.Target)</td><td>$(HtmlEscape $check.Delta)</td><td><span class='pill $class'>$(HtmlEscape $check.Status)</span></td><td>$(HtmlEscape $check.Fix)</td></tr>"
}

$fixRows = foreach ($fix in $topFixes) {
    "<li><strong>$(HtmlEscape $fix.Name):</strong> $(HtmlEscape $fix.Fix) <span>Current: $(HtmlEscape $fix.Current). Target: $(HtmlEscape $fix.Target).</span></li>"
}

$summaryCards = foreach ($item in $summary) {
    $class = Get-StatusClass $item.Status
    "<div class='metric'><span class='pill $class'>$(HtmlEscape $item.Status)</span><strong>$($item.Count)</strong></div>"
}

$html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>PC Health Report</title>
<style>
:root {
  color-scheme: light;
  --ink: #19202a;
  --muted: #5f6b7a;
  --line: #d9e0e8;
  --good: #0f7b52;
  --good-bg: #dff5eb;
  --warn: #946200;
  --warn-bg: #fff0c7;
  --bad: #b42318;
  --bad-bg: #ffe1de;
  --unknown: #526070;
  --unknown-bg: #e8edf3;
  --paper: #ffffff;
  --page: #f3f6f8;
}
* { box-sizing: border-box; }
body {
  margin: 0;
  font-family: "Segoe UI", Arial, sans-serif;
  background: var(--page);
  color: var(--ink);
}
main {
  max-width: 1180px;
  margin: 0 auto;
  padding: 28px 18px 48px;
}
header {
  display: flex;
  justify-content: space-between;
  gap: 18px;
  align-items: flex-start;
  margin-bottom: 20px;
}
h1 {
  margin: 0 0 6px;
  font-size: 32px;
  letter-spacing: 0;
}
p {
  margin: 0;
  color: var(--muted);
  line-height: 1.45;
}
.score {
  min-width: 190px;
  padding: 16px;
  border: 1px solid var(--line);
  border-radius: 8px;
  background: var(--paper);
  text-align: center;
}
.score strong {
  display: block;
  font-size: 48px;
  line-height: 1;
}
.grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(170px, 1fr));
  gap: 12px;
  margin: 18px 0;
}
.metric {
  background: var(--paper);
  border: 1px solid var(--line);
  border-radius: 8px;
  padding: 14px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}
.metric strong { font-size: 24px; }
.panel {
  background: var(--paper);
  border: 1px solid var(--line);
  border-radius: 8px;
  padding: 18px;
  margin-top: 14px;
}
h2 {
  margin: 0 0 12px;
  font-size: 20px;
  letter-spacing: 0;
}
ul {
  margin: 0;
  padding-left: 20px;
}
li {
  margin: 9px 0;
  line-height: 1.45;
}
li span {
  color: var(--muted);
}
table {
  width: 100%;
  border-collapse: collapse;
  font-size: 14px;
}
th, td {
  text-align: left;
  vertical-align: top;
  border-bottom: 1px solid var(--line);
  padding: 10px 8px;
}
th {
  color: #364252;
  background: #eef3f7;
  position: sticky;
  top: 0;
}
.pill {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-width: 86px;
  padding: 4px 8px;
  border-radius: 999px;
  font-size: 12px;
  font-weight: 700;
  white-space: nowrap;
}
.good { color: var(--good); background: var(--good-bg); }
.warn { color: var(--warn); background: var(--warn-bg); }
.bad { color: var(--bad); background: var(--bad-bg); }
.unknown { color: var(--unknown); background: var(--unknown-bg); }
.table-wrap {
  overflow-x: auto;
}
footer {
  color: var(--muted);
  font-size: 13px;
  margin-top: 18px;
}
@media (max-width: 720px) {
  header { flex-direction: column; }
  .score { width: 100%; }
}
</style>
</head>
<body>
<main>
  <header>
    <div>
      <h1>PC Health Report</h1>
      <p>Generated $(HtmlEscape $now). This report compares the machine against practical targets for responsiveness, reliability, and basic maintenance.</p>
    </div>
    <div class="score">
      <span class="pill $(Get-StatusClass $scoreStatus)">$(HtmlEscape $scoreStatus)</span>
      <strong>$score</strong>
      <p>overall score</p>
    </div>
  </header>

  <section class="grid">
    $($summaryCards -join "`n")
  </section>

  <section class="panel">
    <h2>Recommended Fixes</h2>
    <ul>
      $($fixRows -join "`n")
    </ul>
  </section>

  <section class="panel">
    <h2>Full Check Results</h2>
    <div class="table-wrap">
      <table>
        <thead>
          <tr>
            <th>Area</th>
            <th>Check</th>
            <th>Current</th>
            <th>Target</th>
            <th>Gap</th>
            <th>Status</th>
            <th>Fix</th>
          </tr>
        </thead>
        <tbody>
          $($rows -join "`n")
        </tbody>
      </table>
    </div>
  </section>

  <footer>
    Some checks require administrator access for deeper details. This tool avoids destructive changes and is meant as a readable first-pass health report.
  </footer>
</main>
</body>
</html>
"@

Set-Content -LiteralPath $OutputPath -Value $html -Encoding UTF8

$jsonPath = [System.IO.Path]::ChangeExtension($OutputPath, ".json")
$checks | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $jsonPath -Encoding UTF8

[pscustomobject]@{
    Report = $OutputPath
    Data = $jsonPath
    Score = $score
    Status = $scoreStatus
    Checks = $checks.Count
}
