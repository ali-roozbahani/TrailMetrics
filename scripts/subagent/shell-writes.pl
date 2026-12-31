#!/usr/bin/env perl
# The files a shell command writes to, as far as its text says them: the worker guard (scripts/subagent/guard.sh, header,
# "Shell writes") judges each one. Reads the command on stdin and prints, in the order of the text, one line per finding:
#   w<TAB><file>   the target of an output redirect, a file of `tee` or `sed -i`, or the target of `cp` or `mv`
#   d<TAB><file>   the same for a target that can only be a directory (`cp -t <dir>`)
#   c<TAB><dir>    a `cd`, so that the caller can tell where a relative path behind it leads
#   u<TAB><text>   one of these whose name is spelled so that it is not read: `$'...'`, a `~` that is not the home directory, or a tab or a
#                  line break in the name, or a `cd` whose folder is not read (a variable, a glob, `-`); the caller refuses it
#   l<TAB><text>   a command that makes a link (`ln`, `link`, `cp -l`, `cp -s`): a later write through it cannot be judged
# A word with a variable, a substitution, a glob or a brace list is no readable name and is left out, and so is what a script, `xargs` or
# another program writes: `dd`, `install`, `touch`, `truncate`, a `w` inside a sed script, a command behind `timeout` or behind an option
# of `env` or `command` (`command -p ln`), and text piped into a shell. Not a shell: quotes, escapes, comments, `[[ ]]`, `(( ))`, `${ }`,
# `$( )`, backticks, `<( )`, here-documents (their substitutions, and the whole text when the line starts a shell), `eval '<text>'` and
# `bash -c '<text>'` are followed; text that is no complete command gives what was read up to there. Its cases are in guard.sh
# --self-test.
use strict;
use warnings;

my $HOME = $ENV{HOME} // '';
my $shell_started = 0; # a command read since it was last reset is a shell, which may read its input as a script

sub out {
    my ($kind, $word) = @_;
    $kind = 'u' if $word =~ s/[\t\n]/ /g;
    print "$kind\t$word\n";
}

# Prints a finding for a word: under $kind when it is readable, as `u` when it is spelled oddly, else (a variable, a glob) nothing.
sub report {
    my ($kind, $word) = @_;
    return unless $word;
    if ($word->[2]) { out('u', $word->[0]) } elsif ($word->[1] && $word->[0] ne '') { out($kind, $word->[0]) }
}

