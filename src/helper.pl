#!/usr/bin/perl
# Helper line for the phone app, TCP 5999. One text command per line, one reply line.
#   state                         -> ok orient= w= h= lid=closed|mirror|open ready= ime=abc|other viewers=N locked=0|1 other=0|1 console=0|1 user=<short name> name=<base64 full name> v=3
#   geom <portrait|landscape> <long> <short>   (points)  -> ok
#   paste <base64 utf-8>          -> ok   (puts the text on the clipboard; the app then sends Cmd+V)
#   log <text>                    -> ok   (appended to client.log)
# Who may talk to it: this Mac, private networks (home/office LAN, Tailscale and other 100.64/10
# addresses, link-local) and any address listed in ~/.palmtop/allow (one per line). The public
# internet is refused. "paste" is taken only from an address that is connected to Screen Sharing
# at that moment, i.e. one that has already been through the Mac's own login.
use strict; use warnings;
use IO::Socket::INET; use IO::Select; use MIME::Base64; use Time::HiRes qw(time);
my $D = "$ENV{HOME}/.palmtop";
$ENV{LANG} = 'en_US.UTF-8'; $ENV{LC_CTYPE} = 'UTF-8';
$| = 1; $SIG{PIPE} = 'IGNORE';

sub allowed {
    my ($p) = @_;
    if ($p =~ /^(\d+)\.(\d+)\.\d+\.\d+$/) {
        my ($a, $b) = ($1, $2);
        return 1 if $a == 127 || $a == 10 || ($a == 192 && $b == 168) || ($a == 172 && $b >= 16 && $b <= 31)
                 || ($a == 100 && $b >= 64 && $b <= 127) || ($a == 169 && $b == 254);
    }
    if (open(my $f, '<', "$D/allow")) { while (<$f>) { s/#.*//; s/\s+//g; if (length && $_ eq $p) { close $f; return 1 } } close $f }
    return 0;
}
# This address has a Screen Sharing connection open right now.
sub sharing {
    my ($p) = @_;
    for (`netstat -an -p tcp 2>/dev/null`) { return 1 if /[.]5900\s+\Q$p\E[.]\d+\s+ESTABLISHED/ }
    return 0;
}
sub seen { if (open(my $o, '>', "$D/seen")) { close $o } }
# A sleeping display draws nothing, so a newly made screen would stay blank for the app: wake it (at most every 20 s).
my $woke = 0;
sub wake { return if time - $woke < 20; $woke = time; system('/usr/bin/caffeinate -u -t 2 >/dev/null 2>&1 &') }
sub slurp { my $t = ''; if (open(my $f, '<', $_[0])) { local $/; $t = <$f> // ''; close $f } $t =~ s/\s+$//; $t }
sub put { my ($p, $t) = @_; if (open(my $o, '>', "$p.tmp")) { print $o "$t\n"; close $o; rename "$p.tmp", $p } }
sub note { print scalar(localtime), " @_\n" }

my ($ime, $ime_at, $viewers, $viewers_at) = ('abc', 0, 0, 0);
sub ime {
    if (time - $ime_at > 1) {
        my $t = `defaults read com.apple.HIToolbox AppleSelectedInputSources 2>/dev/null`;
        $ime = ($t =~ /"Input Mode"|InputSourceKind" = "Input Mode"/ || $t =~ /Korean|Hangul|Japanese|Kotoeri|SCIM|TCIM|Pinyin/) ? 'other' : 'abc';
        $ime_at = time;
    }
    $ime;
}
my ($locked, $locked_at) = (0, 0);
# The login window is up (screen locked): the only thing to do there is type the password.
sub locked {
    if (time - $locked_at > 1) {
        my $t = `/usr/sbin/ioreg -n Root -d1 2>/dev/null`;
        $locked = ($t =~ /"CGSSessionScreenIsLocked"\s*=\s*Yes/) ? 1 : 0; $locked_at = time;
    }
    $locked;
}
my ($other, $other_at) = (0, 0);
# Another account holds the screen (fast user switching): our session is in the background, where
# new displays never come up, so the app would get a stale, wrong-shaped picture.
sub other {
    if (time - $other_at > 5) {
        my $u = `/usr/bin/stat -f%Su /dev/console 2>/dev/null`; chomp $u;
        my $me = getpwuid($<);
        $other = ($u ne '' && $u ne 'root' && $u ne $me) ? 1 : 0; $other_at = time;
    }
    $other;
}
# 0 when this login session is not the one on the Mac's real screen (a remote-only session, or one
# pushed to the background): the phone-shaped display cannot attach there.
my ($console, $console_at) = (1, 0);
sub console {
    if (time - $console_at > 5) {
        (my $dir = $0) =~ s{/[^/]*$}{};
        my $o = `"$dir/palmtopd" session 2>/dev/null`;
        $console = ($o =~ /console=0/) ? 0 : 1; $console_at = time;
    }
    $console;
}
# Whose session this helper runs in: the app types the saved password into the lock screen only for that account.
my @pw = getpwuid($<);
(my $me_short = $pw[0] // '') =~ s/\s//g;
my $me_full = encode_base64($pw[6] // '', '');
sub viewers {
    if (time - $viewers_at > 1) {
        my $n = 0; for (`netstat -an -p tcp 2>/dev/null`) { $n++ if /[.]5900\s/ && /ESTABLISHED/ }
        $viewers = $n; $viewers_at = time;
    }
    $viewers;
}

# Clipboard: remember what was there, put it back shortly after the last paste.
my ($saved, $last_set, $restore_at);
sub clip_get { my $t = `pbpaste 2>/dev/null`; defined $t ? $t : '' }
sub clip_set { open(my $p, '|-', 'pbcopy') or return 0; binmode $p; print $p $_[0]; close $p; 1 }
sub tick {
    return unless defined $restore_at && time >= $restore_at;
    clip_set($saved) if length $saved && clip_get() eq $last_set;
    undef $saved; undef $restore_at;
}

sub handle {
    my ($line, $peer) = @_;
    seen() if $line eq 'state' || $line =~ /^geom /;
    wake() if $line eq 'state' || $line =~ /^geom /;
    if ($line eq 'state') {
        my $st = slurp("$D/state") || 'orient=landscape w=0 h=0 lid=unknown ready=0';
        return "ok $st ime=" . ime() . " viewers=" . viewers() . " locked=" . locked() . " other=" . other() . " console=" . console() . " user=" . $me_short . " name=" . $me_full . " v=3";
    }
    if ($line =~ /^geom (portrait|landscape) (\d{3,4}) (\d{3,4})$/) {
        put("$D/geom", "$1 $2 $3"); note("$peer geom $1 $2 $3"); return 'ok';
    }
    if ($line =~ /^(portrait|landscape)$/) {      # the older mac-rotate app
        my @g = split ' ', slurp("$D/geom");
        put("$D/geom", "$1 " . ($g[1] || 1170) . " " . ($g[2] || 540)); note("$peer $1"); return 'ok';
    }
    if ($line =~ /^paste ([A-Za-z0-9+\/=]+)$/) {
        return 'err not connected' unless sharing($peer);
        my $t = decode_base64($1);
        $saved = clip_get() unless defined $saved;
        return 'err clipboard' unless clip_set($t);
        $last_set = $t; $restore_at = time + 2.5;
        return 'ok';
    }
    if ($line =~ /^log (.{0,2000})$/) {
        if (open(my $o, '>>', "$D/client.log")) { print $o scalar(localtime), " $peer $1\n"; close $o }
        return 'ok';
    }
    return 'err unknown';
}

my $srv = IO::Socket::INET->new(LocalPort => 5999, Listen => 8, ReuseAddr => 1) or die "listen: $!\n";
my $sel = IO::Select->new($srv);
my (%buf, %peer);
note("helper v3 listening");
while (1) {
    for my $h ($sel->can_read(0.25)) {
        if ($h == $srv) {
            my $c = $srv->accept or next;
            my $p = $c->peerhost // '';
            if (allowed($p)) { $sel->add($c); $buf{$c} = ''; $peer{$c} = $p }
            else { note("refused $p"); close $c }
            next;
        }
        my $n = sysread($h, my $chunk, 65536);
        if (!$n) { $sel->remove($h); delete $buf{$h}; delete $peer{$h}; close $h; next }
        $buf{$h} .= $chunk;
        if (length $buf{$h} > 1_000_000) { $sel->remove($h); delete $buf{$h}; delete $peer{$h}; close $h; next }
        while ($buf{$h} =~ s/^([^\n]*)\n//) {
            my $l = $1; $l =~ s/\r$//;
            my $r = eval { handle($l, $peer{$h}) } // 'err internal';
            syswrite($h, "$r\n");
        }
    }
    tick();
}
