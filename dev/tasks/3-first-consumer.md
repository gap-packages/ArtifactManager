---
id: 3
title: Find a first real consumer
status: open
needs: 
touches: 
---

# Find a first real consumer

primgrp was the plan, but 5.0.1 bundles all its data in a 12.3 MB archive,
so it no longer needs an artifact. `mh/artifactmanager` in the primgrp clone
still works as an end-to-end demo: a 1 GB artifact on Zenodo, verified
against a tree checksum of 29,776 files.

Largest archives in the distro (2026-12):

| package | archive | |
|---|---|---|
| transgrp 3.6.5 | 56 MB | mostly data; served from one university host |
| hap 1.79 | 47 MB | |
| unitlib 5.1.0 | 28.5 MB | precomputed data |
| smallgrp 1.7.0 | 19.2 MB | data |

A package qualifies when its data is large and used by few of its users, so
splitting it off saves most people the download. transgrp is the lead
candidate: it has large optional data. Longer term, the output of the
SmallGroups50000 project is data not distributable today at all.

Whichever it is, it is the honest test of whether the manifest is pleasant to
write: record any friction rather than smoothing it over by hand.
