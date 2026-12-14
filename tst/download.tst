# ArtifactManager: the network layer
#
# Everything else is tested over file:// URLs, which needs no network at all.
# This file covers the one thing that cannot reach: talking HTTP through the
# utils package's 'Download'.  It needs the IO package (to run a server) and
# some way of making an HTTP request, and is skipped otherwise.
#
#@local server, sha, store, one, saved, seen, fake, target
gap> START_TEST("download.tst");
gap> SetInfoLevel(InfoArtifactManager, 0);
gap> Read(Filename(DirectoriesPackageLibrary("ArtifactManager","tst"),"common.g"));

# The server file is read inside the guard: it names IO globals, and GAP warns
# about unbound globals as it parses.

#@if IsPackageMarkedForLoading("IO", "") and (AM_Program("curl") <> fail or AM_Program("wget") <> fail)
gap> Read(Filename(DirectoriesPackageLibrary("ArtifactManager","tst"),"http-server.g"));
gap> store := AMT_UseTempStore();;
gap> server := AMT_StartHTTPTestServer();;
gap> sha := AM_HexSHA256String(AMT_HTTPBody);;
gap> one := u -> rec(url := server.url(u), sha256 := sha, format := "raw");;
gap> DeclareArtifacts("amhttp", [
>      rec(name := "ok", description := "served over http",
>          file_sha256 := sha, download := [one("/file")]),
>      rec(name := "redirected", description := "302 to the real thing",
>          file_sha256 := sha, download := [one("/redirect")]),
>      rec(name := "corrupt", description := "server returns wrong bytes",
>          file_sha256 := sha, download := [one("/corrupt")]),
>      rec(name := "missing", description := "404",
>          file_sha256 := sha, download := [one("/missing")]),
>      rec(name := "failover", description := "a dead source, then a good one",
>          file_sha256 := sha,
>          download := [one("/missing"), one("/file")]),
>    ]);

# The happy path.
gap> StringFile(ArtifactFile("amhttp", "ok"));
"plain artifact\n"

# Redirects must be followed; this is one of the things that broke packages
# doing their own downloads when servers moved to https.
gap> StringFile(ArtifactFile("amhttp", "redirected"));
"plain artifact\n"

# A server that hands back the wrong bytes is caught by the checksum, and
# nothing is installed.
gap> FetchArtifact("amhttp", "corrupt");
false
gap> IsArtifactAvailable("amhttp", "corrupt");
false

# A 404 must not be mistaken for content.  (Several GAP packages that roll
# their own downloads do exactly that, and cache the error page.)
gap> FetchArtifact("amhttp", "missing");
false

# Sources are tried in order until one works.
gap> StringFile(ArtifactFile("amhttp", "failover"));
"plain artifact\n"

# Fetching without storing works over http too.
gap> ArtifactContents("amhttp", "ok");
"plain artifact\n"
gap> AMT_StopHTTPTestServer(server);
#@else
gap> Print("skipped: no IO package, or no way to make an HTTP request\n");
skipped: no IO package, or no way to make an HTTP request
#@fi

# utils reads a 'maxTime' of 0 as no timeout, but a backend may reject it
# (GAP.jl's did before 0.17.10), so it is not passed on.
gap> saved := ShallowCopy(Download_Methods);;
gap> seen := rec();;
gap> fake := rec(name := "fake", isAvailable := ReturnTrue,
>      download := function(url, opt)
>        seen.maxTime := IsBound(opt.maxTime);
>        return rec(success := false, error := "fake");
>      end);;
gap> target := Filename(DirectoryTemporary(), "unused");;
gap> while not IsEmpty(Download_Methods) do Remove(Download_Methods); od;
gap> Add(Download_Methods, fake);
gap> AM_Download("http://example.invalid/", target,
>                rec(size := fail, maxTime := 0)).success;
false
gap> seen.maxTime;
false
gap> AM_Download("http://example.invalid/", target,
>                rec(size := fail, maxTime := 5)).success;
false
gap> seen.maxTime;
true
gap> Remove(Download_Methods);;
gap> Append(Download_Methods, saved);

#
gap> SetInfoLevel(InfoArtifactManager, 1);
gap> STOP_TEST("download.tst");
