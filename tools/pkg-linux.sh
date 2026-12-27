#!/bin/sh
# wiscokit: install the kit's Linux tools from a list on stdin (rendered from packages/linux.json by the chezmoi
# script run_onchange_after_packages.sh.tmpl, or by `kitx pkg`). POSIX sh: it runs before PowerShell is there.
#
# A line a tool, fields split by spaces ("-" for none):
#   apt <name> <package> <cmds,comma,joined>
#   rel <name> <into: bin|deb|fonts> <url> <sha256> <version> <bin> <cmds>
#   off <name> <why, the rest of the line>
# It prints a line a tool: "<name>: ok", "<name>: installed", "<name>: couldn't: <cause>" (or "would install"
# with KIT_PKG_DRY=1, which changes nothing), and exits 1 when any couldn't.
#
# A tool that is on the PATH and was not put there by the kit (a site's own install) is left alone: "ok: not the
# kit's". The kit's own releases carry a stamp (the sha256 installed) in ~/.local/share/wiscokit/pkg/, so a moved
# pin installs again.
# apt waits up to KIT_APT_LOCK_WAIT seconds (default 600) for another apt to let go of its lock: a machine just
# booted runs its own updates (unattended-upgrades) for minutes, and the first apply meets them.
# KIT_SUDO (default "sudo") and KIT_PKG_STATE (default ~/.local/share/wiscokit/pkg) are for the tests.
set -u
dry=${KIT_PKG_DRY:-}
sudo_=${KIT_SUDO-sudo}
state=${KIT_PKG_STATE:-$HOME/.local/share/wiscokit/pkg}
lock_wait=${KIT_APT_LOCK_WAIT:-600}
bindir=$HOME/.local/bin
fontdir=$HOME/.local/share/fonts/wiscokit
failed=0
tmp=$(mktemp -d) || { echo "wiscokit: pkg: make a temporary folder: mktemp failed" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT

say() { printf '%s\n' "$*"; }
couldnt() { say "$1: couldn't: $2"; failed=1; }

# which <cmds>: the first of the comma-joined commands on the PATH, or nothing
which_() {
    [ "$1" = - ] && return 1
    old_ifs=$IFS; IFS=,
    for c in $1; do
        IFS=$old_ifs
        p=$(command -v "$c" 2>/dev/null) && { printf '%s' "$p"; return 0; }
    done
    IFS=$old_ifs; return 1
}

apt_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }

apt_names=''; apt_pkgs=''; apt_cmds=''
rel_lines=''
while IFS= read -r line; do
    case $line in ''|'#'*) continue ;; esac
    set -f; set -- $line; set +f
    case $1 in
        apt) [ $# -eq 4 ] || { echo "wiscokit: pkg: read the list: apt line needs 4 fields: $line" >&2; exit 2; }
             if apt_installed "$3"; then say "$2: ok"
             elif p=$(which_ "$4"); then say "$2: ok: not the kit's ($p)"
             else apt_names="$apt_names $2"; apt_pkgs="$apt_pkgs $3"; fi ;;
        rel) [ $# -eq 8 ] || { echo "wiscokit: pkg: read the list: rel line needs 8 fields: $line" >&2; exit 2; }
             rel_lines="$rel_lines
$line" ;;
        off) n=$2; shift 2; say "$n: off: $*" ;;
        *) echo "wiscokit: pkg: read the list: no kind '$1'" >&2; exit 2 ;;
    esac
done

# the release pins download with curl: a bare server image has none, so it joins the apt install
if [ -n "$rel_lines" ] && ! which_ curl >/dev/null; then
    for p in curl ca-certificates; do
        apt_installed "$p" || { apt_names="$apt_names $p"; apt_pkgs="$apt_pkgs $p"; }
    done
fi

# a release in a zip needs unzip: a bare server image has none, so it joins the apt install
case $rel_lines in *.zip\ *)
    if ! which_ unzip >/dev/null; then
        apt_installed unzip || { apt_names="$apt_names unzip"; apt_pkgs="$apt_pkgs unzip"; }
    fi ;;
esac

# apt: one update and one install for every missing package (sudo asks once; its timestamp covers the rest)
if [ -n "$apt_pkgs" ]; then
    if [ -n "$dry" ]; then
        for n in $apt_names; do say "$n: would install (apt)"; done
    else
        log=$tmp/apt.log
        # shellcheck disable=SC2086
        if $sudo_ env DEBIAN_FRONTEND=noninteractive apt-get -o "DPkg::Lock::Timeout=$lock_wait" update -q >"$log" 2>&1 &&
           $sudo_ env DEBIAN_FRONTEND=noninteractive apt-get -o "DPkg::Lock::Timeout=$lock_wait" install -y -q --no-install-recommends $apt_pkgs >>"$log" 2>&1; then
            for n in $apt_names; do say "$n: installed"; done
        else
            cause=$(grep -E '^(E|W): ' "$log" | tail -1)
            [ -n "$cause" ] || cause=$(tail -1 "$log")
            set -f; set -- $apt_pkgs; set +f
            for n in $apt_names; do
                if apt_installed "$1"; then say "$n: installed"; else couldnt "$n" "apt-get: $cause"; fi
                shift
            done
        fi
    fi
fi

