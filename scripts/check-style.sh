#!/bin/zsh
# Fails when a view sets its own gaps, corners, shadows, fonts, colors or timing. Those live in Sources/Talus/Style.swift, and docs/design-system.md explains them.
set -euo pipefail
cd "${0:h}/.."
perl -0777 -e '
    # each rule: what it finds, and what to use in its place
    my @rules = (
        [qr/\.padding\([^()]*?(?<![\w.])-?[\d.]*[1-9][\d.]*/, "use a step of Space"],
        [qr/\.padding\((?:\)|\.\w+\)|\[[^\]]*\]\))/, "name a step of Space"],
        [qr/\b\w*[sS]pacing: *[\d.]*[1-9]/, "use a step of Space"],
        [qr/\bcornerRadius: *[\d.]/, "use a step of Radius"],
        [qr/\.shadow\(/, "use lift()"],
        [qr/\.font\((?!\.(?:dialogTitle|heading|small|symbol)\b)/, "use dialogTitle, heading, small or symbol"],
        [qr/\.animation\(\s*\.(?!quick\b)/, "use quick"],
        [qr/(?:\.|Color\.)(?:orange|yellow|red|green)\b(?!\w)/, "use a role such as keyframe or guide"],
    );
    my $bad = 0;
    for my $file (@ARGV) {
        open my $in, "<", $file or die "$file: $!"; my $text = <$in>;
        my $say = sub { my ($at, $why) = @_; my $line = 1 + (substr($text, 0, $at) =~ tr/\n//);
            my ($what) = substr($text, $at) =~ /^([^\n]{1,60})/; print "$file:$line: $why: $what\n"; $bad++ };
        for my $r (@rules) { while ($text =~ /$r->[0]/g) { $say->($-[0], $r->[1]) } }
        # sizes sit on the same grid of 4 points
        while ($text =~ /\.frame\(((?:[^()]|\([^()]*\))*)\)/g) {
            my ($at, $args) = ($-[0], $1);
            for my $n ($args =~ /(?<![\w.])(\d+(?:\.\d+)?)/g) { $say->($at, "$n is not a multiple of 4") if $n > 2 && $n / 4 != int($n / 4) }
        }
    }
    print $bad ? "$bad values are outside the design system.\n" : "Every view uses the design system.\n"; exit($bad ? 1 : 0);
' Sources/Talus/{App,Controls,Editors,Insert,Labs,LandIcons,Navigation,Output,Overlays,Window}.swift
