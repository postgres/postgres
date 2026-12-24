# Copyright (c) 2026, PostgreSQL Global Development Group

use strict;
use warnings FATAL => 'all';

use Carp;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use Time::HiRes qw(time usleep);

plan skip_all => 'sending SIGINT on Windows terminates the test itself'
  if $windows_os;
plan skip_all => 'IO::Pty is needed to run this test'
  unless eval { require IO::Pty; 1 };

my $node = PostgreSQL::Test::Cluster->new('main');
$node->init;

my $hba = $node->data_dir . '/pg_hba.conf';
my $old_hba = slurp_file($hba);
open(my $hba_fh, '>', $hba) or die "open $hba: $!";
print $hba_fh "local all interrupt_user scram-sha-256\n";
print $hba_fh $old_hba;
close($hba_fh) or die "close $hba: $!";

$node->start;
$node->safe_psql(
	'postgres', q{
CREATE TABLE log_table (t text);
CREATE ROLE interrupt_user LOGIN;
});

# Send SIGINT to psql until the expected output appears.  psql prints
# a prompt just before it starts waiting for input, so a SIGINT
# immediately after the prompt appears can arrive before the wait has
# begun, and have no visible effect.  Returns the output seen.
sub interrupt_until
{
	my ($h, $until) = @_;
	$h->{timeout}->start();
	while (1)
	{
		$h->{run}->signal('INT');
		my $retry_at = time() + 0.5;
		while (time() < $retry_at)
		{
			$h->{run}->pump_nb();
			if ($h->{stdout} =~ $until)
			{
				my $out = $h->{stdout};
				$h->{stdout} = '';
				$h->{stderr} = '';
				return $out;
			}
			die "timed out waiting for $until" if $h->{timeout}->is_expired;
			usleep(10_000);
		}
	}
}

my $check_query_cnt = 1;

# Run a simple query to check that the psql session still works
sub session_works
{
	my ($h, $prefix, $test) = @_;

	my $val = "works:" . $check_query_cnt++;
	my $query = "SELECT '$val';\n";
	my $expected = qr/\r?\n$val\r?\nready> /;

	# Issue the query
	$h->{timeout}->start();
	$h->{stdin} .= $query;

	# wait until we see the result and new prompt
	pump_until($h->{run}, $h->{timeout}, \$h->{stdout}, $expected);

	# clear out output for the next query
	my $out = $h->{stdout};
	$h->{stdout} = '';

	like($out, $expected, "$prefix: $test");
}

# Create a file with contents
sub write_to_file
{
	my ($filename, $str) = @_;
	open my $fh, ">", $filename
	  or croak "could not write \"$filename\": $!";
	print $fh $str;
	close $fh;
	return;
}