# release pins: download, check the sha256, put in place
fetch() { # fetch <name> <url> <sha256> <file>
    if ! out=$(curl -fsSL --connect-timeout 20 --max-time 900 -o "$4" "$2" 2>&1); then
        couldnt "$1" "download $2: $(printf '%s' "$out" | tail -1)"; return 1
    fi
    got=$(sha256sum "$4" | cut -d' ' -f1)
    [ "$got" = "$3" ] || { couldnt "$1" "the download's sha256 is $got, the pin says $3"; return 1; }
}

unpack() { # unpack <archive> <dir> [<glob>]: only the files the glob names when given; on failure $why says why
    mkdir -p "$2"
    case $1 in
        *.tar.gz|*.tgz) set -- "$1" "$2" z "${3:-}" ;;
        *.tar.xz) set -- "$1" "$2" J "${3:-}" ;;
        *.zip) if [ -n "${3:-}" ]; then unzip -q "$1" "$3" -d "$2" 2>"$tmp/unpack.err"; else unzip -q "$1" -d "$2" 2>"$tmp/unpack.err"; fi
               rc=$?; why=$(tail -1 "$tmp/unpack.err"); return $rc ;;
        *) why='not an archive the kit knows'; return 1 ;;
    esac
    if [ -n "$4" ]; then tar -x"$3"f "$1" -C "$2" --wildcards "$4" 2>"$tmp/unpack.err"; else tar -x"$3"f "$1" -C "$2" 2>"$tmp/unpack.err"; fi
    rc=$?; why=$(grep -v 'Exiting with failure' "$tmp/unpack.err" | tail -1); return $rc
}

old_ifs=$IFS
IFS='
'
for line in $rel_lines; do
    IFS=$old_ifs
    [ -n "$line" ] || continue
    set -f; set -- $line; set +f
    name=$2 into=$3 url=$4 sha=$5 version=$6 bin=$7 cmds=$8
    stamp=$state/$name
    case $into in
        bin) target=$bindir/${bin##*/} ;;
        deb) target=$(which_ "$cmds") || target='' ;;
        fonts) target=$fontdir/$name ;;
        *) echo "wiscokit: pkg: read the list: $name: no place '$into'" >&2; exit 2 ;;
    esac
    present=''
    if [ "$into" = fonts ]; then [ -n "$(ls -A "$target" 2>/dev/null)" ] && present=1
    else [ -n "$target" ] && [ -x "$target" ] && present=1; fi
    if [ -n "$present" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$sha" ]; then say "$name: ok"; continue; fi
    if [ ! -f "$stamp" ] && p=$(which_ "$cmds") && [ "$p" != "$bindir/${bin##*/}" ]; then
        say "$name: ok: not the kit's ($p)"; continue
    fi
    if [ -n "$dry" ]; then say "$name: would install $version ($into)"; continue; fi
    # one tool's download at a time: the last one's is gone before the next comes (a /tmp with a quota per user
    # holds only so much: the font archive unpacked beside the .debs didn't fit there)
    work=$tmp/rel; rm -rf "$work"; mkdir -p "$work"
    file=$work/${url##*/}
    fetch "$name" "$url" "$sha" "$file" || continue
    case $into in
        bin)
            src=$file
            if [ "${bin##*/}" != "${url##*/}" ]; then
                unpack "$file" "$work/x" || { couldnt "$name" "unpack ${url##*/}: $why"; continue; }
                src=$work/x/$bin
            fi
            [ -f "$src" ] || { couldnt "$name" "no $bin in ${url##*/}"; continue; }
            mkdir -p "$bindir" && install -m 0755 "$src" "$bindir/${bin##*/}" || { couldnt "$name" "copy to $bindir"; continue; } ;;
        deb)
            log=$work/$name.log
            if ! $sudo_ env DEBIAN_FRONTEND=noninteractive apt-get -o "DPkg::Lock::Timeout=$lock_wait" install -y -q "$file" >"$log" 2>&1; then
                couldnt "$name" "apt-get: $(grep -E '^(E|W): ' "$log" | tail -1)"; continue
            fi
            # a package the new one conflicts with (the nightly and the stable WezTerm) is removed by apt: said
            gone=$(awk '/^The following packages will be REMOVED:/ { on = 1; next } on && /^  / { printf "%s", $0; next } { on = 0 }' "$log" | tr -s ' ' | sed 's/^ //')
            [ -z "$gone" ] || say "$name: removed $gone (the new package conflicts with it)" ;;
        fonts)
            unpack "$file" "$work/x" "$bin" || { couldnt "$name" "unpack ${url##*/}: $why"; continue; }
            rm -rf "$target" && mkdir -p "$target" || { couldnt "$name" "make $target"; continue; }
            n=0
            for f in "$work/x"/$bin; do [ -f "$f" ] && cp "$f" "$target/" && n=$((n + 1)); done
            [ $n -gt 0 ] || { couldnt "$name" "no $bin in ${url##*/}"; continue; }
            command -v fc-cache >/dev/null 2>&1 && fc-cache -f "$target" >/dev/null 2>&1 ;;
    esac
    mkdir -p "$state" && printf '%s\n' "$sha" > "$stamp"
    say "$name: installed $version"
done
rm -rf "$tmp/rel"
IFS=$old_ifs

exit $failed
