{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit pgversion;

{** The PGUI version string, so a program can report the version it built
  against. `PGUIVersion` is generated into pgversion.inc from the VERSION file
  and the git tag; see the Makefile. An installed or vendored copy carries the
  version it was built at. The name avoids the unit's own, which Pascal would
  read as a duplicate since it ignores case. }

{$mode objfpc}{$H+}

interface

const
{$I pgversion.inc}

implementation

end.
