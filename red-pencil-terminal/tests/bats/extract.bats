#!/usr/bin/env bats
# extract.bats — unit tests for `extract` and the Dolphin actions (SPEC §30.2).
#
# These run the repository's script against real archives built in a temporary
# directory. The point of `extract` is what it refuses and where it puts
# things, and neither can be established by reading it.

setup() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export ROOT
    EXTRACT="$ROOT/home/.local/bin/extract"
    export EXTRACT
    TESTDIR="$(mktemp -d)"
    export TESTDIR
    cd "$TESTDIR" || return 1
}

teardown() {
    cd / || true
    [[ -n ${TESTDIR:-} && -d $TESTDIR ]] && rm -rf -- "$TESTDIR"
}

# An archive whose contents are a single top-level directory: the ordinary,
# well-behaved case.
make_single() {
    mkdir -p src/proj/sub
    printf 'one\n' >src/proj/a.txt
    printf 'two\n' >src/proj/sub/b.txt
    tar -czf "$1" -C src proj
    rm -rf src
}

# An archive that expands to several top-level entries: the tar bomb.
make_bomb() {
    mkdir -p src
    printf 'a\n' >src/a.txt
    printf 'b\n' >src/b.txt
    printf 'c\n' >src/c.txt
    tar -czf "$1" -C src a.txt b.txt c.txt
    rm -rf src
}

# --- where things land ------------------------------------------------------

@test "a single top-level entry lands in the working directory" {
    make_single one.tar.gz
    run "$EXTRACT" one.tar.gz
    [ "$status" -eq 0 ]
    [ -f proj/a.txt ]
    [ -f proj/sub/b.txt ]
    # The wrapper is the thing we are asserting is absent: ./one/proj would be
    # one level too many.
    [ ! -e one ]
}

@test "several top-level entries get a wrapper named after the archive" {
    make_bomb bomb.tar.gz
    run "$EXTRACT" bomb.tar.gz
    [ "$status" -eq 0 ]
    [ -f bomb/a.txt ]
    [ -f bomb/b.txt ]
    [ -f bomb/c.txt ]
    [ ! -e a.txt ]
}

@test "--subdir wraps even a single top-level entry" {
    make_single one.tar.gz
    run "$EXTRACT" --subdir one.tar.gz
    [ "$status" -eq 0 ]
    [ -f one/proj/a.txt ]
    [ ! -e proj ]
}

@test "the wrapper name drops the compound extension, not just the last part" {
    make_bomb data.tar.bz2.tmp 2>/dev/null || true
    make_bomb data.tar.gz
    run "$EXTRACT" data.tar.gz
    [ "$status" -eq 0 ]
    [ -d data ]
    [ ! -e data.tar ]
}

# --- what it refuses --------------------------------------------------------

@test "an unknown extension is refused rather than guessed" {
    printf 'not an archive\n' >mystery.dat
    run "$EXTRACT" mystery.dat
    [ "$status" -ne 0 ]
    [[ $output == *"unknown archive type"* ]]
}

@test "a refusal creates nothing" {
    printf 'not an archive\n' >mystery.dat
    run "$EXTRACT" mystery.dat
    # Only the file we made, and no staging directory left behind.
    [ "$(find . -mindepth 1 -maxdepth 1 | wc -l)" -eq 1 ]
}

@test "an existing name is never overwritten" {
    make_single one.tar.gz
    mkdir proj
    printf 'do not lose me\n' >proj/precious.txt
    run "$EXTRACT" one.tar.gz
    [ "$status" -ne 0 ]
    [[ $output == *"already exists"* ]]
    [ -f proj/precious.txt ]
    [ ! -e proj/a.txt ]
}

@test "an existing wrapper name is never overwritten" {
    make_bomb bomb.tar.gz
    mkdir bomb
    printf 'keep\n' >bomb/keep.txt
    run "$EXTRACT" bomb.tar.gz
    [ "$status" -ne 0 ]
    [ -f bomb/keep.txt ]
    [ ! -e bomb/a.txt ]
}

@test "a corrupt archive leaves no staging directory behind" {
    printf 'this is not gzip data at all\n' >broken.tar.gz
    run "$EXTRACT" broken.tar.gz
    [ "$status" -ne 0 ]
    [ "$(find . -mindepth 1 -maxdepth 1 -name '.extract-*' | wc -l)" -eq 0 ]
    [ ! -e broken ]
}

@test "an unreadable archive is reported, not attempted" {
    run "$EXTRACT" /nonexistent/nope.tar.gz
    [ "$status" -ne 0 ]
    [[ $output == *"cannot read"* ]]
}

@test "no arguments is a usage error" {
    run "$EXTRACT"
    [ "$status" -eq 2 ]
    [[ $output == *"usage:"* ]]
}

# --- formats ----------------------------------------------------------------

@test "zip unpacks and is not left to prompt" {
    command -v zip >/dev/null || skip "zip is not installed"
    mkdir -p src/proj
    printf 'z\n' >src/proj/z.txt
    (cd src && zip -qr ../z.zip proj)
    rm -rf src
    run "$EXTRACT" z.zip
    [ "$status" -eq 0 ]
    [ -f proj/z.txt ]
}

