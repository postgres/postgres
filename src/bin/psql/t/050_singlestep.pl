# Copyright (c) 2026, PostgreSQL Global Development Group

use strict;
use warnings FATAL => 'all';

use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use Time::HiRes qw(time usleep);

# Terminal EOF input is not supported by this test on Windows, and sending
# SIGINT on Windows terminates the test itself.
plan skip_all => 'this test is not supported on Windows'
  if $windows_os;
plan skip_all => 'IO::Pty is needed to run this test'
  unless eval { require IO::Pty; 1 };

my $node = PostgreSQL::Test::Cluster->new('main');
$node->init;
$node->start;
$node->safe_psql('postgres', 'CREATE TABLE step_log (t text)');

# Scripts used in the tests
my $multiline = $node->basedir . '/multiline.sql';
append_to_file(
	$multiline, qq{
INSERT INTO step_log VALUES (1);
INSERT INTO step_log VALUES (2);
INSERT INTO step_log VALUES (3);
});

my $confirm = qr/return to cancel[^\r\n]*\r?\n/;
my $ready = qr/ready> /;

# Send SIGINT to psql until the expected output appears.  psql prints
# a prompt just before it starts waiting for input, so a SIGINT
# immediately after the prompt appears can arrive before the wait has
# begun, and have no visible effect.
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
				$h->{stdout} = '';
				$h->{stderr} = '';
				$h->{timeout}->reset();
				return;
			}
			die "timed out waiting for $until" if $h->{timeout}->is_expired;
			usleep(10_000);
		}
	}
}

# Send EOF to psql until the expected output appears.  As above,
# if the EOF arrives immediately after the prompt is printed,
# it might not have the expected effect (because psql hasn't yet
# switched to a terminal mode that will recognize EOF).
sub eof_until
{
	my ($h, $until) = @_;
	$h->{timeout}->start();
	while (1)
	{
		$h->{stdin} .= "\004";
		my $retry_at = time() + 0.5;
		while (time() < $retry_at)
		{
			$h->{run}->pump_nb();
			if ($h->{stdout} =~ $until)
			{
				$h->{stdout} = '';
				$h->{stderr} = '';
				$h->{timeout}->reset();
				return;
			}
			die "timed out waiting for $until" if $h->{timeout}->is_expired;
			usleep(10_000);
		}
	}
}

# Single-step mode refuses to execute anything if the input is not a
# terminal.
my ($ret, $stdout, $stderr) = $node->psql(
	'postgres',
	"INSERT INTO step_log VALUES (1);\nSELECT 'after';\n",
	extra_params => ['--single-step']);
like(
	$stderr,
	qr/single-step mode is active but not a tty, skipping command: INSERT INTO step_log VALUES \(1\);/,
	'single-step mode without a terminal reports an error');
is($stdout, '', 'single-step mode without a terminal executes nothing');
is($node->safe_psql('postgres', 'SELECT count(*) FROM step_log'),
	'0', 'single-step mode without a terminal does not execute queries');

