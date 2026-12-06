# RDS & FSLogix Control Center — v5.0 RC2

Внутренний кандидат на релиз / Internal release candidate. Windows x64, Windows PowerShell 5.1. EXE portable and per-machine MSI build. No elevation requested on ordinary application launch; administrative functions depend on actual server permissions.

## Сборка / Build

1. Open 64-bit Windows PowerShell 5.1. Build tools: ps2exe 1.0.18; for MSI, WiX CLI 5.0.2 and its required .NET runtime/SDK. Tools are not installed automatically by the build. See https://docs.firegiant.com/wix/using-wix/ and https://www.nuget.org/packages/wix/5.0.2.
2. `powershell.exe -NoProfile -File .\build.ps1` produces `dist\RDSManager.exe`.
3. `powershell.exe -NoProfile -File .\build.ps1 -Msi` also produces `dist\RDSControlCenter-5.0.1-RC2-x64.msi`. The MSI has no custom actions or network-dependent installation tasks. The build validates PowerShell syntax and x64 GUI PE headers. It prints SHA256 values. Build on Windows. Local pilot install, uninstall, reinstall and upgrade from 5.0.0 to 5.0.1 completed successfully; the Start menu icon was verified. Repair and centralized deployment have not yet been validated.

## Configuration and dependencies / Конфигурация

Deploy the real configuration separately using administrative deployment. Do not copy the example files as live configuration unchanged. Both files must have matching topology. Paths: `%ProgramData%\RDSControlCenter\rbac.json` (schema 3), `fslogix-site.json` (schema 1). Administrators and SYSTEM control the directory and files, authenticated users have read-only access. Ensure ACLs meet the application's checks, including protected ACLs where required. No domain secrets, real SIDs or topology included in this archive. Review before publishing. Do not ship or commit live config, credentials, private deployment scripts or logs. Client-side RBAC is not a security boundary; enforce native server permissions independently.

User settings and DPAPI SSH credentials are in `%APPDATA%\RDSControlCenter`; diagnostic reports in `%LOCALAPPDATA%\RDSControlCenter\FSLogix-Diagnostics`. Recovery logs are administrative local logs, not tamper-proof against other administrators. FSLogix SSH requires Posh-SSH 4.0.0 installed separately for the authorized operator; obtain and verify server ED25519 fingerprint out of band. AD and RDS administrative modules (RSAT) are needed for corresponding administrative features. They are not bundled in MSI.

## Functions / Возможности

| Shortcut | Operation |
|---|---|
| F2/F3 | Shadow control/view, subject to server policy |
| F4 | RDSH drain mode |
| F5 | Refresh WTS sessions |
| F6 | Collection access management |
| F7 | FSLogix diagnostics |
| F8 | Per-session processes |
| F9 | Message |
| F10/F11 | Disconnect / Logoff |
| F12 | Settings |
| Ctrl+M | CPU/RAM telemetry |
| Ctrl+S | CSV export |
| Ctrl+F | Search |

Full administrator: configured farms and administrative tools. Developer: all configured farms, list/shadow/message, no disconnect/logoff/export unless also branch-authorized; branch scope restricts the latter operations. Branch operator: assigned farms only, list/shadow/message/disconnect/logoff/export. Unauthorized accounts fail closed. Native permissions may further restrict operations.

FSLogix: ordinary mode read-only; maintenance mode is explicit (`-RecoverySid` for one SID) with external isolation required, native checks and configured recovery operator's interactive session on target RDSH. It is not a general automatic unlock. Production NetFileClose is disabled. Normal detach of test disks has been validated; actual production recovery has not. No automated AD/ACL/GPO modifications, no smbd termination. CPU/RAM: unavailable metrics are shown as N/D; Working Set sums can double-count shared pages.

## MSI pilot / Тест установки

Install on one administrative workstation first. Close the running application. From elevated PowerShell in the build directory:

```powershell
msiexec.exe /i "dist\RDSControlCenter-5.0.1-RC2-x64.msi" /qn /norestart /L*v "C:\scripts\RDSControlCenter-install.log"
```

Expected installation path: `%ProgramFiles%\RDSControlCenter\RDSManager.exe`. Start menu shortcut and Programs and Features entry. No application autostart. MSI does not install, overwrite or uninstall live ProgramData policy or AppData settings; provision them separately. Verify installed file ACLs and hashes; test launch without elevation, each RBAC role, F7 and Ctrl+M. No production GPO assignment until pilot install/repair/upgrade/uninstall and config preservation pass. The portable EXE is independent of MSI.

```powershell
msiexec.exe /x "dist\RDSControlCenter-5.0.1-RC2-x64.msi" /qn /norestart /L*v "C:\scripts\RDSControlCenter-uninstall.log"
```

MSI 5.0.1 is the RC2 installer icon fix; the application PowerShell source is unchanged. The EXE file version is 5.0.1.0; the application UI still identifies RC2. The icon now has seven sizes; the MSI Property table sets DISABLEADVTSHORTCUTS=1 and the shortcut uses the installed EXE icon. Upgrade from 5.0.0 retains the UpgradeCode and uses MajorUpgrade afterInstallInitialize. Do not distribute different MSI builds with identical ProductVersion. Keep the original MSI for uninstall and rollback; the local major upgrade was validated. Packages are unsigned unless signed separately before deployment. CI artifacts are build-validation outputs, not approved deployment packages; do not deploy a rebuilt MSI with the same ProductVersion over a different build. Review trust policy and sign using organizational code-signing certificate if available.

For GPO deployment after validation: store the signed/approved MSI on a read-only distribution UNC accessible to target computer accounts; assign under Computer Configuration > Policies > Software Settings > Software installation, in a limited pilot OU/security group first. Configure protected ProgramData separately. Do not deploy to RDSH or excluded hosts by default.

## Continuous integration

The Windows workflow builds x64 EXE and MSI using the same build script, with pinned ps2exe and WiX versions. It uploads unsigned build artifacts for review only. No release is automatically published. Release promotion and GPO assignment require separate approval and a uniquely versioned, approved package.