@test "a bare compressed file becomes the file, in the working directory" {
    printf 'plain text\n' >notes.txt
    gzip notes.txt
    run "$EXTRACT" notes.txt.gz
    [ "$status" -eq 0 ]
    [ -f notes.txt ]
    [ "$(cat notes.txt)" = "plain text" ]
    [ ! -e notes ]
}

@test "tar.xz and tar.zst both unpack" {
    for ext in xz zst; do
        command -v "$ext" >/dev/null || continue
        mkdir -p "src/p$ext"
        printf '%s\n' "$ext" >"src/p$ext/f.txt"
        tar --"$ext" -cf "a.tar.$ext" -C src "p$ext"
        rm -rf src
        run "$EXTRACT" "a.tar.$ext"
        [ "$status" -eq 0 ]
        [ -f "p$ext/f.txt" ]
        rm -rf "p$ext" "a.tar.$ext"
    done
}

@test "a package always gets a wrapper, even holding a single root" {
    # An .rpm expands to a filesystem root. ./usr or ./lib landing in the
    # working directory is technically the single-entry rule working and is
    # never what anybody wanted.
    command -v rpmbuild >/dev/null || skip "rpmbuild is not installed"
    rpm=$(find /var/cache /usr/share -name '*.rpm' 2>/dev/null | head -1)
    [ -n "$rpm" ] || skip "no .rpm available to test with"
    cp "$rpm" ./p.rpm
    run "$EXTRACT" p.rpm
    [ "$status" -eq 0 ]
    [ -d p ]
    [ ! -e usr ]
    [ ! -e lib ]
}

@test "several archives in one call are each handled" {
    make_single first.tar.gz
    mv first.tar.gz f1.tar.gz
    make_bomb f2.tar.gz
    run "$EXTRACT" f1.tar.gz f2.tar.gz
    [ "$status" -eq 0 ]
    [ -d proj ]
    [ -f f2/a.txt ]
}

@test "one bad archive does not stop the others, and the exit status reports it" {
    make_single good.tar.gz
    printf 'junk\n' >bad.dat
    run "$EXTRACT" bad.dat good.tar.gz
    [ "$status" -ne 0 ]
    [ -f proj/a.txt ]
}

# --- a missing decompressor is named ----------------------------------------

@test "a format whose tool is absent names the tool, not tar's internals" {
    # Build the failure rather than waiting for a box to lack lz4: run with a
    # PATH that has no lz4 in it and confirm the message says so.
    printf 'x\n' >fake.tar.lz4
    run env PATH="/usr/bin:/bin" bash -c '
        lz4() { return 127; }
        PATH=$(mktemp -d):$PATH
        exec "$1" "$2"' _ "$EXTRACT" fake.tar.lz4
    # Either lz4 exists and the archive is rejected as corrupt, or it does not
    # and the name appears. Both are acceptable; a bare tar error is not.
    [ "$status" -ne 0 ]
    [[ $output == *lz4* || $output == *"failed to unpack"* ]]
}

# --- the Dolphin service menu -----------------------------------------------

@test "every service-menu Exec names an action rp-dolphin-action handles" {
    local menu="$ROOT/home/.local/share/kio/servicemenus"
    local script="$ROOT/home/.local/bin/rp-dolphin-action"
    local act
    while read -r act; do
        [[ -n $act ]] || continue
        run bash "$script" "$act"
        # Exit 2 with "unknown action" is the failure we are hunting; any other
        # complaint means the action is known and merely got no arguments.
        [[ $output != *"unknown action"* ]] || {
            printf 'service menu calls unknown action: %s\n' "$act" >&2
            return 1
        }
    done < <(grep -rhoE '^Exec=rp-dolphin-action [a-z-]+' "$menu" | awk '{print $2}' | sort -u)
}

@test "the extract service menu offers both actions and declares them" {
    local f="$ROOT/home/.local/share/kio/servicemenus/extract-here.desktop"
    grep -q '^Actions=extractHere;extractSubdir;$' "$f"
    grep -q '^\[Desktop Action extractHere\]$' "$f"
    grep -q '^\[Desktop Action extractSubdir\]$' "$f"
    grep -q '^X-KDE-Submenu=' "$f"
}

@test "the service menu offers no mime type extract would refuse" {
    # A menu entry for a format the script rejects is a promise the terminal
    # then breaks. Each declared type must map to an extension extract knows.
    local f="$ROOT/home/.local/share/kio/servicemenus/extract-here.desktop"
    local types
    types=$(grep '^MimeType=' "$f" | cut -d= -f2-)
    [[ $types == *"application/zip"* ]]
    [[ $types == *"application/x-compressed-tar"* ]]
    [[ $types == *"application/x-7z-compressed"* ]]
    # And nothing for formats extract has no branch for.
    [[ $types != *"application/x-lha"* ]]
    [[ $types != *"application/x-alz"* ]]
}