for my $with_readline (0, 1)
{
	next
	  if $with_readline
	  && ((!defined($ENV{with_readline}) || $ENV{with_readline} ne 'yes')
		|| defined($ENV{SKIP_READLINE_TESTS}));

	my $mode = $with_readline ? 'with readline' : 'without readline';
	my $h = $node->interactive_psql(
		'postgres',
		extra_params => [
			'--pset' => 'pager=off',
			'--set' => 'PROMPT1=ready> ',
			'--set' => 'PROMPT2=cont> ',
			$with_readline ? () : ('-n')
		]);
	$h->set_query_timer_restart();

	# Wait for psql to be idle at the prompt, so that the output of each
	# test below is predictable.
	$h->query_until(qr/synced\r\nready> /, "\\echo 'synced'\n");


	# The tests below interrupt psql at each of the places where it can be
	# waiting for input, and check that the session remains usable
	# afterwards.

	# The main prompt
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on the main prompt");

	# The continuation prompt.  The partially entered query should be
	# discarded.
	$h->query_until(qr/cont> /, "SELECT\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode,
		"interrupted continuation prompt discards the partial query");

	# \prompt in a script
	my $script_with_prompt = $node->basedir . '/script_with_prompt.sql';
	write_to_file($script_with_prompt, "\\prompt 'IN_SCRIPT: ' answer\n");

	$h->query_until(qr/IN_SCRIPT: /, "\\i $script_with_prompt\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on a \\prompt inside a script");

	# \prompt in a nested script.  The interrupt should abort the
	# enclosing script too.
	my $wrapper = $node->basedir . '/wrapper.sql';
	write_to_file(
		$wrapper, qq{
INSERT INTO log_table VALUES ('before');
\\i $script_with_prompt
INSERT INTO log_table VALUES ('after');
});

	$h->query_until(qr/IN_SCRIPT: /, "\\i $wrapper\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on a \\prompt in a nested script");
	is( $node->safe_psql('postgres', 'SELECT * FROM log_table'),
		'before',
		"$mode: interrupting prompt in nested script aborts enclosing script too"
	);

	# \i and \prompt on the same line in a script.  (Handling multiple
	# backslash commands on same line goes through a slightly
	# different codepath, and we've had bugs in it.)
	my $inner = $node->basedir . '/inner.sql';
	write_to_file($inner, "SELECT 111;\n");
	my $outer = $node->basedir . '/outer.sql';
	write_to_file($outer, "\\i $inner \\prompt 'OUTER: ' answer\n");

	$h->query_until(qr/OUTER: /, "\\i $outer\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode,
		"interrupt on a \\prompt inside a script after nested \\i");

	# \password and \prompt on the same line in a script
	my $password_script = $node->basedir . '/password_then_prompt.sql';
	write_to_file($password_script,
		"\\password interrupt_user \\prompt 'AFTER: ' answer\n");
	$h->query_until(qr/Enter new password for user "interrupt_user": /,
		"\\i $password_script\n");
	$h->query_until(qr/Enter it again: /, "test-password\n");
	$h->query_until(qr/AFTER: /, "test-password\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on a \\prompt after password input");

	# \prompt entered interactively
	$h->query_until(qr/\nVALUE: /, "\\prompt 'VALUE: ' answer\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on an interactive \\prompt");

	# \prompt entered interactively, after a partial query on the same
	# line.  The partial query should be discarded.
	$h->query_until(qr/\nVALUE: /, "SELECT \\prompt 'VALUE: ' answer\n");
	like(
		interrupt_until($h, qr/(?:cont|ready)> /),
		qr/ready> $/,
		"$mode: interrupt on \\prompt after a partial query shows ready prompt"
	);
	session_works($h, $mode,
		"interrupt on \\prompt after a partial query discards the query");

	# COPY FROM STDIN.  The COPY should be aborted.
	$node->safe_psql('postgres', 'TRUNCATE log_table');
	$h->query_until(qr/>> /, "COPY log_table FROM STDIN;\n");
	$h->query_until(qr/>> /, "1\n");
	$h->query_until(qr/>> /, "2\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on COPY FROM STDIN");

	is($node->safe_psql('postgres', 'SELECT COUNT(*) FROM log_table'),
		'0', "$mode: canceled COPY is rolled back");

	# \password.  The password should not be changed.
	$node->safe_psql('postgres', 'ALTER ROLE interrupt_user PASSWORD NULL');
	$h->query_until(qr/Enter new password for user "interrupt_user": /,
		"\\password interrupt_user\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode, "interrupt on interactive \\password");
	is( $node->safe_psql(
			'postgres',
			q{SELECT rolpassword IS NULL FROM pg_authid WHERE rolname = 'interrupt_user'}
		),
		't',
		"$mode: canceling password prompt leaves password unchanged");

	# Password prompt of \connect.  The old connection should be kept.
	$h->query_until(
		qr/Password for user interrupt_user: /,
		"\\connect postgres interrupt_user\n");
	interrupt_until($h, qr/ready> /);
	session_works($h, $mode,
		"interrupt on \\connect password prompt preserves the old connection"
	);

	ok($h->quit, "psql exits normally, $mode");
}

$node->stop;
done_testing();
