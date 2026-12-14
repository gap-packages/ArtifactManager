#
# ArtifactManager: Download, verify, and manage external data artifacts for GAP packages
#
# gc.gd: removing artifacts nothing needs any more.
#

#############################################################################
##
##  Internals.
##

# Record that <decl> came from a manifest, so that its artifacts stay roots
# in a session that cannot see the package.  Once per manifest and session.
DeclareGlobalFunction( "AM_RecordRoot" );

# The artifacts <store> must keep, as a record whose component names are
# AM_GCId values.
DeclareGlobalFunction( "AM_GCRoots" );
