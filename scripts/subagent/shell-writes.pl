#!/usr/bin/env perl
# The files a shell command writes to, as far as its text says them: the worker guard (scripts/subagent/guard.sh, header,
# "Shell writes") judges each one. Reads the command on stdin and prints, in the order of the text, one line per finding:
#   w<TAB><file>   the target of an output redirect, a file of `tee` or `sed -i`, or the target of `cp` or `mv`
#   d<TAB><file>   the same for a target that can only be a directory (`cp -t <dir>`)
#   c<TAB><dir>    a `cd`, so that the caller can tell where a relative path behind it leads
# A word with a variable, a substitution, a glob or a brace list is no readable name and is left out, and so is what a script, `xargs` or
# another program writes. Not a shell: quotes, escapes, comments, here-documents, `[[ ]]`, `(( ))`, `$( )`, backticks and
# `bash -c '<text>'` are followed; text that is no complete command gives what was read up to there. Its cases are in guard.sh --self-test.
use strict;
use warnings;

my $HOME = $ENV{HOME} // '';

sub out { my ($kind, $word) = @_; print "$kind\t$word\n" unless $word =~ /[\t\n]/; }

# The text between the opening bracket before $$pos and its closing one; $$pos ends behind that one.
sub nested {
    my ($s, $pos) = @_;
    my ($depth, $start, $n) = (1, $$pos, length $$s);
    while ($$pos < $n) {
        my $c = substr($$s, $$pos++, 1);
        if ($c eq '\\') { $$pos++ }
        elsif ($c eq "'") { my $e = index($$s, "'", $$pos); $$pos = $e < 0 ? $n : $e + 1 }
        elsif ($c eq '(') { $depth++ }
        elsif ($c eq ')') { return substr($$s, $start, $$pos - 1 - $start) if --$depth == 0 }
    }
    return substr($$s, $start);
}

