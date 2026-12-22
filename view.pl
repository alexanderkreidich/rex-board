#!/usr/bin/env perl
# view.pl N FILE CAPTION STILL [FILE CAPTION STILL ...]: shows the N-th of these pictures and videos in this terminal as Kitty
# graphics, in every pixel that fits. The board opens it in a layer over itself. STILL is for a video where ffmpeg is missing.
use strict;
use warnings;
use File::Basename 'dirname';
use File::Path 'remove_tree';
use MIME::Base64 'encode_base64';
use Time::HiRes 'time';

my $FPS = 30;
my ($at, @items) = @ARGV;
my @list;
while (my @x = splice @items, 0, 3) { push @list, { file => $x[0], caption => $x[1], still => $x[2] } }
$at--;

# The files the terminal reads. A viewer that was killed leaves them; the next one takes them away.
my $temp = ($ENV{TMPDIR} || '/tmp') =~ s{/$}{}r . '/rex-board-view-';
for (glob "\Q$temp\E*") { remove_tree($_) if /-(\d+)$/ && !kill 0, $1 }
$temp .= $$;
mkdir $temp, 0700 or die "$temp: $!";

my ($shown, $id, $input, $note, $opened, $resized, $player, @later) = (undef, 0, '', '', time);
$| = 1;
binmode STDOUT;
system 'stty', 'raw', '-echo';
print "\e[?25l\e[?7l\e[?1000h\e[?1006h"; # no cursor, no wrapping, the mouse
$SIG{$_} = sub { exit } for qw(HUP INT TERM PIPE);
$SIG{WINCH} = sub { $resized = 1 };
END { kill 'TERM', $player if $player; print "\e_Ga=d,d=A,q=2\e\\\e[?1000l\e[?1006l\e[?25h"; system 'stty', 'sane'; remove_tree($temp) if $temp }

sub room { # rows, columns, and a cell's width and height
  my $size = pack 'S4';
  ioctl STDOUT, $^O eq 'darwin' ? 0x40087468 : 0x5413, $size;
  my ($rows, $columns, $w, $h) = unpack 'S4', $size;
  return ($rows || 24, $columns || 80, $w ? $w / $columns : 8, $h ? $h / $rows : 16);
}

