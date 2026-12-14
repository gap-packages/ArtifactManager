# ArtifactManager: garbage collection
#
#@local store, sha, fake, declare, names, backdate, r, path, manifest, used, dir, decls
gap> START_TEST("gc.tst");
gap> SetInfoLevel(InfoArtifactManager, 0);
gap> Read(Filename(DirectoriesPackageLibrary("ArtifactManager","tst"),"common.g"));
gap> store := AMT_UseTempStore();;
gap> AM_WritableStore() = store;
true

# Stored artifacts are made by hand: GC looks only at the store's files.
gap> sha := c -> ListWithIdenticalEntries(64, c);;
gap> fake := function(pkg, name, digest, withMeta)
>      local key, payload;
>      key := rec(package := pkg, name := name, sha256 := digest);
>      payload := AM_PayloadPath(store, key);
>      CreateDirectoryRecursively(payload);
>      FileString(Concatenation(payload, "/data"), "x");
>      if withMeta then
>        AM_WriteRecordFile(AM_MetaPath(store, key),
>                           rec(package := pkg, name := name, sha256 := digest));
>      fi;
>      return payload;
>    end;;
gap> declare := function(name, digest)
>      DeclareArtifacts("amgc", [ rec(name := name, file_sha256 := digest,
>          download := [ rec(url := AMT_Url("sample.txt"),
>                            sha256 := AMT_Sha("sample.txt"),
>                            format := "raw") ]) ]);
>    end;;
gap> names := l -> SortedList(List(l, e -> e.name));;

# Set the clock back on everything in the orphan log.
gap> backdate := function(days)
>      local log, id;
>      log := AM_ReadRecordFile(Concatenation(store, "/logs/orphans.g"));
>      for id in RecNames(log) do
>        log.(id) := log.(id) - days * 24 * 60 * 60;
>      od;
>      AM_WriteRecordFile(Concatenation(store, "/logs/orphans.g"), log);
>    end;;

# "keep" is declared, "drop" is not, "pinned" is not but is pinned, and
# "half" is a payload whose install never finished.
gap> declare("keep", sha('1'));
gap> path := rec(keep := fake("amgc", "keep", sha('1'), true),
>                drop := fake("amgc", "drop", sha('2'), true),
>                pinned := fake("amgc", "pinned", sha('3'), true),
>                half := fake("amgc", "half", sha('4'), false));;
gap> PinArtifact("amgc", "pinned");
true

#
# A dry run removes nothing, and starts the delay.
#
gap> r := CollectArtifacts();;
gap> r.dryRun;
true
gap> names(r.waiting);
[ "drop", "half" ]
gap> r.removed;
[ ]
gap> List(r.waiting, e -> e.daysLeft);
[ 7, 7 ]
gap> Length(RecNames(AM_ReadRecordFile(Concatenation(store, "/logs/orphans.g"))));
2

# Within the delay, nothing goes even when asked to.
gap> CollectArtifacts(rec(dryRun := false)).removed;
[ ]
gap> IsDirectoryPath(path.drop);
true

#
# After the delay.
#
gap> backdate(8);
gap> r := CollectArtifacts();;
gap> names(r.removed);
[ "drop", "half" ]
gap> IsDirectoryPath(path.drop);
true
gap> r := CollectArtifacts(rec(dryRun := false));;
gap> names(r.removed);
[ "drop", "half" ]
gap> r.failed;
[ ]
gap> List(["drop", "half", "keep", "pinned"], n -> IsDirectoryPath(path.(n)));
[ false, false, true, true ]
gap> IsExistingFile(AM_MetaPath(store, rec(package := "amgc", name := "drop",
>                                          sha256 := sha('2'))));
false
gap> First(r.removed, e -> e.name = "half").reason;
"left by an interrupted install"

# A run with nothing left to do empties the log.
gap> CollectArtifacts(rec(dryRun := false)).removed;
[ ]
gap> AM_ReadRecordFile(Concatenation(store, "/logs/orphans.g"));
rec(  )

#
# Declared again before the delay is up: kept, and forgotten by the log.
#
gap> path.back := fake("amgc", "back", sha('5'), true);;
gap> names(CollectArtifacts().waiting);
[ "back" ]
gap> declare("back", sha('5'));
gap> CollectArtifacts().waiting;
[ ]
gap> AM_ReadRecordFile(Concatenation(store, "/logs/orphans.g"));
rec(  )

