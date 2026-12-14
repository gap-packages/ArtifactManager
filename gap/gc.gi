#
# ArtifactManager: Download, verify, and manage external data artifacts for GAP packages
#
# gc.gi: removing artifacts nothing needs any more.  See gc.gd.
#
# A run, per store:
#
#   roots := declared by any package  +  recorded in roots.d/
#   for each stored artifact, and each payload without metadata:
#     pinned or overridden      -> keep
#     a root                    -> keep, unless 'unusedFor' says otherwise
#     otherwise                 -> orphan; remove once orphaned for 'delay'
#   write logs/orphans.g, then remove
#

BindGlobal( "AM_SecondsPerDay", 24 * 60 * 60 );

# Manifests recorded in this session, so each is written once.
BindGlobal( "AM_RecordedRoots", rec() );

BindGlobal( "AM_GCId",
function( key )
  return Concatenation( LowercaseString( key.package ), "/", key.name, "/",
                        key.sha256 );
end );

BindGlobal( "AM_RootsDirectory",
  store -> Concatenation( store, "/roots.d" ) );

BindGlobal( "AM_OrphansPath",
  store -> Concatenation( store, "/logs/orphans.g" ) );


#############################################################################
##
#F  AM_RecordRoot( <store>, <decl> )
##
InstallGlobalFunction( AM_RecordRoot,
function( store, decl )
  local id;

  # A declaration made at run time has no file to come back to.
  if not EndsWith( decl.source, Concatenation( "/", AM_ManifestFileName ) ) then
    return;
  fi;

  id := Concatenation( store, "|", decl.source );
  if IsBound( AM_RecordedRoots.( id ) ) then
    return;
  fi;
  AM_RecordedRoots.( id ) := true;

  AM_WriteRecordFile(
      Concatenation( AM_RootsDirectory( store ), "/",
                     HexSHA256( decl.source ), ".g" ),
      rec( package := LowercaseString( decl.package ),
           manifest := decl.source ) );
end );


#############################################################################
##
#F  AM_GCRoots( <store> )
##
InstallGlobalFunction( AM_GCRoots,
function( store )
  local roots, decls, dir, entry, r;

  roots := rec();
  decls := ShallowCopy( AllArtifactDeclarations() );

  dir := AM_RootsDirectory( store );
  if IsDirectoryPath( dir ) then
    for entry in Difference( DirectoryContents( dir ), [ ".", ".." ] ) do
      r := AM_ReadRecordFile( Concatenation( dir, "/", entry ) );
      # A manifest that is gone roots nothing.  Its record stays: the file
      # may be on a disk that is merely not mounted right now.
      if not ( IsRecord( r ) and IsBound( r.manifest )
               and IsBound( r.package ) and IsReadableFile( r.manifest ) ) then
        continue;
      fi;
      if not IsBound( AM_ManifestCache.( r.manifest ) ) then
        AM_ManifestCache.( r.manifest ) :=
            AM_ParseManifest( r.package, StringFile( r.manifest ),
                              r.manifest );
      fi;
      Append( decls, AM_ManifestCache.( r.manifest ) );
    od;
  fi;

  for r in decls do
    roots.( AM_GCId( AM_ArtifactKey( r ) ) ) := true;
  od;
  return roots;
end );


#############################################################################
##
#F  CollectArtifacts( [<options>] )
##
BindGlobal( "AM_SubDirectories",
function( dir )
  if not IsDirectoryPath( dir ) then
    return [];
  fi;
  return Filtered( Difference( DirectoryContents( dir ), [ ".", ".." ] ),
                   e -> IsDirectoryPath( Concatenation( dir, "/", e ) ) );
end );

# Payloads without metadata: an install that was interrupted, or one still
# in progress in another session, which the delay protects.
BindGlobal( "AM_StrayPayloads",
function( store )
  local res, root, pkg, name, sha, key;

  res := [];
  root := Concatenation( store, "/artifacts" );
  for pkg in AM_SubDirectories( root ) do
    for name in AM_SubDirectories( Concatenation( root, "/", pkg ) ) do
      for sha in AM_SubDirectories(
                     Concatenation( root, "/", pkg, "/", name ) ) do
        key := rec( package := pkg, name := name, sha256 := sha );
        if not IsExistingFile( AM_MetaPath( store, key ) ) then
          Add( res, rec( key := key, path := AM_PayloadPath( store, key ),
                         stray := true ) );
        fi;
      od;
    od;
  od;
  return res;
end );

BindGlobal( "AM_LastUsed",
function( store, key )
  local r;
  r := AM_ReadRecordFile( AM_UsedPath( store, key ) );
  if IsRecord( r ) and IsBound( r.lastUsed ) and IsInt( r.lastUsed ) then
    return r.lastUsed;
  fi;
  return fail;
end );

BindGlobal( "AM_GCStores",
function()
  local paths, overrides, name;

  paths := List( Filtered( AM_Stores(), s -> s.writable ), s -> s.path );
  overrides := UserPreference( "ArtifactManager", "ArtifactStoreOverrides" );
  if IsRecord( overrides ) then
    for name in RecNames( overrides ) do
      if IsString( overrides.( name ) ) and overrides.( name ) <> "" then
        Add( paths, UserHomeExpand( overrides.( name ) ) );
      fi;
    od;
  fi;
  return Filtered( Set( paths ), IsDirectoryPath );
end );

