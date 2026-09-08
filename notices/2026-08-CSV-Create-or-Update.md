# CSV import create-or-update bulletin (August 2026)

This notice is for operators who already export shares or maintain CSV import workbooks. Module version 2026.08.19 includes two breaking changes in that workflow. New operators can skip this file and use the Confluence how-to **Bulk share permissions**.

## Share ACL export no longer uses an `auth` JSON column

`Export-NasuniShare` no longer writes a single `auth` cell. Permissions are seven sibling columns. Multiple identities in one cell are semicolon-separated.

Was: one CSV or Excel column named `auth`, compact JSON such as `{"authall":"false","ro_groups":["CONTOSO\\Finance-RO"],"rw_groups":["CONTOSO\\Finance-RW"]}`.

Now: seven columns. There is no `auth` column.

| Old (`auth` JSON field) | New CSV column |
|---|---|
| `authall` | `authall` |
| `ro_users` | `ro_users` |
| `rw_users` | `rw_users` |
| `deny_users` | `deny_users` |
| `ro_groups` | `ro_groups` |
| `rw_groups` | `rw_groups` |
| `deny_groups` | `deny_groups` |

Scripts that read `$_.auth` or `Import-Csv ... | Select-Object auth` fail. Excel workbooks saved from an older export do not apply ACLs until you remap columns as above.

`Import-NasuniShare` does not parse leftover `auth` JSON. On an update row a populated `auth` column is listed in the ignored-columns warning. On a create row a populated `auth` column triggers a warning pointing to the seven flat ACL columns. Permissions in that blob are not applied. Re-export, or copy values into the seven columns by hand. There is no converter.

Nested JSON for `browser_access_settings` is unchanged.

## Reimporting an export now updates existing objects

A share or NFS row with non-blank `id`, `volume_guid`, and `filer_serial_number` calls `Set-NasuniShare` or `Set-NasuniNfsExport`. Export then Import PATCHes those rows instead of failing or creating duplicates.

A volume row with non-blank `guid` or `volume_guid` is an update. That row must include either `quota` or a complete remote access pair (`remote_access_enabled` and `access_permissions`). Identity-only volume update rows and half-present remote pairs are per-row errors. Quota and remote-access columns on the same row error that row. Name, provider, protocols, and `filer_access` on a volume update row are ignored.

There is no skip-matching. Reimporting an unmodified export submits a PATCH for every remaining row. Delete rows you are not changing.

A populated `id` without both `volume_guid` and `filer_serial_number` is a per-row error. It does not fall through to create.

## What is not breaking

Create-only CSVs that omit `id` still create. `id` is not required. A missing or blank `id` column means create. The sample template and `-GenerateTemplate` still work that way.

New volume create rows may include `quota` or remote access columns. Import runs `New-NasuniVolume`, then `Set-NasuniVolume` for that row when those columns are present.

## What to do

- Re-export shares to get the new columns.
- Do not keep using an old `auth` JSON workbook.
- Preview with `-WhatIf` or `-Interactive`. `-Interactive` opens a selection window on a normal Windows desktop PowerShell session (Windows PowerShell 5.1 or PowerShell 7 with a desktop). It does not work on Server Core, Nano Server, or headless sessions. If the window cannot open, re-run without `-Interactive`.
- Delete rows you are not changing.
- Keep create CSVs free of `id`.
- Review `id` before reimporting a full export.
