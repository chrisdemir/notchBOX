# Loads nooksi's media helper into the system perl. See MediaBridge/.
use strict;
use DynaLoader;
my $library = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $symbol = DynaLoader::dl_find_symbol($library, "nooksi_media_bridge_run") or die "missing symbol";
my $run = DynaLoader::dl_install_xsub("main::run", $symbol);
&$run();
