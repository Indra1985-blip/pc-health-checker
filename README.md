# PC Health Checker

A simple Windows automation tool that checks common PC performance and maintenance signals, then generates an easy-to-read HTML report.

The report marks each check as:

- Good
- Needs Improvement
- Bad
- Unknown

Each item includes the current value, target value, gap from target, and a recommended fix.

## What It Checks

- Installed RAM and current free memory
- CPU capacity
- HDD vs SSD storage
- Drive health and free disk space
- Windows power plan
- Pagefile pressure
- Microsoft Defender status
- Pending Windows Update restart
- Pending Windows updates
- Startup app count
- Edge and OneDrive startup behavior
- Selected Windows background services
- Codex process load
- Scheduled drive optimization status

## How To Run

Double-click:

```text
run-pc-health-report.bat
```

Or run directly from PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\pc-health-report.ps1
```

The script creates:

```text
pc-health-report.html
pc-health-report.json
```

Open `pc-health-report.html` in a browser to read the report.

## Notes

Some deeper Windows checks may require administrator access. This tool does not make system changes; it only reads system status and creates a report.

## Status

Early demo version.
