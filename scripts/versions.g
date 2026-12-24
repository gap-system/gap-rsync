# Write the versions of GAP and all loadable packages to the file VERSIONS.
LoadAllPackages();
SetPrintFormattingStatus("*stdout*", false);
loaded := GAPInfo.PackagesLoaded;;
versions := List(RecNames(loaded), name -> loaded.(name){[3, 2]});;
SortBy(versions, v -> LowercaseString(v[1]));
PrintTo("VERSIONS", "GAPVersion := \"", GAPInfo.Version, "\";\n",
  "PackageVersions := ", versions, ";\n\n");
Print(Length(versions), " packages are loadable\n");
QUIT;