# The text from $$pos to the bracket that closes $open (`(` or `{`), which was read before it; $$pos ends behind that bracket.
sub nested {
    my ($s, $pos, $open) = @_;
    my $close = $open eq '(' ? ')' : '}';
    my ($depth, $start, $n) = (1, $$pos, length $$s);
    while ($$pos < $n) {
        my $c = substr($$s, $$pos++, 1);
        if ($c eq '\\') { $$pos++ }
        elsif ($c eq "'") { my $e = index($$s, "'", $$pos); $$pos = $e < 0 ? $n : $e + 1 }
        elsif ($c eq '"') { quoted($s, $pos) }
        elsif ($c eq '$' && substr($$s, $$pos, 1) =~ /^([({])$/) { my $inner = $1; $$pos++; nested($s, $pos, $inner) }
        elsif ($c eq $open) { $depth++ }
        elsif ($c eq $close) { return substr($$s, $start, $$pos - 1 - $start) if --$depth == 0 }
    }
    return substr($$s, $start);
}

# Moves $$pos behind the double quote that closes the one before it.
sub quoted {
    my ($s, $pos) = @_;
    while ($$pos < length $$s) {
        my $c = substr($$s, $$pos++, 1);
        if ($c eq '"') { return }
        elsif ($c eq '\\') { $$pos++ }
        elsif ($c eq '$' && substr($$s, $$pos, 1) =~ /^([({])$/) { my $inner = $1; $$pos++; nested($s, $pos, $inner) }
    }
}

# Reads what stands behind a `$` or a backtick ($c) at $$pos, and the commands in it.
sub substitution {
    my ($s, $pos, $c) = @_;
    if ($c eq '`') {
        my $start = $$pos;
        while ($$pos < length $$s && substr($$s, $$pos, 1) ne '`') { $$pos += substr($$s, $$pos, 1) eq '\\' ? 2 : 1 }
        (my $text = substr($$s, $start, $$pos - $start)) =~ s/\\([`\\\$])/$1/g;
        $$pos++;
        scan($text);
    } elsif (substr($$s, $$pos, 1) eq '(') {
        $$pos++;
        my $text = nested($s, $pos, '(');
        my $behind = 1;
        my $inner = $text =~ /^\(/ ? nested(\$text, \$behind, '(') : '';
        if ($inner ne '' && $behind == length $text) { substitutions($inner) } else { scan($text) } # $(( )) or $( )
    } elsif (substr($$s, $$pos, 1) eq '{') {
        $$pos++;
        substitutions(nested($s, $pos, '{'));
    }
}

# The commands in the substitutions of a text that is no command itself (arithmetic, a here-document).
sub substitutions {
    my ($text) = @_;
    my $pos = 0;
    while ($pos < length $text) {
        my $c = substr($text, $pos++, 1);
        if ($c eq '\\') { $pos++ }
        elsif ($c eq '$' || $c eq '`') { substitution(\$text, \$pos, $c) }
    }
}

# One word at $$pos: [value, readable, oddly spelled].
sub word {
    my ($s, $pos) = @_;
    my ($w, $ok, $n, $odd) = ('', 1, length $$s, 0);
    my $start = $$pos;
    my $subst = sub { $ok = 0; substitution($s, $pos, shift) }; # in or outside double quotes
    while ($$pos < $n) {
        my $c = substr($$s, $$pos, 1);
        last if $c =~ /[\s;&|<>()]/;
        $$pos++;
        if ($c eq '\\') {
            my $next = substr($$s, $$pos++, 1);
            $w .= $next unless $next eq "\n";
        } elsif ($c eq '$' && substr($$s, $$pos, 1) eq "'") { # $'...' has escapes of its own
            my $start = ++$$pos;
            while ($$pos < $n && substr($$s, $$pos, 1) ne "'") { $$pos += substr($$s, $$pos, 1) eq '\\' ? 2 : 1 }
            $w .= substr($$s, $start, $$pos - $start);
            $$pos++;
            $odd = 1;
        } elsif ($c eq '$' && substr($$s, $$pos, 1) eq '"') { # $"..." is read as "..."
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
    if (substr($$s, $start, 1) eq '~') {
        if ($HOME ne '' && $w =~ m{^~(/|$)}) { $w =~ s/^~/$HOME/ } else { $odd = 1 }
    }
    return [$w, $ok && !$odd, $odd];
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
    my $file = \&report;
    if ($name eq 'cd' || $name eq 'pushd') { 
        shift @w while @w && $w[0][0] =~ /^-./;
        if (!@w) { out('c', $HOME) if $name eq 'cd' }
        elsif ($w[0][1] && $w[0][0] ne '-') { $file->('c', $w[0]) }
        else { out('u', "$name $w[0][0]") }
        return;
    }
    if ($name eq 'ln' || $name eq 'link') { out('l', join ' ', $name, map { $_->[0] } @w); return }
    if ($name eq 'eval') {
        my ($odd) = grep { $_->[2] } @w;
        if ($odd) { report('w', $odd) } elsif (!grep { !$_->[1] } @w) { scan(join ' ', map { $_->[0] } @w) }
        return;
    }
    if ($name =~ /^(?:ba|z|da)?sh$/) {
        $shell_started = 1;
        for (my $i = 0; $i < $#w; $i++) {
            my $text = $w[$i][0];
            if ($text =~ /^-[A-Za-z]*c[A-Za-z]*$/) { if ($w[$i + 1][1]) { scan($w[$i + 1][0]) } else { report('w', $w[$i + 1]) if $w[$i + 1][2] } last }
            if ($text =~ /^[-+][A-Za-z]*[oO]$/) { $i++ } elsif ($text !~ /^[-+]/) { last }
        }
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
            if ($text =~ /^-[bnErsuzal]*i/ || $text =~ /^--in-place/) {
                $inplace = 1;
                $i++ if $text =~ /^-[bnErsuzal]*i$/ && $i < $#w && $w[$i + 1][0] eq '' && $w[$i + 1][1]; # BSD: -i ''
            } elsif ($text =~ /^-[bnErsuzal]*[ef]$/ || $text =~ /^--(?:expression|file)$/) { $script = 1; $i++ }
            elsif ($text =~ /^-[bnErsuzal]*[ef]./ || $text =~ /^--(?:expression|file)=/) { $script = 1 }
        } elsif ($name ne 'tee') {
            if ($text =~ /^--target-directory=(.+)/) { $target = [$1, $word->[1], $word->[2]] }
            elsif ($text =~ /^--(?:link|symbolic-link)$/ || $text =~ /^-[A-Za-su-z]*[ls]/) { out('l', "$name $text") if $name eq 'cp' }
            elsif ($text =~ /^-[A-Za-su-z]*t(.+)$/) { $target = [$1, $word->[1], $word->[2]] }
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
    my (@words, @here, @strings);
    my $end = sub { command(@words); @words = () };
    my $begins = sub { !@words || $words[-1][0] =~ /^(?:if|then|elif|else|while|until|do|!|\{)$/ };
    while ($pos < $n) {
        my $c = substr($s, $pos, 1);
        if ($c eq "\n") {
            $end->();
            $pos++;
            my $script = $shell_started;
            for my $doc (splice @here) { # the text of the here-documents that this line opened
                my ($delimiter, $tabs, $literal) = @$doc;
                my $text = '';
                while ($pos < $n) {
                    my $e = index($s, "\n", $pos);
                    $e = $n if $e < 0;
                    my $line = substr($s, $pos, $e - $pos);
                    $pos = $e + 1;
                    $line =~ s/^\t+// if $tabs;
                    last if $line eq $delimiter;
                    $text .= "$line\n";
                }
                if ($script) { scan($text) } elsif (!$literal) { substitutions($text) }
            }
            if ($script) { scan($_) for splice @strings }
            @strings = ();
            $shell_started = 0;
        } elsif ($c =~ /\s/) { $pos++ }
        elsif ($c eq '\\' && substr($s, $pos + 1, 1) eq "\n") { $pos += 2 }
        elsif ($c eq '#') { my $e = index($s, "\n", $pos); $pos = $e < 0 ? $n : $e }
        elsif ($begins->() && substr($s, $pos, 2) eq '((') {
            my $behind = $pos + 2;
            my $text = nested(\$s, \$behind, '(');
            if (substr($s, $behind, 1) eq ')') { substitutions($text); $pos = $behind + 1 } else { $pos++ } # else two subshells
        }
        elsif ($begins->() && substr($s, $pos) =~ /^\[\[\s/) {
            $pos += 2;
            while ($pos < $n) {
                if (substr($s, $pos) =~ /^\]\](?![^\s;&|)])/) { $pos += 2; last }
                if (substr($s, $pos, 1) =~ /[\s;&|<>()]/) { $pos++ } else { word(\$s, \$pos) }
            }
        }
        elsif (substr($s, $pos) =~ /^(\d*)<<<|^(\d*)<<(-?)/) {
            my $string = defined $1;
            my $tabs = $3;
            $pos += length $&;
            $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/;
            my $start = $pos;
            my $word = word(\$s, \$pos);
            if ($string) { push @strings, $word->[0] if $word->[1] }
            else { push @here, [$word->[0], $tabs, substr($s, $start, $pos - $start) =~ /['"\\]/] }
        }
        elsif (substr($s, $pos, 2) =~ /^[<>]\($/) { # <( ) and >( )
            $pos += 2;
            scan(nested(\$s, \$pos, '('));
            push @words, ['', 0];
        }
        elsif (substr($s, $pos) =~ /^(?:\d*|&)>(?:>|\||&)?|^\d*<>/) {
            my $operator = $&;
            $pos += length $operator;
            $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/;
            my $word = word(\$s, \$pos);
            next if $operator =~ />&$/ && $word->[0] =~ /^(?:\d+-?|-)$/; # a file descriptor
            report('w', $word);
        }
        elsif ($c =~ /[;&|()]/) { $end->(); $pos++ }
        elsif ($c eq '<') { $pos++; next if substr($s, $pos, 1) eq '&'; $pos++ while substr($s, $pos, 1) =~ /^[ \t]$/; word(\$s, \$pos) }
        else { push @words, word(\$s, \$pos) }
    }
    $end->();
    if ($shell_started) { scan($_) for splice @strings }
}

local $/;
scan(scalar(<STDIN>) // '');
