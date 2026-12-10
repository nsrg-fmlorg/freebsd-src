#!/usr/bin/perl
# regress-check.pl MODE DIR TAG: the failures of tests/sys/acl under the
# draft-06 switches (DIR/regress-TAG-NN.err of regress.sh) that the run
# with the switches as before (DIR/regress-NN.err) did not have, and that
# are not accounted for.  Accounted for: a getfacl line that differs only by the
# 'e' or 'E' that ZFS's mode entries now carry (6.3, 8.3.1), and with
# MODE m0 (vfs.zfs.acl_mode_old=0) an ls -l line that differs only in its
# rwx bits (10.5), not in its "+".  A failed mv is never.  Prints each one
# not accounted for and their number.
use strict;
my ($mode, $dir, $tag) = @ARGV;
my ($cmd, $seen, $bad) = ('', 0, 0);
my (%ref, $t);
sub strip {
	my $s = shift;
	$s =~ s/(:[-rwxpDdaARWcCos]{14})[eE]{1,2}(?=:)/$1/g;	# short form
	$s =~ s,/(read|write)_ext_attrs(?=[/:]),,g;		# verbose
	$s =~ s/\s+//g;
	$s
}
sub done { if ($cmd ne '' && !$seen) { print "unexplained: $cmd\n"; $bad++ } $cmd = '' }
for $t (qw(00 01 02 03 04)) {
	open(my $r, "<", "$dir/regress-$t.err") or die "$dir/regress-$t.err";
	while (<$r>) { $ref{"$t $1"} = 1 if /^(\[\d+\]) .* -- failed$/ }
	close($r);
	open(my $f, "<", "$dir/regress-$tag-$t.err") or die "$dir/regress-$tag-$t.err";
	while (<$f>) {
	chomp;
	if (/^(\[\d+\]) \$ (.*) -- (ok|failed)$/) {
		my ($n, $c, $r) = ($1, $2, $3);
		done();
		next if $r ne 'failed' || $ref{"$t $n"};
		$cmd = "$t.sh $c"; $seen = 0;
		if ($cmd =~ /^\S+ mv /) { print "mv failed: $cmd\n"; $bad++; $seen = 1 }
		next;
	}
	next if $cmd eq '' || !/ != /;
	my ($g, $w) = split / != /, $_, 2;
	$seen = 1;
	next if strip($g) eq strip($w);
	if ($mode eq 'm0' && $cmd =~ /^\S+ ls / && (($g =~ /\+\s*$/) == ($w =~ /\+\s*$/))) { next }
	print "differs: $cmd: $g != $w\n"; $bad++;
}
	done();
	close($f);
}
print "not accounted for: $bad\n";
