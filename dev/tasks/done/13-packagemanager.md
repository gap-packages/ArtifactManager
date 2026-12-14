---
id: 13
title: Contribute the archive-safety and quoting fixes to PackageManager
status: done
needs: 
touches: 
---

# Contribute the archive-safety and quoting fixes to PackageManager

Three findings from the survey that produced this package, none filed:

- **U16** `PKGMAN_Exec` joins arguments with spaces and runs them through
  `sh -c`. Any path with a space breaks; any path with a shell metacharacter
  injects. This is why we cannot reuse `PKGMAN_ExtractArchive`.
- **U17** downloaded package archives are not checksummed at all. `grep -i
  'sha\|checksum\|md5'` over `gap/` and `doc/` returns nothing.
- **U18** `PKGMAN_TarTopDirectory` requires exactly one top-level directory
  but does not reject absolute paths or `..` members. It is the ecosystem's
  only tarbomb guard. The stricter check in `AM_CheckArchiveMembers` is worth
  contributing back.

U16 is a security fix and should not wait on the others.

## Outcome

U16 merged as PackageManager#158, in 2.0.0. U17 filed as
PackageManager#159; the maintainer agreed to check `ArchiveSHA256` when
`HexSHA256File` is available. U18 dropped: bsdtar 3.5 and GNU tar 1.35 both
refuse `..`, absolute and through-symlink members, so a check would only
improve the error message.
