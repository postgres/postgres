use strict;
use warnings;

our $config;

$config->{"tap_tests"} = 1;
$config->{"asserts"}   = 1;

# This file is loaded with do(), which swallows errors raised with die(),
# therefore report errors and exit instead.

# Set up by the CI workflow, see "Setup OpenSSL" in pg-ci.yml
if (!$ENV{PG_CI_OPENSSL_DIR})
{
	print STDERR "PG_CI_OPENSSL_DIR is not set\n";
	exit 1;
}
$config->{"openssl"} = $ENV{PG_CI_OPENSSL_DIR};
$config->{"perl"}    = "c:/strawberry/perl/";

# Use the python installation found in PATH
my $python_prefix = `python -c "import sys; print(sys.prefix)"`;
chomp $python_prefix;
if (!$python_prefix)
{
	print STDERR "could not determine python installation\n";
	exit 1;
}
$config->{"python"} = $python_prefix;

1;