BindGlobal( "AM_GCOptions",
function( args )
  local opt, given, name;

  opt := rec( dryRun := true, unusedFor := fail,
              delay := UserPreference( "ArtifactManager", "CollectDelay" ) );
  if Length( args ) > 1 or ( Length( args ) = 1 and not IsRecord( args[1] ) ) then
    ErrorNoReturn( "usage: CollectArtifacts( [<options>] )" );
  elif Length( args ) = 1 then
    given := args[1];
    for name in RecNames( given ) do
      if not name in RecNames( opt ) then
        ErrorNoReturn( "unknown option '", name, "'; the options are ",
                       "dryRun, delay and unusedFor" );
      fi;
      opt.( name ) := given.( name );
    od;
  fi;

  if not opt.dryRun in [ true, false ] then
    ErrorNoReturn( "<options>.dryRun must be true or false" );
  elif not ( IsInt( opt.delay ) and opt.delay >= 0 ) then
    ErrorNoReturn( "<options>.delay must be a non-negative integer" );
  elif not ( opt.unusedFor = fail
             or ( IsInt( opt.unusedFor ) and opt.unusedFor >= 0 ) ) then
    ErrorNoReturn( "<options>.unusedFor must be a non-negative integer" );
  fi;
  return opt;
end );

InstallGlobalFunction( CollectArtifacts,
function( arg )
  local opt, now, protected, report, store, roots, seen, orphans, remove,
        c, id, entry, last, firstSeen, left, ok;

  opt := AM_GCOptions( arg );
  now := AM_Now();
  protected := Union( RecNames( AM_ReadPins() ), RecNames( AM_ReadOverrides() ) );
  report := rec( dryRun := opt.dryRun, removed := [], waiting := [],
                 failed := [] );

  for store in AM_GCStores() do
    roots := AM_GCRoots( store );
    seen := AM_ReadRecordFile( AM_OrphansPath( store ) );
    if not IsRecord( seen ) then
      seen := rec();
    fi;
    orphans := rec();
    remove := [];

    for c in Concatenation( AM_ScanStore( store, true ),
                            AM_StrayPayloads( store ) ) do
      if AM_PinKey( c.key.package, c.key.name ) in protected then
        continue;
      fi;
      id := AM_GCId( c.key );
      entry := rec( package := c.key.package, name := c.key.name,
                    sha256 := c.key.sha256, path := c.path );

      if IsBound( roots.( id ) ) and not IsBound( c.stray ) then
        if opt.unusedFor = fail then
          continue;
        fi;
        last := AM_LastUsed( store, c.key );
        if last <> fail and now - last >= opt.unusedFor * AM_SecondsPerDay then
          entry.reason := Concatenation( "unused for ",
              String( QuoInt( now - last, AM_SecondsPerDay ) ), " days" );
          Add( remove, [ entry, c ] );
        fi;
        continue;
      fi;

      if IsBound( seen.( id ) ) then
        firstSeen := seen.( id );
      else
        firstSeen := now;
      fi;
      orphans.( id ) := firstSeen;
      if IsBound( c.stray ) then
        entry.reason := "left by an interrupted install";
      else
        entry.reason := "no longer referenced";
      fi;

      left := firstSeen + opt.delay * AM_SecondsPerDay - now;
      if left > 0 then
        entry.daysLeft := QuoInt( left + AM_SecondsPerDay - 1,
                                  AM_SecondsPerDay );
        Add( report.waiting, entry );
      else
        Add( remove, [ entry, c ] );
      fi;
    od;

    # Written before anything is removed, so that an interrupted run loses
    # no first-seen time; and in a dry run too, so that the delay starts.
    AM_WriteRecordFile( AM_OrphansPath( store ), orphans );

    for c in remove do
      entry := c[1];
      if opt.dryRun then
        Add( report.removed, entry );
        continue;
      fi;
      if IsBound( c[2].stray ) then
        ok := AM_RemoveTree( entry.path );
      else
        ok := AM_RemoveOne( store, c[2].key, entry.path );
      fi;
      if ok then
        Add( report.removed, entry );
      else
        Add( report.failed, entry );
      fi;
    od;
  od;

  for entry in report.removed do
    if report.dryRun then
      Info( InfoArtifactManager, 1, "would remove ", entry.path, ": ",
            entry.reason );
    else
      Info( InfoArtifactManager, 1, "removed ", entry.path, ": ",
            entry.reason );
    fi;
  od;
  for entry in report.waiting do
    Info( InfoArtifactManager, 2, "keeping ", entry.path, " for another ",
          entry.daysLeft, " days: ", entry.reason );
  od;
  for entry in report.failed do
    Info( InfoArtifactManager, 1, "could not remove ", entry.path );
  od;
  if report.dryRun and not IsEmpty( report.removed ) then
    Info( InfoArtifactManager, 1, "nothing was removed; use ",
          "CollectArtifacts( rec( dryRun := false ) ) to remove these" );
  fi;

  return report;
end );
