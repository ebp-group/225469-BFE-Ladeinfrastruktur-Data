# External workflow trigger (Windows Task Scheduler)

GitHub runs `schedule` triggers late or skips them. A Windows server therefore
starts `.github/workflows/download.yml` via the `workflow_dispatch` API.

## 1. Create a token

GitHub → Settings → Developer settings → Personal access tokens →
[Fine-grained tokens](https://github.com/settings/personal-access-tokens/new):

- Resource owner: `ebp-group` (the organization may have to approve the token)
- Repository access: only `225469-BFE-Ladeinfrastruktur-Data`
- Permissions: **Actions: Read and write** (Metadata: read is added automatically)
- Expiration: set one and note the date in your calendar

## 2. Install on the server

Copy `Invoke-WorkflowDispatch.ps1` and `Install-TriggerTask.ps1` into one folder
on the server and run in a PowerShell **as administrator**:

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Install-TriggerTask.ps1
```

It asks for the token, installs everything into
`C:\ProgramData\BfeWorkflowTrigger`, registers the task «BFE workflow trigger»
(every 4 minutes, account `LOCAL SERVICE`) and does one test run.

The token is encrypted with DPAPI (machine scope); the folder is only readable by
administrators, `SYSTEM` and `LOCAL SERVICE`.

## Operation

- Log: `C:\ProgramData\BfeWorkflowTrigger\logs\trigger.log`
- Renew the token: run the install script again.
- `HTTP 401`: token expired or wrong. `HTTP 403`/`404`: token has no access to
  the repository or lacks «Actions: write».
- The server needs outbound HTTPS to `api.github.com`. `LOCAL SERVICE` does not
  use the proxy settings of your user account.
- Uninstall: `Unregister-ScheduledTask -TaskName 'BFE workflow trigger'` and
  delete the folder.

If the server stops triggering, the `check-scraper.yml` workflow opens an issue
once the data is 2 hours old (as long as no other trigger keeps it fresh).