sub event { # the next key or answer of the terminal, or '' after so many seconds
  return shift @later if @later;
  my $until = time + shift;
  while (1) {
    if ($resized) { $resized = 0; return 'resize' }
    return $1 eq 'OK' ? 'drawn' : "error $1" if $input =~ s/^\e_G[^;]*;([^\e]*)\e\\//;
    if ($input =~ s/^\e\[<(\d+);\d+;\d+([Mm])//) { return 'click' if $1 == 0 && $2 eq 'm' && time - $opened > 0.5; next } # not a double click's second
    return { C => 'right', D => 'left' }->{$1} // 'other' if $input =~ s/^\e[\[O][\d;?]*([A-Za-z~])//;
    return $1 if $input =~ s/^([^\e])//;
    my $wait = $input ? 0.05 : $until - time; # an escape alone is the key, once nothing follows it
    vec(my $ready = '', 0, 1) = 1;
    if ($wait > 0 && select($ready, undef, undef, $wait) > 0) { sysread(STDIN, $input, 65536, length $input) or exit }
    elsif ($input && !$resized) { $input = ''; return 'esc' }
    elsif (time >= $until) { return '' }
  }
}

sub status { # the last line
  my ($rows, $columns) = room();
  my $item = $list[$at];
  my $keys = join '   ', 'esc close', @list > 1 ? '←→ ' . ($at + 1) . '/' . @list : (), video($item) ? 'space play, pause' : (), 'o open in its app';
  my $text = $note || $item->{caption};
  utf8::decode($_) for $text, $keys;
  my $free = $columns - length($keys) - 4;
  $text = $free > 1 ? substr($text, 0, $free - 1) . '…' : '' if length $text > $free;
  my $line = sprintf "\e[%d;1H\e[2K \e[35m%s\e[0m%s\e[2m%s\e[0m", $rows, $text, ' ' x ($columns - length($text) - length($keys) - 2), $keys;
  utf8::encode($line);
  print $line;
}

sub size { unpack 'N2', substr shift, 16 } # a PNG's width and height

sub video { shift->{file} =~ /\.(mp4|mov|m4v|webm|gif)$/i }

sub place { # puts what the terminal reads from a file in the middle; `$shown` has it for a new size
  my ($file, $w, $h, $sharp) = @{ $shown = [@_] };
  my ($rows, $columns, $cw, $ch) = room();
  my $scale = $columns * $cw / $w;
  $scale = ($rows - 2) * $ch / $h if ($rows - 2) * $ch / $h < $scale;
  $scale = $scale >= 2 ? 2 : 1 if $sharp && $scale > 1; # a picture stays sharp: its own pixels, or each of them twice
  my $across = int($w * $scale / $cw) || 1;
  my $down = $across * $cw * $h / $w / $ch;
  my $was = $id;
  $id = $id == 1 ? 2 : 1; # the new one comes over the old one, so nothing flickers
  printf "\e[%d;%dH\e_Ga=T,C=1,i=%d,z=%d,f=100,t=f%s;%s\e\\", 1 + int(($rows - 2 - $down) / 2), 1 + int(($columns - $across) / 2), $id, $id,
    $scale == 1 ? '' : ",c=$across", encode_base64($file, '');
  my @keys = splice @later;
  my $answer;
  while (($answer = event(3)) !~ /^(drawn|error.*|)$/) { push @keys, $answer } # the terminal has read the file once it answers
  @later = @keys;
  print "\e_Ga=d,d=I,i=$was,q=2\e\\" if $was;
  if ($answer =~ /^error (.*)/) { $note = "can't be shown: $1"; status() }
}

sub act { # a key that means the same everywhere
  my $key = shift;
  exit if $key eq 'esc' || $key eq 'q' || $key eq 'click' || $key eq "\x03";
  if ($key eq 'left' && $at > 0) { $at--; die "next\n" }
  if ($key eq 'right' && $at < $#list) { $at++; die "next\n" }
  if ($key eq 'resize') { print "\e[2J"; status(); place(@$shown) if $shown }
  if ($key eq 'o') {
    $note = 'opening …';
    status();
    open my $said, '-|', 'sh', '-c', 'exec sh "$0" "$@" 2>&1', dirname(__FILE__) . '/open.sh', $list[$at]{file}, $ENV{REX_BLOCK} // '';
    ($note) = map { chomp; $_ } <$said>;
    status();
  }
}

sub picture {
  my $file = shift;
  open my $in, '<:raw', $file or return $note = "no file $file";
  read $in, my $head, 24;
  if ($head !~ /^\x89PNG/) { # the terminal reads only PNG
    my $png = "$temp/picture.png";
    unlink $png;
    for my $tool (['sips', '-s', 'format', 'png', $file, '--out', $png], ['magick', $file, $png], ['convert', $file, $png], ['ffmpeg', '-i', $file, $png]) {
      system 'sh', '-c', '"$@" > /dev/null 2>&1 < /dev/null', 'sh', @$tool;
      last if -s $png;
    }
    open $in, '<:raw', $file = $png or return $note = 'no sips, ImageMagick or ffmpeg to read it';
    read $in, $head, 24;
  }
  place($file, size($head), 1);
}

sub play {
  my $file = shift;
  my ($rows, $columns, $cw, $ch) = room();
  my $fit = sprintf 'fps=%d,scale=w=min(iw\,%d):h=min(ih\,%d):force_original_aspect_ratio=decrease', $FPS, $columns * $cw, ($rows - 2) * $ch;
  no warnings 'exec';
  $player = open my $frames, '-|', 'ffmpeg', '-v', 'quiet', '-nostdin', '-i', $file, '-an', '-vf', $fit, '-f', 'image2pipe', '-c:v', 'png', '-compression_level', 0, '-pix_fmt', 'rgb24', '-'
    or return $note = 'no ffmpeg to play it here: o opens it in its app';
  binmode $frames;
  my ($n, $paused, $start, $late) = (0, 0);
  my $draw = sub {
    my $png = "$temp/frame" . $n % 2 . '.png';
    open my $out, '>:raw', $png or die "$png: $!";
    print $out $_[0];
    close $out;
    place($png, size($_[0]));
  };
  while (defined(my $frame = do { local $/ = "IEND\xAEB\x60\x82"; <$frames> })) { # up to a PNG's end
    my $due = ($start //= time) + $n++ / $FPS;
    if (time > $due + 1 / $FPS) { $late = $frame; next }
    while (1) {
      my $key = event($paused ? 3600 : $due > time ? $due - time : 0);
      if ($key eq ' ' || $key eq 'o') {
        $paused = $key eq 'o' || !$paused;
        $start = time - ($n - 1) / $FPS;
        $due = time;
      }
      act($key);
      last if $key eq '' && !$paused;
    }
    $late = undef;
    $draw->($frame);
  }
  $draw->($late) if $late; # it ends on its last frame
  close $frames;
  $player = undef;
  $note = "ffmpeg can't play it: o opens it in its app" unless $n;
}

while (1) {
  my $item = $list[$at];
  ($note, $shown) = ('', undef);
  print "\e[2J\e_Ga=d,d=A,q=2\e\\";
  status();
  eval {
    video($item) ? play($item->{file}) : picture($item->{file});
    picture($item->{still}) if $note && $item->{still};
    status() if $note;
    while (1) {
      my $key = event(3600);
      act($key);
      last if $key eq ' ' && video($item);
    }
  };
  die $@ if $@ && $@ ne "next\n";
  kill 'TERM', $player if $player;
  $player = undef;
}
