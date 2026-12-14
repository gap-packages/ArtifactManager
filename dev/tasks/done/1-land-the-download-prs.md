---
id: 1
title: Land the download PRs in utils and curlInterface
status: done
needs: 
touches: gap/fetch.gi
---

# Land the download PRs in utils and curlInterface

In flight, and the last thing between us and a `Download` we do not have to
work around:

- gap-packages/utils#104 — pass `target` on to curlInterface as `targetFile`.
- gap-packages/utils#105 — a `resume` option. Approved.
- `mh/download-keep-existing` in utils — a failed download must not delete a
  target file the caller already had. Not yet a PR.
- gap-packages/curlInterface#62 — write the body straight to a file, so a
  large download is not bounded by memory. Draft.

The option is `targetFile` on the curlInterface side and `target` on the
`utils` side on purpose: `Download` forwards its whole option record, so
sharing the name makes a released `utils` and a new curlInterface both write
the same file. Checked against a local server; only the naming avoids it.

Once these land, `AM_Download` in `gap/fetch.gi` can drop the fresh-option
-record dance (U10) and the unconditional `RemoveFile` before each retry (U11).

## Outcome

All four merged: utils#104, #105 and #107 (from `mh/download-keep-existing`)
in utils 0.99; curlInterface#62 in 2.5.0, which writes through a temporary
file so a failed download leaves an existing target alone. We now require
utils 0.99 and rank curlInterface 2.5.0 first. `AM_Download` keeps its own
`RemoveFile` after a failed backend: it calls the backends directly, and only
`Download` cleans up after them (U13).