for my $with_readline (0, 1)
{
	next
	  if $with_readline
	  && ((!defined($ENV{with_readline}) || $ENV{with_readline} ne 'yes')
		|| defined($ENV{SKIP_READLINE_TESTS}));

	my $mode = $with_readline ? 'with readline' : 'without readline';
	my @psql_params = (
		'--single-step',
		'--pset' => 'pager=off',
		'--set' => 'PROMPT1=ready> ',
		$with_readline ? () : ('-n'));
	my $h =
	  $node->interactive_psql('postgres', extra_params => \@psql_params);
	$h->set_query_timer_restart();

	# Basic functionality.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	like(
		$h->query_until($confirm, "INSERT INTO step_log VALUES ('ok');\n"),
		qr/Single step mode: verify command\)\*+\/\r?\nINSERT INTO step_log VALUES \('ok'\);\r?\n/,
		"$mode: query is shown for confirmation");
	like($h->query_until($ready, "\n"),
		qr/INSERT 0 1/, "$mode: return executes the query");
	is($node->safe_psql('postgres', 'SELECT t FROM step_log'),
		'ok', "$mode: confirmed query was executed");

	# x skips the query.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm, "INSERT INTO step_log VALUES ('nope');\n");
	unlike($h->query_until($ready, "x\n"),
		qr/INSERT 0 1/, "$mode: x skips the query");
	is($node->safe_psql('postgres', 'SELECT t FROM step_log'),
		'', "$mode: skipped query was not executed");

	# Backslash commands are executed without confirmation.
	like(
		$h->query_until($ready, "\\echo no-confirmation\n"),
		qr/\r?\nno-confirmation\r?\n/,
		"$mode: backslash command is executed without confirmation");

	# An invalid response is reported, and the confirmation is asked again.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm, "INSERT INTO step_log VALUES ('ok');\n");
	like(
		$h->query_until($confirm, "foo\n"),
		qr/invalid response "foo"/,
		"$mode: invalid response is reported");
	like($h->query_until($ready, "\n"),
		qr/INSERT 0 1/,
		"$mode: return after asking again executes the query");
	is($node->safe_psql('postgres', 'SELECT t FROM step_log'),
		'ok', "$mode: query is executed on return when asked again");

	# In a script, x skips just one query, not the rest of the script.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm, "\\i $multiline\n");
	$h->query_until($confirm, "\n");     # Confirm first query
	$h->query_until($confirm, "x\n");    # Skip second query
	$h->query_until($ready, "\n");       # Confirm third query
	is($node->safe_psql('postgres', 'SELECT t FROM step_log'),
		"1\n3", "$mode: x in a script skips only the current query");

	# Ctrl-D at the confirmation of a query in a script.  The query should
	# not be executed, and the script should be stopped.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm, "\\i $multiline\n");
	eof_until($h, $ready);
	is($node->safe_psql('postgres', 'SELECT count(*) FROM step_log'),
		'0', "$mode: Ctrl-D stops the script");

	# Check that confirmation still works normally in another script
	# after Ctrl-D on the previous one.
	$h->query_until($confirm, "\\i $multiline\n");
	$h->query_until($confirm, "\n");     # Confirm first query
	$h->query_until($confirm, "x\n");    # Skip second query
	$h->query_until($ready, "\n");       # Confirm third query
	is($node->safe_psql('postgres', 'SELECT t FROM step_log'),
		"1\n3", "$mode: a later script accepts confirmation for each query");

	# The same cancellation must work for SQL entered interactively.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm,
		"INSERT INTO step_log VALUES (5); INSERT INTO step_log VALUES (6);\n"
	);
	eof_until($h, $ready);
	is($node->safe_psql('postgres', 'SELECT count(*) FROM step_log'),
		'0', "$mode: Ctrl-D cancels the rest of an interactive SQL line");
	$h->query_until($confirm, "SELECT 777;\n");
	like($h->query_until($ready, "\n"),
		qr/777\r?\n/, "$mode: the interactive session remains usable");

	# Interrupt at the single-step confirmation.
	$node->safe_psql('postgres', 'TRUNCATE step_log');
	$h->query_until($confirm, "INSERT INTO step_log VALUES ('interrupted');\n");
	interrupt_until($h, $ready);
	is($node->safe_psql('postgres', 'SELECT count(*) FROM step_log'),
		'0', "$mode: interrupt on single-step confirmation skips the query");
	$h->query_until($confirm, "SELECT 444;\n");
	like(
		$h->query_until($ready, "\n"),
		qr/444\r?\n/,
		"$mode: interrupt on single-step confirmation preserves the session");

	ok($h->quit, "$mode: psql exits normally");

	# EOF while reading a command must still end the interactive session.
	my $exit_session =
	  $node->interactive_psql('postgres', extra_params => \@psql_params);
	$exit_session->set_query_timer_restart();
	$exit_session->query_until(qr/synced\r\nready> /, "\\echo 'synced'\n");
	eof_until($exit_session, "");
	ok($exit_session->{run}->finish,
		"$mode: Ctrl-D at the command prompt still exits psql");
}

$node->stop;
done_testing();
