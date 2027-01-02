# Copyright 2026 Open Rattle contributors
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# calls.pl STD: gives Linux's system calls a body for Windows, in a copy of `library/std` that the files of `windows` are
# already laid over. In src/os/linux.rt and src/intrinsics.rt, each declaration
#
#     #[system_call = "NAME"]
#     unsafe fn raw_NAME(..) -> isize;
#
# gets a call of the part of `std::os::windows` that `calls.txt` names for it, if that part defines it, or else -38, which is
# ENOSYS, or the refusal that `calls.txt` gives. All else stays: the wrappers and their contracts are Linux's own lines.

use strict;
use warnings;

my $std = shift // die "usage: calls.pl STD\n";

sub contents {
    my ($path) = @_;
    open my $file, '<', $path or die "calls.pl: $path: $!\n";
    local $/;
    return scalar <$file>;
}

# The first rule for a call counts.
my @rules;
for my $line (split /\n/, contents("$std/windows/calls.txt")) {
    $line =~ s/#.*//;
    push @rules, [split ' ', $line] if $line =~ /\S/;
}

sub area_of {
    my ($call) = @_;
    for my $rule (@rules) {
        my ($name, $area) = @$rule;
        my $pattern = join '.*', map { quotemeta } split /\*/, $name, -1;
        return $area if $call =~ /^$pattern$/;
    }
    return undef;
}

my %parts;

sub part {
    my ($area) = @_;
    return $parts{$area} if exists $parts{$area};
    my ($text, @left) = ('', "$std/src/os/windows/$area.rt", "$std/src/os/windows/$area");
    while (defined(my $path = shift @left)) {
        if (-d $path) { push @left, sort glob "$path/*" }
        elsif ($path =~ /\.rt$/ && -e $path) { $text .= contents($path) }
    }
    return $parts{$area} = $text;
}

# A `*mut` pointer may go where a `*const` one is declared, and a path is the same as its last name.
sub types_of {
    my @types;
    for my $parameter (grep { /\S/ } split /,/, $_[0]) {
        my (undef, $type) = split /:/, $parameter, 2;
        $type =~ s/\b(?:\w+::)+//g;
        $type =~ s/\*\s*mut\b/*const/g;
        $type =~ s/\s+//g;
        push @types, $type;
    }
    return join ',', @types;
}

sub defines {
    my ($area, $name, $parameters) = @_;
    my @found;
    my $text = part($area);
    while ($text =~ /pub unsafe fn \Q$name\E\(([^)]*)\)\s*->\s*([^{;]+?)\s*\{/g) { push @found, [$1, $2] }
    return 0 unless @found;
    die "calls.pl: ${area}::$name doesn't have the signature of the call, ($parameters) -> isize\n"
        if @found > 1 || $found[0][1] ne 'isize' || types_of($found[0][0]) ne types_of($parameters);
    return 1;
}

# An intrinsic's own body has `i_` before its name, and may be missing.
for (['src/os/linux.rt'], ['src/intrinsics.rt', 'i_']) {
    my ($original, @prefixes) = @$_;
    my $text = contents("$std/$original");
    my $answer = sub {
        my ($call, $parameters) = @_;
        my $area = area_of($call);
        return -38 unless defined $area;
        return -$1 if $area =~ /^refuse:(\d+)$/;
        for my $name ((map { "$_$call" } @prefixes), $call) {
            next unless defines($area, $name, $parameters);
            my $names = join ', ', map { /^\s*(\w+)\s*:/ } split /,/, $parameters;
            return "unsafe { crate::os::windows::${area}::$name($names) }";
        }
        return -38;
    };
    my $count = $text =~ s{([ \t]*)\#\[system_call\ =\ "([^"]+)"\]\n\1(pub\ )?unsafe\ fn\ (\w+)\(([^)]*)\)\s*->\s*isize;}
        {"$1" . ($3 // '') . "unsafe fn $4($5) -> isize {\n$1    " . $answer->($2, $5) . "\n$1}"}gex;
    (my $code = $text) =~ s{//.*}{}g;
    die "calls.pl: $original has a system call that this can't read\n" if !$count || $code =~ /system_call/;
    # The file may be a link to another's.
    unlink "$std/$original";
    open my $file, '>', "$std/$original" or die "calls.pl: $std/$original: $!\n";
    print $file $text;
    close $file or die "calls.pl: $std/$original: $!\n";
}
