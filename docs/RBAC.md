# RBAC schema 3 — v5.0 RC2

The Windows client reads `%ProgramData%\RDSControlCenter\rbac.json`. Start from `config/rbac.example.json` and substitute local role SIDs and broker/RDSH FQDNs. Do not commit real policy or deployment credentials. Use an administrator-controlled directory and file ACL (SYSTEM/Administrators write, authenticated users read). The operator must not be able to modify the policy. Client-side RBAC is not a security boundary: enforce and test native RDS permissions independently. Do not grant local administrators merely to enable client operations.

| Operation | Full administrator | Developer | Branch operator |
|---|---|---|---|
| Session list, shadow, message | All configured farms | All configured farms | Assigned farms |
| Disconnect, logoff, CSV | All configured farms | No, except assigned branch scope if also a branch member | Assigned farms |
| Node, collection, process management | Yes | No | No |
| FSLogix diagnostics, CPU/RAM, settings | Yes | No | No |

Schema 3 requires `Farms` mapping each configured broker to unique RDSH FQDNs. WTS enumerates sessions under the caller's Windows identity; operations check the selected server and session identity. Invalid policy or no authorized farm denies startup. Shadow consent remains subject to server policy; the client does not modify that policy. Re-login after changes to group membership. A query failure is not proof of an empty farm.

FSLogix uses a separate `fslogix-site.json` (schema 1); the example is not live configuration. This file must match RBAC topology and satisfy the application's ACL validation. Ordinary launch is read-only for FSLogix; explicit SID-scoped maintenance additionally requires an elevated configured operator, an interactive session on the target RDSH, verified admission checks and independently established isolation. Production NetFileClose is disabled. See README for limitations.

## Validation and release gate

Local pilot: HQ, developer and branch startup were exercised on the RC1 EXE; developer could query all configured farms and branch scope was limited to its assigned farm. RC2 with external configuration and x64 MSI was exercised under administrative context; ordinary unauthorized startup was rejected. Branch operation on a live session, multi-role tests, full negative-policy cases and installed RC2 developer/branch regression remain release/pilot checks. Normal detach of test disks passed; actual recovery of a production FSLogix profile has not been demonstrated. Test all native server permissions before broad deployment.