# 'delay := 0' removes at once.
gap> path.now := fake("amgc", "now", sha('6'), true);;
gap> names(CollectArtifacts(rec(dryRun := false, delay := 0)).removed);
[ "now" ]

#
# 'unusedFor' also removes referenced artifacts, by their last use.
#
gap> used := function(name, digest, days)
>      AM_WriteRecordFile(AM_UsedPath(store,
>          rec(package := "amgc", name := name, sha256 := digest)),
>          rec(lastUsed := AM_Now() - days * 24 * 60 * 60));
>    end;;
gap> used("keep", sha('1'), 40);
gap> used("back", sha('5'), 10);
gap> names(CollectArtifacts(rec(unusedFor := 30)).removed);
[ "keep" ]
gap> CollectArtifacts().removed;
[ ]

# Pinned artifacts are never collected, however long unused.
gap> used("pinned", sha('3'), 400);
gap> names(CollectArtifacts(rec(unusedFor := 30, dryRun := false)).removed);
[ "keep" ]
gap> List(["keep", "back", "pinned"], n -> IsDirectoryPath(path.(n)));
[ false, true, true ]

#
# A package used from outside the standard roots stays a root as long as
# its manifest exists.
#
gap> manifest := Filename(DirectoriesPackageLibrary("ArtifactManager",
>                         "tst/data/fakepkg"), "artifacts.json");;
gap> path.ext := fake("amfake", "table", sha('4'), true);;
gap> names(CollectArtifacts().waiting);
[ "table" ]
gap> AM_RecordRoot(store, rec(package := "amfake", source := manifest));
gap> CollectArtifacts().waiting;
[ ]
gap> AM_RecordRoot(store, rec(package := "amfake",
>        source := Concatenation(Filename(DirectoryTemporary(), "gone"),
>                                "/artifacts.json")));
gap> CollectArtifacts().waiting;
[ ]

# Installing from a manifest records it.
gap> dir := Filename(DirectoryTemporary(), "");;
gap> manifest := Concatenation(dir, "artifacts.json");;
gap> FileString(manifest, Concatenation(
>      "{ \"gapArtifactManifestVersion\": 1, \"package\": \"amroot\",\n",
>      "  \"artifacts\": { \"data\": { \"description\": \"x\",\n",
>      "    \"file_sha256\": \"", AMT_PlainSha, "\",\n",
>      "    \"download\": [ { \"url\": \"", AMT_Url("sample.txt"), "\",\n",
>      "      \"sha256\": \"", AMT_Sha("sample.txt"), "\", \"format\": \"raw\" } ] } } }\n"));;
gap> decls := AM_ParseManifest("amroot", StringFile(manifest), manifest);;
gap> AM_Install(decls[1], true).success;
true
gap> ForAny(DirectoryContents(Concatenation(store, "/roots.d")),
>      e -> EndsWith(e, ".g") and
>           AM_ReadRecordFile(Concatenation(store, "/roots.d/", e)).manifest
>             = manifest);
true
gap> Filtered(CollectArtifacts().waiting, e -> e.package = "amroot");
[ ]

# Declarations made at run time have no file to come back to.
gap> AM_RecordRoot(store, rec(package := "amgc", source := "declared at run time"));
gap> Length(DirectoryContents(Concatenation(store, "/roots.d"))) - 2;
3

#
# Options are checked.
#
gap> CollectArtifacts(rec(dryrun := false));
Error, unknown option 'dryrun'; the options are dryRun, delay and unusedFor
gap> CollectArtifacts(rec(delay := -1));
Error, <options>.delay must be a non-negative integer
gap> CollectArtifacts(rec(unusedFor := "soon"));
Error, <options>.unusedFor must be a non-negative integer
gap> CollectArtifacts(1, 2);
Error, usage: CollectArtifacts( [<options>] )

#
gap> UnpinArtifact("amgc", "pinned");;
gap> Unbind(AM_RuntimeDeclarations.amgc);
gap> SetInfoLevel(InfoArtifactManager, 1);
gap> STOP_TEST("gc.tst");