# One word at $$pos: [value, readable].
sub word {
    my ($s, $pos) = @_;
    my ($w, $ok, $n) = ('', 1, length $$s);
    my $start = $$pos;
    my $subst = sub { # behind a `$` or a backtick, in or outside double quotes
        my $c = shift;
        $ok = 0;
        if ($c eq '`') {
            my $e = index($$s, '`', $$pos);
            $e = $n if $e < 0;
            scan(substr($$s, $$pos, $e - $$pos));
            $$pos = $e + 1;
        } elsif (substr($$s, $$pos, 1) eq '(') {
            $$pos++;
            my $arithmetic = substr($$s, $$pos, 1) eq '(';
            my $text = nested($s, $pos);
            scan($text) unless $arithmetic;
        } elsif (substr($$s, $$pos, 1) eq '{') {
            my $e = index($$s, '}', $$pos);
            $$pos = $e < 0 ? $n : $e + 1;
        }
    };
    while ($$pos < $n) {
        my $c = substr($$s, $$pos, 1);
        last if $c =~ /[\s;&|<>()]/;
        $$pos++;
        if ($c eq '\\') {
            my $next = substr($$s, $$pos++, 1);
            $w .= $next unless $next eq "\n";
        } elsif ($c eq "'") {
            my $e = index($$s, "'", $$pos);
            $e = $n if $e < 0;
            $w .= substr($$s, $$pos, $e - $$pos);
            $$pos = $e + 1;
        } elsif ($c eq '"') {
            while ($$pos < $n && (my $q = substr($$s, $$pos++, 1)) ne '"') {
                if ($q eq '\\' && substr($$s, $$pos, 1) =~ /[\$`"\\\n]/) { my $e = substr($$s, $$pos++, 1); $w .= $e unless $e eq "\n" }
                elsif ($q eq '$' || $q eq '`') { $subst->($q) }
                else { $w .= $q }
            }
        } elsif ($c eq '$' || $c eq '`') { $subst->($c) }
        else {
            $ok = 0 if $c =~ /[*?\[{]/;
            $w .= $c;
        }
    }
    if ($ok && substr($$s, $start, 1) eq '~') {
        if ($HOME ne '' && $w =~ m{^~(/|$)}) { $w =~ s/^~/$HOME/ } else { $ok = 0 }
    }
    return [$w, $ok];
}

# The files of `tee`, `sed -i`, `cp` and `mv`, a `cd`, and the text of a shell's -c.
sub command {
    my @w = @_;
    while (@w) { # what may stand before the command's name
        my $first = $w[0][0];
        if ($first =~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/ || $first =~ /^(?:if|then|elif|else|while|until|do|!|\{|time|command|builtin|exec|nohup|env)$/
            || $first =~ m{(?:^|/)heavy-run\.sh$}) { shift @w } else { last }
    }
    return unless @w;
    my $name = (shift @w)->[0];
    $name =~ s{.*/}{};
    my $file = sub { my ($kind, $word) = @_; out($kind, $word->[0]) if $word && $word->[1] && $word->[0] ne '' };
    if ($name eq 'cd' || $name eq 'pushd') { $file->('c', $w[0]); return }
    if ($name =~ /^(?:ba|z|da)?sh$/) {
        for my $i (0 .. $#w - 1) { if ($w[$i][0] =~ /^-[a-z]*c$/) { scan($w[$i + 1][0]) if $w[$i + 1][1]; last } last if $w[$i][0] !~ /^-/ }
        return;
    }
    return unless $name =~ /^(?:tee|sed|gsed|cp|mv)$/;
    my (@files, $target, $inplace, $script);
    my $options = 1;
    for (my $i = 0; $i < @w; $i++) {
        my $word = $w[$i];
        my $text = $word->[0];
        if (!$options || $text !~ /^-./) { push @files, $word; next }
        if ($text eq '--') { $options = 0; next }
        if ($name =~ /sed$/) {
            if ($text =~ /^-[nErsuzal]*i/ || $text =~ /^--in-place/) {
                $inplace = 1;
                $i++ if $text =~ /^-[nErsuzal]*i$/ && $i < $#w && $w[$i + 1][0] eq '' && $w[$i + 1][1]; # BSD: -i ''
            } elsif ($text =~ /^-[nErsuzal]*[ef]$/ || $text =~ /^--(?:expression|file)$/) { $script = 1; $i++ }
            elsif ($text =~ /^-[nErsuzal]*[ef]./ || $text =~ /^--(?:expression|file)=/) { $script = 1 }
        } elsif ($name ne 'tee') {
            if ($text =~ /^--target-directory=(.+)/) { $target = [$1, $word->[1]] }
            elsif ($text =~ /^-[A-Za-z]*t$/ || $text eq '--target-directory') { $target = $w[++$i] }
        }
    }
    if ($name eq 'tee') { $file->('w', $_) for @files }
    elsif ($name =~ /sed$/) {
        return unless $inplace;
        shift @files unless $script;
        $file->('w', $_) for @files;
    }
    elsif ($target) { $file->('d', $target) }
    elsif (@files > 1) { $file->('w', $files[-1]) }
}

sub scan {
    my ($s) = @_;
    my ($pos, $n) = (0, length $s);
    my (@words, @here);
    my $end = sub { command(@words); @words = () };
    my $begins = sub { !@words || $words[-1][0] =~ /^(?:if|then|elif|else|while|until|do|!|\{)$/ };
    while ($pos < $n) {
        my $c = substr($s, $pos, 1);
        if ($c eq "\n") {
            $end->();
            $pos++;
            for my $doc (splice @here) { # the text of the here-documents that this line opened
                my ($delimiter, $tabs) = @$doc;
                while ($pos < $n) {
                    my $e = index($s, "\n", $pos);
                    $e = $n if $e < 0;
                    my $line = substr($s, $pos, $e - $pos);
                    $pos = $e + 1;
                    $line =~ s/^\t+// if $tabs;
                    last if $line eq $delimiter;
                }
            }
        } elsif ($c =~ /\s/) { $pos++ }
        elsif ($c eq '\\' && substr($s, $pos + 1, 1) eq "\n") { $pos += 2 }
        elsif ($c eq '#') { my $e = index($s, "\n", $pos); $pos = $e < 0 ? $n : $e }
        elsif ($begins->() && substr($s, $pos, 2) eq '((') { $pos += 2; nested(\$s, \$pos); $pos++ }
        elsif ($begins->() && substr($s, $pos) =~ /^\[\[\s/) { my $e = index($s, ']]', $pos); $pos = $e < 0 ? $n : $e + 2 }
        elsif (substr($s, $pos) =~ /^(\d*)<<<|^(\d*)<<(-?)/) {
            my $string = defined $1;
            my $tabs = $3;
            $pos += length $&;
            $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/;
            my $word = word(\$s, \$pos);
            push @here, [$word->[0], $tabs] unless $string;
        }
        elsif (substr($s, $pos) =~ /^(?:\d*|&)>(?:>|\||&)?|^\d*<>/) {
            my $operator = $&;
            $pos += length $operator;
            next if substr($s, $pos, 1) eq '('; # >(...)
            $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/;
            my $word = word(\$s, \$pos);
            next if $operator =~ />&$/ && $word->[0] =~ /^(?:\d+-?|-)$/; # a file descriptor
            out('w', $word->[0]) if $word->[1] && $word->[0] ne '';
        }
        elsif ($c =~ /[;&|()]/) { $end->(); $pos++ }
        elsif ($c eq '<') { $pos++; next if substr($s, $pos, 1) =~ /[(&]/; $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/; word(\$s, \$pos) }
        else { push @words, word(\$s, \$pos) }
    }
    $end->();
}

local $/;
scan(scalar(<STDIN>) // '');
