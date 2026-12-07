# Copyright (c) 2024-2026, PostgreSQL Global Development Group

# Test cross-encoding statistics import.

use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('node');
# Force UTF8 with a C locale so the encoding-mismatch path is exercised
# deterministically regardless of which locales the host provides.
$node->init(extra => [ '--encoding=UTF8', '--no-locale' ]);
$node->start;

$node->safe_psql('postgres', <<EOM);
CREATE EXTENSION postgres_fdw;
EOM

# Create a remote database with a different encoding.
$node->safe_psql('postgres', <<EOM);
CREATE DATABASE regression_eucjp
	TEMPLATE template0
	ENCODING 'EUC_JP'
	LC_COLLATE 'C'
	LC_CTYPE 'C';
EOM

# Create remote tables with/without column names containing non-ASCII
# characters.
$node->safe_psql('regression_eucjp', <<EOM);
SET client_encoding = 'UTF8';
CREATE TABLE orders_nonascii (
	"\x{756A}\x{53F7}" int, "\x{9867}\x{5BA2}" text,
	"\x{91D1}\x{984D}" int, "\x{65E5}\x{4ED8}" date);
CREATE TABLE orders_ascii (
	number int, customer text,
	amount int, date date);
INSERT INTO orders_nonascii
	SELECT g,
		   to_char(g % 100, 'FM00000'),
		   10000 + g % 100,
		   ('1970-01-01'::date + g / 100)::date
	FROM generate_series(0, 999) g;
INSERT INTO orders_ascii
	SELECT g,
		   to_char(g % 100, 'FM00000'),
		   10000 + g % 100,
		   ('1970-01-01'::date + g / 100)::date
	FROM generate_series(0, 999) g;
ANALYZE orders_nonascii;
ANALYZE orders_ascii;
EOM

# Create foreign tables referencing the remote tables.
my $port = $node->port;
my $host = $node->host;
$node->safe_psql('postgres', <<EOM);
SET client_encoding = 'UTF8';
CREATE SERVER eucjpsrv FOREIGN DATA WRAPPER postgres_fdw
	OPTIONS (host '$host', port '$port', dbname 'regression_eucjp');
ALTER SERVER eucjpsrv OPTIONS (ADD import_stats 'true');
CREATE USER MAPPING FOR CURRENT_USER SERVER eucjpsrv;
CREATE FOREIGN TABLE orders_nonascii (
	"\x{756A}\x{53F7}" int, "\x{9867}\x{5BA2}" text,
	"\x{91D1}\x{984D}" int, "\x{65E5}\x{4ED8}" date)
	SERVER eucjpsrv;
CREATE FOREIGN TABLE orders_ascii (
	number int, customer text,
	amount int, date date)
	SERVER eucjpsrv;
EOM

# Test that statistics import for foreign tables with remote column names
# containing non-ASCII characters falls back to sampling when the foreign
# server's encoding doesn't match the local one.
my ($ret, $stdout, $stderr) = $node->psql('postgres', <<EOM);
ANALYZE orders_nonascii;
EOM
is($ret, 0, 'ANALYZE exits successfully');
like(
	$stderr,
	qr/encoding "EUC_JP" of foreign server "eucjpsrv" differs from local encoding "UTF8"/,
	'statistics import falls back to sampling with a warning on encoding mismatch');

# Test that statistics import for foreign tables with remote column names
# containing ASCII characters only succeeds even when the foreign server's
# encoding doesn't match the local one.
($ret, $stdout, $stderr) = $node->psql('postgres', <<EOM);
SET client_min_messages = debug2;
ANALYZE orders_ascii;
EOM
is($ret, 0, 'ANALYZE exits successfully');
like(
	$stderr,
	qr/finished importing statistics for foreign table "public\.orders_ascii"/,
	'statistics import succeeds with a completion message');

$node->stop;
done_testing();
