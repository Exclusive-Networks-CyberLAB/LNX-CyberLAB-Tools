#!/usr/bin/env bash
# ======================================================================================
#   ####  #   # ####  ##### ####  #      ###  ####
#  #       # #  #   # #     #   # #     #   # #   #
#  #        #   ####  ###   ####  #     ##### ####
#  #        #   #   # #     #  #  #     #   # #   #
#   ####    #   ####  ##### #   # ##### #   # ####
#
#  CyberLAB Toolbox for Linux v1.1.0 (2026-12-28)
#  The everyday set-up jobs for Linux lab VMs in one tool.
#
#  Start it:   sudo bash cyberlab-toolbox.sh
#  Keys:       arrow keys and Enter, or the number / letter in front of an item; Esc goes back
#  Tested on:  Ubuntu Server 24.04 in full, tried on Kali 2026.3. Other Debian and Ubuntu
#              systems get everything offered, but nothing was tried there. A job that
#              cannot be done on a system says so.
#
#  It asks before every change and writes what it did to /var/log/cyberlab-toolbox.log.
#  Before it changes a settings file it keeps a copy (Toolbox > Put it back).
# ======================================================================================

# Run with bash, also when started as "sh file" or piped into another shell.
if [ -z "${BASH_VERSION:-}" ]; then
    if command -v bash >/dev/null 2>&1 && [ -f "$0" ]; then exec bash "$0" "$@"; fi
    echo "The CyberLAB toolbox needs bash. Start it with: sudo bash cyberlab-toolbox.sh" >&2
    exit 1
fi
if [ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 2 ]; }; then
    echo "The CyberLAB toolbox needs bash 4.2 or newer (this is ${BASH_VERSION})." >&2
    exit 1
fi

# Started as "sh file" on a system where sh is bash, bash works in its strict (POSIX) mode, in which parts of
# this file do not work. Normal mode from here on (bash reads the file command by command).
set +o posix
set -u
umask 022

CL_NAME='CyberLAB Toolbox for Linux'
CL_VERSION='1.1.0'
CL_DATE='2026-12-28'

# ======================================================================================
# 10-core.sh - the pieces every job uses: the log, running commands, which system this is,
# checks of typed values. Nothing here draws on the screen.
#
# Rules for the whole tool:
#   - A command that only READS goes through cl_read (time limit, English output, never fails the tool).
#   - A command that CHANGES something goes through cl_run (written to the log; CL_DRYRUN=1 only logs it).
#   - A password never goes on a command line and never into the log: use cl_run_in (standard input).
#   - Results come back in CL_OUT (text) and CL_RC (exit code).
# ======================================================================================

CL_SELF=''
CL_STATE_DIR="${CL_STATE_DIR:-/var/lib/cyberlab-toolbox}"
CL_LOG="${CL_LOG:-/var/log/cyberlab-toolbox.log}"
# both are also used by the safety net, which starts in another folder
[[ $CL_STATE_DIR == /* ]] || CL_STATE_DIR="$PWD/$CL_STATE_DIR"
[[ $CL_LOG == /* ]] || CL_LOG="$PWD/$CL_LOG"
CL_DRYRUN="${CL_DRYRUN:-0}"
CL_OUT=''
CL_RC=0
CL_ID=''
CL_LIKE=''
CL_VER=''
CL_PRETTY='Linux'
CL_FAMILY='other'
CL_TESTED=0
CL_TRIED=0
CL_TRIED_TEXT='On Kali every page was tried too (Kali 2026.3, on a machine without a network), but not what needs a network: updates, joining a Windows domain, a shared folder.'

cl_have() {
    # Is this command installed?
    command -v "$1" >/dev/null 2>&1
}

cl_log() {
    # cl_log LEVEL TEXT... - one line in the log. Never throws, never a password.
    local level=$1
    shift
    local line
    printf -v line '%(%Y-%m-%d %H:%M:%S)T [%s] %s' -1 "$level" "$*"
    { printf '%s\n' "$line" >>"$CL_LOG"; } 2>/dev/null || true
}

cl_int_off() {
    # Ctrl+C is ignored while a command changes the system (half a change is worse than a late stop).
    trap '' INT
}

cl_int_on() {
    trap 'cl_leave 130' INT
}

cl_quote() {
    # A command line as text, for the log.
    local out='' word
    for word in "$@"; do
        if [[ $word =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then out+="$word "; else out+="$(printf '%q' "$word") "; fi
    done
    printf '%s' "${out% }"
}

cl_read() {
    # cl_read [-t SECONDS] COMMAND ARGS... - a command that only reads. CL_OUT = what it printed, CL_RC = its exit
    # code (127: not installed, 124: no answer in time). English output, error text thrown away.
    local limit=10
    if [ "${1:-}" = '-t' ]; then limit=$2; shift 2; fi
    CL_OUT=''
    if ! cl_have "$1"; then CL_RC=127; return 127; fi
    CL_OUT=$(LC_ALL=C timeout "$limit" "$@" 2>/dev/null </dev/null)
    CL_RC=$?
    return "$CL_RC"
}

cl_run() {
    # cl_run [-t SECONDS] COMMAND ARGS... - a command that CHANGES something. The command line and the last lines it
    # printed go to the log. CL_OUT = output and errors together, CL_RC = exit code. With CL_DRYRUN=1 nothing runs.
    local limit=120
    if [ "${1:-}" = '-t' ]; then limit=$2; shift 2; fi
    local shown
    shown=$(cl_quote "$@")
    CL_OUT=''
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "$shown"; CL_RC=0; return 0; fi
    cl_log RUN "$shown"
    cl_int_off
    CL_OUT=$(LC_ALL=C timeout "$limit" "$@" 2>&1 </dev/null)
    CL_RC=$?
    cl_int_on
    if [ -n "$CL_OUT" ]; then cl_log OUT "$(printf '%s' "$CL_OUT" | tail -n 15 | tr '\n' '|')"; fi
    if [ "$CL_RC" -ne 0 ]; then cl_log WARN "exit code $CL_RC from: $shown"; fi
    return "$CL_RC"
}

cl_run_in() {
    # cl_run_in INPUT COMMAND ARGS... - like cl_run, with INPUT on the command's standard input. For passwords:
    # INPUT is never written to the log and never appears on a command line.
    local input=$1
    shift
    local shown
    shown=$(cl_quote "$@")
    CL_OUT=''
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "$shown  (with typed input)"; CL_RC=0; return 0; fi
    cl_log RUN "$shown  (with typed input)"
    cl_int_off
    CL_OUT=$(printf '%s\n' "$input" | LC_ALL=C timeout 120 "$@" 2>&1)
    CL_RC=$?
    cl_int_on
    if [ "$CL_RC" -ne 0 ]; then cl_log WARN "exit code $CL_RC from: $shown"; fi
    return "$CL_RC"
}

cl_write_file() {
    # cl_write_file PATH MODE TEXT - writes a whole file in one step (a temporary file beside it, then a rename), so a
    # half-written file is never left behind. Save the old one first with cl_undo_save. -> 0 when written
    local path=$1 mode=$2 text=$3 tmp
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "write $path (mode $mode, ${#text} characters)"; return 0; fi
    tmp="$path.cyberlab-new.$$"
    if ! { printf '%s\n' "$text" >"$tmp"; } 2>/dev/null; then cl_log WARN "could not write $tmp"; rm -f -- "$tmp" 2>/dev/null; return 1; fi
    chmod "$mode" -- "$tmp" 2>/dev/null
    if ! mv -f -- "$tmp" "$path" 2>/dev/null; then cl_log WARN "could not put $path in place"; rm -f -- "$tmp" 2>/dev/null; return 1; fi
    cl_log RUN "wrote $path (mode $mode, ${#text} characters)"
    return 0
}

# ---- files in the home folder of a person ----------------------------------------------------
# Root never writes, deletes or keeps a copy by name in a folder that somebody else can change: a link put there
# would lead it to any file of the system. Such work is done with the rights of the person the folder belongs to.

CL_AS=()

cl_as() {
    # cl_as ACCOUNT -> CL_AS: the words in front of a command that make it run with the rights of ACCOUNT. None when
    # the toolbox itself has no root rights (a trial run): then there is nothing to give away.
    CL_AS=()
    if [ "$EUID" = 0 ]; then CL_AS=(runuser -u "$1" --); fi
}

cl_read_own() {
    # cl_read_own ACCOUNT FILE -> CL_OUT: the text of a file in the home folder of ACCOUNT. 1 when it cannot be read
    cl_as "$1"
    cl_read ${CL_AS[@]+"${CL_AS[@]}"} cat -- "$2"
}

cl_put_own() {
    # cl_put_own ACCOUNT PATH MODE <CONTENT - writes standard input as a whole file in the home folder of ACCOUNT. A new
    # file beside it, with a name nobody can know before, takes the place of the old one. A missing folder is made
    # (only ACCOUNT can open it). -> 0 when written; else CL_OUT = what the system said
    local who=$1 path=$2 mode=$3
    CL_OUT=''
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "write $path (mode $mode, as $who)"; CL_RC=0; return 0; fi
    cl_as "$who"
    cl_int_off
    CL_OUT=$(LC_ALL=C timeout 120 ${CL_AS[@]+"${CL_AS[@]}"} /bin/sh -c 'umask 077
        dir=${1%/*}
        [ -d "$dir" ] || mkdir -p -- "$dir" || exit 1
        new=$(mktemp -- "$dir/.cyberlab-new.XXXXXXXX") || exit 1
        if cat >"$new" && chmod -- "$2" "$new" && mv -fT -- "$new" "$1"; then exit 0; fi
        rm -f -- "$new"
        exit 1' sh "$path" "$mode" 2>&1)
    CL_RC=$?
    cl_int_on
    if [ "$CL_RC" -ne 0 ]; then cl_log WARN "could not write $path as $who (exit code $CL_RC): ${CL_OUT:0:300}"; return 1; fi
    cl_log RUN "wrote $path (mode $mode, as $who)"
    return 0
}

cl_write_own() {
    # cl_write_own ACCOUNT PATH MODE TEXT - cl_write_file for a file in the home folder of ACCOUNT
    cl_put_own "$1" "$2" "$3" <<<"$4"
}

cl_change_own() {
    # cl_change_own HOME PATH COMMAND ARGS... - chown or chmod, as root, for PATH: a file or folder inside the home
    # folder HOME (or HOME itself). It is opened first and has to be the very thing at PATH: no link on the way, and no
    # second name of a file that lives elsewhere. The command then works on what is open, so nobody can put a link in
    # its place in between. -> like cl_run
    local home=$1 path=$2 fd='' real='' shown
    shift 2
    shown=$(cl_quote "$@" -- "$path")
    CL_OUT=''
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "$shown"; CL_RC=0; return 0; fi
    CL_RC=1
    real=$(readlink -f -- "$home" 2>/dev/null) || real=''
    if [ -n "$real" ] && { [ -f "$path" ] || [ -d "$path" ]; } && { exec {fd}<"$path"; } 2>/dev/null; then
        if [ "$(readlink -- "/proc/self/fd/$fd" 2>/dev/null)" = "$real${path#"$home"}" ] &&
            { [ -d "/proc/self/fd/$fd" ] || [ "$(stat -L -c %h -- "/proc/self/fd/$fd" 2>/dev/null)" = 1 ]; }; then
            cl_log RUN "$shown"
            CL_OUT=$(LC_ALL=C timeout 10 "$@" -- "/proc/self/fd/$fd" 2>&1 </dev/null)
            CL_RC=$?
        else CL_OUT="$path is reached through a link, or it is a second name of another file"; fi
        exec {fd}<&-
    else CL_OUT="$path could not be opened"; fi
    if [ "$CL_RC" -ne 0 ]; then cl_log WARN "not done: $shown ($CL_OUT)"; fi
    return "$CL_RC"
}

cl_detect_system() {
    # Which Linux is this? Reads /etc/os-release as text (it is never run).
    # CL_ID 'ubuntu', CL_LIKE 'debian', CL_VER '24.04', CL_PRETTY 'Ubuntu 24.04.5 LTS',
    # CL_FAMILY debian | rhel | suse | other, CL_TESTED 1 only on what this version was really tested on.
    local file=${1:-/etc/os-release} key value
    CL_ID=''; CL_LIKE=''; CL_VER=''; CL_PRETTY='Linux'; CL_FAMILY='other'; CL_TESTED=0; CL_TRIED=0
    if [ -r "$file" ]; then
        while IFS='=' read -r key value; do
            value=${value%\"}; value=${value#\"}
            value=${value%\'}; value=${value#\'}
            case $key in
                ID) CL_ID=${value,,} ;;
                ID_LIKE) CL_LIKE=${value,,} ;;
                VERSION_ID) CL_VER=$value ;;
                PRETTY_NAME) CL_PRETTY=$value ;;
            esac
        done <"$file"
    fi
    case " $CL_ID $CL_LIKE " in
        *' debian '* | *' ubuntu '*) CL_FAMILY='debian' ;;
        *' rhel '* | *' fedora '* | *' centos '*) CL_FAMILY='rhel' ;;
        *' suse '* | *' opensuse '* | *' sles '*) CL_FAMILY='suse' ;;
    esac
    case $CL_ID in
        kali | linuxmint | pop | raspbian) CL_FAMILY='debian' ;;
        rocky | almalinux | ol | amzn) CL_FAMILY='rhel' ;;
    esac
    if [ "$CL_ID" = 'ubuntu' ] && [ "$CL_VER" = '24.04' ]; then CL_TESTED=1; fi
    # Kali: every page was tried on Kali 2026.3, on a machine without a network (see CL_TRIED_TEXT)
    if [ "$CL_ID" = 'kali' ]; then CL_TRIED=1; fi
    return 0
}

# ---- small text helpers ---------------------------------------------------------------

cl_trim() {
    # cl_trim TEXT -> CL_OUT without spaces at both ends
    local text=$1
    text="${text#"${text%%[![:space:]]*}"}"
    text="${text%"${text##*[![:space:]]}"}"
    CL_OUT=$text
}

cl_clean() {
    # cl_clean TEXT -> CL_OUT with every control character taken out (text from a command must not steer the terminal)
    CL_OUT=${1//[[:cntrl:]]/ }
}

cl_human() {
    # cl_human BYTES -> CL_OUT like '512 MB', '19.5 GB'
    local bytes=${1:-0}
    if ! [[ $bytes =~ ^[0-9]{1,18}$ ]]; then CL_OUT='?'; return; fi
    bytes=$((10#$bytes))
    if [ "$bytes" -ge 1099511627776 ]; then CL_OUT="$((bytes / 1099511627776)).$(((bytes % 1099511627776) * 10 / 1099511627776)) TB"
    elif [ "$bytes" -ge 1073741824 ]; then CL_OUT="$((bytes / 1073741824)).$(((bytes % 1073741824) * 10 / 1073741824)) GB"
    elif [ "$bytes" -ge 1048576 ]; then CL_OUT="$((bytes / 1048576)) MB"
    elif [ "$bytes" -ge 1024 ]; then CL_OUT="$((bytes / 1024)) KB"
    else CL_OUT="$bytes bytes"; fi
}

cl_bar() {
    # cl_bar PERCENT [WIDTH] -> CL_OUT like '[#######...]' (WIDTH signs between the brackets, default 20)
    local percent=${1:-0} width=${2:-20} full pad
    [[ $percent =~ ^[0-9]{1,9}$ ]] || percent=0
    percent=$((10#$percent))
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=20
    width=$((10#$width))
    [ "$percent" -gt 100 ] && percent=100
    full=$(((percent * width + 50) / 100))
    printf -v CL_OUT '%*s' "$full" ''
    CL_OUT=${CL_OUT// /#}
    printf -v pad '%*s' $((width - full)) ''
    CL_OUT="[$CL_OUT${pad// /.}]"
}

# ---- checks of typed values (pure) ----------------------------------------------------

cl_is_ipv4() {
    # 0 when TEXT is an IPv4 address like 10.0.0.11. A part with a zero in front (010) is refused: the system
    # would read it as an octal number, so the address used would not be the one that was typed.
    local IFS=. part
    local -a parts
    [[ ${1:-} =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
    read -ra parts <<<"$1"
    for part in "${parts[@]}"; do
        [[ $part == 0?* ]] && return 1
        [ "$((10#$part))" -le 255 ] || return 1
    done
    return 0
}

cl_is_cidr() {
    # 0 when TEXT is an address with its prefix, like 10.0.0.11/24 (prefix 1 to 32)
    local text=${1:-}
    [[ $text == */* ]] || return 1
    local addr=${text%/*} prefix=${text##*/}
    cl_is_ipv4 "$addr" || return 1
    [[ $prefix =~ ^([1-9]|[12][0-9]|3[0-2])$ ]]
}

cl_ip_number() {
    # cl_ip_number 10.0.0.1 -> CL_OUT the address as one number
    local IFS=.
    local -a p
    read -ra p <<<"$1"
    CL_OUT=$(((10#${p[0]} << 24) + (10#${p[1]} << 16) + (10#${p[2]} << 8) + 10#${p[3]}))
}

cl_same_subnet() {
    # cl_same_subnet 10.0.0.11/24 10.0.0.1 - 0 when the second address is inside the first one's network
    local cidr=$1 other=$2 a b mask prefix
    cl_is_cidr "$cidr" && cl_is_ipv4 "$other" || return 1
    prefix=$((10#${cidr##*/}))
    cl_ip_number "${cidr%/*}"; a=$CL_OUT
    cl_ip_number "$other"; b=$CL_OUT
    mask=$(((0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF))
    [ "$((a & mask))" -eq "$((b & mask))" ]
}

cl_is_hostname() {
    # 0 when TEXT can be a host name: letters, digits and hyphens, parts of at most 63, 253 in all, no part
    # starting or ending with a hyphen
    local name=${1:-} label
    [ -n "$name" ] && [ "${#name}" -le 253 ] || return 1
    [[ $name =~ ^[A-Za-z0-9.-]+$ ]] || return 1
    [[ $name != .* && $name != *. && $name != *..* ]] || return 1
    local IFS=.
    local -a labels
    read -ra labels <<<"$name"
    for label in "${labels[@]}"; do
        [ -n "$label" ] && [ "${#label}" -le 63 ] || return 1
        [[ $label != -* && $label != *- ]] || return 1
    done
    return 0
}

cl_is_port() {
    # 0 when TEXT is a port number, 1 to 65535
    [[ ${1:-} =~ ^[1-9][0-9]{0,4}$ ]] || return 1
    [ "$1" -le 65535 ]
}

cl_is_username() {
    # 0 when TEXT can be a Linux user name: starts with a small letter or _, then small letters, digits, _ or -,
    # at most 32 characters
    [[ ${1:-} =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]
}

cl_tcp_open() {
    # cl_tcp_open HOST PORT [SECONDS] - 0 when something answers on that TCP port
    local host=$1 port=$2 limit=${3:-3}
    timeout "$limit" bash -c 'exec 9<>"/dev/tcp/$1/$2"' _ "$host" "$port" >/dev/null 2>&1
}

cl_need_family() {
    # cl_need_family debian - 0 on that family. Otherwise 1, and CL_OUT says in plain words that the job is not
    # available on this system yet.
    if [ "$CL_FAMILY" = "$1" ]; then return 0; fi
    CL_OUT="This job is not available on $CL_PRETTY yet. This version of the toolbox makes changes of this kind on Ubuntu and Debian systems only (it was tested on Ubuntu Server 24.04). Nothing was changed."
    return 1
}

# ======================================================================================
# 20-ui.sh - the screen: menus, pages, questions, messages.
#
# Two ways to show things, chosen at the start (cl_ui_start):
#   tui    its own screen, arrow keys, colours. Works in an SSH window and on the VM console
#          (80 x 24, 8 colours, plain ASCII borders there).
#   plain  numbered lists and typed answers, for a start without a terminal and for the tests.
# Keys are read from the terminal itself (/dev/tty), never from standard input, so the tool
# also works when its text was piped into bash.
#
# What a job uses:
#   cl_page_begin TITLE; cl_head TEXT; cl_line TAG TEXT; cl_kv LABEL VALUE; cl_row TEXT; cl_blank
#   cl_page_show FOOTER [KEYS]        -> CL_KEY (a letter of KEYS, or ESC)
#   cl_confirm QUESTION [DETAIL]      -> 0 yes, 1 no
#   cl_ask LABEL [DEFAULT] [CHECK] [HINT]   -> CL_ANSWER, 1 when given up
#   cl_ask_secret LABEL               -> CL_SECRET, 1 when given up
#   cl_pick TITLE ITEM...             -> CL_PICK (0-based), 1 when given up
#   cl_note KIND TITLE TEXT           (KIND: OK WARN FAIL INFO)
#   cl_confirm_timed SECONDS QUESTION [DETAIL]   -> 0 yes, 1 no, 2 no answer in time
#   cl_busy TEXT                      a "working" line while a command runs
#   cl_show_begin TITLE; cl_show_cmd COMMAND...; cl_show_end [TEXT]    long commands with their own output
# ======================================================================================

CL_MODE='plain'
CL_ROWS=24
CL_BODY=23
CL_FOOT=()
CL_COLS=80
CL_UTF8=0
CL_RESIZED=0
CL_GONE=0
CL_SMALL=0
CL_LEAVING=0
CL_ERRFILE=''
CL_DLG_MORE=0
CL_DLG_ROWS=1
CL_STTY=''
CL_SCREEN_ON=0
CL_KEY=''
CL_TESTMODE=0
CL_ANSWERS=()
CL_ANSWER_AT=0
CL_ANSWER=''
CL_ESC=0
CL_SECRET=''
CL_PICK=0
CL_BUF=''
CL_STATUS=''
CL_WHERE=''
CL_WRAPPED=()
CL_P_TITLE=''
CL_P_KIND=()
CL_P_TAG=()
CL_P_TEXT=()
CL_D_TAG=()
CL_D_TEXT=()
CL_D_KIND=()
CL_M_PARENT=()
CL_M_TAG=()
CL_M_KEY=()
CL_M_LABEL=()
CL_M_HELP=()
CL_M_FN=()
declare -A CL_M_SEL=()

# colours: white on blue like an old BIOS screen; bold is used for "bright", which every terminal has
A_BG='0;37;44'
A_DIM='0;36;44'
A_HI='1;33;44'
A_BAR='0;30;47'
A_SEL='0;30;46'
A_BOX='1;37;44'
A_OK='1;32;44'
A_WARN='1;33;44'
A_FAIL='1;37;41'
A_INFO='1;36;44'
A_DLG='0;30;47'
A_DLG_HI='0;34;47'
A_FIELD='1;37;40'

cl_ui_colours() {
    # The 8 basic colours above look different in every terminal program: in the desktop terminal of Kali the labels
    # (cyan on its bright blue) could hardly be read. A terminal that knows 256 colours gets fixed ones instead,
    # the same everywhere; the console of a VM (8 colours) keeps the table above.
    local n=''
    n=$(tput colors 2>/dev/null) || n=''
    [[ $n =~ ^[0-9]+$ ]] || n=0
    if [ "$n" -lt 256 ] && [[ ${TERM:-} != *256color* ]]; then return 0; fi
    A_BG='0;38;5;252;48;5;19'
    A_DIM='0;38;5;117;48;5;19'
    A_HI='1;38;5;227;48;5;19'
    A_BAR='0;38;5;16;48;5;250'
    A_SEL='0;38;5;16;48;5;44'
    A_BOX='1;38;5;231;48;5;19'
    A_OK='1;38;5;83;48;5;19'
    A_WARN='1;38;5;227;48;5;19'
    A_FAIL='1;38;5;231;48;5;160'
    A_INFO='1;38;5;87;48;5;19'
    A_DLG='0;38;5;16;48;5;250'
    A_DLG_HI='0;38;5;19;48;5;250'
    A_FIELD='1;38;5;231;48;5;16'
    return 0
}

cl_ui_chars() {
    # The border characters: real box lines in a UTF-8 terminal, + - | everywhere else (the VM console).
    if [ "$CL_UTF8" = 1 ]; then
        B_H=$'\xe2\x95\x90'; B_V=$'\xe2\x95\x91'; B_TL=$'\xe2\x95\x94'; B_TR=$'\xe2\x95\x97'; B_BL=$'\xe2\x95\x9a'; B_BR=$'\xe2\x95\x9d'
        S_H=$'\xe2\x94\x80'; S_V=$'\xe2\x94\x82'; S_TL=$'\xe2\x94\x8c'; S_TR=$'\xe2\x94\x90'; S_BL=$'\xe2\x94\x94'; S_BR=$'\xe2\x94\x98'
        C_MARK=$'\xe2\x96\xba'
    else
        B_H='='; B_V='|'; B_TL='+'; B_TR='+'; B_BL='+'; B_BR='+'
        S_H='-'; S_V='|'; S_TL='+'; S_TR='+'; S_BL='+'; S_BR='+'
        C_MARK='>'
    fi
}

cl_ui_size() {
    # How large is the window now?
    local size rows cols
    size=$(stty size <&3 2>/dev/null) || size=''
    rows=${size%% *}
    cols=${size##* }
    if [[ $rows =~ ^[0-9]+$ ]] && [[ $cols =~ ^[0-9]+$ ]] && [ "$rows" -gt 0 ] && [ "$cols" -gt 0 ]; then
        CL_ROWS=$rows
        CL_COLS=$cols
    else
        CL_ROWS=24
        CL_COLS=80
    fi
}

cl_ui_start() {
    # Chooses tui or plain and gets the terminal ready. Safe to call once.
    CL_MODE='plain'
    if ! { exec 3</dev/tty; } 2>/dev/null; then exec 3<&0; fi
    if [ "$CL_TESTMODE" = 1 ] || [ "${CL_PLAIN:-0}" = 1 ]; then return 0; fi
    if ! { exec 4>/dev/tty; } 2>/dev/null; then return 0; fi
    if [ ! -t 3 ]; then return 0; fi
    case ${TERM:-dumb} in dumb | unknown | '') return 0 ;; esac
    CL_UTF8=0
    local charmap=''
    charmap=$(locale charmap 2>/dev/null) || charmap=''
    if [ "$charmap" = 'UTF-8' ] && [ "${TERM:-}" != 'linux' ] && [ "${CL_ASCII:-0}" != 1 ]; then CL_UTF8=1; fi
    cl_ui_chars
    cl_ui_colours
    CL_STTY=$(stty -g <&3 2>/dev/null) || CL_STTY=''
    stty -echo <&3 2>/dev/null
    printf '\e[?1049h\e[?25l' >&4
    CL_SCREEN_ON=1
    CL_MODE='tui'
    cl_ui_size
    trap 'CL_RESIZED=1' WINCH
    return 0
}

cl_ui_stop() {
    # Gives the terminal back as it was. Safe to call more than once.
    if [ "$CL_SCREEN_ON" = 1 ]; then
        CL_SCREEN_ON=0
        # The page is wiped before the screen is given back: a terminal that keeps no second screen (the console
        # of a VM, TERM=linux) would otherwise show the last page for good, with the prompt somewhere inside it.
        # Where a second screen exists, only that one is wiped and the old content comes back.
        printf '\e[0m\e[2J\e[H\e[?25h\e[?1049l' >&4 2>/dev/null
        if [ -n "$CL_STTY" ]; then stty "$CL_STTY" <&3 2>/dev/null; else stty echo <&3 2>/dev/null; fi
    fi
    return 0
}

cl_leave() {
    # Ends the toolbox with the terminal put back.
    CL_LEAVING=1
    cl_ui_stop
    exit "${1:-0}"
}

cl_at_exit() {
    # Runs when the toolbox ends, however it ends. The terminal is given back, and an end that nobody asked for
    # (an error of bash itself inside a job) is not silent: on the coloured screen its message would vanish
    # together with the screen, so it is collected in a file and shown here.
    local rc=$? text='' screen=0 msg=''
    cl_ui_stop
    if [ -n "$CL_ERRFILE" ]; then
        screen=1
        text=$(head -c 1500 -- "$CL_ERRFILE" 2>/dev/null) || text=''
        rm -f -- "$CL_ERRFILE" 2>/dev/null
        CL_ERRFILE=''
        text=${text//[[:cntrl:]]/ }
        [ -n "$text" ] && cl_log WARN "on the error channel: $text"
    fi
    [ "$CL_LEAVING" = 1 ] && return 0
    cl_log WARN "the toolbox ended by itself (code $rc)"
    printf -v msg '\nThe CyberLAB toolbox stopped because of an internal error (code %s). Sorry.\n' "$rc"
    [ -n "$text" ] && msg+="In the words of the system: $text"$'\n'
    msg+="What it did until then is in its log: $CL_LOG"$'\n'
    if [ "$screen" = 1 ]; then { printf '%s' "$msg" >&4; } 2>/dev/null
    else printf '%s' "$msg"; fi
    return 0
}

cl_tee() {
    # The reader of a long command: passes on what it reads and adds it to the log. It ignores a hang-up and goes
    # on when the screen is gone, so a connection that drops never cuts the command off in the middle.
    trap '' HUP INT QUIT TERM PIPE
    if tee --output-error=warn </dev/null >/dev/null 2>&1; then exec tee --output-error=warn -a "$CL_LOG"; fi
    exec tee -a "$CL_LOG"
}

cl_answer_next() {
    # Test runs: the next prepared answer -> CL_ANSWER, or 1 when there is none left.
    if [ "$CL_ANSWER_AT" -lt "${#CL_ANSWERS[@]}" ]; then
        CL_ANSWER=${CL_ANSWERS[CL_ANSWER_AT]}
        CL_ANSWER_AT=$((CL_ANSWER_AT + 1))
        return 0
    fi
    CL_ANSWER=''
    return 1
}

cl_answer_missing() {
    # A test run that has no answer for a question stops loudly: guessing an answer could change the system.
    printf 'TEST STOPPED: no prepared answer for: %s\n' "$1"
    cl_log WARN "test run stopped: no prepared answer for: $1"
    cl_leave 97
}

cl_key() {
    # cl_key [SECONDS] - one key -> CL_KEY: UP DOWN LEFT RIGHT HOME END PGUP PGDN ENTER ESC BS TAB DEL, or the
    # character itself. 1 when no key came in time. Sets CL_GONE when the terminal is gone.
    local wait=${1:-0.5} k='' more='' seq='' rc
    CL_KEY=''
    IFS= read -rsn1 -t "$wait" k <&3
    rc=$?
    if [ "$rc" -gt 128 ]; then return 1; fi
    if [ "$rc" -ne 0 ]; then CL_GONE=1; return 1; fi
    case $k in
        '') CL_KEY='ENTER' ;;
        $'\x7f' | $'\x08') CL_KEY='BS' ;;
        $'\t') CL_KEY='TAB' ;;
        $'\x0c') CL_KEY='REDRAW' ;;
        $'\e')
            if ! IFS= read -rsn1 -t 0.1 more <&3; then CL_KEY='ESC'; return 0; fi
            if [ "$more" = '[' ] || [ "$more" = 'O' ]; then
                seq=''
                while IFS= read -rsn1 -t 0.1 more <&3; do
                    seq+=$more
                    case $more in [A-Za-z~]) break ;; esac
                    [ "${#seq}" -ge 8 ] && break
                done
                case $seq in
                    A) CL_KEY='UP' ;; B) CL_KEY='DOWN' ;; C) CL_KEY='RIGHT' ;; D) CL_KEY='LEFT' ;;
                    H | 1~ | 7~) CL_KEY='HOME' ;; F | 4~ | 8~) CL_KEY='END' ;;
                    5~) CL_KEY='PGUP' ;; 6~) CL_KEY='PGDN' ;; 3~) CL_KEY='DEL' ;;
                    *) CL_KEY='OTHER' ;;
                esac
            else
                CL_KEY='ESC'
            fi
            ;;
        *) CL_KEY=$k ;;
    esac
    return 0
}

cl_drain_keys() {
    # cl_drain_keys [SECONDS] - throws away the keys that were typed before a question was on the screen. A key
    # pressed twice, or pressed while the toolbox was busy, must never answer a question that nobody has read yet.
    # With SECONDS it also takes no key for that long after the question appeared (a key held down keeps it shut).
    # The prepared answers of a test run, and answers that come from a pipe, are left alone.
    local junk quiet=${1:-}
    [ "$CL_TESTMODE" = 1 ] && return 0
    [ -t 3 ] || return 0
    while IFS= read -rsn1 -t 0.01 junk <&3; do :; done
    if [ -n "$quiet" ]; then
        while IFS= read -rsn1 -t "$quiet" junk <&3; do :; done
    fi
    return 0
}

cl_wait_key() {
    # cl_wait_key DRAW_FUNCTION - draws with it, then waits for a key (-> CL_KEY). Draws again when the window
    # changes size. The draw function sees the caller's variables.
    local draw=$1
    "$draw"
    cl_flush
    while :; do
        if cl_key 0.5; then
            if [ "$CL_KEY" = 'REDRAW' ]; then cl_ui_size; "$draw"; cl_flush; continue; fi
            if [ "$CL_SMALL" = 1 ]; then
                # the window is too small to show anything: no key may answer what cannot be seen
                case $CL_KEY in q | Q) cl_leave 0 ;; esac
                continue
            fi
            return 0
        fi
        if [ "$CL_GONE" = 1 ]; then cl_leave 0; fi
        if [ "$CL_RESIZED" = 1 ]; then
            CL_RESIZED=0
            cl_ui_size
            "$draw"
            cl_flush
        fi
    done
}

# ---- drawing --------------------------------------------------------------------------

cl_flush() {
    printf '%s' "$CL_BUF" >&4
    CL_BUF=''
}

cl_put() {
    # cl_put ROW COL COLOUR TEXT
    CL_BUF+=$'\e['"$1;$2"$'H\e['"$3"'m'"$4"
}

cl_repeat() {
    # cl_repeat CHARACTER COUNT -> CL_OUT
    local pad
    if [ "$2" -le 0 ]; then CL_OUT=''; return; fi
    printf -v pad '%*s' "$2" ''
    CL_OUT=${pad// /$1}
}

cl_fill() {
    # cl_fill ROW COL WIDTH COLOUR - spaces in that colour
    local pad
    [ "$3" -le 0 ] && return 0
    printf -v pad '%*s' "$3" ''
    cl_put "$1" "$2" "$4" "$pad"
}

cl_fit() {
    # cl_fit WIDTH TEXT -> CL_OUT: the text cut or padded with spaces to exactly WIDTH
    local width=$1 text=$2
    if [ "$width" -le 0 ]; then CL_OUT=''; return; fi
    text=${text:0:width}
    printf -v CL_OUT '%-*s' "$width" "$text"
}

cl_box() {
    # cl_box TOP LEFT HEIGHT WIDTH COLOUR STYLE [TITLE] - a frame; STYLE d (double) or s (single)
    local top=$1 left=$2 height=$3 width=$4 colour=$5 style=$6 title=${7:-} row
    local h=$S_H v=$S_V tl=$S_TL tr=$S_TR bl=$S_BL br=$S_BR
    if [ "$style" = 'd' ]; then h=$B_H; v=$B_V; tl=$B_TL; tr=$B_TR; bl=$B_BL; br=$B_BR; fi
    [ "$width" -lt 2 ] && return 0
    [ "$height" -lt 2 ] && return 0
    cl_repeat "$h" $((width - 2))
    cl_put "$top" "$left" "$colour" "$tl$CL_OUT$tr"
    cl_put $((top + height - 1)) "$left" "$colour" "$bl$CL_OUT$br"
    for ((row = top + 1; row < top + height - 1; row++)); do
        cl_put "$row" "$left" "$colour" "$v"
        cl_put "$row" $((left + width - 1)) "$colour" "$v"
    done
    if [ -n "$title" ] && [ "$width" -gt 8 ]; then
        title=" ${title:0:width-6} "
        cl_put "$top" $((left + 2)) "$colour" "$title"
    fi
}

cl_wrap() {
    # cl_wrap WIDTH TEXT -> CL_WRAPPED: the text as lines of at most WIDTH (at least one line). Words stay whole
    # when they fit; a line break in the text starts a new line.
    local width=$1 text=$2 para word line
    local -a words
    CL_WRAPPED=()
    [ "$width" -lt 8 ] && width=8
    while IFS= read -r para || [ -n "$para" ]; do
        line=''
        read -ra words <<<"$para"
        for word in ${words[@]+"${words[@]}"}; do
            while [ "${#word}" -gt "$width" ]; do
                if [ -n "$line" ]; then CL_WRAPPED+=("$line"); line=''; fi
                CL_WRAPPED+=("${word:0:width}")
                word=${word:width}
            done
            if [ -z "$line" ]; then line=$word
            elif [ $((${#line} + 1 + ${#word})) -le "$width" ]; then line+=" $word"
            else CL_WRAPPED+=("$line"); line=$word; fi
        done
        CL_WRAPPED+=("$line")
    done <<<"$text"
    [ "${#CL_WRAPPED[@]}" -eq 0 ] && CL_WRAPPED=('')
    return 0
}

cl_status_update() {
    # The second line of the screen: this computer's name, its system and its address.
    local name addr=''
    name=$(hostname 2>/dev/null) || name='?'
    if cl_read ip -4 route get 1.1.1.1; then
        addr=$(printf '%s\n' "$CL_OUT" | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1)
    fi
    if [ -z "$addr" ] && cl_read hostname -I; then addr=${CL_OUT%% *}; fi
    [ -z "$addr" ] && addr='no address'
    cl_clean "$name - $CL_PRETTY - $addr"
    CL_STATUS=$CL_OUT
}

cl_foot_split() {
    # cl_foot_split FOOTER WIDTH -> CL_FOOT (array): the key line as it fits the window. A line that is too long
    # gets narrower gaps first, then goes onto two rows, split at a gap between two keys.
    local text=$1 width=$2 part rest
    CL_FOOT=("$text")
    [ "${#text}" -le "$width" ] && return 0
    part=${text//   /  }
    if [ "${#part}" -le "$width" ]; then CL_FOOT=("$part"); return 0; fi
    part=${text:0:width + 1}
    [[ $part == *'   '* ]] || return 0
    part=${part%   *}
    rest=${text:${#part}}
    while [ "${rest:0:1}" = ' ' ]; do rest=${rest:1}; done
    [ -n "$rest" ] && CL_FOOT=("$part" "$rest")
    return 0
}

cl_frame() {
    # cl_frame FOOTER [two] - an empty screen with the title bar, the status line and the footer. CL_WHERE is
    # shown at the right of the title bar. With "two" a footer that does not fit may take two rows; CL_BODY is the
    # row of the lower border for what is drawn inside (CL_ROWS - 1, or one less with a footer of two rows).
    # -> 1 when the window is too small to draw in (a note is shown instead).
    local footer=$1 row left right
    CL_BUF=$'\e[0m'
    CL_BODY=$((CL_ROWS - 1))
    CL_SMALL=0
    for ((row = 1; row <= CL_ROWS; row++)); do cl_fill "$row" 1 "$CL_COLS" "$A_BG"; done
    if [ "$CL_COLS" -lt 60 ] || [ "$CL_ROWS" -lt 14 ]; then
        CL_SMALL=1
        cl_put 1 1 "$A_HI" "${CL_NAME:0:CL_COLS}"
        cl_put 3 1 "$A_BG" 'Window too small.'
        cl_put 4 1 "$A_BG" 'Needs 60 x 14.'
        cl_put 5 1 "$A_BG" 'Q = leave'
        return 1
    fi
    left=" $CL_NAME v$CL_VERSION"
    right="$CL_WHERE "
    cl_fit "$CL_COLS" "$left"
    cl_put 1 1 "$A_BAR" "$CL_OUT"
    if [ $((${#left} + ${#right} + 2)) -le "$CL_COLS" ]; then cl_put 1 $((CL_COLS - ${#right} + 1)) "$A_BAR" "$right"; fi
    cl_fit $((CL_COLS - 2)) "$CL_STATUS"
    cl_put 2 2 "$A_DIM" "$CL_OUT"
    CL_FOOT=("$footer")
    [ "${2:-}" = 'two' ] && cl_foot_split "$footer" $((CL_COLS - 2))
    if [ "${#CL_FOOT[@]}" -gt 1 ]; then
        CL_BODY=$((CL_ROWS - 2))
        cl_fit "$CL_COLS" " ${CL_FOOT[0]}"
        cl_put $((CL_ROWS - 1)) 1 "$A_BAR" "$CL_OUT"
        cl_fit "$CL_COLS" " ${CL_FOOT[1]}"
        cl_put "$CL_ROWS" 1 "$A_BAR" "$CL_OUT"
    else
        cl_fit "$CL_COLS" " ${CL_FOOT[0]}"
        cl_put "$CL_ROWS" 1 "$A_BAR" "$CL_OUT"
    fi
    return 0
}

# ---- menus ----------------------------------------------------------------------------

cl_menu_add() {
    # cl_menu_add PARENT TAG KEY LABEL HELP [FUNCTION] - one menu item. Without FUNCTION the item opens the menu TAG.
    CL_M_PARENT+=("$1")
    CL_M_TAG+=("$2")
    CL_M_KEY+=("$3")
    CL_M_LABEL+=("$4")
    CL_M_HELP+=("$5")
    CL_M_FN+=("${6:-}")
}

cl_menu_draw() {
    # Draws the menu of cl_menu (uses its variables: title, idx, sel, count, top).
    local listw helpw row i n attr label key rows
    cl_frame 'Up/Down choose   Enter open   Esc back   Q leave' || return 0
    cl_box 3 1 $((CL_ROWS - 3)) "$CL_COLS" "$A_BOX" d "$title"
    listw=$(((CL_COLS - 4) * 48 / 100))
    [ "$listw" -lt 30 ] && listw=30
    helpw=$((CL_COLS - 4 - listw - 1))
    rows=$((CL_ROWS - 7))
    [ "$sel" -lt "$top" ] && top=$sel
    [ "$sel" -ge $((top + rows)) ] && top=$((sel - rows + 1))
    for ((n = 0; n < rows && top + n < count; n++)); do
        i=${idx[top + n]}
        row=$((5 + n))
        key=${CL_M_KEY[i]}
        label=${CL_M_LABEL[i]}
        if [ $((top + n)) -eq "$sel" ]; then
            cl_fit "$listw" " $C_MARK $key  $label"
            cl_put "$row" 3 "$A_SEL" "$CL_OUT"
        else
            cl_fit $((listw - 6)) "$label"
            cl_put "$row" 3 "$A_BG" '   '
            cl_put "$row" 6 "$A_HI" "$key"
            cl_put "$row" $((6 + ${#key})) "$A_BG" "  $CL_OUT"
        fi
    done
    if [ "$count" -gt $((top + rows)) ]; then cl_put $((5 + rows)) 3 "$A_DIM" '   (more below)'; fi
    if [ "$helpw" -ge 20 ]; then
        cl_box 4 $((3 + listw + 1)) $((CL_ROWS - 5)) "$helpw" "$A_DIM" s 'Item help'
        i=${idx[sel]}
        cl_put 6 $((3 + listw + 3)) "$A_HI" "${CL_M_LABEL[i]:0:helpw-4}"
        cl_wrap $((helpw - 4)) "${CL_M_HELP[i]}"
        for ((n = 0; n < ${#CL_WRAPPED[@]} && n < CL_ROWS - 10; n++)); do
            cl_put $((8 + n)) $((3 + listw + 3)) "$A_BG" "${CL_WRAPPED[n]}"
        done
    fi
}

cl_menu() {
    # cl_menu TAG TITLE - shows the items of the menu TAG and runs what is chosen, until Esc (-> 0) or Q (-> 2,
    # "leave the toolbox").
    local tag=$1 title=$2 i sel count top=0 rc chosen
    local -a idx=()
    for i in "${!CL_M_PARENT[@]}"; do
        if [ "${CL_M_PARENT[i]}" = "$tag" ]; then idx+=("$i"); fi
    done
    count=${#idx[@]}
    [ "$count" -eq 0 ] && return 0
    sel=${CL_M_SEL[$tag]:-0}
    [ "$sel" -ge "$count" ] && sel=0
    while :; do
        CL_WHERE=$title
        chosen=-1
        if [ "$CL_MODE" = 'tui' ]; then
            cl_status_update
            cl_wait_key cl_menu_draw
        else
            cl_menu_plain || return 0
        fi
        case $CL_KEY in
            UP) sel=$(((sel + count - 1) % count)) ;;
            DOWN) sel=$(((sel + 1) % count)) ;;
            HOME | PGUP) sel=0 ;;
            END | PGDN) sel=$((count - 1)) ;;
            ENTER | RIGHT) chosen=$sel ;;
            ESC | LEFT) CL_M_SEL[$tag]=$sel; return 0 ;;
            q | Q) CL_M_SEL[$tag]=$sel; return 2 ;;
            *)
                for i in "${!idx[@]}"; do
                    if [ "${CL_M_KEY[${idx[i]}],,}" = "${CL_KEY,,}" ]; then sel=$i; chosen=$i; break; fi
                done
                ;;
        esac
        if [ "$chosen" -ge 0 ]; then
            CL_M_SEL[$tag]=$sel
            i=${idx[chosen]}
            if [ -n "${CL_M_FN[i]}" ]; then
                CL_WHERE=${CL_M_LABEL[i]}
                cl_log INFO "opened: ${CL_M_LABEL[i]}"
                "${CL_M_FN[i]}"
            else
                cl_menu "${CL_M_TAG[i]}" "${CL_M_LABEL[i]}"
                rc=$?
                [ "$rc" -eq 2 ] && return 2
            fi
        fi
    done
}

cl_menu_plain() {
    # The menu as a numbered list with a typed answer (uses the variables of cl_menu). -> 1 to go back
    local i line
    printf '\n== %s ==\n' "$title"
    for i in "${idx[@]}"; do printf '  %s  %s\n' "${CL_M_KEY[i]}" "${CL_M_LABEL[i]}"; done
    if [ "$CL_TESTMODE" = 1 ]; then
        cl_answer_next || return 1
        CL_KEY=$CL_ANSWER
        printf '> %s\n' "$CL_KEY"
        return 0
    fi
    printf 'Type the number or letter of an item and press Enter (nothing = back, q = leave): '
    IFS= read -r line <&3 || return 1
    [ -z "$line" ] && return 1
    CL_KEY=${line:0:1}
    return 0
}

# ---- pages ----------------------------------------------------------------------------

cl_page_begin() {
    # cl_page_begin TITLE - starts a new page; then cl_head / cl_line / cl_kv / cl_blank, then cl_page_show.
    CL_P_TITLE=$1
    CL_P_KIND=()
    CL_P_TAG=()
    CL_P_TEXT=()
}

cl_head() {
    # cl_head TEXT - a section heading
    CL_P_KIND+=('head'); CL_P_TAG+=(''); CL_P_TEXT+=("$1")
}

cl_line() {
    # cl_line TAG TEXT - one finding. TAG: OK, WARN, FAIL, INFO, ?? or '' for plain text.
    cl_clean "$2"
    CL_P_KIND+=('line'); CL_P_TAG+=("$1"); CL_P_TEXT+=("$CL_OUT")
}

cl_kv() {
    # cl_kv LABEL VALUE - a named value, like "Kernel   6.8.0-45-generic"
    cl_clean "$2"
    CL_P_KIND+=('kv'); CL_P_TAG+=("$1"); CL_P_TEXT+=("$CL_OUT")
}

cl_row() {
    # cl_row TEXT - one line of a table: shown exactly as it is (its spaces are kept, a line that is too long is cut).
    # Build the columns with printf -v, for example: printf -v row '%-12s %8s' "$name" "$size"; cl_row "$row"
    cl_clean "$1"
    CL_P_KIND+=('row'); CL_P_TAG+=(''); CL_P_TEXT+=("$CL_OUT")
}

cl_blank() {
    CL_P_KIND+=('blank'); CL_P_TAG+=(''); CL_P_TEXT+=('')
}

cl_page_layout() {
    # cl_page_layout WIDTH - the page as display rows (CL_D_KIND, CL_D_TAG, CL_D_TEXT) for that width
    local width=$1 i n tag pad
    CL_D_KIND=(); CL_D_TAG=(); CL_D_TEXT=()
    for i in "${!CL_P_KIND[@]}"; do
        case ${CL_P_KIND[i]} in
            head)
                if [ "${#CL_D_KIND[@]}" -gt 0 ]; then CL_D_KIND+=('blank'); CL_D_TAG+=(''); CL_D_TEXT+=(''); fi
                CL_D_KIND+=('head'); CL_D_TAG+=(''); CL_D_TEXT+=("${CL_P_TEXT[i]:0:width}")
                ;;
            blank) CL_D_KIND+=('blank'); CL_D_TAG+=(''); CL_D_TEXT+=('') ;;
            row) CL_D_KIND+=('text'); CL_D_TAG+=(''); CL_D_TEXT+=("${CL_P_TEXT[i]:0:width}") ;;
            kv)
                printf -v pad '%-18s' "${CL_P_TAG[i]:0:18}"
                cl_wrap $((width - 20)) "${CL_P_TEXT[i]}"
                for n in "${!CL_WRAPPED[@]}"; do
                    if [ "$n" -eq 0 ]; then CL_D_KIND+=('kv'); CL_D_TAG+=("$pad")
                    else CL_D_KIND+=('kv'); CL_D_TAG+=('                  '); fi
                    CL_D_TEXT+=("${CL_WRAPPED[n]}")
                done
                ;;
            line)
                tag=${CL_P_TAG[i]}
                if [ -z "$tag" ]; then
                    cl_wrap "$width" "${CL_P_TEXT[i]}"
                    for n in "${!CL_WRAPPED[@]}"; do CL_D_KIND+=('text'); CL_D_TAG+=(''); CL_D_TEXT+=("${CL_WRAPPED[n]}"); done
                else
                    cl_wrap $((width - 7)) "${CL_P_TEXT[i]}"
                    for n in "${!CL_WRAPPED[@]}"; do
                        CL_D_KIND+=('line')
                        if [ "$n" -eq 0 ]; then CL_D_TAG+=("$tag"); else CL_D_TAG+=('-'); fi
                        CL_D_TEXT+=("${CL_WRAPPED[n]}")
                    done
                fi
                ;;
        esac
    done
}

cl_tag_text() {
    # cl_tag_text TAG -> CL_OUT like '[ OK ]'
    case $1 in
        OK) CL_OUT='[ OK ]' ;; WARN) CL_OUT='[WARN]' ;; FAIL) CL_OUT='[FAIL]' ;; INFO) CL_OUT='[INFO]' ;;
        '??') CL_OUT='[ ?? ]' ;; *) CL_OUT='      ' ;;
    esac
}

cl_page_draw() {
    # Draws the page of cl_page_show (uses its variables: footer, top).
    local width height n row kind tag attr total
    cl_frame "$footer" two || return 0
    cl_box 3 1 $((CL_BODY - 2)) "$CL_COLS" "$A_BOX" d "$CL_P_TITLE"
    width=$((CL_COLS - 6))
    height=$((CL_BODY - 4))
    cl_page_layout "$width"
    total=${#CL_D_KIND[@]}
    [ "$top" -gt $((total - height)) ] && top=$((total - height))
    [ "$top" -lt 0 ] && top=0
    for ((n = 0; n < height && top + n < total; n++)); do
        row=$((4 + n))
        kind=${CL_D_KIND[top + n]}
        tag=${CL_D_TAG[top + n]}
        case $kind in
            head) cl_put "$row" 3 "$A_HI" "${CL_D_TEXT[top + n]}" ;;
            kv)
                cl_put "$row" 4 "$A_DIM" "$tag"
                cl_put "$row" 24 "$A_BG" "${CL_D_TEXT[top + n]}"
                ;;
            text) cl_put "$row" 4 "$A_BG" "${CL_D_TEXT[top + n]}" ;;
            line)
                if [ "$tag" != '-' ]; then
                    case $tag in OK) attr=$A_OK ;; WARN) attr=$A_WARN ;; FAIL) attr=$A_FAIL ;; INFO) attr=$A_INFO ;; *) attr=$A_HI ;; esac
                    cl_tag_text "$tag"
                    cl_put "$row" 4 "$attr" "$CL_OUT"
                fi
                cl_put "$row" 11 "$A_BG" "${CL_D_TEXT[top + n]}"
                ;;
        esac
    done
    if [ "$total" -gt "$height" ]; then
        cl_put "$CL_BODY" $((CL_COLS - 31)) "$A_BOX" " lines $((top + 1))-$((top + n)) of $total, PgDn/PgUp "
    fi
}

cl_page_print() {
    # The page as plain text (plain mode and tests).
    local n
    printf '\n== %s ==\n' "$CL_P_TITLE"
    cl_page_layout 100
    for n in "${!CL_D_KIND[@]}"; do
        case ${CL_D_KIND[n]} in
            head) printf '%s\n' "--- ${CL_D_TEXT[n]} ---" ;;
            blank) printf '\n' ;;
            kv) printf '  %s  %s\n' "${CL_D_TAG[n]}" "${CL_D_TEXT[n]}" ;;
            text) printf '  %s\n' "${CL_D_TEXT[n]}" ;;
            line)
                if [ "${CL_D_TAG[n]}" = '-' ]; then printf '         %s\n' "${CL_D_TEXT[n]}"
                else cl_tag_text "${CL_D_TAG[n]}"; printf '  %s %s\n' "$CL_OUT" "${CL_D_TEXT[n]}"; fi
                ;;
        esac
    done
}

cl_page_show() {
    # cl_page_show FOOTER [KEYS] - shows the page. FOOTER names the keys in plain words ("S static address   Esc
    # back"), KEYS are the letters that end the page ("SD"). -> CL_KEY: one of those letters (upper case), or ESC.
    local footer=${1:-Esc back} keys=${2:-} top=0 height line
    keys=${keys^^}
    if [ "$CL_MODE" != 'tui' ]; then
        cl_page_print
        if [ "$CL_TESTMODE" = 1 ]; then
            if cl_answer_next; then CL_KEY=${CL_ANSWER^^}; printf '> %s\n' "$CL_KEY"; else CL_KEY='ESC'; fi
            [ -z "$CL_KEY" ] && CL_KEY='ESC'
            return 0
        fi
        while :; do
            printf '%s\n' "[$footer]"
            if [ -z "$keys" ]; then printf 'Press Enter to go back: '; else printf 'Type a letter and press Enter (nothing = back): '; fi
            IFS= read -r line <&3 || { CL_KEY='ESC'; return 0; }
            line=${line^^}
            if [ -z "$line" ]; then CL_KEY='ESC'; return 0; fi
            if [ -n "$keys" ] && [[ $keys == *"${line:0:1}"* ]]; then CL_KEY=${line:0:1}; return 0; fi
        done
    fi
    while :; do
        cl_wait_key cl_page_draw
        height=$((CL_BODY - 4))
        case $CL_KEY in
            UP) top=$((top - 1)) ;;
            DOWN) top=$((top + 1)) ;;
            PGUP) top=$((top - height)) ;;
            PGDN | ' ') top=$((top + height)) ;;
            HOME) top=0 ;;
            END) top=999999 ;;
            ESC | LEFT) CL_KEY='ESC'; return 0 ;;
            ENTER) if [ -z "$keys" ]; then CL_KEY='ESC'; return 0; fi ;;
            ?)
                if [ -n "$keys" ] && [[ $keys == *"${CL_KEY^^}"* ]]; then CL_KEY=${CL_KEY^^}; return 0; fi
                if [ -z "$keys" ] && [ "${CL_KEY,,}" = 'q' ]; then CL_KEY='ESC'; return 0; fi
                ;;
        esac
        [ "$top" -lt 0 ] && top=0
    done
}

# ---- questions and messages -----------------------------------------------------------

cl_dialog_draw() {
    # Draws a box in the middle of the screen (uses: d_title, d_lines (array), d_foot, d_kind, d_field, d_error,
    # d_top). Text that does not fit is never dropped: the box shows the lines from d_top on and says that there
    # is more, and the arrow keys move it. -> CL_DLG_MORE (1 while lines further down are not shown) and
    # CL_DLG_ROWS (how many lines are shown).
    local width height top left n row attr rows=1 last shown
    local -a err=()
    CL_DLG_MORE=0
    CL_DLG_ROWS=1
    cl_frame "$d_foot" || return 0
    width=$((CL_COLS - 12))
    [ "$width" -gt 76 ] && width=76
    height=$((${#d_lines[@]} + 4))
    if [ -n "${d_field+x}" ]; then
        if [ -n "${d_error:-}" ]; then
            cl_wrap $((width - 6)) "$d_error"
            err=("${CL_WRAPPED[@]:0:3}")
            rows=${#err[@]}
        fi
        height=$((height + 2 + rows))
    fi
    [ "$height" -gt $((CL_ROWS - 4)) ] && height=$((CL_ROWS - 4))
    top=$(((CL_ROWS - height) / 2 + 1))
    left=$(((CL_COLS - width) / 2 + 1))
    for ((row = top; row < top + height; row++)); do cl_fill "$row" "$left" "$width" "$A_DLG"; done
    cl_box "$top" "$left" "$height" "$width" "$A_DLG" s "$d_title"
    if [ -n "${d_field+x}" ]; then n=$((height - 6 - rows)); else n=$((height - 4)); fi
    [ "$n" -lt 1 ] && n=1
    [ "$n" -gt "${#d_lines[@]}" ] && n=${#d_lines[@]}
    CL_DLG_ROWS=$n
    [ "$n" -lt 1 ] && CL_DLG_ROWS=1
    last=$((${#d_lines[@]} - n))
    [ "${d_top:-0}" -gt "$last" ] && d_top=$last
    [ "${d_top:-0}" -lt 0 ] && d_top=0
    for ((row = 0; row < n; row++)); do
        cl_put $((top + 2 + row)) $((left + 3)) "$A_DLG" "${d_lines[${d_top:-0} + row]}"
    done
    if [ $((${d_top:-0} + n)) -lt "${#d_lines[@]}" ]; then
        CL_DLG_MORE=1
        cl_put $((top + height - 1)) $((left + width - 27)) "$A_DLG_HI" ' more text: Down arrow '
    fi
    if [ "${d_top:-0}" -gt 0 ]; then cl_put "$top" $((left + width - 20)) "$A_DLG_HI" ' Up arrow: back '; fi
    if [ -n "${d_field+x}" ]; then
        row=$((top + height - 2 - rows - 1))
        # a text longer than the field shows its end, where the typing happens
        shown=$d_field
        [ "${#shown}" -ge $((width - 6)) ] && shown=${shown: -$((width - 7))}
        cl_fit $((width - 6)) "$shown"
        cl_put "$row" $((left + 3)) "$A_FIELD" "$CL_OUT"
        for n in "${!err[@]}"; do
            cl_fit $((width - 6)) "${err[n]}"
            cl_put $((row + 1 + n)) $((left + 3)) '1;31;47' "$CL_OUT"
        done
        # the cursor stands after the last character typed
        CL_BUF+=$'\e['"$row;$((left + 3 + ${#shown}))"'H'
    fi
}

cl_dialog_lines() {
    # cl_dialog_lines TEXT... -> d_lines of the caller, wrapped for the dialog box (a blank line between texts)
    # Control characters are taken out: text that came from a command must not steer the terminal.
    local width text line first=1
    width=$((CL_COLS - 12))
    [ "$width" -gt 76 ] && width=76
    width=$((width - 6))
    d_lines=()
    for text in "$@"; do
        [ -z "$text" ] && continue
        if [ "$first" = 0 ]; then d_lines+=(''); fi
        first=0
        cl_wrap "$width" "$text"
        for line in "${CL_WRAPPED[@]}"; do d_lines+=("${line//[[:cntrl:]]/ }"); done
    done
}

cl_plain_lines() {
    # Plain mode: the texts of a question or message, every line indented.
    local text line
    for text in "$@"; do
        [ -n "$text" ] || continue
        while IFS= read -r line; do printf '   %s\n' "${line//[[:cntrl:]]/ }"; done <<<"$text"
    done
}

cl_confirm() {
    # cl_confirm QUESTION [DETAIL...] - asks yes or no; nothing is assumed. -> 0 yes, 1 no (also Esc). CL_ESC is 1 when
    # it was Esc: a job that carries on after a no can stop there
    local question=$1 d_title='Please confirm' d_foot='Y yes   N no' d_kind='confirm' d_top=0 line
    local CL_OUT=$CL_OUT
    local -a d_lines=()
    CL_ESC=0
    cl_log INFO "asked: $question"
    if [ "$CL_MODE" != 'tui' ]; then
        printf '\n?? %s\n' "$question"
        shift
        cl_plain_lines "$@"
        if [ "$CL_TESTMODE" = 1 ]; then
            cl_answer_next || cl_answer_missing "$question"
            printf '> %s\n' "$CL_ANSWER"
        else
            printf 'Type y for yes or n for no, then Enter: '
            cl_drain_keys
            IFS= read -r CL_ANSWER <&3 || CL_ANSWER='n'
        fi
        case ${CL_ANSWER,,} in y | yes) cl_log INFO 'answer: yes'; return 0 ;; esac
        [ "${CL_ANSWER,,}" = 'esc' ] && CL_ESC=1
        cl_log INFO 'answer: no'
        return 1
    fi
    # the question is shown first; keys typed before it was there (a key pressed twice) do not answer it
    cl_dialog_lines "$@"
    cl_dialog_draw
    cl_flush
    cl_drain_keys 0.25
    while :; do
        cl_dialog_lines "$@"
        cl_wait_key cl_dialog_draw
        case $CL_KEY in
            DOWN) d_top=$((d_top + 1)) ;;
            UP) d_top=$((d_top - 1)) ;;
            PGDN | ' ') d_top=$((d_top + CL_DLG_ROWS)) ;;
            PGUP) d_top=$((d_top - CL_DLG_ROWS)) ;;
            y | Y)
                # yes only counts once the end of the text has been on the screen
                if [ "$CL_DLG_MORE" = 1 ]; then d_top=$((d_top + CL_DLG_ROWS)); continue; fi
                cl_log INFO 'answer: yes'
                return 0
                ;;
            n | N) cl_log INFO 'answer: no'; return 1 ;;
            ESC) CL_ESC=1; cl_log INFO 'answer: no (Esc)'; return 1 ;;
        esac
    done
}

cl_note() {
    # cl_note KIND TITLE TEXT... - a message that waits for Enter. KIND: OK, WARN, FAIL, INFO.
    local kind=$1 d_title=$2 d_foot='Enter OK' d_kind='note' d_top=0 line
    local CL_OUT=$CL_OUT
    local -a d_lines=()
    shift 2
    cl_tag_text "$kind"
    d_title="$CL_OUT $d_title"
    cl_log INFO "shown: $d_title: $*"
    if [ "$CL_MODE" != 'tui' ]; then
        printf '\n%s\n' "${d_title//[[:cntrl:]]/ }"
        cl_plain_lines "$@"
        if [ "$CL_TESTMODE" != 1 ]; then
            printf 'Press Enter: '
            cl_drain_keys
            IFS= read -r line <&3 || true
        fi
        return 0
    fi
    # shown first: an Enter that was pressed before the message was there does not close it unread
    cl_dialog_lines "$@"
    cl_dialog_draw
    cl_flush
    cl_drain_keys 0.25
    while :; do
        cl_dialog_lines "$@"
        cl_wait_key cl_dialog_draw
        case $CL_KEY in
            DOWN) d_top=$((d_top + 1)) ;;
            UP) d_top=$((d_top - 1)) ;;
            PGDN) d_top=$((d_top + CL_DLG_ROWS)) ;;
            PGUP) d_top=$((d_top - CL_DLG_ROWS)) ;;
            ENTER | ' ')
                if [ "$CL_DLG_MORE" = 1 ]; then d_top=$((d_top + CL_DLG_ROWS)); continue; fi
                return 0
                ;;
            ESC) return 0 ;;
        esac
    done
}

cl_ask() {
    # cl_ask LABEL [DEFAULT] [CHECK_FUNCTION] [HINT] - one typed value -> CL_ANSWER. CHECK_FUNCTION gets the value
    # and says 0 when it is good; HINT is shown when it is not. -> 1 when given up with Esc (or an empty answer in
    # plain mode when there is no default).
    local label=$1 default=${2:-} check=${3:-} hint=${4:-That value cannot be used.}
    local d_title='Type a value' d_foot='Enter accept   Esc give up' d_kind='ask' d_field="$default" d_error='' d_top=0 value typed
    local keep=$CL_OUT
    local -a d_lines=()
    if [ "$CL_MODE" != 'tui' ]; then
        while :; do
            printf '\n?? %s' "${label//[[:cntrl:]]/ }"
            [ -n "$default" ] && printf ' [%s]' "$default"
            printf ': '
            if [ "$CL_TESTMODE" = 1 ]; then
                cl_answer_next || cl_answer_missing "$label"
                value=$CL_ANSWER
                printf '%s\n' "$value"
            else
                cl_drain_keys
                IFS= read -r value <&3 || return 1
            fi
            typed=$value
            [ -z "$value" ] && value=$default
            if [ "$value" = '!esc' ]; then return 1; fi
            if [ -n "$check" ] && ! "$check" "$value"; then
                # Nobody can press Esc here. An empty line that gives no usable value means "go back"; after a
                # value that cannot be used, one more line says what Enter alone does at the next try - unless
                # an empty value is an answer of its own (the question says so then).
                if [ "$CL_TESTMODE" != 1 ] && [ -z "$typed" ]; then return 1; fi
                printf '   %s\n' "$hint"
                [ "$CL_TESTMODE" = 1 ] && { CL_ANSWER=''; return 1; }
                if [ -n "$default" ] && "$check" "$default"; then printf '   (Enter alone takes: %s)\n' "$default"
                elif [ -n "$default" ] || ! "$check" ''; then printf '   (Enter alone goes back.)\n'; fi
                continue
            fi
            CL_ANSWER=$value
            return 0
        done
    fi
    cl_drain_keys
    while :; do
        cl_dialog_lines "$label"
        printf '\e[?25h' >&4
        cl_wait_key cl_dialog_draw
        printf '\e[?25l' >&4
        case $CL_KEY in
            ESC) CL_OUT=$keep; return 1 ;;
            ENTER)
                # drawing used CL_OUT: the check function and the caller get it back as it was
                CL_OUT=$keep
                if [ -n "$check" ] && ! "$check" "$d_field"; then keep=$CL_OUT; d_error=$hint; continue; fi
                CL_ANSWER=$d_field
                return 0
                ;;
            BS) d_field=${d_field%?}; d_error='' ;;
            $'\x15') d_field=''; d_error='' ;;
            UP) d_top=$((d_top - 1)) ;;
            DOWN) d_top=$((d_top + 1)) ;;
            LEFT | RIGHT | HOME | END | PGUP | PGDN | TAB | DEL | OTHER | REDRAW) ;;
            *)
                # Ctrl+U empties the field; any other control key is not text
                [[ $CL_KEY == [[:cntrl:]] ]] && continue
                if [ "${#d_field}" -lt 200 ]; then d_field+=$CL_KEY; d_error=''; else d_error='No more than 200 characters.'; fi
                ;;
        esac
    done
}

cl_ask_secret() {
    # cl_ask_secret LABEL - a password, typed without being shown -> CL_SECRET. It is never written to the log.
    # -> 1 when given up
    local label=$1 d_title='Type a password' d_foot='Enter accept   Ctrl+U start again   Esc give up' d_kind='ask' d_field='' d_error='' d_top=0 value=''
    local CL_OUT=$CL_OUT
    local -a d_lines=()
    CL_SECRET=''
    if [ "$CL_MODE" != 'tui' ]; then
        printf '\n?? %s (not shown): ' "${label//[[:cntrl:]]/ }"
        if [ "$CL_TESTMODE" = 1 ]; then
            cl_answer_next || cl_answer_missing "$label"
            CL_SECRET=$CL_ANSWER
            CL_ANSWER=''
            printf '\n'
            return 0
        fi
        cl_drain_keys
        IFS= read -rs value <&3 || return 1
        printf '\n'
        CL_SECRET=$value
        [ -n "$value" ]
        return $?
    fi
    cl_drain_keys
    while :; do
        cl_dialog_lines "$label"
        cl_repeat '*' "${#value}"
        d_field=$CL_OUT
        printf '\e[?25h' >&4
        cl_wait_key cl_dialog_draw
        printf '\e[?25l' >&4
        case $CL_KEY in
            ESC) return 1 ;;
            ENTER) CL_SECRET=$value; return 0 ;;
            BS) value=${value%?}; d_error='' ;;
            $'\x15') value=''; d_error='' ;;
            UP) d_top=$((d_top - 1)) ;;
            DOWN) d_top=$((d_top + 1)) ;;
            LEFT | RIGHT | HOME | END | PGUP | PGDN | TAB | DEL | OTHER | REDRAW) ;;
            *)
                # Ctrl+U starts again (the usual way to clear a mistyped password); other control keys are not text
                [[ $CL_KEY == [[:cntrl:]] ]] && continue
                if [ "${#value}" -lt 200 ]; then value+=$CL_KEY; d_error=''; else d_error='No more than 200 characters.'; fi
                ;;
        esac
    done
}

cl_pick_draw() {
    # Draws the list of cl_pick (uses: title, shown (array of item indexes), sel, top, filter, items, widest).
    local width height left topr n row attr rows text
    cl_frame 'Up/Down choose   Enter take   type to narrow the list   Esc give up' || return 0
    # as wide as the longest item needs, as far as the screen allows; an item that is still too long ends in ".."
    width=$((CL_COLS - 12))
    [ "$width" -gt 76 ] && width=76
    [ $((widest + 7)) -gt "$width" ] && width=$((widest + 7))
    [ "$width" -gt $((CL_COLS - 4)) ] && width=$((CL_COLS - 4))
    height=$((CL_ROWS - 6))
    left=$(((CL_COLS - width) / 2 + 1))
    topr=4
    for ((row = topr; row < topr + height; row++)); do cl_fill "$row" "$left" "$width" "$A_DLG"; done
    cl_box "$topr" "$left" "$height" "$width" "$A_DLG" s "$title"
    cl_fit $((width - 6)) "Search: $filter"
    cl_put $((topr + 1)) $((left + 3)) "$A_DLG_HI" "$CL_OUT"
    rows=$((height - 4))
    [ "$sel" -lt "$top" ] && top=$sel
    [ "$sel" -ge $((top + rows)) ] && top=$((sel - rows + 1))
    [ "$top" -lt 0 ] && top=0
    for ((n = 0; n < rows && top + n < ${#shown[@]}; n++)); do
        attr=$A_DLG
        [ $((top + n)) -eq "$sel" ] && attr=$A_SEL
        text=" ${items[${shown[top + n]}]}"
        [ "${#text}" -gt $((width - 6)) ] && text="${text:0:width-8}.."
        cl_fit $((width - 6)) "$text"
        cl_put $((topr + 3 + n)) $((left + 3)) "$attr" "$CL_OUT"
    done
    if [ "${#shown[@]}" -eq 0 ]; then cl_put $((topr + 3)) $((left + 3)) "$A_DLG" ' (nothing matches)'; fi
}

cl_pick() {
    # cl_pick TITLE ITEM... - choose one item from a list -> CL_PICK (its number, starting at 0). Typing narrows a
    # long list. -> 1 when given up. In a test run the answer is the number (starting at 1) or the item's own text.
    local title=$1 sel=0 top=0 filter='' i line widest=0
    local CL_OUT=$CL_OUT
    shift
    local -a items=("$@") shown=()
    [ "${#items[@]}" -eq 0 ] && return 1
    for i in "${!items[@]}"; do [ "${#items[i]}" -gt "$widest" ] && widest=${#items[i]}; done
    if [ "$CL_MODE" != 'tui' ]; then
        printf '\n?? %s\n' "${title//[[:cntrl:]]/ }"
        for i in "${!items[@]}"; do printf '  %2d  %s\n' $((i + 1)) "${items[i]//[[:cntrl:]]/ }"; done
        if [ "$CL_TESTMODE" = 1 ]; then
            cl_answer_next || cl_answer_missing "$title"
            line=$CL_ANSWER
            printf '> %s\n' "$line"
        else
            printf 'Type a number and press Enter (nothing = give up): '
            cl_drain_keys
            IFS= read -r line <&3 || return 1
        fi
        [ -z "$line" ] && return 1
        # a number is read as a decimal number, also with zeros in front (08 is eight, not a mistake)
        if [[ $line =~ ^[0-9]{1,6}$ ]]; then
            line=$((10#$line))
            if [ "$line" -ge 1 ] && [ "$line" -le "${#items[@]}" ]; then CL_PICK=$((line - 1)); return 0; fi
            return 1
        fi
        for i in "${!items[@]}"; do
            if [ "${items[i]}" = "$line" ]; then CL_PICK=$i; return 0; fi
        done
        return 1
    fi
    cl_drain_keys
    while :; do
        shown=()
        for i in "${!items[@]}"; do
            if [ -z "$filter" ] || [[ ${items[i],,} == *"${filter,,}"* ]]; then shown+=("$i"); fi
        done
        [ "$sel" -ge "${#shown[@]}" ] && sel=$((${#shown[@]} - 1))
        [ "$sel" -lt 0 ] && sel=0
        cl_wait_key cl_pick_draw
        case $CL_KEY in
            UP) [ "$sel" -gt 0 ] && sel=$((sel - 1)) ;;
            DOWN) [ "$sel" -lt $((${#shown[@]} - 1)) ] && sel=$((sel + 1)) ;;
            PGUP) sel=$((sel - 10)) ;;
            PGDN) sel=$((sel + 10)) ;;
            HOME) sel=0 ;;
            END) sel=$((${#shown[@]} - 1)) ;;
            ESC) return 1 ;;
            ENTER)
                if [ "${#shown[@]}" -gt 0 ]; then CL_PICK=${shown[sel]}; return 0; fi
                ;;
            BS) filter=${filter%?}; sel=0; top=0 ;;
            LEFT | RIGHT | TAB | DEL | OTHER | REDRAW) ;;
            *)
                [[ $CL_KEY == [[:cntrl:]] ]] && continue
                if [ "${#filter}" -lt 40 ]; then filter+=$CL_KEY; sel=0; top=0; fi
                ;;
        esac
    done
}

cl_busy() {
    # cl_busy TEXT - says what is being done while a command runs (the next screen replaces it).
    local d_title='Working' d_foot='Please wait...' d_kind='busy' d_top=0
    local CL_OUT=$CL_OUT
    local -a d_lines=()
    if [ "$CL_MODE" != 'tui' ]; then printf '... %s\n' "${1//[[:cntrl:]]/ }"; return 0; fi
    cl_dialog_lines "$1"
    cl_dialog_draw
    cl_flush
}

cl_confirm_timed() {
    # cl_confirm_timed SECONDS QUESTION [DETAIL...] - like cl_confirm, but only waits SECONDS.
    # -> 0 yes, 1 no, 2 nobody answered in time. In a test run the prepared answer is y, n or wait.
    local seconds=$1 question=$2 d_title='Please confirm' d_foot='' d_kind='confirm' d_top=0 line end left first=1
    local CL_OUT=$CL_OUT
    local -a d_lines=()
    shift
    cl_log INFO "asked (for $seconds s): $question"
    end=$((SECONDS + seconds))
    if [ "$CL_MODE" != 'tui' ]; then
        printf '\n?? %s\n' "$question"
        shift
        cl_plain_lines "$@"
        if [ "$CL_TESTMODE" = 1 ]; then
            cl_answer_next || cl_answer_missing "$question"
            printf '> %s\n' "$CL_ANSWER"
            if [ "${CL_ANSWER,,}" = 'wait' ]; then
                while [ "$SECONDS" -lt "$end" ]; do sleep 1; done
                cl_log INFO 'answer: none in time'
                return 2
            fi
        else
            printf 'Type y for yes or n for no, then Enter (you have %s seconds): ' "$seconds"
            cl_drain_keys
            if ! IFS= read -r -t "$seconds" CL_ANSWER <&3; then printf '\n'; cl_log INFO 'answer: none in time'; return 2; fi
        fi
        case ${CL_ANSWER,,} in y | yes) cl_log INFO 'answer: yes'; return 0 ;; esac
        cl_log INFO 'answer: no'
        return 1
    fi
    while :; do
        left=$((end - SECONDS))
        if [ "$left" -le 0 ]; then cl_log INFO 'answer: none in time'; return 2; fi
        d_foot="Y yes   N no   (no answer in $left seconds counts as no)"
        cl_dialog_lines "$@"
        cl_dialog_draw
        cl_flush
        if [ "$first" = 1 ]; then
            # the question is on the screen now; a key that was pressed before that (a second y) does not count
            first=0
            cl_drain_keys 0.25
        fi
        if cl_key 1; then
            if [ "$CL_SMALL" = 1 ]; then
                # nothing of the question can be seen in a window this small: only Q (leave) is taken
                case $CL_KEY in q | Q) cl_log INFO 'left with Q (window too small)'; cl_leave 0 ;; esac
                continue
            fi
            case $CL_KEY in
                DOWN) d_top=$((d_top + 1)) ;;
                UP) d_top=$((d_top - 1)) ;;
                PGDN | ' ') d_top=$((d_top + CL_DLG_ROWS)) ;;
                PGUP) d_top=$((d_top - CL_DLG_ROWS)) ;;
                y | Y)
                    if [ "$CL_DLG_MORE" = 1 ]; then d_top=$((d_top + CL_DLG_ROWS)); continue; fi
                    cl_log INFO 'answer: yes'
                    return 0
                    ;;
                n | N | ESC) cl_log INFO 'answer: no'; return 1 ;;
            esac
        fi
        if [ "$CL_GONE" = 1 ]; then cl_log INFO 'the terminal is gone'; cl_leave 0; fi
        if [ "$CL_RESIZED" = 1 ]; then CL_RESIZED=0; cl_ui_size; fi
    done
}

# ---- long commands with their own output ----------------------------------------------------
# cl_show_begin TITLE; cl_show_cmd COMMAND...; (more cl_show_cmd); cl_show_end [LAST LINE]

cl_show_begin() {
    # Leaves the toolbox screen, so that what a long command prints can be read while it runs.
    # wiped first, for the same reason as in cl_ui_stop: on the console of a VM the output of the command would
    # otherwise be written across the page that is still on the screen
    if [ "$CL_MODE" = 'tui' ]; then printf '\e[0m\e[2J\e[H\e[?1049l' >&4; fi
    cl_show_text ''
    cl_show_text "=== $1 ==="
}

cl_show_text() {
    # One line on the normal screen.
    if [ "$CL_MODE" = 'tui' ]; then printf '%s\n' "$1" >&4; else printf '%s\n' "$1"; fi
}

cl_show_cmd() {
    # cl_show_cmd [-t SECONDS] COMMAND ARGS... - one command that changes something, its output on the screen and
    # in the log. Ctrl+C does not stop it, and neither does a connection that drops while it runs: the part that
    # writes the log ignores the hang-up, so the command is never cut off by a closed window. -> CL_RC, the
    # command's exit code
    local limit=1800 shown
    if [ "${1:-}" = '-t' ]; then limit=$2; shift 2; fi
    shown=$(cl_quote "$@")
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "$shown"; cl_show_text "(trial run, not started) $shown"; CL_RC=0; return 0; fi
    cl_log RUN "$shown"
    cl_show_text ''
    cl_show_text "\$ $shown"
    cl_int_off
    if [ "$CL_MODE" = 'tui' ]; then
        LC_ALL=C timeout "$limit" "$@" 2>&1 </dev/null | (cl_tee) 2>/dev/null >&4
        CL_RC=${PIPESTATUS[0]}
    else
        LC_ALL=C timeout "$limit" "$@" 2>&1 </dev/null | (cl_tee) 2>/dev/null
        CL_RC=${PIPESTATUS[0]}
    fi
    cl_int_on
    if [ "$CL_RC" -ne 0 ]; then cl_log WARN "exit code $CL_RC from: $shown"; fi
    return "$CL_RC"
}

cl_show_end() {
    # cl_show_end [LAST LINE] - waits for Enter and goes back to the toolbox screen.
    local line
    cl_show_text ''
    cl_show_text "=== ${1:-Finished.} ==="
    if [ "$CL_MODE" = 'tui' ]; then
        printf 'Press Enter to go back to the toolbox. ' >&4
        # an Enter that was pressed while the command still ran does not close its output unread
        cl_drain_keys 0.25
        while :; do
            if cl_key 0.5; then [ "$CL_KEY" = 'ENTER' ] && break; fi
            [ "$CL_GONE" = 1 ] && cl_leave 0
        done
        # the line ends here, so that the prompt of the shell does not land behind it when the toolbox is left
        printf '\n\e[?1049h\e[?25l' >&4
        cl_ui_size
    fi
    return 0
}

cl_show_run() {
    # cl_show_run TITLE COMMAND ARGS... - one long command from begin to end -> CL_RC
    local title=$1 rc
    shift
    cl_show_begin "$title"
    cl_show_cmd "$@"
    rc=$CL_RC
    if [ "$rc" -eq 0 ]; then cl_show_end 'Finished.'; else cl_show_end "This ended with an error (code $rc)."; fi
    CL_RC=$rc
    return "$rc"
}

# ======================================================================================
# 30-undo.sh - "Put it back": before a job changes a file it saves a copy, so the change
# can be undone later (Toolbox > Put it back).
#
# A record is a folder under $CL_STATE_DIR/undo (only root can read it):
#   what.txt    one line: what was changed, in plain words
#   tag.txt     which job made it (the job's cl_undo_after_<tag> function, if there is one,
#               is run after the files are back - for example to load the network settings again)
#   files.tsv   number <TAB> path <TAB> 1 (the file existed) or 0 (it did not); for a file in the home folder of a
#               person also <TAB> the account: it is read and put back with the rights of that account
#   files/<n>   the saved copies
#   notes.tsv   name <TAB> value - other things worth remembering (an old host name)
#   done        written last: a record without it was never finished
#
# A job uses:   cl_undo_begin TAG TEXT; cl_undo_save FILE...; cl_undo_note NAME VALUE; cl_undo_end
#               (cl_undo_save_own ACCOUNT FILE... for files in the home folder of a person)
# ======================================================================================

CL_UNDO_DIR=''
CL_U_DIR=()
CL_U_TEXT=()
CL_U_TAG=()
CL_U_WHEN=()

cl_undo_begin() {
    # cl_undo_begin TAG TEXT - starts a record -> CL_UNDO_DIR. 1 when it cannot be made (then do not change anything).
    local tag=$1 text=$2 stamp
    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    CL_UNDO_DIR="$CL_STATE_DIR/undo/$stamp-$tag"
    if ! mkdir -p -m 0700 -- "$CL_STATE_DIR" "$CL_STATE_DIR/undo" 2>/dev/null; then CL_UNDO_DIR=''; return 1; fi
    local n=1
    while [ -e "$CL_UNDO_DIR" ]; do n=$((n + 1)); CL_UNDO_DIR="$CL_STATE_DIR/undo/$stamp-$tag-$n"; done
    if ! mkdir -m 0700 -- "$CL_UNDO_DIR" "$CL_UNDO_DIR/files" 2>/dev/null; then CL_UNDO_DIR=''; return 1; fi
    printf '%s\n' "$text" >"$CL_UNDO_DIR/what.txt"
    printf '%s\n' "$tag" >"$CL_UNDO_DIR/tag.txt"
    # the moment itself (seconds since 1970): the name of the folder holds the local time, which stops being
    # comparable when the time zone of the computer is changed afterwards
    printf '%s\n' "${EPOCHSECONDS:-$(date +%s)}" >"$CL_UNDO_DIR/when.txt"
    : >"$CL_UNDO_DIR/files.tsv"
    : >"$CL_UNDO_DIR/notes.tsv"
    cl_log INFO "undo record started: $CL_UNDO_DIR ($text)"
    return 0
}

cl_undo_save() {
    # cl_undo_save FILE... - keeps a copy of each file as it is now (or the fact that it does not exist yet).
    # -> 1 when a copy could not be made (then do not change that file).
    local file n
    [ -n "$CL_UNDO_DIR" ] || return 1
    for file in "$@"; do
        n=$(($(wc -l <"$CL_UNDO_DIR/files.tsv") + 1))
        if [ -e "$file" ]; then
            cp -a -- "$file" "$CL_UNDO_DIR/files/$n" 2>/dev/null || return 1
            printf '%s\t%s\t1\n' "$n" "$file" >>"$CL_UNDO_DIR/files.tsv"
        else
            printf '%s\t%s\t0\n' "$n" "$file" >>"$CL_UNDO_DIR/files.tsv"
        fi
    done
    return 0
}

cl_undo_save_own() {
    # cl_undo_save_own ACCOUNT FILE... - cl_undo_save for files in the home folder of ACCOUNT, read with its rights
    local who=$1 file n copy
    shift
    [ -n "$CL_UNDO_DIR" ] && [ -n "$who" ] || return 1
    cl_as "$who"
    for file in "$@"; do
        n=$(($(wc -l <"$CL_UNDO_DIR/files.tsv") + 1))
        copy="$CL_UNDO_DIR/files/$n"
        # what is there: nothing, a file (with its rights), a link (with the place it leads to), or something else
        cl_read ${CL_AS[@]+"${CL_AS[@]}"} /bin/sh -c 'if [ -L "$1" ]; then echo "link $(readlink -- "$1")"; elif [ -f "$1" ]; then stat -c "file %a" -- "$1"
            elif [ -e "$1" ]; then echo other; else echo none; fi' sh "$file" || return 1
        case $CL_OUT in
            none) printf '%s\t%s\t0\t%s\n' "$n" "$file" "$who" >>"$CL_UNDO_DIR/files.tsv"; continue ;;
            'link '?*) ln -s -- "${CL_OUT#link }" "$copy" 2>/dev/null || return 1 ;;
            'file '?*)
                LC_ALL=C timeout 30 ${CL_AS[@]+"${CL_AS[@]}"} cat -- "$file" 2>/dev/null </dev/null >"$copy" || return 1
                chmod -- "${CL_OUT#file }" "$copy" 2>/dev/null || return 1
                ;;
            *) return 1 ;;
        esac
        printf '%s\t%s\t1\t%s\n' "$n" "$file" "$who" >>"$CL_UNDO_DIR/files.tsv"
    done
    return 0
}

cl_undo_note() {
    # cl_undo_note NAME VALUE - remembers a value in the record (never a password)
    [ -n "$CL_UNDO_DIR" ] || return 1
    printf '%s\t%s\n' "$1" "$2" >>"$CL_UNDO_DIR/notes.tsv"
}

cl_undo_get() {
    # cl_undo_get RECORD_DIR NAME -> CL_OUT, the value remembered with cl_undo_note ('' when there is none)
    local name value
    CL_OUT=''
    [ -r "$1/notes.tsv" ] || return 1
    while IFS=$'\t' read -r name value; do
        if [ "$name" = "$2" ]; then CL_OUT=$value; return 0; fi
    done <"$1/notes.tsv"
    return 1
}

cl_undo_end() {
    # Closes the record: from now on it is offered under "Put it back".
    [ -n "$CL_UNDO_DIR" ] || return 1
    : >"$CL_UNDO_DIR/done"
    CL_UNDO_DIR=''
}

cl_undo_drop() {
    # Throws the record away again (the job changed nothing after all).
    if [ -n "$CL_UNDO_DIR" ] && [[ $CL_UNDO_DIR == "$CL_STATE_DIR/undo/"* ]]; then rm -rf -- "$CL_UNDO_DIR"; fi
    CL_UNDO_DIR=''
}

cl_undo_list() {
    # The finished records, newest first -> CL_U_DIR, CL_U_TEXT, CL_U_TAG, CL_U_WHEN (same order). Order and
    # times come from the moment kept in each record (when.txt), so both stay right when the time zone of the
    # computer was changed in between. Records of the first versions have only the local time in their name.
    local dir name stamp when shown
    CL_U_DIR=(); CL_U_TEXT=(); CL_U_TAG=(); CL_U_WHEN=()
    [ -d "$CL_STATE_DIR/undo" ] || return 0
    while IFS=$'\t' read -r when dir; do
        [ -n "$dir" ] || continue
        shown=''
        if [ "$when" != 0 ]; then shown=$(date -d "@$when" '+%Y-%m-%d %H:%M' 2>/dev/null) || shown=''; fi
        if [ -z "$shown" ]; then
            name=${dir##*/}
            stamp=${name:0:15}
            shown="${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}"
        fi
        CL_U_DIR+=("$dir")
        CL_U_TEXT+=("$(head -n 1 "$dir/what.txt" 2>/dev/null)")
        CL_U_TAG+=("$(head -n 1 "$dir/tag.txt" 2>/dev/null)")
        CL_U_WHEN+=("$shown")
    done < <(
        find "$CL_STATE_DIR/undo" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | while IFS= read -r dir; do
            [ -f "$dir/done" ] || continue
            [ -f "$dir/put-back" ] && continue
            when=''
            if [ -f "$dir/when.txt" ]; then IFS= read -r when <"$dir/when.txt" || :; fi
            if ! [[ $when =~ ^[0-9]+$ ]]; then
                name=${dir##*/}
                stamp=${name:0:15}
                when=$(date -d "${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}:${stamp:13:2}" +%s 2>/dev/null) || when=0
                [[ $when =~ ^[0-9]+$ ]] || when=0
            fi
            printf '%s\t%s\n' "$when" "$dir"
        done | sort -t $'\t' -k1,1nr -k2,2r
    )
    return 0
}

cl_undo_forget() {
    # cl_undo_forget TAG - throws away the finished records of one tag that were not put back: what they would put
    # back makes no sense any more (the job says when). Nothing on the system changes.
    local tag=$1 i
    cl_undo_list
    for i in "${!CL_U_DIR[@]}"; do
        [ "${CL_U_TAG[i]}" = "$tag" ] || continue
        [[ ${CL_U_DIR[i]} == "$CL_STATE_DIR/undo/"?* ]] || continue
        if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "forget the record ${CL_U_DIR[i]}"; continue; fi
        rm -rf -- "${CL_U_DIR[i]}" && cl_log INFO "forgot the record ${CL_U_DIR[i]} (${CL_U_TEXT[i]})"
    done
    return 0
}

cl_undo_restore_own() {
    # cl_undo_restore_own ACCOUNT COPY PATH EXISTED - puts one file in the home folder of ACCOUNT back, with its rights
    local who=$1 copy=$2 path=$3 existed=$4
    if [ "$existed" = 1 ] && [ ! -L "$copy" ]; then
        cl_put_own "$who" "$path" "$(stat -c %a -- "$copy" 2>/dev/null)" <"$copy"
        return
    fi
    # it was not there before and it is gone already (perhaps with the whole account)
    if [ "$existed" != 1 ] && [ ! -e "$path" ] && [ ! -L "$path" ]; then return 0; fi
    cl_as "$who"
    if [ "$existed" = 1 ]; then LC_ALL=C timeout 30 ${CL_AS[@]+"${CL_AS[@]}"} ln -sfn -- "$(readlink -- "$copy")" "$path" >/dev/null 2>&1 </dev/null
    else LC_ALL=C timeout 30 ${CL_AS[@]+"${CL_AS[@]}"} rm -f -- "$path" >/dev/null 2>&1 </dev/null; fi
}

cl_undo_restore_files() {
    # cl_undo_restore_files RECORD_DIR - puts every saved file back as it was (a file that did not exist before is
    # removed). -> 1 when something could not be put back (CL_OUT names the file)
    local dir=$1 n path existed who rc=0 bad=''
    CL_OUT=''
    [ -r "$dir/files.tsv" ] || { CL_OUT='the record has no list of files'; return 1; }
    while IFS=$'\t' read -r n path existed who; do
        [ -n "$path" ] || continue
        if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "put back $path${who:+ (as $who)}"; continue; fi
        if [ -n "$who" ]; then
            if cl_undo_restore_own "$who" "$dir/files/$n" "$path" "$existed"; then cl_log RUN "put back $path (as $who)"
            else bad=$path; rc=1; cl_log WARN "could not put back $path (as $who)"; fi
        elif [ "$existed" = 1 ]; then
            if cp -a -- "$dir/files/$n" "$path" 2>/dev/null; then cl_log RUN "put back $path"
            else bad=$path; rc=1; cl_log WARN "could not put back $path"; fi
        else
            if rm -f -- "$path" 2>/dev/null; then cl_log RUN "removed $path (it did not exist before)"
            else bad=$path; rc=1; cl_log WARN "could not remove $path"; fi
        fi
    done <"$dir/files.tsv"
    CL_OUT=$bad
    return "$rc"
}

# ======================================================================================
# 35-system.sh - helpers that touch the system: who started the toolbox, packages,
# services, and the guard that takes a change back when nobody confirms it.
# ======================================================================================

CL_PERSON=''

cl_person() {
    # Who started the toolbox? With sudo that is the person behind it -> CL_PERSON
    local name=${SUDO_USER:-}
    if [ -z "$name" ] || [ "$name" = 'root' ]; then name=$(logname 2>/dev/null) || name=''; fi
    if [ -z "$name" ]; then name=$(id -un 2>/dev/null) || name='root'; fi
    CL_PERSON=$name
}

# ---- services -------------------------------------------------------------------------

cl_unit_exists() {
    # 0 when systemd knows a unit of that name (ssh.service, ssh.socket ...)
    local state
    state=$(LC_ALL=C systemctl show -p LoadState --value "$1" 2>/dev/null) || return 1
    [ -n "$state" ] && [ "$state" != 'not-found' ]
}

cl_unit_active() {
    # 0 when the unit runs now
    systemctl is-active --quiet "$1" 2>/dev/null
}

cl_unit_enabled() {
    # 0 when the unit starts by itself with the computer
    local state
    state=$(LC_ALL=C systemctl is-enabled "$1" 2>/dev/null) || true
    case $state in enabled | enabled-runtime | static | alias | indirect | generated) return 0 ;; esac
    return 1
}

cl_unit_masked() {
    # 0 when the unit is masked (somebody forbade it to start)
    local state
    state=$(LC_ALL=C systemctl is-enabled "$1" 2>/dev/null) || true
    case $state in masked | masked-runtime) return 0 ;; esac
    return 1
}

cl_unit_linked() {
    # 0 when the computer is set to start the unit by itself, also while the unit is masked: a mask hides that from
    # "systemctl is-enabled", but the links stay and count again as soon as the mask is gone
    local link dir=${CL_UNIT_DIR:-/etc/systemd/system}   # (the tests point it at a folder of their own)
    for link in "$dir"/*.wants/"$1" "$dir"/*.requires/"$1"; do
        [ -L "$link" ] && return 0
    done
    return 1
}

# ---- packages (Ubuntu and Debian) -----------------------------------------------------

cl_pkg_installed() {
    # 0 when the package is installed
    local state
    state=$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) || return 1
    [ "$state" = 'installed' ]
}

cl_pkg_lists_old() {
    # 0 when the package lists are missing or older than a day (then "apt-get update" comes first)
    local newest now
    newest=$(find /var/lib/apt/lists -maxdepth 1 -type f -name '*_Packages*' -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1)
    newest=${newest%%.*}
    [ -n "$newest" ] || return 0
    printf -v now '%(%s)T' -1
    [ $((now - newest)) -gt 86400 ]
}

cl_pkg_plan() {
    # cl_pkg_plan PACKAGE... -> CL_OUT one plain line like "12 new packages, 45 MB to download, about 160 MB on the
    # disk". 1 when apt cannot say.
    # It comes from a simulation ("apt-get -s"), which changes nothing, also when the toolbox runs as root.
    # NEVER "apt-get install --assume-no" here: apt asks nothing and installs at once when the named packages need
    # no others, so that look-ahead would install before the person was asked (seen on the test system).
    local out line name count='' down=0 disk=0 sized=0 text
    local -a names=()
    out=$(LC_ALL=C timeout 60 apt-get -s install "$@" 2>/dev/null </dev/null) || { CL_OUT=''; return 1; }
    while IFS= read -r line; do
        case $line in
            'Inst '*)
                name=${line#Inst }
                name=${name%% *}
                [[ $name =~ ^[a-z0-9][a-z0-9+.:-]*$ ]] && names+=("$name")
                ;;
            *' newly installed, '*)
                if [[ $line =~ ([0-9]+)\ newly\ installed ]]; then count=$((10#${BASH_REMATCH[1]})); fi
                ;;
        esac
    done <<<"$out"
    [ -n "$count" ] || { CL_OUT=''; return 1; }
    if [ "$count" -eq 1 ]; then text='1 new package'; else text="$count new packages"; fi
    # how much that is: the size fields of the package records (the download in bytes, on the disk in KiB)
    if [ "${#names[@]}" -gt 0 ]; then
        out=$(LC_ALL=C timeout 30 apt-cache show --no-all-versions "${names[@]}" 2>/dev/null </dev/null)
        while IFS= read -r line; do
            case $line in
                'Size: '*)
                    name=${line#Size: }
                    if [[ $name =~ ^[0-9]{1,12}$ ]]; then down=$((down + 10#$name)); sized=$((sized + 1)); fi
                    ;;
                'Installed-Size: '*)
                    name=${line#Installed-Size: }
                    if [[ $name =~ ^[0-9]{1,12}$ ]]; then disk=$((disk + 10#$name * 1024)); fi
                    ;;
            esac
        done <<<"$out"
        if [ "$sized" -eq "${#names[@]}" ]; then
            cl_human "$down"
            text+=", $CL_OUT to download"
            cl_human "$disk"
            text+=", about $CL_OUT on the disk"
        fi
    fi
    CL_OUT=$text
    return 0
}

cl_apt() {
    # cl_apt [-t SECONDS] ARGS... - apt-get that never stops to ask: answers are the safe defaults, your own changed
    # settings files are kept, and it waits when another package job is running. Use inside cl_show_begin / cl_show_end.
    local limit=1800
    if [ "${1:-}" = '-t' ]; then limit=$2; shift 2; fi
    cl_show_cmd -t "$limit" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get -y \
        -o DPkg::Lock::Timeout=120 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
}

cl_pkg_install() {
    # cl_pkg_install TITLE PACKAGE... - installs packages with their output on the screen. Ask BEFORE calling it.
    # -> 0 when every package is installed afterwards. On another system family: 1 and CL_OUT says why.
    local title=$1 pkg missing=0
    shift
    cl_need_family debian || return 1
    cl_show_begin "$title"
    if cl_pkg_lists_old; then cl_apt -t 300 update; fi
    cl_apt install "$@"
    if [ "$CL_DRYRUN" != 1 ]; then
        for pkg in "$@"; do
            case $pkg in -*) continue ;; esac
            cl_pkg_installed "$pkg" || missing=1
        done
    fi
    if [ "$missing" = 0 ]; then cl_show_end 'Installed.'; CL_OUT=''; return 0; fi
    cl_show_end 'Not everything could be installed. The lines above say why.'
    CL_OUT='Not everything could be installed. The reason is in the lines the package tool printed (also in the log).'
    return 1
}

# ---- the guard: a change that is taken back unless somebody confirms it ---------------------
# For changes that can lock you out (the network address, remote sign-in). The order is always:
#   record finished (cl_undo_end) -> cl_guard_start -> make the change -> cl_confirm_timed -> cl_guard_stop
# The taking back is done by the system itself (a systemd timer), so it also happens when the connection to the
# toolbox is gone.

cl_keep_copy() {
    # Keeps a copy of the toolbox where the system can find it later -> 0 when the copy is there
    [ -n "$CL_SELF" ] && [ -f "$CL_SELF" ] || return 1
    mkdir -p -m 0700 -- "$CL_STATE_DIR" 2>/dev/null || return 1
    if [ "$CL_SELF" != "$CL_STATE_DIR/toolbox.sh" ]; then
        cp -f -- "$CL_SELF" "$CL_STATE_DIR/toolbox.sh" 2>/dev/null || return 1
    fi
    chmod 0700 -- "$CL_STATE_DIR/toolbox.sh" 2>/dev/null
    return 0
}

cl_guard_start() {
    # cl_guard_start RECORD_DIR SECONDS - from now on the record is put back after SECONDS unless cl_guard_stop
    # comes first. -> 1 when the guard could not be set (then do NOT make the change)
    local dir=$1 seconds=$2 unit
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "guard: put $dir back after $seconds s"; return 0; fi
    cl_have systemd-run || return 1
    cl_keep_copy || return 1
    unit="cyberlab-takeback-$$-$RANDOM"
    printf '%s\n' "$unit" >"$dir/guard" || return 1
    # the system starts it later with nothing of our environment: it is told where the records and the log are
    cl_run systemd-run --quiet --unit="$unit" --on-active="${seconds}s" --timer-property=AccuracySec=1s \
        --setenv="CL_STATE_DIR=$CL_STATE_DIR" --setenv="CL_LOG=$CL_LOG" \
        /bin/bash "$CL_STATE_DIR/toolbox.sh" --put-back "$dir" || return 1
    return 0
}

cl_guard_stop() {
    # cl_guard_stop RECORD_DIR - the change stays: stops the guard. -> 0 stopped in time, 2 the guard had already
    # put the record back
    local dir=$1 unit=''
    [ "$CL_DRYRUN" = 1 ] && return 0
    [ -r "$dir/guard" ] && unit=$(head -n 1 "$dir/guard")
    if [ -n "$unit" ]; then
        systemctl stop "$unit.timer" >/dev/null 2>&1
        cl_log INFO "guard stopped: $unit"
    fi
    # the guard may be at work this very second: give it a moment to finish
    local n=0
    while [ -f "$dir/putting-back" ] && [ ! -f "$dir/put-back" ] && [ "$n" -lt 30 ]; do sleep 1; n=$((n + 1)); done
    rm -f -- "$dir/guard" 2>/dev/null
    [ -f "$dir/put-back" ] && return 2
    return 0
}

cl_guard_wait() {
    # cl_guard_wait RECORD_DIR [SECONDS] - nobody confirmed: waits until the guard has put the record back.
    # -> 0 when it has
    local dir=$1 limit=${2:-45} n=0
    [ "$CL_DRYRUN" = 1 ] && return 0
    while [ ! -f "$dir/put-back" ] && [ "$n" -lt "$limit" ]; do sleep 1; n=$((n + 1)); done
    [ -f "$dir/put-back" ]
}

cl_guard_pending() {
    # Is a guarded change still waiting for its yes (for example because the connection moved to a new address)?
    # Then ask here. -> 0 always
    local dir unit what
    [ -d "$CL_STATE_DIR/undo" ] || return 0
    for dir in "$CL_STATE_DIR"/undo/*/; do
        dir=${dir%/}
        [ -f "$dir/guard" ] && [ ! -f "$dir/put-back" ] || continue
        unit=$(head -n 1 "$dir/guard" 2>/dev/null)
        [ -n "$unit" ] && systemctl is-active --quiet "$unit.timer" 2>/dev/null || continue
        what=$(head -n 1 "$dir/what.txt" 2>/dev/null)
        if cl_confirm "Keep this change?  $what" 'It was made a moment ago and waits for a yes. Without one the old settings come back by themselves.'; then
            cl_guard_stop "$dir"
            if [ $? -eq 2 ]; then cl_note WARN 'Too late' 'The time was over a moment before your answer: the old settings are back.'
            else cl_note OK 'Kept' "$what" 'To take it away again later: Toolbox > Put it back.'; fi
        else
            cl_guard_stop "$dir"
            cl_busy 'Putting the old settings back...'
            if cl_put_back "$dir"; then cl_note OK 'Taken back' 'The old settings are in use again.'
            else cl_note FAIL 'Not everything is back' "$CL_OUT"; fi
        fi
    done
    return 0
}

cl_put_back() {
    # cl_put_back RECORD_DIR - puts a record back: the saved files, then the job's own after-step
    # (cl_undo_after_<tag>: load the settings again). Marks the record as put back. -> 0 when everything went back;
    # CL_OUT names what did not.
    local dir=$1 tag rc=0 problem=''
    [ -f "$dir/done" ] || { CL_OUT='this record was never finished'; return 1; }
    [ -f "$dir/put-back" ] && { CL_OUT=''; return 0; }
    : >"$dir/putting-back" 2>/dev/null
    tag=$(head -n 1 "$dir/tag.txt" 2>/dev/null)
    cl_log INFO "putting back: $dir ($(head -n 1 "$dir/what.txt" 2>/dev/null))"
    if ! cl_undo_restore_files "$dir"; then rc=1; problem="could not put back $CL_OUT"; fi
    if [ -n "$tag" ] && declare -F "cl_undo_after_$tag" >/dev/null; then
        if ! "cl_undo_after_$tag" "$dir"; then rc=1; problem="${problem:+$problem; }${CL_OUT:-the settings could not be loaded again}"; fi
    fi
    if [ "$CL_DRYRUN" != 1 ]; then : >"$dir/put-back" 2>/dev/null; fi
    rm -f -- "$dir/putting-back" 2>/dev/null
    cl_log INFO "put back: $dir (result $rc${problem:+: $problem})"
    CL_OUT=$problem
    return "$rc"
}

# ---- accounts -------------------------------------------------------------------------

cl_password_state() {
    # cl_password_state NAME -> CL_OUT: has (a usable password), locked, none, or unknown
    local out status
    CL_OUT='unknown'
    out=$(LC_ALL=C passwd -S "$1" 2>/dev/null) || return 1
    status=$(printf '%s' "$out" | awk '{print $2}')
    case $status in
        P | PS) CL_OUT='has' ;;
        L | LK) CL_OUT='locked' ;;
        NP) CL_OUT='none' ;;
    esac
    return 0
}

cl_set_password() {
    # cl_set_password NAME - asks twice for a new password of that account and sets it (the password is typed
    # unseen, never on a command line, never in the log). -> 0 set, 1 given up or not set (CL_OUT says why)
    local name=$1 first='' second=''
    CL_OUT=''
    while :; do
        cl_ask_secret "New password for $name (at least 8 characters)" || { CL_OUT=''; return 1; }
        first=$CL_SECRET
        if [ "${#first}" -lt 8 ]; then
            cl_note WARN 'Too short' 'A password needs at least 8 characters. Nothing was changed.'
            [ "$CL_TESTMODE" = 1 ] && { CL_OUT='too short'; return 1; }
            continue
        fi
        cl_ask_secret 'The same password once more' || { CL_OUT=''; return 1; }
        second=$CL_SECRET
        CL_SECRET=''
        if [ "$first" != "$second" ]; then
            cl_note WARN 'Not the same' 'The two passwords are not the same. Nothing was changed.'
            [ "$CL_TESTMODE" = 1 ] && { CL_OUT='not the same'; return 1; }
            continue
        fi
        break
    done
    if cl_run_in "$name:$first" chpasswd; then first=''; CL_OUT=''; return 0; fi
    first=''
    return 1
}

# ======================================================================================
# 36-firewall.sh - the firewall program ufw: does it let one TCP port in, open that port,
# close it again. The pages Remote sign-in (SSH) and Remote desktop (VNC) both use it, so
# they read and change the firewall in the same way.
#
# How the real ufw behaves (0.36.2, measured on Ubuntu Server 24.04):
# - The first rule in the list that fits a connection decides.
# - It keeps only ONE rule for exactly "this port, from every address", whatever that rule
#   does. "ufw allow 22/tcp" turns an existing "deny 22/tcp" round and leaves it on its
#   place, and "ufw deny 22/tcp" turns it back. But "ufw prepend allow 22/tcp" then answers
#   "Skipping inserting existing rule", changes nothing and still ends with 0.
# - "ufw insert N" counts every port group of an application profile as a rule of its own,
#   but takes N for a place among the IPv6 rules as soon as it is higher than the number of
#   rules counted WITHOUT those groups.
# So: when the very rule for this port refuses it, it is turned round in its place. When
# another rule refuses the port, a new rule goes to the top (an older one for the port is
# taken out for that). Both come back with "Put it back".
#
# A job uses:   cl_ufw_read PORT "$(what 'ufw status verbose' printed)"
#               cl_undo_begin TAG TEXT; cl_ufw_note PORT; cl_undo_end; cl_ufw_open PORT COMMENT
#               and in its cl_undo_after_TAG:   cl_ufw_close RECORD_DIR
# ======================================================================================

CL_UFW_RULES="${CL_UFW_RULES:-/etc/ufw/user.rules}"
CL_UFW_OPEN=0
CL_UFW_NOTE=''
CL_UFW_TOP=0
CL_UFW_RULE=''
CL_UFW_SELF=0
CL_UFW_HOW='end'
CL_UFW_ACT=''
CL_UFW_POS=0
CL_UFW_TEXT=''

cl_port_in() {
    # cl_port_in PORT SPEC - 0 when a firewall entry like 22, 22/tcp, 20:30/tcp, 20-30/tcp or 22,80/tcp covers the
    # TCP port PORT
    local port=$1 spec=$2 part lo hi
    local -a parts=()
    case $spec in */udp) return 1 ;; esac
    spec=${spec%/tcp}
    IFS=, read -ra parts <<<"$spec"
    for part in ${parts[@]+"${parts[@]}"}; do
        lo=${part%%[:-]*}
        hi=${part##*[:-]}
        [[ $lo =~ ^[0-9]{1,5}$ && $hi =~ ^[0-9]{1,5}$ ]] || continue
        if [ "$port" -ge "$((10#$lo))" ] && [ "$port" -le "$((10#$hi))" ]; then return 0; fi
    done
    return 1
}

cl_ufw_read() {
    # cl_ufw_read PORT TEXT - does ufw let the TCP port in? TEXT is what "ufw status verbose" printed, for a firewall
    # that is on. -> CL_UFW_OPEN: 1 for every address, 2 for some of them only (CL_UFW_NOTE says for which), 0 not
    # at all. CL_UFW_TOP=1: a rule that refuses the port comes first (CL_UFW_RULE shows it), so a new rule has to
    # stand above it; CL_UFW_SELF=1: that rule is the very one for this port, and turning it round is enough.
    # Only rules for incoming connections count, and only those for IPv4 (the "(v6)" rows repeat them).
    local port=$1 out=$2 line to action from first some='' notif='' notrule='' decided=0
    local re='^(.*[^ ]) +(ALLOW|DENY|REJECT|LIMIT)( IN| OUT| FWD)? +([^ ].*)$'
    CL_UFW_OPEN=0; CL_UFW_NOTE=''; CL_UFW_TOP=0; CL_UFW_RULE=''; CL_UFW_SELF=0
    while IFS= read -r line; do
        # the comment goes first: it may hold any word
        line=${line%%#*}
        [[ $line =~ $re ]] || continue
        to=${BASH_REMATCH[1]}; action=${BASH_REMATCH[2]}; from=${BASH_REMATCH[4]}
        case ${BASH_REMATCH[3]} in ' OUT' | ' FWD') continue ;; esac
        [[ $to == *'(v6)'* ]] && continue
        # a rule that is logged says so behind the address: "Anywhere                   (log)"
        cl_trim "$from"; from=${CL_OUT%'(log)'}; from=${from%'(log-all)'}
        cl_trim "$from"; from=${CL_OUT%/tcp}
        first=${to%% *}
        case $first in
            Anywhere | Anywhere/tcp) ;;
            Anywhere/*) continue ;;
            OpenSSH | ssh) [ "$port" = 22 ] || continue ;;
            *) cl_port_in "$port" "$first" || continue ;;
        esac
        cl_clean "$to $action $from"
        if [[ " $to " == *' on '* ]]; then
            # a rule for one adapter only: it decides there, not for the whole computer
            case $action in
                ALLOW | LIMIT)
                    [ "$from" = 'Anywhere' ] && from='every address'
                    some+="${some:+, }$from, but only through the adapter ${to##* on }"
                    ;;
                *) if [ "$from" = 'Anywhere' ]; then notif+="${notif:+, }${to##* on }"; [ -n "$notrule" ] || notrule=$CL_OUT; fi ;;
            esac
            continue
        fi
        if [ "$from" = 'Anywhere' ]; then
            case $action in
                ALLOW) CL_UFW_OPEN=1 ;;
                LIMIT) CL_UFW_OPEN=1; CL_UFW_NOTE='an address that connects more than six times in 30 seconds is slowed down' ;;
                *)
                    CL_UFW_TOP=1; CL_UFW_RULE=$CL_OUT
                    if [ "$to" = "$port/tcp" ] && [ -z "$notif" ]; then CL_UFW_SELF=1; fi
                    ;;
            esac
            decided=1
            break
        fi
        case $action in ALLOW | LIMIT) some+="${some:+, }$from" ;; esac
    done <<<"$out"
    if [ "$decided" = 0 ] && [[ $out == *'Default: allow (incoming)'* ]]; then CL_UFW_OPEN=1; CL_UFW_NOTE='it lets everything in'; fi
    if [ "$CL_UFW_OPEN" = 0 ] && [ -n "$some" ]; then CL_UFW_OPEN=2; CL_UFW_NOTE=$some; fi
    # open for everybody, but a rule before it refuses one adapter: not "open", and a new rule must go on top
    if [ "$CL_UFW_OPEN" = 1 ] && [ -n "$notif" ]; then
        CL_UFW_OPEN=2; CL_UFW_TOP=1; CL_UFW_RULE=$notrule
        CL_UFW_NOTE="every address, but not through the adapter $notif"
    fi
    return 0
}

cl_ufw_exact() {
    # cl_ufw_exact PORT - the one rule ufw keeps for exactly this TCP port and every address, if there is one.
    # -> CL_UFW_ACT: allow, deny, reject or limit, with " log" or " log-all" behind it ('' = no such rule);
    # CL_UFW_TEXT: its comment; CL_UFW_POS: its place, counted as "ufw insert" counts. 1 = ufw gave no answer.
    local port=$1 line n=0
    local -a word=()
    local re="^ufw (allow|deny|reject|limit)( log-all| log)? $port/tcp( comment '([^']*)')?\$"
    CL_UFW_ACT=''; CL_UFW_TEXT=''; CL_UFW_POS=0
    cl_read ufw show added || return 1
    while IFS= read -r line; do
        [[ $line == 'ufw '* ]] || continue
        n=$((n + 1))
        [[ $line =~ $re ]] || continue
        CL_UFW_ACT=${BASH_REMATCH[1]}${BASH_REMATCH[2]}
        CL_UFW_TEXT=${BASH_REMATCH[4]}
        CL_UFW_POS=$n
        break
    done <<<"$CL_OUT"
    [ -n "$CL_UFW_ACT" ] && [ -r "$CL_UFW_RULES" ] || return 0
    # ### tuple ### deny tcp 22 0.0.0.0/0 any 0.0.0.0/0 in comment=...
    n=0
    while IFS= read -r line; do
        [[ $line == '### tuple ### '* ]] || continue
        n=$((n + 1))
        read -ra word <<<"$line"
        [[ ${word[3]:-} == route:* ]] && continue      # a rule for what passes through, not for what comes in
        if [ "${word[*]:4:6}" = "tcp $port 0.0.0.0/0 any 0.0.0.0/0 in" ]; then CL_UFW_POS=$n; break; fi
    done <"$CL_UFW_RULES"
    return 0
}

cl_ufw_places() {
    # -> CL_OUT: how many places "ufw insert" accepts: the rules, with the port groups of a profile counted once
    CL_OUT=$(awk '/^### tuple ### / { if ($12 != "") { k = $7 " " $9 " " $10 " " $11 " " $12; if (k in seen) next; seen[k] = 1 } n++ } END { print n + 0 }' "$CL_UFW_RULES" 2>/dev/null)
    [[ $CL_OUT =~ ^[0-9]{1,5}$ ]] || CL_OUT=0
}

cl_ufw_note() {
    # cl_ufw_note PORT - inside a record (after cl_undo_begin): reads the rules once more, decides how the port gets
    # opened (CL_UFW_HOW) and notes what cl_ufw_close needs to bring the old state back.
    # 1 = not read or not noted: then do not change the firewall.
    CL_UFW_HOW='end'
    cl_read ufw status verbose || return 1
    [[ $CL_OUT == *'Status: active'* ]] || return 1
    cl_ufw_read "$1" "$CL_OUT"
    cl_ufw_exact "$1" || return 1
    if [ "$CL_UFW_TOP" = 1 ]; then
        if [ -z "$CL_UFW_ACT" ]; then CL_UFW_HOW='top'
        elif [ "$CL_UFW_SELF" = 1 ]; then CL_UFW_HOW='same'
        else CL_UFW_HOW='move'; fi
    fi
    cl_undo_note ufw "$1" || return 1
    case $CL_UFW_HOW in
        same | move)
            cl_undo_note ufwwas "$CL_UFW_HOW $CL_UFW_POS $CL_UFW_ACT" || return 1
            if [ -n "$CL_UFW_TEXT" ]; then cl_undo_note ufwtext "$CL_UFW_TEXT" || return 1; fi
            ;;
    esac
    return 0
}

cl_ufw_open() {
    # cl_ufw_open PORT COMMENT - lets the TCP port in for every address, the way cl_ufw_note just decided.
    # 0 = ufw took the rule; CL_OUT = what ufw said.
    local port=$1 text=$2
    local -a act=()
    case $CL_UFW_HOW in
        top) cl_run ufw prepend allow "$port/tcp" comment "$text" || return 1 ;;
        move)
            read -ra act <<<"$CL_UFW_ACT"
            cl_run ufw delete "${act[@]}" "$port/tcp" || return 1
            cl_run ufw prepend allow "$port/tcp" comment "$text" || return 1
            ;;
        *) cl_run ufw allow "$port/tcp" comment "$text" || return 1 ;;
    esac
    # ufw also ends with 0 when it did nothing
    case $CL_OUT in *Skipping*) return 1 ;; esac
    return 0
}

cl_ufw_close() {
    # cl_ufw_close RECORD_DIR - takes exactly the rule out again that cl_ufw_open added, and brings the rule back that
    # was there before. Every other rule stays as it is now (one that was made later must not be lost, so the rule
    # files are never copied back). 0 = done; 1 = not, CL_OUT says what.
    local dir=$1 port how='' at=0 text=''
    local re='^(same|move) ([0-9]{1,4}) (allow|deny|reject|limit)( log| log-all)?$'
    local -a act=() place=() note=()
    cl_undo_get "$dir" ufw
    port=$CL_OUT
    cl_is_port "$port" || { CL_OUT='the record names no port'; return 1; }
    if cl_undo_get "$dir" ufwtext; then text=$CL_OUT; fi
    cl_undo_get "$dir" ufwwas
    if [[ $CL_OUT =~ $re ]]; then
        how=${BASH_REMATCH[1]}; at=$((10#${BASH_REMATCH[2]}))
        read -ra act <<<"${BASH_REMATCH[3]}${BASH_REMATCH[4]}"
        [ -n "$text" ] && note=(comment "$text")
    fi
    if ! cl_have ufw; then CL_OUT="port $port could not be closed again: the firewall program (ufw) is not there any more"; return 1; fi
    if [ "$how" != 'same' ] && ! cl_run ufw delete allow "$port/tcp"; then
        case $CL_OUT in
            *[Nn]'on-existent'*) ;;      # somebody took the rule out already
            *) CL_OUT="port $port could not be closed again in the firewall (ufw)"; return 1 ;;
        esac
    fi
    if [ -n "$how" ]; then
        # "same": the rule is turned back on its place. "move": back to its old place, if ufw takes that number
        if [ "$how" = 'move' ]; then
            cl_ufw_places
            if [ "$at" -ge 1 ] && [ "$at" -le "$CL_OUT" ]; then place=(insert "$at"); fi
        fi
        if ! cl_run ufw ${place[@]+"${place[@]}"} "${act[@]}" "$port/tcp" ${note[@]+"${note[@]}"}; then
            CL_OUT="the older firewall rule (${act[*]} $port/tcp) could not be made again"
            return 1
        fi
    fi
    CL_OUT=''
    return 0
}

cl_ufw_back_text() {
    # cl_ufw_back_text RECORD_DIR -> CL_OUT: a sentence for the warning before "Put it back" when an older rule comes
    # back with it, else ''
    local port was
    cl_undo_get "$1" ufw; port=$CL_OUT
    cl_undo_get "$1" ufwwas; was=${CL_OUT#* }; was=${was#* }
    CL_OUT=''
    if [ -n "$was" ] && [ -n "$port" ]; then CL_OUT="The rule that was there before ($was $port/tcp) comes back. "; fi
    return 0
}

# ---- rules that neither ufw nor firewalld made ------------------------------------------

CL_RULES_NOTE=''

cl_rules_read() {
    # Are firewall rules loaded (nftables, iptables) that could refuse an incoming connection? Only asked while ufw and
    # firewalld are not on. The toolbox does not judge such rules, it only says that they are there.
    # -> CL_OUT: none | rules | unread, CL_RULES_NOTE = what was seen
    # Not counted: the empty chains that ufw leaves behind when it is switched off (they go with the next start of the
    # computer), fail2ban and sshguard (they shut out single addresses), and rules of which none refuses anything.
    local out line table='' chain='' inhook=0 rules=0 drop=0 read=0 seen='' one
    local -a jumps=()
    local -A filled=()
    CL_RULES_NOTE=''
    if cl_have nft && out=$(LC_ALL=C timeout 10 nft list ruleset 2>/dev/null </dev/null); then
        read=1
        while IFS= read -r line; do
            cl_trim "$line"
            line=$CL_OUT
            case $line in
                'table '*) table=${line#table }; table=${table% \{}; table=${table##* }; chain=''; inhook=0 ;;
                'chain '*) chain=${line#chain }; chain=${chain%% *}; inhook=0 ;;
                '}') chain=''; inhook=0 ;;
                '' | policy\ *) ;;
                *'hook input'*)
                    case $table in sshguard | f2b-table) continue ;; esac
                    inhook=1
                    [[ $line == *'policy drop'* ]] && drop=1
                    ;;
                type\ *) ;;
                *)
                    [ -n "$chain" ] || continue
                    filled["$chain"]=1
                    [ "$inhook" = 1 ] || continue
                    case $line in
                        *'jump f2b-'* | *'jump sshguard'*) ;;
                        *'jump ufw'*) jumps+=("${line##*jump }") ;;
                        *) rules=$((rules + 1)) ;;
                    esac
                    ;;
            esac
        done <<<"$out"
        for one in ${jumps[@]+"${jumps[@]}"}; do [ -n "${filled[$one]:-}" ] && rules=$((rules + 1)); done
        if [ "$drop" = 0 ] && ! [[ $out =~ [[:space:]](drop|reject)([[:space:]]|$) ]]; then rules=0; fi
        if [ "$drop" = 1 ] || [ "$rules" -gt 0 ]; then seen="nftables: $rules rule(s) for incoming connections"; [ "$drop" = 1 ] && seen+=', everything else is dropped'; fi
    fi
    if cl_have iptables && out=$(LC_ALL=C timeout 10 iptables -S 2>/dev/null </dev/null); then
        read=1
        rules=0; drop=0; jumps=(); filled=()
        while IFS= read -r line; do
            case $line in
                '-P INPUT DROP' | '-P INPUT REJECT') drop=1 ;;
                '-A INPUT'*'-j f2b-'* | '-A INPUT'*'-j sshguard'*) ;;
                '-A INPUT'*'-j ufw'*) jumps+=("${line##*-j }") ;;
                '-A INPUT'*) rules=$((rules + 1)) ;;
                '-A '*) chain=${line#-A }; filled["${chain%% *}"]=1 ;;
            esac
        done <<<"$out"
        for one in ${jumps[@]+"${jumps[@]}"}; do [ -n "${filled[$one]:-}" ] && rules=$((rules + 1)); done
        if [ "$drop" = 0 ] && [[ $out != *'-j DROP'* && $out != *'-j REJECT'* ]]; then rules=0; fi
        if [ -z "$seen" ] && { [ "$drop" = 1 ] || [ "$rules" -gt 0 ]; }; then seen="iptables: $rules rule(s) for incoming connections"; [ "$drop" = 1 ] && seen+=', everything else is dropped'; fi
    fi
    CL_RULES_NOTE=$seen
    if [ "$read" = 0 ]; then CL_OUT='unread'
    elif [ -n "$seen" ]; then CL_OUT='rules'
    else CL_OUT='none'; fi
    return 0
}

# ======================================================================================
# 40-overview.sh - System overview: this computer on one page. First what needs attention,
# then system, disk, network, time, remote sign-in, people and updates.
#
# The page only reads. No key changes anything, and nothing slow is started (no ping, no
# web request, no package tool), so it is up within two or three seconds. Where a command
# is missing or gives no usable answer, the lines that need it are left out: "could not
# be read" is never shown as "there is none".
# ======================================================================================

# Empty in real use. The tests set it to a folder with made-up /proc, /sys, /etc, /usr and /var files.
O_ROOT=''
O_ATT_TAG=()
O_ATT_TEXT=()
O_HOST=''
O_KERNEL=''
O_MACHINE=''
O_UP=''
O_CPUS=0
O_CPU_MODEL=''
O_MEM_TOTAL=0
O_MEM_AVAIL=''
O_SWAP_TOTAL=''
O_SWAP_FREE=''
O_DISK_READ=0
O_DISK_LOCAL=0
O_DISK_MOUNT=()
O_DISK_SIZE=()
O_DISK_USED=()
O_DISK_FREE=()
O_DISK_PCT=()
O_IF_READ=0
O_IF_NAME=()
O_IF_STATE=()
O_IF_MAC=()
O_IF_KIND=()
O_IF_ADDR=()
O_NET_READ=0
O_NET_ADDRS=0
O_GW_READ=0
O_GW_SET=0
O_GW=''
O_GW_DEV=''
O_DNS_READ=0
O_DNS=()
O_SEARCH_READ=0
O_SEARCH=''
O_TZ=''
O_NTP=''
O_SYNC=''
O_TOUCH=0
O_CLOCK=''
O_SSH='unknown'
O_SSH_PORTS=()
O_SSH_ROOTPW=0
O_WHO_READ=0
O_WHO=()
O_PEOPLE=''
O_PEOPLE_NAMES=''
O_FAILED=''
O_FAILED_NAMES=''
O_RESTART=0
O_RESTART_WHY=''
O_UPD='none'
O_UPD_FD=''
O_UPD_ALL=0
O_UPD_SEC=0
O_UPD_AGE=''

# ---- small helpers --------------------------------------------------------------------

cl_overview_first() {
    # cl_overview_first FILE -> CL_OUT: the first line of a file. 1 (and '') when it cannot be read or is empty.
    CL_OUT=''
    [ -f "$1" ] && [ -r "$1" ] || return 1
    { IFS= read -r CL_OUT <"$1"; } 2>/dev/null
    [ -n "$CL_OUT" ]
}

cl_overview_n() {
    # cl_overview_n NUMBER WORD [PLURAL] -> CL_OUT like "1 day" or "3 days"
    if [ "$1" = 1 ]; then CL_OUT="1 $2"; else CL_OUT="$1 ${3:-$2s}"; fi
}

cl_overview_words() {
    # cl_overview_words SECONDS -> CL_OUT: that length of time in words, the two largest parts ("3 days 4 hours").
    # 1 when SECONDS is not a number.
    local s=${1:-} d h m out
    CL_OUT=''
    [[ $s =~ ^[0-9]{1,12}$ ]] || return 1
    s=$((10#$s))
    d=$((s / 86400)); h=$((s % 86400 / 3600)); m=$((s % 3600 / 60))
    if [ "$d" -gt 0 ]; then
        cl_overview_n "$d" day; out=$CL_OUT
        if [ "$h" -gt 0 ]; then cl_overview_n "$h" hour; out+=" $CL_OUT"; fi
    elif [ "$h" -gt 0 ]; then
        cl_overview_n "$h" hour; out=$CL_OUT
        if [ "$m" -gt 0 ]; then cl_overview_n "$m" minute; out+=" $CL_OUT"; fi
    elif [ "$m" -gt 0 ]; then
        cl_overview_n "$m" minute; out=$CL_OUT
    else
        out='less than a minute'
    fi
    CL_OUT=$out
    return 0
}

cl_overview_clock() {
    # cl_overview_clock FORMAT [TIME] -> CL_OUT: a moment (now, or TIME in seconds since 1970) as this computer's own
    # clock shows it: in the time zone of the system (O_TZ), also when the person's session is set to another one
    if [[ $O_TZ =~ ^[A-Za-z0-9_+/-]+$ ]] && [ -f "/usr/share/zoneinfo/$O_TZ" ]; then TZ=$O_TZ printf -v CL_OUT "%($1)T" "${2:--1}"
    else printf -v CL_OUT "%($1)T" "${2:--1}"; fi
}

cl_overview_attn() {
    # cl_overview_attn TAG TEXT - one more line for the list at the top of the page (TAG: FAIL, WARN or INFO)
    O_ATT_TAG+=("$1")
    O_ATT_TEXT+=("$2")
}

cl_overview_updates_text() {
    # -> CL_OUT like "161 updates are waiting (110 of them security updates)", from O_UPD_ALL and O_UPD_SEC
    local text
    if [ "$O_UPD_ALL" -eq 1 ]; then
        text='1 update is waiting'
        if [ "$O_UPD_SEC" -ge 1 ]; then text+=' (a security update)'; fi
    else
        text="$O_UPD_ALL updates are waiting"
        if [ "$O_UPD_SEC" -ge "$O_UPD_ALL" ]; then text+=' (all of them security updates)'
        elif [ "$O_UPD_SEC" -gt 0 ]; then text+=" ($O_UPD_SEC of them security updates)"; fi
    fi
    CL_OUT=$text
}

# ---- reading --------------------------------------------------------------------------

cl_overview_updates_begin() {
    # Starts the quick counter of waiting updates that Ubuntu brings along. It only counts; the package tool itself
    # is never started here. It is the slowest reading, so it runs while the rest is read and gets two seconds;
    # cl_overview_updates_end collects its answer.
    # O_UPD: none (no counter on this computer) | unknown (no usable answer in time) | count (O_UPD_ALL, O_UPD_SEC)
    local tool="$O_ROOT/usr/lib/update-notifier/apt-check"
    if [ -n "$O_UPD_FD" ]; then exec {O_UPD_FD}<&-; fi 2>/dev/null
    O_UPD='none'; O_UPD_FD=''; O_UPD_ALL=0; O_UPD_SEC=0; O_UPD_AGE=''
    [ -f "$tool" ] && [ -x "$tool" ] || return 0
    O_UPD='unknown'
    # the counter writes its answer ("161;110") where errors normally go
    { exec {O_UPD_FD}< <(LC_ALL=C timeout -k 1 2 "$tool" 2>&1 </dev/null); } 2>/dev/null || O_UPD_FD=''
    return 0
}

cl_overview_updates_end() {
    # Collects the answer of the counter (waits for it, but never longer than two seconds).
    local out='' line now re='^([0-9]{1,9});([0-9]{1,9})$'
    [ -n "$O_UPD_FD" ] || return 0
    IFS= read -r -d '' -t 2 -u "$O_UPD_FD" out
    exec {O_UPD_FD}<&-
    O_UPD_FD=''
    while IFS= read -r line; do
        if [[ $line =~ $re ]]; then
            O_UPD='count'
            O_UPD_ALL=$((10#${BASH_REMATCH[1]}))
            O_UPD_SEC=$((10#${BASH_REMATCH[2]}))
        fi
    done <<<"$out"
    # the count is as good as the list of updates this computer fetched last: how old is that list?
    if [ "$O_UPD" = 'count' ] && cl_read -t 2 stat -c %Y -- "$O_ROOT/var/lib/apt/periodic/update-success-stamp" && [[ $CL_OUT =~ ^[0-9]{1,12}$ ]]; then
        printf -v now '%(%s)T' -1
        if [ "$now" -ge "$((10#$CL_OUT))" ] && cl_overview_words "$((now - 10#$CL_OUT))"; then O_UPD_AGE=$CL_OUT; fi
    fi
    return 0
}

cl_overview_read_system() {
    # Name, kernel, kind of machine, running since, processors, memory, swap.
    local line key value virt='' product='' kind='' re='^processor[[:space:]]*:'
    O_HOST=''; O_KERNEL=''; O_MACHINE=''; O_UP=''; O_CPUS=0; O_CPU_MODEL=''
    O_MEM_TOTAL=0; O_MEM_AVAIL=''; O_SWAP_TOTAL=''; O_SWAP_FREE=''

    if cl_overview_first "$O_ROOT/proc/sys/kernel/hostname"; then O_HOST=$CL_OUT
    elif cl_read -t 2 hostname; then O_HOST=${CL_OUT%%$'\n'*}; fi
    if cl_overview_first "$O_ROOT/proc/sys/kernel/osrelease"; then O_KERNEL=$CL_OUT
    elif cl_read -t 2 uname -r; then O_KERNEL=${CL_OUT%%$'\n'*}; fi

    # a virtual machine, a container or a real computer ("none" comes with exit code 1)
    cl_read -t 2 systemd-detect-virt
    virt=${CL_OUT%%$'\n'*}
    [[ $virt =~ ^[a-z0-9-]+$ ]] || virt=''
    case $virt in
        '') kind='' ;;
        none) kind='Physical computer (not a virtual machine)' ;;
        vmware) kind='Virtual machine (VMware)' ;;
        microsoft) kind='Virtual machine (Hyper-V)' ;;
        oracle) kind='Virtual machine (VirtualBox)' ;;
        kvm | qemu) kind='Virtual machine (KVM / QEMU)' ;;
        xen) kind='Virtual machine (Xen)' ;;
        amazon) kind='Virtual machine (Amazon EC2)' ;;
        wsl) kind='Linux inside Windows (WSL)' ;;
        docker | podman | lxc | lxc-libvirt | systemd-nspawn | openvz | rkt | proot | pouch) kind="Container ($virt)" ;;
        *) kind="Virtual machine ($virt)" ;;
    esac
    # the model name the machine gives itself, unless it says nothing or only repeats the kind
    if cl_overview_first "$O_ROOT/sys/class/dmi/id/product_name"; then
        cl_trim "$CL_OUT"
        product=$CL_OUT
    fi
    case ${product,,} in 'to be filled'* | 'system product name' | 'default string' | 'none' | 'not specified' | 'unknown') product='' ;; esac
    if [ -n "$product" ] && [[ ${kind,,} == *"${product,,}"* ]]; then product=''; fi
    if [ -n "$kind" ] && [ -n "$product" ]; then O_MACHINE="$kind - $product"
    else O_MACHINE="$kind$product"; fi

    if cl_overview_first "$O_ROOT/proc/uptime"; then
        value=${CL_OUT%% *}
        value=${value%%.*}
        if [[ $value =~ ^[0-9]{1,12}$ ]]; then O_UP=$((10#$value)); fi
    fi

    # (here and in every loop that reads a file: "|| [ -n ... ]" keeps a last line that has no line end)
    if [ -r "$O_ROOT/proc/cpuinfo" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            if [[ $line =~ $re ]]; then O_CPUS=$((O_CPUS + 1))
            elif [ -z "$O_CPU_MODEL" ] && [[ $line == 'model name'*:* ]]; then cl_trim "${line#*:}"; O_CPU_MODEL=$CL_OUT; fi
        done <"$O_ROOT/proc/cpuinfo"
    fi 2>/dev/null
    if [ "$O_CPUS" -eq 0 ] && cl_read -t 2 nproc && [[ $CL_OUT =~ ^[0-9]{1,6}$ ]]; then O_CPUS=$((10#$CL_OUT)); fi

    if [ -r "$O_ROOT/proc/meminfo" ]; then
        while read -r key value _ || [ -n "$key" ]; do
            [[ $value =~ ^[0-9]{1,15}$ ]] || continue
            case $key in
                MemTotal:) O_MEM_TOTAL=$((10#$value * 1024)) ;;
                MemAvailable:) O_MEM_AVAIL=$((10#$value * 1024)) ;;
                SwapTotal:) O_SWAP_TOTAL=$((10#$value * 1024)) ;;
                SwapFree:) O_SWAP_FREE=$((10#$value * 1024)) ;;
            esac
        done <"$O_ROOT/proc/meminfo"
    fi 2>/dev/null
    return 0
}

cl_overview_read_disk() {
    # One entry per real file system: where it is mounted, size, used, free (bytes) and how full in percent.
    local fstype size used avail pcent target
    O_DISK_READ=0; O_DISK_LOCAL=0; O_DISK_MOUNT=(); O_DISK_SIZE=(); O_DISK_USED=(); O_DISK_FREE=(); O_DISK_PCT=()
    # df ends with an error code when one file system gave an error; its lines for the others are still good
    cl_read -t 2 df -B1 --output=fstype,size,used,avail,pcent,target
    if [ -z "$CL_OUT" ] && [ "$CL_RC" -eq 124 ]; then
        # One that gives no answer at all (a network share whose server is off) holds up the whole list: then
        # only the file systems on this computer's own disks, which df reads without asking the others.
        O_DISK_LOCAL=1
        cl_read -t 2 df -l -B1 --output=fstype,size,used,avail,pcent,target
    fi
    [ -n "$CL_OUT" ] || return 0
    while read -r fstype size used avail pcent target; do
        # the heading and anything unexpected has no plain numbers here
        [[ $size =~ ^[0-9]{1,18}$ && $used =~ ^[0-9]{1,18}$ && $avail =~ ^[0-9]{1,18}$ ]] || continue
        O_DISK_READ=1
        size=$((10#$size)); used=$((10#$used)); avail=$((10#$avail))
        [ -n "$target" ] && [ "$size" -gt 0 ] || continue
        case $fstype in
            # not disks: memory, the images of snaps and containers, the firmware's settings, CDs (always "full")
            tmpfs | devtmpfs | squashfs | overlay | efivarfs | ramfs | rootfs | iso9660 | udf | cramfs | erofs | romfs) continue ;;
        esac
        pcent=${pcent%\%}
        if ! [[ $pcent =~ ^[0-9]{1,3}$ ]] || [ "$((10#$pcent))" -gt 100 ]; then
            # no usable percentage: count it the way df does (rounded up)
            [ $((used + avail)) -gt 0 ] || continue
            pcent=$(((used * 100 + used + avail - 1) / (used + avail)))
        fi
        O_DISK_MOUNT+=("$target")
        O_DISK_SIZE+=("$size")
        O_DISK_USED+=("$used")
        O_DISK_FREE+=("$avail")
        O_DISK_PCT+=("$((10#$pcent))")
    done <<<"$CL_OUT"
    return 0
}

cl_overview_adapter() {
    # cl_overview_adapter NAME [STATE MAC KIND] - the place of a network adapter in the list -> CL_OUT. An adapter
    # that is not in the list yet is added. STATE: up | nolink | off | unknown. KIND: card | virtual | ''
    local i
    for ((i = 0; i < ${#O_IF_NAME[@]}; i++)); do
        if [ "${O_IF_NAME[i]}" = "$1" ]; then CL_OUT=$i; return 0; fi
    done
    O_IF_NAME+=("$1")
    O_IF_STATE+=("${2:-unknown}")
    O_IF_MAC+=("${3:-}")
    O_IF_KIND+=("${4:-}")
    O_IF_ADDR+=('')
    CL_OUT=$((${#O_IF_NAME[@]} - 1))
}

cl_overview_gateway() {
    # cl_overview_gateway TEXT - the default route with the lowest metric out of "ip route show default" -> O_GW*
    local line word prev via dev metric best=''
    local -a words
    while IFS= read -r line; do
        [[ $line == default* ]] || continue
        via=''; dev=''; metric=0; prev=''
        read -ra words <<<"$line"
        for word in ${words[@]+"${words[@]}"}; do
            case $prev in
                via) via=$word ;;
                dev) dev=$word ;;
                metric) if [[ $word =~ ^[0-9]{1,10}$ ]]; then metric=$((10#$word)); fi ;;
            esac
            prev=$word
        done
        if [ -z "$best" ] || [ "$metric" -lt "$best" ]; then
            best=$metric
            O_GW_SET=1
            O_GW=$via
            O_GW_DEV=$dev
        fi
    done <<<"$1"
    return 0
}

cl_overview_read_net() {
    # The adapters with their addresses, the default gateway, the DNS servers and the search domain.
    local dir name state mac kind line dev fam addr rest how key value word i
    local re_mac='^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5,31}$' re_dns='^[0-9A-Fa-f:.]{2,45}([%#][A-Za-z0-9._-]{1,64})*$'
    local -a words file_dns=()
    O_IF_READ=0; O_IF_NAME=(); O_IF_STATE=(); O_IF_MAC=(); O_IF_KIND=(); O_IF_ADDR=(); O_NET_READ=0; O_NET_ADDRS=0
    O_GW_READ=0; O_GW_SET=0; O_GW=''; O_GW_DEV=''; O_DNS_READ=0; O_DNS=(); O_SEARCH_READ=0; O_SEARCH=''

    # The adapters, network cards first. An adapter with a device behind it is a network card (also the one a VM
    # gets); one without is made by software (a bridge, a tunnel). up = connected, nolink = no cable,
    # off = switched off in this system.
    [ -d "$O_ROOT/sys/class/net" ] && O_IF_READ=1
    for kind in card virtual; do
        for dir in "$O_ROOT"/sys/class/net/*; do
            [ -d "$dir" ] || continue
            if [ -e "$dir/device" ]; then [ "$kind" = 'card' ] || continue
            else [ "$kind" = 'virtual' ] || continue; fi
            name=${dir##*/}
            [ "$name" = 'lo' ] && continue
            if cl_overview_first "$dir/type" && [ "$CL_OUT" = '772' ]; then continue; fi
            state='unknown'
            cl_overview_first "$dir/operstate"
            case $CL_OUT in
                up) state='up' ;;
                down | lowerlayerdown | notpresent | dormant) state='nolink' ;;
                *)
                    cl_overview_first "$dir/carrier"
                    case $CL_OUT in 1) state='up' ;; 0) state='nolink' ;; esac
                    ;;
            esac
            if [ "$state" != 'up' ] && cl_overview_first "$dir/flags" && [[ $CL_OUT =~ ^0x[0-9a-fA-F]{1,8}$ ]] && [ $((CL_OUT & 1)) -eq 0 ]; then state='off'; fi
            mac=''
            if cl_overview_first "$dir/address" && [[ $CL_OUT =~ $re_mac ]] && [ "$CL_OUT" != '00:00:00:00:00:00' ]; then mac=$CL_OUT; fi
            cl_overview_adapter "$name" "$state" "$mac" "$kind"
        done
    done

    # the addresses other computers can use (scope global); "dynamic" marks one that was handed out
    if cl_read -t 2 ip -o addr show; then
        O_NET_READ=1
        O_IF_READ=1
        while read -r _ dev fam addr rest; do
            case $fam in inet | inet6) ;; *) continue ;; esac
            dev=${dev%%@*}
            [ -n "$dev" ] && [ "$dev" != 'lo' ] || continue
            [[ " $rest " == *' scope global '* ]] || continue
            how='fixed'
            if [[ " $rest " == *' dynamic '* ]]; then
                how='automatic'
                [ "$fam" = 'inet' ] && how='automatic (DHCP)'
            fi
            cl_overview_adapter "$dev"
            i=$CL_OUT
            O_IF_ADDR[i]+="${O_IF_ADDR[i]:+|}$addr, $how"
            O_NET_ADDRS=$((O_NET_ADDRS + 1))
        done <<<"$CL_OUT"
    fi

    if cl_read -t 2 ip -4 route show default; then
        O_GW_READ=1
        cl_overview_gateway "$CL_OUT"
        if [ "$O_GW_SET" = 0 ] && cl_read -t 2 ip -6 route show default; then cl_overview_gateway "$CL_OUT"; fi
    fi

    # the DNS servers really in use, from the DNS service of the system; without it, or when it names none: the
    # ones in /etc/resolv.conf
    if cl_read -t 2 resolvectl dns; then
        O_DNS_READ=1
        while IFS= read -r line; do
            case $line in
                'Global:'*) rest=${line#Global:} ;;
                'Link '*'):'*) rest=${line#*'):'} ;;
                *) continue ;;
            esac
            read -ra words <<<"$rest"
            for word in ${words[@]+"${words[@]}"}; do
                [[ $word =~ $re_dns ]] || continue
                [[ " ${O_DNS[*]:-} " == *" $word "* ]] || O_DNS+=("$word")
            done
        done <<<"$CL_OUT"
    fi
    if [ -r "$O_ROOT/etc/resolv.conf" ]; then
        O_SEARCH_READ=1
        while read -r key value rest || [ -n "$key" ]; do
            case $key in
                nameserver) [ -n "$value" ] && file_dns+=("$value") ;;
                search | domain)
                    # the names one by one: there may be several spaces or a tab between them
                    read -ra words <<<"$value $rest"
                    O_SEARCH=${words[*]+"${words[*]}"}
                    ;;
            esac
        done <"$O_ROOT/etc/resolv.conf"
        # "search ." stands for: no search domain
        [ "$O_SEARCH" = '.' ] && O_SEARCH=''
        if [ "${#O_DNS[@]}" -eq 0 ]; then
            for word in ${file_dns[@]+"${file_dns[@]}"}; do
                [[ $word =~ $re_dns ]] || continue
                # 127.0.0.53 and .54 are the DNS service of this system itself, which has just named its servers
                if [ "$O_DNS_READ" = 1 ] && [[ $word == 127.0.0.5[34] ]]; then continue; fi
                [[ " ${O_DNS[*]:-} " == *" $word "* ]] || O_DNS+=("$word")
            done
            O_DNS_READ=1
        fi
    fi 2>/dev/null
    return 0
}

cl_overview_read_time() {
    # The time zone and whether the clock is kept right by a time server.
    local key value
    O_TZ=''; O_NTP=''; O_SYNC=''; O_TOUCH=0; O_CLOCK=''
    if cl_read -t 2 timedatectl show; then
        while IFS='=' read -r key value; do
            case $key in
                Timezone) O_TZ=$value ;;
                NTP) O_NTP=$value ;;
                NTPSynchronized) O_SYNC=$value ;;
            esac
        done <<<"$CL_OUT"
    fi
    case $O_SYNC in yes | no) ;; *) O_SYNC='' ;; esac
    # "not synchronised" right after something else set the clock (the platform after a pause of the VM, VMware
    # Tools, somebody by hand) is no reason for a warning while the time service hears from its time server: the
    # Time page tells the two apart the same way
    if [ "$O_SYNC" = 'no' ] && [ "$O_NTP" = 'yes' ] && cl_unit_active systemd-timesyncd; then
        if cl_time_last_answer && [[ $CL_OUT =~ ^[0-9]+$ ]] && [ "$CL_OUT" -le 2400 ]; then O_TOUCH=1; fi
    fi
    # "synchronised" only says that something has set the clock (VMware Tools does that too, without a time server):
    # the Time page says "a time server" only when one has answered its time service, and so does this page.
    # O_CLOCK: host (VMware Tools keeps it in step, no time server answers) | unanswered (nothing seen keeps it right)
    if [ "$O_SYNC" = 'yes' ] && [ "$O_NTP" = 'yes' ]; then
        cl_time_read_service
        cl_time_read_sync
        if [ "$Z_SVC" = 'timesyncd' ] && [ "$Z_STATUS" = 1 ] && [ "$Z_ANSWERED" != 1 ]; then
            cl_time_read_host
            if [ "$Z_HOST" = 'on' ]; then O_CLOCK='host'; else O_CLOCK='unanswered'; fi
        fi
    fi
    if [ -z "$O_TZ" ] && cl_overview_first "$O_ROOT/etc/timezone"; then O_TZ=$CL_OUT; fi
    if [ -z "$O_TZ" ] && cl_read -t 2 readlink "$O_ROOT/etc/localtime" && [[ $CL_OUT == *zoneinfo/* ]]; then O_TZ=${CL_OUT##*zoneinfo/}; fi
    return 0
}

cl_overview_read_ssh() {
    # Is an SSH service listening, on which port, and do its settings let root in with a password?
    # O_SSH: yes | no | unknown
    local sshd key value rest state addr port cfg=' ' pw='' root='' unit='' seen=' ' spare=' ' take
    O_SSH='unknown'; O_SSH_PORTS=(); O_SSH_ROOTPW=0
    sshd=$(command -v sshd 2>/dev/null) || sshd=''
    if [ -z "$sshd" ] && [ -x "$O_ROOT/usr/sbin/sshd" ]; then sshd="$O_ROOT/usr/sbin/sshd"; fi
    # the settings as the service uses them for root (only root can ask for them; no answer: this part is left out)
    if [ -n "$sshd" ] && cl_read -t 2 "$sshd" -T -C 'user=root,host=localhost,addr=127.0.0.1'; then
        while read -r key value _; do
            # OpenSSH 10 prints most names with capital letters, older ones all in small letters
            case ${key,,} in
                port) if cl_is_port "$value"; then cfg+="$((10#$value)) "; fi ;;
                # an address can bring a port of its own ("listenaddress 0.0.0.0:2222"), which no "port" line names
                listenaddress)
                    value=${value##*:}
                    if cl_is_port "$value"; then cfg+="$((10#$value)) "; fi
                    ;;
                passwordauthentication) pw=$value ;;
                permitrootlogin) root=$value ;;
            esac
        done <<<"$CL_OUT"
        if [ "$pw" = 'yes' ] && [ "$root" = 'yes' ]; then O_SSH_ROOTPW=1; fi
    fi
    cl_read -t 2 ss -ltnp || return 0
    O_SSH='no'
    while read -r state _ _ addr _ rest; do
        [ "$state" = 'LISTEN' ] || continue
        port=${addr##*:}
        cl_is_port "$port" || continue
        port=$((10#$port))
        take=0
        if [[ $rest == *'("sshd",'* ]]; then
            # The SSH service itself holds the port. It also holds ports that it passes on for the people who are
            # signed in, so a port from its settings counts first. Another port of its own that is not only for
            # this computer counts when the settings could not be read, and is kept in reserve when they could.
            if [[ $cfg == *" $port "* ]]; then take=1
            elif [[ $addr != 127.* && $addr != '[::1]:'* ]]; then
                if [ "$cfg" = ' ' ]; then take=1
                elif [[ $spare != *" $port "* ]]; then spare+="$port "; fi
            fi
        elif [[ $rest == *'("systemd",'* || $rest != *'users:('* ]]; then
            # the system holds the port and starts SSH at the first connection (or the holder cannot be seen)
            if [[ $cfg == *" $port "* ]] || { [ "$cfg" = ' ' ] && [ "$port" -eq 22 ]; }; then
                if [ -z "$unit" ]; then
                    unit=0
                    cl_read -t 2 systemctl is-active --quiet ssh.socket sshd.socket ssh.service sshd.service && unit=1
                fi
                [ "$unit" = 1 ] && take=1
            fi
        fi
        if [ "$take" = 1 ] && [[ $seen != *" $port "* ]]; then
            seen+="$port "
            O_SSH_PORTS+=("$port")
            O_SSH='yes'
        fi
    done <<<"$CL_OUT"
    # No port from the settings is open, but the SSH service holds another one: the settings were changed and the
    # service has not been started again since. What is open is what people can reach.
    if [ "$O_SSH" = 'no' ] && [ "$spare" != ' ' ]; then
        read -ra O_SSH_PORTS <<<"$spare"
        O_SSH='yes'
    fi
    return 0
}

cl_overview_read_people() {
    # Who is signed in now, and how many accounts are for people (not for the system's own programs).
    local name tty rest host when text key value uid min=1000 n=0 names='' list=''
    O_WHO_READ=0; O_WHO=(); O_PEOPLE=''; O_PEOPLE_NAMES=''
    if cl_read -t 2 who; then
        O_WHO_READ=1
        while read -r name tty rest; do
            [ -n "$name" ] && [ -n "$tty" ] || continue
            # the sign-in screen of a desktop runs under an account of the system (lightdm, gdm, sddm): that is no
            # person. root and every account for people count.
            if [ "$name" != 'root' ]; then
                uid=$(id -u "$name" 2>/dev/null) || uid=''
                if [[ $uid =~ ^[0-9]+$ ]] && [ "$uid" -lt 1000 ]; then continue; fi
            fi
            # newer systems name the service in front of the terminal ("sshd pts/0"): the terminal is the next word
            if [[ $rest == pts/[0-9]*' '* || $rest == tty[0-9]*' '* ]]; then tty=${rest%% *}; rest=${rest#* }; fi
            host=''
            if [[ $rest == *'('*')' ]]; then
                # what stands in the brackets at the end, from the first "(" on: a terminal program leaves a note
                # with brackets of its own there ("tmux(1234).%0")
                host=${rest#*\(}
                host=${host%\)}
                rest=${rest%%\(*}
            fi
            cl_trim "$rest"
            when=$CL_OUT
            # only a name or an address is another computer; ":0", ":pts/0:S.0" or "tmux(1234).%0" is a window on
            # this one
            if [[ $host =~ ^[A-Za-z0-9._:%-]+$ ]] && [[ $host != :* || $host == ::* ]]; then text="from $host"
            elif [[ $tty == tty[0-9]* ]]; then text='at the console of this computer'
            else text="on $tty"; fi
            O_WHO+=("$name ($text${when:+, since $when})")
        done <<<"$CL_OUT"
    fi

    if [ -r "$O_ROOT/etc/login.defs" ]; then
        while read -r key value _ || [ -n "$key" ]; do
            if [ "$key" = 'UID_MIN' ] && [[ $value =~ ^[0-9]{1,10}$ ]]; then min=$((10#$value)); fi
        done <"$O_ROOT/etc/login.defs"
    fi 2>/dev/null
    if cl_read -t 2 getent passwd && [ -n "$CL_OUT" ]; then list=$CL_OUT
    elif [ -r "$O_ROOT/etc/passwd" ]; then list=$(cat -- "$O_ROOT/etc/passwd" 2>/dev/null); fi
    [ -n "$list" ] || return 0
    while IFS=: read -r name _ uid _; do
        [ -n "$name" ] && [[ $uid =~ ^[0-9]{1,10}$ ]] || continue
        uid=$((10#$uid))
        if [ "$uid" -ge "$min" ] && [ "$uid" -lt 65534 ]; then
            n=$((n + 1))
            if [ "$n" -le 6 ]; then names+="${names:+, }$name"; fi
        fi
    done <<<"$list"
    if [ "$n" -gt 6 ]; then names+=" and $((n - 6)) more"; fi
    O_PEOPLE=$n
    O_PEOPLE_NAMES=$names
    return 0
}

cl_overview_read_services() {
    # The services that did not start or ended with an error. O_FAILED stays '' when the system cannot say.
    local unit rest n=0 names='' re='^[A-Za-z0-9:_.@\\-]{1,200}[.][a-z]{3,12}$'
    O_FAILED=''; O_FAILED_NAMES=''
    cl_read -t 2 systemctl --failed --no-legend --plain || return 0
    while read -r unit rest; do
        # some versions put a mark in front of the name
        if [[ $unit != *.* ]]; then unit=${rest%% *}; fi
        [[ $unit =~ $re ]] || continue
        n=$((n + 1))
        if [ "$n" -le 5 ]; then names+="${names:+, }$unit"; fi
    done <<<"$CL_OUT"
    if [ "$n" -gt 5 ]; then names+=" and $((n - 5)) more"; fi
    O_FAILED=$n
    O_FAILED_NAMES=$names
    return 0
}

cl_overview_read_restart() {
    # Does the computer wait for a restart? Ubuntu and Debian leave a note in a file, with the packages that asked.
    local line n=0 seen=','
    O_RESTART=0; O_RESTART_WHY=''
    [ -e "$O_ROOT/var/run/reboot-required" ] || return 0
    O_RESTART=1
    if [ -r "$O_ROOT/var/run/reboot-required.pkgs" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [ -n "$line" ] || continue
            # a package is often in the list several times: every name counts once
            [[ $seen == *",$line,"* ]] && continue
            seen+="$line,"
            n=$((n + 1))
            if [ "$n" -le 3 ]; then O_RESTART_WHY+="${O_RESTART_WHY:+, }$line"; fi
        done <"$O_ROOT/var/run/reboot-required.pkgs"
        if [ "$n" -gt 3 ]; then O_RESTART_WHY+=" and $((n - 3)) more"; fi
    fi 2>/dev/null
    return 0
}

cl_overview_attention() {
    # What needs attention, from everything that was read -> O_ATT_TAG, O_ATT_TEXT
    local i pct text
    O_ATT_TAG=(); O_ATT_TEXT=()
    for ((i = 0; i < ${#O_DISK_MOUNT[@]}; i++)); do
        pct=${O_DISK_PCT[i]}
        [ "$pct" -ge 90 ] || continue
        cl_human "${O_DISK_FREE[i]}"
        if [ "${O_DISK_MOUNT[i]}" = '/' ]; then text="The main file system (/) is $pct % full: only $CL_OUT free."
        else text="The file system ${O_DISK_MOUNT[i]} is $pct % full: only $CL_OUT free."; fi
        if [ "$pct" -ge 97 ]; then cl_overview_attn FAIL "$text When nothing is free any more, programs stop working and the system may not start properly."
        else cl_overview_attn WARN "$text"; fi
    done
    if [ "$O_MEM_TOTAL" -gt 0 ] && [ -n "$O_MEM_AVAIL" ] && [ $((O_MEM_AVAIL * 100 / O_MEM_TOTAL)) -lt 10 ]; then
        cl_human "$O_MEM_AVAIL"; text=$CL_OUT
        cl_human "$O_MEM_TOTAL"
        cl_overview_attn WARN "Memory is almost used up: only $text of $CL_OUT is still available ($((O_MEM_AVAIL * 100 / O_MEM_TOTAL)) %). The computer gets slow, and the system may stop programs to free memory."
    fi
    if [ "$O_NET_READ" = 1 ] && [ "$O_NET_ADDRS" -eq 0 ]; then
        cl_overview_attn WARN 'This computer has no network address, so it cannot reach other computers and they cannot reach it. See Network.'
    elif [ "$O_GW_READ" = 1 ] && [ "$O_GW_SET" = 0 ]; then
        cl_overview_attn INFO 'No default gateway is set: this computer reaches only the computers in its own network, nothing outside it (no internet).'
    fi
    if [ "$O_SYNC" = 'no' ]; then
        if [ "$O_NTP" = 'no' ]; then cl_overview_attn WARN 'The clock is not synchronised: setting the time from a time server is switched off, so the time may be wrong.'
        elif [ "$O_TOUCH" != 1 ]; then cl_overview_attn WARN 'The clock is not synchronised: this computer has not got the time from a time server (yet), so the time may be wrong.'; fi
    elif [ "$O_CLOCK" = 'unanswered' ]; then
        cl_overview_attn WARN 'No time server has answered since the time service of this computer was last started, so nothing that the toolbox can see keeps the clock right. See Time and time zone.'
    fi
    if [ "$O_RESTART" = 1 ]; then
        cl_overview_attn WARN 'This computer waits for a restart: an update was installed that only takes effect after one.'
    fi
    if [ -n "$O_FAILED" ] && [ "$O_FAILED" -gt 0 ]; then
        if [ "$O_FAILED" -eq 1 ]; then text="1 service failed (it did not start or ended with an error): $O_FAILED_NAMES."
        else text="$O_FAILED services failed (they did not start or ended with an error): $O_FAILED_NAMES."; fi
        # the one that fails most often on a lab VM gets its explanation; for any other: how to ask the system why
        # (not for a name with a backslash in it, which cannot be typed the way it is shown)
        if [ "$O_FAILED_NAMES" = 'systemd-networkd-wait-online.service' ]; then text+=' This one waits at start-up until the network is ready; it fails when an adapter gets no address.'
        elif [[ ${O_FAILED_NAMES%%,*} != *'\'* ]]; then text+=" To see why, type: sudo systemctl --no-pager status ${O_FAILED_NAMES%%,*}"; fi
        cl_overview_attn WARN "$text"
    fi
    if [ "$O_UPD" = 'count' ] && [ "$O_UPD_ALL" -gt 0 ]; then
        cl_overview_updates_text
        cl_overview_attn INFO "$CL_OUT."
    fi
    if [ "$O_SSH_ROOTPW" = 1 ]; then
        cl_overview_attn WARN 'The SSH settings let root (the administrator account of Linux) sign in with a password. Fine in a closed lab; not on a computer the internet can reach. Details: Remote sign-in (SSH).'
    fi
    if [ "$CL_TESTED" != 1 ] && [ "$CL_TRIED" != 1 ]; then
        cl_overview_attn INFO "The toolbox is not tested on this system ($CL_PRETTY); it was tested on Ubuntu Server 24.04 only. The pages that only read should work here too. A job that cannot be done here says so and changes nothing."
    fi
    return 0
}

cl_overview_read() {
    # Reads everything the page shows. Changes nothing.
    cl_overview_updates_begin
    cl_overview_read_system
    cl_overview_read_disk
    cl_overview_read_net
    cl_overview_read_time
    cl_overview_read_ssh
    cl_overview_read_people
    cl_overview_read_services
    cl_overview_read_restart
    cl_overview_updates_end
    cl_overview_attention
    return 0
}

# ---- the page -------------------------------------------------------------------------

cl_overview_page_system() {
    local now text used pct
    cl_head 'System'
    [ -n "$O_HOST" ] && cl_kv 'Computer name' "$O_HOST"
    cl_kv 'System' "$CL_PRETTY"
    [ -n "$O_KERNEL" ] && cl_kv 'Kernel' "$O_KERNEL"
    [ -n "$O_MACHINE" ] && cl_kv 'Kind of machine' "$O_MACHINE"
    if [ -n "$O_UP" ]; then
        printf -v now '%(%s)T' -1
        cl_overview_clock '%Y-%m-%d %H:%M' "$((now - O_UP))"
        text=$CL_OUT
        cl_overview_words "$O_UP"
        cl_kv 'Running since' "$text ($CL_OUT)"
    fi
    if [ "$O_CPUS" -gt 0 ] && [ -n "$O_CPU_MODEL" ]; then cl_kv 'Processors' "$O_CPUS ($O_CPU_MODEL)"
    elif [ "$O_CPUS" -gt 0 ]; then cl_kv 'Processors' "$O_CPUS"
    elif [ -n "$O_CPU_MODEL" ]; then cl_kv 'Processors' "$O_CPU_MODEL"; fi
    if [ "$O_MEM_TOTAL" -gt 0 ]; then
        cl_human "$O_MEM_TOTAL"
        text="$CL_OUT in all"
        if [ -n "$O_MEM_AVAIL" ] && [ "$O_MEM_AVAIL" -le "$O_MEM_TOTAL" ]; then
            cl_human "$O_MEM_AVAIL"
            cl_kv 'Memory' "$text, $CL_OUT available"
            pct=$(((O_MEM_TOTAL - O_MEM_AVAIL) * 100 / O_MEM_TOTAL))
            cl_bar "$pct"
            cl_kv '' "$CL_OUT $pct % in use"
        else
            cl_kv 'Memory' "$text"
        fi
    fi
    if [ -n "$O_SWAP_TOTAL" ]; then
        if [ "$O_SWAP_TOTAL" -eq 0 ]; then
            cl_kv 'Swap (page file)' 'none'
        else
            cl_human "$O_SWAP_TOTAL"
            text=$CL_OUT
            used=0
            if [ -n "$O_SWAP_FREE" ] && [ "$O_SWAP_FREE" -le "$O_SWAP_TOTAL" ]; then used=$((O_SWAP_TOTAL - O_SWAP_FREE)); fi
            if [ -z "$O_SWAP_FREE" ]; then cl_kv 'Swap (page file)' "$text"
            elif [ "$used" -eq 0 ]; then cl_kv 'Swap (page file)' "$text, not in use"
            else cl_human "$used"; cl_kv 'Swap (page file)' "$text, $CL_OUT in use ($((used * 100 / O_SWAP_TOTAL)) %)"; fi
        fi
    fi
    return 0
}

cl_overview_page_disk() {
    local i mount size used free row
    cl_head 'Disk'
    if [ "${#O_DISK_MOUNT[@]}" -eq 0 ]; then
        if [ "$O_DISK_READ" = 1 ]; then cl_line INFO 'No file system on a disk is in use here.'
        else cl_line '??' 'The toolbox could not read how full the disks are.'; fi
        return 0
    fi
    printf -v row '%-20s %9s %9s %9s  %s' 'Mounted on' 'Size' 'Used' 'Free' 'How full'
    cl_row "$row"
    for ((i = 0; i < ${#O_DISK_MOUNT[@]}; i++)); do
        mount=${O_DISK_MOUNT[i]}
        if [ "${#mount}" -gt 20 ]; then mount="...${mount: -17}"; fi
        cl_human "${O_DISK_SIZE[i]}"; size=$CL_OUT
        cl_human "${O_DISK_USED[i]}"; used=$CL_OUT
        cl_human "${O_DISK_FREE[i]}"; free=$CL_OUT
        cl_bar "${O_DISK_PCT[i]}" 10
        printf -v row '%-20s %9s %9s %9s  %s %3s %%' "$mount" "$size" "$used" "$free" "$CL_OUT" "${O_DISK_PCT[i]}"
        cl_row "$row"
    done
    cl_line '' 'Linux has no drive letters: every file system shows up as a folder ("mounted on"). The one on / is the main one, what C: is on Windows.'
    if [ "$O_DISK_LOCAL" = 1 ]; then
        cl_line INFO 'One file system gave no answer within two seconds (often a network share whose server is switched off), so only the ones on the disks of this computer are listed.'
    fi
    return 0
}

cl_overview_page_net() {
    local i n name text addr first shown=0
    local -a addrs
    cl_head 'Network'
    n=${#O_IF_NAME[@]}
    if [ "$n" -eq 0 ]; then
        if [ "$O_IF_READ" = 1 ]; then cl_line INFO 'No network adapter was found on this computer.'
        else cl_line '??' 'The toolbox could not read the network adapters of this computer.'; fi
    fi
    for ((i = 0; i < n && i < 12; i++)); do
        name=${O_IF_NAME[i]}
        text=''
        if [ "${O_IF_KIND[i]}" = 'virtual' ]; then
            name+=' (virtual, made by software)'
            case ${O_IF_STATE[i]} in up) text='connected' ;; nolink) text='not connected' ;; off) text='switched off in this system' ;; esac
        else
            case ${O_IF_STATE[i]} in
                up)
                    text='connected'
                    if [ "$O_NET_READ" = 1 ] && [ -z "${O_IF_ADDR[i]}" ]; then text='connected, but it has no address'; fi
                    ;;
                nolink) text='not connected (no cable, or disconnected in the settings of the VM)' ;;
                off) text='switched off in this system' ;;
            esac
        fi
        cl_kv 'Adapter' "$name${text:+: $text}"
        if [ -n "${O_IF_ADDR[i]}" ]; then
            IFS='|' read -ra addrs <<<"${O_IF_ADDR[i]}"
            first=1
            for addr in ${addrs[@]+"${addrs[@]}"}; do
                if [ "$first" = 1 ]; then cl_kv 'Address' "$addr"; first=0; else cl_kv '' "$addr"; fi
            done
        fi
        [ -n "${O_IF_MAC[i]}" ] && cl_kv 'MAC address' "${O_IF_MAC[i]}"
        cl_blank
        shown=$((shown + 1))
    done
    if [ "$n" -gt "$shown" ]; then
        cl_overview_n "$((n - shown))" 'more adapter'
        cl_line '' "$CL_OUT not shown."
        cl_blank
    fi
    if [ "$O_GW_READ" = 1 ]; then
        if [ "$O_GW_SET" = 0 ]; then cl_kv 'Default gateway' 'none: only the computers in its own network can be reached'
        elif [ -n "$O_GW" ]; then cl_kv 'Default gateway' "$O_GW${O_GW_DEV:+ (through $O_GW_DEV)}"
        elif [ -n "$O_GW_DEV" ]; then cl_kv 'Default gateway' "directly through $O_GW_DEV"
        else cl_kv 'Default gateway' 'set'; fi
    fi
    if [ "$O_DNS_READ" = 1 ]; then
        if [ "${#O_DNS[@]}" -eq 0 ]; then cl_kv 'DNS servers' 'none set: names of other computers cannot be looked up'
        else
            text=''
            for addr in "${O_DNS[@]}"; do text+="${text:+, }$addr"; done
            cl_kv 'DNS servers' "$text"
        fi
    fi
    if [ "$O_SEARCH_READ" = 1 ]; then
        text=${O_SEARCH// /, }
        cl_kv 'Search domain' "${text:-none}"
    fi
    return 0
}

cl_overview_page_rest() {
    # Time, remote sign-in, people, updates.
    local text n i
    cl_head 'Time'
    cl_overview_clock '%Y-%m-%d %H:%M'
    cl_kv 'Local time' "$CL_OUT"
    cl_overview_clock '%Z, %z'
    if [ -n "$O_TZ" ]; then cl_kv 'Time zone' "$O_TZ ($CL_OUT)"; else cl_kv 'Time zone' "$CL_OUT"; fi
    case $O_SYNC in
        yes)
            # the system goes on calling its clock synchronised for hours after the time service was switched off:
            # then "set from a time server" would be a claim that nothing here has checked
            if [ "$O_NTP" = 'no' ]; then cl_kv 'Synchronised' 'yes, but the time service of this system is off'
            elif [ "$O_CLOCK" = 'host' ]; then cl_kv 'Synchronised' 'yes: VMware Tools keeps the clock in step with the computer that runs this VM'
            elif [ "$O_CLOCK" = 'unanswered' ]; then cl_kv 'Synchronised' 'the system says yes, but no time server has answered'
            else cl_kv 'Synchronised' 'yes, the clock is set from a time server'; fi
            ;;
        no)
            if [ "$O_NTP" = 'no' ]; then cl_kv 'Synchronised' 'no: setting the time from a time server is switched off'
            elif [ "$O_TOUCH" = 1 ]; then cl_kv 'Synchronised' 'being set again: something else set the clock a moment ago; a time server answers'
            else cl_kv 'Synchronised' 'no: no time server has been reached (yet)'; fi
            ;;
    esac

    cl_head 'Remote sign-in'
    case $O_SSH in
        yes)
            n=${#O_SSH_PORTS[@]}
            text="port ${O_SSH_PORTS[0]}"
            if [ "$n" -gt 1 ]; then
                text="ports ${O_SSH_PORTS[0]}"
                for ((i = 1; i < n; i++)); do
                    if [ "$i" -eq $((n - 1)) ]; then text+=" and ${O_SSH_PORTS[i]}"; else text+=", ${O_SSH_PORTS[i]}"; fi
                done
            fi
            cl_line OK "The SSH service (sign-in to this computer from another one) is listening on $text. Details: Remote sign-in (SSH)."
            ;;
        no) cl_line INFO 'No SSH service is listening, so nobody can sign in to this computer from another one. Details and the fix: Remote sign-in (SSH).' ;;
        *) cl_line '??' 'The toolbox could not see whether an SSH service is listening. Details: Remote sign-in (SSH).' ;;
    esac

    cl_head 'People'
    if [ "$O_WHO_READ" = 1 ]; then
        n=${#O_WHO[@]}
        if [ "$n" -eq 0 ]; then cl_kv 'Signed in now' 'nobody'; fi
        for ((i = 0; i < n && i < 6; i++)); do
            if [ "$i" -eq 0 ]; then cl_kv 'Signed in now' "${O_WHO[i]}"; else cl_kv '' "${O_WHO[i]}"; fi
        done
        if [ "$n" -gt 6 ]; then cl_kv '' "and $((n - 6)) more"; fi
    fi
    if [ -n "$O_PEOPLE" ]; then
        if [ "$O_PEOPLE" -eq 0 ]; then cl_kv 'Accounts' 'none for people (only root and the accounts of the system itself)'
        else cl_overview_n "$O_PEOPLE" 'account for people' 'accounts for people'; cl_kv 'Accounts' "$CL_OUT: $O_PEOPLE_NAMES"; fi
    fi
    if [ "$O_WHO_READ" != 1 ] && [ -z "$O_PEOPLE" ]; then cl_line '??' 'The toolbox could not read who is signed in or which accounts there are.'; fi

    cl_head 'Updates'
    case $O_UPD in
        count)
            text='No updates are waiting.'
            if [ "$O_UPD_ALL" -gt 0 ]; then cl_overview_updates_text; text="$CL_OUT."; fi
            if [ -n "$O_UPD_AGE" ]; then text+=" Counted from the list of updates this computer fetched $O_UPD_AGE ago."; fi
            if [ "$O_UPD_ALL" -gt 0 ]; then cl_line INFO "$text"; else cl_line OK "$text"; fi
            ;;
        unknown) cl_line '??' 'The waiting updates could not be counted this time (the counter gave no usable answer within two seconds).' ;;
        *) cl_line INFO 'Waiting updates are not counted here: the quick counter that Ubuntu brings along (apt-check) is not on this computer.' ;;
    esac
    if [ "$O_RESTART" = 1 ]; then
        cl_line WARN "A restart is needed: an update was installed that only takes effect after one${O_RESTART_WHY:+ (it was asked for by: $O_RESTART_WHY)}."
    elif [ "$CL_FAMILY" = 'debian' ] && [ "$O_UPD" != 'none' ]; then
        # "No note" only means "no restart" where something writes that note: on Ubuntu the package that brings
        # the counter of updates does. Without it this line is left out.
        cl_line OK 'No restart is needed.'
    fi
    return 0
}

cl_overview_page() {
    # Builds the page from what cl_overview_read found: the verdict, what needs attention (worst first), the details.
    local n=${#O_ATT_TAG[@]} i tag worst='INFO'
    cl_page_begin 'System overview'
    if [ "$n" -eq 0 ]; then
        cl_line OK 'Nothing needs attention.'
    else
        for ((i = 0; i < n; i++)); do
            case ${O_ATT_TAG[i]} in
                FAIL) worst='FAIL' ;;
                WARN) if [ "$worst" != 'FAIL' ]; then worst='WARN'; fi ;;
            esac
        done
        if [ "$n" -eq 1 ]; then cl_line "$worst" 'One thing needs attention:'
        else cl_line "$worst" "$n things need attention:"; fi
        for tag in FAIL WARN INFO; do
            for ((i = 0; i < n; i++)); do
                if [ "${O_ATT_TAG[i]}" = "$tag" ]; then cl_line "$tag" "${O_ATT_TEXT[i]}"; fi
            done
        done
    fi
    cl_overview_page_system
    cl_overview_page_disk
    cl_overview_page_net
    cl_overview_page_rest
    return 0
}

cl_job_overview() {
    cl_busy 'Reading this computer...'
    cl_overview_read
    cl_overview_page
    cl_page_show 'Up/Down PgUp/PgDn scroll   Esc back'
    return 0
}

# ======================================================================================
# 45-nettest.sh - Connection test: "why can this computer not reach X?" Five checks in
# order (adapter and address, gateway, DNS servers, names, the internet), the most likely
# cause in plain words, and "test one computer" (its name, a ping, one port, the way there).
#
# This job only reads: it sends pings, asks DNS servers and opens connections. It changes
# nothing on this computer, so it has no question to confirm and nothing to put back.
# ======================================================================================

T_PUBLIC='connectivity-check.ubuntu.com'
T_FAR='1.1.1.1'
T_SYSNET='/sys/class/net'
T_RESOLV='/etc/resolv.conf'
T_IF_KNOWN=0
T_IF_OK=()
T_IF_NOADDR=()
T_IF_OFF=()
T_IF_DOWN=()
T_GW=''
T_GW_DEV=''
T_GW_STATE='unknown'
T_GW_MS=''
T_DNS=()
T_DNS_ANSWER=()
T_DNS_UP=0
T_DNS_LOCAL=0
T_DNS_NOWAY=0
T_DNS_FAR=0
T_DNS_REFUSED=0
T_DNS_NEAR=0
T_DNS_PROOF=''
T_DOMAIN=''
T_DOMAIN_STATE=''
T_DOMAIN_ADDRS=''
T_NAME_STATE='unknown'
T_NAME_ADDRS=''
T_NET_ADDR=0
T_NET_NAME='skipped'
T_NET_CODE=''
T_NET_HOW=''
T_PROXY=0
T_BEYOND=0
T_GW_USED=0
T_CAUSE='none'
T_HOST=''
T_PING_STATE='missing'
T_PING_SENT=0
T_PING_GOT=0
T_PING_MS=''
T_LOOK_STATE='unknown'
T_LOOK_ADDRS=()
T_LOOK_FULL=''
T_VIA=''
T_DEV=''
T_SRC=''
T_WHY=''
T_WAY=()
T_WAY_END='empty'
T_WAY_LAST=''

# ---- checks of typed values and small text helpers ------------------------------------

cl_nettest_is_target() {
    # 0 when TEXT is an address like 10.0.0.11 or a computer name like dc01 or dc01.corp.lab. Text of digits and dots
    # only has to be a whole address: the system would take 10.60.0 or 10.0.0.999 for something else.
    # Addresses that never belong to one computer are refused too: 0.x.x.x, and 224 and above (those are for groups
    # of computers and for "everybody").
    # An empty answer is let through as well: it means "back", and cl_nettest_one tests nothing then. Without that
    # the question could not be left in the plain mode, which has no Esc key and asks again after every wrong value.
    local text first
    cl_trim "${1:-}"
    text=$CL_OUT
    [ -n "$text" ] || return 0
    if [[ $text =~ ^[0-9.]+$ ]]; then
        cl_is_ipv4 "$text" || return 1
        first=$((10#${text%%.*}))
        [ "$first" -ge 1 ] && [ "$first" -le 223 ]
        return
    fi
    cl_is_hostname "$text"
}

cl_nettest_is_port_or_empty() {
    # 0 when TEXT is a port number, or empty (empty = no port test)
    local text
    cl_trim "${1:-}"
    text=$CL_OUT
    [ -z "$text" ] || cl_is_port "$text"
}

cl_nettest_plain_addr() {
    # cl_nettest_plain_addr 010.060.000.011 -> CL_OUT 10.0.0.11 (a number with a zero in front means something else
    # to the system's own tools)
    local IFS=. part out=''
    local -a parts
    read -ra parts <<<"$1"
    for part in "${parts[@]}"; do out+="${out:+.}$((10#$part))"; done
    CL_OUT=$out
}

cl_nettest_port_name() {
    # cl_nettest_port_name PORT -> CL_OUT: what a usual port is for, like ' (Remote Desktop)'; '' for the others
    case $1 in
        22) CL_OUT=' (SSH, remote sign-in)' ;;
        53) CL_OUT=' (DNS)' ;;
        80) CL_OUT=' (web pages)' ;;
        88) CL_OUT=' (Kerberos, sign-in to a Windows domain)' ;;
        389) CL_OUT=' (LDAP, the directory of a Windows domain)' ;;
        443) CL_OUT=' (HTTPS, secure web pages)' ;;
        445) CL_OUT=' (shared folders)' ;;
        636) CL_OUT=' (LDAPS, the directory of a Windows domain, encrypted)' ;;
        3389) CL_OUT=' (Remote Desktop)' ;;
        *) CL_OUT='' ;;
    esac
}

cl_nettest_port_hint() {
    # cl_nettest_port_hint PORT -> CL_OUT: what to look at on the other computer when that port is refused
    case $1 in
        22) CL_OUT='On a Linux computer: is the SSH service installed and running there? (This toolbox, started on that computer: Remote sign-in (SSH).)' ;;
        3389) CL_OUT='On a Windows computer: is Remote Desktop switched on there?' ;;
        445) CL_OUT='Is file sharing switched on there?' ;;
        53 | 88 | 389 | 636) CL_OUT='That port belongs to a domain controller or a DNS server: is this really the address of one?' ;;
        80 | 443) CL_OUT='Is the web server there running?' ;;
        *) CL_OUT='Is the service running there, and does it really use this port?' ;;
    esac
}

cl_nettest_list() {
    # cl_nettest_list MAX ITEM... -> CL_OUT like 'a, b, c and 4 more'
    local max=$1 n=0 item out=''
    shift
    for item in "$@"; do
        n=$((n + 1))
        if [ "$n" -le "$max" ]; then out+="${out:+, }$item"; fi
    done
    if [ "$n" -gt "$max" ]; then out+=" and $((n - max)) more"; fi
    CL_OUT=$out
}

cl_nettest_ms() {
    # cl_nettest_ms 0.138 -> CL_OUT 'less than 1 ms'; 12.7 -> '12 ms'; anything else -> ''
    local time=${1:-} whole
    CL_OUT=''
    [[ $time =~ ^[0-9]{1,6}(\.[0-9]+)?$ ]] || return 0
    whole=$((10#${time%%.*}))
    if [ "$whole" -eq 0 ]; then CL_OUT='less than 1 ms'; else CL_OUT="$whole ms"; fi
}

# ---- the single tests (each one has its own time limit) --------------------------------

cl_nettest_ping() {
    # cl_nettest_ping ADDRESS COUNT - sends COUNT pings and waits 1 second for each answer -> T_PING_STATE: ok (at
    # least one came back), none (no answer), error (the ping could not be sent), missing (no ping command);
    # T_PING_SENT, T_PING_GOT, T_PING_MS (the average time, '' when unknown)
    local addr=$1 count=$2 line rest
    local re='([0-9]{1,6}) packets transmitted, ([0-9]{1,6}) (packets )?received'
    T_PING_STATE='missing'; T_PING_SENT=0; T_PING_GOT=0; T_PING_MS=''
    cl_have ping || return 0
    cl_read -t "$((count + 3))" ping -n -q -c "$count" -i 0.3 -W 1 "$addr"
    # a ping command that does not know these options: once more in the plainest form
    case $CL_RC in 0 | 1 | 124 | 137) ;; *) cl_read -t "$((count + 4))" ping -c "$count" -W 1 "$addr" ;; esac
    while IFS= read -r line; do
        if [[ $line =~ $re ]]; then
            T_PING_SENT=$((10#${BASH_REMATCH[1]}))
            T_PING_GOT=$((10#${BASH_REMATCH[2]}))
        elif [[ $line == *min/avg/max*=* ]]; then
            rest=${line#*= }
            rest=${rest#*/}
            rest=${rest%%/*}
            if [[ $rest =~ ^[0-9]{1,6}(\.[0-9]+)?$ ]]; then T_PING_MS=$rest; fi
        fi
    done <<<"$CL_OUT"
    case $CL_RC in
        0) T_PING_STATE='ok' ;;
        1 | 124 | 137) if [ "$T_PING_GOT" -gt 0 ]; then T_PING_STATE='ok'; else T_PING_STATE='none'; fi ;;
        *) T_PING_STATE='error' ;;
    esac
    return 0
}

cl_nettest_lookup() {
    # cl_nettest_lookup NAME [SECONDS] - asks the system for the addresses of a name, the way every program does (its
    # own list of names first, then the DNS servers) -> T_LOOK_STATE: found | notfound | slow (no answer in time) |
    # unknown (this system has no tool for it); T_LOOK_ADDRS (no doubles), T_LOOK_FULL (the full name, '' when none)
    local name=$1 limit=${2:-3} addr kind full known seen
    T_LOOK_STATE='unknown'; T_LOOK_ADDRS=(); T_LOOK_FULL=''
    cl_read -t "$limit" getent ahostsv4 "$name"
    case $CL_RC in
        0) ;;
        2) T_LOOK_STATE='notfound'; return 0 ;;
        124 | 137) T_LOOK_STATE='slow'; return 0 ;;
        *) return 0 ;;
    esac
    while read -r addr kind full; do
        cl_is_ipv4 "$addr" || continue
        if [ -z "$T_LOOK_FULL" ] && [ "$kind" = 'STREAM' ] && cl_is_hostname "$full"; then T_LOOK_FULL=$full; fi
        seen=0
        for known in ${T_LOOK_ADDRS[@]+"${T_LOOK_ADDRS[@]}"}; do
            if [ "$known" = "$addr" ]; then seen=1; fi
        done
        if [ "$seen" = 0 ]; then T_LOOK_ADDRS+=("$addr"); fi
    done <<<"$CL_OUT"
    if [ "${#T_LOOK_ADDRS[@]}" -gt 0 ]; then T_LOOK_STATE='found'; else T_LOOK_STATE='notfound'; fi
    return 0
}

cl_nettest_dns_udp() {
    # cl_nettest_dns_udp SERVER [SECONDS] - sends one small DNS question the short way (UDP, port 53). Some DNS
    # servers only answer that way and take no connection, so this is the second try. The question is the smallest
    # there is ("who looks after the top of all names"); any DNS server that is alive answers it.
    # -> 0 it answered; 3 the computer at that address itself said at once that nothing listens there (so it is
    # switched on, but it is no DNS server); 1 nothing came back in time, or a device on the way said no
    local server=$1 limit=${2:-2} out
    out=$(LC_ALL=C timeout "$((limit + 1))" bash -c '
        exec 9<>"/dev/udp/$1/53" || exit 1
        printf "\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x01" >&9 || exit 1
        IFS= read -r -N 1 -t "$2" byte <&9 || exit 1
        [ -n "$byte" ]' _ "$server" "$limit" 2>&1 </dev/null)
    case $? in 0) return 0 ;; esac
    case $out in *'onnection refused'*) return 3 ;; esac
    return 1
}

cl_nettest_port() {
    # cl_nettest_port ADDRESS PORT [SECONDS] - tries to connect and tells by HOW the try ends -> CL_OUT:
    #   open     something accepted the connection
    #   refused  a quick "no": the computer answers, but nothing listens on that port
    #   silent   nothing came back within the time limit
    #   nohost   the network says nobody has that address (or a firewall says no in that way)
    #   noway    this computer has no way to that address
    #   failed   it ended at once for another reason; T_WHY = the system's own words
    local out rc
    T_WHY=''
    out=$(LC_ALL=C timeout "${3:-3}" bash -c 'exec 9<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>&1 </dev/null)
    rc=$?
    if [ "$rc" -eq 0 ]; then CL_OUT='open'; return 0; fi
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then CL_OUT='silent'; return 0; fi
    case $out in
        *'onnection refused'*) CL_OUT='refused' ;;
        *'timed out'*) CL_OUT='silent' ;;
        *'o route to host'* | *'ost is down'*) CL_OUT='nohost' ;;
        *'etwork is unreachable'* | *'etwork is down'*) CL_OUT='noway' ;;
        *)
            out=${out%%$'\n'*}
            cl_clean "${out##*: }"
            T_WHY=$CL_OUT
            CL_OUT='failed'
            ;;
    esac
    return 0
}

cl_nettest_route() {
    # cl_nettest_route ADDRESS - which way does this computer take to that address? -> CL_OUT: self (it is this
    # computer), direct (same network, nothing in between), gateway (through a gateway), none (no way there),
    # all (it is the address for "everybody in this network", not one computer), unknown; T_VIA = the gateway,
    # T_DEV = the adapter, T_SRC = the address of this computer that is used on that way
    local i
    local -a words=()
    T_VIA=''; T_DEV=''; T_SRC=''
    cl_read -t 2 ip -4 route get "$1"
    case $CL_RC in
        0) ;;
        2) CL_OUT='none'; return 0 ;;
        *) CL_OUT='unknown'; return 0 ;;
    esac
    read -ra words <<<"${CL_OUT%%$'\n'*}"
    for i in "${!words[@]}"; do
        case ${words[i]} in
            via) T_VIA=${words[i + 1]:-} ;;
            dev) T_DEV=${words[i + 1]:-} ;;
            src) T_SRC=${words[i + 1]:-} ;;
        esac
    done
    # the answer starts with the address itself, with "local" for this computer or with "broadcast" for the
    # address of everybody; anything else in front is a special case the toolbox does not explain
    if [ "${words[0]:-}" = 'local' ]; then CL_OUT='self'
    elif [ "${words[0]:-}" = 'broadcast' ]; then CL_OUT='all'; T_VIA=''
    elif ! cl_is_ipv4 "${words[0]:-}"; then CL_OUT='unknown'; T_VIA=''; T_DEV=''
    elif cl_is_ipv4 "$T_VIA"; then CL_OUT='gateway'
    elif [ -n "$T_DEV" ]; then CL_OUT='direct'
    else CL_OUT='unknown'; fi
    return 0
}

cl_nettest_neighbour() {
    # cl_nettest_neighbour ADDRESS [ADAPTER] - for an address in this computer's own network. Before two computers
    # in one network can talk, one asks "who has this address?" and the other one answers "me". A computer answers
    # that question even when its firewall throws pings away, so the answer tells "switched on" from "not there".
    # Call it right after a test that sent something to the address. -> CL_OUT: there (it answered within the last
    # minute) | gone (the question was asked and nobody answered) | unknown
    local line
    if [ -n "${2:-}" ]; then cl_read -t 2 ip -4 neigh show "$1" dev "$2"
    else cl_read -t 2 ip -4 neigh show "$1"; fi
    [ "$CL_RC" -eq 0 ] || { CL_OUT='unknown'; return 0; }
    line=" ${CL_OUT%%$'\n'*} "
    case $line in
        *' lladdr '*' REACHABLE '*) CL_OUT='there' ;;
        *' FAILED '* | *' INCOMPLETE '*) CL_OUT='gone' ;;
        *) CL_OUT='unknown' ;;
    esac
    return 0
}

cl_nettest_way() {
    # cl_nettest_way ADDRESS - the way to an address, stop by stop (tracepath, 8 stops and 12 seconds at most).
    # -> T_WAY (table lines for the page, 10 at most), T_WAY_LAST = the last stop that said who it is, T_WAY_END:
    #   reached  the computer itself answered
    #   answered the computer itself answered, with a "no": its own firewall refuses the test (!H in a line that
    #            shows the address of the computer itself; firewalld on Red Hat, Rocky and Alma Linux does that)
    #   other    "reached" in a line of ANOTHER address: a firewall or a gateway on the way said no in its place
    #   nohost   the last stop says that nothing answers at that address (tracepath marks the line with !H)
    #   nonet    the last stop says that it knows no way to that network (!N)
    #   denied   the last stop says that this is not allowed (!A)
    #   open     the list just ends
    #   empty    no stop at all could be read
    # The lines that were printed before the time ran out are kept: that is why tracepath is told to hand over
    # every line at once (stdbuf) where that is possible.
    local addr=$1 line hop who rest last='' row mark i
    local -a words=()
    T_WAY=(); T_WAY_END='empty'; T_WAY_LAST=''
    cl_have tracepath || return 1
    if cl_have stdbuf; then cl_read -t 12 stdbuf -oL tracepath -n -m 8 "$addr"
    else cl_read -t 12 tracepath -n -m 8 "$addr"; fi
    while IFS= read -r line; do
        read -ra words <<<"$line"
        hop=${words[0]:-}
        # only the numbered stops: not ' 1?: [LOCALHOST]' (this computer itself), not the summary lines at the end
        [[ $hop =~ ^[0-9]{1,3}:$ ]] || continue
        hop=${hop%:}
        who=${words[1]:-}
        # what follows the address: the time and a mark. "asymm N" (the answer came back by another way) says
        # nothing to the reader and is left out.
        rest=''
        for ((i = 2; i < ${#words[@]}; i++)); do
            if [ "${words[i]}" = 'asymm' ]; then i=$((i + 1)); continue; fi
            rest+="${rest:+ }${words[i]}"
        done
        # a stop is an address, "no reply" or "send failed"; any other line is not from tracepath
        if [ "$who" = 'no' ] && [ "${words[2]:-}" = 'reply' ]; then who='no reply'; rest=''
        elif [ "$who" = 'send' ] && [ "${words[2]:-}" = 'failed' ]; then who='could not be sent'; rest=''
        elif ! cl_is_ipv4 "$who" && [[ $who != *:*:* ]]; then continue; fi
        # tracepath asks the first stop twice: one line is enough
        [ "$hop $who" = "$last" ] && continue
        last="$hop $who"
        if cl_is_ipv4 "$who"; then T_WAY_LAST=$who; fi
        mark=''
        case " $rest " in
            *' reached '*) mark='reached' ;;
            *' !H '*) mark='nohost' ;;
            *' !N '*) mark='nonet' ;;
            *' !A '*) mark='denied' ;;
        esac
        # Who says it? "reached" and !H come from whoever sends the answer: the computer itself, or a stop on the
        # way that answers in its place. The line shows the address of the sender, so the two can be told apart.
        if cl_is_ipv4 "$addr" && cl_is_ipv4 "$who"; then
            if [ "$mark" = 'nohost' ] && [ "$who" = "$addr" ]; then mark='answered'; fi
            if [ "$mark" = 'reached' ] && [ "$who" != "$addr" ]; then mark='other'; fi
        fi
        if [ -n "$mark" ]; then T_WAY_END=$mark; fi
        printf -v row '%3s   %-17s %s' "$hop" "$who" "$rest"
        cl_trim "${row:0:72}"
        printf -v row '%*s' "$((${#CL_OUT} + 3 - ${#hop}))" "$CL_OUT"
        T_WAY+=("$row")
        [ "${#T_WAY[@]}" -ge 10 ] && break
    done <<<"$CL_OUT"
    if [ "${#T_WAY[@]}" -gt 0 ] && [ "$T_WAY_END" = 'empty' ]; then T_WAY_END='open'; fi
    return 0
}

# ---- the five checks of the main page --------------------------------------------------

cl_nettest_read_adapters() {
    # Check 1: which adapters are connected, and which have an address? -> T_IF_OK ("name address"), T_IF_NOADDR
    # (connected without an address: "name", or "name 169.254.x.x/16" when it only has one it gave itself), T_IF_OFF
    # (not connected, like a cable that is pulled out: "name" or "name address"), T_IF_DOWN (switched off on this
    # computer itself: "name" or "name address"); T_IF_KNOWN=0 when the system could not be asked. Left out: the
    # loopback adapter (the computer talking to itself) and adapters that software on this computer made (bridges,
    # containers) while they are not in use.
    local line dev addr scope path kind carrier state link i
    local -a words=() names=()
    local -A addrs=() selfs=()
    T_IF_KNOWN=0; T_IF_OK=(); T_IF_NOADDR=(); T_IF_OFF=(); T_IF_DOWN=()
    cl_read -t 2 ip -o -4 addr show || return 0
    T_IF_KNOWN=1
    while IFS= read -r line; do
        read -ra words <<<"$line"
        [ "${words[2]:-}" = 'inet' ] || continue
        dev=${words[1]:-}
        addr=${words[3]:-}
        [ -n "$dev" ] && [ "$dev" != 'lo' ] || continue
        cl_is_cidr "$addr" || cl_is_ipv4 "$addr" || continue
        scope=''
        for i in "${!words[@]}"; do
            if [ "${words[i]}" = 'scope' ]; then scope=${words[i + 1]:-}; fi
        done
        [ "$scope" = 'host' ] && continue
        case $addr in
            127.*) continue ;;
            169.254.*) selfs[$dev]=$addr; continue ;;
        esac
        addrs[$dev]="${addrs[$dev]:+${addrs[$dev]} and }$addr"
    done <<<"$CL_OUT"
    for path in "$T_SYSNET"/*; do
        [ -d "$path" ] || continue
        dev=${path##*/}
        kind=''
        { IFS= read -r kind <"$path/type"; } 2>/dev/null
        [ "$kind" = '772' ] && continue
        [ "$dev" = 'lo' ] && continue
        names+=("$dev")
    done
    # an adapter with an address that the list above does not have (the list could not be read): name it all the same
    for dev in ${addrs[@]+"${!addrs[@]}"}; do
        [ -d "$T_SYSNET/$dev" ] || names+=("$dev")
    done
    for dev in ${names[@]+"${names[@]}"}; do
        path="$T_SYSNET/$dev"
        carrier=''; state=''
        { IFS= read -r carrier <"$path/carrier"; } 2>/dev/null
        { IFS= read -r state <"$path/operstate"; } 2>/dev/null
        # "0" = nothing is plugged in; a file that cannot be read at all = the adapter is switched off (down)
        link='yes'
        if [ "$carrier" = '0' ]; then link='no'
        elif [ "$carrier" != '1' ] && [ "$state" = 'down' ]; then link='off'; fi
        if [ -d "$path" ] && [ ! -e "$path/device" ]; then
            # made by software on this computer: only worth a line while it is in use
            [ "$link" = 'yes' ] && [ -n "${addrs[$dev]:-}" ] || continue
        fi
        if [ "$link" = 'yes' ] && [ -n "${addrs[$dev]:-}" ]; then T_IF_OK+=("$dev ${addrs[$dev]}")
        elif [ "$link" = 'yes' ]; then T_IF_NOADDR+=("$dev${selfs[$dev]:+ ${selfs[$dev]}}")
        elif [ "$link" = 'off' ]; then T_IF_DOWN+=("$dev${addrs[$dev]:+ ${addrs[$dev]}}")
        else T_IF_OFF+=("$dev${addrs[$dev]:+ ${addrs[$dev]}}"); fi
    done
    return 0
}

cl_nettest_read_gateway() {
    # Check 2: the default gateway (the way out of this network), and does it answer a ping? -> T_GW, T_GW_DEV,
    # T_GW_STATE: none | direct (a way out without a gateway address) | ok (answers) | there (no ping comes back,
    # but it is switched on) | gone (nothing has that address) | silent (no ping comes back, more is not known) |
    # noping (the ping could not be sent) | unknown (the routes could not be read); T_GW_MS = the average time of
    # the answers
    local line i via dev seen=0
    local -a words=()
    T_GW=''; T_GW_DEV=''; T_GW_STATE='unknown'; T_GW_MS=''
    cl_read -t 2 ip -4 route show default || return 0
    T_GW_STATE='none'
    while IFS= read -r line; do
        read -ra words <<<"$line"
        [ "${#words[@]}" -gt 0 ] && seen=1
        case ${words[0]:-} in default | nexthop) ;; *) continue ;; esac
        via=''; dev=''
        for i in "${!words[@]}"; do
            case ${words[i]} in
                via) via=${words[i + 1]:-} ;;
                dev) dev=${words[i + 1]:-} ;;
            esac
        done
        if cl_is_ipv4 "$via"; then T_GW=$via; T_GW_DEV=$dev; T_GW_STATE='found'; break; fi
        if [ -z "$via" ] && [ -n "$dev" ]; then T_GW_DEV=$dev; T_GW_STATE='direct'; break; fi
        # a line the toolbox cannot read: better "not known" than a wrong "none"
        T_GW_STATE='unknown'
    done <<<"$CL_OUT"
    # something was printed, but no line of it is a default route: not known, which is not the same as "none"
    if [ "$T_GW_STATE" = 'none' ] && [ "$seen" = 1 ]; then T_GW_STATE='unknown'; fi
    [ "$T_GW_STATE" = 'found' ] || return 0
    cl_nettest_ping "$T_GW" 2
    case $T_PING_STATE in
        ok) T_GW_STATE='ok'; T_GW_MS=$T_PING_MS ;;
        none)
            T_GW_STATE='silent'
            # the ping made this computer ask "who has that address?" on its own network: did anybody say "me"?
            cl_nettest_neighbour "$T_GW" "$T_GW_DEV"
            case $CL_OUT in there | gone) T_GW_STATE=$CL_OUT ;; esac
            ;;
        *) T_GW_STATE='noping' ;;
    esac
    return 0
}

cl_nettest_add_dns() {
    # cl_nettest_add_dns TEXT - adds one DNS server to T_DNS (once, six at most). Extras are cut off (1.1.1.1#name,
    # 10.0.0.1:53, [fd00::1]:53); text that is no address is left out.
    local server=${1%%#*} known
    local re4='^([0-9.]+):[0-9]+$' re6='^\[([0-9A-Fa-f:.]+)\](:[0-9]+)?$' re6plain='^[0-9A-Fa-f:.]+(%[A-Za-z0-9_.-]+)?$'
    if [[ $server =~ $re4 ]]; then server=${BASH_REMATCH[1]}; fi
    if [[ $server =~ $re6 ]]; then server=${BASH_REMATCH[1]}; fi
    if ! cl_is_ipv4 "$server"; then
        [[ $server == *:*:* && $server == *[0-9A-Fa-f]* && $server =~ $re6plain ]] || return 0
    fi
    for known in ${T_DNS[@]+"${T_DNS[@]}"}; do
        [ "$known" = "$server" ] && return 0
    done
    [ "${#T_DNS[@]}" -lt 6 ] && T_DNS+=("$server")
    return 0
}

cl_nettest_read_dns() {
    # Check 3, first half: which DNS servers does this computer ask, and which domain does it add to a short name?
    # -> T_DNS; T_DNS_LOCAL=1 when it asks a DNS program of its own whose servers the toolbox cannot see; T_DOMAIN
    # (the search domain, '' when there is none)
    local line key value rest word known=0
    local -a words=()
    T_DNS=(); T_DNS_LOCAL=0; T_DOMAIN=''
    if cl_read -t 2 resolvectl dns; then
        while IFS= read -r line; do
            case $line in 'Global:'* | 'Link '*) ;; *) continue ;; esac
            known=1
            read -ra words <<<"${line#*:}"
            for word in ${words[@]+"${words[@]}"}; do cl_nettest_add_dns "$word"; done
        done <<<"$CL_OUT"
    fi
    # nothing from there: the file every program reads. An address that starts with 127 in it is a DNS program on
    # this computer itself; whom that one asks cannot be seen from here (unless it just said: nobody).
    if [ "${#T_DNS[@]}" -eq 0 ] && [ -r "$T_RESOLV" ]; then
        while read -r key value rest || [ -n "$key" ]; do
            [ "$key" = 'nameserver' ] || continue
            case $value in
                127.* | ::1) if [ "$known" = 0 ]; then T_DNS_LOCAL=1; fi ;;
                *) cl_nettest_add_dns "$value" ;;
            esac
        done 2>/dev/null <"$T_RESOLV"
    fi
    if [ -r "$T_RESOLV" ]; then
        while read -r key value rest || [ -n "$key" ]; do
            case $key in
                search | domain) if [ -n "$value" ]; then T_DOMAIN=$value; fi ;;
            esac
        done 2>/dev/null <"$T_RESOLV"
    fi
    if [ -z "$T_DOMAIN" ] && cl_read -t 2 resolvectl domain; then
        while IFS= read -r line; do
            case $line in 'Global:'* | 'Link '*) ;; *) continue ;; esac
            read -ra words <<<"${line#*:}"
            for word in ${words[@]+"${words[@]}"}; do
                case $word in '~'*) continue ;; esac
                if [ -z "$T_DOMAIN" ]; then T_DOMAIN=$word; fi
            done
        done <<<"$CL_OUT"
    fi
    T_DOMAIN=${T_DOMAIN%.}
    cl_is_hostname "$T_DOMAIN" || T_DOMAIN=''
    return 0
}

cl_nettest_probe_dns() {
    # Check 3, second half: does every DNS server of T_DNS answer on port 53? All of them are asked at the same time,
    # so the wait is about 4 seconds at most however many there are: first a connection (2 s), then one small DNS
    # question (2 s). -> T_DNS_ANSWER (yes | no | refused, in the order of T_DNS; refused = the computer at that
    # address is switched on but says that it is no DNS server), T_DNS_UP (how many answer); when none answers:
    # T_DNS_NOWAY=1 when this computer has no way to any of them, T_DNS_FAR=1 when all of them are in another network,
    # behind the gateway, T_DNS_REFUSED=1 when every one of them refused, T_DNS_NEAR=1 when all of them are in this
    # computer's own network (only then a "refused" is sure to come from the computer at that address itself; from
    # another network a firewall or a gateway on the way can say it in its place)
    local server out answer i
    T_DNS_ANSWER=(); T_DNS_UP=0; T_DNS_NOWAY=0; T_DNS_FAR=0; T_DNS_REFUSED=0; T_DNS_NEAR=0
    [ "${#T_DNS[@]}" -gt 0 ] || return 0
    out=$(
        {
            for server in "${T_DNS[@]}"; do
                {
                    if cl_tcp_open "$server" 53 2; then printf '%s yes\n' "$server"
                    else
                        cl_nettest_dns_udp "$server" 2
                        case $? in
                            0) printf '%s yes\n' "$server" ;;
                            3) printf '%s refused\n' "$server" ;;
                            *) printf '%s no\n' "$server" ;;
                        esac
                    fi
                } &
            done
            wait
        } 2>/dev/null
    )
    for i in "${!T_DNS[@]}"; do
        T_DNS_ANSWER[i]='no'
        while read -r server answer; do
            [ "$server" = "${T_DNS[i]}" ] || continue
            case $answer in yes | refused) T_DNS_ANSWER[i]=$answer ;; esac
        done <<<"$out"
        if [ "${T_DNS_ANSWER[i]}" = 'yes' ]; then T_DNS_UP=$((T_DNS_UP + 1)); fi
    done
    if [ "$T_DNS_UP" -eq 0 ]; then
        T_DNS_NOWAY=1; T_DNS_FAR=1; T_DNS_REFUSED=1; T_DNS_NEAR=1
        for i in "${!T_DNS[@]}"; do
            [ "${T_DNS_ANSWER[i]}" = 'refused' ] || T_DNS_REFUSED=0
        done
        for server in "${T_DNS[@]}"; do
            if ! cl_is_ipv4 "$server"; then T_DNS_NOWAY=0; T_DNS_FAR=0; T_DNS_NEAR=0; continue; fi
            cl_nettest_route "$server"
            [ "$CL_OUT" = 'none' ] || T_DNS_NOWAY=0
            [ "$CL_OUT" = 'gateway' ] || T_DNS_FAR=0
            case $CL_OUT in direct | self) ;; *) T_DNS_NEAR=0 ;; esac
        done
    fi
    return 0
}

cl_nettest_read_names() {
    # Check 4: are names found? One public name and, when there is one, the domain of this network itself (in a
    # Windows domain that look-up gives the domain controllers). -> T_NAME_STATE (found | notfound | slow |
    # remembered | unknown), T_NAME_ADDRS, T_DOMAIN_STATE ('' = not looked up), T_DOMAIN_ADDRS, T_DNS_PROOF
    # ('' | works | gone)
    local limit=3
    T_NAME_STATE='unknown'; T_NAME_ADDRS=''; T_DOMAIN_STATE=''; T_DOMAIN_ADDRS=''; T_DNS_PROOF=''
    if [ "${#T_DNS[@]}" -gt 0 ] && [ "$T_DNS_UP" -eq 0 ]; then
        # No DNS server answered the toolbox's own test. Before the page says "DNS is gone": does a real look-up
        # get an answer? A name made up on the spot is used, because this computer cannot remember that one from
        # earlier: DNS that works says "no such name" at once, DNS that is gone says nothing. (Under the domain of
        # this network when there is one: the DNS server of a closed lab knows that domain itself.)
        if [ "$T_DNS_NOWAY" = 1 ] || [ "$T_DNS_REFUSED" = 1 ]; then
            T_DNS_PROOF='gone'
        else
            cl_nettest_lookup "cyberlab-$RANDOM-$RANDOM.${T_DOMAIN:-$T_PUBLIC}" 3
            case $T_LOOK_STATE in
                slow) T_DNS_PROOF='gone' ;;
                found | notfound) T_DNS_PROOF='works' ;;
            esac
        fi
        # without DNS only a name that this computer still remembers can be found, and that one comes at once
        [ "$T_DNS_PROOF" = 'gone' ] && limit=1
    fi
    cl_nettest_lookup "$T_PUBLIC" "$limit"
    T_NAME_STATE=$T_LOOK_STATE
    cl_nettest_list 1 ${T_LOOK_ADDRS[@]+"${T_LOOK_ADDRS[@]}"}
    T_NAME_ADDRS=$CL_OUT
    if [ "$T_DNS_PROOF" = 'gone' ] && [ "$T_NAME_STATE" = 'found' ]; then T_NAME_STATE='remembered'; fi
    # the domain itself; left out when no DNS server answers (it could only fail, after a wait)
    if [ -n "$T_DOMAIN" ] && { [ "$T_DNS_UP" -gt 0 ] || [ "${#T_DNS[@]}" -eq 0 ] || [ "$T_DNS_PROOF" = 'works' ]; }; then
        cl_nettest_lookup "$T_DOMAIN" 3
        T_DOMAIN_STATE=$T_LOOK_STATE
        cl_nettest_list 3 ${T_LOOK_ADDRS[@]+"${T_LOOK_ADDRS[@]}"}
        T_DOMAIN_ADDRS=$CL_OUT
    fi
    return 0
}

cl_nettest_read_internet() {
    # Check 5: the internet, by address (a connection to 1.1.1.1 port 443) and by name (the page Ubuntu itself uses
    # to test this; it answers with the code 204). -> T_NET_ADDR (1 | 0), T_NET_NAME: ok | other (something else
    # answered, T_NET_CODE) | fail | skipped (the name is not found, so it cannot work); T_NET_HOW: web | port;
    # T_PROXY=1 when a proxy is set for web requests; T_BEYOND=1 when anything outside this network was reached;
    # T_GW_USED=1 when something that was reached went through the gateway T_GW (the proof that the gateway works)
    local run=1 i
    T_NET_ADDR=0; T_NET_NAME='skipped'; T_NET_CODE=''; T_NET_HOW=''; T_PROXY=0; T_BEYOND=0; T_GW_USED=0
    if cl_tcp_open "$T_FAR" 443 3; then T_NET_ADDR=1; fi
    if [ -n "${http_proxy:-}${all_proxy:-}${ALL_PROXY:-}" ] && cl_have curl; then T_PROXY=1; fi
    case $T_NAME_STATE in
        notfound) run=0 ;;
        slow)
            run=$T_NET_ADDR
            # no DNS server answers at all: the test by name could only wait and fail
            [ "$T_DNS_PROOF" = 'gone' ] && run=0
            ;;
    esac
    # with a proxy the name is looked up by the proxy, so the test can work although this computer does not find it
    [ "$T_PROXY" = 1 ] && run=1
    if [ "$run" = 1 ]; then
        if cl_have curl; then
            T_NET_HOW='web'
            cl_read -t 8 curl -sS -m 6 -o /dev/null -w '%{http_code}' "http://$T_PUBLIC/"
            if [ "$CL_RC" -eq 0 ] && [ "$CL_OUT" = '204' ]; then T_NET_NAME='ok'
            elif [ "$CL_RC" -eq 0 ] && [[ $CL_OUT =~ ^[1-5][0-9][0-9]$ ]]; then T_NET_NAME='other'; T_NET_CODE=$CL_OUT
            else T_NET_NAME='fail'; fi
        else
            T_NET_HOW='port'
            if cl_tcp_open "$T_PUBLIC" 443 3; then T_NET_NAME='ok'; else T_NET_NAME='fail'; fi
        fi
    fi
    if [ "$T_NET_ADDR" = 1 ] || [ "$T_NET_NAME" = 'ok' ] || [ "$T_NET_NAME" = 'other' ]; then T_BEYOND=1; fi
    # Did something that was reached go through the gateway? Only that proves that the gateway works: the test by
    # address when its way leads through the gateway, or a DNS server behind the gateway that answers. (The test by
    # name proves nothing about the gateway: a proxy, or a page inside this network, can answer it.)
    if [ "$T_NET_ADDR" = 1 ] && cl_is_ipv4 "$T_GW"; then
        cl_nettest_route "$T_FAR"
        if [ "$CL_OUT" = 'gateway' ] && [ "$T_VIA" = "$T_GW" ]; then T_GW_USED=1; fi
    fi
    for i in "${!T_DNS[@]}"; do
        [ "$T_GW_USED" = 0 ] && [ "${T_DNS_ANSWER[i]:-no}" = 'yes' ] && cl_is_ipv4 "${T_DNS[i]}" || continue
        cl_nettest_route "${T_DNS[i]}"
        if [ "$CL_OUT" = 'gateway' ] && [ "$T_VIA" = "$T_GW" ]; then T_GW_USED=1; T_BEYOND=1; fi
    done
    return 0
}

cl_nettest_judge() {
    # The most likely cause when something failed, looked for in this order: no address, the gateway, DNS, the
    # internet. -> T_CAUSE: address | gateway | nogateway | dns | nodns | dnsname | internet | portal | web |
    # dnspart | none
    local net=0 names=0
    if [ "$T_NET_ADDR" = 1 ] || [ "$T_NET_NAME" = 'ok' ]; then net=1; fi
    if [ "$T_NAME_STATE" = 'found' ] || [ "$T_DOMAIN_STATE" = 'found' ]; then names=1; fi
    T_CAUSE='none'
    if [ "$T_IF_KNOWN" = 1 ] && [ "${#T_IF_OK[@]}" -eq 0 ] && [ "$T_BEYOND" = 0 ] && [ "$T_DNS_UP" -eq 0 ] && [ "$T_DNS_PROOF" != 'works' ]; then
        # (When something outside does answer, the toolbox has overlooked an adapter: then this is not the cause. A
        # name that is found does not count: this computer may just remember it.)
        T_CAUSE='address'
    elif { [ "$T_GW_STATE" = 'silent' ] || [ "$T_GW_STATE" = 'there' ] || [ "$T_GW_STATE" = 'gone' ]; } && [ "$T_BEYOND" = 0 ]; then
        T_CAUSE='gateway'
    elif [ "${#T_DNS[@]}" -gt 0 ] && [ "$T_DNS_UP" -eq 0 ] && [ "$T_DNS_PROOF" != 'works' ]; then
        if [ "$T_GW_STATE" = 'none' ] && [ "$T_DNS_NOWAY" = 1 ]; then T_CAUSE='nogateway'; else T_CAUSE='dns'; fi
    elif [ "${#T_DNS[@]}" -eq 0 ] && [ "$T_DNS_LOCAL" = 0 ] && [ "$names" = 0 ] && [ "$T_NAME_STATE" != 'unknown' ]; then
        T_CAUSE='nodns'
    elif { [ "$T_NAME_STATE" = 'notfound' ] || [ "$T_NAME_STATE" = 'slow' ]; } && [ "$T_NET_ADDR" = 1 ] && [ "$T_NET_NAME" != 'ok' ]; then
        T_CAUSE='dnsname'
    elif [ "$net" = 0 ] && [ "$T_NET_NAME" != 'other' ]; then
        if [ "$T_GW_STATE" = 'none' ]; then T_CAUSE='nogateway'; else T_CAUSE='internet'; fi
    elif [ "$T_NET_NAME" = 'other' ]; then
        T_CAUSE='portal'
    elif [ "$T_NET_NAME" = 'fail' ]; then
        T_CAUSE='web'
    elif [ "${#T_DNS[@]}" -gt 0 ] && [ "$T_DNS_UP" -gt 0 ] && [ "$T_DNS_UP" -lt "${#T_DNS[@]}" ]; then
        T_CAUSE='dnspart'
    fi
    return 0
}

cl_nettest_read() {
    # Runs the five checks in order and says which one is running. Every test has a short time limit; all of them
    # together stay under about 20 seconds even when nothing answers. Fills the T_ values. Changes nothing.
    cl_busy 'Check 1 of 5: the adapters of this computer and their addresses...'
    cl_nettest_read_adapters
    cl_busy 'Check 2 of 5: the gateway (the way out of this network)...'
    cl_nettest_read_gateway
    cl_busy 'Check 3 of 5: the DNS servers (they turn names into addresses)...'
    cl_nettest_read_dns
    cl_nettest_probe_dns
    cl_busy 'Check 4 of 5: looking up names...'
    cl_nettest_read_names
    cl_busy 'Check 5 of 5: the internet, by address and by name...'
    cl_nettest_read_internet
    cl_nettest_judge
    cl_log INFO "connection test: most likely cause $T_CAUSE (adapters with an address ${#T_IF_OK[@]}, gateway $T_GW_STATE, DNS servers $T_DNS_UP of ${#T_DNS[@]} answer, public name $T_NAME_STATE, internet by address $T_NET_ADDR, by name $T_NET_NAME)"
    return 0
}

# ---- the main page ---------------------------------------------------------------------

cl_nettest_page_adapters() {
    # The lines of check 1 (six adapters at most, so that the page stays short).
    local item dev n=0 none=0 total
    if [ "$T_IF_KNOWN" != 1 ]; then
        cl_line '??' 'Adapter: the toolbox could not read the network adapters of this computer (the command "ip" is missing or gave no answer).'
        return 0
    fi
    total=$((${#T_IF_OK[@]} + ${#T_IF_NOADDR[@]} + ${#T_IF_OFF[@]} + ${#T_IF_DOWN[@]}))
    if [ "${#T_IF_OK[@]}" -eq 0 ] && [ "$T_CAUSE" != 'address' ]; then
        cl_line '??' 'Adapter: the toolbox found no adapter that is connected and has an address, and yet something answered. This computer may be connected in a way the toolbox does not know.'
    elif [ "$total" -eq 0 ]; then
        cl_line FAIL 'Adapter: this computer has no network adapter at all. On a VM: add one in the settings of the VM.'
        return 0
    elif [ "${#T_IF_OK[@]}" -eq 0 ]; then
        none=1
        cl_line FAIL 'Adapter: no adapter is connected and has an address, so this computer cannot reach any other. See Network in the main menu.'
    fi
    for item in ${T_IF_OK[@]+"${T_IF_OK[@]}"}; do
        n=$((n + 1))
        [ "$n" -gt 6 ] && continue
        cl_line OK "Adapter: ${item%% *} is connected and has the address ${item#* }."
    done
    for item in ${T_IF_NOADDR[@]+"${T_IF_NOADDR[@]}"}; do
        n=$((n + 1))
        [ "$n" -gt 6 ] && continue
        dev=${item%% *}
        if [ "$item" != "$dev" ]; then
            cl_line INFO "Adapter: $dev is connected, but only has an address it gave itself (${item#* }). It asked for an address and no DHCP server answered. See Network."
        elif [ "$none" = 1 ]; then
            cl_line INFO "Adapter: $dev is connected but has no address. Either none is set up for it, or it asked for one and no DHCP server answered."
        else
            cl_line INFO "Adapter: $dev is connected but has no address. That is fine when it is not in use; if it should have one, see Network."
        fi
    done
    for item in ${T_IF_OFF[@]+"${T_IF_OFF[@]}"}; do
        n=$((n + 1))
        [ "$n" -gt 6 ] && continue
        dev=${item%% *}
        if [ "$item" != "$dev" ]; then
            cl_line INFO "Adapter: $dev has the address ${item#* } but is not connected, like a network cable that is pulled out. On a VM: connect the adapter in the settings of the VM."
        else
            cl_line INFO "Adapter: $dev is not connected, like a network cable that is pulled out. On a VM: connect the adapter in the settings of the VM (or it is not in use)."
        fi
    done
    for item in ${T_IF_DOWN[@]+"${T_IF_DOWN[@]}"}; do
        n=$((n + 1))
        [ "$n" -gt 6 ] && continue
        cl_line INFO "Adapter: ${item%% *} is switched off on this computer (Linux calls that \"down\"). That is fine when it is not in use; if it should work, see Network."
    done
    if [ "$n" -gt 6 ]; then cl_line INFO "Adapter: $((n - 6)) more adapters are not listed here. Network shows them all."; fi
    return 0
}

cl_nettest_page_gateway() {
    # The line of check 2.
    local text
    cl_nettest_ms "$T_GW_MS"
    text=${CL_OUT:+ (in $CL_OUT)}
    case $T_GW_STATE in
        ok) cl_line OK "Gateway: $T_GW, the way out of this network, answers a ping$text." ;;
        silent | there | gone)
            if [ "$T_GW_USED" = 1 ]; then
                cl_line OK "Gateway: $T_GW, the way out of this network, does not answer a ping, but connections get out through it, so it works. Some gateways never answer pings."
            elif [ "$T_GW_STATE" = 'gone' ]; then
                cl_line WARN "Gateway: nothing answers at $T_GW, the address that is set as the way out of this network. Either the address is wrong or the gateway is switched off. See Network."
            elif [ "$T_BEYOND" = 1 ]; then
                # something outside was reached, but not in a way that is known to lead through this gateway
                text='does not answer a ping'
                [ "$T_GW_STATE" = 'there' ] && text='is switched on but does not answer a ping'
                cl_line WARN "Gateway: $T_GW, the way out of this network, $text. Some gateways never do, so that alone proves nothing. If computers in other networks cannot be reached, look here first: is $T_GW the right gateway address? See Network."
            elif [ "$T_GW_STATE" = 'there' ]; then
                cl_line WARN "Gateway: $T_GW, the way out of this network, is switched on but does not answer a ping. Some gateways never do, so that alone proves nothing; but nothing outside this network was reached either."
            else
                cl_line WARN "Gateway: $T_GW, the way out of this network, does not answer a ping. Some gateways never do, so that alone proves nothing; but nothing outside this network was reached either."
            fi
            ;;
        none) cl_line INFO 'Gateway: none is set, so this computer only reaches its own network. That is normal for a network without a way out.' ;;
        direct) cl_line INFO "Gateway: the way out goes straight through the adapter $T_GW_DEV, without a gateway address, so there is nothing to ping." ;;
        noping)
            if [ "$T_GW_USED" = 1 ]; then cl_line OK "Gateway: $T_GW, the way out of this network, works: connections get out through it. (The toolbox could not ping it on this computer.)"
            else cl_line '??' "Gateway: $T_GW is set as the way out of this network. The toolbox could not ping it (no ping command, or the ping could not be sent from this computer)."; fi
            ;;
        *) cl_line '??' 'Gateway: the toolbox could not read which way leads out of this network.' ;;
    esac
    return 0
}

cl_nettest_page_dns() {
    # The line of check 3.
    local i n=${#T_DNS[@]} all up down text word='server'
    local -a alive=() dead=()
    for i in "${!T_DNS[@]}"; do
        if [ "${T_DNS_ANSWER[i]:-no}" = 'yes' ]; then alive+=("${T_DNS[i]}"); else dead+=("${T_DNS[i]}"); fi
    done
    [ "$n" -gt 1 ] && word='servers'
    cl_nettest_list 4 ${T_DNS[@]+"${T_DNS[@]}"}
    all=$CL_OUT
    cl_nettest_list 4 ${alive[@]+"${alive[@]}"}
    up=$CL_OUT
    cl_nettest_list 4 ${dead[@]+"${dead[@]}"}
    down=$CL_OUT
    if [ "$n" -eq 0 ]; then
        if [ "$T_DNS_LOCAL" = 1 ]; then
            cl_line INFO 'DNS: this computer asks a DNS program of its own, and the toolbox cannot see which DNS servers that one uses. The next line shows whether names are found.'
        else
            cl_line WARN 'DNS: no DNS server is set. A DNS server turns names into addresses; without one only addresses work. See Network to set one.'
        fi
    elif [ "$T_DNS_UP" -eq "$n" ]; then
        if [ "$n" -eq 1 ]; then cl_line OK "DNS: the DNS server $all answers. (A DNS server turns names into addresses.)"
        else cl_line OK "DNS: all $n DNS servers answer: $all. (A DNS server turns names into addresses.)"; fi
    elif [ "$T_DNS_UP" -gt 0 ]; then
        if [ "${#dead[@]}" -eq 1 ]; then cl_line WARN "DNS: no answer from the DNS server $down; $up answers. Names are still found, but looking them up can be slow. If $down is wrong or gone, take it out under Network."
        else cl_line WARN "DNS: no answer from the DNS servers $down; $up answers. Names are still found, but looking them up can be slow. If those servers are wrong or gone, take them out under Network."; fi
    elif [ "$T_DNS_PROOF" = 'works' ]; then
        cl_line INFO "DNS: the DNS $word $all did not answer the toolbox's own test on port 53, but look-ups get an answer, so DNS works."
    elif [ "$T_DNS_REFUSED" = 1 ] && [ "$T_DNS_NEAR" = 1 ]; then
        if [ "$n" -eq 1 ]; then cl_line FAIL "DNS: $all is set as the DNS server. A computer with that address is switched on, but it refuses DNS questions: no DNS service runs there. Is that the right address for the DNS server? See Network."
        else cl_line FAIL "DNS: $all are set as the DNS servers. Computers with those addresses are switched on, but they refuse DNS questions: no DNS service runs there. Are those the right addresses? See Network."; fi
    elif [ "$T_DNS_REFUSED" = 1 ]; then
        # from another network the "no" can also come from a firewall or a gateway on the way
        if [ "$n" -eq 1 ]; then cl_line FAIL "DNS: $all is set as the DNS server, but DNS questions to that address are refused at once: no DNS service runs there, or a firewall on the way says no. Is that the right address for the DNS server? See Network."
        else cl_line FAIL "DNS: $all are set as the DNS servers, but DNS questions to those addresses are refused at once: no DNS service runs there, or a firewall on the way says no. Are those the right addresses? See Network."; fi
    elif [ "$T_DNS_NOWAY" = 1 ]; then
        cl_line FAIL "DNS: this computer has no way to its DNS $word ($all): not in its own network, and no gateway leads there. A DNS server turns names into addresses; without one only addresses work."
    elif [ "$T_DNS_FAR" = 1 ] && [ "$T_CAUSE" = 'gateway' ]; then
        text='It is'
        [ "$n" -gt 1 ] && text='They are'
        cl_line FAIL "DNS: no answer from the DNS $word $all (tried on port 53). $text in another network, behind the gateway, so this is most likely the same problem as the line above. Without a DNS server only addresses work, not names."
    else
        cl_line FAIL "DNS: no answer from the DNS $word $all (tried on port 53). A DNS server turns names into addresses; without one only addresses work. Look at: is that the right address for the DNS server (Network), and is the server switched on?"
    fi
    return 0
}

cl_nettest_page_names() {
    # The lines of check 4: the domain of this network (when there is one), then one public name.
    local lead="the public name $T_PUBLIC is not found" dns=''
    if [ "$T_DNS_UP" -gt 0 ] || [ "$T_DNS_PROOF" = 'works' ]; then dns='DNS answers, but '; fi
    case $T_DOMAIN_STATE in
        found) cl_line OK "Names: the domain of this network, $T_DOMAIN, is found: $T_DOMAIN_ADDRS. In a Windows domain (Active Directory) this look-up gives the addresses of the domain controllers." ;;
        notfound | slow) cl_line INFO "Names: the domain of this network, $T_DOMAIN, has no address of its own. That is normal on a plain network. In a Windows domain (Active Directory) this look-up has to find the domain controllers, or the DNS server setting is wrong." ;;
    esac
    if [ "$T_NAME_STATE" = 'slow' ] && [ "$T_DNS_PROOF" != 'gone' ]; then lead="looking up the public name $T_PUBLIC got no answer within 3 seconds"; fi
    case $T_NAME_STATE in
        found) cl_line OK "Names: the public name $T_PUBLIC is found ($T_NAME_ADDRS)." ;;
        remembered) cl_line FAIL "Names: $T_PUBLIC was found, but only because this computer still remembers it from earlier. New names are not found while no DNS server answers." ;;
        notfound | slow)
            if [ "${#T_DNS[@]}" -eq 0 ] && [ "$T_DNS_LOCAL" = 0 ]; then
                cl_line WARN "Names: $lead, because no DNS server is set."
            elif [ "${#T_DNS[@]}" -gt 0 ] && [ "$T_DNS_UP" -eq 0 ] && [ "$T_DNS_PROOF" != 'works' ]; then
                cl_line FAIL "Names: $lead, because no DNS server answers (the line above)."
            elif [ "$T_NET_ADDR" = 1 ]; then
                cl_line WARN "Names: $dns$lead, although the internet is reachable by address. The DNS server probably only knows local names and does not ask further. See Network: DNS servers."
            else
                cl_line INFO "Names: $dns$lead. That is normal in a closed lab network: its DNS server only knows the names of the lab."
            fi
            ;;
        *) cl_line '??' 'Names: the toolbox could not look up a name on this system (the command "getent" is missing or gave no result).' ;;
    esac
    return 0
}

cl_nettest_page_internet() {
    # The line of check 5.
    local how="the test page http://$T_PUBLIC/ answered"
    [ "$T_NET_HOW" = 'port' ] && how="$T_PUBLIC port 443 is open"
    [ "$T_PROXY" = 1 ] && how+=', through the proxy that is set on this computer'
    if [ "$T_NET_NAME" = 'ok' ]; then
        if [ "$T_NET_ADDR" = 1 ]; then cl_line OK "Internet: reachable, by address ($T_FAR) and by name ($how)."
        else cl_line OK "Internet: reachable by name ($how). The test by address ($T_FAR port 443) got no answer; some networks do not let that one through."; fi
    elif [ "$T_NET_NAME" = 'other' ]; then
        cl_line WARN "Internet: something else answered in place of the test page http://$T_PUBLIC/ (it said HTTP $T_NET_CODE, not 204). A sign-in page, a proxy or a web filter sits between this computer and the internet."
    elif [ "$T_NET_ADDR" = 1 ]; then
        if [ "$T_NAME_STATE" = 'notfound' ] || [ "$T_NAME_STATE" = 'slow' ]; then
            cl_line WARN "Internet: reachable by address ($T_FAR) but not by name. That is a DNS problem (the lines above). Until it is solved, updates and installing packages will not work: they go by name."
        elif [ "$T_NET_HOW" = 'port' ]; then
            cl_line WARN "Internet: reachable by address ($T_FAR), but $T_PUBLIC port 443 gave no answer. A firewall or a web filter may only let some connections out."
        else
            cl_line WARN "Internet: reachable by address ($T_FAR), but the test page http://$T_PUBLIC/ did not answer. A firewall or a web filter may only let some connections out."
        fi
    elif [ "$T_CAUSE" = 'gateway' ]; then
        cl_line INFO 'Internet: not reachable from here, because nothing gets past the gateway (see above). Updates and installing packages will not work from here.'
    else
        cl_line INFO 'Internet: not reachable from here. That is normal in a closed lab network. Updates and installing packages will not work from here.'
    fi
    return 0
}

cl_nettest_page() {
    # Builds the main page from what cl_nettest_read found. It tests nothing itself, so the page can be shown again
    # (after "test one computer") without a new wait.
    local text all
    cl_nettest_list 4 ${T_DNS[@]+"${T_DNS[@]}"}
    all=$CL_OUT
    cl_page_begin 'Connection test'
    case $T_CAUSE in
        address) cl_line FAIL 'No network adapter of this computer is connected and has an address, so it cannot reach any other computer.' ;;
        gateway) cl_line WARN 'This computer has an address, but its gateway does not answer a ping and nothing outside its own network was reached.' ;;
        nogateway) cl_line INFO 'This computer only reaches its own network: no gateway is set, so there is no way out. That is normal in a closed lab network.' ;;
        dns) cl_line FAIL 'This computer cannot turn names into addresses, because no DNS server answers. By address it can still reach others.' ;;
        nodns) cl_line WARN 'This computer cannot turn names into addresses, because no DNS server is set. By address it can still reach others.' ;;
        dnsname) cl_line WARN 'The internet is reachable by address, but public names are not found. That is a DNS problem.' ;;
        internet)
            if [ "$T_IF_KNOWN" = 1 ]; then cl_line INFO 'The network of this computer works. The internet is not reachable from here, which is normal in a closed lab network.'
            else cl_line INFO 'The internet is not reachable from here, which is normal in a closed lab network. Not everything else could be checked on this system.'; fi
            ;;
        portal) cl_line WARN 'The internet is there, but something answers in place of web pages: a sign-in page, a proxy or a web filter.' ;;
        web) cl_line WARN 'The internet is reachable by address, but a test connection by name to a page on the internet got no answer.' ;;
        dnspart) cl_line WARN 'The network works, but one of the DNS servers does not answer. Looking up names can be slow.' ;;
        *)
            if [ "$T_IF_KNOWN" = 1 ] && [ "$T_NAME_STATE" = 'found' ] && [ "$T_NET_ADDR" = 1 ] && [ "$T_NET_NAME" = 'ok' ]; then
                cl_line OK 'This computer has an address, finds names and reaches the internet. Nothing is in the way on its side.'
            elif [ "$T_IF_KNOWN" != 1 ] || [ "$T_GW_STATE" = 'unknown' ] || [ "$T_NAME_STATE" = 'unknown' ]; then
                cl_line OK 'Nothing that stands in the way of a connection was found, but not everything could be checked on this system (the lines marked [ ?? ]).'
            else
                cl_line OK 'Nothing that stands in the way of a connection was found on this computer.'
            fi
            ;;
    esac

    cl_head 'The five checks, in order'
    cl_nettest_page_adapters
    if [ "$T_CAUSE" = 'address' ]; then
        # nothing answered, and without an address nothing can: four short lines, not four more riddles
        if [ -n "$T_GW" ]; then cl_line INFO "Gateway: $T_GW is set, but without a connected adapter that has an address there is no way to it."
        else cl_line INFO 'Gateway: none. An adapter without an address has no way out.'; fi
        if [ "${#T_DNS[@]}" -gt 0 ]; then cl_line INFO "DNS: no answer from $all, for the same reason."
        else cl_line INFO 'DNS: no DNS server is known. An adapter usually gets its DNS server together with its address.'; fi
        cl_line INFO 'Names: cannot be looked up, for the same reason.'
        cl_line INFO 'Internet: not reachable, for the same reason.'
    else
        cl_nettest_page_gateway
        cl_nettest_page_dns
        cl_nettest_page_names
        cl_nettest_page_internet
    fi

    cl_head 'What this means'
    case $T_CAUSE in
        address) cl_line '' 'Most likely cause: no adapter that is connected and has an address. Nothing else can work without one, so start there: Network in the main menu shows the adapters and how each one is set up. On a VM, also look whether the adapter is connected in the settings of the VM.' ;;
        gateway)
            if [ "$T_GW_STATE" = 'there' ]; then cl_line '' "Most likely cause: the gateway. Everything outside this computer's own network goes through $T_GW. It is switched on, but nothing came back from behind it: it does not pass this computer on, or there is nothing behind it (in a closed lab network that is normal). Computers in the same network can still be reached: T tests one."
            else cl_line '' "Most likely cause: the gateway. Everything outside this computer's own network goes through $T_GW, and nothing came back from there. Look at: is that the right gateway address (Network), is this VM connected to the right network, and is the gateway itself running? Computers in the same network can still be reached: T tests one."; fi
            ;;
        nogateway)
            text='No gateway is set, so this computer only reaches computers in its own network. In a closed lab network that is how it should be.'
            if [ "$T_DNS_NOWAY" = 1 ]; then text+=" Its DNS server ($all) is in another network, so names are not found either."; fi
            cl_line '' "$text If this computer should reach other networks or the internet, set the gateway under Network. T tests one computer in the same network."
            ;;
        dns)
            if [ "$T_DNS_REFUSED" = 1 ]; then
                text='Either that address is wrong, or the DNS service on that computer is stopped.'
                [ "$T_DNS_NEAR" = 1 ] || text='Either that address is wrong, or the DNS service on that computer is stopped, or a firewall on the way refuses DNS questions.'
                cl_line '' "Most likely cause: DNS. The address that is set as the DNS server ($all) does not answer DNS questions, so names are not found, while addresses still work. $text Network shows and changes the DNS server; in a Windows domain it is normally a domain controller."
            else cl_line '' "Most likely cause: DNS. Nothing answers at the DNS server address ($all), so names are not found, while addresses still work. Look at: is that the right address (Network), is the DNS server switched on, and does a firewall let port 53 through? In a Windows domain the DNS server is normally a domain controller."; fi
            ;;
        nodns) cl_line '' 'Most likely cause: DNS. No DNS server is set, so names are not found, while addresses still work. Set one under Network. In a Windows domain use the address of a domain controller.' ;;
        dnsname) cl_line '' "Most likely cause: DNS. The internet is there, but public names are not found${all:+ (DNS server in use: $all)}, so everything that goes by name fails: updates, installing packages. Either the DNS server only knows local names and may not ask other servers, or the wrong DNS server is set: see Network." ;;
        internet)
            if [ "$T_IF_KNOWN" = 1 ]; then text='This computer and its network are in order; there is just no internet from here.'
            else text='There is no internet from here; the lines marked [ ?? ] could not be checked on this system.'; fi
            cl_line '' "$text In a closed lab network no internet is how it should be. If there should be internet: the gateway, or a firewall behind it, does not let this computer out. T tests one computer in the lab."
            ;;
        portal) cl_line '' 'Most likely cause: something between this computer and the internet answers in place of the real pages. Often that is a sign-in page of the network or a proxy that every program has to be told about. Updates and installing packages may fail until that is done.' ;;
        web) cl_line '' 'Most likely cause: a firewall, a proxy or a web filter that only lets some connections out of this network. Updates and installing packages go the same way as that test page, so they may fail too. Whoever runs the network knows whether a proxy has to be set.' ;;
        dnspart) cl_line '' 'Nothing serious: names are found. But each look-up may first wait for the DNS server that does not answer. If that server is gone for good, take it out under Network.' ;;
        *) cl_line '' 'Nothing on this computer explains a connection problem. If one computer still cannot be reached, press T and test that one: its name, a ping and one port.' ;;
    esac
    return 0
}

# ---- T: test one computer --------------------------------------------------------------

cl_nettest_one() {
    # "Test one computer": asks for a name or an address and for a port, tests them and shows the result on a page of
    # its own. The five checks of the main page are not run again.
    local host port='' pname='' addr='' who='' full='' route='' via='' dev='' src='' pstate='' why='' text asked
    local lstate='' alive=0 sent=0 failed=0 unsure=0 near='' on=0 traced=0 item pg_state='missing' pg_sent=0 pg_got=0 pg_ms=''
    local -a addrs=()
    text='Name or address of the computer to test, like dc01 or 10.0.0.10'
    # an empty answer goes back (see cl_nettest_is_target); with the name of the last test as the default, an empty
    # answer means that name again
    [ -z "$T_HOST" ] && text+=' (leave empty to go back)'
    cl_ask "$text" "$T_HOST" cl_nettest_is_target 'Only a name or an address, like dc01 or 10.0.0.10.' || return 0
    cl_trim "$CL_ANSWER"
    host=$CL_OUT
    [ -n "$host" ] || return 0
    if cl_is_ipv4 "$host"; then cl_nettest_plain_addr "$host"; host=$CL_OUT; fi
    T_HOST=$host
    # the usual ports stand in the question itself: a hint is only shown after a wrong value, and cut short
    text='Usual ports: 22 SSH, 3389 Remote Desktop, 445 shared folders,'$'\n''53 DNS, 88 Kerberos, 389 LDAP, 636 LDAPS, 443 HTTPS'$'\n'"Port to test on $host (leave empty for no port test)"
    cl_ask "$text" '' cl_nettest_is_port_or_empty 'A port is a number from 1 to 65535, or empty.' || return 0
    cl_trim "$CL_ANSWER"
    port=$CL_OUT
    if [ -n "$port" ]; then
        port=$((10#$port))
        cl_nettest_port_name "$port"
        pname=$CL_OUT
    fi

    # the name -> an address
    if cl_is_ipv4 "$host"; then
        addr=$host
    else
        cl_busy "Looking up the name $host..."
        cl_nettest_lookup "$host" 4
        lstate=$T_LOOK_STATE
        addrs=(${T_LOOK_ADDRS[@]+"${T_LOOK_ADDRS[@]}"})
        full=$T_LOOK_FULL
        case $lstate in
            found) addr=${addrs[0]} ;;
            unknown) addr=$host ;;
        esac
    fi
    # ping, the port, and the way there when the ping or the port failed
    if [ -n "$addr" ]; then
        who=$host
        [ "$addr" != "$host" ] && who="$host ($addr)"
        if cl_is_ipv4 "$addr"; then
            cl_nettest_route "$addr"
            route=$CL_OUT; via=$T_VIA; dev=$T_DEV; src=$T_SRC
        fi
        if [ "$route" = 'all' ]; then
            # not one computer: nothing is sent to it
            cl_log INFO "connection test of one computer: $host: not tested, it is the address of everybody in its network"
            cl_page_begin "Connection test: $host"
            cl_line FAIL "$addr is not the address of one computer: in the network of this computer${dev:+ (adapter $dev)} it is the address that means \"everybody at once\". Nothing was tested."
            cl_head 'What this means'
            cl_line '' 'Press T again and type the address or the name of the computer itself.'
            cl_page_show 'Up/Down scroll   Esc back'
            return 0
        fi
        # without a way to the address nothing can be sent: no ping, no connection
        if [ "$route" != 'none' ]; then
            cl_busy "Sending 3 pings to $who..."
            cl_nettest_ping "$addr" 3
            pg_state=$T_PING_STATE; pg_sent=$T_PING_SENT; pg_got=$T_PING_GOT; pg_ms=$T_PING_MS
            # cut off by the time limit before ping could count: 3 were asked for
            if [ "$pg_state" = 'none' ] && [ "$pg_sent" -le 0 ]; then pg_sent=3; fi
            case $pg_state in ok) alive=1 ;; none) sent=1 ;; esac
            if [ -n "$port" ]; then
                cl_busy "Trying to connect to port $port on $who..."
                cl_nettest_port "$addr" "$port" 3
                pstate=$CL_OUT; why=$T_WHY
                case $pstate in
                    open) alive=1 ;;
                    refused)
                        # A quick "no" comes from the computer itself, unless a firewall or a gateway on the way says
                        # it in its place. That cannot happen in this computer's own network, and not when the ping
                        # was answered.
                        if [ "$pg_state" = 'ok' ] || [ "$route" = 'direct' ] || [ "$route" = 'self' ]; then alive=1; else unsure=1; fi
                        ;;
                    silent | nohost) sent=1 ;;
                esac
            fi
        fi
        # Nothing came back from an address in this computer's own network: is a computer with that address switched
        # on at all?
        if [ "$alive" = 0 ] && [ "$sent" = 1 ] && [ "$route" = 'direct' ]; then
            cl_nettest_neighbour "$addr" "$dev"
            case $CL_OUT in there | gone) near=$CL_OUT ;; esac
        fi
        # the way there, when the ping or the port failed (and there is a way to follow)
        case $pg_state in none | error) failed=1 ;; esac
        if [ -n "$port" ] && [ "$pstate" != 'open' ]; then failed=1; fi
        if [ "$failed" = 1 ] && [ "$route" != 'none' ] && [ "$route" != 'self' ] && [ "$pstate" != 'noway' ] && cl_have tracepath; then
            cl_busy "Looking at the way to $addr, stop by stop (up to 12 seconds)..."
            cl_nettest_way "$addr"
            traced=1
            # a line of this computer itself is no stop on the way
            if [ -n "$src" ] && [ "$T_WAY_LAST" = "$src" ]; then
                T_WAY_LAST=''
                [ "$T_WAY_END" = 'nohost' ] && T_WAY_END='nobody'
            fi
            # by now the question "who has this address?" has got its answer, if there is one
            if [ "$alive" = 0 ] && [ -z "$near" ] && [ "$route" = 'direct' ] && [ "$T_WAY_END" != 'reached' ]; then
                cl_nettest_neighbour "$addr" "$dev"
                case $CL_OUT in there | gone) near=$CL_OUT ;; esac
            fi
        fi
        # switched on although neither the ping nor the port got an answer: it said "me" in its own network, or the
        # way there reached it, or it refused the test of the way itself
        if [ "$near" = 'there' ]; then on=1; fi
        if [ "$traced" = 1 ] && [ "$near" != 'gone' ]; then
            case $T_WAY_END in reached | answered) on=1 ;; esac
        fi
    fi
    cl_log INFO "connection test of one computer: $host${port:+ port $port}: name ${lstate:-not needed}, address ${addr:-none}, way ${route:-unknown}, ping $pg_state ($pg_got of $pg_sent), port ${pstate:-not tested}${near:+, in its own network: $near}"

    cl_page_begin "Connection test: $host"
    # the verdict
    if [ -z "$addr" ]; then
        cl_line FAIL "The name $host was not found, so there is no address to test."
    elif [ "$route" = 'none' ]; then
        cl_line FAIL "This computer has no way to $who, so nothing could be tested."
    elif [ -n "$port" ]; then
        case $pstate in
            open)
                if [ "$pg_state" = 'ok' ]; then cl_line OK "$who answers, and port $port$pname is open."
                else cl_line OK "Port $port$pname on $who is open: connections to it work."; fi
                ;;
            refused)
                if [ "$unsure" = 0 ]; then cl_line FAIL "$who is there, but refuses port $port$pname: nothing listens on that port."
                else cl_line FAIL "Port $port$pname on $who was refused at once: nothing listens on it, or a firewall on the way says no."; fi
                ;;
            silent | nohost)
                if [ "$pg_state" = 'ok' ]; then cl_line FAIL "$who answers a ping, but port $port$pname gives no answer: a firewall does not let it through."
                elif [ "$near" = 'gone' ]; then cl_line FAIL "No computer that is switched on in this network has the address $addr."
                elif [ "$on" = 1 ]; then cl_line FAIL "$who is switched on, but answers neither a ping nor port $port$pname: a firewall there throws both away."
                else cl_line FAIL "Nothing came back from $who: no ping, and no answer on port $port$pname."; fi
                ;;
            noway) cl_line FAIL "This computer has no way to $who." ;;
            *) cl_line FAIL "The connection to port $port$pname on $who failed at once." ;;
        esac
    else
        case $pg_state in
            ok)
                if [ "$pg_got" -ge "$pg_sent" ]; then cl_line OK "$who answers a ping."
                else cl_line WARN "$who answers, but not every time: only $pg_got of $pg_sent pings came back."; fi
                ;;
            none)
                if [ "$near" = 'gone' ]; then cl_line FAIL "No computer that is switched on in this network has the address $addr."
                elif [ "$on" = 1 ]; then cl_line INFO "$who is switched on, but does not answer a ping. Many computers never do."
                else cl_line WARN "$who does not answer a ping. That alone does not prove that it is off: test a port as well."; fi
                ;;
            *) cl_line '??' "The toolbox could not send a ping to $who from this computer." ;;
        esac
    fi

    cl_head 'The name'
    if cl_is_ipv4 "$host"; then
        cl_line INFO "$host is an address, so no name had to be looked up."
    else
        cl_nettest_list 4 ${T_DNS[@]+"${T_DNS[@]}"}
        if [ -n "$CL_OUT" ]; then asked="the DNS server $CL_OUT"; [ "${#T_DNS[@]}" -gt 1 ] && asked="the DNS servers $CL_OUT"
        elif [ "$T_DNS_LOCAL" = 1 ]; then asked='a DNS program on this computer itself'
        else asked='no DNS server, because none is set'; fi
        case $lstate in
            found)
                if [ "${#addrs[@]}" -eq 1 ]; then text="$host is found: its address is $addr."
                else cl_nettest_list 4 "${addrs[@]}"; text="$host is found with ${#addrs[@]} addresses: $CL_OUT. The first one was tested."; fi
                if [ -n "$full" ] && [ "${full,,}" != "${host,,}" ]; then text+=" Its full name is $full."; fi
                cl_line OK "$text"
                case $addr in 127.*) cl_line INFO 'An address that starts with 127 is this computer itself.' ;; esac
                ;;
            unknown) cl_line '??' "The toolbox could not look up $host by itself on this system (the command \"getent\" is missing or failed). The tests below let the system look it up." ;;
            *)
                if [ "$lstate" = 'slow' ]; then cl_line FAIL "Looking up the name $host got no answer within 4 seconds."
                else cl_line FAIL "The name $host is not found."; fi
                text="Asked: this computer's own list of names (the file /etc/hosts) and $asked."
                if [ "${#T_DNS[@]}" -gt 0 ] && [ "$T_DNS_UP" -eq 0 ] && [ "$T_DNS_PROOF" != 'works' ]; then text+=' No DNS server answered when the main page was checked: that is the reason.'; fi
                cl_line INFO "$text"
                ;;
        esac
    fi

    if [ -n "$addr" ]; then
        cl_head 'Ping'
        case $route in
            self) cl_line INFO "$addr is an address of this computer itself." ;;
            direct) cl_line INFO "$addr is in the same network as this computer${dev:+ (adapter $dev)}: it is reached directly, with nothing in between." ;;
            gateway) cl_line INFO "$addr is in another network: the way there goes through the gateway $via." ;;
            none) cl_line FAIL "This computer has no way to $addr: the address is not in its own network, and no gateway leads there. So no ping and no connection could be sent." ;;
        esac
        cl_nettest_ms "$pg_ms"
        text=${CL_OUT:+, on average in $CL_OUT}
        [ "$route" = 'none' ] && pg_state='skipped'
        case $pg_state in
            ok)
                if [ "$pg_sent" -eq 0 ]; then cl_line OK 'It answers a ping.'
                elif [ "$pg_got" -ge "$pg_sent" ]; then cl_line OK "$pg_got of $pg_sent pings were answered$text."
                else cl_line WARN "Only $pg_got of $pg_sent pings came back$text. The connection loses some of what is sent."; fi
                ;;
            none)
                if [ "$alive" = 1 ] || [ "$on" = 1 ]; then item='INFO'; else item='WARN'; fi
                cl_line "$item" "0 of $pg_sent pings were answered. Many computers never answer a ping (Windows does not, unless its firewall allows it), so that alone does not prove that it is off."
                ;;
            missing) cl_line '??' 'Not tested: this computer has no ping command.' ;;
            skipped) ;;
            *) cl_line '??' 'The ping could not be sent from this computer.' ;;
        esac
        case $near in
            there) cl_line OK "A computer with the address $addr is switched on in this network: within the last minute it answered the question \"who has this address?\". Every computer answers that one, also when its firewall throws pings away." ;;
            gone) cl_line FAIL "Nobody in this network answered the question \"who has the address $addr?\". A computer that is switched on and connected to this network answers it." ;;
        esac

        if [ -n "$port" ] && [ "$route" != 'none' ]; then
            cl_head "Port $port$pname"
            case $pstate in
                open) cl_line OK "Open: a program on $addr takes connections on this port." ;;
                refused)
                    if [ "$unsure" = 0 ]; then cl_line FAIL 'Refused: the computer answers, but nothing listens on that port.'
                    else cl_line FAIL 'Refused: a "no" came back at once. Either the computer answers and nothing listens on that port, or a firewall or a gateway on the way says no in its place.'; fi
                    ;;
                silent | nohost)
                    # the less is left open, the shorter the sentence
                    if [ "$pg_state" = 'ok' ] || [ "$on" = 1 ]; then
                        if [ "$pstate" = 'silent' ]; then cl_line FAIL 'No answer within 3 seconds: a firewall drops it.'
                        else cl_line FAIL 'No answer from the port: a firewall refuses the connection at once.'; fi
                    elif [ "$near" = 'gone' ]; then cl_line FAIL 'No answer: the computer is off or the address is wrong.'
                    elif [ "$pstate" = 'silent' ]; then cl_line FAIL 'No answer within 3 seconds: a firewall drops it, or the computer is off or the address is wrong.'
                    else cl_line FAIL 'No answer: the network says that the computer cannot be reached. It is off or the address is wrong, or a firewall says no.'; fi
                    ;;
                noway) cl_line FAIL 'Not possible: this computer has no way to that address.' ;;
                *) cl_line FAIL "The connection failed at once${why:+ (the system says: $why)}." ;;
            esac
        fi

        if [ "$traced" = 1 ]; then
            cl_head "The way to $addr, stop by stop"
            if [ "${#T_WAY[@]}" -eq 0 ]; then
                cl_line '??' 'The way could not be followed: the test for it gave no result.'
            else
                for item in "${T_WAY[@]}"; do cl_row "$item"; done
                case $T_WAY_END in
                    reached) cl_line '' 'The way reaches the computer itself (the last line says "reached"), so the network leads there.' ;;
                    answered) cl_line '' "The last line shows $addr itself, so the way reaches the computer. The mark !H means: it refused this test. A firewall on that computer says no." ;;
                    other) cl_line '' "The last line says \"reached\", but it shows ${T_WAY_LAST:-another address}, not $addr. Either that stop answered in place of the computer (a firewall or a gateway can do that), or it is the computer itself, answering from another address of its own." ;;
                    nobody) cl_line '' "That line is this computer itself ($src). The mark !H means: it asked in its own network who has the address $addr, and nobody answered." ;;
                    nohost) cl_line '' "The mark !H means: the stop ${T_WAY_LAST:-in that line} says that $addr cannot be reached. The way works up to that stop. Either it is the last one before the computer and nothing answers at that address, or a firewall at that stop refuses this." ;;
                    nonet) cl_line '' "The mark !N means: the stop ${T_WAY_LAST:-in that line} says that it knows no way to the network of $addr. Either the address is wrong, or that stop has to be told the way." ;;
                    denied) cl_line '' "The mark !A means: the stop ${T_WAY_LAST:-in that line} says that this is not allowed. A firewall there refuses it." ;;
                    *)
                        if [ "$route" = 'direct' ]; then
                            text="$addr is in the same network as this computer, so there are no stops in between: \"no reply\" means that the computer itself did not answer this test either."
                        else
                            text='Each line is one stop on the way; "no reply" is a stop that did not say who it is.'
                            if [ -n "$T_WAY_LAST" ]; then text+=" The way works up to $T_WAY_LAST, the last stop that answered. It does not have to break right behind it: many gateways hide the stops that follow."
                            else text+=' Here no stop said who it is.'; fi
                        fi
                        if [ "$alive" = 1 ]; then text+=' That is no problem here: the computer itself did answer (see above), so the way to it is in order.'; fi
                        cl_line '' "$text"
                        ;;
                esac
            fi
        fi
    fi

    cl_head 'What this means'
    if [ -z "$addr" ]; then
        if [[ $host != *.* ]]; then
            text="A short name like $host only works when this computer adds the right domain to it"
            if [ -n "$T_DOMAIN" ]; then text+=" (it adds: $T_DOMAIN)."; else text+=' (it adds none).'; fi
            cl_line '' "$text Try the full name, like $host.corp.lab, or the address. If the full name is not found either, the DNS server that was asked does not know that computer."
        else
            cl_line '' 'Check the spelling, or try the address. If the name is right, the DNS server that was asked does not know that computer: in a Windows domain the DNS server of this computer should be a domain controller (Network shows and changes it).'
        fi
    elif [ "$pstate" = 'open' ]; then
        cl_line '' 'The connection works. If a program still cannot connect, the cause is in that program or in the sign-in (name, password, rights), not in the network.'
    elif [ "$pstate" = 'refused' ]; then
        cl_nettest_port_hint "$port"
        if [ "$unsure" = 0 ]; then cl_line '' "The network is in order: the computer is switched on and can be reached. But no program there takes connections on port $port. $CL_OUT"
        else cl_line '' "Something said no at once, but no ping came back, so it is not sure who said it. If it was the computer itself: the network is in order, and no program there takes connections on port $port. $CL_OUT If it was a firewall or a gateway on the way: the connection has to be allowed there."; fi
    elif [ "$route" = 'none' ] || [ "$pstate" = 'noway' ]; then
        cl_line '' "This computer only reaches its own network, and $addr is not in it. Either the address is wrong, or this computer needs a gateway (Network). The main page shows its adapters and its gateway."
    elif [ "$near" = 'gone' ]; then
        text="Either that computer is switched off, or it is connected to another network than this computer, or $addr is not its address."
        [ "$addr" != "$host" ] && text+=" (The address came from looking up the name $host; an old entry for that name gives a wrong address.)"
        cl_line '' "$text On VMs: look in the settings of both VMs whether their adapters are connected to the same network."
    elif [ "$near" = 'there' ]; then
        if [ -n "$port" ]; then cl_line '' "The network is in order: the computer is switched on and connected. Its own firewall (Windows Firewall, or ufw on Linux) throws away the ping and what is sent to port $port. Open that port there."
        else cl_line '' 'The network is in order: the computer is switched on and connected. It just does not answer pings, like many computers. To see whether a service on it can be reached, press T again and give the port, like 3389 for a Windows computer or 22 for a Linux one.'; fi
    elif [ -n "$port" ] && [ "$pg_state" = 'ok' ]; then
        # in this computer's own network nothing is in between
        text=', or a firewall on the way,'
        case $route in direct | self) text='' ;; esac
        cl_line '' "The network is in order up to that computer. Its own firewall (Windows Firewall, or ufw on Linux)$text does not let port $port through. Open that port there."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'nohost' ]; then
        cl_line '' "The way works up to a stop${T_WAY_LAST:+ ($T_WAY_LAST)} that says that $addr cannot be reached. So the computer is switched off or not connected, or the address is wrong, or a firewall at that stop does not let this computer through."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'other' ]; then
        text="its own firewall does not let port $port through"
        [ -z "$port" ] && text='it just does not answer pings'
        cl_line '' "The answer to the test of the way came from ${T_WAY_LAST:-another address}, not from $addr. If that is a firewall or a gateway, it refuses at least a part of what this computer sends to $addr, and whoever looks after it has to allow the connection. If it is another address of the computer itself, that computer is switched on and $text."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'nonet' ]; then
        cl_line '' "A stop on the way${T_WAY_LAST:+ ($T_WAY_LAST)} knows no way to the network of $addr. Either the address is wrong, or the way to that network has to be set on that stop."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'denied' ]; then
        cl_line '' "A firewall on the way${T_WAY_LAST:+ ($T_WAY_LAST)} refuses this: it does not let this computer through to $addr. Whoever looks after that firewall has to allow it."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'nobody' ]; then
        cl_line '' "Nobody in the network of this computer has the address $addr. Either that computer is switched off, or it is connected to another network than this computer, or the address is wrong."
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'answered' ]; then
        if [ -n "$port" ]; then cl_line '' "The computer is there: it answered the test of the way itself, with a \"no\". So a firewall on that computer refuses what this computer sends to it (Linux of the Red Hat family does that with its firewall, firewalld). Open port $port there."
        else cl_line '' 'The computer is there: it answered the test of the way itself, with a "no". So a firewall on that computer refuses a part of what this computer sends to it. To see whether a service on it can be reached, press T again and give the port, like 3389 for a Windows computer or 22 for a Linux one.'; fi
    elif [ "$traced" = 1 ] && [ "$T_WAY_END" = 'reached' ]; then
        if [ -n "$port" ]; then cl_line '' "The computer is there: the way reaches it. But it answers neither a ping nor port $port, so its own firewall (Windows Firewall, or ufw on Linux) throws both away. Open that port there."
        else cl_line '' 'The computer is there: the way reaches it. It just does not answer pings, like many computers. To see whether a service on it can be reached, press T again and give the port, like 3389 for a Windows computer or 22 for a Linux one.'; fi
    elif [ -n "$port" ] || [ "$pg_state" = 'none' ]; then
        text="Either $addr is switched off, or the address is wrong, or a firewall drops everything."
        case $route in
            direct) text+=" It should be in the same network as this computer${dev:+ (adapter $dev)}: check the address, and on VMs whether both are connected to the same network." ;;
            gateway) text+=" The way there goes through the gateway $via, so that gateway has to know the other network and let this through." ;;
        esac
        if [ -z "$port" ]; then text+=' Many computers do not answer pings, so test a port too: press T again and give one, like 3389 for a Windows computer or 22 for a Linux one.'; fi
        cl_line '' "$text"
    elif [ "$pg_state" = 'ok' ]; then
        cl_line '' 'The computer is there. To see whether a service on it can be reached (Remote Desktop, shared folders, SSH), press T again and give the port.'
    else
        cl_line '' 'Without a ping the toolbox cannot tell whether the computer is there. Press T again and give a port, like 3389 for a Windows computer or 22 for a Linux one.'
    fi
    cl_page_show 'Up/Down scroll   Esc back'
    return 0
}

cl_job_nettest() {
    # The five checks run once when the page opens and again only with R: T comes back to the same results.
    cl_nettest_read
    while :; do
        cl_nettest_page
        cl_page_show 'T test one computer   R run the checks again   Esc back' 'TR'
        case $CL_KEY in
            T) cl_nettest_one ;;
            R) cl_nettest_read ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 50-ssh.sh - Remote sign-in (SSH): the checker with a force step. One page says whether
# SSH is ready on this computer for the person who started the toolbox: the service, the
# port, the firewall, the settings as they count for this person, the account, its keys.
#   F force it on (one list, one question, then every repair)   P password sign-in on/off
#   R restart   T try my password   W wait for a connection   U put back what this page changed
#
# Never done here, also not by F: a change of the line for root (PermitRootLogin; where it already says
# "yes", the question of F and P says what that means), empty passwords, StrictModes off, a firewall /
# AppArmor / SELinux switched off, another port, weaker encryption, a password set without asking.
#
# A row that could not be read is [ ?? ] and is never counted as "fine".
# ======================================================================================

# Empty in real use. The tests set it to a folder with made-up /etc, /home, /proc and /run files.
S_ROOT=''
S_DROPIN='/etc/ssh/sshd_config.d/00-cyberlab.conf'
S_TAGS='ssh ufw sshufw sshsvc sshacct sshperm sshfwd sshfile'
S_MARK='CYBERLAB-SIGNED-IN'
S_SSHD=''
S_UNIT=''
S_SOCKET=''
S_MODE='service'
S_VERSION=''
S_HK_GOOD=0
S_HK_BAD=()
S_CONF_OK=0
S_CONF_ERR=''
S_CFG_READ=0
S_CFG_WHY=''
S_ADDRRULE=0
declare -A S_CFG=()
S_PORTS=()
S_LISTEN=0
S_LISTEN_READ=0
S_LADDRS=()
S_SCOPE='none'
S_HOLDER=''
S_HOLD_PID=''
S_HOLD_UNIT=''
S_SOCK_PORTS=''
S_ADDR=''
S_ADDRS4=()
S_OWN=()
S_PROBE='none'
S_PROBE_SAID=''
S_PROBE_AT=-1000
S_PROBE_FOR=''
S_METHODS=''
S_FW='unread'
S_FW_OPEN=1
S_FW_NOTE=''
S_FW_FIRST=0
S_FW_RULE=''
S_FW_ZONES=''
S_FW_UNREAD=0
S_HOLDS=()
S_INCLUDE=0
S_INSSH=0
S_PEER=''
S_SESS_PORT=''
S_L_FILE=()
S_L_NO=()
S_L_MATCH=()
S_L_KEY=()
S_L_VAL=()
S_SET_FILE=''
S_SET_NO=''
S_SET_VAL=''
S_SET_MATCH=''
S_HIT=''
S_P_UID=''
S_P_HOME=''
S_P_SHELL=''
S_P_KIND=''
S_P_EXPIRE=''
S_P_LASTCHG=''
S_P_KEYS=0
S_P_KEYWAY=0
S_P_PWWAY=2
S_P_KBD=0
S_P_CANPW=0
S_P_BAD=()
S_P_LINKS=()
S_P_PGROUP=''
S_DENY_KEY=()
S_DENY_FILE=()
S_DENY_NO=()
S_DENY_TOKEN=()
S_ROW_SEC=()
S_ROW_TAG=()
S_ROW_TEXT=()
S_PROBLEMS=()
S_FIXES=()
S_MANUAL=0
S_UNREAD=0
S_SAY_WHEN=''
S_SAY_PID=''
S_SAY_ADDR=''
S_SAY_TEXT=''
S_SAY_RANK=0
S_DONE=()
S_FAILED=()

# ---- small helpers --------------------------------------------------------------------

cl_ssh_row() {
    # cl_ssh_row SECTION TAG TEXT - one line of the page. SECTION: c (this computer) or y (you)
    S_ROW_SEC+=("$1"); S_ROW_TAG+=("$2"); S_ROW_TEXT+=("$3")
}

cl_ssh_fail() {
    # cl_ssh_fail SECTION TEXT [FIX] - something that stands in the way. With FIX (a step of F) the row says that F
    # repairs it; without, the text itself must say what a person can do.
    local text=$2 fix=${3:-}
    # starting the service is no repair while its settings have a mistake or could not be checked: F would refuse
    case $fix in
        start | restart)
            if [ "$S_CONF_OK" != 1 ]; then
                fix=''
                text+=' The toolbox does not start the service while its settings have a mistake or could not be checked: see the line about the settings.'
            fi
            ;;
    esac
    S_PROBLEMS+=("$text")
    if [ -n "$fix" ]; then
        S_FIXES+=("$fix")
        if [ "$fix" = 'askpw' ]; then text+=' F asks you for a password to set.'; else text+=' F repairs this.'; fi
    else
        S_MANUAL=$((S_MANUAL + 1))
    fi
    cl_ssh_row "$1" FAIL "$text"
}

cl_ssh_unread() {
    # cl_ssh_unread SECTION TEXT - something the toolbox could not find out
    S_UNREAD=$((S_UNREAD + 1))
    cl_ssh_row "$1" '??' "$2"
}

cl_ssh_has_fix() {
    [[ " ${S_FIXES[*]-} " == *" $1 "* ]]
}

cl_ssh_word_in() {
    # cl_ssh_word_in WORD LIST - 0 when WORD is one of the space-separated words of LIST (no patterns)
    local word
    local -a words=()
    read -ra words <<<"$2"
    for word in ${words[@]+"${words[@]}"}; do [ "$word" = "$1" ] && return 0; done
    return 1
}

cl_ssh_list_hit() {
    # cl_ssh_list_hit NAME LIST - is NAME on a list of the SSH settings (AllowUsers, DenyGroups ...)? The entries may
    # be patterns (* and ?). -> 0 yes (S_HIT = the entry), 1 no, 2 cannot tell (an entry that depends on the address
    # a person comes from, or one that starts with !)
    local name=$1 entry pat rc=1
    local -a entries=()
    S_HIT=''
    read -ra entries <<<"$2"
    for entry in ${entries[@]+"${entries[@]}"}; do
        case $entry in
            '!'*) rc=2 ;;
            *@*)
                pat=${entry%%@*}
                pat=${pat//\[/\\[}
                # shellcheck disable=SC2053
                if [[ $name == $pat ]]; then rc=2; [ -n "$S_HIT" ] || S_HIT=$entry; fi
                ;;
            *)
                pat=${entry//\[/\\[}
                # shellcheck disable=SC2053
                if [[ $name == $pat ]]; then S_HIT=$entry; return 0; fi
                ;;
        esac
    done
    return "$rc"
}

cl_ssh_private() {
    # 0 when ADDRESS belongs to a private network (a lab, an office), not to the public internet
    case $1 in
        10.* | 192.168.* | 169.254.* | 127.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | 100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*) return 0 ;;
        [fF][cdCD]*:* | [fF][eE][89abAB]*:* | ::1) return 0 ;;
    esac
    return 1
}

cl_ssh_own() {
    # 0 when ADDRESS is this computer itself
    local own
    case $1 in 127.* | ::1 | '') return 0 ;; esac
    for own in ${S_OWN[@]+"${S_OWN[@]}"}; do [ "$own" = "$1" ] && return 0; done
    return 1
}

cl_ssh_date() {
    # cl_ssh_date DAYS -> CL_OUT, the day with that number (days since 1 Jan 1970) as 2026-12-28
    CL_OUT=''
    [[ ${1:-} =~ ^[0-9]{1,6}$ ]] || return 1
    printf -v CL_OUT '%(%Y-%m-%d)T' $((10#$1 * 86400 + 43200))
}

cl_ssh_ways() {
    # cl_ssh_ways "publickey password" -> CL_OUT "a key, a password"
    local way text=''
    for way in $1; do
        case $way in
            publickey) way='a key' ;;
            password) way='a password' ;;
            keyboard-interactive) way='a password typed at a question' ;;
            gssapi-with-mic | gssapi-keyex) way='a Windows domain ticket' ;;
            hostbased) way='a trusted computer' ;;
        esac
        text+="${text:+, }$way"
    done
    CL_OUT=${text:-none}
}

# ---- reading: the settings files -------------------------------------------------------------

cl_ssh_scan() {
    # cl_ssh_scan FILE DEPTH MATCH - the lines of a settings file in the order the service reads them, into
    # S_L_FILE, S_L_NO, S_L_KEY (small letters), S_L_VAL and S_L_MATCH (the Match line a setting stands under, ''
    # when it counts for everybody). Include lines are followed.
    local file=$1 depth=$2 match=$3 line no=0 key val pat found
    local LC_ALL=C
    local -a pats=()
    [ -r "$S_ROOT$file" ] && [ -f "$S_ROOT$file" ] && [ "$depth" -le 4 ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        no=$((no + 1))
        line=${line%$'\r'}
        cl_trim "$line"
        line=$CL_OUT
        case $line in '' | '#'*) continue ;; esac
        key=${line%%[[:space:]=]*}
        val=${line#"$key"}
        val=${val#"${val%%[![:space:]=]*}"}
        # a remark at the end of the line (from the first " #" on) is not part of the value
        if [[ $val == *[[:space:]]'#'* ]]; then val=${val%%[[:space:]]'#'*}; val=${val%"${val##*[![:space:]]}"}; fi
        key=${key,,}
        if [ "$key" = 'match' ]; then
            match=$val
            [ "${val,,}" = 'all' ] && match=''
            continue
        fi
        S_L_FILE+=("$file"); S_L_NO+=("$no"); S_L_KEY+=("$key"); S_L_VAL+=("$val"); S_L_MATCH+=("$match")
        if [ "$key" = 'include' ]; then
            read -ra pats <<<"$val"
            for pat in ${pats[@]+"${pats[@]}"}; do
                [[ $pat == /* ]] || pat="/etc/ssh/$pat"
                while IFS= read -r found; do
                    [ -n "$found" ] && cl_ssh_scan "${found#"$S_ROOT"}" $((depth + 1)) "$match"
                done < <(compgen -G "$S_ROOT$pat" | LC_ALL=C sort)
            done
        fi
    done <"$S_ROOT$file"
    return 0
}

cl_ssh_setter() {
    # cl_ssh_setter KEYWORD - which line decides a setting? -> S_SET_FILE, S_SET_NO, S_SET_VAL: the first line that
    # sets it for everybody ('' when no file sets it), S_SET_MATCH: "FILE line N" of a rule for certain people or
    # addresses (a Match block) that sets it too.
    local i
    S_SET_FILE=''; S_SET_NO=''; S_SET_VAL=''; S_SET_MATCH=''
    for i in "${!S_L_KEY[@]}"; do
        [ "${S_L_KEY[i]}" = "$1" ] || continue
        if [ -z "${S_L_MATCH[i]}" ]; then
            if [ -z "$S_SET_FILE" ]; then S_SET_FILE=${S_L_FILE[i]}; S_SET_NO=${S_L_NO[i]}; S_SET_VAL=${S_L_VAL[i]}; fi
        elif [ -z "$S_SET_MATCH" ]; then
            S_SET_MATCH="${S_L_FILE[i]} line ${S_L_NO[i]}, for \"Match ${S_L_MATCH[i]}\""
        fi
    done
}

cl_ssh_can_set() {
    # cl_ssh_can_set KEYWORD WANTED - would a line in the toolbox's own settings file decide this setting? The first
    # line the service reads wins, and a rule for certain people (Match) wins over all of them.
    # -> 0 yes; 1 no (CL_OUT names the line that wins)
    local key=$1 want=$2 i inc=-1 file
    # file names are compared byte by byte, as the service sorts them
    local LC_ALL=C
    CL_OUT=''
    [ "$S_INCLUDE" = 1 ] && [ "$S_CONF_OK" = 1 ] || { CL_OUT='the toolbox has no safe place for a line of its own here'; return 1; }
    for i in "${!S_L_KEY[@]}"; do
        if [ "$inc" -lt 0 ] && [ "${S_L_KEY[i]}" = 'include' ] && [ -z "${S_L_MATCH[i]}" ] && [[ ${S_L_VAL[i]} == *sshd_config.d/\*.conf* ]]; then inc=$i; fi
        [ "${S_L_KEY[i]}" = "$key" ] && [ -z "${S_L_MATCH[i]}" ] || continue
        file=${S_L_FILE[i]}
        if [ "$file" = "$S_DROPIN" ]; then
            # the toolbox's file is the first one already: when the service still says something else, a Match rule decides
            if [ "${S_L_VAL[i],,}" = "$want" ]; then
                cl_ssh_setter "$key"
                CL_OUT="a rule for certain people or addresses decides (${S_SET_MATCH:-a part of the settings that begins with the word Match}), and the toolbox does not change such rules"
                return 1
            fi
            return 0
        fi
        if [ "$inc" -lt 0 ] || { [[ $file == /etc/ssh/sshd_config.d/* ]] && [[ ${file##*/} < ${S_DROPIN##*/} ]]; }; then
            CL_OUT="the line \"${S_L_VAL[i]}\" in $file (line ${S_L_NO[i]}) is read before the toolbox's own file and wins"
            return 1
        fi
        return 0
    done
    return 0
}

cl_ssh_conf_test() {
    # Are the settings files free of mistakes? -> 0 yes; 1 no (CL_OUT = what the service says); 2 no answer
    local out rc
    CL_OUT=''
    [ -n "$S_SSHD" ] || return 2
    out=$(LC_ALL=C timeout 10 "$S_SSHD" -t 2>&1 </dev/null)
    rc=$?
    [ "$rc" -eq 0 ] && return 0
    case $rc in 124 | 126 | 127 | 137) return 2 ;; esac
    case $out in
        # no folder for the running service yet, or no keys: not a mistake in the files (the keys have a row of their own)
        *'Missing privilege separation directory'* | *'no hostkeys available'*) return 0 ;;
    esac
    cl_clean "$(printf '%s' "$out" | head -n 3 | tr '\n' ' ')"
    return 1
}

# ---- reading: the service ---------------------------------------------------------------------

cl_ssh_read_session() {
    # Does the toolbox itself run inside an SSH session? -> S_INSSH, S_PEER (the address the person comes from),
    # S_SESS_PORT (the port of this computer the session came in on). sudo drops $SSH_CONNECTION, so the parents
    # of this process are looked at first.
    local pid=$$ line comm rest state ppid n=0 found='' sid out
    S_INSSH=0; S_PEER=''; S_SESS_PORT=''
    while [ "$pid" -gt 1 ] && [ "$n" -lt 40 ]; do
        line=''
        { IFS= read -r line <"/proc/$pid/stat"; } 2>/dev/null || break
        comm=${line#*\(}
        comm=${comm%\)*}
        rest=${line##*\) }
        case $comm in sshd | sshd-session) found=$pid; break ;; esac
        read -r state ppid rest <<<"$rest"
        [[ $ppid =~ ^[0-9]+$ ]] || break
        pid=$ppid
        n=$((n + 1))
    done
    if [ -n "$found" ]; then
        S_INSSH=1
        line=$(LC_ALL=C timeout 5 ss -H -tnp state established 2>/dev/null </dev/null | grep -m 1 "pid=$found,")
        if [ -n "$line" ]; then
            read -r state ppid comm rest <<<"$line"
            S_SESS_PORT=${comm##*:}
            S_PEER=${rest%% *}
            S_PEER=${S_PEER%:*}
        fi
    elif [ -n "${SSH_CONNECTION:-}" ]; then
        S_INSSH=1
        read -r S_PEER rest state S_SESS_PORT <<<"$SSH_CONNECTION"
    else
        sid=''
        { IFS= read -r sid </proc/self/sessionid; } 2>/dev/null
        if [[ $sid =~ ^[0-9]{1,9}$ ]] && cl_read -t 5 loginctl show-session "$sid" -p Remote -p RemoteHost -p Service; then
            out=$CL_OUT
            if [[ $out == *'Service=sshd'* ]] && [[ $out == *'Remote=yes'* ]]; then
                S_INSSH=1
                S_PEER=$(printf '%s\n' "$out" | sed -n 's/^RemoteHost=//p' | head -n 1)
            fi
        fi
    fi
    S_PEER=${S_PEER#[}
    S_PEER=${S_PEER%]}
    S_PEER=${S_PEER#::ffff:}
    [[ $S_PEER =~ ^[0-9A-Fa-f:.]+$ ]] || S_PEER=''
    [[ $S_SESS_PORT =~ ^[0-9]+$ ]] || S_SESS_PORT=''
    return 0
}

cl_ssh_read_own() {
    # The addresses of this computer -> S_OWN (all), S_ADDRS4 ("adapter address" of every IPv4 address others can reach)
    local n dev fam addr rest
    S_OWN=(); S_ADDRS4=()
    while read -r n dev fam addr rest; do
        case $fam in inet | inet6) ;; *) continue ;; esac
        addr=${addr%/*}
        [ -n "$addr" ] || continue
        S_OWN+=("$addr")
        if [ "$fam" = 'inet' ] && [[ $rest == *'scope global'* ]]; then S_ADDRS4+=("$dev $addr"); fi
    done < <(LC_ALL=C timeout 5 ip -o addr show 2>/dev/null </dev/null)
    return 0
}

cl_ssh_read_cfg() {
    # The settings as the service really uses them for the person who started the toolbox -> S_CFG (names in small
    # letters, whatever the service prints), S_CFG_READ, S_PORTS
    local out key value port from
    S_CFG=(); S_CFG_READ=0; S_PORTS=()
    # the service's own folder is missing while a service that is started at the first connection has not run yet;
    # without it the program refuses to print its settings. This empty folder (the service makes the same one
    # when it starts, and the system clears it at the next start) is the ONE thing a reading creates.
    if [ -z "$S_ROOT" ] && [ ! -d /run/sshd ] && [ "$(id -u 2>/dev/null)" = 0 ]; then cl_run mkdir -p -m 0755 /run/sshd; fi
    from=${S_PEER:-}
    if [ -z "$from" ] && [ "${#S_ADDRS4[@]}" -gt 0 ]; then from=${S_ADDRS4[0]#* }; fi
    out=$(LC_ALL=C timeout 10 "$S_SSHD" -T -C "user=$CL_PERSON,host=${from:-localhost},addr=${from:-127.0.0.1}" 2>/dev/null </dev/null) || out=''
    S_CFG_WHY=''
    if [ -z "$out" ]; then
        # why it printed nothing (asked once more, for the message only)
        case $(LC_ALL=C timeout 10 "$S_SSHD" -T -C "user=$CL_PERSON,host=${from:-localhost},addr=${from:-127.0.0.1}" 2>&1 >/dev/null </dev/null) in
            *'Missing privilege separation directory'*) S_CFG_WHY='rundir' ;;
        esac
    fi
    while IFS=' ' read -r key value; do
        [ -n "$key" ] || continue
        key=${key,,}
        [[ $key =~ ^[a-z0-9]+$ ]] || continue
        if [ -n "${S_CFG[$key]:-}" ]; then S_CFG[$key]+=" $value"; else S_CFG[$key]=$value; fi
    done <<<"$out"
    if [ -n "${S_CFG[port]:-}" ]; then S_CFG_READ=1; fi
    for port in ${S_CFG[port]:-22}; do
        if cl_is_port "$port"; then S_PORTS+=("$port"); fi
    done
    [ "${#S_PORTS[@]}" -eq 0 ] && S_PORTS=(22)
    return 0
}

cl_ssh_read_hostkeys() {
    # The keys that identify this computer: is at least one of them usable? -> S_HK_GOOD, S_HK_BAD (files that are
    # there but cannot be used)
    local file
    local -a files=()
    S_HK_GOOD=0; S_HK_BAD=()
    if [ -n "${S_CFG[hostkey]:-}" ]; then read -ra files <<<"${S_CFG[hostkey]}"
    else
        while IFS= read -r file; do [ -n "$file" ] && files+=("${file#"$S_ROOT"}"); done < <(compgen -G "$S_ROOT/etc/ssh/ssh_host_*_key")
    fi
    for file in ${files[@]+"${files[@]}"}; do
        [ -f "$S_ROOT$file" ] || continue
        if ! cl_have ssh-keygen; then
            [ -s "$S_ROOT$file" ] && S_HK_GOOD=$((S_HK_GOOD + 1))
        elif LC_ALL=C timeout 5 ssh-keygen -y -f "$S_ROOT$file" >/dev/null 2>&1 </dev/null; then S_HK_GOOD=$((S_HK_GOOD + 1))
        else S_HK_BAD+=("$file"); fi
    done
    if [ "$S_HK_GOOD" -eq 0 ]; then
        if [ "${#S_HK_BAD[@]}" -gt 0 ]; then
            cl_ssh_fail c "This computer has no usable SSH keys of its own (host keys), so the service cannot start. These key files are there but cannot be used (damaged, or open to other people): ${S_HK_BAD[*]}." hostkeys
        else
            cl_ssh_fail c 'This computer has no SSH keys of its own (host keys), so the service cannot start.' hostkeys
        fi
    elif [ "${#S_HK_BAD[@]}" -gt 0 ]; then
        cl_ssh_row c WARN "$S_HK_GOOD of this computer's own SSH keys can be used. Not usable (damaged, or open to other people): ${S_HK_BAD[*]}. The service works with the others."
    else
        cl_ssh_row c OK "This computer has its own SSH keys ($S_HK_GOOD)."
    fi
    return 0
}

cl_ssh_read_unit() {
    # Does the service start by itself, and how is it started?
    local out accept port hit
    S_SOCK_PORTS=''
    if [ -z "$S_UNIT" ]; then
        cl_ssh_fail c 'The SSH program is there, but the system has no service for it (no ssh.service), so nothing starts it. The toolbox cannot repair that: install the package openssh-server again.'
        return 0
    fi
    # masked = somebody forbade the unit to start. A masked socket unit on a computer that runs SSH as a plain service
    # is a choice, not a fault.
    if cl_unit_masked "$S_UNIT" || { [ "$S_MODE" = 'socket' ] && cl_unit_masked "$S_SOCKET"; }; then
        cl_ssh_fail c 'The SSH service is masked: somebody forbade it to start, so it does not start with the computer either.' unmask
    fi
    if [ "$S_MODE" = 'socket' ]; then
        if cl_ssh_has_fix unmask; then :
        elif ! cl_unit_enabled "$S_SOCKET"; then cl_ssh_fail c 'SSH does not start by itself with the computer.' enable
        else cl_ssh_row c OK "It starts by itself with the computer: the system listens on the port and starts the service at the first connection ($S_SOCKET)."; fi
        # with a socket unit the port is set there, not by the service
        if cl_read -t 5 systemctl show -p Listen --value "$S_SOCKET"; then
            out=$CL_OUT
            while [[ $out =~ :([0-9]{1,5})\ \(Stream\) ]]; do
                S_SOCK_PORTS+="${S_SOCK_PORTS:+ }${BASH_REMATCH[1]}"
                out=${out#*"${BASH_REMATCH[0]}"}
            done
        fi
        if [ -n "$S_SOCK_PORTS" ] && [ "$S_CFG_READ" = 1 ]; then
            hit=0
            for port in $S_SOCK_PORTS; do [ "$port" = "${S_PORTS[0]}" ] && hit=1; done
            if [ "$hit" = 0 ]; then
                # the port that counts is the one the system listens on. Making the new port count would change the
                # port people connect to, and the toolbox never does that.
                cl_ssh_row c WARN "The settings files say port ${S_PORTS[0]}, but SSH still answers on port ${S_SOCK_PORTS%% *}: on this computer the system itself holds the port ($S_SOCKET), and it has not read the settings again. The page works with port ${S_SOCK_PORTS%% *}. The toolbox never changes the port; the new one counts after: sudo systemctl daemon-reload; sudo systemctl restart $S_SOCKET"
                S_PORTS=("${S_SOCK_PORTS%% *}")
            fi
        fi
    else
        if cl_ssh_has_fix unmask; then :
        elif ! cl_unit_enabled "$S_UNIT"; then cl_ssh_fail c 'SSH does not start by itself with the computer.' enable
        else cl_ssh_row c OK 'It starts by itself with the computer.'; fi
    fi
    return 0
}

cl_ssh_holder_unit() {
    # cl_ssh_holder_unit PID -> CL_OUT, the service that program belongs to ('' when it is not run as a service)
    local line unit=''
    CL_OUT=''
    [[ $1 =~ ^[0-9]+$ ]] || return 1
    while IFS= read -r line; do
        [[ $line == *system.slice/* ]] || continue
        line=${line#*system.slice/}
        unit=${line%%/*}
        [[ $unit == *.service ]] && break
        unit=''
    done 2>/dev/null <"$S_ROOT/proc/$1/cgroup"
    [[ $unit =~ ^[A-Za-z0-9@:._\\-]+\.service$ ]] || return 1
    CL_OUT=$unit
    return 0
}

cl_ssh_read_listen() {
    # Who listens on the SSH port, and on which addresses? -> S_LISTEN, S_LISTEN_READ, S_LADDRS, S_SCOPE,
    # S_HOLDER / S_HOLD_PID / S_HOLD_UNIT (another program that has the port)
    local port=${S_PORTS[0]} out line laddr addr rest names pids kind any=0 self=0 one='' who i holdpids=''
    S_LISTEN=0; S_LISTEN_READ=0; S_LADDRS=(); S_SCOPE='none'; S_HOLDER=''; S_HOLD_PID=''; S_HOLD_UNIT=''
    cl_have ss || return 0
    out=$(LC_ALL=C timeout 10 ss -H -ltnp 2>/dev/null </dev/null) || return 0
    S_LISTEN_READ=1
    while IFS= read -r line; do
        read -r kind rest rest laddr rest <<<"$line"
        [ "${laddr##*:}" = "$port" ] || continue
        addr=${laddr%:*}
        names=''; pids=''
        rest=$line
        while [[ $rest =~ \"([^\"]+)\",pid=([0-9]+) ]]; do
            names+=" ${BASH_REMATCH[1]}"
            pids+=" ${BASH_REMATCH[2]}"
            rest=${rest#*"${BASH_REMATCH[0]}"}
        done
        kind='other'
        case " $names " in
            '  ') kind='ssh' ;;
            *' sshd '*) kind='ssh' ;;
            *' systemd '*) if [ "$S_MODE" = 'socket' ] && cl_unit_active "$S_SOCKET"; then kind='ssh'; fi ;;
        esac
        if [ "$kind" = 'ssh' ]; then
            S_LISTEN=1
            S_LADDRS+=("$addr")
        elif [ -z "$S_HOLDER" ]; then
            holdpids=$pids
            S_HOLDER=${names# }
            S_HOLDER=${S_HOLDER%% *}
            S_HOLD_PID=${pids# }
            S_HOLD_PID=${S_HOLD_PID%% *}
        fi
    done <<<"$out"
    for addr in ${S_LADDRS[@]+"${S_LADDRS[@]}"}; do
        addr=${addr%\%*}
        case $addr in
            '0.0.0.0' | '*' | '[::]' | '::') any=1 ;;
            127.* | '[::1]' | '::1') self=1 ;;
            *) one+="${one:+, }$addr" ;;
        esac
    done
    if [ "$any" = 1 ]; then S_SCOPE='any'
    elif [ -n "$one" ]; then S_SCOPE='one'
    elif [ "$self" = 1 ]; then S_SCOPE='self'; fi

    if [ "$S_LISTEN" = 0 ] && [ -n "$S_HOLDER" ]; then
        # another program has the port
        if [ "$S_HOLDER" = 'systemd' ] && cl_read -t 5 systemctl list-sockets --no-legend --no-pager; then
            line=$(printf '%s\n' "$CL_OUT" | grep -E ":$port([[:space:]]|\$)" | grep -o '[A-Za-z0-9@:._-]*\.socket' | head -n 1)
            [ -n "$line" ] && [ "$line" != "$S_SOCKET" ] && S_HOLD_UNIT=$line
        elif cl_ssh_holder_unit "$S_HOLD_PID"; then S_HOLD_UNIT=$CL_OUT; fi
        case $S_HOLD_UNIT in
            ssh.service | sshd.service | ssh.socket | sshd.socket | 'ssh@'* | systemd-* | dbus* | 'user@'* | getty* | init.scope | NetworkManager* | '') i=0 ;;
            *) i=1 ;;
        esac
        # only a service whose own main program has the port: a program that somebody started by hand from inside
        # another service (a remote console, a tools service) must not get that whole service stopped
        if [ "$i" = 1 ] && [[ $S_HOLD_UNIT == *.service ]]; then
            line=''
            if cl_read -t 5 systemctl show -p MainPID --value "$S_HOLD_UNIT"; then line=$CL_OUT; fi
            if ! [[ $line =~ ^[1-9][0-9]*$ ]] || ! cl_ssh_word_in "$line" "$holdpids"; then i=0; S_HOLD_UNIT=''; fi
        fi
        who=''
        if [ -n "$S_HOLD_PID" ] && cl_read -t 3 stat -c %U "$S_ROOT/proc/$S_HOLD_PID"; then who=$CL_OUT; fi
        if [ "$i" = 1 ] && [ "$S_INSSH" = 1 ] && [ "${S_SESS_PORT:-$port}" = "$port" ]; then
            cl_ssh_fail c "Port $port is used by another program ($S_HOLDER, the service $S_HOLD_UNIT), so SSH cannot use it. Your own connection came in on that port, so the toolbox does not stop that service from here: do it from the console of the VM."
        elif [ "$i" = 1 ]; then
            cl_ssh_fail c "Port $port is used by another program ($S_HOLDER, the service $S_HOLD_UNIT), so SSH cannot use it." holder
        else
            cl_ssh_fail c "Port $port is used by another program ($S_HOLDER${S_HOLD_PID:+, process number $S_HOLD_PID}${who:+, started by $who}), so SSH cannot use it. It is not a service the toolbox may stop: end that program yourself, then press F."
        fi
    elif [ "$S_LISTEN" = 0 ] && [ -n "$S_UNIT" ]; then
        cl_ssh_fail c "SSH is not running: nothing listens on port $port." start
    fi
    case $S_SCOPE in
        self)
            cl_ssh_setter listenaddress
            cl_ssh_fail c "The service listens only on this computer itself (${S_LADDRS[*]}), so no other computer can reach it.${S_SET_FILE:+ The line that says so: \"ListenAddress $S_SET_VAL\" in $S_SET_FILE (line $S_SET_NO).} The toolbox does not change that line: take it out (or put # in front), then press R."
            ;;
        one)
            cl_ssh_row c INFO "The service listens only on the address $one of this computer. People must connect to exactly that address."
            ;;
    esac
    return 0
}

cl_ssh_probe() {
    # cl_ssh_probe [fresh] - ONE connection to this computer's own address that needs no password: does the service
    # answer, and which ways to sign in does it offer this person? -> S_PROBE: methods (S_METHODS) | in (let in
    # without anything) | banner (answers; no ssh program to ask more) | refused | silent | closed | other
    # (S_PROBE_SAID) | none (not tried). The service counts test connections like failed tries, so an answer is
    # kept for 20 seconds unless "fresh" is given.
    local port=${S_PORTS[0]:-22} addr=$S_ADDR out rc line
    if [ "${1:-}" != 'fresh' ] && [ "$S_PROBE_FOR" = "$CL_PERSON@$addr:$port" ] && [ $((SECONDS - S_PROBE_AT)) -lt 20 ] && [ "$S_PROBE" != 'none' ]; then return 0; fi
    S_PROBE='none'; S_PROBE_SAID=''; S_METHODS=''
    S_PROBE_FOR="$CL_PERSON@$addr:$port"
    S_PROBE_AT=$SECONDS
    if ! cl_have ssh; then
        out=$(timeout 6 bash -c 'exec 9<>"/dev/tcp/$1/$2" || exit 7; IFS= read -r -t 4 line <&9; printf "%s" "$line"' _ "$addr" "$port" 2>/dev/null)
        rc=$?
        out=${out%$'\r'}
        cl_clean "$out"
        if [[ $CL_OUT == SSH-* ]]; then S_PROBE='banner'; S_PROBE_SAID=$CL_OUT
        elif [ "$rc" -eq 7 ]; then S_PROBE='refused'
        elif [ "$rc" -eq 124 ]; then S_PROBE='silent'
        else S_PROBE='closed'; fi
        return 0
    fi
    out=$(LC_ALL=C timeout 12 ssh -F /dev/null -T -o BatchMode=yes -o PreferredAuthentications=none -o PubkeyAuthentication=no \
        -o IdentityAgent=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o GlobalKnownHostsFile=/dev/null \
        -o UpdateHostKeys=no -o ControlPath=none -o ConnectTimeout=6 -o LogLevel=ERROR -p "$port" -l "$CL_PERSON" -- "$addr" true 2>&1 </dev/null)
    rc=$?
    line=$(printf '%s\n' "$out" | grep -m 1 -E 'Permission denied|Connection refused|timed out|Connection closed|Connection reset|kex_exchange_identification|No route|Not allowed at this time')
    case $line in
        *'Permission denied ('*)
            S_PROBE='methods'
            line=${line##*Permission denied \(}
            line=${line%%\)*}
            S_METHODS=${line//,/ }
            [[ $S_METHODS =~ ^[a-z\ -]+$ ]] || S_METHODS=''
            ;;
        *'Connection refused'*) S_PROBE='refused' ;;
        *'timed out'*) S_PROBE='silent' ;;
        *'Connection closed'* | *'Connection reset'* | *'kex_exchange_identification'* | *'Not allowed at this time'*) S_PROBE='closed' ;;
        *)
            if [ "$rc" -eq 0 ]; then S_PROBE='in'
            elif [ "$rc" -eq 124 ]; then S_PROBE='silent'
            else
                S_PROBE='other'
                cl_clean "$(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"
                S_PROBE_SAID=${CL_OUT:0:200}
            fi
            ;;
    esac
    return 0
}

cl_ssh_read_answer() {
    # The row "does it answer": the probe, in plain words.
    local port=${S_PORTS[0]:-22} where
    S_ADDR='127.0.0.1'
    case $S_SCOPE in
        any | none) [ "${#S_ADDRS4[@]}" -gt 0 ] && S_ADDR=${S_ADDRS4[0]#* } ;;
        one)
            S_ADDR=${S_LADDRS[0]%\%*}
            S_ADDR=${S_ADDR#[}
            S_ADDR=${S_ADDR%]}
            ;;
    esac
    if [ "$S_LISTEN" = 0 ] && [ "$S_LISTEN_READ" = 1 ]; then S_PROBE='none'; return 0; fi
    cl_ssh_probe
    where="tried from this computer itself, address $S_ADDR"
    case $S_PROBE in
        methods)
            cl_ssh_ways "$S_METHODS"
            cl_ssh_row c OK "It answers on port $port ($where) and offers your account these ways to sign in: $CL_OUT."
            ;;
        in) cl_ssh_row c WARN "It answers on port $port ($where) and lets the account $CL_PERSON in WITHOUT a password or a key. That is not safe. The toolbox does not change it: give the account a password (Users and passwords > P)." ;;
        banner) cl_ssh_row c OK "It answers on port $port ($where: $S_PROBE_SAID). Which ways to sign in it offers could not be asked: this computer has no ssh program for that." ;;
        refused)
            if [ "$S_LISTEN_READ" = 1 ]; then cl_ssh_fail c "Something listens on port $port, but a connection to it is refused ($where)." start
            else cl_ssh_fail c "SSH is not running: nothing answers on port $port ($where)." start; fi
            ;;
        closed)
            if [ -n "${S_CFG[persourcepenalties]:-}" ] && [ "${S_CFG[persourcepenalties]}" != 'no' ]; then
                cl_ssh_unread c "The service runs, but it closed the test connection at once ($where). It does that for a short time to an address with several failed tries (its own protection), and the toolbox's own tests count as tries. Wait half a minute and open this page again; R ends such a hold at once."
            else
                cl_ssh_unread c "The service runs, but it closed the test connection at once ($where). Possible causes: too many unfinished connections at the same time, or a rule in /etc/hosts.deny. Wait half a minute and open this page again."
            fi
            ;;
        silent) cl_ssh_unread c "Port $port gave no answer within 6 seconds ($where). The toolbox cannot say why." ;;
        other) cl_ssh_unread c "The test connection to port $port ended in a way the toolbox does not know ($where): $S_PROBE_SAID" ;;
    esac
    return 0
}

# ---- reading: the firewall of this computer -----------------------------------------------------

cl_ssh_read_ufw() {
    # cl_ssh_read_ufw TEXT - what the rules of ufw mean for the SSH port. -> S_FW_OPEN: 1 open for every address, 2 open
    # for some (S_FW_NOTE), 0 closed; S_FW_FIRST=1 when a rule that refuses comes first (S_FW_RULE shows it)
    cl_ufw_read "${S_PORTS[0]:-22}" "$1"
    S_FW_OPEN=$CL_UFW_OPEN; S_FW_NOTE=$CL_UFW_NOTE; S_FW_FIRST=$CL_UFW_TOP; S_FW_RULE=$CL_UFW_RULE
}

cl_ssh_read_firewalld() {
    # firewalld: is the port open in every zone that is in use? -> S_FW_OPEN (1 / 2 / 0), S_FW_ZONES (the zones
    # where it is closed), S_FW_NOTE
    local port=${S_PORTS[0]:-22} zones zone open miss spec closed='' opened='' n=0
    local -a names=() specs=()
    S_FW_OPEN=0; S_FW_NOTE=''; S_FW_ZONES=''; S_FW_UNREAD=0
    zones=$(LC_ALL=C timeout 10 firewall-cmd --get-active-zones 2>/dev/null </dev/null | grep -v '^[[:space:]]' | tr '\n' ' ')
    if [ -z "${zones// /}" ]; then zones=$(LC_ALL=C timeout 10 firewall-cmd --get-default-zone 2>/dev/null </dev/null); fi
    read -ra names <<<"${zones//$'\n'/ }"
    for zone in ${names[@]+"${names[@]}"}; do
        # newer versions print "public (default)": the second word is not a zone
        [[ $zone =~ ^[A-Za-z0-9_-]+$ ]] || continue
        n=$((n + 1))
        open=0; miss=0
        [ "$zone" = 'trusted' ] && open=1
        if cl_read firewall-cmd --zone="$zone" --list-services; then
            if [ "$port" = 22 ] && cl_ssh_word_in ssh "$CL_OUT"; then open=1; fi
        else miss=1; fi
        if cl_read firewall-cmd --zone="$zone" --list-ports; then
            read -ra specs <<<"${CL_OUT//$'\n'/ }"
            for spec in ${specs[@]+"${specs[@]}"}; do cl_port_in "$port" "$spec" && open=1; done
        else miss=1; fi
        if [ "$open" = 1 ]; then opened+="${opened:+ }$zone"
        elif [ "$miss" = 1 ]; then S_FW_UNREAD=1
        else closed+="${closed:+ }$zone"; fi
    done
    # no zone at all, or a zone that did not say what it lets in: not read, and never "closed"
    [ "$n" -eq 0 ] && S_FW_UNREAD=1
    S_FW_ZONES=$closed
    if [ -z "$closed" ] && [ -n "$opened" ]; then S_FW_OPEN=1
    elif [ -n "$opened" ]; then S_FW_OPEN=2; S_FW_NOTE="open in the zone $opened, closed in the zone $closed"; fi
    return 0
}

cl_ssh_read_rules() {
    # Firewall rules that neither ufw nor firewalld made. -> CL_OUT: none | rules | unread, S_FW_NOTE = what was seen
    # (fail2ban and sshguard have rows of their own on the page)
    cl_rules_read
    S_FW_NOTE=$CL_RULES_NOTE
}

cl_ssh_read_firewall() {
    # Does this computer's own firewall let the SSH port in?  S_FW: ufw | firewalld | rules | none | unread.
    # "none" is only said when ufw, firewalld AND the plain rule sets were looked at.
    local out port=${S_PORTS[0]:-22} ufw='absent' fwd='absent' state
    S_FW='unread'; S_FW_OPEN=1; S_FW_NOTE=''; S_FW_FIRST=0; S_FW_RULE=''; S_FW_ZONES=''; S_FW_UNREAD=0
    if cl_have ufw; then
        ufw='unread'
        out=$(LC_ALL=C timeout 10 ufw status verbose 2>/dev/null </dev/null) || out=''
        case $out in
            *'Status: active'*) ufw='on' ;;
            *'Status: inactive'*) ufw='off' ;;
        esac
    fi
    if [ "$ufw" = 'on' ]; then
        S_FW='ufw'
        cl_ssh_read_ufw "$out"
        case $S_FW_OPEN in
            1) cl_ssh_row c OK "The firewall of this computer (ufw) lets port $port in${S_FW_NOTE:+ ($S_FW_NOTE)}." ;;
            2) cl_ssh_row c INFO "The firewall of this computer (ufw) lets port $port in only from: $S_FW_NOTE. Everything else is refused. That looks like a choice somebody made, so it does not count as a fault." ;;
            *)
                if [ "$S_FW_FIRST" = 1 ]; then cl_ssh_fail c "The firewall of this computer (ufw) has a rule that refuses port $port ($S_FW_RULE)." ufw
                else cl_ssh_fail c "The firewall of this computer (ufw) is on and does not let port $port in." ufw; fi
                ;;
        esac
        return 0
    fi
    if cl_have firewall-cmd; then
        fwd='off'
        state=$(LC_ALL=C timeout 10 firewall-cmd --state 2>/dev/null </dev/null)
        [ "$state" = 'running' ] && fwd='on'
    fi
    if [ "$fwd" = 'on' ]; then
        S_FW='firewalld'
        cl_ssh_read_firewalld
        if [ "$S_FW_UNREAD" = 1 ]; then
            S_FW='unread'
            cl_ssh_unread c "The firewall of this computer (firewalld) is on, but it did not say which of its zones are in use or what they let in. So the toolbox cannot say whether it lets port $port in, and F does not touch it."
            return 0
        fi
        case $S_FW_OPEN in
            1) cl_ssh_row c OK "The firewall of this computer (firewalld) lets port $port in. Its special rules (\"rich rules\") are not read by the toolbox." ;;
            2) cl_ssh_fail c "The firewall of this computer (firewalld) lets port $port in for only a part of the network: $S_FW_NOTE." firewalld ;;
            *) cl_ssh_fail c "The firewall of this computer (firewalld) is on and does not let port $port in${S_FW_ZONES:+ (zone $S_FW_ZONES)}." firewalld ;;
        esac
        return 0
    fi
    cl_ssh_read_rules
    state=$CL_OUT
    out='ufw is not installed'
    [ "$ufw" = 'off' ] && out='ufw is switched off'
    [ "$fwd" = 'off' ] && out+=', firewalld is not running'
    if [ "$ufw" = 'unread' ]; then
        S_FW='unread'
        cl_ssh_unread c 'The toolbox could not read the firewall of this computer (ufw is installed but gave no answer; that needs administrator rights). So it cannot say whether the firewall lets SSH in.'
        return 0
    fi
    case $state in
        none)
            S_FW='none'
            cl_ssh_row c OK "No firewall on this computer is in the way: $out, and no other firewall rules for incoming connections are loaded."
            ;;
        rules)
            S_FW='rules'
            cl_ssh_unread c "This computer has firewall rules that were not made by ufw or firewalld ($S_FW_NOTE). The toolbox cannot judge such rules and never changes them, so it cannot say whether they let port $port in. To see them: sudo nft list ruleset"
            ;;
        *)
            S_FW='unread'
            cl_ssh_unread c "$out. Whether other firewall rules are loaded could not be read (the programs nft and iptables are missing or gave no answer), so the toolbox does not say that nothing is in the way."
            ;;
    esac
    return 0
}

cl_ssh_read_holds() {
    # Programs that lock an address out after wrong passwords (fail2ban, sshguard): which addresses do they hold
    # now? -> S_HOLDS ("program|where|address")
    local out jail addr line fam set='' inel=0 text n=0 lab='' net=0
    local -a jails=()
    S_HOLDS=()
    if cl_have fail2ban-client && cl_unit_active fail2ban; then
        if cl_read -t 10 fail2ban-client status; then
            out=$(printf '%s\n' "$CL_OUT" | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' ')
            read -ra jails <<<"$out"
            for jail in ${jails[@]+"${jails[@]}"}; do
                [[ $jail =~ ^[A-Za-z0-9_-]+$ ]] && [[ ${jail,,} == *ssh* ]] || continue
                cl_read -t 10 fail2ban-client status "$jail" || { cl_ssh_unread c "fail2ban runs here (it locks an address out after wrong passwords), but it did not say which addresses it holds for \"$jail\"."; continue; }
                out=$(printf '%s\n' "$CL_OUT" | sed -n 's/.*Banned IP list:[[:space:]]*//p')
                for addr in $out; do
                    [[ $addr =~ ^[0-9A-Fa-f:.]+$ ]] && S_HOLDS+=("fail2ban|$jail|$addr")
                done
            done
        else
            cl_ssh_unread c 'fail2ban runs here (it locks an address out after wrong passwords), but it did not say which addresses it holds.'
        fi
    fi
    if cl_unit_active sshguard; then
        n=0
        for fam in ip ip6; do
            cl_have nft && out=$(LC_ALL=C timeout 10 nft list table "$fam" sshguard 2>/dev/null </dev/null) || continue
            n=1
            set=''; inel=0; text=''
            while IFS= read -r line; do
                cl_trim "$line"
                line=$CL_OUT
                case $line in
                    'set '*) set=${line#set }; set=${set%% *}; inel=0 ;;
                    'elements = '*) inel=1; text=${line#*\{} ;;
                    *) [ "$inel" = 1 ] && text=$line || continue ;;
                esac
                [ "$inel" = 1 ] || continue
                [[ $text == *'}'* ]] && inel=0
                text=${text%%\}*}
                [[ $set =~ ^[A-Za-z0-9_]+$ ]] || continue
                for addr in ${text//,/ }; do
                    [[ $addr =~ ^[0-9A-Fa-f:.]+(/[0-9]+)?$ ]] && [[ $addr == *[.:]* ]] && S_HOLDS+=("sshguard|$fam $set|$addr")
                done
            done <<<"$out"
        done
        [ "$n" = 0 ] && cl_ssh_unread c 'sshguard runs here (it locks an address out after wrong passwords), but the toolbox could not read which addresses it holds. It lets an address in again by itself after some minutes.'
    fi
    [ "${#S_HOLDS[@]}" -gt 0 ] || return 0
    for line in "${S_HOLDS[@]}"; do
        addr=${line##*|}
        if cl_ssh_private "${addr%/*}" || [ "${addr%/*}" = "$S_PEER" ]; then lab+="${lab:+, }$addr"; else net=$((net + 1)); fi
    done
    if [ -n "$lab" ]; then
        cl_ssh_fail c "${S_HOLDS[0]%%|*} keeps these addresses of the lab network out after wrong passwords: $lab. Nobody gets in from there until the hold ends." unhold
    fi
    if [ "$net" -gt 0 ]; then
        cl_ssh_row c INFO "${S_HOLDS[0]%%|*} keeps $net address(es) from the internet out after wrong passwords. That is its job; F leaves them held."
    fi
    return 0
}

cl_ssh_read_ways() {
    # How people can sign in, as the settings count for the person who started the toolbox.
    local pw=${S_CFG[passwordauthentication]:-} methods=${S_CFG[authenticationmethods]:-any} list every=1 line i tail='' kbd=0
    S_P_PWWAY=2; S_P_KBD=0; S_P_CANPW=0; S_ADDRRULE=0
    if [ "$S_CFG_READ" != 1 ]; then
        if [ "$S_HK_GOOD" -eq 0 ]; then cl_ssh_unread c 'How people may sign in can only be read once this computer has its own SSH keys (the service prints its settings only then). Port 22 is assumed until then.'
        elif [ "$S_CFG_WHY" = 'rundir' ]; then cl_ssh_unread c 'The service has not run since this computer was started, and until it has, it does not print its settings (its folder /run/sshd is missing). So the toolbox cannot say how people may sign in. Port 22 is assumed. After the first connection the page shows it.'
        else cl_ssh_unread c 'The settings of the service could not be read (it did not print them), so the toolbox cannot say how people may sign in. Port 22 is assumed.'; fi
        return 0
    fi
    # a rule that depends on where a person comes from: the settings were asked for one address only
    for i in "${!S_L_MATCH[@]}"; do
        case ${S_L_MATCH[i],,} in
            *address* | *host* | *localport*) S_ADDRRULE=1; break ;;
        esac
    done
    # the second way to ask for a password: the service sends a question and the person types the answer
    if [ "${S_CFG[kbdinteractiveauthentication]:-no}" = 'yes' ] && [ "${S_CFG[usepam]:-yes}" != 'no' ]; then kbd=1; fi
    if [ "$S_PROBE" = 'methods' ] && [ "$S_ADDRRULE" = 0 ] && ! cl_ssh_word_in keyboard-interactive "$S_METHODS"; then kbd=0; fi
    cl_ssh_setter passwordauthentication
    case $pw in
        yes)
            S_P_PWWAY=1
            cl_ssh_row c OK 'Sign-in with a password: on (for your account).'
            if [ "$S_PROBE" = 'methods' ] && ! cl_ssh_word_in password "$S_METHODS" && ! cl_ssh_word_in keyboard-interactive "$S_METHODS" && [ "$methods" = 'any' ]; then
                if [ "$S_ADDRRULE" = 1 ]; then
                    # the settings were asked for one address and the test connection came from another one
                    cl_ssh_unread c "The settings say that sign-in with a password is on for somebody who comes from ${S_PEER:-$S_ADDR}, but the test connection (from this computer itself) was not offered it. The settings have rules that depend on the address, so the toolbox cannot tell which of the two counts for you."
                else
                    S_P_PWWAY=0
                    cl_ssh_fail c 'The settings files say that sign-in with a password is on, but the running service does not offer it. It still works with older settings: it was not started again after the files changed.' restart
                fi
            fi
            ;;
        no)
            line=''
            if [ -n "$S_SET_FILE" ] && [ "${S_SET_VAL,,}" = 'no' ]; then line=" The line that decides: \"PasswordAuthentication $S_SET_VAL\" in $S_SET_FILE (line $S_SET_NO)."
            elif [ -n "$S_SET_MATCH" ]; then line=" A rule for certain people or addresses decides for you: $S_SET_MATCH."; fi
            # P only helps where a line of the toolbox would decide
            if cl_ssh_can_set passwordauthentication yes; then S_P_CANPW=1; tail=' P switches it on.'; fi
            if [ "$kbd" = 1 ]; then
                S_P_PWWAY=1; S_P_KBD=1
                cl_ssh_row c INFO "Sign-in with a password: the plain way is off (for your account), but the service still asks for the password in a second way: it sends a question and the person types the answer (\"keyboard-interactive\"). A person at a keyboard gets in with the password; a program that signs in by itself often does not.$line$tail"
            else
                S_P_PWWAY=0
                cl_ssh_row c INFO "Sign-in with a password: off (for your account). Only people whose key is on this computer get in.$line$tail"
            fi
            ;;
        *) cl_ssh_unread c 'Sign-in with a password: the toolbox could not read that setting.' ;;
    esac
    case ${S_CFG[pubkeyauthentication]:-} in
        yes) cl_ssh_row c OK 'Sign-in with a key: on.' ;;
        no) cl_ssh_row c INFO 'Sign-in with a key: off, that is switched off in the settings.' ;;
    esac
    case ${S_CFG[permitrootlogin]:-} in
        no) cl_ssh_row c INFO 'root cannot sign in over SSH. That is the safe setting: sign in as yourself and use sudo.' ;;
        yes) cl_ssh_row c WARN 'The settings let root sign in over SSH with a password (PermitRootLogin yes), whenever sign-in with a password is on. Fine in a closed lab; not on a computer the internet can reach. The toolbox never switches this on, and it does not change that line.' ;;
        '') ;;
        *) cl_ssh_row c INFO 'root can sign in over SSH with a key only.' ;;
    esac
    if [ "$methods" != 'any' ] && [ -n "$methods" ]; then
        for list in $methods; do [[ $list == *,* ]] || every=0; done
        if [ "$every" = 1 ]; then
            cl_ssh_row c WARN "The service asks for more than one proof at every sign-in (AuthenticationMethods $methods): a password alone or a key alone is not enough. Somebody set that on purpose; the toolbox does not change it."
        else
            cl_ssh_row c INFO "The settings limit the ways to sign in (AuthenticationMethods $methods). The toolbox does not change that."
        fi
    fi
    if [ "${S_CFG[usepam]:-yes}" = 'no' ]; then
        cl_ssh_row c WARN 'The service does not use the sign-in rules of the system (UsePAM no). Accounts of a Windows domain cannot sign in with a password then, and a locked account is refused even with a key. The toolbox does not change this.'
    fi
    if [ "${S_CFG[permitemptypasswords]:-no}" = 'yes' ]; then
        cl_ssh_row c WARN 'The settings accept empty passwords (PermitEmptyPasswords yes). That is not safe. The toolbox never switches this on and does not rely on it.'
    fi
    if [ "$S_ADDRRULE" = 1 ]; then
        cl_ssh_row c INFO "The settings have rules that depend on the address a person comes from (\"Match ${S_L_MATCH[i]}\" in ${S_L_FILE[i]}). The lines here are for somebody who comes from ${S_PEER:-${S_ADDR:-this computer}}."
    fi
    return 0
}

cl_ssh_read_misc() {
    # Other things that keep everybody out.
    local line text
    if [ -e "$S_ROOT/etc/nologin" ]; then
        text=$(head -c 200 "$S_ROOT/etc/nologin" 2>/dev/null | tr '\n' ' ')
        cl_ssh_fail c "The file /etc/nologin is there. While it exists the system lets only root sign in and sends everybody else away${text:+ with this text: \"$text\"}." nologin
    fi
    if [ -e "$S_ROOT/run/nologin" ]; then
        cl_ssh_fail c 'The computer is still starting up, or it is shutting down (the file /run/nologin is there): until that is over only root may sign in. Wait a minute and open this page again. If the file stays, restart the computer.'
    fi
    if [ -r "$S_ROOT/etc/hosts.deny" ] && [ -n "$S_SSHD" ] && cl_read -t 5 ldd "$S_SSHD" && [[ $CL_OUT == *libwrap* ]]; then
        line=$(grep -E -i -m 1 '^[[:space:]]*(sshd|ALL)[[:space:]]*:' "$S_ROOT/etc/hosts.deny" 2>/dev/null)
        [ -n "$line" ] && cl_ssh_row c WARN "The file /etc/hosts.deny has a line that can turn addresses away from SSH: \"$line\". The toolbox does not change that file."
    fi
    return 0
}

# ---- reading: the person ------------------------------------------------------------------------

cl_ssh_deny_row() {
    # cl_ssh_deny_row KEYWORD WHO ENTRY - a Deny list keeps the person out: name the line, and let F take the entry
    # out when it is exactly this name (a pattern also hits others and is only named)
    local key=$1 who=$2 entry=$3 i file='' no='' val='' word what
    for i in "${!S_L_KEY[@]}"; do
        [ "${S_L_KEY[i]}" = "$key" ] || continue
        cl_ssh_word_in "$entry" "${S_L_VAL[i]}" || continue
        file=${S_L_FILE[i]}; no=${S_L_NO[i]}; val=${S_L_VAL[i]}
        break
    done
    word='DenyUsers'; what="your account ($who) by name"
    if [ "$key" = 'denygroups' ]; then word='DenyGroups'; what="the group $who, and you are a member of it"; fi
    if [ -z "$file" ]; then
        cl_ssh_fail y "The settings of the service refuse $what ($word ${S_CFG[$key]:-}). The toolbox could not find the line that says so; look for \"$word\" in the files below /etc/ssh, change it, then press R."
    elif [ "$entry" != "$who" ]; then
        cl_ssh_fail y "The settings of the service refuse $what: the line \"$word $val\" in $file (line $no). The entry \"$entry\" is a pattern that also hits others, so the toolbox does not touch it: change that line yourself, then press R."
    elif [ "$S_CONF_OK" != 1 ]; then
        cl_ssh_fail y "The settings of the service refuse $what: the line \"$word $val\" in $file (line $no). The toolbox does not change settings files while they have a mistake."
    else
        S_DENY_KEY+=("$word"); S_DENY_FILE+=("$file"); S_DENY_NO+=("$no"); S_DENY_TOKEN+=("$entry")
        cl_ssh_fail y "The settings of the service refuse $what: the line \"$word $val\" in $file (line $no)." deny
    fi
}

cl_ssh_list_plain() {
    # cl_ssh_list_plain KEYWORD - 0 when the settings files have that list for everybody and nowhere in a part
    # that only counts for certain people or addresses (after a Match line). Only then does a line of the
    # toolbox's own add to the list. Inside such a part the list replaces the general one: a general line would
    # not let the person in there, and where no general list existed it would shut everybody else out.
    local i any=1
    for i in "${!S_L_KEY[@]}"; do
        [ "${S_L_KEY[i]}" = "$1" ] || continue
        [ -z "${S_L_MATCH[i]}" ] || return 1
        any=0
    done
    return "$any"
}

cl_ssh_read_lists() {
    # AllowUsers, AllowGroups, DenyUsers, DenyGroups as they count for the person. The service asks them in this
    # order: DenyUsers, AllowUsers, DenyGroups, AllowGroups.
    local name=$CL_PERSON groups group rc hit=0 said=0 can=0
    local -a mine=()
    [ "$S_CFG_READ" = 1 ] || return 0
    [ "$S_INCLUDE" = 1 ] && [ "$S_CONF_OK" = 1 ] && can=1
    groups=$(LC_ALL=C timeout 5 id -nG "$name" 2>/dev/null </dev/null)
    S_P_PGROUP=$(LC_ALL=C timeout 5 id -gn "$name" 2>/dev/null </dev/null)
    read -ra mine <<<"$groups"
    if [ -n "${S_CFG[denyusers]:-}" ]; then
        cl_ssh_list_hit "$name" "${S_CFG[denyusers]}"
        rc=$?
        if [ "$rc" -eq 0 ]; then cl_ssh_deny_row denyusers "$name" "$S_HIT"; said=1
        elif [ "$rc" -eq 2 ]; then cl_ssh_unread y "The settings refuse some accounts depending on the address they come from (DenyUsers ${S_CFG[denyusers]}). The toolbox cannot tell whether that hits you."; said=1; fi
    fi
    if [ -n "${S_CFG[allowusers]:-}" ]; then
        cl_ssh_list_hit "$name" "${S_CFG[allowusers]}"
        rc=$?
        if [ "$rc" -eq 1 ]; then
            said=1
            if [ "$can" = 1 ] && cl_ssh_list_plain allowusers; then cl_ssh_fail y "The settings of the service only let these accounts in: ${S_CFG[allowusers]} (AllowUsers). Yours is not on that list." allowuser
            elif [ "$can" = 1 ]; then
                cl_ssh_setter allowusers
                cl_ssh_fail y "The settings of the service only let these accounts in: ${S_CFG[allowusers]} (AllowUsers). Yours is not on that list. That list stands in a part of the settings that only counts for certain people or addresses${S_SET_MATCH:+ ($S_SET_MATCH)}, where a line of the toolbox would not count: add your account to that line yourself, then press R."
            else cl_ssh_fail y "The settings of the service only let these accounts in: ${S_CFG[allowusers]} (AllowUsers). Yours is not on that list. The toolbox has no safe place for a line of its own here (or the settings have a mistake): add your account to that line yourself, then press R."; fi
        elif [ "$rc" -eq 2 ]; then cl_ssh_unread y "The settings only let certain accounts in, depending on the address they come from (AllowUsers ${S_CFG[allowusers]}). The toolbox cannot tell whether that lets you in."; said=1; fi
    fi
    if [ -n "${S_CFG[denygroups]:-}" ]; then
        for group in ${mine[@]+"${mine[@]}"}; do
            if cl_ssh_list_hit "$group" "${S_CFG[denygroups]}"; then cl_ssh_deny_row denygroups "$group" "$S_HIT"; said=1; break; fi
        done
    fi
    if [ -n "${S_CFG[allowgroups]:-}" ]; then
        for group in ${mine[@]+"${mine[@]}"}; do cl_ssh_list_hit "$group" "${S_CFG[allowgroups]}" && hit=1; done
        if [ "$hit" = 0 ]; then
            said=1
            if [ "$can" = 1 ] && [ -n "$S_P_PGROUP" ] && [ "$S_P_PGROUP" = "$name" ] && cl_ssh_list_plain allowgroups; then
                cl_ssh_fail y "The settings of the service only let members of these groups in: ${S_CFG[allowgroups]} (AllowGroups). You are in none of them." allowgroup
            elif [ "$can" = 1 ] && [ -n "$S_P_PGROUP" ] && [ "$S_P_PGROUP" = "$name" ]; then
                cl_ssh_setter allowgroups
                cl_ssh_fail y "The settings of the service only let members of these groups in: ${S_CFG[allowgroups]} (AllowGroups). You are in none of them. That list stands in a part of the settings that only counts for certain people or addresses${S_SET_MATCH:+ ($S_SET_MATCH)}, where a line of the toolbox would not count: add a group of yours to that line yourself, then press R."
            else
                cl_ssh_fail y "The settings of the service only let members of these groups in: ${S_CFG[allowgroups]} (AllowGroups). You are in none of them. The toolbox does not add you to a group (that would give you other rights as well): an administrator can, or can add a group of yours to that line."
            fi
        fi
    fi
    [ "$said" = 0 ] && cl_ssh_row y OK 'The settings of the service let this account in: no list of allowed or refused accounts keeps it out.'
    return 0
}

cl_ssh_link_on_way() {
    # cl_ssh_link_on_way HOME PATH -> CL_OUT: the first link on the way from the home folder to PATH (PATH itself
    # counts too), '' when there is none
    local home=$1 path=$2
    CL_OUT=''
    while [[ $path == "$home"/* ]]; do
        [ -L "$path" ] && CL_OUT=$path
        path=${path%/*}
    done
    return 0
}

cl_ssh_read_keys() {
    # The key files of the person: how many keys, and owner and rights as the service wants them (it refuses a key
    # file that other people could change, unless StrictModes is off). -> S_P_KEYS, S_P_BAD ("path|owner|rights")
    local name=$CL_PERSON home=$S_P_HOME file dir path uid mode n seen
    local -a files=() paths=()
    S_P_KEYS=0; S_P_BAD=(); S_P_LINKS=(); S_P_KEYWAY=0
    [ -n "$home" ] && [ -d "$home" ] || return 0
    read -ra files <<<"${S_CFG[authorizedkeysfile]:-.ssh/authorized_keys .ssh/authorized_keys2}"
    paths=("$home")
    for file in ${files[@]+"${files[@]}"}; do
        [ "$file" = 'none' ] && continue
        file=${file//%h/$home}
        file=${file//%u/$name}
        file=${file//%%/%}
        [[ $file == /* ]] || file="$home/$file"
        [ -f "$file" ] || continue
        n=$(grep -Ec '^[[:space:]]*(ssh-|ecdsa-|sk-)|^[^#]*[[:space:]](ssh-|ecdsa-|sk-)' "$file" 2>/dev/null) || n=0
        [[ $n =~ ^[0-9]+$ ]] && S_P_KEYS=$((S_P_KEYS + n))
        dir=${file%/*}
        for path in "$dir" "$file"; do
            [[ $path == "$home"/* ]] || continue
            seen=0
            for n in "${paths[@]}"; do [ "$n" = "$path" ] && seen=1; done
            [ "$seen" = 0 ] && paths+=("$path")
        done
    done
    if [ "${#paths[@]}" -gt 1 ] && [ "${S_CFG[strictmodes]:-yes}" != 'no' ]; then
        for path in "${paths[@]}"; do
            cl_read -t 3 stat -L -c '%u %a' -- "$path" || continue
            uid=${CL_OUT%% *}
            mode=${CL_OUT##* }
            [[ $uid =~ ^[0-9]+$ ]] && [[ $mode =~ ^[0-7]{3,4}$ ]] || continue
            if { [ "$uid" != "$S_P_UID" ] && [ "$uid" != 0 ]; } || [ $((8#$mode & 8#022)) -ne 0 ]; then
                # a link leads out of the home folder: the toolbox never changes owner or rights of what it points to
                cl_ssh_link_on_way "$home" "$path"
                if [ -z "$CL_OUT" ]; then S_P_BAD+=("$path|$uid|$mode")
                elif [[ " ${S_P_LINKS[*]:-} " != *" $CL_OUT "* ]]; then S_P_LINKS+=("$CL_OUT"); fi
            fi
        done
    fi
    if [ "${#S_P_LINKS[@]}" -gt 0 ]; then
        seen=''
        for path in "${S_P_LINKS[@]}"; do seen+="${seen:+, }${path#"$S_ROOT"}"; done
        cl_ssh_fail y "The service refuses the keys of this account: $seen is a link to another place, and what it points to can be changed by other people or belongs to somebody else. The toolbox does not change owner or rights through a link: put a real file or folder there that only $name can write to."
    elif [ "${#S_P_BAD[@]}" -gt 0 ]; then
        seen=''
        for path in "${S_P_BAD[@]}"; do
            mode=${path##*|}
            path=${path%%|*}
            seen+="${seen:+, }${path#"$S_ROOT"} (rights $mode)"
        done
        cl_ssh_fail y "The service refuses the keys of this account: other people could change these, or they belong to somebody else: $seen. Only $name may be able to write there." keyfiles
    elif [ "$S_P_KEYS" -gt 0 ]; then
        if [ "${S_CFG[pubkeyauthentication]:-yes}" = 'no' ]; then cl_ssh_row y INFO "It has $S_P_KEYS key(s) on this computer, but sign-in with a key is switched off."
        else S_P_KEYWAY=1; cl_ssh_row y OK "It has $S_P_KEYS key(s) on this computer for sign-in without a password."; fi
    elif [ -n "${S_CFG[authorizedkeyscommand]:-}" ] && [ "${S_CFG[authorizedkeyscommand]}" != 'none' ]; then
        cl_ssh_row y INFO 'It has no key file on this computer. (Here the service can also get keys from a program, AuthorizedKeysCommand; the toolbox does not look there.) As far as the toolbox sees, it can only sign in with a password.'
    else
        cl_ssh_row y INFO 'It has no key on this computer, so it can only sign in with a password.'
    fi
    return 0
}

cl_ssh_read_account() {
    # The account itself: password, lock, end date, password age, wrong passwords. The stored password never reaches
    # the toolbox: awk sorts that field into one word.
    local name=$CL_PERSON line kind='' lastchg='' max='' expire='' today closed=0 n deny text
    S_P_KIND=''; S_P_EXPIRE=''; S_P_LASTCHG=''
    line=$(LC_ALL=C timeout 10 getent shadow "$name" 2>/dev/null </dev/null | LC_ALL=C awk -F: '{
        p = $2; k = "hash"
        if (p == "") k = "empty"
        else if (p ~ /^[!*]+$/) k = "nohash"
        else if (substr(p, 1, 1) == "!") k = "lockedhash"
        else if (substr(p, 1, 1) == "*") k = "nohash"
        print k ":" $3 ":" $5 ":" $8
        exit }' 2>/dev/null)
    IFS=: read -r kind lastchg max expire <<<"$line"
    case $kind in hash | lockedhash | nohash | empty) ;; *) kind='' ;; esac
    [[ $lastchg =~ ^[0-9]{1,6}$ ]] || lastchg=''
    [[ $max =~ ^[0-9]{1,6}$ ]] || max=''
    [[ $expire =~ ^[0-9]{1,6}$ ]] || expire=''
    if [ -z "$kind" ]; then
        cl_password_state "$name"
        case $CL_OUT in has) kind='hash' ;; locked) kind='nohash' ;; none) kind='empty' ;; esac
    fi
    S_P_KIND=$kind; S_P_EXPIRE=$expire; S_P_LASTCHG=$lastchg
    printf -v today '%(%s)T' -1
    today=$((today / 86400))
    if [ -n "$expire" ] && [ "$today" -ge "$((10#$expire))" ]; then
        closed=1
        cl_ssh_date "$expire"
        text="The account is closed: its end date ($CL_OUT) has passed, so nobody can sign in as $name, also not with a key."
        [ "$((10#$expire))" -le 1 ] && text="The account is locked (the way Users and passwords > L does it), so nobody can sign in as $name, also not with a key."
        cl_ssh_fail y "$text" unlock
    fi
    case $kind in
        hash) [ "$closed" = 0 ] && cl_ssh_row y OK 'It has a password.' ;;
        lockedhash)
            if [ "$closed" = 1 ]; then :
            elif [ "$S_P_KEYWAY" = 1 ] && [ "${S_CFG[usepam]:-yes}" = 'no' ]; then cl_ssh_fail y 'The password of the account is switched off (locked), and this service refuses a locked account even with a key (UsePAM no, see above): it cannot sign in.' unlock
            elif [ "$S_P_KEYWAY" = 1 ]; then cl_ssh_row y INFO 'Its password is switched off (locked). It can still sign in with its key.'
            else cl_ssh_fail y 'The password of the account is switched off (locked), and it has no key the service accepts: it cannot sign in.' unlock; fi
            ;;
        nohash | empty)
            [ "$kind" = 'empty' ] && cl_ssh_row y WARN 'It has an EMPTY password. SSH never accepts an empty password, and the toolbox never makes it do so.'
            if [ "$S_P_KEYWAY" = 1 ]; then cl_ssh_row y INFO 'It has no password; it signs in with its key.'
            else cl_ssh_fail y 'The account has no password and no key the service accepts, so it cannot sign in over SSH.' askpw; fi
            ;;
        *)
            if [ "$(id -u 2>/dev/null)" = 0 ]; then cl_ssh_unread y 'The password of this account is not kept on this computer (an account of a Windows domain, for example), so the toolbox cannot check its password, a lock or an end date. T tries a real sign-in with it.'
            else cl_ssh_unread y 'The toolbox could not read whether the account has a password (that needs administrator rights).'; fi
            ;;
    esac
    if [ "$kind" = 'hash' ] || [ "$kind" = 'lockedhash' ]; then
        if [ "$lastchg" = 0 ]; then
            cl_ssh_fail y 'The password must be changed at the next sign-in. A person at a terminal is asked for a new one and thrown out once; a program that signs in by itself cannot do that at all.' pwexp
        elif [ -n "$lastchg" ] && [ -n "$max" ] && [ "$((10#$max))" -gt 0 ] && [ "$((10#$max))" -lt 99999 ] && [ "$today" -gt $((10#$lastchg + 10#$max)) ]; then
            cl_ssh_date $((10#$lastchg + 10#$max))
            cl_ssh_fail y "The password is too old for the rules of this computer (it ran out on $CL_OUT): the system asks for a new one at the sign-in, and a program that signs in by itself cannot give one." pwexp
        fi
    fi
    # too many wrong passwords, where the system counts them (pam_faillock)
    if grep -Eqs '^[^#]*pam_faillock\.so' "$S_ROOT/etc/pam.d/common-auth" "$S_ROOT/etc/pam.d/sshd" "$S_ROOT/etc/pam.d/system-auth" "$S_ROOT/etc/pam.d/password-auth"; then
        deny=$(sed -n 's/^[[:space:]]*deny[[:space:]]*=[[:space:]]*\([0-9]\{1,4\}\).*/\1/p' "$S_ROOT/etc/security/faillock.conf" 2>/dev/null | head -n 1)
        [[ $deny =~ ^[0-9]+$ ]] || deny=3
        if cl_read -t 5 faillock --user "$name"; then
            n=$(printf '%s\n' "$CL_OUT" | awk '$1 ~ /^[0-9][0-9][0-9][0-9]-/ && $NF == "V"' | wc -l)
            if [ "$deny" -gt 0 ] && [ "$n" -ge "$deny" ]; then
                cl_ssh_fail y "$n wrong passwords in a row were counted for $name (the limit here is $deny). The system refuses this account for a while now, even with the right password." faillock
            elif [ "$n" -gt 0 ]; then
                cl_ssh_row y INFO "$n wrong password(s) are counted for $name; after $deny in a row the system refuses the account for a while."
            fi
        else
            cl_ssh_unread y "This computer counts wrong passwords and refuses an account after $deny in a row, but the toolbox could not read the count for $name."
        fi
    fi
    return 0
}

cl_ssh_read_methods() {
    # The settings can limit the ways to sign in, or ask for several at once (AuthenticationMethods: every word is
    # one possible way, and the things joined by commas are ALL needed). Can this account give what one of them
    # asks for? -> 0 when the settings limit the ways (a row was written when the answer is no or unknown),
    # 1 when they do not
    local methods=${S_CFG[authenticationmethods]:-any} list way have res best='no' pw=0 kbd=0
    local -a lists=() ways=()
    [ "$S_CFG_READ" = 1 ] && [ -n "$methods" ] && [ "$methods" != 'any' ] || return 1
    [ "${S_CFG[passwordauthentication]:-}" = 'yes' ] && pw=1
    if [ "${S_CFG[kbdinteractiveauthentication]:-no}" = 'yes' ] && [ "${S_CFG[usepam]:-yes}" != 'no' ]; then kbd=1; fi
    read -ra lists <<<"$methods"
    for list in ${lists[@]+"${lists[@]}"}; do
        res='yes'
        read -ra ways <<<"${list//,/ }"
        for way in ${ways[@]+"${ways[@]}"}; do
            have='unknown'
            case ${way%%:*} in
                publickey)
                    if [ "$S_P_KEYWAY" = 1 ]; then have='yes'
                    elif [ -z "${S_CFG[authorizedkeyscommand]:-}" ] || [ "${S_CFG[authorizedkeyscommand]}" = 'none' ]; then have='no'; fi
                    ;;
                password | keyboard-interactive)
                    if { [ "${way%%:*}" = 'password' ] && [ "$pw" = 0 ]; } || { [ "${way%%:*}" != 'password' ] && [ "$kbd" = 0 ]; }; then have='no'
                    elif [ "$S_P_KIND" = 'hash' ]; then have='yes'
                    elif [ -n "$S_P_KIND" ]; then have='no'; fi
                    ;;
            esac
            if [ "$have" = 'no' ]; then res='no'
            elif [ "$have" = 'unknown' ] && [ "$res" = 'yes' ]; then res='unknown'; fi
        done
        if [ "$res" = 'yes' ]; then best='yes'
        elif [ "$res" = 'unknown' ] && [ "$best" = 'no' ]; then best='unknown'; fi
    done
    way='no'; have='no'
    [ "$S_P_KEYWAY" = 1 ] && way='yes'
    if [ "$S_P_KIND" = 'hash' ] && [ $((pw + kbd)) -gt 0 ]; then have='yes'; fi
    case $best in
        no) cl_ssh_fail y "The service only takes certain ways to sign in (AuthenticationMethods $methods; the things joined by commas are all needed), and your account cannot give that with what it has on this computer (a key file that counts: $way; a password that counts: $have). The toolbox does not change that setting: give the account what is missing, or ask whoever set it." ;;
        unknown) cl_ssh_unread y "The service only takes certain ways to sign in (AuthenticationMethods $methods). The toolbox cannot tell whether your account can give that." ;;
    esac
    return 0
}

cl_ssh_read_person() {
    # May the person who started the toolbox sign in over SSH?
    local name=$CL_PERSON line x1 x2 x3 x4
    S_P_UID=''; S_P_HOME=''; S_P_SHELL=''; S_P_KEYS=0; S_P_KEYWAY=0; S_P_BAD=(); S_P_KIND=''; S_P_PGROUP=''
    S_DENY_KEY=(); S_DENY_FILE=(); S_DENY_NO=(); S_DENY_TOKEN=()
    if [ "$S_INSSH" = 1 ]; then cl_ssh_row y INFO "You are connected over SSH right now${S_PEER:+, from $S_PEER}. With F, R and U that connection may stop for a moment; each of them says so before it starts."; fi
    if [ "$name" = 'root' ]; then
        if [ "${S_CFG[permitrootlogin]:-}" = 'yes' ]; then
            cl_ssh_row y WARN 'You work as root itself. This page does not check sign-in for root and never opens it. (The settings of this computer let root in with a password, see the line about root above; that is not the doing of the toolbox, and it is not safe outside a closed lab.) Make an account of your own first (Users and passwords > A), give it administrator rights, and start the toolbox from that account.'
        else
            cl_ssh_row y WARN 'You work as root itself. root does not sign in over SSH with a password, and the toolbox never changes that. Make an account of your own first (Users and passwords > A), give it administrator rights, and start the toolbox from that account.'
        fi
        return 0
    fi
    line=$(LC_ALL=C timeout 10 getent passwd "$name" 2>/dev/null </dev/null)
    if [ -z "$line" ]; then
        cl_ssh_unread y "The toolbox could not find the account $name on this computer, so it cannot check it."
        return 0
    fi
    IFS=: read -r x1 x2 S_P_UID x3 x4 S_P_HOME S_P_SHELL <<<"$line"
    case $S_P_SHELL in
        */nologin | */false) cl_ssh_fail y "The account is set up so that nobody can work in it: the program it gets after the sign-in (its \"shell\", $S_P_SHELL) sends everybody away at once. The toolbox does not change that; an administrator can with: sudo usermod -s /bin/bash $name" ;;
        /*) if [ -z "$S_ROOT" ] && [ ! -x "$S_P_SHELL" ]; then cl_ssh_fail y "The program the account gets after the sign-in (its \"shell\", $S_P_SHELL) does not exist on this computer, so a sign-in ends at once. The toolbox does not change that; an administrator can with: sudo usermod -s /bin/bash $name"; fi ;;
    esac
    if [ -z "$S_SSHD" ]; then cl_ssh_row y INFO 'The account is checked as soon as the SSH service is installed.'; return 0; fi
    cl_ssh_read_lists
    cl_ssh_read_keys
    cl_ssh_read_account
    if cl_ssh_read_methods; then return 0; fi
    if [ "$S_P_PWWAY" = 0 ] && [ "$S_P_KEYWAY" = 0 ] && ! cl_ssh_has_fix restart; then
        if cl_ssh_can_set passwordauthentication yes; then
            cl_ssh_fail y 'There is no way for your account to sign in right now: sign-in with a password is off, and the account has no key on this computer that the service accepts.' pwon
        else
            cl_ssh_fail y "There is no way for your account to sign in right now: sign-in with a password is off, and the account has no key on this computer that the service accepts. The toolbox cannot switch password sign-in on here: $CL_OUT. Change that line yourself, then press R."
        fi
    fi
    return 0
}

# ---- reading: everything ------------------------------------------------------------------------

cl_ssh_read() {
    # Reads everything the page shows. Changes nothing.
    local unit rc line
    cl_person
    S_SSHD=''; S_UNIT=''; S_SOCKET=''; S_MODE='service'; S_VERSION=''; S_CONF_OK=0; S_CONF_ERR=''
    S_CFG=(); S_CFG_READ=0; S_PORTS=(22); S_LISTEN=0; S_LISTEN_READ=0; S_LADDRS=(); S_SCOPE='none'; S_HOLDER=''; S_INCLUDE=0
    S_L_FILE=(); S_L_NO=(); S_L_MATCH=(); S_L_KEY=(); S_L_VAL=()
    S_ROW_SEC=(); S_ROW_TAG=(); S_ROW_TEXT=(); S_PROBLEMS=(); S_FIXES=(); S_MANUAL=0; S_UNREAD=0; S_P_PWWAY=2; S_HOLDS=()
    S_P_KBD=0; S_P_CANPW=0; S_ADDRRULE=0; S_CFG_WHY=''; S_FW_UNREAD=0; S_P_LINKS=()
    cl_ssh_read_session
    cl_ssh_read_own
    S_ADDR='127.0.0.1'
    S_SSHD=$(command -v sshd 2>/dev/null) || S_SSHD=''
    if [ -z "$S_SSHD" ] && [ -x /usr/sbin/sshd ]; then S_SSHD=/usr/sbin/sshd; fi
    for unit in ssh.service sshd.service; do
        if cl_unit_exists "$unit"; then S_UNIT=$unit; break; fi
    done
    for unit in ssh.socket sshd.socket; do
        if cl_unit_exists "$unit"; then S_SOCKET=$unit; break; fi
    done
    cl_ssh_target
    if [ -n "$S_SOCKET" ] && [ "$CL_OUT" = "$S_SOCKET" ]; then S_MODE='socket'; fi
    if [ -z "$S_SSHD" ]; then
        cl_ssh_fail c 'The SSH service is not installed (the package openssh-server).' install
        cl_ssh_read_firewall
        cl_ssh_read_misc
        cl_ssh_read_person
        return 0
    fi
    S_VERSION=$(LC_ALL=C timeout 5 "$S_SSHD" -V 2>&1 </dev/null | grep -m 1 '^OpenSSH')
    S_VERSION=${S_VERSION%%,*}
    case $S_VERSION in OpenSSH*) ;; *) S_VERSION='' ;; esac
    cl_ssh_row c OK "The SSH service is installed${S_VERSION:+ ($S_VERSION)}."
    cl_ssh_scan /etc/ssh/sshd_config 0 ''
    for unit in "${!S_L_KEY[@]}"; do
        if [ "${S_L_KEY[unit]}" = 'include' ] && [ -z "${S_L_MATCH[unit]}" ] && [[ ${S_L_VAL[unit]} == *sshd_config.d/\*.conf* ]]; then S_INCLUDE=1; fi
    done
    cl_ssh_conf_test
    rc=$?
    if [ "$rc" -eq 0 ]; then S_CONF_OK=1
    elif [ "$rc" -eq 1 ]; then
        S_CONF_ERR=$CL_OUT
        line=''
        if [[ $S_CONF_ERR =~ (/[^[:space:]:]+):?\ line\ ([0-9]+) ]] && [ -r "$S_ROOT${BASH_REMATCH[1]}" ]; then
            line=$(sed -n "${BASH_REMATCH[2]}p" "$S_ROOT${BASH_REMATCH[1]}" 2>/dev/null)
            line=" That line reads: \"${line:0:120}\"."
        fi
        cl_ssh_fail c "The settings of the service have a mistake, so it cannot be started again: $S_CONF_ERR.$line The toolbox does not repair this by itself: correct that line (or, if the toolbox wrote it, U puts it back)."
    else
        cl_ssh_unread c 'The toolbox could not check the settings files for mistakes (the service gave no answer).'
    fi
    cl_ssh_read_cfg
    cl_ssh_read_hostkeys
    cl_ssh_read_unit
    cl_ssh_read_listen
    cl_ssh_read_answer
    if [ "${S_PORTS[0]}" != 22 ]; then cl_ssh_row c INFO "SSH uses port ${S_PORTS[0]} here, not the usual 22. People must give that port when they connect. The toolbox never changes the port."; fi
    cl_ssh_read_firewall
    cl_ssh_read_holds
    cl_ssh_read_ways
    cl_ssh_read_misc
    cl_ssh_read_person
    return 0
}

# ---- the service's log in plain words -----------------------------------------------------------

cl_ssh_say() {
    # cl_ssh_say LOGLINE - one line of the service's log (journalctl -o short-iso) in plain words -> S_SAY_WHEN,
    # S_SAY_PID (lines with the same number belong to one connection), S_SAY_ADDR, S_SAY_TEXT, S_SAY_RANK (how far
    # it got: 1 connected, 2 turned away at the door, 3 reached the sign-in, 4 unknown account, 5 wrong password,
    # 6 kept out by a rule, 9 signed in). -> 1 when the line says nothing about a try
    local line=$1 rest name
    S_SAY_WHEN=''; S_SAY_PID=''; S_SAY_ADDR=''; S_SAY_TEXT=''; S_SAY_RANK=0
    [[ $line =~ ^[0-9]{4}-([0-9]{2}-[0-9]{2})T([0-9]{2}:[0-9]{2})[^\ ]*\ [^\ ]+\ sshd[a-z-]*\[([0-9]+)\]:\ (.*)$ ]] || return 1
    S_SAY_WHEN="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
    S_SAY_PID=${BASH_REMATCH[3]}
    rest=${BASH_REMATCH[4]}
    if [[ $rest =~ ^Accepted\ ([a-z-]+)\ for\ ([^\ ]+)\ from\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=9; S_SAY_ADDR=${BASH_REMATCH[3]}; name=${BASH_REMATCH[2]}
        cl_ssh_ways "${BASH_REMATCH[1]}"
        S_SAY_TEXT="$name signed in with $CL_OUT"
    elif [[ $rest =~ ^Failed\ [a-z-]+\ for\ invalid\ user\ ([^\ ]*)\ from\ ([^\ ]+)\ port ]] || [[ $rest =~ ^Invalid\ user\ ([^\ ]*)\ from\ ([^\ ]+) ]] \
        || [[ $rest =~ ^Connection\ closed\ by\ invalid\ user\ ([^\ ]*)\ ([^\ ]+)\ port ]] || [[ $rest =~ ^Disconnected\ from\ invalid\ user\ ([^\ ]*)\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=4; S_SAY_ADDR=${BASH_REMATCH[2]}
        S_SAY_TEXT="tried the account \"${BASH_REMATCH[1]}\", which does not exist on this computer"
    elif [[ $rest =~ ^Failed\ password\ for\ ([^\ ]+)\ from\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=5; S_SAY_ADDR=${BASH_REMATCH[2]}
        S_SAY_TEXT="a wrong password for ${BASH_REMATCH[1]} (or an account that may not sign in)"
    elif [[ $rest =~ ^Failed\ ([a-z-]+)\ for\ ([^\ ]+)\ from\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=5; S_SAY_ADDR=${BASH_REMATCH[3]}; name=${BASH_REMATCH[2]}
        cl_ssh_ways "${BASH_REMATCH[1]}"
        S_SAY_TEXT="the sign-in of $name with $CL_OUT was refused"
    elif [[ $rest =~ ^User\ ([^\ ]+)\ from\ ([^\ ]+)\ not\ allowed\ because\ (.*)$ ]]; then
        S_SAY_RANK=6; S_SAY_ADDR=${BASH_REMATCH[2]}; name=${BASH_REMATCH[1]}
        case ${BASH_REMATCH[3]} in
            *'not listed in AllowUsers'*) rest='it is not on the list of accounts that may sign in (AllowUsers)' ;;
            *'listed in DenyUsers'*) rest='the settings refuse it by name (DenyUsers)' ;;
            *'AllowGroups'*) rest='it is in none of the groups that may sign in (AllowGroups)' ;;
            *'DenyGroups'*) rest='it is in a group that the settings refuse (DenyGroups)' ;;
            *'locked'*) rest='the account is locked' ;;
            *'shell'*) rest='its shell does not exist or cannot be started' ;;
            *) rest=${BASH_REMATCH[3]} ;;
        esac
        S_SAY_TEXT="$name was kept out: $rest"
    elif [[ $rest =~ ^(error:\ )?maximum\ authentication\ attempts\ exceeded\ for\ (invalid\ user\ )?([^\ ]+)\ from\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=5; S_SAY_ADDR=${BASH_REMATCH[4]}
        S_SAY_TEXT="too many wrong tries for ${BASH_REMATCH[3]} in one connection"
    elif [[ $rest =~ ^(Connection\ closed\ by|Disconnected\ from)\ authenticating\ user\ ([^\ ]+)\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=3; S_SAY_ADDR=${BASH_REMATCH[3]}
        S_SAY_TEXT="got as far as the sign-in as ${BASH_REMATCH[2]} and left without a password or key that was accepted"
    elif [[ $rest =~ ^Connection\ (closed|reset)\ by\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=1; S_SAY_ADDR=${BASH_REMATCH[2]}
        S_SAY_TEXT='connected and left before a sign-in (a test of the port looks like this)'
    elif [[ $rest =~ ^Unable\ to\ negotiate\ with\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=2; S_SAY_ADDR=${BASH_REMATCH[1]}
        S_SAY_TEXT='connected, but its program and this service found no encryption they both know (an old program on the other side: update it there)'
    elif [[ $rest =~ ^drop\ connection\ #[0-9]+\ from\ \[([^]]+)\]:[0-9]+\ on\ .*penalty ]]; then
        S_SAY_RANK=2; S_SAY_ADDR=${BASH_REMATCH[1]}
        S_SAY_TEXT='turned away at the door: the service keeps this address out for a while after failed tries (R ends that)'
    elif [[ $rest =~ ^drop\ connection\ #[0-9]+\ from\ \[([^]]+)\]:[0-9]+ ]]; then
        S_SAY_RANK=2; S_SAY_ADDR=${BASH_REMATCH[1]}
        S_SAY_TEXT='turned away at the door: too many unfinished connections at the same time'
    elif [[ $rest =~ ^refused\ connect\ from\ ([^\ ]+) ]]; then
        S_SAY_RANK=2; S_SAY_ADDR=${BASH_REMATCH[1]}
        S_SAY_TEXT='turned away by a rule in the file /etc/hosts.deny'
    elif [[ $rest =~ ^(fatal:\ )?Timeout\ before\ authentication\ for\ ([^\ ]+)\ port ]]; then
        S_SAY_RANK=2; S_SAY_ADDR=${BASH_REMATCH[2]}
        S_SAY_TEXT='connected, but did not sign in within the time allowed'
    elif [[ $rest =~ ^Authentication\ refused:\ bad\ ownership\ or\ modes\ for\ (file|directory)\ (.*)$ ]]; then
        S_SAY_RANK=6
        S_SAY_TEXT="a key was refused because ${BASH_REMATCH[2]} can be changed by other people or has the wrong owner"
    elif [[ $rest =~ pam_unix\(sshd:account\):\ account\ ([^\ ]+)\ has\ expired ]]; then
        S_SAY_RANK=6
        S_SAY_TEXT="the account ${BASH_REMATCH[1]} is closed (its end date has passed)"
    elif [[ $rest =~ pam_unix\(sshd:account\):\ expired\ password\ for\ user\ ([^\ ]+) ]]; then
        S_SAY_RANK=6
        S_SAY_TEXT="the password of ${BASH_REMATCH[1]} has run out and must be changed"
    elif [[ $rest == *pam_faillock*locked* ]] || [[ $rest == *pam_faillock*'Consecutive login failures'* ]]; then
        S_SAY_RANK=6
        S_SAY_TEXT='the account is held after too many wrong passwords'
    elif [[ $rest == *pam_nologin* ]]; then
        S_SAY_RANK=6
        S_SAY_TEXT='sent away because the file /etc/nologin is there'
    else
        return 1
    fi
    S_SAY_ADDR=${S_SAY_ADDR#::ffff:}
    return 0
}

cl_ssh_log() {
    # cl_ssh_log SINCE - the lines of the SSH service from the system log (by program name: the service writes as
    # sshd, sshd-session and sshd-auth) on standard output. -> 1 when the log cannot be read
    cl_have journalctl || return 1
    LC_ALL=C timeout 15 journalctl -t sshd -t sshd-session -t sshd-auth --since "$1" -n 3000 -o short-iso --no-pager -q 2>/dev/null </dev/null
}

cl_ssh_tries() {
    # The connections of the last 24 hours that came from other computers, and how far each one got -> page lines
    local out line pid ok=0 bad=0 n i
    local -a order=()
    local -A when=() addr=() text=() rank=()
    cl_head 'Last tries from outside (24 hours)'
    out=$(cl_ssh_log -24h)
    if [ $? -ne 0 ] && [ -z "$out" ]; then
        cl_line '??' 'The system log could not be read, so the toolbox cannot say who tried to connect.'
        return 0
    fi
    out=$(tail -n 3000 <<<"$out")
    while IFS= read -r line; do
        cl_ssh_say "$line" || continue
        pid=$S_SAY_PID
        if [ -z "${rank[$pid]:-}" ]; then order+=("$pid"); rank[$pid]=0; addr[$pid]=''; fi
        [ -n "$S_SAY_ADDR" ] && addr[$pid]=$S_SAY_ADDR
        if [ "$S_SAY_RANK" -gt "${rank[$pid]}" ]; then rank[$pid]=$S_SAY_RANK; text[$pid]=$S_SAY_TEXT; when[$pid]=$S_SAY_WHEN; fi
    done <<<"$out"
    n=0
    for i in "${!order[@]}"; do
        pid=${order[i]}
        # the toolbox's own test connections come from this computer itself: they are not tries from outside
        if cl_ssh_own "${addr[$pid]}"; then unset "order[$i]"; continue; fi
        n=$((n + 1))
        if [ "${rank[$pid]}" -eq 9 ]; then ok=$((ok + 1)); else bad=$((bad + 1)); fi
    done
    if [ "$n" -eq 0 ]; then
        cl_line INFO 'None in the log: no other computer reached the SSH service. If somebody tried, the try got lost before it reached this service (W waits for one and shows it live).'
        return 0
    fi
    cl_line INFO "$n connection(s) from other computers reached the service: $ok signed in, $bad did not. The last ones:"
    order=(${order[@]+"${order[@]}"})
    i=$((${#order[@]} - 3))
    [ "$i" -lt 0 ] && i=0
    for ((; i < ${#order[@]}; i++)); do
        pid=${order[i]}
        cl_line '' "${when[$pid]}  ${addr[$pid]}: ${text[$pid]}."
    done
    return 0
}

# ---- the page -----------------------------------------------------------------------------------

cl_ssh_page() {
    # Builds the page from what cl_ssh_read found.
    local port=${S_PORTS[0]:-22} n=${#S_PROBLEMS[@]} fix i text who fw='the firewall of this computer lets it in'
    cl_page_begin 'Remote sign-in (SSH)'
    fix=$((n - S_MANUAL))
    if [ "$S_FW" = 'ufw' ] && [ "$S_FW_OPEN" = 2 ]; then fw='the firewall of this computer lets it in from some addresses only (see its line)'; fi
    if [ "$n" -gt 0 ]; then
        if [ "$n" -eq 1 ] && [ "$fix" -eq 1 ]; then cl_line FAIL 'SSH is not ready here: one thing stands in the way. Press F and the toolbox repairs it.'
        elif [ "$fix" -eq "$n" ]; then cl_line FAIL "SSH is not ready here: $n things stand in the way. Press F and the toolbox repairs them."
        elif [ "$fix" -eq 0 ]; then cl_line FAIL "SSH is not ready here: $n thing(s) stand in the way, and the toolbox cannot repair them by itself. The lines marked [FAIL] say what to do."
        else cl_line FAIL "SSH is not ready here: $n things stand in the way. Press F and the toolbox repairs $fix of them; the others need you (their lines say how)."; fi
    elif [ "$S_UNREAD" -gt 0 ]; then
        cl_line '??' 'The toolbox found nothing that shuts SSH off, but it could not read everything (the lines marked [ ?? ]). So it does not say that SSH is ready.'
    elif [ "$CL_PERSON" = 'root' ]; then
        cl_line WARN "The service answers and $fw. But you work as root itself, and this page does not check or open sign-in for root: see \"You\" below."
    else
        cl_line OK "SSH is ready on this computer: the service answers, $fw, and your account may sign in. Whether a connection from outside arrives is shown under \"Last tries from outside\" and by W."
    fi

    cl_head 'This computer'
    for i in "${!S_ROW_SEC[@]}"; do
        [ "${S_ROW_SEC[i]}" = 'c' ] && cl_line "${S_ROW_TAG[i]}" "${S_ROW_TEXT[i]}"
    done
    cl_head "You ($CL_PERSON)"
    for i in "${!S_ROW_SEC[@]}"; do
        [ "${S_ROW_SEC[i]}" = 'y' ] && cl_line "${S_ROW_TAG[i]}" "${S_ROW_TEXT[i]}"
    done

    cl_head 'How to connect'
    if [ "${#S_ADDRS4[@]}" -eq 0 ]; then cl_line WARN 'This computer has no network address, so nobody can reach it. See Network.'; fi
    who=$CL_PERSON
    [ "$who" = 'root' ] && who='YOUR-ACCOUNT'
    for text in ${S_ADDRS4[@]+"${S_ADDRS4[@]}"}; do
        i="ssh $who@${text#* }"
        [ "$port" != 22 ] && i+=" -p $port"
        cl_line '' "$i      (adapter ${text%% *})"
    done
    cl_line '' 'From Windows: the same line in PowerShell or the Command Prompt, or PuTTY with that address.'

    cl_ssh_tries

    cl_head 'If this is a CloudShare machine'
    cl_line '' "CloudShare's help says (the toolbox cannot see or change any of it):"
    cl_line '' '- In the settings of the VM, "Allow SSH" must be ON. For a SaaS VM it is off and cannot be switched on.'
    if [ "$port" = 22 ]; then cl_line '' '- It names port 22 for SSH. This computer uses port 22.'
    else cl_line '' "- It names port 22 for SSH. This computer uses port $port, so CloudShare's own SSH connection may not find it."; fi
    case ${S_CFG[passwordauthentication]:-} in
        yes) cl_line '' '- Its SSH connection signs in with a user name and a password. Sign-in with a password is on here.' ;;
        no)
            if [ "$S_P_CANPW" = 1 ]; then cl_line '' '- Its SSH connection signs in with a user name and a password. Sign-in with a password is OFF here: P switches it on.'
            else cl_line '' '- Its SSH connection signs in with a user name and a password. Sign-in with a password is OFF here; the line about it above says which line of the settings decides.'; fi
            ;;
        *) cl_line '' '- Its SSH connection signs in with a user name and a password, so sign-in with a password must be on here.' ;;
    esac
    cl_line '' '- The account must exist on this computer AND be entered in CloudShare with the same password (Edit environment > Edit users & access). A password changed here must be changed there, too.'
    cl_line '' '- The console of the VM in the browser works whatever SSH does.'

    cl_blank
    cl_line '' 'Never done on this page, also not by F: another setting for root (PermitRootLogin), empty passwords, the firewall, AppArmor or SELinux switched off, another port, weaker encryption for old programs, looser checks of key files, a password set without asking.'
}

# ---- changing: the building blocks ------------------------------------------------------------
# Every change is recorded for "Put it back" BEFORE it is made, one closed record per step. A put-back may run
# in a new process (the guard's timer, Toolbox > Put it back): the cl_undo_after_* functions below work from the
# notes in the record alone and ask nothing.

cl_ssh_step() {
    # cl_ssh_step RESULT TEXT [WHY] - writes down how a step of F ended (0 = done)
    if [ "$1" -eq 0 ]; then
        S_DONE+=("$2")
        cl_log INFO "ssh: done: $2"
    else
        cl_clean "${3:-}"
        S_FAILED+=("$2${CL_OUT:+ - ${CL_OUT:0:160}}")
        cl_log WARN "ssh: did not work: $2${CL_OUT:+ - ${CL_OUT:0:160}}"
    fi
}

cl_ssh_find_units() {
    # Which units does the system have for SSH? -> S_UNIT, S_SOCKET
    local unit
    S_UNIT=''; S_SOCKET=''
    for unit in ssh.service sshd.service; do
        if cl_unit_exists "$unit"; then S_UNIT=$unit; break; fi
    done
    for unit in ssh.socket sshd.socket; do
        if cl_unit_exists "$unit"; then S_SOCKET=$unit; break; fi
    done
}

cl_ssh_target() {
    # Which unit switches SSH on here? -> CL_OUT. What is switched on already decides: a computer that runs SSH as
    # a plain service keeps doing so. When nothing is switched on: the socket unit on Ubuntu, where the system
    # listens itself and starts the one service at the first connection (and only when the unit is of that kind,
    # Accept=no); the plain service everywhere else (Debian and Kali ship ssh.socket switched off).
    local accept=''
    if [ -z "$S_SOCKET" ]; then CL_OUT=$S_UNIT; return 0; fi
    if [ -z "$S_UNIT" ]; then CL_OUT=$S_SOCKET; return 0; fi
    if cl_unit_enabled "$S_SOCKET" || cl_unit_active "$S_SOCKET"; then CL_OUT=$S_SOCKET; return 0; fi
    if cl_unit_enabled "$S_UNIT"; then CL_OUT=$S_UNIT; return 0; fi
    CL_OUT=$S_UNIT
    [ "${CL_ID:-}" = 'ubuntu' ] || return 0
    if cl_read -t 5 systemctl show -p Accept --value "$S_SOCKET"; then accept=$CL_OUT; fi
    CL_OUT=$S_UNIT
    [ "$accept" = 'no' ] && CL_OUT=$S_SOCKET
    return 0
}

cl_ssh_unit_record() {
    # cl_ssh_unit_record UNIT KIND TEXT - notes how a service is now (starts by itself, runs, masked) so that "Put
    # it back" can restore exactly that. KIND: ssh | holder. -> 1 when the record could not be made
    local unit=$1 en=0 act=0 mask=0
    cl_unit_enabled "$unit" && en=1
    cl_unit_active "$unit" && act=1
    cl_unit_masked "$unit" && mask=1
    # a mask hides that the service was set to start by itself; without this look, U would switch that off for good
    if [ "$mask" = 1 ] && cl_unit_linked "$unit"; then en=1; fi
    cl_undo_begin sshsvc "$3" || return 1
    cl_undo_note unit "$unit"
    cl_undo_note kind "$2"
    cl_undo_note enabled "$en"
    cl_undo_note active "$act"
    cl_undo_note masked "$mask"
    cl_undo_end
}

cl_undo_after_sshsvc() {
    # Puts a service back to how the record says it was.
    local dir=$1 unit en act mask
    cl_undo_get "$dir" unit
    unit=$CL_OUT
    [[ $unit =~ ^[A-Za-z0-9@:._\\-]+\.(service|socket)$ ]] || { CL_OUT='the record names no service'; return 1; }
    cl_undo_get "$dir" enabled; en=$CL_OUT
    cl_undo_get "$dir" active; act=$CL_OUT
    cl_undo_get "$dir" masked; mask=$CL_OUT
    # a service that is gone since then: nothing to put back
    cl_unit_exists "$unit" || { CL_OUT=''; return 0; }
    if [ "$mask" != 1 ] && cl_unit_masked "$unit"; then cl_run systemctl unmask "$unit"; fi
    if [ "$act" = 1 ]; then cl_unit_active "$unit" || cl_run systemctl start "$unit"
    elif cl_unit_active "$unit"; then cl_run systemctl stop "$unit"; fi
    if [ "$en" = 1 ]; then cl_unit_enabled "$unit" || cl_run systemctl enable "$unit"
    elif cl_unit_enabled "$unit"; then cl_run systemctl disable "$unit"; fi
    if [ "$mask" = 1 ] && ! cl_unit_masked "$unit"; then cl_run systemctl mask "$unit"; fi
    CL_OUT=''
    return 0
}

cl_undo_warn_sshsvc() {
    cl_undo_get "$1" kind
    if [ "$CL_OUT" = 'holder' ]; then CL_OUT='The service that had the SSH port is started again. If SSH uses that port now, one of the two will not get it.'
    else CL_OUT='The SSH service goes back to how it was before. If the toolbox had switched it on, it is stopped again: connections that are open stay open, but nobody gets in over SSH afterwards (the console of the VM still works).'; fi
}

cl_undo_after_sshacct() {
    # Puts an account back: the lock, the end date, the date of the last password change.
    local dir=$1 name what old
    cl_undo_get "$dir" name
    name=$CL_OUT
    cl_is_username "$name" || { CL_OUT='the record names no account'; return 1; }
    [ "$name" != 'root' ] || { CL_OUT='the record names root'; return 1; }
    # an account that is gone since then: nothing to put back
    LC_ALL=C timeout 10 getent passwd "$name" >/dev/null 2>&1 </dev/null || { CL_OUT=''; return 0; }
    cl_undo_get "$dir" what
    what=$CL_OUT
    case $what in
        unlock)
            cl_undo_get "$dir" expire
            old=$CL_OUT
            if [[ $old =~ ^[0-9]{1,6}$ ]]; then cl_run usermod -e "$old" "$name" || { CL_OUT="the end date of $name could not be set again"; return 1; }; fi
            cl_undo_get "$dir" hashlock
            if [ "$CL_OUT" = 1 ]; then cl_run usermod -L "$name" || { CL_OUT="the password of $name could not be locked again"; return 1; }; fi
            ;;
        pwexp)
            cl_undo_get "$dir" lastchg
            old=$CL_OUT
            [[ $old =~ ^[0-9]{1,6}$ ]] || { CL_OUT='the record has no date'; return 1; }
            cl_run chage -d "$old" "$name" || { CL_OUT="the date of the last password change of $name could not be set again"; return 1; }
            ;;
        *) CL_OUT='the record does not say what was changed'; return 1 ;;
    esac
    CL_OUT=''
    return 0
}

cl_undo_warn_sshacct() {
    cl_undo_get "$1" name
    CL_OUT="The account $CL_OUT goes back to how it was: locked, closed, or with a password that has run out. It cannot sign in then."
}

cl_undo_after_sshperm() {
    # Puts owner and rights of the key files back.
    local dir=$1 n i path owner mode home rc=0
    cl_undo_get "$dir" home
    home=$CL_OUT
    [[ $home == /?* ]] || { CL_OUT='the record names no home folder'; return 1; }
    cl_undo_get "$dir" n
    n=$CL_OUT
    [[ $n =~ ^[0-9]{1,2}$ ]] || { CL_OUT='the record has no list of files'; return 1; }
    for ((i = 1; i <= n; i++)); do
        cl_undo_get "$dir" "path$i"; path=$CL_OUT
        cl_undo_get "$dir" "owner$i"; owner=$CL_OUT
        cl_undo_get "$dir" "mode$i"; mode=$CL_OUT
        [[ $path == /* ]] && [ -e "$path" ] || continue
        [[ $owner =~ ^[0-9]+:[0-9]+$ ]] && [[ $mode =~ ^[0-7]{3,4}$ ]] || continue
        [ -L "$path" ] && continue
        cl_change_own "$home" "$path" chown "$owner" || rc=1
        cl_change_own "$home" "$path" chmod "$mode" || rc=1
    done
    CL_OUT=''
    [ "$rc" -eq 0 ] || CL_OUT='owner or rights of a key file could not be set again'
    return "$rc"
}

cl_undo_warn_sshperm() {
    CL_OUT='The key files get the owner and rights again that the SSH service refuses: sign-in with a key stops working for that account.'
}

cl_undo_after_sshfwd() {
    # Closes the port in firewalld again (now and for the next start).
    local dir=$1 port zones zone
    cl_undo_get "$dir" port
    port=$CL_OUT
    cl_is_port "$port" || { CL_OUT='the record names no port'; return 1; }
    cl_undo_get "$dir" zones
    zones=$CL_OUT
    for zone in $zones; do
        [[ $zone =~ ^[A-Za-z0-9_-]+$ ]] || continue
        cl_run firewall-cmd --zone="$zone" --remove-port="$port/tcp"
        cl_run firewall-cmd --permanent --zone="$zone" --remove-port="$port/tcp"
    done
    CL_OUT=''
    return 0
}

cl_undo_warn_sshfwd() {
    CL_OUT='Careful: this closes the port in the firewall of this computer again. If you are connected over SSH, you will not get back in afterwards (the console of the VM still works).'
}

cl_undo_warn_sshfile() {
    CL_OUT='The file /etc/nologin comes back: from then on the system lets only root sign in.'
}

cl_undo_after_ssh() {
    # After the SSH settings files are back: check them and load them. (Also run by the guard's timer in a new
    # process, so nothing here relies on what the page has read.)
    local sshd unit
    sshd=$(command -v sshd 2>/dev/null) || sshd=''
    if [ -z "$sshd" ] && [ -z "$S_ROOT" ] && [ -x /usr/sbin/sshd ]; then sshd=/usr/sbin/sshd; fi
    # while the service does not run (stopped, or no connection yet since the start of the computer) its folder is
    # missing, and then sshd refuses the check itself: that says nothing about the settings
    if [ -n "$sshd" ] && [ -z "$S_ROOT" ] && [ ! -d /run/sshd ]; then cl_run mkdir -p -m 0755 /run/sshd; fi
    if [ -n "$sshd" ] && ! LC_ALL=C timeout 15 "$sshd" -t >/dev/null 2>&1 </dev/null; then
        CL_OUT='the SSH settings that were put back have a mistake; the running service keeps the settings it has'
        return 1
    fi
    for unit in ssh.service sshd.service; do
        cl_unit_exists "$unit" || continue
        cl_run systemctl try-reload-or-restart "$unit"
        break
    done
    CL_OUT=''
    return 0
}

cl_undo_after_ufw() {
    # A record of toolbox 1.0: it holds a copy of the firewall's rule files, which are back now.
    cl_run ufw reload
    return 0
}

cl_undo_warn_ufw() {
    # What the person should know before this record is put back -> CL_OUT
    CL_OUT='Careful: this record was made by an older version of the toolbox. It puts the rule files of the firewall (ufw) back as they were then: the SSH port is closed again, and every firewall rule made since then is lost. If you are connected over SSH and the firewall is on, you will not get back in afterwards (the console of the VM still works).'
}

cl_undo_after_sshufw() {
    # Takes exactly the one rule out again that the toolbox added for SSH; a rule it took the place of comes back.
    cl_ufw_close "$1"
}

cl_undo_warn_sshufw() {
    cl_ufw_back_text "$1"
    CL_OUT="Careful: this takes the rule for the SSH port out of the firewall of this computer again (its other rules stay). ${CL_OUT}If you are connected over SSH and the firewall is on, you will not get back in afterwards (the console of the VM still works)."
}

cl_undo_warn_ssh() {
    CL_OUT='The SSH sign-in settings go back to what they were. Connections that are open now stay open; make sure your own way of signing in still works afterwards.'
}

cl_ssh_dropin_text() {
    # cl_ssh_dropin_text TEXT KEYWORD VALUE [add] -> CL_OUT: TEXT (the lines of the toolbox's own settings file)
    # with KEYWORD set to VALUE. The other lines are kept. With "add" the line is put beside others of that keyword
    # (the lists of allowed accounts add up).
    local text=$1 key=$2 value=$3 mode=${4:-} line word out='' have=0
    while IFS= read -r line || [ -n "$line" ]; do
        cl_trim "$line"
        line=$CL_OUT
        case $line in '' | '#'*) continue ;; esac
        word=${line%%[[:space:]=]*}
        if [ "${word,,}" = "${key,,}" ]; then
            if [ "$mode" != 'add' ]; then continue; fi
            [ "$line" = "$key $value" ] && have=1
        fi
        out+="$line"$'\n'
    done <<<"$text"
    [ "$have" = 1 ] || out+="$key $value"$'\n'
    CL_OUT=${out%$'\n'}
}

cl_ssh_dropin_now() {
    # -> CL_OUT, the lines of the toolbox's own settings file as it is now ('' when there is none)
    CL_OUT=''
    [ -r "$S_ROOT$S_DROPIN" ] && CL_OUT=$(cat "$S_ROOT$S_DROPIN" 2>/dev/null)
    return 0
}

cl_ssh_file_change() {
    # cl_ssh_file_change WHAT FILE RIGHTS TEXT [GUARD_SECONDS] - one settings file gets new content. A record for
    # "Put it back" first (with GUARD_SECONDS the guard is set on it before the change), then the file, then the
    # service checks it; a file that makes the settings wrong is put back at once. -> 0 done (CL_OUT = the record),
    # 1 not done (CL_OUT says why)
    local what=$1 file=$2 mode=$3 text=$4 guard=${5:-} dir why rc
    cl_undo_begin ssh "$what" || { CL_OUT='the copy of the old file could not be saved'; return 1; }
    dir=$CL_UNDO_DIR
    cl_undo_save "$S_ROOT$file" || { cl_undo_drop; CL_OUT='the copy of the old file could not be saved'; return 1; }
    cl_undo_end
    if [ -n "$guard" ] && ! cl_guard_start "$dir" "$guard"; then
        # nothing was changed: the record must not stay on the list of "Put it back"
        CL_UNDO_DIR=$dir
        cl_undo_drop
        CL_OUT='the safety net (the timer that puts the old settings back) could not be set'
        return 1
    fi
    if ! cl_write_file "$S_ROOT$file" "$mode" "$text"; then
        [ -n "$guard" ] && cl_guard_stop "$dir"
        CL_UNDO_DIR=$dir
        cl_undo_drop
        CL_OUT="the file $file could not be written"
        return 1
    fi
    if [ "$CL_DRYRUN" != 1 ]; then
        cl_ssh_conf_test
        rc=$?
        if [ "$rc" -ne 0 ]; then
            why=$CL_OUT
            [ -n "$guard" ] && cl_guard_stop "$dir"
            cl_put_back "$dir"
            if [ "$rc" -eq 1 ]; then CL_OUT="with the change the settings would have a mistake, so the toolbox took it back at once: $why"
            else CL_OUT='the service gave no answer when it was asked to check the new settings, so the toolbox took the change back at once'; fi
            return 1
        fi
    fi
    CL_OUT=$dir
    return 0
}

cl_ssh_do_restart() {
    # Starts the SSH service, or starts it again so that changed settings count. Connections that are open stay
    # open. -> 0 done; 1 not done (CL_OUT says why)
    local rc target why=''
    cl_ssh_conf_test
    rc=$?
    if [ "$rc" -eq 1 ]; then CL_OUT="the settings have a mistake, and a restart would leave this computer without SSH ($CL_OUT)"; return 1; fi
    if [ "$rc" -ne 0 ] && [ "$CL_DRYRUN" != 1 ]; then CL_OUT='the service gave no answer when it was asked to check its settings, and the toolbox does not restart what it could not check'; return 1; fi
    if [ -z "$S_UNIT" ] && [ -z "$S_SOCKET" ]; then CL_OUT='the system has no SSH service to start'; return 1; fi
    cl_ssh_target
    target=$CL_OUT
    if [ -n "$S_SOCKET" ] && [ "$target" = "$S_SOCKET" ]; then
        if ! cl_unit_active "$S_SOCKET"; then
            cl_run systemctl start "$S_SOCKET" || why=$CL_OUT
        fi
        if [ -n "$S_UNIT" ] && cl_unit_active "$S_UNIT"; then cl_run systemctl restart "$S_UNIT" || why=$CL_OUT; fi
    else
        cl_run systemctl restart "$target" || why=$CL_OUT
    fi
    S_PROBE_AT=-1000
    if [ -n "$why" ]; then CL_OUT=$why; return 1; fi
    CL_OUT=''
    return 0
}

cl_ssh_answers() {
    # 0 when the last test connection got an answer from the SSH service
    case $S_PROBE in methods | banner | in) return 0 ;; esac
    return 1
}

cl_ssh_root_note() {
    # -> CL_OUT: what switching sign-in with a password on means for root here. The toolbox never changes
    # PermitRootLogin, so where somebody set it to "yes" the page must not promise that root stays out.
    if [ "${S_CFG[permitrootlogin]:-}" = 'yes' ]; then
        CL_OUT='Careful: on this computer root may then sign in with a password as well, because the settings allow it (PermitRootLogin yes). The toolbox does not change that line; if root must stay out, set it to "no" there first.'
    else
        CL_OUT='root still cannot sign in with a password; the toolbox never changes that.'
    fi
}

# ---- F: force it on -----------------------------------------------------------------------------

cl_ssh_do_units() {
    # unmask, switch on. How a unit was before is noted first, for every unit this touches. (Starting is the last
    # step of F.)
    local target pre unit any=0
    local -a lift=() note=()
    cl_ssh_target
    pre=$CL_OUT
    for unit in "$S_UNIT" "$S_SOCKET"; do
        [ -n "$unit" ] && cl_unit_masked "$unit" || continue
        # a masked socket unit beside a plain service that is switched on stays as it is (see cl_ssh_read_unit)
        if [ "$unit" = "$S_SOCKET" ] && [ -n "$S_UNIT" ] && cl_unit_enabled "$S_UNIT"; then continue; fi
        lift+=("$unit")
    done
    if [ "${#lift[@]}" -gt 0 ]; then
        # a masked unit does not say what kind it is, so which unit gets switched on is only known afterwards
        for unit in "$S_SOCKET" "$S_UNIT"; do [ -n "$unit" ] && note+=("$unit"); done
    elif [ -n "$pre" ] && ! cl_unit_enabled "$pre"; then
        note=("$pre")
    else
        # nothing to switch on (a fresh installation does it itself)
        return 0
    fi
    for unit in "${note[@]}"; do
        cl_ssh_unit_record "$unit" ssh "SSH: $unit switched on (it was off or forbidden to start)" || { cl_ssh_step 1 'switch the SSH service on' 'the note for Put it back could not be saved, so nothing was changed'; return 1; }
    done
    for unit in ${lift[@]+"${lift[@]}"}; do
        cl_run systemctl unmask "$unit"
        cl_ssh_step $? "allowed $unit to start again (it was masked)" "$CL_OUT"
    done
    cl_ssh_target
    target=$CL_OUT
    if [ -n "$target" ] && ! cl_unit_enabled "$target"; then
        cl_run systemctl enable "$target"
        cl_ssh_step $? "SSH starts by itself with the computer now ($target)" "$CL_OUT"
    fi
    return 0
}

cl_ssh_do_firewall() {
    local port=${S_PORTS[0]:-22} zone rc=0
    if [ "$S_FW" = 'ufw' ]; then
        # the record holds the port (and a rule that has to give way): Put it back leaves every other rule alone
        if ! { cl_undo_begin sshufw "Firewall (ufw): port $port opened for SSH" && cl_ufw_note "$port" && cl_undo_end; }; then
            cl_undo_drop
            cl_ssh_step 1 "open port $port in the firewall (ufw)" 'what is there now could not be read or noted for Put it back, so nothing was changed'
            return 1
        fi
        cl_ufw_open "$port" 'SSH (CyberLAB toolbox)'
        cl_ssh_step $? "opened port $port for incoming connections in the firewall (ufw); the firewall is still on" "$CL_OUT"
    elif [ "$S_FW" = 'firewalld' ]; then
        if ! { cl_undo_begin sshfwd "Firewall (firewalld): port $port opened for SSH" && cl_undo_note port "$port" && cl_undo_note zones "$S_FW_ZONES" && cl_undo_end; }; then
            cl_undo_drop
            cl_ssh_step 1 "open port $port in the firewall (firewalld)" 'the note for Put it back could not be saved, so nothing was changed'
            return 1
        fi
        [ -n "$S_FW_ZONES" ] || rc=1
        for zone in $S_FW_ZONES; do
            cl_run firewall-cmd --zone="$zone" --add-port="$port/tcp" || rc=1
            cl_run firewall-cmd --permanent --zone="$zone" --add-port="$port/tcp" || rc=1
        done
        cl_ssh_step "$rc" "opened port $port in the firewall (firewalld, zone $S_FW_ZONES), now and for the next start; the firewall is still on" "$CL_OUT"
    fi
    return 0
}

cl_ssh_do_dropin() {
    # password sign-in on and / or the person on the Allow lists: one change of the toolbox's own settings file
    local text what=''
    cl_ssh_dropin_now
    text=$CL_OUT
    if [ "${1:-}" = 'pwon' ] || cl_ssh_has_fix pwon; then
        cl_ssh_dropin_text "$text" PasswordAuthentication yes
        text=$CL_OUT
        what='sign-in with a password switched on'
    fi
    if cl_ssh_has_fix allowuser; then
        cl_ssh_dropin_text "$text" AllowUsers "$CL_PERSON" add
        text=$CL_OUT
        what+="${what:+, }$CL_PERSON added to the accounts that may sign in"
    fi
    if cl_ssh_has_fix allowgroup; then
        cl_ssh_dropin_text "$text" AllowGroups "$S_P_PGROUP" add
        text=$CL_OUT
        what+="${what:+, }the group $S_P_PGROUP added to the groups that may sign in"
    fi
    text="# Written by the CyberLAB toolbox. It comes first, so it wins over the files after it.
# To take it away: in the CyberLAB toolbox, Toolbox > Put it back.
$text"
    if cl_ssh_file_change "SSH: $what" "$S_DROPIN" 0644 "$text"; then cl_ssh_step 0 "$what (file $S_DROPIN)"
    else cl_ssh_step 1 "$what" "$CL_OUT"; fi
    return 0
}

cl_ssh_deny_text() {
    # cl_ssh_deny_text TEXT KEYWORD TOKEN STAMP -> CL_OUT: TEXT without TOKEN in the first line of that keyword that
    # has it; the other names of the line stay, and a comment says what was there. -> 1 when no line has it
    local text=$1 key=$2 token=$3 stamp=$4 line word rest out='' hit=0 body vals remark
    local -a words=()
    while IFS= read -r line || [ -n "$line" ]; do
        cl_trim "$line"
        body=$CL_OUT
        word=${body%%[[:space:]=]*}
        # a remark at the end of the line is not a name: it is neither searched nor changed
        vals=${body#"$word"}; remark=''
        if [[ $vals == *[[:space:]]'#'* ]]; then remark=${vals#"${vals%%[[:space:]]'#'*}"}; vals=${vals%%[[:space:]]'#'*}; fi
        if [ "$hit" = 0 ] && [ "${word,,}" = "${key,,}" ] && cl_ssh_word_in "$token" "$vals"; then
            hit=1
            read -ra words <<<"$vals"
            rest=''
            for word in ${words[@]+"${words[@]}"}; do [ "$word" = "$token" ] || [ "$word" = '=' ] || rest+=" $word"; done
            out+="# The CyberLAB toolbox took \"$token\" out of the next line on $stamp. It was: $body"$'\n'
            [ -n "$rest" ] && out+="$key$rest$remark"$'\n'
            continue
        fi
        out+="$line"$'\n'
    done <<<"$text"
    CL_OUT=${out%$'\n'}
    [ "$hit" = 1 ]
}

cl_ssh_do_deny() {
    # Takes the person (or a group of theirs) out of DenyUsers / DenyGroups lines of somebody else's file. One
    # change and one saved copy per file.
    local i j file text mode stamp what did
    local -A seen=()
    printf -v stamp '%(%Y-%m-%d)T' -1
    for i in "${!S_DENY_KEY[@]}"; do
        file=${S_DENY_FILE[i]}
        [ -z "${seen[$file]:-}" ] || continue
        seen[$file]=1
        if ! text=$(cat -- "$S_ROOT$file" 2>/dev/null); then cl_ssh_step 1 "change $file" 'the file could not be read'; continue; fi
        what=''; did=''
        for j in "${!S_DENY_KEY[@]}"; do
            [ "${S_DENY_FILE[j]}" = "$file" ] || continue
            if cl_ssh_deny_text "$text" "${S_DENY_KEY[j]}" "${S_DENY_TOKEN[j]}" "$stamp"; then
                text=$CL_OUT
                what+="${what:+, }\"${S_DENY_TOKEN[j]}\" out of ${S_DENY_KEY[j]}"
            else
                cl_ssh_step 1 "take \"${S_DENY_TOKEN[j]}\" out of ${S_DENY_KEY[j]} in $file" 'the line is not there any more'
            fi
        done
        [ -n "$what" ] || continue
        mode=644
        if cl_read -t 3 stat -c %a -- "$S_ROOT$file" && [[ $CL_OUT =~ ^[0-7]{3,4}$ ]]; then mode=$CL_OUT; fi
        if cl_ssh_file_change "SSH: $what in $file" "$file" "$mode" "$text"; then cl_ssh_step 0 "took $what in $file (a copy of the file is kept)"
        else cl_ssh_step 1 "take $what in $file" "$CL_OUT"; fi
    done
    return 0
}

cl_ssh_do_unlock() {
    local name=$CL_PERSON lock=0 expire='' today
    [ "$S_P_KIND" = 'lockedhash' ] && lock=1
    printf -v today '%(%s)T' -1
    today=$((today / 86400))
    if [ -n "$S_P_EXPIRE" ] && [ "$today" -ge "$((10#$S_P_EXPIRE))" ]; then expire=$S_P_EXPIRE; fi
    if ! { cl_undo_begin sshacct "SSH: the account $name unlocked" && cl_undo_note name "$name" && cl_undo_note what unlock && cl_undo_note hashlock "$lock" && cl_undo_note expire "$expire" && cl_undo_end; }; then
        cl_undo_drop
        cl_ssh_step 1 "unlock the account $name" 'the note for Put it back could not be saved, so nothing was changed'
        return 1
    fi
    if [ "$lock" = 1 ] && [ -n "$expire" ]; then cl_run usermod -U -e '' "$name"
    elif [ "$lock" = 1 ]; then cl_run usermod -U "$name"
    else cl_run usermod -e '' "$name"; fi
    cl_ssh_step $? "unlocked the account $name" "$CL_OUT"
    return 0
}

cl_ssh_do_pwexp() {
    local name=$CL_PERSON stamp
    printf -v stamp '%(%Y-%m-%d)T' -1
    if ! { cl_undo_begin sshacct "SSH: the password of $name counts as changed on $stamp" && cl_undo_note name "$name" && cl_undo_note what pwexp && cl_undo_note lastchg "${S_P_LASTCHG:-0}" && cl_undo_end; }; then
        cl_undo_drop
        cl_ssh_step 1 "end the expiry of the password of $name" 'the note for Put it back could not be saved, so nothing was changed'
        return 1
    fi
    cl_run chage -d "$stamp" "$name"
    cl_ssh_step $? "the password of $name counts as changed today, so the system does not ask for a new one" "$CL_OUT"
    return 0
}

cl_ssh_do_keyfiles() {
    local name=$CL_PERSON entry path uid n=0 gid rc=0
    gid=$(LC_ALL=C timeout 5 id -g "$name" 2>/dev/null </dev/null)
    [[ $gid =~ ^[0-9]+$ ]] || gid=''
    if ! cl_undo_begin sshperm "SSH: owner and rights of the key files of $name repaired"; then
        cl_ssh_step 1 "repair the key files of $name" 'the note for Put it back could not be saved, so nothing was changed'
        return 1
    fi
    for entry in "${S_P_BAD[@]}"; do
        path=${entry%%|*}
        cl_read -t 3 stat -L -c '%u:%g %a' -- "$path" || continue
        n=$((n + 1))
        cl_undo_note "path$n" "$path"
        cl_undo_note "owner$n" "${CL_OUT%% *}"
        cl_undo_note "mode$n" "${CL_OUT##* }"
    done
    cl_undo_note n "$n"
    cl_undo_note home "$S_P_HOME"
    cl_undo_end
    for entry in "${S_P_BAD[@]}"; do
        path=${entry%%|*}
        uid=${entry#*|}
        uid=${uid%%|*}
        # (a path that became a link since the reading is left alone: cl_change_own refuses it)
        if [ "$uid" != "$S_P_UID" ] && [ "$uid" != 0 ]; then cl_change_own "$S_P_HOME" "$path" chown "$S_P_UID${gid:+:$gid}" || rc=1; fi
        cl_change_own "$S_P_HOME" "$path" chmod go-w || rc=1
    done
    cl_ssh_step "$rc" "repaired owner and rights of the key files of $name: only $name can write there now" "$CL_OUT"
    return 0
}

cl_ssh_do_unhold() {
    # Lets the held addresses of the lab network in again. The program that holds them keeps running.
    local entry prog where addr rc
    for entry in "${S_HOLDS[@]}"; do
        prog=${entry%%|*}
        addr=${entry##*|}
        where=${entry#*|}
        where=${where%|*}
        cl_ssh_private "${addr%/*}" || [ "${addr%/*}" = "$S_PEER" ] || continue
        if [ "$prog" = 'fail2ban' ]; then cl_run fail2ban-client set "$where" unbanip "$addr"
        else cl_run nft delete element "${where%% *}" sshguard "${where##* }" "{ $addr }"; fi
        rc=$?
        cl_ssh_step "$rc" "let the address $addr in again ($prog held it; $prog keeps running)" "$CL_OUT"
    done
    return 0
}

cl_ssh_do_holder() {
    local unit=$S_HOLD_UNIT port=${S_PORTS[0]:-22} rc=0
    cl_ssh_unit_record "$unit" holder "SSH: the service $unit, which had port $port, stopped and switched off" || { cl_ssh_step 1 "stop the service $unit" 'the note for Put it back could not be saved, so nothing was changed'; return 1; }
    cl_run systemctl stop "$unit" || rc=1
    cl_run systemctl disable "$unit" || rc=1
    cl_ssh_step "$rc" "stopped the service $unit, which had port $port, and switched it off" "$CL_OUT"
    return 0
}

cl_ssh_do_hostkeys() {
    local file
    for file in ${S_HK_BAD[@]+"${S_HK_BAD[@]}"}; do
        if cl_read -t 3 stat -c %a -- "$S_ROOT$file" && [[ $CL_OUT != *00 ]]; then
            cl_run chmod 600 -- "$S_ROOT$file"
            cl_ssh_step $? "closed the key file $file to other people" "$CL_OUT"
        fi
    done
    cl_run ssh-keygen -A
    cl_ssh_step $? "made this computer's own SSH keys (the missing ones, in /etc/ssh)" "$CL_OUT"
    return 0
}

cl_ssh_force() {
    # F: reads everything again, shows one numbered list, asks once, then does every step. A step that fails is
    # written down and the next one still runs. At the end the test connection again and a summary.
    local port fix n=0 text size name=$CL_PERSON every=0 dropin=0 restart=1 confbad=0 i kind lab='' was lead
    local -a plan=() steps=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_busy 'Reading everything again...'
    S_PROBE_AT=-1000
    cl_ssh_read
    port=${S_PORTS[0]:-22}
    if [ "${#S_FIXES[@]}" -eq 0 ] && [ "${#S_PROBLEMS[@]}" -gt 0 ]; then
        cl_note INFO 'Nothing the toolbox can repair by itself' "$(printf -- '- %s\n' "${S_PROBLEMS[@]}")" 'These need a person: each line says what to do.'
        return 0
    fi
    if [ "${#S_FIXES[@]}" -eq 0 ]; then
        # nothing is wrong: the "every kind of client" set
        every=1
        if [ -n "$S_SSHD" ] && [ "$S_CFG_READ" = 1 ] && [ "${S_CFG[passwordauthentication]:-}" = 'no' ] && cl_ssh_can_set passwordauthentication yes; then steps+=(dropin); fi
        if [ "$S_FW" = 'ufw' ] && [ "$S_FW_OPEN" = 2 ]; then steps+=(ufw); fi
    else
        for fix in install hostkeys unmask enable ufw firewalld pwon allowuser allowgroup deny unlock pwexp faillock nologin keyfiles unhold holder; do
            cl_ssh_has_fix "$fix" || continue
            case $fix in
                pwon | allowuser | allowgroup) [ "$dropin" = 1 ] && continue; dropin=1; steps+=(dropin) ;;
                unmask | enable) [[ " ${steps[*]-} " == *' units '* ]] || steps+=(units) ;;
                ufw | firewalld) steps+=(firewall) ;;
                *) steps+=("$fix") ;;
            esac
        done
    fi
    # the service is started (again) only when a step needs it: a firewall rule or an unlocked account counts at once
    if [ "$every" != 1 ]; then
        restart=0
        for fix in install hostkeys start restart pwon allowuser allowgroup deny holder; do
            cl_ssh_has_fix "$fix" && restart=1
        done
    fi
    if [ "$S_CONF_OK" != 1 ] && ! cl_ssh_has_fix install; then
        [ "$restart" = 1 ] && confbad=1
        restart=0
    fi
    for fix in ${steps[@]+"${steps[@]}"}; do
        text=''
        case $fix in
            install)
                size='the size could not be read: the list of packages is missing here or the package servers cannot be reached'
                cl_pkg_plan openssh-server && size=$CL_OUT
                text="Install the SSH service: the package openssh-server from the package servers of this system ($size). This needs a way to the package servers. An installed program is not taken away by \"Put it back\"."
                ;;
            hostkeys) text="Make this computer's own SSH keys in /etc/ssh (only the missing kinds) and close key files that are open to other people. New keys stay; this is not put back." ;;
            units)
                cl_ssh_target
                text="Let SSH start by itself with the computer ($CL_OUT)"
                cl_ssh_has_fix unmask && text+=', after lifting the ban on starting it (unmask)'
                text+='.'
                ;;
            firewall | ufw)
                if [ "$S_FW" = 'ufw' ] && [ "$every" = 1 ]; then text="Open port $port in the firewall of this computer (ufw) for every address and every adapter (now: $S_FW_NOTE). One rule; the firewall stays on."
                elif [ "$S_FW" = 'ufw' ] && [ "$S_FW_FIRST" = 1 ]; then text="Open port $port in the firewall of this computer (ufw) although one of its rules refuses it: $S_FW_RULE. Somebody may have wanted that; U brings that rule back. The firewall stays on."
                elif [ "$S_FW" = 'ufw' ]; then text="Open port $port for incoming connections in the firewall of this computer (ufw). One rule for that one port; the firewall stays on."
                else text="Open port $port in the firewall of this computer (firewalld, zone $S_FW_ZONES), now and for the next start. Only that port; the firewall stays on."; fi
                ;;
            dropin)
                text="Write the toolbox's own settings file $S_DROPIN:"
                if [ "$every" = 1 ] || cl_ssh_has_fix pwon; then
                    cl_ssh_root_note
                    text+=" sign-in with a password ON (everybody who can reach this computer can then try names and passwords). $CL_OUT"
                fi
                cl_ssh_has_fix allowuser && text+=" Your account $name is added to the accounts that may sign in (a line \"AllowUsers $name\"; the list in the other files stays)."
                cl_ssh_has_fix allowgroup && text+=" Your own group $S_P_PGROUP is added to the groups that may sign in (a line \"AllowGroups $S_P_PGROUP\")."
                ;;
            deny)
                for i in "${!S_DENY_KEY[@]}"; do
                    text+="${text:+ }Take \"${S_DENY_TOKEN[i]}\" out of the ${S_DENY_KEY[i]} line in ${S_DENY_FILE[i]} (line ${S_DENY_NO[i]}). That file is not the toolbox's: a copy is kept, the other names in the line stay."
                    [ "${S_DENY_KEY[i]}" = 'DenyGroups' ] && text+=" EVERYBODY in the group ${S_DENY_TOKEN[i]} may sign in over SSH afterwards."
                done
                ;;
            unlock) text="Unlock the account $name: its password counts again and its end date is taken away. Whoever locked it wanted nobody to sign in as $name." ;;
            pwexp) text="Mark the password of $name as changed today, so that the system does not ask for a new one at the sign-in. The password itself stays the same." ;;
            faillock) text="Forget the wrong passwords counted for $name, so that the system lets the account try again at once. This is not put back." ;;
            nologin) text='Take the file /etc/nologin away (a copy is kept), so that people other than root may sign in again.' ;;
            keyfiles)
                text="Repair the key files of $name so that the service accepts the keys: they belong to $name and nobody else can write there ("
                for i in "${!S_P_BAD[@]}"; do kind=${S_P_BAD[i]%%|*}; text+="${kind#"$S_ROOT"} "; done
                text="${text% })."
                ;;
            unhold)
                for kind in "${S_HOLDS[@]}"; do
                    i=${kind##*|}
                    if cl_ssh_private "${i%/*}" || [ "${i%/*}" = "$S_PEER" ]; then lab+="${lab:+, }$i"; fi
                done
                text="Let these addresses in again: $lab. ${S_HOLDS[0]%%|*} holds them after wrong passwords; it keeps running and keeps the addresses from the internet out. This is not put back."
                ;;
            holder) text="Stop the service $S_HOLD_UNIT, which has port $port, and keep it from starting with the computer. \"Put it back\" switches it on again. Whatever that service did for you stops." ;;
        esac
        n=$((n + 1))
        plan+=("$n. $text")
    done
    if [ "$restart" = 1 ]; then
        n=$((n + 1))
        if cl_ssh_has_fix start || cl_ssh_has_fix install || [ "$S_LISTEN" != 1 ]; then plan+=("$n. Start the SSH service.")
        elif [ "${#steps[@]}" -eq 0 ]; then plan+=("$n. Start the SSH service again. Connections that are open now stay open. A restart makes the service read its settings afresh and ends the short holds it puts on addresses after failed tries.")
        else plan+=("$n. Start the SSH service again, so that all of this counts. Connections that are open now stay open."); fi
    elif [ "$confbad" = 1 ] && [ -n "$S_CONF_ERR" ]; then
        plan+=('The SSH service is NOT started again: its settings have a mistake (see the page), and a restart would leave this computer without SSH.')
    elif [ "$confbad" = 1 ]; then
        plan+=('The SSH service is NOT started again: the toolbox could not check its settings for mistakes (see the page), and it does not restart what it could not check.')
    fi
    if [ "${#steps[@]}" -eq 0 ] && [ "$restart" = 0 ] && [ "$every" = 0 ]; then
        # nothing to do but (perhaps) a start that is not safe now, or the question for a missing password
        if [ "$confbad" = 1 ]; then
            cl_note INFO 'Nothing F can do yet' 'The step that is left is to start the SSH service (again), and the toolbox does not do that now: its settings have a mistake or could not be checked, and a restart would leave this computer without SSH. The page names the file and the line. Correct it, then press F again.'
        fi
        # a missing password: that question is the whole of F here. It is only asked when the account has none.
        if cl_ssh_has_fix askpw; then cl_ssh_offer_password "$name"; fi
        return 0
    fi
    cl_ssh_has_fix askpw && plan+=("After that the toolbox asks whether you want to set a password for $name. It never sets one without asking.")
    text='U on this page puts back what can be put back.'
    if [ "$S_INSSH" = 1 ]; then text+=" You are connected over SSH right now${S_PEER:+ (from $S_PEER)}: your connection normally stays open, it may stop for a moment. Nothing in this list takes a way in away."; fi
    if [ "$name" = 'root' ]; then text+=' You work as root itself: whatever F does, it never opens sign-in for root. Make an account of your own for that (Users and passwords > A).'; fi
    if [ "$every" = 1 ]; then
        # "nothing found" is only "nothing stands in the way" when everything could be read
        lead='Nothing stands in the way.'
        was='The toolbox found nothing to repair.'
        if [ "$S_UNREAD" -gt 0 ]; then
            lead='Nothing to repair was found.'
            was='The toolbox found nothing it can repair. But it could not read everything (the lines marked [ ?? ] on the page), so it does not say that nothing stands in the way.'
        fi
        if [ "${#steps[@]}" -eq 0 ]; then
            cl_confirm "$lead Start the SSH service again anyway?" "$was What is left to try is a restart:" "$(printf '%s\n' "${plan[@]}")" "$text" || return 0
        else
            cl_confirm "$lead Open SSH for every kind of client?" "$was For the case \"it looks fine and still does not connect\", this is what the toolbox will do:" "$(printf '%s\n' "${plan[@]}")" "$text" || return 0
        fi
    else
        cl_confirm 'Force SSH on now?' 'This is what the toolbox will do:' "$(printf '%s\n' "${plan[@]}")" "$text" || return 0
    fi

    S_DONE=(); S_FAILED=()
    cl_log INFO "ssh: F started (${#steps[@]} step(s), service started at the end: $restart)"
    for fix in ${steps[@]+"${steps[@]}"}; do
        case $fix in
            install)
                if cl_pkg_install 'Installing the SSH service' openssh-server; then cl_ssh_step 0 'installed the SSH service (openssh-server)'
                else cl_ssh_step 1 'install the SSH service' "$CL_OUT"; fi
                S_SSHD=$(command -v sshd 2>/dev/null) || S_SSHD=''
                if [ -z "$S_SSHD" ] && [ -x /usr/sbin/sshd ]; then S_SSHD=/usr/sbin/sshd; fi
                cl_ssh_find_units
                # a new installation is switched on like everything else here
                [ -n "$S_SSHD" ] && cl_ssh_do_units
                ;;
            hostkeys) cl_busy 'Making the keys of this computer...'; cl_ssh_do_hostkeys ;;
            units) cl_busy 'Switching SSH on...'; cl_ssh_do_units ;;
            firewall | ufw) cl_busy 'Opening the port in the firewall...'; cl_ssh_do_firewall ;;
            dropin)
                cl_busy 'Changing the settings...'
                if [ "$every" = 1 ]; then cl_ssh_do_dropin pwon; else cl_ssh_do_dropin; fi
                ;;
            deny) cl_busy 'Changing the settings...'; cl_ssh_do_deny ;;
            unlock) cl_ssh_do_unlock ;;
            pwexp) cl_ssh_do_pwexp ;;
            faillock)
                cl_run faillock --user "$name" --reset
                cl_ssh_step $? "forgot the wrong passwords counted for $name" "$CL_OUT"
                ;;
            nologin)
                if cl_undo_begin sshfile 'SSH: the file /etc/nologin taken away (it let only root sign in)' && cl_undo_save "$S_ROOT/etc/nologin" && cl_undo_end; then
                    cl_run rm -f -- "$S_ROOT/etc/nologin"
                    cl_ssh_step $? 'took the file /etc/nologin away (a copy is kept)' "$CL_OUT"
                else
                    cl_undo_drop
                    cl_ssh_step 1 'take the file /etc/nologin away' 'the copy could not be saved, so nothing was changed'
                fi
                ;;
            keyfiles) cl_ssh_do_keyfiles ;;
            unhold) cl_ssh_do_unhold ;;
            holder) cl_busy 'Freeing the port...'; cl_ssh_do_holder ;;
        esac
    done
    if [ "$restart" = 1 ] && { [ -n "$S_SSHD" ] || [ "$CL_DRYRUN" = 1 ]; }; then
        cl_busy 'Starting the SSH service...'
        was='started the SSH service again'
        if cl_ssh_has_fix start || cl_ssh_has_fix install || [ "$S_LISTEN" != 1 ]; then was='started the SSH service'; fi
        # a service that is not running now: its state is noted first, so that "Put it back" can stop it again
        cl_ssh_target
        i=$CL_OUT
        if [ -n "$i" ] && ! cl_unit_active "$i" && [[ " ${steps[*]-} " != *' units '* ]] && ! cl_ssh_has_fix install; then
            cl_ssh_unit_record "$i" ssh "SSH: the service $i started (it was not running)" || i=''
        fi
        if [ -z "$i" ] && [ "$CL_DRYRUN" = 1 ] && cl_ssh_has_fix install; then cl_ssh_step 0 'started the SSH service (after the installation)'
        elif [ -z "$i" ]; then cl_ssh_step 1 'start the SSH service' 'the system has no SSH service, or the note for Put it back could not be saved'
        elif cl_ssh_do_restart; then cl_ssh_step 0 "$was"
        else cl_ssh_step 1 'start the SSH service' "$CL_OUT"; fi
    fi
    cl_busy 'Checking again...'
    [ "$CL_DRYRUN" = 1 ] || sleep 1
    S_PROBE_AT=-1000
    cl_ssh_read
    cl_ssh_summary
    if [ "$name" != 'root' ] && { [ "$S_P_KIND" = 'nohash' ] || [ "$S_P_KIND" = 'empty' ]; } && [ "$S_P_KEYWAY" = 0 ] && [ -n "$S_SSHD" ]; then
        cl_ssh_offer_password "$name"
    fi
    return 0
}

cl_ssh_offer_password() {
    # Asks whether the person wants to set a password for the account, and sets it only after a yes.
    local name=$1
    [ "$name" != 'root' ] || return 0
    cl_confirm "Set a password for $name now?" "The account $name has no password, so it cannot sign in over SSH with one. The toolbox asks you for the new password twice; it is not shown and not written down anywhere." || return 0
    if cl_set_password "$name"; then
        S_PROBE_AT=-1000
        cl_note OK 'Password set' "$name has a password now. T on the page tries a sign-in with it."
    elif [ -n "$CL_OUT" ]; then cl_note FAIL 'Password not set' "$CL_OUT"; fi
    return 0
}

cl_ssh_summary() {
    # What is ready now, what is left and why - after F. Uses what cl_ssh_read found a moment ago.
    local kind='OK' title='SSH is ready on this computer' done='' failed='' left='' line
    for line in ${S_DONE[@]+"${S_DONE[@]}"}; do done+="- $line"$'\n'; done
    for line in ${S_FAILED[@]+"${S_FAILED[@]}"}; do failed+="- $line"$'\n'; done
    for line in ${S_PROBLEMS[@]+"${S_PROBLEMS[@]}"}; do left+="- $line"$'\n'; done
    done=${done%$'\n'}; failed=${failed%$'\n'}; left=${left%$'\n'}
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_note INFO 'Trial run' 'Nothing was changed. These steps would have been done (they are in the log as [DRY] lines):' "${done:-- none}" ${failed:+"Would not have worked:"} ${failed:+"$failed"}
        return 0
    fi
    if [ -n "$left" ]; then kind='WARN'; title='Not everything is ready yet'
    elif [ "$S_UNREAD" -gt 0 ]; then kind='WARN'; title='Done, but not everything could be read'
    elif [ -n "$failed" ]; then kind='WARN'; title='SSH answers, but a step did not work'; fi
    line='the firewall of this computer lets it in'
    if [ "$S_FW" = 'ufw' ] && [ "$S_FW_OPEN" = 2 ]; then line='the firewall of this computer lets it in from some addresses only (see its line on the page)'; fi
    if [ "$CL_PERSON" = 'root' ]; then
        if [ "$kind" = 'OK' ]; then kind='WARN'; title='SSH answers, but you work as root'; fi
        line="The service answers on port ${S_PORTS[0]:-22} and $line. You work as root itself, and this page does not check or open sign-in for root: make an account of your own (Users and passwords > A) and sign in with that."
    else
        line="The service answers on port ${S_PORTS[0]:-22}, $line, and your account may sign in. Whether a connection from outside arrives: W waits for one and shows it."
    fi
    if [ -n "$left" ]; then line='SSH is not ready yet.'
    elif [ "$S_UNREAD" -gt 0 ]; then line='Nothing that the toolbox can see stands in the way any more, but it could not read everything: the lines marked [ ?? ] on the page.'; fi
    cl_note "$kind" "$title" "$line" \
        ${done:+"Done:"} ${done:+"$done"} \
        ${failed:+"Did not work:"} ${failed:+"$failed"} \
        ${left:+"Still in the way:"} ${left:+"$left"} \
        'Every step is in the log (Toolbox > What the toolbox did). U on this page puts back what can be put back.'
    return 0
}

# ---- P, R, U ------------------------------------------------------------------------------------

cl_ssh_password() {
    # Password sign-in on or off, with one settings file of the toolbox's own that comes first. Switching it OFF
    # from inside an SSH session can lock the person out, so that runs under the guard: without a yes in time the
    # old setting comes back by itself.
    local now=${S_CFG[passwordauthentication]:-} want text dir guard='' rc
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$S_SSHD" ]; then cl_note INFO 'SSH is not installed' 'Install it first: F on the page.'; return 0; fi
    if [ "$S_CONF_OK" != 1 ]; then cl_note FAIL 'The settings have a mistake' 'The toolbox does not change SSH settings while they have a mistake. The page names the mistake.'; return 0; fi
    if [ "$S_CFG_READ" != 1 ]; then cl_note INFO 'Not changed' 'The toolbox could not read the settings of the SSH service just now (see the page), so it does not change them.'; return 0; fi
    if [ "$S_INCLUDE" != 1 ]; then
        cl_note INFO 'Not changed' 'The main SSH settings file (/etc/ssh/sshd_config) on this computer does not read extra files from /etc/ssh/sshd_config.d, so the toolbox has no safe place for its own setting. Nothing was changed.'
        return 0
    fi
    want='yes'
    [ "$now" = 'yes' ] && want='no'
    if ! cl_ssh_can_set passwordauthentication "$want"; then
        cl_note INFO 'Not changed' "The toolbox cannot switch sign-in with a password here: $CL_OUT." 'Nothing was changed. Change that line yourself, then press R.'
        return 0
    fi
    if [ "$now" = 'yes' ]; then
        want='no'
        text='Switch sign-in with a password OFF?'
        if [ "$S_INSSH" = 1 ]; then guard=120; fi
        if [ "$S_P_KEYWAY" != 1 ]; then
            cl_confirm "$text" "Careful: your account ($CL_PERSON) has no key on this computer that the service accepts. With password sign-in off it cannot sign in over SSH any more; only the console of the VM is left. Connections that are open now stay open." \
                ${guard:+"You are connected over SSH right now. After the change the toolbox waits $guard seconds for your yes. Without a yes the old setting comes back by itself."} || return 0
        else
            cl_confirm "$text" 'After that only people whose key is on this computer can sign in over SSH. Connections that are open now stay open.' \
                ${guard:+"You are connected over SSH right now. After the change the toolbox waits $guard seconds for your yes: open a second connection in that time and see that you still get in. Without a yes the old setting comes back by itself."} || return 0
        fi
    else
        want='yes'
        cl_ssh_root_note
        cl_confirm 'Switch sign-in with a password ON?' 'After that everybody who can reach this computer on the SSH port can try account names and passwords. That is normal in a closed lab network. Give the accounts good passwords, and do not do it on a computer the internet can reach.' "$CL_OUT" || return 0
    fi
    text='off'
    [ "$want" = 'yes' ] && text='on'
    cl_ssh_dropin_now
    cl_ssh_dropin_text "$CL_OUT" PasswordAuthentication "$want"
    if ! cl_ssh_file_change "SSH: sign-in with a password switched $text" "$S_DROPIN" 0644 "# Written by the CyberLAB toolbox. It comes first, so it wins over the files after it.
# To take it away: in the CyberLAB toolbox, Toolbox > Put it back.
$CL_OUT" "$guard"; then
        cl_note FAIL 'Not changed' "Sign-in with a password was not switched $text: $CL_OUT."
        return 0
    fi
    dir=$CL_OUT
    cl_run systemctl try-reload-or-restart "${S_UNIT:-ssh.service}"
    S_PROBE_AT=-1000
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    if [ -n "$guard" ]; then
        cl_confirm_timed "$guard" 'Sign-in with a password is off now. Keep it like this?' 'Before you answer: open a second SSH connection to this computer and see that you still get in. If you do not get in, answer N or do nothing.' 'Without a yes the old setting comes back by itself.'
        rc=$?
        case $rc in
            0)
                cl_guard_stop "$dir"
                if [ $? -eq 2 ]; then cl_note WARN 'Too late' 'The time was over a moment before your answer: sign-in with a password is on again. Do it once more if you want the change.'; return 0; fi
                ;;
            1)
                cl_guard_stop "$dir"
                cl_busy 'Putting the old setting back...'
                if cl_put_back "$dir"; then cl_note OK 'Taken back' 'Sign-in with a password is on again, as before.'
                else cl_note FAIL 'Not everything is back' "$CL_OUT"; fi
                return 0
                ;;
            *)
                cl_busy 'No answer: the system is putting the old setting back...'
                if cl_guard_wait "$dir" 60; then cl_note INFO 'Taken back' 'Nobody answered in time, so sign-in with a password is on again, as before.'
                else cl_note WARN 'Check the page' 'Nobody answered in time. The old setting should be back by now, but the toolbox could not see that happen. The page shows how it is.'; fi
                return 0
                ;;
        esac
    fi
    cl_busy 'Checking again...'
    cl_ssh_read
    if [ "${S_CFG[passwordauthentication]:-}" != "$want" ]; then
        cl_ssh_setter passwordauthentication
        text="The toolbox wrote its file, but for your account the service still says: sign-in with a password = ${S_CFG[passwordauthentication]:-unknown}."
        if [ -n "$S_SET_FILE" ] && [ "$S_SET_FILE" != "$S_DROPIN" ]; then text+=" Another settings file is read first and wins: $S_SET_FILE (line $S_SET_NO, \"PasswordAuthentication $S_SET_VAL\")."
        elif [ -n "$S_SET_MATCH" ]; then text+=" A rule for certain people or addresses decides instead: $S_SET_MATCH."; fi
        if [ -n "$S_SET_FILE" ] && [ "$S_SET_FILE" != "$S_DROPIN" ]; then cl_note WARN 'The setting did not take' "$text" 'The toolbox does not change files of other people: change that line there, then press R.'
        else cl_note WARN 'The setting did not take' "$text" 'Press R (restart) and look at the page again.'; fi
        return 0
    fi
    if [ "$want" = 'yes' ]; then
        case $S_P_KIND in
            hash) cl_note OK 'Password sign-in is on' 'People can now sign in over SSH with their account name and password.' ;;
            *)
                if [ "$CL_PERSON" = 'root' ]; then
                    # never a password for root from here: root with a password is what attackers try first
                    cl_note OK 'Password sign-in is on' 'People can now sign in over SSH with their account name and password.' 'You are working as root itself. The toolbox sets no password for root: make an account of your own (Users and passwords > A), give it administrator rights, and sign in with that.'
                    return 0
                fi
                if [ "$S_P_KIND" != 'nohash' ] && [ "$S_P_KIND" != 'empty' ]; then
                    cl_note OK 'Password sign-in is on' 'People can now sign in over SSH with their account name and password.' "For your own account ($CL_PERSON) the page says under \"You\" whether its password can be used."
                    return 0
                fi
                cl_note OK 'Password sign-in is on' "Your own account ($CL_PERSON) has no password yet, so it still cannot sign in with one."
                if cl_confirm "Set a password for $CL_PERSON now?"; then
                    if cl_set_password "$CL_PERSON"; then
                        if [ "${#S_PROBLEMS[@]}" -gt 1 ]; then cl_note OK 'Password set' "$CL_PERSON has a password now. Other things still stand in the way: the page lists them."
                        else cl_note OK 'Password set' "$CL_PERSON can now sign in over SSH with that password."; fi
                    elif [ -n "$CL_OUT" ]; then cl_note FAIL 'Password not set' "$CL_OUT"; fi
                fi
                ;;
        esac
    else
        cl_note OK 'Password sign-in is off' 'Only people whose key is on this computer can sign in over SSH now.'
    fi
    return 0
}

cl_ssh_restart() {
    # R: restart the service. The settings are checked before, and afterwards the toolbox looks whether it answers.
    local insess='' rc
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$S_UNIT" ]; then cl_note INFO 'SSH is not installed' 'Install it first: F on the page.'; return 0; fi
    cl_ssh_conf_test
    rc=$?
    if [ "$rc" -eq 1 ]; then cl_note FAIL 'Not restarted' 'The SSH settings have a mistake. A restart now would leave this computer without SSH, so the toolbox does not do it.' "$CL_OUT"; return 0; fi
    if [ "$rc" -ne 0 ]; then cl_note FAIL 'Not restarted' 'The service gave no answer when it was asked to check its settings. The toolbox does not restart what it could not check: a mistake in the settings would leave this computer without SSH.'; return 0; fi
    [ "$S_INSSH" = 1 ] && insess='You are connected over SSH right now: your connection normally stays open, it may stop for a moment. A restart cannot be taken back, so the toolbox checked the settings for mistakes first.'
    cl_confirm 'Restart the SSH service?' 'Connections that are open now stay open. New connections are refused for a moment. A restart also ends the short holds the service puts on addresses after failed tries.' ${insess:+"$insess"} || return 0
    cl_busy 'Restarting SSH...'
    if ! cl_ssh_do_restart; then cl_note FAIL 'Not restarted' "$CL_OUT"; return 0; fi
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    sleep 1
    cl_busy 'Checking again...'
    cl_ssh_read
    if cl_ssh_answers; then cl_note OK 'Restarted' 'The SSH service was restarted and answers again.'
    elif [ "$S_PROBE" = 'none' ] || [ "$S_PROBE" = 'refused' ]; then cl_note WARN 'Restarted, but it does not answer' 'The SSH service was restarted, but nothing answers on its port now. The page says what stands in the way; F repairs what it can.'
    else cl_note OK 'Restarted' 'The SSH service was restarted. The page shows what the test connection found.'; fi
    return 0
}

cl_ssh_putback() {
    # U: puts back everything this page changed, newest first.
    local i n=0 bad='' list='' warn
    local -a dirs=() texts=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_undo_list
    for i in "${!CL_U_DIR[@]}"; do
        cl_ssh_word_in "${CL_U_TAG[i]}" "$S_TAGS" || continue
        dirs+=("${CL_U_DIR[i]}")
        texts+=("${CL_U_TEXT[i]}")
        list+="- ${CL_U_WHEN[i]}  ${CL_U_TEXT[i]}"$'\n'
    done
    if [ "${#dirs[@]}" -eq 0 ]; then
        cl_note INFO 'Nothing to put back' 'This page has not changed anything on this computer that can be put back (or everything is back already).' 'Not on that list by their nature: an installed package, new keys of this computer, a password, released addresses.'
        return 0
    fi
    warn='What the toolbox repaired is taken away again, newest first. If SSH only works because of these changes, it stops working for new connections.'
    if [ "$S_INSSH" = 1 ]; then warn+=' You are connected over SSH right now: your connection normally stays open, but afterwards you may not get in again. Then only the console of the VM is left, and the toolbox cannot undo a put-back by itself.'; fi
    cl_confirm "Put back everything this page changed (${#dirs[@]})?" "${list%$'\n'}" "$warn" || return 0
    cl_busy 'Putting it back...'
    for i in "${!dirs[@]}"; do
        if cl_put_back "${dirs[i]}"; then n=$((n + 1))
        else bad+="- ${texts[i]}: ${CL_OUT:-not put back}"$'\n'; fi
    done
    S_PROBE_AT=-1000
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    if [ -z "$bad" ] && [ "$S_INSSH" = 1 ]; then
        # this connection stays open, so the person can still act: say at once when a NEW connection would not get in
        cl_busy 'Checking again...'
        sleep 1
        cl_ssh_read
        if [ "${#S_PROBLEMS[@]}" -gt 0 ]; then
            cl_note WARN 'Put back - and SSH is not ready any more' "$n change(s) of this page were put back. Your connection is still open, but a NEW connection would not get in now:" "$(printf -- '- %s\n' "${S_PROBLEMS[@]}")" 'Do not close this connection yet. Press F to repair it again, or make sure you can reach the console of the VM before you leave.'
            return 0
        fi
    fi
    if [ -z "$bad" ]; then cl_note OK 'Put back' "$n change(s) of this page were put back. The page shows how SSH is now."
    else cl_note FAIL 'Not everything is back' "$n change(s) were put back. These were not:" "$bad" 'The saved copies are still there: Toolbox > Put it back.'; fi
    return 0
}

# ---- T: try my password ---------------------------------------------------------------------------

cl_ssh_try() {
    # One real sign-in as the person, to this computer's own address, with a password typed here. The password goes
    # to the ssh program in an environment variable of that one process (ssh asks a helper for it: SSH_ASKPASS with
    # SSH_ASKPASS_REQUIRE=force); it is on no command line, in no file and not in the log. The helper file holds no
    # secret and is removed at once. Only the method "password" is offered: the helper answers whatever it is asked
    # with the password, so it must never meet the question for a NEW password that other methods can ask.
    local name=$CL_PERSON port=${S_PORTS[0]:-22} addr=${S_ADDR:-127.0.0.1} ver helper out rc line why='' rank=0
    if [ -z "$S_SSHD" ]; then cl_note INFO 'SSH is not installed' 'There is nothing to sign in to yet. F on the page installs it.'; return 0; fi
    if [ "$name" = 'root' ]; then
        cl_note INFO 'Not for root' 'You work as root itself. This page never tries or opens a sign-in for root, so there is nothing to try.' 'Make an account of your own first: Users and passwords > A.'
        return 0
    fi
    if ! cl_have ssh; then cl_note INFO 'Not possible here' 'This computer has no ssh program to sign in with (the package openssh-client). Try the sign-in from another computer and watch it with W.'; return 0; fi
    ver=$(LC_ALL=C timeout 5 ssh -V 2>&1 </dev/null | head -n 1)
    rc=0
    if [[ $ver =~ OpenSSH_([0-9]+)\.([0-9]+) ]]; then
        if [ "${BASH_REMATCH[1]}" -gt 8 ] || { [ "${BASH_REMATCH[1]}" -eq 8 ] && [ "${BASH_REMATCH[2]}" -ge 4 ]; }; then rc=1; fi
    fi
    if [ "$rc" = 0 ]; then
        cl_clean "${ver%%,*}"
        cl_note INFO 'Not possible here' "The ssh program on this computer is too old to be handed a password by another program (${CL_OUT:-its version could not be read}; that takes OpenSSH 8.4 or newer). Try the sign-in from another computer and watch it with W."
        return 0
    fi
    if [ "$S_LISTEN" = 0 ] && [ "$S_LISTEN_READ" = 1 ]; then cl_note INFO 'SSH is not running' 'Nothing listens on the SSH port, so a sign-in cannot be tried. F starts the service.'; return 0; fi
    if [ "$S_P_KBD" = 1 ]; then
        # known from the page: asked for a password that cannot be used, a person would think it was tried
        cl_note INFO 'Not tried' 'The service does not take a password in the plain way here (PasswordAuthentication no). It asks for it with a question instead, and T does not answer such questions. Sign in from another computer and watch with W, or switch the plain way on with P.'
        return 0
    fi
    cl_ask_secret "Password of $name (one real sign-in to $addr; a wrong password counts as a wrong try)" || return 0
    if [ -z "$CL_SECRET" ]; then cl_note INFO 'Not tried' 'No password was typed.'; return 0; fi
    helper=''
    if mkdir -p -m 0700 -- "$CL_STATE_DIR" 2>/dev/null; then helper=$(mktemp "$CL_STATE_DIR/askpass.XXXXXXXX" 2>/dev/null) || helper=''; fi
    if [ -z "$helper" ] || ! { printf '#!/bin/sh\nprintf "%%s\\n" "$CL_ASKPASS_VALUE"\n' >"$helper"; } 2>/dev/null || ! chmod 0700 -- "$helper" 2>/dev/null; then
        CL_SECRET=''
        [ -n "$helper" ] && rm -f -- "$helper" 2>/dev/null
        cl_note FAIL 'Not tried' "The toolbox could not make its helper file in $CL_STATE_DIR, so the sign-in was not tried."
        return 0
    fi
    cl_log INFO "ssh: T, one sign-in as $name to $addr port $port with a typed password (the password is not written down)"
    cl_busy 'Signing in...'
    out=$(CL_ASKPASS_VALUE=$CL_SECRET SSH_ASKPASS=$helper SSH_ASKPASS_REQUIRE=force LC_ALL=C timeout 25 ssh -F /dev/null -T \
        -o PreferredAuthentications=password -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 \
        -o IdentityAgent=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o GlobalKnownHostsFile=/dev/null \
        -o UpdateHostKeys=no -o ControlPath=none -o ConnectTimeout=6 -o LogLevel=ERROR -p "$port" -l "$name" -- "$addr" "echo $S_MARK" 2>&1 </dev/null)
    rc=$?
    CL_SECRET=''
    rm -f -- "$helper" 2>/dev/null
    if [[ $out == *"$S_MARK"* ]]; then
        cl_log INFO 'ssh: T, signed in'
        cl_note OK 'Signed in' "The password is right, and SSH let $name in (tried from this computer itself, address $addr, port $port)." 'So name and password work. From another computer they work as soon as a connection reaches this one: W shows whether one arrives.'
        return 0
    fi
    # what the service itself wrote about this try
    while IFS= read -r line; do
        cl_ssh_say "$line" || continue
        if [ "$S_SAY_RANK" -ge "$rank" ] && [ "$S_SAY_RANK" -ge 4 ]; then rank=$S_SAY_RANK; why=$S_SAY_TEXT; fi
    done < <(cl_ssh_log -30s | grep -F -- "$name" | tail -n 20)
    cl_log INFO "ssh: T, not signed in (exit code $rc)"
    case $out in
        *'password has expired'* | *'Password change required'* | *'required to change your password'*)
            cl_note WARN 'The password is right, but it has run out' "The service took the password of $name and then asked for a new one, which a program cannot give. F marks the password as changed today (it asks first)."
            ;;
        *'currently not available'*)
            cl_note WARN 'The password is right, but the account has no shell' "The service took the password, and the system then sent $name away: the account has no shell to work in. The page says so under \"You\"."
            ;;
        # the helper could not be started: this comes with a "Permission denied" of its own, so it is looked at first
        *'ssh_askpass'*) cl_note FAIL 'Not tried' "The ssh program could not start the toolbox's helper in $CL_STATE_DIR (programs may not be started from that folder), so the password never left the toolbox." ;;
        *'Permission denied'*)
            if [ -n "$why" ]; then cl_note WARN 'Not signed in' "The service refused the sign-in of $name. Its own log says: $why."
            elif [ "$S_P_KBD" = 1 ] && [[ $out != *password* ]]; then cl_note INFO 'Not tried' "The service does not take a password in the plain way here (PasswordAuthentication no). It asks for it with a question instead, and T does not answer such questions, so your password was not tried. Sign in from another computer and watch with W, or switch the plain way on with P."
            elif [ "$S_P_PWWAY" = 0 ] || [[ $out != *password* ]]; then cl_note WARN 'Not signed in' "The service does not take a password for $name at all: sign-in with a password is off. P switches it on."
            else cl_note WARN 'Not signed in' "The service refused this name and password. Most often the password is wrong. An account that is locked or kept out by a list looks the same; the page says under \"You\" whether that is so."; fi
            ;;
        *'Connection refused'*) cl_note WARN 'Not signed in' "Nothing answers on port $port of $addr. F starts the service." ;;
        *'Connection closed'* | *'Connection reset'* | *'kex_exchange_identification'*)
            # an account that is closed or kept out is sent away like this, too: the service's own log knows which
            if [ -n "$why" ]; then cl_note WARN 'Not signed in' "The service ended the sign-in of $name. Its own log says: $why."
            else cl_note WARN 'Not signed in' 'The service closed the connection, and its log does not say why. Most often it does that before it asks for the password, for a short time, to an address with several failed tries. Wait half a minute, or press R, and try again.'; fi
            ;;
        *)
            if [ "$rc" -eq 124 ]; then cl_note WARN 'Not signed in' "No answer from port $port of $addr within 25 seconds."
            else
                cl_clean "$(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"
                cl_note WARN 'Not signed in' "The sign-in ended in a way the toolbox does not know${why:+ (the log of the service says: $why)}. The ssh program said: ${CL_OUT:0:200}"
            fi
            ;;
    esac
    return 0
}

# ---- W: wait for a connection ---------------------------------------------------------------------

cl_ssh_wait() {
    # Follows the log of the SSH service for up to a minute, or until a key, and says in plain words what arrives.
    local secs=60 fd pid line began end left last=-1 n=0 out=0 best=0 shown='' text i
    local -a seen=()
    if [[ ${CL_SSH_WAIT:-} =~ ^[0-9]{1,3}$ ]] && [ "$CL_SSH_WAIT" -gt 0 ]; then secs=$CL_SSH_WAIT; fi
    if ! cl_have journalctl; then cl_note INFO 'Not possible here' 'This computer has no system log that the toolbox can follow (the program journalctl is missing).'; return 0; fi
    if [ -z "$S_SSHD" ]; then cl_note INFO 'SSH is not installed' 'No connection can arrive: the SSH service is not installed. F on the page installs it.'; return 0; fi
    if [ "$S_LISTEN_READ" = 1 ] && [ "$S_LISTEN" = 0 ]; then cl_note INFO 'SSH is not running' 'No connection can arrive: nothing listens on the SSH port of this computer. F starts the service.'; return 0; fi
    cl_drain_keys
    cl_log INFO "ssh: W, following the log of the SSH service for $secs seconds"
    exec {fd}< <(LC_ALL=C exec timeout $((secs + 15)) journalctl -f -n 0 -q -o short-iso --no-pager -t sshd -t sshd-session -t sshd-auth 2>/dev/null </dev/null)
    pid=${!:-}
    began=$SECONDS
    end=$((SECONDS + secs))
    while :; do
        left=$((end - SECONDS))
        [ "$left" -le 0 ] && break
        if [ "$left" != "$last" ] && { [ "$CL_MODE" = 'tui' ] || [ "$last" = -1 ]; }; then
            cl_busy "Waiting for a connection: $left seconds left. Connect now from the other computer. Any key stops.${shown:+
$shown}"
        fi
        last=$left
        if IFS= read -r -t 1 -u "$fd" line; then
            if cl_ssh_say "$line"; then
                n=$((n + 1))
                text="${S_SAY_WHEN#* }  ${S_SAY_ADDR:-the same connection}: $S_SAY_TEXT"
                if cl_ssh_own "${S_SAY_ADDR:-x}"; then text+=' (this computer itself)'
                else
                    out=$((out + 1))
                    [ "$S_SAY_RANK" -gt "$best" ] && best=$S_SAY_RANK
                fi
                seen+=("$text")
                shown=''
                for ((i = ${#seen[@]} - 5; i < ${#seen[@]}; i++)); do [ "$i" -ge 0 ] && shown+="${seen[i]}"$'\n'; done
                [ "$CL_MODE" = 'tui' ] || cl_busy "$text"
                last=-2
            fi
        elif [ $? -le 128 ]; then
            # the log program ended: nothing more will come
            break
        fi
        if [ "$CL_TESTMODE" != 1 ] && cl_key 0.05; then break; fi
        [ "$CL_GONE" = 1 ] && break
    done
    exec {fd}<&-
    [ -n "$pid" ] && kill "$pid" 2>/dev/null
    secs=$((SECONDS - began))
    [ "$secs" -lt 1 ] && secs=1
    if [ "$n" -eq 0 ]; then
        if { [ "$S_LISTEN" = 1 ] || cl_ssh_answers; } && [ "$S_SCOPE" != 'self' ] && [ "${#S_HOLDS[@]}" -eq 0 ] && { [ "$S_FW" = 'none' ] || { [ "$S_FW_OPEN" = 1 ] && { [ "$S_FW" = 'ufw' ] || [ "$S_FW" = 'firewalld' ]; }; }; }; then
            cl_note INFO 'Nothing arrived' "No connection reached the SSH service in $secs seconds. The service listens and the firewall of this computer lets the port in, so if somebody tried in that time, the try never got to this computer: then the cause is outside this computer. A wrong address or port, the network on the way, or a setting of the lab platform (for CloudShare: \"Allow SSH\" on the VM)."
        else
            cl_note INFO 'Nothing arrived' "No connection reached the SSH service in $secs seconds. If somebody tried in that time, the try got lost before the service saw it: either on this computer (see the firewall line and the lines marked [FAIL] or [ ?? ] on the page), or outside this computer (a wrong address or port, the network on the way, a setting of the lab platform)."
        fi
        return 0
    fi
    text='The last line shows how far the last connection got.'
    [ "$best" -eq 9 ] && text='A sign-in worked: connections from outside arrive and get in.'
    [ "$best" -lt 9 ] && [ "$best" -ge 3 ] && text='Connections from outside arrive at the service; the sign-in is what fails. The lines say why.'
    [ "$best" -lt 3 ] && text='A connection arrived at the service but did not get as far as a sign-in.'
    [ "$out" -eq 0 ] && text='All of this came from this computer itself (a test of the toolbox, or somebody who works on this computer). Nothing arrived from another computer.'
    shown=''
    for ((i = ${#seen[@]} - 8; i < ${#seen[@]}; i++)); do [ "$i" -ge 0 ] && shown+="${seen[i]}"$'\n'; done
    cl_note OK 'This arrived' "$shown" "$text"
    return 0
}

cl_job_ssh() {
    while :; do
        cl_busy 'Checking what SSH needs on this computer...'
        cl_ssh_read
        cl_ssh_page
        cl_page_show 'F force it on   P password on/off   R restart   T try my password   W wait for a connection   U put it back   Esc back' 'FPRTWU'
        case $CL_KEY in
            F) cl_ssh_force ;;
            P) cl_ssh_password ;;
            R) cl_ssh_restart ;;
            T) cl_ssh_try ;;
            W) cl_ssh_wait ;;
            U) cl_ssh_putback ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 52-vnc.sh - Remote desktop (VNC): everything a VNC connection needs on this computer on
# one page (a desktop, a VNC server, its own password, the port, the firewall), "force it
# on", start or stop the person's own server, its password, wait for a connection, and
# put back what this page changed.
#
# Never done here: a VNC server without a password, a server for root, switching the
# firewall off, TightVNC's extra X11 port left open for other computers when the toolbox
# starts the server, a password shown or logged. The VNC password is kept in one place only: the person's own file.
# ======================================================================================

# For test runs only (empty or the default in real use): a folder put in front of the system paths this page
# reads and writes, what stands in for /dev/tcp, and how many seconds W waits.
V_ROOT="${CL_VNC_ROOT:-}"
V_TCP="${CL_VNC_TCP:-/dev/tcp}"
V_WAIT="${CL_VNC_WAIT:-60}"

V_GEOMETRY='1280x800'
V_TIGHT_UNIT='cyberlab-vnc.service'
V_PATH='/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'
V_PKG_SERVER='tigervnc-standalone-server tigervnc-common tigervnc-tools'
V_PKG_DESKTOP='xfce4 xfce4-terminal dbus-x11'
V_MARK='# Written by the CyberLAB toolbox (Remote desktop (VNC)).'

V_AS=''
V_UID=''
V_GROUP=''
V_HOME=''
V_SHELL='/bin/sh'
V_LANG='C.UTF-8'
V_ROOTSELF=0
V_PW='unknown'
V_PW_OPEN=0
V_PWFILE=''
V_DESK=''
V_DESK_XFCE=0
V_DM=''
V_GREETER=0
V_AT_SCREEN=''
V_SESS_READ=1
V_HAVE_TIGER=0
V_HAVE_TIGHT=0
V_VER_TIGER=''
V_VER_TIGHT=''
V_OTHERS=''
V_XRDP=0
V_KIND=''
V_SS_OK=1
V_L_PORT=()
V_L_SCOPE=()
V_L_PROG=()
V_L_PID=()
V_L_UID=()
V_L_USER=()
V_L_DISP=()
V_L_START=()
V_X_PORT=()
V_X_PID=()
V_MY_PORT=''
V_MY_DISP=''
V_MY_SCOPE=''
V_MY_PROG=''
V_MY_PID=''
V_MY_START=''
V_MY_KIND=''
V_MY_X11=''
V_NEW_DISP=''
V_NEW_WHY=''
V_PORT=5901
V_RFB=''
V_RFB_VER=''
V_RFB_TYPES=''
V_RFB_SUB=''
V_RFB_SIGN=''
V_RFB_TEXT=''
V_RFB_KEPT=''
V_ASKED=()
V_BOOT='no'
V_BOOT_UNIT=''
V_BOOT_DISP=''
V_UNIT_ACTIVE=''
V_FW='none'
V_FW_OPEN=1
V_FW_NOTE=''
V_FW_DENY=0
V_FW_RULE=''
V_PROBLEMS=()
V_FIXES=()
V_UNREAD=0
V_WHY=''
V_B_FILES=()
V_B_OWN=()
V_B_UNIT=''
V_SECRET=''
V_EV=''
V_EV_ADDR=''
V_EV_WHEN=''
V_LG_WHEN=''
V_LG_ADDR=''
V_T_ARR=0
V_T_WRONG=0
V_T_IN=0
V_T_LOCKED=0
V_T_LOCAL=0
V_T_LAST=''
V_W_FROM=0
V_W_ARR=0
V_W_LOCAL=0

# What the toolbox asks a VNC port: the first bytes of the VNC protocol and nothing more. It reads the greeting,
# answers with its own version and reads the list of sign-in kinds. When the encrypted kind (19, "VeNCrypt") is on
# the list it also asks which kinds are inside it: one of them is "encrypted, but no password" (257, 260), and a
# server that offers it lets people in without a password although kind 1 is not on the first list. It never tries
# a sign-in and sends nothing secret. TigerVNC still counts
# every connection that ends without a sign-in, and after five from one address it turns that address away for a
# while (BlacklistThreshold in Xtigervnc(1)): so a server is asked ONCE and the answer is kept (cl_vnc_ask).
# Run by a bash of its own under a time limit; $1 is what to open.
V_PROBE_SH='export LC_ALL=C
trap "" PIPE
case $1 in
    /dev/tcp/*) exec 9<>"$1" || exit 3; exec 8>&9 ;;
    *) exec 9<"$1" || exit 3; exec 8>/dev/null ;;
esac
B=0; C=""; W=0; T=""
byte() { C=""; IFS= read -r -d "" -n 1 -t 3 C <&9 || return 1; if [ -z "$C" ]; then B=0; else printf -v B "%d" "\"$C"; B=$((B & 255)); fi; return 0; }
word() { local i; W=0; for i in 1 2 3 4; do byte || return 1; W=$(((W << 8) | B)); done; return 0; }
text() { local n=$1; T=""; [ "$n" -gt 120 ] && n=120; while [ "$n" -gt 0 ]; do byte || break; if [ "$B" -ge 32 ] && [ "$B" -lt 127 ]; then T+=$C; else T+=" "; fi; n=$((n - 1)); done; return 0; }
hello=""
IFS= read -r -t 3 -n 12 hello <&9
hello=${hello//[^ -~]/}
case $hello in
    "RFB "[0-9][0-9][0-9].[0-9][0-9][0-9]) ;;
    "") printf "silent||"; exit 0 ;;
    *) printf "other|%s|" "${hello//|/ }"; exit 0 ;;
esac
major=$((10#${hello:4:3})); minor=$((10#${hello:8:3}))
if [ "$major" -eq 3 ] && [ "$minor" -lt 7 ]; then
    printf "RFB 003.003\n" >&8
    word || { printf "half|%s|" "$hello"; exit 0; }
    if [ "$W" -eq 0 ]; then word && text "$W"; printf "refused|%s|%s" "$hello" "$T"; exit 0; fi
    printf "ok|%s|%s" "$hello" "$W"; exit 0
fi
if [ "$major" -eq 3 ] && [ "$minor" -eq 7 ]; then printf "RFB 003.007\n" >&8; else printf "RFB 003.008\n" >&8; fi
byte || { printf "half|%s|" "$hello"; exit 0; }
n=$B
if [ "$n" -eq 0 ]; then word && text "$W"; printf "refused|%s|%s" "$hello" "$T"; exit 0; fi
types=""; enc=0; sub=""
while [ "$n" -gt 0 ]; do byte || break; types+="$B "; [ "$B" -eq 19 ] && enc=1; n=$((n - 1)); done
if [ "$enc" -eq 1 ] && [ "$n" -eq 0 ]; then
    printf "\\023" >&8
    if byte && [ "$B" -eq 0 ] && byte && [ "$B" -ge 2 ]; then
        printf "\\000\\002" >&8
        if byte && [ "$B" -eq 0 ] && byte; then
            n=$B
            while [ "$n" -gt 0 ]; do word || break; sub+="$W "; n=$((n - 1)); done
            [ "$n" -eq 0 ] || sub=""
        fi
    fi
fi
printf "ok|%s|%s|%s" "$hello" "${types% }" "${sub% }"'

# ---- small helpers --------------------------------------------------------------------------

cl_vnc_fix() {
    # cl_vnc_fix NAME - 0 when that step is on the list of what F would do
    [[ " ${V_FIXES[*]:-} " == *" $1 "* ]]
}

cl_vnc_kind_name() {
    # cl_vnc_kind_name KIND -> CL_OUT, the name people know
    case $1 in tiger) CL_OUT='TigerVNC' ;; tight) CL_OUT='TightVNC' ;; *) CL_OUT='VNC' ;; esac
}

cl_vnc_wrapper() {
    # cl_vnc_wrapper KIND -> CL_OUT, the program's own start command (never the "vncserver" alternative)
    case $1 in tiger) CL_OUT='tigervncserver' ;; tight) CL_OUT='tightvncserver' ;; *) CL_OUT=''; return 1 ;; esac
}

cl_vnc_is_local() {
    # 0 when ADDRESS is this computer itself
    case $1 in 127.* | '::1' | '[::1]' | 'localhost' | '::ffff:127.'* | '[::ffff:127.'*) return 0 ;; esac
    return 1
}

cl_vnc_plain_text() {
    # 0 when TEXT holds only the letters, digits and signs every keyboard and every VNC program agree on
    local LC_ALL=C
    [[ $1 != *[!\ -~]* ]]
}

cl_vnc_inside() {
    # cl_vnc_inside DISPLAY - 0 when the toolbox itself runs in a window of that VNC desktop (sudo keeps DISPLAY).
    # Stopping that desktop closes the window, and the toolbox with it, before it has finished.
    local d=${DISPLAY:-}
    local re='^:([0-9]{1,2})(\.[0-9]+)?$'
    [[ ${1:-} =~ ^[0-9]{1,2}$ ]] || return 1
    [[ $d =~ $re ]] || return 1
    [ "$((10#${BASH_REMATCH[1]}))" -eq "$((10#$1))" ]
}

cl_vnc_person_env() {
    # cl_vnc_person_env NAME -> V_AS, V_UID, V_GROUP, V_HOME, V_SHELL, V_LANG, V_PWFILE. 1 when the account is not
    # known. The VNC server and its files belong to this account, never to root.
    local entry key value
    V_AS=$1; V_UID=''; V_GROUP=''; V_HOME=''; V_SHELL='/bin/sh'; V_LANG='C.UTF-8'; V_PWFILE=''
    cl_read getent passwd "$1" || return 1
    entry=${CL_OUT%%$'\n'*}
    IFS=: read -r _ _ V_UID V_GROUP _ V_HOME V_SHELL <<<"$entry"
    [[ $V_UID =~ ^[0-9]+$ && $V_GROUP =~ ^[0-9]+$ ]] || { V_UID=''; V_GROUP=''; V_HOME=''; return 1; }
    [ -n "$V_SHELL" ] || V_SHELL='/bin/sh'
    [ -d "$V_HOME" ] || { V_HOME=''; return 1; }
    V_PWFILE="$V_HOME/.vnc/passwd"
    # the language of the desktop: the one this computer is set to
    if [ -r "$V_ROOT/etc/default/locale" ]; then
        while IFS='=' read -r key value; do
            [ "$key" = 'LANG' ] || continue
            value=${value%\"}; value=${value#\"}
            [[ $value =~ ^[A-Za-z0-9_.@-]{1,40}$ ]] && V_LANG=$value
        done <"$V_ROOT/etc/default/locale"
    fi
    return 0
}

cl_vnc_as() {
    # cl_vnc_as COMMAND ARGS... - a changing command run as the person (never as root), in a clean environment of
    # that account (cl_run sets LC_ALL=C, which must not end up in the person's desktop). What the command prints
    # goes through a file of the person first: a VNC server stays in the background, and it must not keep the
    # toolbox waiting for the end of its output. -> CL_OUT, CL_RC like cl_run
    cl_run -t 90 runuser -u "$V_AS" -- env -i "HOME=$V_HOME" "USER=$V_AS" "LOGNAME=$V_AS" "SHELL=$V_SHELL" "PATH=$V_PATH" "LANG=$V_LANG" \
        /bin/sh -c 'cd "$HOME" || exit 1; t=$(mktemp) || exit 1; "$@" >"$t" 2>&1 </dev/null 3<&- 4>&-; rc=$?; cat "$t"; rm -f "$t"; exit "$rc"' sh "$@"
}

cl_vnc_addresses() {
    # -> CL_OUT: the addresses of this computer, one to a line (at most three)
    local dev addr list='' n=0
    if cl_read ip -o -4 addr show scope global; then
        while read -r _ dev _ addr _; do
            [ -n "$addr" ] || continue
            addr=${addr%/*}
            cl_is_ipv4 "$addr" || continue
            list+="${list:+$'\n'}$addr"
            n=$((n + 1))
            [ "$n" -ge 3 ] && break
        done <<<"$CL_OUT"
    fi
    CL_OUT=$list
}

cl_vnc_tunnel_line() {
    # cl_vnc_tunnel_line PORT -> CL_OUT: the one line that carries VNC through SSH
    local port=$1 addr
    cl_vnc_addresses
    addr=${CL_OUT%%$'\n'*}
    CL_OUT="ssh -L $port:localhost:$port ${CL_PERSON}@${addr:-ADDRESS}"
}

# ---- reading (changes nothing) --------------------------------------------------------------

cl_vnc_sign() {
    # From V_RFB_TYPES and V_RFB_SUB -> V_RFB_SIGN: nopass (a way in without any password), own (the server asks
    # for the VNC password), other (another kind of sign-in, for example the account's own password), unknown (the
    # toolbox could not read enough to say).
    local t=" $V_RFB_TYPES " u=" $V_RFB_SUB "
    V_RFB_SIGN='unknown'
    [ -n "$V_RFB_TYPES" ] || return 0
    # (TigerVNC repeats its plain kinds inside the encrypted one, so "1" can stand in either list)
    if [[ $t == *' 1 '* || $u == *' 1 '* || $u == *' 257 '* || $u == *' 260 '* ]]; then V_RFB_SIGN='nopass'; return 0; fi
    # the encrypted kind without the list of what is inside it: "no password" could hide there. The same holds
    # for the older encrypted kind (18), which the toolbox does not open.
    if [[ $t == *' 19 '* ]] && [ -z "$V_RFB_SUB" ]; then return 0; fi
    if [[ $t == *' 18 '* ]]; then return 0; fi
    if [[ $t == *' 2 '* || $t == *' 16 '* || $u == *' 2 '* || $u == *' 258 '* || $u == *' 261 '* ]]; then V_RFB_SIGN='own'; return 0; fi
    V_RFB_SIGN='other'
    return 0
}

cl_vnc_probe() {
    # cl_vnc_probe HOST PORT - asks a port what it is. -> V_RFB: ok (a VNC server; V_RFB_TYPES = the kinds of
    # sign-in it offers, as numbers; V_RFB_SUB = the kinds inside the encrypted kind; V_RFB_SIGN as cl_vnc_sign),
    # refused (a VNC server that turns everybody away; V_RFB_TEXT = its reason), half (a VNC greeting, then
    # nothing), other (something else answers; V_RFB_TEXT), silent (open, but no greeting), closed (nothing
    # listens). V_RFB_VER = the greeting.
    local out state ver rest sub
    V_RFB='closed'; V_RFB_VER=''; V_RFB_TYPES=''; V_RFB_SUB=''; V_RFB_SIGN='unknown'; V_RFB_TEXT=''
    out=$(timeout 12 bash -c "$V_PROBE_SH" _ "$V_TCP/$1/$2" 2>/dev/null) || true
    [ -n "$out" ] || return 1
    IFS='|' read -r state ver rest <<<"$out"
    cl_clean "$ver"
    V_RFB_VER=$CL_OUT
    case $state in
        ok)
            V_RFB='ok'
            sub=''
            if [[ $rest == *'|'* ]]; then sub=${rest#*|}; rest=${rest%%|*}; fi
            [[ $rest =~ ^[0-9\ ]*$ ]] && V_RFB_TYPES=$rest
            [[ $sub =~ ^[0-9\ ]*$ ]] && V_RFB_SUB=$sub
            cl_vnc_sign
            ;;
        refused | other) V_RFB=$state; cl_clean "$rest"; cl_trim "$CL_OUT"; V_RFB_TEXT=${CL_OUT:0:120}; [ "$state" = 'other' ] && V_RFB_TEXT=$V_RFB_VER ;;
        half | silent) V_RFB=$state ;;
        *) V_RFB='silent' ;;
    esac
    return 0
}

cl_vnc_ask() {
    # cl_vnc_ask HOST PORT PID STARTED - what the VNC server on that port answers -> V_RFB* as cl_vnc_probe.
    # A server is asked ONCE: every look without a sign-in counts against the address it comes from (see the
    # top of this file), and this computer's own address is also where an SSH tunnel arrives. A good answer is
    # kept for that server process (its number and start time), in memory and in the toolbox's own folder, and
    # used from then on: V_RFB_KEPT says when it was asked. An answer without a list of sign-in kinds is not kept.
    local host=$1 port=$2 key='' line when file="$CL_STATE_DIR/vnc-asked.tsv" k ver types kept sub
    V_RFB_KEPT=''
    [[ ${3:-} =~ ^[0-9]+$ ]] && key="$port/$3/${4:-}"
    if [ -n "$key" ]; then
        for line in ${V_ASKED[@]+"${V_ASKED[@]}"}; do
            IFS=$'\t' read -r k ver types kept sub <<<"$line"
            if [ "$k" = "$key" ]; then
                V_RFB='ok'; V_RFB_VER=$ver; V_RFB_TYPES=$types; V_RFB_SUB=${sub#-}; V_RFB_TEXT=''; V_RFB_KEPT=$kept
                cl_vnc_sign
                return 0
            fi
        done
        if [ -n "${4:-}" ] && [ -r "$file" ]; then
            while IFS=$'\t' read -r k ver types kept sub; do
                [ "$k" = "$key" ] || continue
                [[ $ver =~ ^RFB\ [0-9]{3}\.[0-9]{3}$ && $types =~ ^[0-9][0-9\ ]*$ && $kept =~ ^[0-9/:\ ]{1,20}$ && $sub =~ ^(-|[0-9][0-9\ ]*)$ ]] || continue
                V_RFB='ok'; V_RFB_VER=$ver; V_RFB_TYPES=$types; V_RFB_SUB=${sub#-}; V_RFB_TEXT=''; V_RFB_KEPT=$kept
            done <"$file"
            if [ -n "$V_RFB_KEPT" ]; then
                cl_vnc_sign
                V_ASKED+=("$key"$'\t'"$V_RFB_VER"$'\t'"$V_RFB_TYPES"$'\t'"$V_RFB_KEPT"$'\t'"${V_RFB_SUB:--}")
                return 0
            fi
        fi
    fi
    cl_vnc_probe "$host" "$port"
    # kept whenever the first list was read, also when it says too little for a verdict: asking again on every look
    # would be what makes the server turn this computer's own address away
    if [ -n "$key" ] && [ "$V_RFB" = 'ok' ] && [ -n "$V_RFB_TYPES" ]; then
        printf -v when '%(%d/%m %H:%M)T' -1
        line="$key"$'\t'"$V_RFB_VER"$'\t'"$V_RFB_TYPES"$'\t'"$when"$'\t'"${V_RFB_SUB:--}"
        V_ASKED+=("$line")
        # the toolbox's own note in its own folder (only root reads it); it holds no secret
        if [ -n "${4:-}" ] && mkdir -p -m 0700 -- "$CL_STATE_DIR" 2>/dev/null; then
            { if [ -r "$file" ]; then tail -n 30 -- "$file"; fi; printf '%s\n' "$line"; } >"$file.new" 2>/dev/null && mv -f -- "$file.new" "$file" 2>/dev/null
        fi
    fi
    return 0
}

cl_vnc_types_text() {
    # cl_vnc_types_text "2 16 19" "2 258" -> CL_OUT: the kinds of sign-in in plain words (the second list is what
    # the encrypted kind 19 holds; a server may repeat its plain kinds there)
    local t text='' word inside=0
    local -a list=() more=()
    read -ra list <<<"$1"
    read -ra more <<<"${2:-}"
    if [[ " $1 " == *' 19 '* ]]; then
        inside=1
        if [ "${#more[@]}" -eq 0 ]; then more=('unread'); fi
    else more=(); fi
    for t in ${list[@]+"${list[@]}"} ${more[@]+"${more[@]}"}; do
        case $t in
            1) word='none at all (no password)' ;;
            2) word='the VNC password' ;;
            16) word="TightVNC's own kind (also the VNC password)" ;;
            19) continue ;;
            18) word='an encrypted kind (TLS)' ;;
            5 | 6 | 13 | 129 | 130 | 133 | 134) word='a sign-in of another VNC product' ;;
            30 | 31 | 32 | 33 | 35 | 36) word='the sign-in of an Apple computer' ;;
            258 | 261) word='the VNC password over an encrypted connection' ;;
            257 | 260) word='an encrypted connection with no password at all' ;;
            256 | 259 | 262) word='the name and password of an account of this computer' ;;
            unread) word='an encrypted kind (the toolbox could not read what it asks for)' ;;
            *) word="kind $t" ;;
        esac
        [[ ", $text, " == *", $word, "* ]] || text+="${text:+, }$word"
    done
    CL_OUT=$text
}

cl_vnc_read_person() {
    # The account that started the toolbox and its VNC password file.
    local mode
    V_ROOTSELF=0; V_PW='unknown'; V_PW_OPEN=0
    cl_person
    if [ "$CL_PERSON" = 'root' ]; then V_ROOTSELF=1; fi
    cl_vnc_person_env "$CL_PERSON" || return 0
    # an account with another name but root's number (0) is root too
    if [ "$V_UID" = 0 ]; then V_ROOTSELF=1; fi
    if [ -s "$V_PWFILE" ]; then
        V_PW='has'
        mode=$(stat -c '%a' -- "$V_PWFILE" 2>/dev/null) || mode=''
        case $mode in '' | ?00) ;; *) V_PW_OPEN=1 ;; esac
    elif [ -e "$V_PWFILE" ]; then V_PW='none'
    elif [ ! -e "$V_HOME/.vnc" ] || [ -x "$V_HOME/.vnc" ]; then V_PW='none'
    fi
    return 0
}

cl_vnc_read_desktop() {
    # Is there a desktop to show, a sign-in screen, somebody signed in at the screen of the VM?
    local file name key value id list who class type remote seat n=0
    V_DESK=''; V_DESK_XFCE=0; V_DM=''; V_GREETER=0; V_AT_SCREEN=''; V_SESS_READ=1
    for file in "$V_ROOT/usr/share/xsessions/"*.desktop; do
        [ -r "$file" ] || continue
        case ${file##*/} in lightdm-xsession.desktop) continue ;; esac
        name=''
        while IFS='=' read -r key value; do
            if [ "$key" = 'Name' ]; then name=$value; break; fi
        done <"$file"
        if [ -z "$name" ]; then name=${file##*/}; name=${name%.desktop}; fi
        cl_clean "$name"
        name=${CL_OUT:0:30}
        [[ ", $V_DESK, " == *", $name, "* ]] || V_DESK+="${V_DESK:+, }$name"
    done
    if cl_have startxfce4; then V_DESK_XFCE=1; fi
    if [ -z "$V_DESK" ]; then
        if [ "$V_DESK_XFCE" = 1 ]; then V_DESK='Xfce'
        elif cl_have gnome-session; then V_DESK='GNOME'
        elif cl_have startplasma-x11; then V_DESK='KDE Plasma'
        elif cl_have mate-session; then V_DESK='MATE'
        elif cl_have cinnamon-session; then V_DESK='Cinnamon'
        elif cl_have startlxqt; then V_DESK='LXQt'
        elif cl_have startlxde; then V_DESK='LXDE'
        fi
    fi
    if cl_unit_active display-manager.service; then
        V_DM='a sign-in screen'
        if cl_read systemctl show -p Id --value display-manager.service && [ -n "$CL_OUT" ]; then
            cl_clean "${CL_OUT%.service}"
            V_DM=${CL_OUT:0:30}
        fi
    fi
    if ! cl_read loginctl list-sessions --no-legend; then V_SESS_READ=0; return 0; fi
    list=$CL_OUT
    while read -r id _; do
        [ -n "$id" ] || continue
        n=$((n + 1))
        [ "$n" -gt 40 ] && break
        cl_read loginctl show-session "$id" -p Name -p Class -p Type -p Remote -p Seat || continue
        who=''; class=''; type=''; remote=''; seat=''
        while IFS='=' read -r key value; do
            case $key in Name) who=$value ;; Class) class=$value ;; Type) type=$value ;; Remote) remote=$value ;; Seat) seat=$value ;; esac
        done <<<"$CL_OUT"
        if [ "$class" = 'greeter' ]; then V_GREETER=1; continue; fi
        [ "$class" = 'user' ] && [ "$remote" != 'yes' ] && [ -n "$seat" ] && [ -n "$who" ] || continue
        case $type in
            x11 | wayland | mir) [[ " $V_AT_SCREEN " == *" $who "* ]] || V_AT_SCREEN+="${V_AT_SCREEN:+ }$who" ;;
        esac
    done <<<"$list"
    return 0
}

cl_vnc_read_servers() {
    # Which VNC servers are installed? The toolbox drives TigerVNC and TightVNC; others are only named.
    local link ver
    V_HAVE_TIGER=0; V_HAVE_TIGHT=0; V_VER_TIGER=''; V_VER_TIGHT=''; V_OTHERS=''; V_XRDP=0; V_KIND=''
    if cl_have tigervncserver; then
        V_HAVE_TIGER=1
        if cl_read dpkg-query -W '-f=${Version}' tigervnc-standalone-server; then
            ver=${CL_OUT#*:}; ver=${ver%%[+~-]*}
            [[ $ver =~ ^[0-9][0-9.]{0,15}$ ]] && V_VER_TIGER=$ver
        fi
    fi
    if cl_have tightvncserver; then
        V_HAVE_TIGHT=1
        if cl_read dpkg-query -W '-f=${Version}' tightvncserver; then
            ver=${CL_OUT#*:}; ver=${ver%%[+~-]*}
            [[ $ver =~ ^[0-9][0-9.]{0,15}$ ]] && V_VER_TIGHT=$ver
        fi
    fi
    if cl_have x11vnc; then V_OTHERS+="${V_OTHERS:+, }x11vnc"; fi
    if cl_have x0vncserver || cl_have x0tigervncserver; then V_OTHERS+="${V_OTHERS:+, }x0vncserver"; fi
    if cl_have grdctl; then V_OTHERS+="${V_OTHERS:+, }the screen sharing of the GNOME desktop"; fi
    if cl_have krfb; then V_OTHERS+="${V_OTHERS:+, }the screen sharing of the KDE desktop (krfb)"; fi
    if cl_have wayvnc; then V_OTHERS+="${V_OTHERS:+, }wayvnc"; fi
    if [ "$V_HAVE_TIGER" = 0 ] && [ "$V_HAVE_TIGHT" = 0 ] && { cl_have vncserver || cl_have Xvnc; }; then
        V_OTHERS+="${V_OTHERS:+, }a VNC server with another start command (vncserver)"
    fi
    if cl_have xrdp || cl_unit_exists xrdp.service; then
        V_XRDP=1
        if cl_unit_active xrdp.service; then V_XRDP=2; fi
    fi
    if [ "$V_HAVE_TIGER" = 1 ] && [ "$V_HAVE_TIGHT" = 1 ]; then
        # both are there: the one this computer starts as "vncserver" is the one in use
        V_KIND='tiger'
        link=$(command -v vncserver 2>/dev/null) || link=''
        if [ -n "$link" ]; then
            link=$(readlink -f -- "$link" 2>/dev/null) || link=''
            case $link in *tight*) V_KIND='tight' ;; esac
        fi
    elif [ "$V_HAVE_TIGER" = 1 ]; then V_KIND='tiger'
    elif [ "$V_HAVE_TIGHT" = 1 ]; then V_KIND='tight'
    fi
    return 0
}

cl_vnc_read_listen() {
    # Every VNC server that listens on this computer -> V_L_* (one entry per port and program), the X11 ports that
    # a VNC server holds open for other computers -> V_X_*. V_SS_OK=0 when the list could not be read.
    local line state laddr rest host port prog pid scope i found isvnc uid args word disp name understood=0
    local re='\(\("([^"]*)",pid=([0-9]+)'
    local -a words=()
    V_L_PORT=(); V_L_SCOPE=(); V_L_PROG=(); V_L_PID=(); V_L_UID=(); V_L_USER=(); V_L_DISP=(); V_L_START=(); V_X_PORT=(); V_X_PID=()
    V_SS_OK=1
    if ! cl_read ss -H -ltnp; then V_SS_OK=0; return 0; fi
    while IFS= read -r line; do
        read -r state _ _ laddr _ rest <<<"$line"
        [ "$state" = 'LISTEN' ] || continue
        port=${laddr##*:}
        host=${laddr%:*}
        [[ $port =~ ^[0-9]{1,5}$ ]] || continue
        port=$((10#$port))
        understood=$((understood + 1))
        prog=''; pid=''
        if [[ $rest =~ $re ]]; then prog=${BASH_REMATCH[1]}; pid=${BASH_REMATCH[2]}; fi
        isvnc=0
        case $prog in *[Vv][Nn][Cc]* | vino* | krfb* | gnome-remote* | wayvnc*) isvnc=1 ;; esac
        host=${host%\%*}
        case $host in
            '0.0.0.0' | '*' | '[::]' | '::') scope='all' ;;
            *) if cl_vnc_is_local "$host"; then scope='local'; else scope=$host; fi ;;
        esac
        if [ "$port" -ge 6000 ] && [ "$port" -le 6063 ]; then
            # the port for X11 programs of other computers: only of interest when a VNC server holds it open
            if [ "$isvnc" = 1 ] && [ "$scope" != 'local' ]; then V_X_PORT+=("$port"); V_X_PID+=("$pid"); fi
            continue
        fi
        if [ "$port" -ge 5900 ] && [ "$port" -le 5999 ]; then :
        elif [ "$isvnc" = 1 ] && { [ "$port" -lt 5800 ] || [ "$port" -gt 5899 ]; }; then :
        else continue; fi
        found=0
        for i in "${!V_L_PORT[@]}"; do
            if [ "${V_L_PORT[i]}" = "$port" ] && [ "${V_L_PID[i]}" = "$pid" ]; then
                found=1
                if [ "$scope" = 'all' ] || [ "${V_L_SCOPE[i]}" = 'local' ]; then V_L_SCOPE[i]=$scope; fi
            fi
        done
        [ "$found" = 1 ] && continue
        V_L_PORT+=("$port"); V_L_SCOPE+=("$scope"); V_L_PROG+=("$prog"); V_L_PID+=("$pid")
        V_L_UID+=(''); V_L_USER+=(''); V_L_DISP+=(''); V_L_START+=('')
    done <<<"$CL_OUT"
    # lines that the toolbox does not understand are not "nothing listens"
    if [ -n "${CL_OUT//[[:space:]]/}" ] && [ "$understood" -eq 0 ]; then V_SS_OK=0; return 0; fi
    # whose is it, and which display?
    for i in "${!V_L_PORT[@]}"; do
        pid=${V_L_PID[i]}
        disp=''
        # when it was started ("Mon Dec 28 09:10:02 2026"): with the number, this names one server process
        if [ -n "$pid" ] && cl_read ps -o lstart= -p "$pid" && [[ $CL_OUT =~ ^[A-Za-z0-9:\ ]{10,40}$ ]]; then
            V_L_START[i]=${CL_OUT//[^A-Za-z0-9:]/}
        fi
        if [ -n "$pid" ] && cl_read ps -o uid= -o args= -p "$pid" && [ -n "$CL_OUT" ]; then
            read -r uid args <<<"$CL_OUT"
            read -ra words <<<"$args"
            for word in ${words[@]+"${words[@]}"}; do
                if [[ $word =~ ^:[0-9]{1,2}$ ]]; then disp=${word#:}; break; fi
            done
            if [[ $uid =~ ^[0-9]+$ ]]; then
                V_L_UID[i]=$uid
                name=$uid
                if cl_read getent passwd "$uid" && [ -n "$CL_OUT" ]; then name=${CL_OUT%%:*}; fi
                V_L_USER[i]=$name
            fi
        fi
        if [ -z "$disp" ] && [ "${V_L_PORT[i]}" -ge 5900 ] && [ "${V_L_PORT[i]}" -le 5999 ]; then disp=$((V_L_PORT[i] - 5900)); fi
        V_L_DISP[i]=$disp
    done
    return 0
}

cl_vnc_find_mine() {
    # The VNC server of the person (V_UID) among what listens -> V_MY_*, and the display a new start would take
    # -> V_NEW_DISP (V_NEW_WHY says why it is not display :1).
    local i n busy mine=-1
    V_MY_PORT=''; V_MY_DISP=''; V_MY_SCOPE=''; V_MY_PROG=''; V_MY_PID=''; V_MY_START=''; V_MY_KIND=''; V_MY_X11=''
    V_NEW_DISP=''; V_NEW_WHY=''
    for i in "${!V_L_PORT[@]}"; do
        [ -n "$V_UID" ] && [ "${V_L_UID[i]}" = "$V_UID" ] || continue
        if [ "$mine" -lt 0 ] || [ "${V_L_PORT[i]}" = 5901 ]; then mine=$i; fi
    done
    if [ "$mine" -ge 0 ]; then
        V_MY_PORT=${V_L_PORT[mine]}; V_MY_DISP=${V_L_DISP[mine]}; V_MY_SCOPE=${V_L_SCOPE[mine]}
        V_MY_PROG=${V_L_PROG[mine]}; V_MY_PID=${V_L_PID[mine]}; V_MY_START=${V_L_START[mine]}
        case $V_MY_PROG in Xtigervnc) V_MY_KIND='tiger' ;; Xtightvnc) V_MY_KIND='tight' ;; *) V_MY_KIND='other' ;; esac
        for i in "${!V_X_PORT[@]}"; do
            if [ "${V_X_PID[i]}" = "$V_MY_PID" ]; then V_MY_X11=${V_X_PORT[i]}; fi
        done
    fi
    for n in 1 2 3 4 5 6 7 8 9; do
        busy=''
        for i in "${!V_L_PORT[@]}"; do
            if [ "${V_L_PORT[i]}" = "$((5900 + n))" ]; then busy="port $((5900 + n)) is in use by ${V_L_PROG[i]:-another program}${V_L_USER[i]:+ of ${V_L_USER[i]}}"; fi
        done
        if [ -z "$busy" ] && [ -e "$V_ROOT/tmp/.X11-unix/X$n" ]; then busy="display :$n is in use on this computer"; fi
        if [ -z "$busy" ]; then V_NEW_DISP=$n; break; fi
        [ "$n" = 1 ] && V_NEW_WHY=$busy
    done
    return 0
}

cl_vnc_read_boot() {
    # Does the person's VNC server start by itself with the computer? V_BOOT: yes | no | na (no systemd here).
    # V_UNIT_ACTIVE = the service that runs it now ('' when it was started by hand).
    local file line n unit
    V_BOOT='no'; V_BOOT_UNIT=''; V_BOOT_DISP=''; V_UNIT_ACTIVE=''
    if ! cl_have systemctl || [ ! -d "$V_ROOT/run/systemd/system" ]; then V_BOOT='na'; return 0; fi
    [ -n "$V_UID" ] || return 0
    # TigerVNC's own way: a line ":1=NAME" in its list of people, and its service for that display
    file="$V_ROOT/etc/tigervnc/vncserver.users"
    if [ -r "$file" ]; then
        while IFS= read -r line; do
            line=${line//[[:space:]]/}
            [ "${line#*=}" = "$V_AS" ] || continue
            n=${line%%=*}
            [[ $n =~ ^:[0-9]{1,2}$ ]] || continue
            unit="tigervncserver@$n.service"
            if cl_unit_enabled "$unit"; then V_BOOT='yes'; V_BOOT_UNIT=$unit; V_BOOT_DISP=${n#:}; fi
            if cl_unit_active "$unit"; then V_UNIT_ACTIVE=$unit; fi
        done <"$file"
    fi
    # the toolbox's own small service for TightVNC
    file="$V_ROOT/etc/systemd/system/$V_TIGHT_UNIT"
    if [ -r "$file" ] && grep -Fxq "User=$V_UID" -- "$file" 2>/dev/null; then
        if cl_unit_enabled "$V_TIGHT_UNIT"; then
            V_BOOT='yes'; V_BOOT_UNIT=$V_TIGHT_UNIT
            line=$(grep -m 1 '^ExecStart=' -- "$file" 2>/dev/null) || line=''
            [[ $line =~ \ :([0-9]{1,2})\  ]] && V_BOOT_DISP=${BASH_REMATCH[1]}
        fi
        if cl_unit_active "$V_TIGHT_UNIT"; then V_UNIT_ACTIVE=$V_TIGHT_UNIT; fi
    fi
    return 0
}

cl_vnc_read_firewall() {
    # Does this computer's own firewall let the VNC port in?  V_FW: none | ufw | firewalld | other (rules the
    # toolbox does not read) | unknown (could not be read). V_FW_OPEN only counts for ufw and firewalld.
    # V_FW_DENY=1: a rule that refuses the port comes first (V_FW_RULE shows it).
    local port=$V_PORT out word
    local -a words=()
    V_FW='none'; V_FW_OPEN=1; V_FW_NOTE=''; V_FW_DENY=0; V_FW_RULE=''
    if cl_have ufw; then
        if ! cl_read ufw status verbose; then V_FW='unknown'; return 0; fi
        out=$CL_OUT
        if [[ $out == *'Status: active'* ]]; then
            V_FW='ufw'
            cl_ufw_read "$port" "$out"
            V_FW_OPEN=$CL_UFW_OPEN; V_FW_NOTE=$CL_UFW_NOTE
            # open for some addresses only looks like a choice somebody made: the page says so and leaves it
            if [ "$V_FW_OPEN" = 2 ]; then V_FW_OPEN=1; V_FW_NOTE="only from $V_FW_NOTE"
            elif [ "$V_FW_OPEN" = 0 ]; then V_FW_DENY=$CL_UFW_TOP; V_FW_RULE=$CL_UFW_RULE; fi
            return 0
        elif [[ $out != *'Status: inactive'* ]]; then V_FW='unknown'; return 0
        fi
    fi
    if cl_have firewall-cmd && cl_read firewall-cmd --state && [ "$CL_OUT" = 'running' ]; then
        V_FW='firewalld'; V_FW_OPEN=0
        if cl_read firewall-cmd --list-ports; then
            read -ra words <<<"${CL_OUT//$'\n'/ }"
            for word in ${words[@]+"${words[@]}"}; do
                if cl_port_in "$port" "$word"; then V_FW_OPEN=1; fi
            done
        else V_FW='unknown'; fi
        # firewalld's ready-made entry "vnc-server" stands for the ports 5900 to 5903
        if cl_read firewall-cmd --list-services && [[ " $CL_OUT " == *' vnc-server '* ]] && [ "$port" -ge 5900 ] && [ "$port" -le 5903 ]; then V_FW_OPEN=1; fi
        return 0
    fi
    # neither of the two: are there rules of another kind that refuse something?
    cl_rules_read
    case $CL_OUT in
        rules) V_FW='other' ;;
        unread) if cl_have nft || cl_have iptables; then V_FW='unknown'; fi ;;
    esac
    return 0
}

cl_vnc_judge() {
    # From what was read: what stands in the way (V_PROBLEMS), what F would do (V_FIXES, in the order F does it),
    # and how many things could not be read (V_UNREAD).
    local install=0 password=0 start='' ufw=0 boot=0 kind=$V_KIND
    V_PROBLEMS=(); V_FIXES=(); V_UNREAD=0
    if [ "$V_ROOTSELF" = 1 ] || [ -z "$V_HOME" ]; then return 0; fi
    if [ -z "$V_DESK" ]; then
        V_PROBLEMS+=('No desktop is installed, so a VNC server has nothing to show.')
        install=1
    fi
    if [ "$V_SS_OK" != 1 ]; then V_UNREAD=$((V_UNREAD + 1))
    elif [ -z "$V_MY_PORT" ]; then
        if [ -z "$V_KIND" ]; then
            V_PROBLEMS+=('No VNC server that the toolbox can start is installed.')
            install=1
            kind='tiger'
        fi
        V_PROBLEMS+=('Your VNC server is not running.')
        start='start'
    else
        if [ "$V_MY_KIND" = 'other' ]; then kind=''; else kind=$V_MY_KIND; fi
        if [ "$V_MY_SCOPE" = 'local' ]; then
            V_PROBLEMS+=('Your VNC server listens only for this computer itself, so no other computer can connect to it.')
            [ "$V_MY_KIND" = 'other' ] || start='restart'
        fi
        case $V_RFB in
            ok)
                case $V_RFB_SIGN in
                    nopass)
                        V_PROBLEMS+=('Your VNC server lets people in without a password.')
                        [ "$V_MY_KIND" = 'other' ] || start='restart'
                        ;;
                    own | other) ;;
                    *) V_UNREAD=$((V_UNREAD + 1)) ;;
                esac
                ;;
            refused) V_UNREAD=$((V_UNREAD + 1)) ;;
            *) V_PROBLEMS+=("Port $V_MY_PORT is open, but it does not answer like a VNC server.") ;;
        esac
    fi
    if [ -n "$start" ] || [ "$install" = 1 ]; then
        case $V_PW in
            none) V_PROBLEMS+=('You have no VNC password yet. Without one the toolbox starts no VNC server.'); password=1 ;;
            unknown) V_UNREAD=$((V_UNREAD + 1)) ;;
        esac
    fi
    case $V_FW in
        ufw | firewalld)
            if [ "$V_FW_OPEN" = 0 ]; then
                if [ "$V_FW_DENY" = 1 ]; then V_PROBLEMS+=("The firewall of this computer (ufw) has a rule that refuses port $V_PORT ($V_FW_RULE).")
                else V_PROBLEMS+=("The firewall of this computer ($V_FW) is on and does not let port $V_PORT in."); fi
                [ "$V_FW" = 'ufw' ] && ufw=1
            fi
            ;;
        other | unknown) V_UNREAD=$((V_UNREAD + 1)) ;;
    esac
    if [ "$V_BOOT" = 'no' ] && { [ "$kind" = 'tiger' ] || [ "$kind" = 'tight' ]; }; then boot=1; fi
    [ "$install" = 1 ] && V_FIXES+=('install')
    [ "$password" = 1 ] && V_FIXES+=('password')
    [ -n "$start" ] && V_FIXES+=("$start")
    [ "$ufw" = 1 ] && V_FIXES+=('ufw')
    [ "$boot" = 1 ] && V_FIXES+=('boot')
    return 0
}

cl_vnc_read() {
    # Reads everything the page shows. Changes nothing.
    local host='127.0.0.1'
    V_RFB=''; V_RFB_VER=''; V_RFB_TYPES=''; V_RFB_SUB=''; V_RFB_SIGN='unknown'; V_RFB_TEXT=''; V_RFB_KEPT=''
    cl_vnc_read_person
    cl_vnc_read_desktop
    cl_vnc_read_servers
    cl_vnc_read_listen
    cl_vnc_find_mine
    V_PORT=5901
    if [ -n "$V_MY_PORT" ]; then
        V_PORT=$V_MY_PORT
        case $V_MY_SCOPE in all | local) ;; *) host=${V_MY_SCOPE#[}; host=${host%]} ;; esac
        cl_vnc_ask "$host" "$V_MY_PORT" "$V_MY_PID" "$V_MY_START"
    elif [ -n "$V_NEW_DISP" ]; then V_PORT=$((5900 + V_NEW_DISP))
    fi
    cl_vnc_read_boot
    cl_vnc_read_firewall
    cl_vnc_judge
    return 0
}

# ---- the log of the VNC server --------------------------------------------------------------

cl_vnc_logfile() {
    # cl_vnc_logfile DISPLAY -> CL_OUT: the newest log of the person's VNC server on that display. 1 = none found.
    # Both programs write HOME/.vnc/COMPUTER:DISPLAY.log; newer TigerVNC versions use .local/state/tigervnc.
    local file best=''
    CL_OUT=''
    [ -n "$V_HOME" ] && [ -n "$1" ] || return 1
    for file in "$V_HOME/.vnc/"*":$1.log" "$V_HOME/.local/state/tigervnc/"*":$1.log"; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        if [ -z "$best" ] || [ "$file" -nt "$best" ]; then best=$file; fi
    done
    CL_OUT=$best
    [ -n "$best" ]
}

cl_vnc_log_line() {
    # cl_vnc_log_line LINE - one line of the server's log -> V_EV: arrive (a connection reached the server), wrong
    # (wrong VNC password), in (signed in), locked (turned away after too many wrong passwords), gone, or '' (not
    # about a connection); V_EV_ADDR (where from), V_EV_WHEN. TigerVNC writes the date on a line of its own and the
    # address as ADDRESS::PORT; TightVNC starts every line with dd/mm/yy hh:mm:ss. V_LG_WHEN and V_LG_ADDR carry
    # on from line to line.
    local line=$1 rest addr=''
    local re_date='^[A-Z][a-z][a-z] ([A-Z][a-z][a-z]) +([0-9]{1,2}) ([0-9]{2}:[0-9]{2}):[0-9]{2} [0-9]{4}$'
    local re_tight='^([0-9]{2})/([0-9]{2})/[0-9]{2} ([0-9]{2}:[0-9]{2}):[0-9]{2} (.*)$'
    local re_port='^(.*)::[0-9]+$'
    V_EV=''; V_EV_ADDR=''; V_EV_WHEN=''
    if [[ $line =~ $re_date ]]; then V_LG_WHEN="${BASH_REMATCH[2]} ${BASH_REMATCH[1]} ${BASH_REMATCH[3]}"; return 0; fi
    if [[ $line =~ $re_tight ]]; then
        V_LG_WHEN="${BASH_REMATCH[1]}/${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"
        rest=${BASH_REMATCH[4]}
        case $rest in
            'Got connection from client '*) V_EV='arrive'; addr=${rest#Got connection from client } ;;
            *'authentication failed from '*) V_EV='wrong'; addr=${rest##*authentication failed from } ;;
            *'authentication passed by '*) V_EV='in'; addr=${rest##*authentication passed by } ;;
            'Client '*' gone') V_EV='gone'; addr=${rest#Client }; addr=${addr% gone} ;;
            *) return 0 ;;
        esac
    else
        case $line in
            ' Connections: accepted: '*) V_EV='arrive'; addr=${line#*accepted: } ;;
            ' VNCSConnST:'*'closing '*': '*[Aa]'uthentication fail'*) V_EV='wrong'; addr=${line#*closing }; addr=${addr%%: *} ;;
            ' VNCSConnST:'*'Client pixel format'*) V_EV='in'; addr=$V_LG_ADDR ;;
            ' Connections: closed: '*) V_EV='gone'; addr=${line#*closed: } ;;
            ' Connections: blacklisted: '*) V_EV='locked'; addr=${line#*blacklisted: } ;;
            *) return 0 ;;
        esac
        if [[ $addr =~ $re_port ]]; then addr=${BASH_REMATCH[1]}; fi
    fi
    cl_clean "$addr"
    cl_trim "$CL_OUT"
    addr=${CL_OUT:0:46}
    [ "$V_EV" = 'arrive' ] && V_LG_ADDR=$addr
    V_EV_ADDR=$addr
    V_EV_WHEN=$V_LG_WHEN
    return 0
}

cl_vnc_log_count() {
    # cl_vnc_log_count TEXT - counts what the lines of a log say -> V_T_ARR (connections from other computers),
    # V_T_WRONG, V_T_IN, V_T_LOCKED, V_T_LOCAL (sign-in tries from this computer itself), V_T_LAST (the last one
    # from another computer, as a sentence). The toolbox's own look at the port comes from this computer and never
    # tries a sign-in, so it is not counted anywhere.
    local line last_addr='' last_when='' last_state=''
    V_T_ARR=0; V_T_WRONG=0; V_T_IN=0; V_T_LOCKED=0; V_T_LOCAL=0; V_T_LAST=''
    V_LG_WHEN=''; V_LG_ADDR=''
    while IFS= read -r line; do
        cl_vnc_log_line "$line"
        [ -n "$V_EV" ] || continue
        if cl_vnc_is_local "$V_EV_ADDR"; then
            case $V_EV in wrong | in) V_T_LOCAL=$((V_T_LOCAL + 1)) ;; esac
            continue
        fi
        case $V_EV in
            arrive) V_T_ARR=$((V_T_ARR + 1)); last_state='arrived' ;;
            wrong) V_T_WRONG=$((V_T_WRONG + 1)); last_state='a wrong VNC password' ;;
            in) V_T_IN=$((V_T_IN + 1)); last_state='signed in' ;;
            locked) V_T_LOCKED=$((V_T_LOCKED + 1)); last_state='turned away after too many wrong passwords' ;;
            *) continue ;;
        esac
        last_addr=$V_EV_ADDR
        last_when=$V_EV_WHEN
    done <<<"$1"
    if [ -n "$last_state" ]; then V_T_LAST="${last_when:+$last_when  }from $last_addr: $last_state"; fi
    return 0
}

cl_vnc_tries() {
    # LAST TRIES FROM OUTSIDE -> page lines
    local file text where='the log' total
    cl_head 'Last tries from outside'
    if [ "$V_ROOTSELF" = 1 ] || [ -z "$V_HOME" ]; then cl_line INFO 'Shown for your own VNC server only, and there is none for this account.'; return 0; fi
    if ! cl_vnc_logfile "${V_MY_DISP:-${V_BOOT_DISP:-1}}"; then
        if [ -z "$V_MY_PORT" ]; then cl_line INFO 'Your VNC server is not running and has left no log, so there is nothing to show.'
        else cl_line '??' 'The toolbox found no log of your VNC server (it looks in the folder .vnc of your home folder), so it cannot show who tried to connect.'; fi
        return 0
    fi
    file=$CL_OUT
    text=$(LC_ALL=C tail -n 400 -- "$file" 2>/dev/null | tr -d '\000\r')
    # a long log is only read at its end: say so instead of "none"
    total=$(wc -l <"$file" 2>/dev/null) || total=''
    if [[ $total =~ ^[0-9]+$ ]] && [ "$total" -gt 400 ]; then where='the last 400 lines of the log'; fi
    cl_vnc_log_count "$text"
    if [ "$V_T_ARR" -eq 0 ] && [ "$V_T_LOCKED" -eq 0 ]; then
        if [ "$where" = 'the log' ]; then cl_line INFO 'None in the log: no connection from another computer has reached your VNC server.'
        else cl_line INFO "None in $where: no connection from another computer reached your VNC server lately."; fi
        if [ -n "$V_MY_PORT" ] && [ "$V_MY_SCOPE" != 'local' ]; then cl_line '' 'If you tried from your PC, the try did not get as far as this computer: look at the address and the port, and at what lies between (the lab network, the settings of the lab platform).'; fi
    else
        if [ "$V_T_ARR" -eq 1 ]; then text='One connection from another computer reached your VNC server'
        else text="$V_T_ARR connections from other computers reached your VNC server"; fi
        [ "$V_T_WRONG" -gt 0 ] && text+=", $V_T_WRONG with a wrong VNC password"
        [ "$V_T_IN" -gt 0 ] && text+=", $V_T_IN signed in"
        cl_line INFO "$text."
        [ "$where" = 'the log' ] || cl_line '' "Counted in $where only; older ones are not shown."
        [ -n "$V_T_LAST" ] && cl_line '' "The last one: $V_T_LAST."
        [ "$V_T_LOCKED" -gt 0 ] && cl_line WARN 'The server turned an address away after too many wrong passwords. It lets that address try again after a while.'
        [ "$V_T_WRONG" -gt 0 ] && cl_line '' 'A wrong password here means the VNC password (P sets a new one), not the password of your account.'
    fi
    if [ "$V_T_LOCAL" -eq 1 ]; then cl_line '' 'From this computer itself: one try to sign in. That is what a connection through an SSH tunnel looks like.'
    elif [ "$V_T_LOCAL" -gt 1 ]; then cl_line '' "From this computer itself: $V_T_LOCAL tries to sign in. That is what connections through an SSH tunnel look like."; fi
    if [ -z "$V_MY_PORT" ]; then cl_line '' 'These are from the last time your VNC server ran.'; fi
    return 0
}

# ---- the page -------------------------------------------------------------------------------

cl_vnc_page() {
    # Builds the page from what cl_vnc_read found.
    local n=${#V_PROBLEMS[@]} i row text port=$V_PORT scope addr
    cl_page_begin 'Remote desktop (VNC)'
    if [ "$V_ROOTSELF" = 1 ]; then
        cl_line INFO 'You are working as root itself. The page shows what is on this computer, but the toolbox never starts a VNC server for root: sign in with your own account and start the toolbox from there with sudo.'
    elif [ -z "$V_HOME" ]; then
        cl_line '??' "The toolbox could not find the home folder of your account ($CL_PERSON), so it cannot say whether VNC is ready for you."
    elif [ "$n" -eq 0 ] && [ "$V_UNREAD" -gt 0 ]; then
        cl_line '??' 'The toolbox found nothing that stands in the way of VNC, but it could not read everything (the lines marked [ ?? ]). So it cannot say that VNC is ready here.'
    elif [ "$n" -eq 0 ]; then
        text='asks for a password'
        [ "$V_RFB_SIGN" = 'other' ] && text='asks for a sign-in'
        cl_line OK "VNC is ready here on port $port: your VNC server answers and $text, and nothing on this computer keeps other computers away from it. Whether a connection from outside arrives shows under \"Last tries from outside\" and with W."
        if cl_vnc_fix boot; then cl_line INFO 'One thing is left: it does not start by itself when the computer starts. F sets that up.'; fi
    elif [ "${#V_FIXES[@]}" -eq 0 ]; then
        cl_line FAIL 'Something stands in the way of VNC here, and the toolbox cannot set it right by itself. The lines below say what it is.'
    elif [ "$n" -eq 1 ]; then cl_line FAIL 'One thing stands in the way of VNC here. F sets it up.'
    else cl_line FAIL "$n things stand in the way of VNC here. F sets it up."; fi

    cl_head 'The desktop'
    cl_line '' 'VNC shows a desktop: windows, a mouse pointer. A VNC server of the usual kind makes a desktop of its own for you; it is not the picture on the screen of the VM.'
    if [ -n "$V_DESK" ]; then
        cl_line OK "A desktop is installed: $V_DESK."
        if [ "$V_DESK_XFCE" != 1 ]; then cl_line INFO 'The toolbox was tried with the Xfce desktop only. Other desktops can need settings of their own for VNC.'; fi
    else
        cl_line FAIL 'No desktop is installed. A server without one (Ubuntu Server as it is delivered) has nothing to show over VNC. F installs a small one (Xfce).'
    fi
    if [ -n "$V_DM" ]; then
        if [ "$V_GREETER" = 1 ]; then cl_line INFO "The screen of the VM shows a sign-in screen ($V_DM). VNC does not use it."
        else cl_line INFO "A sign-in screen runs for the screen of the VM ($V_DM). VNC does not use it."; fi
    elif [ -n "$V_DESK" ]; then cl_line INFO 'No sign-in screen runs for the screen of the VM (it shows text only). VNC does not need one.'; fi
    if [ "$V_SESS_READ" != 1 ]; then
        if [ -n "$V_DESK" ]; then cl_line '??' 'Who is signed in at the screen of the VM could not be read.'; fi
    elif [ -n "$V_AT_SCREEN" ]; then
        cl_line INFO "Signed in at the desktop on the screen of the VM: $V_AT_SCREEN."
        if [[ " $V_AT_SCREEN " == *" $CL_PERSON "* ]]; then cl_line WARN 'That is you. Some desktops do not start a second time for the same person: if the VNC window stays grey or empty, sign out at the screen of the VM first.'; fi
    elif [ -n "$V_DM" ]; then cl_line INFO 'Nobody is signed in at the desktop on the screen of the VM.'; fi

    cl_head 'The VNC server'
    text=''
    [ "$V_HAVE_TIGER" = 1 ] && text="TigerVNC${V_VER_TIGER:+ $V_VER_TIGER}"
    [ "$V_HAVE_TIGHT" = 1 ] && text+="${text:+ and }TightVNC${V_VER_TIGHT:+ $V_VER_TIGHT}"
    if [ -n "$text" ]; then
        cl_line OK "Installed: $text."
        if [ "$V_HAVE_TIGER" = 1 ] && [ "$V_HAVE_TIGHT" = 1 ]; then cl_vnc_kind_name "$V_KIND"; cl_line INFO "The toolbox uses $CL_OUT, the one this computer starts as \"vncserver\"."; fi
    else cl_line FAIL 'No VNC server that the toolbox can start is installed. F installs one (TigerVNC).'; fi
    [ -n "$V_OTHERS" ] && cl_line INFO "Also installed: $V_OTHERS. The toolbox shows these when they listen, but does not set them up."
    case $V_XRDP in
        1) cl_line INFO 'xrdp is installed. That is Remote Desktop (the Windows kind, port 3389), not VNC; this page does not deal with it.' ;;
        2) cl_line INFO 'xrdp is installed and running. That is Remote Desktop (the Windows kind, port 3389), not VNC; this page does not deal with it.' ;;
    esac
    if [ "$V_SS_OK" != 1 ]; then
        cl_line '??' 'Which programs listen on this computer could not be read (the command "ss" is missing or gave no answer), so the toolbox cannot say whether a VNC server runs.'
    elif [ "${#V_L_PORT[@]}" -eq 0 ]; then
        cl_line INFO 'No VNC server is running on this computer right now.'
    else
        cl_line '' 'Running now (display :1 is port 5901, display :2 is port 5902, and so on):'
        printf -v row '%-8s %-6s %-14s %-12s %s' 'Display' 'Port' 'Whose' 'Program' 'Who can connect'
        cl_row "$row"
        for i in "${!V_L_PORT[@]}"; do
            case ${V_L_SCOPE[i]} in
                all) scope='other computers too' ;;
                local) scope='only this computer' ;;
                *) scope="only through ${V_L_SCOPE[i]}" ;;
            esac
            text=${V_L_USER[i]:-not known}
            printf -v row '%-8s %-6s %-14s %-12s %s' ":${V_L_DISP[i]:-?}" "${V_L_PORT[i]}" "${text:0:14}" "${V_L_PROG[i]:0:12}" "${scope:0:28}"
            [ -z "${V_L_PROG[i]}" ] && printf -v row '%-8s %-6s %-14s %-12s %s' ":${V_L_DISP[i]:-?}" "${V_L_PORT[i]}" 'not known' 'not known' "${scope:0:28}"
            cl_row "$row"
        done
    fi
    if [ -n "$V_MY_PORT" ]; then
        case $V_MY_SCOPE in
            all) cl_line OK "Your server listens for other computers on port $V_MY_PORT." ;;
            local) cl_line FAIL "Your server listens only for this computer itself (that is how TigerVNC starts when it is not told otherwise). No other computer can connect. F starts it again so that others can." ;;
            *) cl_line INFO "Your server listens only on the address $V_MY_SCOPE of this computer." ;;
        esac
        case $V_RFB in
            ok)
                cl_vnc_types_text "$V_RFB_TYPES" "$V_RFB_SUB"
                text="Asked from this computer, the port answers as a VNC server ($V_RFB_VER)."
                [ -n "$V_RFB_KEPT" ] && text="Asked from this computer on $V_RFB_KEPT, the port answered as a VNC server ($V_RFB_VER)."
                case $V_RFB_SIGN in
                    nopass) cl_line FAIL "$text It lets people in WITHOUT a password (the sign-in it offers: $CL_OUT). F starts it again so that it asks for one." ;;
                    own) cl_line OK "$text It has a password of its own; the sign-in it offers: $CL_OUT." ;;
                    other) cl_line OK "$text It asks for a sign-in, but not for a VNC password of its own; it offers: $CL_OUT." ;;
                    *) cl_line '??' "The port answers as a VNC server ($V_RFB_VER), but the toolbox could not read which kind of sign-in it asks for${CL_OUT:+ (it offers: $CL_OUT)}. So it cannot say that a password is needed.${V_RFB_KEPT:+ That was on $V_RFB_KEPT.}" ;;
                esac
                if [ -n "$V_RFB_KEPT" ]; then cl_line '' 'The toolbox asks a running server only once: a VNC server counts every look that ends without a sign-in. After S (stop, then start) it asks again.'; fi
                ;;
            refused) cl_line '??' "The port answers as a VNC server, but it turned the toolbox's look away${V_RFB_TEXT:+ (it says: $V_RFB_TEXT)}, so the toolbox cannot say which sign-in it asks for. A VNC server does that for a while to an address that connected several times without a correct sign-in. Here that address is this computer itself, so a connection through an SSH tunnel can meet the same; other computers are not touched by it. It passes by itself, a correct sign-in clears it, and so does S (stop, then start)." ;;
            half) cl_line FAIL "The port starts to answer like a VNC server ($V_RFB_VER) and then says nothing more. S stops and starts your server." ;;
            other) cl_line FAIL "Port $V_MY_PORT answers, but not like a VNC server (it says: $V_RFB_TEXT)." ;;
            *) cl_line FAIL "Port $V_MY_PORT is open, but nothing answered the toolbox there within a few seconds. S stops and starts your server." ;;
        esac
        if [ -n "$V_MY_X11" ]; then cl_line WARN "Your server also holds port $V_MY_X11 open for other computers. That port is for X11 programs, VNC does not need it, and it is better closed. Stop the server and start it again with S: the toolbox starts it without that port."; fi
    fi
    case $V_BOOT in
        yes) cl_line OK "It starts by itself when the computer starts (the service $V_BOOT_UNIT${V_BOOT_DISP:+, display :$V_BOOT_DISP})." ;;
        na) cl_line INFO 'This computer starts its services in another way than the toolbox knows (it has no systemd), so the toolbox cannot make a VNC server start with the computer here.' ;;
        *)
            if [ "$V_ROOTSELF" = 1 ] || [ -z "$V_HOME" ]; then :
            elif cl_vnc_fix boot; then cl_line WARN 'The toolbox found nothing that starts your VNC server when the computer starts: after a restart it is gone until somebody starts it. F sets that up.'
            else cl_line INFO 'The toolbox found nothing that starts your VNC server when the computer starts.'; fi
            ;;
    esac

    cl_head "This computer's firewall"
    case $V_FW in
        none) cl_line OK 'No firewall on this computer is in the way (none is switched on).' ;;
        ufw | firewalld)
            if [ "$V_FW_OPEN" = 1 ]; then cl_line OK "The firewall of this computer ($V_FW) lets port $port in${V_FW_NOTE:+ ($V_FW_NOTE)}."
            elif [ "$V_FW" = 'ufw' ] && [ "$V_FW_DENY" = 1 ]; then cl_line FAIL "The firewall of this computer (ufw) has a rule that refuses port $port ($V_FW_RULE). F opens the port all the same, after its question; U brings that rule back."
            elif [ "$V_FW" = 'ufw' ]; then cl_line FAIL "The firewall of this computer (ufw) is on and does not let port $port in. F opens that one port; the firewall stays on."
            else cl_line FAIL "The firewall of this computer (firewalld) is on and does not let port $port in. The toolbox does not change firewalld: port $port (TCP) has to be added to its settings by hand."; fi
            ;;
        other) cl_line '??' "This computer has firewall rules of another kind (nftables or iptables, not ufw or firewalld) that refuse some connections. The toolbox does not read them, so it cannot say whether port $port is let in." ;;
        *) cl_line '??' "The firewall of this computer could not be read, so the toolbox cannot say whether port $port is let in." ;;
    esac

    cl_head "You ($CL_PERSON)"
    if [ "$V_ROOTSELF" = 1 ]; then
        cl_line INFO 'root gets no VNC server from the toolbox. F, S and P work for the account that started the toolbox with sudo.'
    elif [ -z "$V_HOME" ]; then
        cl_line '??' 'The home folder of this account was not found, so its VNC password and its VNC server cannot be read.'
    else
        case $V_PW in
            has)
                cl_line OK "You have a VNC password (kept scrambled in $V_PWFILE). It is a password of its own, not the one of your account. P sets a new one."
                [ "$V_PW_OPEN" = 1 ] && cl_line WARN 'Other people on this computer can read your VNC password file. P writes it again so that only you can.'
                ;;
            none)
                if [ -n "$V_MY_PORT" ]; then cl_line INFO "The toolbox found no VNC password file of yours ($V_PWFILE). Your running server asks for a password it got elsewhere. P sets one here; the toolbox needs it to start the server again."
                else cl_line FAIL 'You have no VNC password yet. Without one the toolbox starts no VNC server. P sets one (F asks for it too).'; fi
                ;;
            *) cl_line '??' 'Whether you have a VNC password could not be read.' ;;
        esac
        if [ -n "$V_MY_PORT" ]; then
            cl_line OK "Your VNC server is running: display :${V_MY_DISP:-?}, port $V_MY_PORT. S stops it."
            if [ "$V_MY_SCOPE" != 'local' ]; then
                cl_vnc_addresses
                if [ -z "$CL_OUT" ]; then cl_line WARN 'This computer has no network address, so nobody can reach it. See Network.'
                else
                    while IFS= read -r addr; do
                        cl_line '' "From your PC: a VNC program (TigerVNC Viewer, RealVNC Viewer ...) to  $addr:$V_MY_PORT  with the VNC password."
                    done <<<"$CL_OUT"
                fi
            fi
        elif [ "$V_SS_OK" = 1 ]; then
            cl_line FAIL 'Your VNC server is not running. F sets up everything that is missing and starts it; S only starts it.'
            [ -n "$V_NEW_WHY" ] && [ -n "$V_NEW_DISP" ] && cl_line INFO "Display :1 cannot be used ($V_NEW_WHY), so the toolbox would take display :$V_NEW_DISP, port $((5900 + V_NEW_DISP))."
        fi
        cl_vnc_tunnel_line "$port"
        cl_line '' "VNC itself is not encrypted. Across a network you do not trust, send it through SSH instead. On your PC:  $CL_OUT  and then the VNC program to  localhost:$port"
    fi

    cl_vnc_tries

    cl_head 'If this is a CloudShare machine'
    cl_line '' "CloudShare's help says: in the settings of the VM, \"Allow VNC\" must be ON. Then you connect in the browser with CloudShare's own VNC client, or with any VNC program."
    cl_line '' "It says to use port 5901 (that is display :1) and the VNC password: the one of the VNC server, not the one of your account."
    if [ -n "$V_HOME" ] && [ "$V_ROOTSELF" != 1 ] && [ "$port" != 5901 ]; then cl_line WARN "Your VNC server uses port $port, not 5901. CloudShare's help names 5901 only."; fi
    cl_line '' 'The toolbox cannot see or change the settings in CloudShare. This is taken from its help pages; it was not tried from here.'
    cl_blank
    cl_line '' 'Never done by this page: a VNC server without a password or for root, an extra port (X11) left open for other computers, the firewall switched off, a password shown or written to the log. The VNC password is kept in one place only: your own password file.'
}

# ---- the pieces of a change -----------------------------------------------------------------

cl_vnc_ask_password() {
    # Asks twice for a new VNC password -> V_SECRET. 1 = given up or refused (a refusal was already explained).
    local first second
    V_SECRET=''
    while :; do
        cl_ask_secret 'New VNC password (at least 6 characters; VNC only uses the first 8)' || return 1
        first=$CL_SECRET
        CL_SECRET=''
        if [ "${#first}" -lt 6 ]; then
            cl_note WARN 'Too short' 'A VNC password needs at least 6 characters. Nothing was changed.'
            [ "$CL_TESTMODE" = 1 ] && return 1
            continue
        fi
        if ! cl_vnc_plain_text "$first"; then
            cl_note WARN 'Not usable' 'Use only letters without accents, digits and the usual signs: VNC programs do not agree on other characters. Nothing was changed.'
            [ "$CL_TESTMODE" = 1 ] && return 1
            continue
        fi
        cl_ask_secret 'The same VNC password once more' || return 1
        second=$CL_SECRET
        CL_SECRET=''
        if [ "$first" != "$second" ]; then
            cl_note WARN 'Not the same' 'The two passwords are not the same. Nothing was changed.'
            [ "$CL_TESTMODE" = 1 ] && return 1
            continue
        fi
        break
    done
    V_SECRET=$first
    return 0
}

cl_vnc_write_password() {
    # cl_vnc_write_password TOOL - writes V_SECRET into the person's VNC password file with the server's own tool:
    # the password goes in on standard input, as the person, into a new file that takes the place of the old one
    # only when it is not empty. Only the person can read the file (rights 600). The password is cleared afterwards.
    local tool=$1 rc
    cl_run_in "$V_SECRET" runuser -u "$V_AS" -- env -i "HOME=$V_HOME" "USER=$V_AS" "LOGNAME=$V_AS" "PATH=$V_PATH" \
        /bin/sh -c 'umask 077; cd "$HOME" || exit 1; mkdir -p .vnc || exit 1; rm -f .vnc/passwd.cyberlab-new; "$1" -f >.vnc/passwd.cyberlab-new && [ -s .vnc/passwd.cyberlab-new ] && chmod 600 .vnc/passwd.cyberlab-new && mv -f .vnc/passwd.cyberlab-new .vnc/passwd && exit 0; rm -f .vnc/passwd.cyberlab-new; exit 1' sh "$tool"
    rc=$?
    V_SECRET=''
    CL_OUT=''
    return "$rc"
}

cl_vnc_pwtool() {
    # cl_vnc_pwtool KIND -> CL_OUT: the password tool that belongs to the VNC server ('' when none is installed)
    local name
    CL_OUT=''
    case $1 in
        tiger) for name in tigervncpasswd vncpasswd; do if cl_have "$name"; then CL_OUT=$name; return 0; fi; done ;;
        tight) for name in tightvncpasswd vncpasswd; do if cl_have "$name"; then CL_OUT=$name; return 0; fi; done ;;
    esac
    for name in vncpasswd tigervncpasswd tightvncpasswd; do if cl_have "$name"; then CL_OUT=$name; return 0; fi; done
    return 1
}

cl_vnc_xstartup_text() {
    # -> CL_OUT: the start file of a TightVNC desktop. Its last lines are the ones of TightVNC's own default file.
    CL_OUT="#!/bin/sh
$V_MARK It starts the desktop inside your VNC session.
# To take it away: in the CyberLAB toolbox, Remote desktop (VNC) > U.
unset SESSION_MANAGER DBUS_SESSION_BUS_ADDRESS
[ -r \"\$HOME/.Xresources\" ] && xrdb \"\$HOME/.Xresources\"
if [ -x /etc/X11/Xsession ]; then exec /etc/X11/Xsession; fi
exec startxfce4"
}

cl_vnc_stop() {
    # Stops the person's VNC server found by the last reading (V_MY_*): the service first when it runs it, then the
    # program's own "-kill" as the person, then a plain end of the listening process. -> 1 and V_WHY when it still
    # runs afterwards.
    local kind=$V_MY_KIND disp=$V_MY_DISP port=$V_MY_PORT wrapper pid
    V_WHY=''
    if ! cl_vnc_wrapper "$kind"; then V_WHY="it is another kind of VNC server (${V_MY_PROG:-not known}) that the toolbox does not stop"; return 1; fi
    wrapper=$CL_OUT
    [[ $disp =~ ^[0-9]{1,2}$ ]] || { V_WHY='the toolbox could not tell which display it uses'; return 1; }
    if [ -n "$V_UNIT_ACTIVE" ]; then
        cl_run systemctl stop "$V_UNIT_ACTIVE"
        V_UNIT_ACTIVE=''
    fi
    if [ "$CL_DRYRUN" = 1 ]; then cl_vnc_as "$wrapper" -kill ":$disp"; return 0; fi
    sleep 1
    cl_vnc_read_listen; cl_vnc_find_mine
    [ "$V_MY_PORT" = "$port" ] || return 0
    cl_vnc_as "$wrapper" -kill ":$disp"
    sleep 1
    cl_vnc_read_listen; cl_vnc_find_mine
    [ "$V_MY_PORT" = "$port" ] || return 0
    # the program's own way did not end it (its note of the process number can be out of date)
    pid=$V_MY_PID
    if [[ $pid =~ ^[0-9]+$ ]] && [ "$pid" -gt 1 ]; then
        cl_run kill "$pid"
        sleep 2
        cl_vnc_read_listen; cl_vnc_find_mine
        [ "$V_MY_PORT" = "$port" ] || return 0
    fi
    V_WHY="it still listens on port $port"
    return 1
}

cl_vnc_start() {
    # cl_vnc_start KIND DISPLAY - starts the person's VNC server so that other computers can connect, with a
    # password, without the extra X11 port. Then it looks: no answer, a server without a password or an open X11
    # port means the start has failed, and in the last two cases the server is stopped again. -> 1 and V_WHY
    local kind=$1 disp=$2 port=$((5900 + $2)) wrapper said try
    V_WHY=''
    cl_vnc_wrapper "$kind" || { V_WHY='the toolbox does not know how to start this VNC server'; return 1; }
    wrapper=$CL_OUT
    if [ "$CL_PERSON" = 'root' ] || [ "$V_AS" = 'root' ] || [ "$V_UID" = 0 ]; then V_WHY='the toolbox never starts a VNC server for root'; return 1; fi
    # never a server without a password
    if [ "$CL_DRYRUN" != 1 ] && [ ! -s "$V_PWFILE" ]; then V_WHY='there is no VNC password, and the toolbox starts no VNC server without one'; return 1; fi
    if [ "$kind" = 'tiger' ]; then
        cl_vnc_as "$wrapper" ":$disp" -localhost no -SecurityTypes VncAuth,TLSVnc -geometry "$V_GEOMETRY" -depth 24
    else
        cl_vnc_as "$wrapper" ":$disp" -geometry "$V_GEOMETRY" -depth 24 -nolisten tcp
    fi
    [ "$CL_DRYRUN" = 1 ] && return 0
    cl_clean "$(printf '%s' "$CL_OUT" | tail -n 4 | tr '\n' ' ')"
    said=${CL_OUT:0:300}
    for try in 1 2 3 4; do
        sleep 1
        cl_vnc_read_listen; cl_vnc_find_mine
        [ "$V_MY_PORT" = "$port" ] && break
    done
    if [ "$V_MY_PORT" != "$port" ]; then V_WHY="it did not come up: nothing of yours listens on port $port.${said:+ The program said: $said}"; return 1; fi
    if [ -n "$V_MY_X11" ]; then
        cl_vnc_stop
        V_WHY="it opened a second port ($V_MY_X11, for X11 programs) for other computers although it was told not to. The toolbox stopped it again"
        return 1
    fi
    cl_vnc_ask 127.0.0.1 "$port" "$V_MY_PID" "$V_MY_START"
    if [ "$V_RFB" = 'ok' ] && [ "$V_RFB_SIGN" = 'nopass' ]; then
        cl_vnc_stop
        V_WHY='it let people in without a password (a settings file of this computer says so). The toolbox stopped it again'
        return 1
    fi
    return 0
}

cl_vnc_boot_plan() {
    # cl_vnc_boot_plan KIND DISPLAY -> V_B_FILES and V_B_OWN (the files the step "start with the computer" writes, for the
    # record), V_B_UNIT. 1 and V_WHY when the step cannot be done.
    local kind=$1 disp=$2 file line
    V_B_FILES=(); V_B_OWN=(); V_B_UNIT=''; V_WHY=''
    if [[ ! $V_HOME =~ ^/[A-Za-z0-9._/@+-]+$ ]]; then V_WHY='the home folder of your account has a name with unusual characters'; return 1; fi
    if [ "$kind" = 'tiger' ]; then
        V_B_UNIT="tigervncserver@:$disp.service"
        file="$V_ROOT/etc/tigervnc/vncserver.users"
        if [ -r "$file" ]; then
            while IFS= read -r line; do
                line=${line//[[:space:]]/}
                case $line in
                    ":$disp=$V_AS") ;;
                    ":$disp="*) V_WHY="display :$disp is already given to ${line#*=} in /etc/tigervnc/vncserver.users"; return 1 ;;
                esac
            done <"$file"
        fi
        V_B_FILES=("$file" "$V_ROOT/etc/systemd/system/multi-user.target.wants/$V_B_UNIT")
        V_B_OWN=("$V_HOME/.vnc/tigervnc.conf")
    else
        V_B_UNIT=$V_TIGHT_UNIT
        V_B_FILES=("$V_ROOT/etc/systemd/system/$V_TIGHT_UNIT" "$V_ROOT/etc/systemd/system/multi-user.target.wants/$V_TIGHT_UNIT")
    fi
    return 0
}

cl_vnc_boot_on() {
    # cl_vnc_boot_on KIND DISPLAY - makes the person's VNC server start with the computer, the way the installed
    # server offers. The files were saved for "Put it back" by the caller. -> 1 and V_WHY
    local kind=$1 disp=$2 file old text bin
    V_WHY=''
    if [ "$kind" = 'tiger' ]; then
        # 1. the person in TigerVNC's list
        file="$V_ROOT/etc/tigervnc/vncserver.users"
        old=''
        [ -r "$file" ] && old=$(cat -- "$file" 2>/dev/null)
        if ! printf '%s\n' "$old" | tr -d ' \t' | grep -Fxq ":$disp=$V_AS"; then
            [ -n "$old" ] || old='# TigerVNC User assignment: <display>=<username>'
            cl_write_file "$file" 0644 "$old
:$disp=$V_AS" || { V_WHY="the file /etc/tigervnc/vncserver.users could not be written"; return 1; }
        fi
        # 2. listen for other computers, also when the service starts it (the person's own file: their rights, not root's)
        file="$V_HOME/.vnc/tigervnc.conf"
        cl_read_own "$V_AS" "$file"
        old=$CL_OUT
        if [[ $old != *"$V_MARK"* ]]; then
            text="$V_MARK To take it away: U on that page.
# Your VNC server listens for other computers (not only for this one) and asks for the VNC password.
\$localhost = \"no\";
\$SecurityTypes = \"VncAuth,TLSVnc\";"
            if [ -n "$old" ]; then text="$old
$text"
            else text="$text
\$depth = \"24\";
\$geometry = \"$V_GEOMETRY\";"; fi
            cl_write_own "$V_AS" "$file" 0644 "$text" || { V_WHY="the file $file could not be written"; return 1; }
        fi
        # 3. TigerVNC's own service for this display
        cl_run systemctl enable "tigervncserver@:$disp.service" || { V_WHY="the service tigervncserver@:$disp could not be switched on"; return 1; }
        return 0
    fi
    bin=$(command -v tightvncserver 2>/dev/null) || bin=''
    [ -n "$bin" ] || bin='/usr/bin/tightvncserver'
    text="$V_MARK
# It starts the VNC desktop of $V_AS when the computer starts. To take it away: U on that page.
[Unit]
Description=VNC desktop of $V_AS on display :$disp (CyberLAB toolbox)
After=network.target systemd-user-sessions.service

[Service]
Type=oneshot
RemainAfterExit=yes
User=$V_UID
WorkingDirectory=$V_HOME
Environment=LANG=$V_LANG
ExecStart=$bin :$disp -geometry $V_GEOMETRY -depth 24 -nolisten tcp
ExecStop=$bin -kill :$disp

[Install]
WantedBy=multi-user.target"
    cl_write_file "$V_ROOT/etc/systemd/system/$V_TIGHT_UNIT" 0644 "$text" || { V_WHY="the file /etc/systemd/system/$V_TIGHT_UNIT could not be written"; return 1; }
    cl_run systemctl daemon-reload
    cl_run systemctl enable "$V_TIGHT_UNIT" || { V_WHY="the service $V_TIGHT_UNIT could not be switched on"; return 1; }
    return 0
}

cl_vnc_pkg_servers() {
    # 0 when a package server of this computer answers (or its packages come from a folder or through a proxy,
    # which the toolbox cannot try). 1 when none of them answers. It only opens a connection and closes it.
    local word host port seen=' ' n=0
    local -a words=()
    local re_proxy='Acquire::https?::Proxy "[^"]'
    if cl_read apt-config dump && [[ $CL_OUT =~ $re_proxy ]]; then return 0; fi
    cl_read apt-cache policy || return 0
    read -ra words <<<"${CL_OUT//$'\n'/ }"
    for word in ${words[@]+"${words[@]}"}; do
        case $word in
            http://*) port=80 ;;
            https://*) port=443 ;;
            *) continue ;;
        esac
        host=${word#*://}; host=${host%%/*}; host=${host##*@}
        if [[ $host =~ ^(.+):([0-9]{1,5})$ ]]; then host=${BASH_REMATCH[1]}; port=${BASH_REMATCH[2]}; fi
        [[ $host =~ ^[A-Za-z0-9._-]+$ ]] || continue
        [[ $seen == *" $host "* ]] && continue
        seen+="$host "
        n=$((n + 1))
        [ "$n" -gt 4 ] && break
        if timeout 4 bash -c 'exec 9<"$1"' _ "$V_TCP/$host/$port" >/dev/null 2>&1; then return 0; fi
    done
    [ "$n" -eq 0 ] && return 0
    return 1
}

# ---- F: force it on -------------------------------------------------------------------------

cl_vnc_force() {
    # "Force VNC on": everything on the list of fixes, after one question.
    local fix kind disp port n=0 size='' wrapper tool text line do_start='' pw_ok=1 start_ok=1 dir rc asks
    local -a plan=() pkgs=() did=() failed=() files=() own=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_busy 'Reading again what VNC needs on this computer...'
    cl_vnc_read
    if [ "$V_ROOTSELF" = 1 ]; then cl_note INFO 'Not for root' 'You are working as root itself. The toolbox never starts a VNC server for root. Sign in with your own account and start the toolbox from there with sudo.' 'Nothing was changed.'; return 0; fi
    if [ -z "$V_HOME" ]; then cl_note FAIL 'Not changed' "The home folder of your account ($CL_PERSON) was not found, so the toolbox cannot set up a VNC server for you. Nothing was changed."; return 0; fi
    if [ "${#V_FIXES[@]}" -eq 0 ]; then
        if [ "${#V_PROBLEMS[@]}" -gt 0 ]; then cl_note INFO 'Nothing the toolbox can set right by itself' "${V_PROBLEMS[0]}" 'This one needs a person: the page says what it is. Nothing was changed.'
        elif [ "$V_UNREAD" -gt 0 ]; then cl_note INFO 'Nothing to do' 'The toolbox found nothing to set up. It could not read everything, though: look at the lines marked [ ?? ] on the page. Nothing was changed.'
        else cl_note OK 'Nothing to do' "Everything VNC needs on this computer is in place: your VNC server answers on port $V_PORT. If a connection still does not arrive, the cause is outside this computer: the address, the lab network, or the settings of the lab platform." 'Nothing was changed.'; fi
        return 0
    fi

    # ---- the plan, fixed now from this reading ----
    kind=$V_KIND
    [ -n "$V_MY_PORT" ] && [ "$V_MY_KIND" != 'other' ] && kind=$V_MY_KIND
    [ -n "$kind" ] || kind='tiger'
    if cl_vnc_fix restart || { [ -n "$V_MY_PORT" ] && ! cl_vnc_fix start; }; then disp=$V_MY_DISP; else disp=$V_NEW_DISP; fi
    if [[ ! $disp =~ ^[0-9]{1,2}$ ]]; then cl_note FAIL 'Not changed' 'The displays :1 to :9 (ports 5901 to 5909) are all in use on this computer, so there is no room for another VNC server. Nothing was changed.'; return 0; fi
    port=$((5900 + disp))
    if cl_vnc_fix restart && cl_vnc_inside "$disp"; then
        cl_note FAIL 'Not from inside this VNC desktop' "Your VNC server has to be stopped and started again, and you are working in a window of that very VNC desktop (display :$disp). Stopping it closes this window and the toolbox with it, before the server is started again." 'Start the toolbox from the console of the VM or over SSH and press F there. Nothing was changed.'
        return 0
    fi
    cl_vnc_wrapper "$kind"; wrapper=$CL_OUT
    for fix in "${V_FIXES[@]}"; do
        n=$((n + 1))
        case $fix in
            install)
                text=''
                if [ -z "$V_KIND" ] && [ -z "$V_MY_PORT" ]; then
                    for line in $V_PKG_SERVER; do pkgs+=("$line"); done
                    text='a VNC server (TigerVNC)'
                fi
                if [ -z "$V_DESK" ]; then
                    for line in $V_PKG_DESKTOP; do pkgs+=("$line"); done
                    text+="${text:+ and }a small desktop (Xfce)"
                fi
                cl_busy 'Asking the package tool how big that is...'
                if ! cl_pkg_plan --no-install-recommends "${pkgs[@]}"; then
                    cl_note FAIL 'Not changed' "VNC needs programs that are not on this computer: $text." 'The package tool of this computer cannot offer them right now: its list of packages is missing or out of date, or this computer has no way to the package servers (normal in a closed lab network).' 'With a way to the internet: read the list again under Updates and software (key C), then press F here again. Nothing was changed.'
                    return 0
                fi
                size=$CL_OUT
                cl_busy 'Trying whether the package servers answer...'
                if ! cl_vnc_pkg_servers; then
                    cl_note FAIL 'Not changed' "VNC needs programs that are not on this computer: $text ($size)." 'None of the package servers of this computer answers. In a closed lab network that is normal, and then nothing can be fetched from here.' 'Nothing was changed.'
                    return 0
                fi
                plan+=("$n. Install $text: $size. It comes without the recommended extras, and it can take some minutes. These programs stay on the computer when you put the rest back.")
                ;;
            password)
                plan+=("$n. Ask you for a VNC password and keep it, scrambled by the VNC program itself, in your own file $V_PWFILE (only you can read it). It is a password of its own, not the one of your account, and VNC only uses its first 8 characters.")
                ;;
            start)
                cl_vnc_kind_name "$kind"
                text="$n. Start a VNC server ($CL_OUT) for $CL_PERSON on display :$disp, which is port $port, $V_GEOMETRY large, so that other computers can connect to it with the VNC password."
                [ "$disp" != 1 ] && [ -n "$V_NEW_WHY" ] && text+=" Display :1 cannot be used: $V_NEW_WHY."
                if [ "$kind" = 'tight' ] && [ ! -e "$V_HOME/.vnc/xstartup" ]; then text+=" For that the toolbox writes the small start file of the VNC desktop ($V_HOME/.vnc/xstartup)."; fi
                plan+=("$text")
                do_start='start'
                ;;
            restart)
                plan+=("$n. Stop your VNC server on display :$disp and start it again so that other computers can connect (port $port) and it asks for the VNC password. The programs that are open in that VNC desktop are closed, and work in them that is not saved is lost. That cannot be put back.")
                do_start='restart'
                ;;
            ufw)
                if [ "$V_FW_DENY" = 1 ]; then plan+=("$n. Open port $port in the firewall of this computer (ufw) although one of its rules refuses it: $V_FW_RULE. Somebody may have wanted that; U brings that rule back. The firewall stays on.")
                else plan+=("$n. Open port $port for incoming connections in the firewall of this computer (ufw). Only that one port; the firewall stays on."); fi
                ;;
            boot)
                if ! cl_vnc_boot_plan "$kind" "$disp"; then
                    plan+=("$n. (Not done: start with the computer. The reason: $V_WHY.)")
                    V_B_FILES=(); V_B_OWN=(); V_B_UNIT=''
                elif [ "$kind" = 'tiger' ]; then
                    plan+=("$n. Make it start by itself when the computer starts, the way TigerVNC offers: your name is entered for display :$disp in /etc/tigervnc/vncserver.users, \"listen for other computers\" goes into your settings file $V_HOME/.vnc/tigervnc.conf, and the service $V_B_UNIT is switched on.")
                else
                    plan+=("$n. Make it start by itself when the computer starts: a small service of the toolbox's own (/etc/systemd/system/$V_TIGHT_UNIT) that starts TightVNC as $CL_PERSON.")
                fi
                ;;
        esac
    done
    cl_vnc_tunnel_line "$port"
    cl_confirm 'Set up VNC on this computer now?' 'This is what the toolbox will do:' "${plan[@]}" "Good to know: VNC itself is not encrypted. In a closed lab network, or through the lab platform's own connection, that is how it is used. Across an open network use an SSH tunnel instead. On your PC:
    $CL_OUT
and then the VNC program to localhost:$port." 'U on this page puts back what the toolbox changes here: its files are taken away, the port is closed again, the server it started is stopped. Installed programs stay.' || return 0

    # ---- the password first: giving up here changes nothing ----
    if cl_vnc_fix password; then
        if ! cl_vnc_ask_password; then cl_note INFO 'Nothing was changed' 'No VNC password was given, and the toolbox starts no VNC server without one.'; return 0; fi
    fi

    # ---- install (cannot be put back; the question said so) ----
    if cl_vnc_fix install; then
        if ! cl_pkg_install 'Installing what VNC needs' --no-install-recommends "${pkgs[@]}"; then
            V_SECRET=''
            cl_note FAIL 'Not installed' "$CL_OUT" 'The other steps were not started: they need these programs. Nothing else was changed.'
            return 0
        fi
        did+=('The programs were installed.')
    fi

    # ---- the record for "Put it back": every file the steps write, before the first of them ----
    if ! cl_undo_begin vnc "Remote desktop (VNC): set up for $CL_PERSON on port $port"; then
        V_SECRET=''
        cl_note FAIL 'Not changed' 'The record for "Put it back" could not be made, so the toolbox changed no settings.'
        return 0
    fi
    # the password file is only recorded as "there was none": a copy of a password is never kept
    # (if one appeared since the page was read, it is not recorded at all: nothing of it may be copied)
    if cl_vnc_fix password && [ ! -s "$V_PWFILE" ]; then own+=("$V_PWFILE"); fi
    if [ -n "$do_start" ]; then
        [ "$kind" = 'tight' ] && [ ! -e "$V_HOME/.vnc/xstartup" ] && own+=("$V_HOME/.vnc/xstartup")
        cl_undo_note stop "$kind $disp $CL_PERSON"
    fi
    # the firewall: the record holds the port, and "Put it back" takes exactly that one rule out again. The rule
    # files themselves are not put back: that would also throw away every rule made after this one (the SSH port,
    # for example), and could shut the person out.
    if cl_vnc_fix ufw && ! cl_ufw_note "$port"; then
        cl_undo_drop
        V_SECRET=''
        cl_note FAIL 'Not changed' 'The rules of the firewall (ufw) could not be read or noted for "Put it back", so the toolbox changed no settings.'
        return 0
    fi
    if cl_vnc_fix boot && [ -n "$V_B_UNIT" ]; then
        files+=("${V_B_FILES[@]}")
        own+=(${V_B_OWN[@]+"${V_B_OWN[@]}"})
        cl_undo_note unit "$V_B_UNIT"
    fi
    if { [ "${#files[@]}" -gt 0 ] && ! cl_undo_save "${files[@]}"; } || { [ "${#own[@]}" -gt 0 ] && ! cl_undo_save_own "$V_AS" "${own[@]}"; }; then
        cl_undo_drop
        V_SECRET=''
        cl_note FAIL 'Not changed' 'A copy of the settings as they are now could not be saved, so the toolbox changed no settings.'
        return 0
    fi
    cl_undo_end

    # ---- the steps; one that fails is written down and the next still runs ----
    if cl_vnc_fix password; then
        cl_busy 'Storing the VNC password...'
        cl_vnc_pwtool "$kind"; tool=$CL_OUT
        if [ -z "$tool" ] && [ "$CL_DRYRUN" = 1 ]; then tool='vncpasswd'; fi
        if [ -z "$tool" ]; then V_SECRET=''; pw_ok=0; failed+=('The VNC password was not stored: the password tool of the VNC server (vncpasswd) is missing.')
        elif cl_vnc_write_password "$tool"; then did+=('Your VNC password was stored.')
        else pw_ok=0; failed+=('The VNC password could not be stored in your password file.'); fi
    fi
    V_SECRET=''
    if [ -n "$do_start" ]; then
        if [ "$pw_ok" = 0 ]; then failed+=('The VNC server was not started: there is no VNC password.')
        else
            rc=0
            if [ "$do_start" = 'restart' ]; then
                cl_busy 'Stopping your VNC server...'
                cl_vnc_stop || { rc=1; failed+=("Your VNC server could not be stopped: $V_WHY."); }
            fi
            if [ "$rc" = 0 ]; then
                if [ "$kind" = 'tight' ] && [ ! -e "$V_HOME/.vnc/xstartup" ]; then
                    cl_vnc_xstartup_text
                    cl_write_own "$V_AS" "$V_HOME/.vnc/xstartup" 0755 "$CL_OUT" || failed+=("The start file $V_HOME/.vnc/xstartup could not be written.")
                fi
                cl_busy 'Starting your VNC server...'
                if cl_vnc_start "$kind" "$disp"; then did+=("Your VNC server was started on display :$disp, port $port.")
                else rc=1; failed+=("The VNC server was not started: $V_WHY."); fi
            fi
            [ "$rc" = 0 ] || start_ok=0
        fi
    fi
    if cl_vnc_fix ufw; then
        cl_busy 'Opening the port in the firewall...'
        if cl_ufw_open "$port" 'VNC (CyberLAB toolbox)'; then did+=("Port $port was opened in the firewall of this computer (ufw).")
        else failed+=("Port $port could not be opened in the firewall (ufw).${CL_OUT:+ It said: ${CL_OUT:0:200}}"); fi
    fi
    if cl_vnc_fix boot; then
        if [ -z "$V_B_UNIT" ]; then failed+=("Start with the computer was not set up: $V_WHY.")
        elif [ "$pw_ok" = 0 ]; then failed+=('Start with the computer was not set up: there is no VNC password.')
        elif [ "$start_ok" = 0 ]; then
            # what could not be started now (or had to be stopped again) is not made to start by itself, unseen
            failed+=('Start with the computer was not set up: the VNC server could not be started just now, and the toolbox does not make something start by itself that it could not start and check here.')
        else
            cl_busy 'Setting up the start with the computer...'
            if cl_vnc_boot_on "$kind" "$disp"; then did+=('It now starts by itself when the computer starts.')
            else failed+=("Start with the computer was not set up: $V_WHY."); fi
        fi
    fi

    # ---- look again and say what is ready ----
    cl_busy 'Checking again...'
    cl_vnc_read
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed. The log lists what the toolbox would have done.'; return 0; fi
    text=$(printf '%s\n' ${did[@]+"${did[@]}"})
    if [ "${#failed[@]}" -eq 0 ] && [ "${#V_PROBLEMS[@]}" -eq 0 ] && [ "$V_UNREAD" -eq 0 ]; then
        cl_vnc_addresses
        line=${CL_OUT%%$'\n'*}
        if [ -n "$line" ]; then line="$line:$V_PORT"; else line="this computer, port $V_PORT"; fi
        asks='the VNC password'
        [ "$V_RFB_SIGN" = 'own' ] || asks='a sign-in'
        cl_note OK 'VNC is on' "$text" "Your VNC server answers on port $V_PORT and asks for $asks. Connect a VNC program to $line." 'Whether a connection from outside arrives: W on the page. To take it all away again: U.'
    else
        line=$(printf '%s\n' ${failed[@]+"${failed[@]}"})
        [ -n "$line" ] || line="Still open: ${V_PROBLEMS[0]:-something could not be read (the lines marked [ ?? ] on the page).}"
        cl_note WARN 'Not everything is done' "$text" "$line" 'The page shows how things stand now. Every step is in the log (Toolbox > What the toolbox did).'
    fi
    return 0
}

# ---- S, P, W, U -----------------------------------------------------------------------------

cl_vnc_startstop() {
    # S: stop the person's VNC server when it runs, start it when it does not.
    local kind disp port text
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "$V_ROOTSELF" = 1 ]; then cl_note INFO 'Not for root' 'You are working as root itself. The toolbox never starts a VNC server for root. Sign in with your own account and start the toolbox from there with sudo.'; return 0; fi
    if [ -z "$V_HOME" ]; then cl_note FAIL 'Not changed' "The home folder of your account ($CL_PERSON) was not found."; return 0; fi
    if [ "$V_SS_OK" != 1 ]; then cl_note FAIL 'Not changed' 'The toolbox could not read which programs listen on this computer, so it does not know whether your VNC server runs. Nothing was changed.'; return 0; fi
    if [ -n "$V_MY_PORT" ]; then
        if [ "$V_MY_KIND" = 'other' ]; then cl_note INFO 'Not stopped' "Your VNC server is of another kind (${V_MY_PROG:-not known}). The toolbox only stops TigerVNC and TightVNC. Nothing was changed."; return 0; fi
        port=$V_MY_PORT
        text=''
        if cl_vnc_inside "$V_MY_DISP"; then text='Careful: you are working in a window of this very VNC desktop. It closes too, and the toolbox with it. To start the server again you then need the console of the VM or SSH.'; fi
        cl_confirm "Stop your VNC server (display :$V_MY_DISP, port $port)?" 'Everybody who is connected to it is cut off. The programs that are open in that VNC desktop are closed, and work in them that is not saved is lost.' 'S starts it again later, with an empty desktop.' "$text" || return 0
        cl_busy 'Stopping your VNC server...'
        if cl_vnc_stop; then
            if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
            cl_note OK 'Stopped' "Your VNC server was stopped. Nothing listens on port $port any more."
        else cl_note FAIL 'Not stopped' "Your VNC server could not be stopped: $V_WHY."; fi
        return 0
    fi
    kind=$V_KIND
    if [ -z "$kind" ]; then cl_note INFO 'No VNC server is installed' 'There is nothing to start yet. F installs a VNC server and sets everything up.'; return 0; fi
    if [ -z "$V_DESK" ]; then cl_note INFO 'No desktop is installed' 'A VNC server without a desktop has nothing to show. F installs a small one and sets everything up.'; return 0; fi
    if [ "$V_PW" != 'has' ]; then cl_note INFO 'No VNC password yet' 'The toolbox starts no VNC server without a password. Set one with P, then press S again (or let F do all of it).'; return 0; fi
    disp=$V_NEW_DISP
    if [[ ! $disp =~ ^[0-9]{1,2}$ ]]; then cl_note FAIL 'Not started' 'The displays :1 to :9 (ports 5901 to 5909) are all in use on this computer.'; return 0; fi
    port=$((5900 + disp))
    cl_vnc_kind_name "$kind"
    text="Your VNC server ($CL_OUT) is started on display :$disp, which is port $port, so that other computers can connect to it with the VNC password."
    [ "$disp" != 1 ] && [ -n "$V_NEW_WHY" ] && text+=" Display :1 cannot be used: $V_NEW_WHY."
    if [ "$kind" = 'tight' ] && [ ! -e "$V_HOME/.vnc/xstartup" ]; then text+=" The toolbox writes the small start file of the VNC desktop first ($V_HOME/.vnc/xstartup); U takes it away again."; fi
    cl_vnc_tunnel_line "$port"
    cl_confirm 'Start your VNC server?' "$text" "VNC itself is not encrypted. In a closed lab network, or through the lab platform's own connection, that is how it is used. Across an open network use an SSH tunnel instead. On your PC:
    $CL_OUT" 'If the firewall of this computer keeps the port shut, the page says so afterwards; F opens it.' || return 0
    if [ "$kind" = 'tight' ] && [ ! -e "$V_HOME/.vnc/xstartup" ]; then
        if ! { cl_undo_begin vnc "Remote desktop (VNC): start file of the VNC desktop written for $CL_PERSON" && cl_undo_save_own "$V_AS" "$V_HOME/.vnc/xstartup" && cl_undo_end; }; then
            cl_undo_drop
            cl_note FAIL 'Not started' 'The record for "Put it back" could not be made, so nothing was changed.'
            return 0
        fi
        cl_vnc_xstartup_text
        if ! cl_write_own "$V_AS" "$V_HOME/.vnc/xstartup" 0755 "$CL_OUT"; then cl_note FAIL 'Not started' "The start file $V_HOME/.vnc/xstartup could not be written."; return 0; fi
    fi
    cl_busy 'Starting your VNC server...'
    if cl_vnc_start "$kind" "$disp"; then
        if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
        if [ "$V_RFB" = 'ok' ] && [ "$V_RFB_SIGN" = 'own' ]; then cl_note OK 'Started' "Your VNC server runs on display :$disp, port $port, and asks for the VNC password."
        else cl_note WARN 'Started' "Your VNC server runs on display :$disp and listens on port $port, but the toolbox could not yet read what it answers there. The page shows it: look at the lines under \"The VNC server\"."; fi
    else cl_note FAIL 'Not started' "Your VNC server was not started: $V_WHY."; fi
    return 0
}

cl_vnc_password() {
    # P: a new VNC password for the person.
    local tool kind=$V_KIND fresh=0 long=0
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "$V_ROOTSELF" = 1 ]; then cl_note INFO 'Not for root' 'You are working as root itself. The toolbox sets up no VNC server and no VNC password for root. Sign in with your own account and start the toolbox from there with sudo.'; return 0; fi
    if [ -z "$V_HOME" ]; then cl_note FAIL 'Not changed' "The home folder of your account ($CL_PERSON) was not found."; return 0; fi
    [ -n "$V_MY_PORT" ] && [ "$V_MY_KIND" != 'other' ] && kind=$V_MY_KIND
    cl_vnc_pwtool "$kind"; tool=$CL_OUT
    if [ -z "$tool" ]; then cl_note INFO 'No VNC server is installed' "The password is written by the VNC server's own tool, and that is not on this computer yet. F installs a VNC server and asks for the password on the way."; return 0; fi
    if [ "$V_PW" = 'has' ]; then
        cl_confirm "Set a new VNC password for $CL_PERSON?" 'It takes the place of the VNC password you have now. The old one cannot be put back: the toolbox keeps no copy of a password.' 'It is a password of its own, not the one of your account, and VNC only uses its first 8 characters.' || return 0
    else
        fresh=1
        cl_confirm "Set a VNC password for $CL_PERSON?" "It is kept, scrambled by the VNC program itself, in your own file $V_PWFILE (only you can read it)." 'It is a password of its own, not the one of your account, and VNC only uses its first 8 characters.' || return 0
    fi
    cl_vnc_ask_password || return 0
    [ "${#V_SECRET}" -gt 8 ] && long=1
    if [ "$fresh" = 1 ]; then
        # there was none: recorded as "no file", so that "Put it back" takes the file away again
        if [ -s "$V_PWFILE" ]; then
            # a password file appeared since the page was read: the toolbox keeps no copy of it, so no record
            fresh=0
        elif ! { cl_undo_begin vnc "Remote desktop (VNC): VNC password set for $CL_PERSON (there was none before)" && cl_undo_save_own "$V_AS" "$V_PWFILE" && cl_undo_end; }; then
            cl_undo_drop
            V_SECRET=''
            cl_note FAIL 'Not changed' 'The record for "Put it back" could not be made, so nothing was changed.'
            return 0
        fi
    fi
    cl_busy 'Storing the VNC password...'
    if ! cl_vnc_write_password "$tool"; then cl_note FAIL 'Not changed' 'The VNC password could not be stored in your password file. The one from before, if there was one, is still in place.'; return 0; fi
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    if [ "$long" = 1 ]; then cl_note OK 'VNC password set' 'Your VNC password was stored. It was longer than 8 characters: VNC only uses the first 8, so type only those (or all of it; most VNC programs cut it themselves).' 'A VNC server that runs now may still ask for the old one until it is stopped and started (S).'
    else cl_note OK 'VNC password set' 'Your VNC password was stored.' 'A VNC server that runs now may still ask for the old one until it is stopped and started (S).'; fi
    return 0
}

cl_vnc_wait_new() {
    # cl_vnc_wait_new FILE - shows, in plain words, what the log got since the last look (V_W_FROM = the lines
    # already seen). Counts in V_W_ARR (from other computers) and V_W_LOCAL (from this computer itself).
    local file=$1 now line text
    now=$(wc -l <"$file" 2>/dev/null) || now=$V_W_FROM
    [[ $now =~ ^[0-9]+$ ]] || now=$V_W_FROM
    [ "$now" -gt "$V_W_FROM" ] || return 0
    while IFS= read -r line; do
        cl_vnc_log_line "$line"
        [ -n "$V_EV" ] || continue
        text=$V_EV_ADDR
        if cl_vnc_is_local "$V_EV_ADDR"; then text='this computer itself'; fi
        case $V_EV in
            arrive)
                cl_show_text "  ${V_EV_WHEN:+$V_EV_WHEN  }A connection arrived from $text."
                if cl_vnc_is_local "$V_EV_ADDR"; then V_W_LOCAL=$((V_W_LOCAL + 1)); else V_W_ARR=$((V_W_ARR + 1)); fi
                ;;
            wrong) cl_show_text "  ${V_EV_WHEN:+$V_EV_WHEN  }Wrong VNC password from $text." ;;
            in) cl_show_text "  ${V_EV_WHEN:+$V_EV_WHEN  }Signed in: $text sees your VNC desktop now." ;;
            locked) cl_show_text "  ${V_EV_WHEN:+$V_EV_WHEN  }Turned away after too many wrong passwords: $text." ;;
            gone) cl_show_text "  ${V_EV_WHEN:+$V_EV_WHEN  }The connection from $text ended." ;;
        esac
    done < <(LC_ALL=C tail -n "+$((V_W_FROM + 1))" -- "$file" 2>/dev/null | head -n 2000 | tr -d '\000\r')
    V_W_FROM=$now
    return 0
}

cl_vnc_wait() {
    # W: follows the log of the person's VNC server for up to V_WAIT seconds (or until a key) and says in plain
    # words what arrives. It only reads.
    local file limit=$V_WAIT n=0 addr
    if [ "$V_ROOTSELF" = 1 ] || [ -z "$V_HOME" ]; then cl_note INFO 'Nothing to wait for' 'There is no VNC server for this account.'; return 0; fi
    if [ -z "$V_MY_PORT" ]; then cl_note INFO 'Nothing to wait for' 'Your VNC server is not running, so no connection can arrive. F sets it up; S starts it.'; return 0; fi
    if ! cl_vnc_logfile "$V_MY_DISP"; then cl_note INFO 'Cannot watch' 'The toolbox found no log of your VNC server (it looks in the folder .vnc of your home folder), so it cannot show what arrives.'; return 0; fi
    file=$CL_OUT
    [[ $limit =~ ^[0-9]{1,4}$ ]] && [ "$limit" -ge 1 ] || limit=60
    V_W_ARR=0; V_W_LOCAL=0
    V_W_FROM=$(wc -l <"$file" 2>/dev/null) || V_W_FROM=0
    [[ $V_W_FROM =~ ^[0-9]+$ ]] || V_W_FROM=0
    cl_vnc_addresses
    addr=${CL_OUT%%$'\n'*}
    cl_show_begin 'Waiting for a VNC connection'
    cl_show_text "Connect now from your PC: a VNC program to ${addr:-the address of this computer}:$V_MY_PORT"
    cl_show_text "The toolbox watches the log of your VNC server for up to $limit seconds."
    [ "$CL_TESTMODE" = 1 ] || cl_show_text 'Press any key to stop.'
    cl_show_text ''
    V_LG_WHEN=''; V_LG_ADDR=''
    while [ "$n" -lt "$limit" ]; do
        cl_vnc_wait_new "$file"
        n=$((n + 1))
        # in a test run nobody is at the keyboard: the time runs out by itself
        if [ "$CL_TESTMODE" = 1 ]; then sleep 1
        elif cl_key 1; then break
        elif [ "$CL_GONE" = 1 ]; then cl_leave 0; fi
    done
    cl_vnc_wait_new "$file"
    cl_show_text ''
    if [ "$V_W_ARR" -gt 0 ]; then
        cl_show_text "Connections from other computers that reached your VNC server: $V_W_ARR."
        cl_show_text 'The way from outside to this computer is open.'
    elif [ "$V_W_LOCAL" -gt 0 ]; then
        cl_show_text 'Only connections from this computer itself arrived (through an SSH tunnel,'
        cl_show_text 'or a test made on this computer).'
    else
        cl_show_text 'Nothing arrived. If you tried to connect in that time, the try did not get'
        cl_show_text 'as far as this computer. Look at the address and the port you gave, and at'
        cl_show_text 'what lies between your PC and this computer: the lab network, the firewall'
        cl_show_text 'of the lab platform, in CloudShare the VM setting "Allow VNC".'
    fi
    cl_show_end 'Finished watching.'
    return 0
}

cl_vnc_putback() {
    # U: puts back everything this page changed (the records of the tag "vnc"), newest first.
    local i text='' warn='' ok=0 bad='' stops=0 inside=0 kind disp name
    local -a dirs=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_undo_list
    for i in "${!CL_U_DIR[@]}"; do
        [ "${CL_U_TAG[i]}" = 'vnc' ] || continue
        dirs+=("${CL_U_DIR[i]}")
        text+="${text:+$'\n'}- ${CL_U_WHEN[i]}  ${CL_U_TEXT[i]}"
        if cl_undo_get "${CL_U_DIR[i]}" stop && [ -n "$CL_OUT" ]; then
            stops=1
            read -r kind disp name <<<"$CL_OUT"
            if cl_vnc_inside "$disp"; then inside=1; fi
        fi
    done
    if [ "${#dirs[@]}" -eq 0 ]; then cl_note INFO 'Nothing to put back' 'This page has not changed anything on this computer (or everything is back already).'; return 0; fi
    [ "$stops" = 1 ] && warn='The VNC server that the toolbox started is stopped: everybody who is connected is cut off, the programs open in that VNC desktop are closed, and work in them that is not saved is lost.'
    [ "$inside" = 1 ] && warn='You are working in a window of the VNC desktop that the toolbox started. The toolbox does not stop that desktop from inside it (it would end the toolbox in the middle): everything else is put back, and the VNC server keeps running until you stop it with S, from the console of the VM or over SSH.'
    cl_confirm 'Put back what this page changed?' "$text" 'The files the toolbox wrote are taken away or get their old content, the port it opened in the firewall is closed again (the other rules of the firewall stay), and the VNC server no longer starts with the computer. What somebody changed in those files since then is lost too.' "$warn" 'What stays: programs that were installed, and a VNC password that took the place of an older one.' || return 0
    cl_busy 'Putting it back...'
    for i in "${!dirs[@]}"; do
        if cl_put_back "${dirs[i]}"; then ok=$((ok + 1))
        else bad+="${bad:+; }$CL_OUT"; fi
    done
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed. The log lists what the toolbox would have put back.'; return 0; fi
    if [ -z "$bad" ]; then cl_note OK 'Put back' "$text" 'The settings are as they were before this page changed them. Installed programs are still there.'
    else cl_note FAIL 'Not everything is back' "$bad" 'Everything else was put back. The page shows how things stand now, and every step is in the log (Toolbox > What the toolbox did).'; fi
    return 0
}

cl_undo_after_vnc() {
    # After the files of a record of this page are back: take the firewall rule out again, stop the service and
    # the server the toolbox started. It works from the record's notes only (it also runs from Toolbox > Put it
    # back, where this page was never read).
    local dir=${1:-} unit='' stop='' kind='' disp='' name='' rc=0 why='' inside=0
    if cl_undo_get "$dir" unit; then unit=$CL_OUT; fi
    if cl_undo_get "$dir" stop; then stop=$CL_OUT; fi
    if [ -n "$stop" ]; then read -r kind disp name <<<"$stop"; fi
    # the toolbox runs in a window of that very VNC desktop: stopping it would end the toolbox in the middle
    if cl_vnc_inside "$disp"; then inside=1; fi
    if cl_undo_get "$dir" ufw && [ -n "$CL_OUT" ]; then cl_ufw_close "$dir" || { rc=1; why=$CL_OUT; }; fi
    if [[ $unit =~ ^[A-Za-z0-9@:._-]+\.service$ ]] && cl_have systemctl; then
        # the unit's link is gone with the files, so it no longer starts with the computer; now end what it runs
        if [ "$inside" = 0 ] && { [ "$CL_DRYRUN" = 1 ] || cl_unit_active "$unit"; }; then cl_run systemctl stop "$unit"; fi
        cl_run systemctl daemon-reload
    fi
    if [ -n "$stop" ] && [[ $disp =~ ^[0-9]{1,2}$ ]] && [ -n "$name" ] && [ "$name" != 'root' ] && cl_vnc_person_env "$name" && [ "$V_UID" != 0 ]; then
        cl_vnc_read_listen; cl_vnc_find_mine
        V_UNIT_ACTIVE=''
        if [ "$V_MY_PORT" = "$((5900 + disp))" ] && [ "$V_MY_KIND" = "$kind" ]; then
            if [ "$inside" = 1 ]; then
                rc=1
                why="${why:+$why; }the VNC server of $name still runs: the toolbox is in a window of that VNC desktop and does not stop it from there (stop it with S on the page Remote desktop (VNC), started from the console of the VM or over SSH)"
            else
                cl_vnc_stop || { rc=1; why="${why:+$why; }the VNC server of $name could not be stopped: $V_WHY"; }
            fi
        elif [ "$CL_DRYRUN" = 1 ] && [ "$inside" = 0 ] && cl_vnc_wrapper "$kind"; then cl_vnc_as "$CL_OUT" -kill ":$disp"
        fi
    fi
    CL_OUT=$why
    return "$rc"
}

cl_undo_warn_vnc() {
    # What the person should know before a record of this page is put back -> CL_OUT
    local dir=${1:-} text='' kind disp name
    if cl_undo_get "$dir" stop && [ -n "$CL_OUT" ]; then
        read -r kind disp name <<<"$CL_OUT"
        if cl_vnc_inside "$disp"; then text='You are working in a window of the VNC desktop that the toolbox started, so it is not stopped from here: stop it afterwards from the console of the VM or over SSH. '
        else text='The VNC server that the toolbox started is stopped: everybody who is connected is cut off, the programs open in that VNC desktop are closed, and work in them that is not saved is lost. '; fi
    fi
    if cl_undo_get "$dir" ufw && [ -n "$CL_OUT" ]; then
        text+="Port $CL_OUT (VNC) is closed again in the firewall of this computer; its other rules stay. "
        cl_ufw_back_text "$dir"
        text+=$CL_OUT
    fi
    if cl_undo_get "$dir" unit && [ -n "$CL_OUT" ]; then text+='The VNC server no longer starts with the computer. '; fi
    CL_OUT="${text}Programs that were installed stay on the computer."
}

cl_job_vnc() {
    while :; do
        cl_busy 'Checking what VNC needs on this computer...'
        cl_vnc_read
        cl_vnc_page
        cl_page_show 'F force it on   S start/stop my server   P VNC password   W wait for a connection   U put back   R read again   Esc back' 'FSPWUR'
        case $CL_KEY in
            F) cl_vnc_force ;;
            S) cl_vnc_startstop ;;
            P) cl_vnc_password ;;
            W) cl_vnc_wait ;;
            U) cl_vnc_putback ;;
            R) ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 55-network.sh - Network: the adapters with their addresses, "set up an adapter" (a fixed
# address or automatic, DNS servers) and "rename the computer".
#
# A network change can cut the connection to the person who makes it. So every change here
# is guarded: the system itself puts the old settings back unless somebody says "keep it"
# in time - in this toolbox, or in a new one started after connecting to the new address.
#
# Changes are made the way Ubuntu Server does it: one settings file of the toolbox's own per
# adapter in /etc/netplan (90-cyberlab-<adapter>.yaml). The files of the system are left alone.
# ======================================================================================

N_IF=()
N_UP=()
N_MAC=()
N_ADDR=()
N_DYN=()
N_GW=()
N_DNS=()
N_DNS_ALL=''
N_DOMAIN=()
N_OURS=()
N_NAME=''
N_MANAGER='other'
N_SSH_LOCAL=''

cl_net_file() {
    # cl_net_file ADAPTER -> CL_OUT, the toolbox's own settings file for that adapter
    CL_OUT="/etc/netplan/90-cyberlab-$1.yaml"
}

cl_net_read() {
    # Reads the adapters and their settings. Changes nothing.
    local dev line addr path
    N_IF=(); N_UP=(); N_MAC=(); N_ADDR=(); N_DYN=(); N_GW=(); N_DNS=(); N_DOMAIN=(); N_OURS=()
    N_NAME=$(hostname 2>/dev/null) || N_NAME='?'
    N_MANAGER='other'
    if cl_unit_active NetworkManager; then N_MANAGER='nm'
    elif cl_have netplan && cl_unit_active systemd-networkd; then N_MANAGER='netplan'; fi
    for path in /sys/class/net/*; do
        dev=${path##*/}
        [ -e "$path/device" ] || continue
        [ "$dev" = 'lo' ] && continue
        N_IF+=("$dev")
        line=$(cat "$path/carrier" 2>/dev/null) || line=''
        if [ "$line" = '1' ]; then N_UP+=(1); else N_UP+=(0); fi
        N_MAC+=("$(cat "$path/address" 2>/dev/null)")
        addr=''
        line=$(LC_ALL=C ip -o -4 addr show dev "$dev" scope global 2>/dev/null)
        addr=$(printf '%s\n' "$line" | awk '$3 == "inet" {print $4}' | tr '\n' ' ')
        N_ADDR+=("${addr% }")
        if [[ $line == *' dynamic '* ]]; then N_DYN+=(1); else N_DYN+=(0); fi
        line=$(LC_ALL=C ip -4 route show default dev "$dev" 2>/dev/null | awk '$1 == "default" && $2 == "via" {print $3; exit}')
        N_GW+=("$line")
        line=''
        if cl_read -t 5 resolvectl dns "$dev"; then line=${CL_OUT#*): }; [ "$line" = "$CL_OUT" ] && line=''; fi
        cl_trim "$line"
        N_DNS+=("$CL_OUT")
        line=''
        if cl_read -t 5 resolvectl domain "$dev"; then line=${CL_OUT#*): }; [ "$line" = "$CL_OUT" ] && line=''; fi
        cl_trim "$line"
        N_DOMAIN+=("$CL_OUT")
        cl_net_file "$dev"
        if [ -f "$CL_OUT" ]; then N_OURS+=(1); else N_OURS+=(0); fi
    done
    # Without the DNS service of systemd (Kali, for example) there are no servers for a single adapter: one file has
    # them for all. 127.0.0.53 and .54 in it are that service itself, not a server.
    N_DNS_ALL=''
    line="${N_DNS[*]:-}"
    if [ -z "${line// /}" ] && [ -r /etc/resolv.conf ]; then
        N_DNS_ALL=$(awk '$1 == "nameserver" && $2 != "127.0.0.53" && $2 != "127.0.0.54" && $2 ~ /^[0-9A-Fa-f.:%a-z]+$/ {printf "%s%s", (n++ ? " " : ""), $2}' /etc/resolv.conf 2>/dev/null)
    fi
    # the addresses of this computer that SSH connections of right now come in on
    N_SSH_LOCAL=$(LC_ALL=C ss -H -tnp state established 2>/dev/null | grep '"sshd' | awk '{print $3}' | sed 's/:[0-9]*$//; s/^\[//; s/\]$//; s/^::ffff://' | sort -u | tr '\n' ' ')
    return 0
}

cl_net_summary() {
    # cl_net_summary INDEX -> CL_OUT, one line about an adapter for a pick list
    local i=$1 text
    text="${N_IF[i]}   "
    if [ -n "${N_ADDR[i]}" ]; then
        text+="${N_ADDR[i]}"
        if [ "${N_DYN[i]}" = 1 ]; then text+='   automatic'; else text+='   fixed'; fi
    elif [ "${N_UP[i]}" = 1 ]; then text+='no address'
    else text+='not connected'; fi
    CL_OUT=$text
}

cl_net_page() {
    local i any=0 way=0 text
    cl_page_begin 'Network'
    for i in "${!N_IF[@]}"; do
        [ -n "${N_ADDR[i]}" ] && any=1
        [ -n "${N_GW[i]}" ] && way=1
    done
    if [ "${#N_IF[@]}" -eq 0 ]; then cl_line FAIL 'This computer has no network adapter.'
    elif [ "$any" = 0 ] && [ "$N_MANAGER" != 'netplan' ]; then cl_line FAIL 'No adapter has an address, so this computer cannot talk to any other.'
    elif [ "$any" = 0 ]; then cl_line FAIL 'No adapter has an address, so this computer cannot talk to any other. A sets one up.'
    elif [ "$way" = 0 ]; then cl_line INFO 'This computer has an address but no gateway: it can talk to computers in its own network only. That is normal for a closed lab network.'
    else cl_line OK 'This computer has an address and a way out of its network (a gateway).'; fi
    cl_head 'Computer name'
    cl_kv 'Name' "$N_NAME"
    for i in "${!N_IF[@]}"; do
        cl_head "Adapter ${N_IF[i]}"
        if [ "${N_UP[i]}" = 1 ]; then cl_kv 'Connected' 'yes'
        else cl_kv 'Connected' 'no (no cable, or the adapter is not connected in the settings of the VM)'; fi
        if [ -n "${N_ADDR[i]}" ]; then
            if [ "${N_DYN[i]}" = 1 ]; then cl_kv 'Address' "${N_ADDR[i]}   automatic (given by the DHCP server of the network)"
            else cl_kv 'Address' "${N_ADDR[i]}   fixed"; fi
        elif [ "${N_UP[i]}" = 1 ] && [ "$N_MANAGER" != 'netplan' ]; then cl_kv 'Address' 'none. If it is set to automatic, no DHCP server answers on this network.'
        elif [ "${N_UP[i]}" = 1 ]; then cl_kv 'Address' 'none. If it is set to automatic, no DHCP server answers on this network: give it a fixed address with A.'
        else cl_kv 'Address' 'none'; fi
        cl_kv 'Gateway' "${N_GW[i]:-none}"
        if [ -n "${N_DNS[i]}" ] || [ -z "$N_DNS_ALL" ]; then cl_kv 'DNS servers' "${N_DNS[i]:-none}"
        else cl_kv 'DNS servers' "$N_DNS_ALL   (the same for all adapters)"; fi
        [ -n "${N_DOMAIN[i]}" ] && cl_kv 'Search domain' "${N_DOMAIN[i]}"
        cl_kv 'MAC address' "${N_MAC[i]}"
        if [ "${N_OURS[i]}" = 1 ]; then cl_net_file "${N_IF[i]}"; cl_kv 'Set up by' "the toolbox (its file: $CL_OUT)"; fi
    done
    cl_blank
    cl_line '' 'The address is written with the size of its network: /24 means 255.255.255.0, /16 means 255.255.0.0.'
    case $N_MANAGER in
        nm) cl_line INFO 'The network of this computer is run by NetworkManager. This version of the toolbox shows it, but changes network settings only on systems set up like Ubuntu Server (netplan). To change them here, use the tool of NetworkManager itself: type "sudo nmtui" (a menu), or the network symbol of the desktop.' ;;
        other) cl_line INFO 'This version of the toolbox shows the network here, but changes network settings only on systems set up like Ubuntu Server (netplan with systemd-networkd).' ;;
    esac
}

cl_net_can_change() {
    # 0 when this version can change network settings here; otherwise 1 and CL_OUT says why in plain words
    cl_need_family debian || return 1
    if [ "$N_MANAGER" != 'netplan' ]; then
        CL_OUT='This version of the toolbox changes network settings only on systems set up like Ubuntu Server (netplan with systemd-networkd). This computer is set up differently, so nothing was changed.'
        if [ "$N_MANAGER" = 'nm' ]; then CL_OUT+=' Its network is run by NetworkManager: type "sudo nmtui" for its own menu, or use the network symbol of the desktop.'; fi
        return 1
    fi
    if [ "$CL_DRYRUN" = 1 ]; then return 0; fi
    if ! cl_have systemd-run || [ -z "$CL_SELF" ] || [ ! -f "$CL_SELF" ]; then
        CL_OUT='A network change is only made with a safety net that puts the old settings back by itself. For that the toolbox must be started from a file (sudo bash cyberlab-toolbox.sh, or sudo cyberlab). Nothing was changed.'
        return 1
    fi
    return 0
}

cl_net_is_dns_list() {
    # 0 when TEXT is empty, the word none, or one or more IPv4 addresses separated by spaces or commas
    local word text=${1//,/ }
    [ "${text,,}" = 'none' ] && return 0
    for word in $text; do cl_is_ipv4 "$word" || return 1; done
    return 0
}

cl_net_is_gateway() {
    # 0 when TEXT is empty, the word none, or an IPv4 address
    [ -z "${1:-}" ] || [ "${1,,}" = 'none' ] || cl_is_ipv4 "$1"
}

cl_net_is_domain() {
    [ -z "${1:-}" ] || [ "${1,,}" = 'none' ] || cl_is_hostname "$1"
}

cl_net_none() {
    # The typed word "none" means: leave it empty (an empty answer takes the value that is offered).
    [ "${CL_ANSWER,,}" = 'none' ] && CL_ANSWER=''
    return 0
}

cl_net_is_shortname() {
    # 0 when TEXT can be a computer name: 1 to 63 letters, digits or hyphens, not starting or ending with a hyphen
    [[ ${1:-} =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]]
}

cl_net_system_file() {
    # cl_net_system_file ADAPTER -> CL_OUT, the settings file of the SYSTEM (not the toolbox's) that sets this adapter
    # up, as systemd-networkd would choose it: the first file in name order whose [Match] fits. '' when there is none.
    local dev=$1 mac file name line key value fits pattern seen
    local -a files=()
    CL_OUT=''
    mac=$(cat "/sys/class/net/$dev/address" 2>/dev/null)
    while IFS= read -r line; do files+=("$line"); done < <(
        for file in /etc/systemd/network/*.network /run/systemd/network/*.network /usr/lib/systemd/network/*.network; do
            [ -r "$file" ] && printf '%s\t%s\n' "${file##*/}" "$file"
        done | sort -u -t "$(printf '\t')" -k1,1 | cut -f2)
    for file in ${files[@]+"${files[@]}"}; do
        name=${file##*/}
        [[ $name == 10-netplan-0cl-* ]] && continue
        fits=1
        seen=0
        while IFS='=' read -r key value; do
            case $key in
                Name)
                    seen=1
                    fits=0
                    for pattern in $value; do
                        # shellcheck disable=SC2053
                        [[ $dev == $pattern ]] && fits=1
                    done
                    [ "$fits" = 0 ] && break
                    ;;
                MACAddress | PermanentMACAddress)
                    seen=1
                    [[ " ${value,,} " == *" ${mac,,} "* ]] || { fits=0; break; }
                    ;;
            esac
        done < <(sed -n '/^\[Match\]/,/^\[/p' "$file" 2>/dev/null)
        if [ "$fits" = 1 ] && [ "$seen" = 1 ]; then CL_OUT=$file; return 0; fi
    done
    return 1
}

cl_net_client_id() {
    # cl_net_client_id ADAPTER -> 0 when the system's own settings ask for the automatic address with the MAC address
    # as the adapter's name (then the toolbox's file must do the same, or the DHCP server gives another address)
    cl_net_system_file "$1" || return 1
    grep -qi '^ClientIdentifier=mac' "$CL_OUT" 2>/dev/null
}

cl_net_yaml() {
    # cl_net_yaml ADAPTER MODE ADDRESS GATEWAY DNS SEARCH MACID -> CL_OUT, the text of the toolbox's settings file.
    # MODE fixed | auto. The entry is named so that it comes before every entry of the system for the same adapter:
    # the first entry that fits an adapter is the one that counts.
    local dev=$1 mode=$2 addr=$3 gw=$4 dns=${5//,/ } search=$6 macid=${7:-0} word list=''
    local text="# Written by the CyberLAB toolbox for the adapter $dev.
# Change it in the toolbox (Network), or take it away with Toolbox > Put it back.
network:
  version: 2
  ethernets:
    0cl-$dev:
      match:
        name: \"$dev\""
    if [ "$mode" = 'fixed' ]; then
        text+="
      dhcp4: false
      dhcp6: false
      addresses:
        - \"$addr\""
        if [ -n "$gw" ]; then
            text+="
      routes:
        - to: \"default\"
          via: \"$gw\""
        fi
    else
        text+="
      dhcp4: true"
        [ "$macid" = 1 ] && text+="
      dhcp-identifier: \"mac\""
        if [ -n "${dns// /}" ]; then
            text+="
      dhcp4-overrides:
        use-dns: false
        use-domains: false"
        fi
    fi
    if [ -n "${dns// /}" ] || [ -n "$search" ]; then
        text+="
      nameservers:"
        if [ -n "${dns// /}" ]; then
            for word in $dns; do list+="\"$word\", "; done
            text+="
        addresses: [${list%, }]"
        fi
        [ -n "$search" ] && text+="
        search: [\"$search\"]"
    fi
    CL_OUT=$text
}

cl_undo_after_net() {
    # After the toolbox's network file is back (or gone again): load the settings.
    cl_run -t 60 netplan generate || { CL_OUT='the network settings that were put back could not be read by the system'; return 1; }
    cl_run -t 90 netplan apply || { CL_OUT='the network settings that were put back could not be loaded'; return 1; }
    return 0
}

cl_undo_warn_net() {
    CL_OUT='The adapter gets its earlier settings again at once. If you are connected through this adapter and its address changes, the connection ends and you must connect to the earlier address.'
}

cl_net_apply() {
    # cl_net_apply ADAPTER WHAT_TEXT NEW_FILE_TEXT SECONDS REMOTE NEWADDR - the guarded change. NEW_FILE_TEXT empty
    # = take the toolbox's file away. REMOTE 1 = the person is connected through this adapter.
    local dev=$1 what=$2 text=$3 seconds=$4 remote=$5 newaddr=$6 file dir rc
    cl_net_file "$dev"
    file=$CL_OUT
    cl_undo_begin net "$what" || { cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 1; }
    dir=$CL_UNDO_DIR
    cl_undo_save "$file" || { cl_undo_drop; cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 1; }
    cl_undo_note adapter "$dev"
    cl_undo_end
    if ! cl_guard_start "$dir" "$seconds"; then
        cl_note FAIL 'Not changed' 'The safety net (the timer that puts the old settings back) could not be set, so nothing was changed.'
        return 1
    fi
    cl_busy 'Changing the network settings...'
    if [ -n "$text" ]; then
        if ! cl_write_file "$file" 0600 "$text"; then
            cl_guard_stop "$dir"
            cl_note FAIL 'Not changed' "The file $file could not be written."
            return 1
        fi
    else
        cl_run rm -f -- "$file"
    fi
    if ! cl_run -t 60 netplan generate; then
        rc=$CL_OUT
        cl_guard_stop "$dir"
        cl_put_back "$dir"
        cl_note FAIL 'Not changed' 'The system did not accept the new settings, so the toolbox took them away again. What it said:' "$rc"
        return 1
    fi
    cl_run -t 90 netplan apply
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    sleep 3
    if [ "$remote" = 1 ] && [ -n "$newaddr" ]; then
        cl_confirm_timed "$seconds" 'The new network settings are active. Keep them?' "If you can still read this, answer Y. If your connection has ended: connect to $newaddr, start the toolbox again and answer its question there." "Without a yes the old settings come back by themselves."
    else
        cl_confirm_timed "$seconds" 'The new network settings are active. Keep them?' 'Without a yes the old settings come back by themselves.'
    fi
    rc=$?
    case $rc in
        0)
            cl_guard_stop "$dir"
            if [ $? -eq 2 ]; then cl_note WARN 'Too late' 'The time was over a moment before your answer: the old settings are back. Do it once more if you want the change.'; return 1; fi
            cl_note OK 'Kept' "$what" 'To take it away again later: Toolbox > Put it back.'
            return 0
            ;;
        1)
            cl_guard_stop "$dir"
            cl_busy 'Putting the old settings back...'
            if cl_put_back "$dir"; then cl_note OK 'Taken back' 'The old network settings are in use again.'
            else cl_note FAIL 'Not everything is back' "$CL_OUT"; fi
            return 1
            ;;
        *)
            cl_busy 'No answer: the system is putting the old settings back...'
            if cl_guard_wait "$dir" 60; then cl_note INFO 'Taken back' 'Nobody answered in time, so the old network settings are in use again.'
            else cl_note WARN 'Check the network' 'Nobody answered in time. The old settings should be back by now, but the toolbox could not see that happen. Look at the Network page.'; fi
            return 1
            ;;
    esac
}

cl_net_adapter() {
    # "Set up an adapter": asks everything, shows the plan, then makes the guarded change.
    local i dev mode addr='' gw='' dns='' search='' other='' text what seconds remote=0 word macid=0 newaddr='' own
    local -a items=() plan=()
    cl_net_can_change || { cl_note INFO 'Not changed' "$CL_OUT"; return 0; }
    if [ "${#N_IF[@]}" -eq 0 ]; then cl_note INFO 'No adapter' 'This computer has no network adapter to set up.'; return 0; fi
    i=0
    if [ "${#N_IF[@]}" -gt 1 ]; then
        for i in "${!N_IF[@]}"; do cl_net_summary "$i"; items+=("$CL_OUT"); done
        cl_pick 'Which adapter?' "${items[@]}" || return 0
        i=$CL_PICK
    fi
    dev=${N_IF[i]}
    items=('Fixed address: you type the address' 'Automatic: the DHCP server of the network gives the address')
    [ "${N_OURS[i]}" = 1 ] && items+=("Take the toolbox's settings for $dev away again")
    cl_pick "Adapter $dev - how should it get its address?" "${items[@]}" || return 0
    case $CL_PICK in
        0) mode='fixed' ;;
        1) mode='auto' ;;
        *) mode='remove' ;;
    esac
    for word in ${N_ADDR[i]}; do
        for own in $N_SSH_LOCAL; do [ "${word%/*}" = "$own" ] && remote=1; done
    done
    for word in "${!N_IF[@]}"; do
        if [ "$word" != "$i" ] && [ -n "${N_GW[word]}" ]; then other="${N_IF[word]} (${N_GW[word]})"; fi
    done
    if [ "$mode" = 'fixed' ]; then
        cl_ask "Address of $dev with the size of its network, like 10.0.0.11/24" "${N_ADDR[i]%% *}" cl_is_cidr 'Type an address with a slash and the size of the network, like 10.0.0.11/24 (/24 = 255.255.255.0, /16 = 255.255.0.0).' || return 0
        addr=$CL_ANSWER
        newaddr=${addr%/*}
        gw=${N_GW[i]}
        if [ -n "$gw" ] && ! cl_same_subnet "$addr" "$gw"; then gw=''; fi
        text="Gateway (the way out of this network). Type none when there is none"
        if [ -n "$other" ] && [ -z "$gw" ]; then text+=": the adapter $other already has one"; fi
        while :; do
            cl_ask "$text" "$gw" cl_net_is_gateway 'Type an address like 10.0.0.1, or the word none.' || return 0
            cl_net_none
            gw=$CL_ANSWER
            [ -z "$gw" ] && break
            if [ "$gw" = "$newaddr" ]; then cl_note WARN 'Not a gateway' 'The gateway cannot be the address of this computer itself.'
            elif ! cl_same_subnet "$addr" "$gw"; then cl_note WARN 'Not in this network' "The gateway $gw is not inside the network of $addr. A gateway must be in the same network as the address."
            else break; fi
            [ "$CL_TESTMODE" = 1 ] && return 0
            gw=''
        done
        cl_ask 'DNS servers (they turn names into addresses). One or more addresses, separated by spaces. Type none for no DNS servers on this adapter' "${N_DNS[i]}" cl_net_is_dns_list 'Type addresses like 10.0.0.40, separated by spaces, or the word none.' || return 0
        cl_net_none
        dns=${CL_ANSWER//,/ }
    elif [ "$mode" = 'auto' ]; then
        cl_ask 'DNS servers of your own instead of the ones the network gives (for example the domain controller of the lab). Empty = use the ones the network gives' '' cl_net_is_dns_list 'Type addresses like 10.0.0.40, separated by spaces, or nothing.' || return 0
        cl_net_none
        dns=${CL_ANSWER//,/ }
        cl_net_client_id "$dev" && macid=1
    fi
    if [ "$mode" != 'remove' ] && [ -n "${dns// /}" ]; then
        search=${N_DOMAIN[i]}
        [ "$search" = 'localdomain' ] && search=''
        search=${search%% *}
        cl_ask 'Search domain (the domain that is added to short names, like lab.example.com). Type none for no search domain' "$search" cl_net_is_domain 'Type a domain name like lab.example.com, or the word none.' || return 0
        cl_net_none
        search=$CL_ANSWER
    fi
    # somebody else at that address already?
    if [ "$mode" = 'fixed' ] && [[ " ${N_ADDR[i]} " != *" $addr "* ]] && [ "${N_UP[i]}" = 1 ]; then
        own=0
        for word in "${N_ADDR[@]}"; do [[ " $word " == *" $newaddr/"* ]] && own=1; done
        if [ "$own" = 0 ]; then
            cl_busy "Looking whether $newaddr is free..."
            if LC_ALL=C timeout 4 ping -c 1 -W 1 "$newaddr" >/dev/null 2>&1; then
                cl_confirm "Another computer already answers at $newaddr. Use this address anyway?" 'Two computers with the same address disturb each other. Better: N, and choose a free address.' || return 0
            fi
        fi
    fi
    case $mode in
        fixed)
            what="Network: $dev set to the fixed address $addr"
            plan+=("- $dev gets the fixed address $addr")
            if [ -n "$gw" ]; then plan+=("- gateway: $gw"); else plan+=('- no gateway on this adapter'); fi
            if [ -n "$gw" ] && [ -n "$other" ]; then plan+=("  (the adapter $other has a gateway too; this computer then has two ways out and uses the fixed one first)"); fi
            if [ -n "${dns// /}" ]; then plan+=("- DNS servers: $dns${search:+, search domain $search}"); else plan+=('- no DNS servers on this adapter'); fi
            cl_net_yaml "$dev" fixed "$addr" "$gw" "$dns" "$search" 0
            text=$CL_OUT
            ;;
        auto)
            newaddr=''
            if [ -n "${dns// /}" ]; then
                what="Network: $dev set to automatic address with the DNS servers $dns"
                plan+=("- $dev gets its address from the DHCP server of the network" "- but it asks these DNS servers instead of the ones the network gives: $dns${search:+, search domain $search}")
                cl_net_yaml "$dev" auto '' '' "$dns" "$search" "$macid"
                text=$CL_OUT
            elif cl_net_system_file "$dev"; then
                # the system itself has settings for this adapter: taking the toolbox's file away is all it needs
                if [ "${N_OURS[i]}" != 1 ]; then
                    cl_note INFO 'Nothing to change' "The toolbox has no settings of its own for $dev: the adapter is set up by the system's own settings. If it has no address, no DHCP server answers on its network: give it a fixed address."
                    return 0
                fi
                what="Network: $dev set back to the system's own settings (automatic address)"
                plan+=("- the toolbox's own settings for $dev are taken away" "- $dev is then set up by the system's own settings again, as it was before the toolbox")
                text=''
            else
                what="Network: $dev set to automatic address"
                plan+=("- $dev gets its address, gateway and DNS servers from the DHCP server of the network")
                cl_net_yaml "$dev" auto '' '' '' '' "$macid"
                text=$CL_OUT
            fi
            ;;
        *)
            newaddr=''
            what="Network: the toolbox's settings for $dev taken away"
            plan+=("- the toolbox's own settings file for $dev is taken away" '- the adapter is then set up the way the system itself has it (as it was before the toolbox)')
            text=''
            ;;
    esac
    seconds=${CL_GUARD_SECONDS:-60}
    if [ "$remote" = 1 ]; then
        [ -z "${CL_GUARD_SECONDS:-}" ] && seconds=120
        plan+=('' "You are connected to this computer THROUGH this adapter. If its address changes, your connection ends.")
        if [ -n "$newaddr" ]; then plan+=("Then connect to $newaddr within $seconds seconds and start the toolbox again: it asks whether to keep the change.")
        else plan+=("Then connect to its new address within $seconds seconds and start the toolbox again: it asks whether to keep the change."); fi
    fi
    plan+=('' "Safety net: without a yes within $seconds seconds after the change, the old settings come back by themselves.")
    cl_confirm 'Change the network settings now?' "$(printf '%s\n' "${plan[@]}")" || return 0
    cl_net_apply "$dev" "$what" "$text" "$seconds" "$remote" "$newaddr"
    return 0
}

cl_undo_after_hostname() {
    # After /etc/hostname and /etc/hosts are back: tell the running system its old name.
    local old
    old=$(head -n 1 /etc/hostname 2>/dev/null)
    [ -n "$old" ] || { CL_OUT='the old name could not be read'; return 1; }
    cl_run hostnamectl set-hostname "$old" || { CL_OUT="the name could not be set back to $old"; return 1; }
    return 0
}

cl_net_hosts_text() {
    # cl_net_hosts_text OLD NEW -> CL_OUT, the text of /etc/hosts with the computer's own line (127.0.1.1) naming
    # NEW. A file without such a line gets one after the first line.
    local old=$1 new=$2 line out='' done=0 first=1 lower=${1,,} word rest
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ $line =~ ^127\.0\.1\.1[[:space:]] ]] && [ "$done" = 0 ]; then
            rest=''
            for word in ${line#127.0.1.1}; do
                if [ "${word,,}" = "$lower" ]; then word=$new
                elif [[ ${word,,} == "$lower".* ]]; then word="$new.${word#*.}"; fi
                rest+=" $word"
            done
            [[ " $rest " == *" $new "* ]] || rest+=" $new"
            line="127.0.1.1$rest"
            done=1
        fi
        if [ "$first" = 1 ]; then out=$line; first=0; else out+=$'\n'"$line"; fi
    done </etc/hosts
    if [ "$done" = 0 ]; then
        if [[ $out == *$'\n'* ]]; then out="${out%%$'\n'*}"$'\n'"127.0.1.1 $new"$'\n'"${out#*$'\n'}"
        elif [ -n "$out" ]; then out+=$'\n'"127.0.1.1 $new"
        else out="127.0.1.1 $new"; fi
    fi
    CL_OUT=$out
}

cl_net_rename() {
    # "Rename the computer"
    local old=$N_NAME new text joined=0 cloud=0
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have hostnamectl || { cl_note INFO 'Not changed' 'This computer has no hostnamectl, the tool this version uses to rename a computer. Nothing was changed.'; return 0; }
    cl_ask "New name of this computer (now: $old). Letters, digits and hyphens, at most 63" '' cl_net_is_shortname 'A name has 1 to 63 letters, digits or hyphens, and does not start or end with a hyphen. No dots, no spaces.' || return 0
    new=$CL_ANSWER
    if [ "$new" = "$old" ]; then cl_note INFO 'Not changed' "This computer is already called $old."; return 0; fi
    if cl_have realm && [ -n "$(LC_ALL=C timeout 5 realm list 2>/dev/null)" ]; then joined=1; fi
    if [ -f /etc/cloud/cloud.cfg ] && [ ! -f /etc/cloud/cloud-init.disabled ] && cl_unit_enabled cloud-init.service && ! grep -Eqs '^[[:space:]]*preserve_hostname:[[:space:]]*true' /etc/cloud/cloud.cfg /etc/cloud/cloud.cfg.d/*.cfg; then cloud=1; fi
    text="The name is changed at once. Programs that are running keep showing the old name until they are started again; your prompt shows the new name at the next sign-in. Other computers find this one under the new name only when the DNS server of the network knows it."
    if [ "$joined" = 1 ]; then
        cl_confirm "Rename this computer from $old to $new?" "$text" 'Careful: this computer is a member of a domain. The domain keeps knowing it under the OLD name, and sign-in with domain accounts can stop working. Better leave the domain first, rename, and join again.' || return 0
    else
        cl_confirm "Rename this computer from $old to $new?" "$text" || return 0
    fi
    cl_undo_begin hostname "Computer renamed from $old to $new" || { cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; }
    if [ "$cloud" = 1 ]; then cl_undo_save /etc/hostname /etc/hosts /etc/cloud/cloud.cfg.d/99-cyberlab-hostname.cfg
    else cl_undo_save /etc/hostname /etc/hosts; fi
    cl_undo_note oldname "$old"
    cl_undo_end
    cl_busy 'Renaming...'
    if ! cl_run hostnamectl set-hostname "$new"; then cl_note FAIL 'Not renamed' "$CL_OUT"; return 0; fi
    if [ -r /etc/hosts ]; then
        cl_net_hosts_text "$old" "$new"
        cl_write_file /etc/hosts 0644 "$CL_OUT"
    fi
    if [ "$cloud" = 1 ]; then
        cl_write_file /etc/cloud/cloud.cfg.d/99-cyberlab-hostname.cfg 0644 "# Written by the CyberLAB toolbox: keep the computer name that was set by hand.
preserve_hostname: true"
    fi
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    text=$(hostname 2>/dev/null)
    if [ "$text" = "$new" ]; then cl_note OK 'Renamed' "This computer is now called $new." 'To take it back: Toolbox > Put it back.'
    else cl_note FAIL 'Not renamed' "The system still says its name is $text."; fi
    return 0
}

cl_job_network() {
    while :; do
        cl_busy 'Reading the network settings...'
        cl_net_read
        cl_net_page
        cl_page_show 'A set up an adapter   H rename the computer   Esc back' 'AH'
        case $CL_KEY in
            A) cl_net_adapter ;;
            H) cl_net_rename ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 58-domain.sh - Windows domain (Active Directory): is this computer a member, what a join
# needs, join, leave, who of the domain may sign in here, administrator rights for a group
# of the domain, look up an account.
#
# Done the way Ubuntu documents it: realmd joins, sssd does the sign-ins. The password of the
# domain account that joins is typed unseen and handed over on standard input only.
# ======================================================================================

J_DOMAIN=''
J_POLICY=''
J_PERMITTED=''
J_GUESS=''
J_DC=''
J_OFFSET=''
J_PKGS=(realmd sssd-ad sssd-tools adcli libnss-sss libpam-sss)
J_MISSING=()
J_SUDO_FILE='/etc/sudoers.d/cyberlab-domain-admins'
J_DCNAME=''
J_DCGOOD=''
J_DCBAD=''
J_PINNED=0

cl_sntp_offset() {
    # cl_sntp_offset HOST -> CL_OUT, how many seconds that computer's clock is ahead of this one (negative: behind).
    # 1 when it does not answer as a time server.
    local hex secs now
    CL_OUT=''
    hex=$(timeout 4 bash -c 'exec 9<>"/dev/udp/$1/123" || exit 1
        printf "\x1b\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0" >&9
        head -c 48 <&9 | od -An -tx1 | tr -d " \n"' _ "$1" 2>/dev/null)
    [ "${#hex}" -ge 96 ] || return 1
    [[ ${hex:80:8} =~ ^[0-9a-f]{8}$ ]] || return 1
    secs=$((16#${hex:80:8} - 2208988800))
    [ "$secs" -gt 0 ] || return 1
    printf -v now '%(%s)T' -1
    CL_OUT=$((secs - now))
    return 0
}

cl_domain_is_name() {
    # 0 when TEXT looks like the name of a domain: a host name with at least one dot
    cl_is_hostname "${1:-}" && [[ $1 == *.* ]]
}

cl_domain_is_account() {
    # 0 when TEXT can be a Windows account name (no domain part): 1 to 64 of letters digits . _ - $ and space
    [[ ${1:-} =~ ^[A-Za-z0-9._$-][A-Za-z0-9._\ $-]{0,63}$ ]]
}

cl_domain_read() {
    # Reads whether this computer is a member, and what a join would need. Changes nothing.
    local line key value pkg addr
    J_DOMAIN=''; J_POLICY=''; J_PERMITTED=''; J_GUESS=''; J_DC=''; J_OFFSET=''; J_MISSING=()
    if cl_have realm && cl_read -t 15 realm list; then
        while IFS= read -r line; do
            case $line in
                [![:space:]]*) [ -z "$J_DOMAIN" ] && J_DOMAIN=$line ;;
                *'login-policy:'*) cl_trim "${line#*:}"; J_POLICY=$CL_OUT ;;
                *'permitted-logins:'*) cl_trim "${line#*:}"; [ -n "$CL_OUT" ] && J_PERMITTED+="people: $CL_OUT  " ;;
                *'permitted-groups:'*) cl_trim "${line#*:}"; [ -n "$CL_OUT" ] && J_PERMITTED+="groups: $CL_OUT" ;;
            esac
        done <<<"$CL_OUT"
    fi
    for pkg in "${J_PKGS[@]}"; do
        if [ "$CL_FAMILY" = 'debian' ]; then cl_pkg_installed "$pkg" || J_MISSING+=("$pkg"); fi
    done
    # the domain this network points at: the search domain of the DNS settings
    if cl_read -t 5 resolvectl domain; then
        while IFS= read -r line; do
            value=${line#*): }
            [ "$value" = "$line" ] && continue
            value=${value%% *}
            value=${value#\~}
            if cl_domain_is_name "$value" && [ "$value" != 'localdomain' ]; then J_GUESS=$value; break; fi
        done <<<"$CL_OUT"
    fi
    key=${J_DOMAIN:-$J_GUESS}
    J_DCNAME=''; J_DCGOOD=''; J_DCBAD=''; J_PINNED=0
    if [ -n "$key" ]; then
        # the name of a domain leads to its domain controllers; take the first address that answers
        for addr in $(LC_ALL=C timeout 6 getent ahostsv4 "$key" 2>/dev/null | awk '{print $1}' | sort -u | head -n 8); do
            if cl_tcp_open "$addr" 389 2; then
                J_DC=$addr
                if cl_sntp_offset "$addr"; then J_OFFSET=$CL_OUT; fi
                break
            fi
        done
        cl_domain_controllers "$key"
    fi
    return 0
}

cl_domain_controllers() {
    # cl_domain_controllers DOMAIN - the domain controllers that DNS names for the domain, and which of their
    # addresses this computer can reach -> J_DCNAME (the first one with an address that does not answer, else the
    # first), J_DCGOOD / J_DCBAD (its addresses that answer / do not answer on port 389), J_PINNED (1 when the
    # hosts file already fixes its address)
    local domain=$1 name addr names='' good bad
    J_DCNAME=''; J_DCGOOD=''; J_DCBAD=''; J_PINNED=0
    cl_have resolvectl || return 1
    names=$(LC_ALL=C timeout 8 resolvectl query -t SRV "_ldap._tcp.dc._msdcs.$domain" 2>/dev/null | awk '$3 == "SRV" {print $7}' | sort -u | head -n 6)
    [ -n "$names" ] || return 1
    for name in $names; do
        name=${name%.}
        cl_is_hostname "$name" || continue
        good=''; bad=''
        for addr in $(LC_ALL=C timeout 6 getent ahostsv4 "$name" 2>/dev/null | awk '{print $1}' | sort -u | head -n 8); do
            cl_is_ipv4 "$addr" || continue
            if cl_tcp_open "$addr" 389 2; then good+="$addr "; else bad+="$addr "; fi
        done
        if [ -z "$J_DCNAME" ] || { [ -n "$bad" ] && [ -z "$J_DCBAD" ]; }; then
            J_DCNAME=$name; J_DCGOOD=${good% }; J_DCBAD=${bad% }
        fi
    done
    if [ -n "$J_DCNAME" ] && grep -Eiqs "^[0-9.]+[[:space:]]+([^#]*[[:space:]])?${J_DCNAME//./\\.}([[:space:]]|\$)" /etc/hosts; then J_PINNED=1; fi
    return 0
}

cl_domain_pin() {
    # The domain controller has an address in DNS that this computer cannot reach: make this computer always use the
    # one that answers (a line in /etc/hosts). Asks first.
    local addr=${J_DCGOOD%% *} short=${J_DCNAME%%.*}
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$J_DCNAME" ] || [ -z "$J_DCBAD" ] || [ -z "$addr" ] || [ "$J_PINNED" = 1 ]; then
        cl_note INFO 'Nothing to fix' 'Every address of the domain controller that DNS gives can be reached from this computer (or its address is fixed here already).'
        return 0
    fi
    cl_confirm "Always use $addr for the domain controller $J_DCNAME?" "DNS gives this computer more than one address for it, and $J_DCBAD cannot be reached from here (the domain controller is in a second network that this computer is not in). Whenever the service for domain sign-ins picks that address, it finds no domain controller, and sign-in with domain accounts fails until it tries the other one." "Yes writes one line into the file /etc/hosts, so that this computer uses $addr for it. If the domain controller gets a new address later, take the line away again: Toolbox > Put it back." || return 0
    if ! cl_undo_begin dcpin "Domain: this computer always uses $addr for the domain controller $J_DCNAME" || ! cl_undo_save /etc/hosts; then
        cl_undo_drop
        cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'
        return 0
    fi
    cl_undo_end
    if ! cl_write_file /etc/hosts 0644 "$(cat /etc/hosts 2>/dev/null)
$addr $J_DCNAME $short"; then cl_note FAIL 'Not changed' 'The file /etc/hosts could not be written.'; return 0; fi
    if cl_unit_active sssd || cl_unit_enabled sssd; then cl_busy 'Starting the sign-in service again...'; cl_run systemctl restart sssd; fi
    [ "$CL_DRYRUN" = 1 ] && { cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; }
    cl_note OK 'Done' "This computer now uses $addr for $J_DCNAME." 'Look-ups of domain accounts should answer within half a minute: T tries one.'
    return 0
}

cl_domain_time_text() {
    # cl_domain_time_text SECONDS -> CL_OUT like 'the same', '12 seconds', '7 minutes'
    local n=${1#-}
    if [ "$n" -lt 2 ]; then CL_OUT='the same to the second'
    elif [ "$n" -lt 120 ]; then CL_OUT="$n seconds apart"
    else CL_OUT="$((n / 60)) minutes apart"; fi
}

cl_domain_page() {
    local name len
    cl_page_begin 'Windows domain (Active Directory)'
    name=$(hostname 2>/dev/null)
    name=${name%%.*}
    len=${#name}
    if [ -n "$J_DOMAIN" ]; then
        cl_line OK "This computer is a member of the domain $J_DOMAIN."
        cl_head 'Sign-in with domain accounts'
        cl_line '' "People of the domain sign in here with their name and the domain, like this:  name@$J_DOMAIN"
        case $J_POLICY in
            allow-realm-logins) cl_line INFO 'Who may sign in: every account of the domain. P changes that.' ;;
            allow-permitted-logins)
                if [ -n "$J_PERMITTED" ]; then cl_line INFO "Who may sign in: only these - $J_PERMITTED. P changes that."
                else cl_line WARN 'Who may sign in: nobody of the domain at the moment. P changes that.'; fi
                ;;
            deny-any-login) cl_line INFO 'Who may sign in: nobody of the domain, only the local accounts of this computer. P changes that.' ;;
            *) cl_line '??' "Who may sign in: the toolbox could not read that (${J_POLICY:-no answer}). P sets it." ;;
        esac
        if cl_unit_active sssd; then cl_line OK 'The service that asks the domain (sssd) is running.'
        else cl_line FAIL 'The service that asks the domain (sssd) is not running, so no domain account can sign in. A restart of the computer usually brings it back; the log has the reason (journalctl -u sssd).'; fi
        if grep -qs 'pam_mkhomedir' /etc/pam.d/common-session; then cl_line OK 'A home folder is made for a domain account at its first sign-in.'
        else cl_line WARN 'No home folder is made for a domain account at its first sign-in. Leaving and joining again with the toolbox sets that up.'; fi
        if [ -f "$J_SUDO_FILE" ]; then cl_line INFO "A group of the domain has administrator rights here (sudo): $(sed -n 's/^%\(.*\) ALL=(.*/\1/p' "$J_SUDO_FILE" | head -n 1 | tr -d '\\')"; fi
        # over SSH a domain account signs in with its password: say whether that is switched on
        name=''
        if [ "$(id -u 2>/dev/null)" = 0 ] && cl_have sshd; then name=$(LC_ALL=C timeout 8 sshd -T 2>/dev/null | awk 'tolower($1) == "passwordauthentication" {print tolower($2); exit}'); fi
        case $name in
            yes) cl_line OK 'Sign-in with a password over SSH is on, so domain accounts can sign in over SSH.' ;;
            no) cl_line INFO 'Sign-in with a password over SSH is off, so domain accounts cannot sign in over SSH yet. Switch it on: Remote sign-in (SSH) > P.' ;;
            *) cl_line '' 'Over SSH a domain account signs in with its password, so sign-in with a password must be on: Remote sign-in (SSH) > P.' ;;
        esac
    else
        cl_line INFO 'This computer is not a member of a domain. J joins one.'
        cl_head 'What a join needs'
        if [ -n "$J_GUESS" ]; then
            if [ -n "$J_DC" ]; then cl_line OK "The DNS settings of this computer point at the domain $J_GUESS, and a domain controller answers ($J_DC)."
            else cl_line WARN "The DNS settings name the domain $J_GUESS, but no domain controller could be reached under that name. The DNS server of this computer must be a DNS server of the domain (usually the domain controller): Network > A."; fi
        else
            cl_line INFO 'The DNS settings of this computer name no domain. For a join its DNS server must be a DNS server of the domain (usually the domain controller): Network > A, and give the domain as the search domain.'
        fi
    fi
    if [ -n "$J_DCBAD" ] && [ -n "$J_DCGOOD" ] && [ "$J_PINNED" != 1 ]; then
        cl_line WARN "DNS gives more than one address for the domain controller $J_DCNAME, and this computer cannot reach $J_DCBAD (it can reach $J_DCGOOD). Sign-in with domain accounts can fail because of that. F makes this computer always use the address that answers."
    elif [ -n "$J_DCBAD" ] && [ -z "$J_DCGOOD" ]; then
        cl_line FAIL "This computer cannot reach the domain controller $J_DCNAME at any of its addresses ($J_DCBAD). See Connection test."
    fi
    if [ -n "$J_OFFSET" ]; then
        cl_domain_time_text "$J_OFFSET"
        if [ "${J_OFFSET#-}" -gt 300 ]; then cl_line FAIL "The clock of this computer and the clock of the domain controller are $CL_OUT. Over five minutes, sign-in to the domain fails. Set the time: Time and time zone."
        elif [ "${J_OFFSET#-}" -gt 120 ]; then cl_line WARN "The clock of this computer and the clock of the domain controller are $CL_OUT. Over five minutes, sign-in to the domain fails. See Time and time zone."
        else cl_line OK "The clock of this computer and the clock of the domain controller are $CL_OUT."; fi
    elif [ -n "$J_DC" ]; then
        cl_line '??' 'The domain controller did not answer as a time server, so the clocks could not be compared. They must not differ by more than five minutes.'
    fi
    if [ -z "$J_DOMAIN" ]; then
        if [ "$len" -gt 15 ]; then cl_line FAIL "The name of this computer ($name) has $len characters. A member of a Windows domain can have 15 at most: Network > H renames it."
        else cl_line OK "The name of this computer ($name) fits a Windows domain (15 characters at most)."; fi
        if [ "$CL_FAMILY" = 'debian' ]; then
            if [ "${#J_MISSING[@]}" -eq 0 ]; then cl_line OK 'The programs for a join are installed.'
            else cl_line INFO "The programs for a join are not installed yet (${J_MISSING[*]}). J installs them after asking; that needs a way to the package servers."; fi
        fi
    fi
}

cl_domain_fail_text() {
    # cl_domain_fail_text OUTPUT -> CL_OUT, what went wrong with a join or leave, in plain words
    local out=$1 last
    last=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1)
    cl_clean "$last"
    last=$CL_OUT
    case $out in
        *'Preauthentication failed'* | *"Couldn't authenticate"* | *'Password incorrect'* | *'Invalid credentials'* | *'KDC_ERR_PREAUTH_FAILED'*)
            CL_OUT='The domain did not accept the account or its password. Check the name (without the domain in front) and the password.' ;;
        *'Client not found in Kerberos database'* | *'KDC_ERR_C_PRINCIPAL_UNKNOWN'* | *'not found in Kerberos'*)
            CL_OUT='The domain does not know an account of that name.' ;;
        *'credentials have been revoked'*)
            CL_OUT='That account is locked or switched off in the domain.' ;;
        *'Password has expired'*)
            CL_OUT='The password of that account has run out. Change it on a Windows computer of the domain first.' ;;
        *'Clock skew too great'*)
            CL_OUT='The clock of this computer and the clock of the domain controller differ by more than five minutes. Set the time first: Time and time zone.' ;;
        *'Insufficient permissions'* | *'Access denied'* | *'insufficient access'*)
            CL_OUT='That account may not add computers to the domain. Use an account that may, for example an administrator of the domain.' ;;
        *'No such realm found'* | *'Cannot resolve'* | *"Couldn't lookup"* | *'Name or service not known'*)
            CL_OUT='The domain could not be found. The DNS server of this computer must be a DNS server of the domain (usually the domain controller): Network > A.' ;;
        *'Already joined to this domain'*)
            CL_OUT='This computer is a member of that domain already.' ;;
        *'Necessary packages are not installed'* | *'realm: Couldn'"'"'t install'*)
            CL_OUT='A program the join needs could not be installed. This computer needs a way to the package servers for that.' ;;
        *) CL_OUT="The join tool said: ${last:-nothing}" ;;
    esac
}

cl_undo_after_domain() {
    # After /etc/sssd/sssd.conf or the sudo file is back: the sign-in service reads its settings again.
    if cl_unit_active sssd; then cl_run systemctl restart sssd; fi
    return 0
}

cl_undo_warn_domain() {
    # cl_undo_warn_domain RECORD_DIR -> CL_OUT, a warning for "Put it back" when the record no longer fits
    CL_OUT=''
    if cl_have realm && [ -z "$(LC_ALL=C timeout 10 realm list --name-only 2>/dev/null)" ]; then
        CL_OUT='This computer is not a member of a domain any more, so these settings have no use now. Better leave this one alone.'
    fi
    return 0
}

cl_undo_after_dcpin() {
    # After /etc/hosts is back: the sign-in service looks the domain controller up again.
    if cl_unit_active sssd; then cl_run systemctl restart sssd; fi
    return 0
}

cl_undo_warn_dcpin() {
    CL_OUT='After this, the computer asks DNS for the address of the domain controller again. If DNS still gives an address that cannot be reached from here, sign-in with domain accounts can fail again.'
    return 0
}

cl_domain_quiet_sockets() {
    # The join tool names the helpers of the sign-in service ("services = nss, pam") in sssd.conf, and the package
    # also switches on a socket for each of them. A socket's own check refuses to run next to that, so on every
    # computer joined this way three units end as "failed" at each start of sssd - harmless, but every overview
    # would show failed services. They are not needed here: switched off, and remembered for "leave".
    # A fourth one: with a Windows domain the sign-in service always runs its helper for group lists (pac)
    # itself, also when sssd.conf does not name it. The socket of that helper listens next to it all the same,
    # and the first sign-in with a domain account after each start ends it as "failed".
    local unit list pac=0
    local -a units=()
    list=$(sed -n 's/^[[:space:]]*services[[:space:]]*=[[:space:]]*//p' /etc/sssd/sssd.conf 2>/dev/null | head -n 1)
    list=" ${list//,/ } "
    if [[ $list == *' nss '* ]] && cl_unit_enabled sssd-nss.socket; then units+=(sssd-nss.socket); fi
    if [[ $list == *' pam '* ]]; then
        for unit in sssd-pam.socket sssd-pam-priv.socket; do
            if cl_unit_enabled "$unit"; then units+=("$unit"); fi
        done
    fi
    if [[ $list == *' pac '* ]] || grep -Eqi '^[[:space:]]*id_provider[[:space:]]*=[[:space:]]*(ad|ipa)[[:space:]]*$' /etc/sssd/sssd.conf 2>/dev/null; then
        if cl_unit_enabled sssd-pac.socket; then units+=(sssd-pac.socket); pac=1; fi
    fi
    [ "${#units[@]}" -gt 0 ] || return 0
    cl_run systemctl disable "${units[@]}" || return 0
    if [ "$pac" = 1 ]; then
        # this one is listening right now: close it, and let the sign-in service take the place over again
        cl_run systemctl stop sssd-pac.socket sssd-pac.service
        cl_run systemctl try-restart sssd.service
    fi
    cl_run systemctl reset-failed "${units[@]}"
    cl_write_file "$CL_STATE_DIR/domain-sockets" 0600 "${units[*]}"
    return 0
}

cl_domain_restore_sockets() {
    # After leaving: the sockets that cl_domain_quiet_sockets switched off are as the package had them again,
    # and nothing of the sign-in service is left marked as failed.
    local unit
    local -a units=()
    if [ -r "$CL_STATE_DIR/domain-sockets" ]; then
        for unit in $(head -n 1 "$CL_STATE_DIR/domain-sockets" 2>/dev/null); do
            case $unit in sssd-nss.socket | sssd-pam.socket | sssd-pam-priv.socket | sssd-pac.socket) units+=("$unit") ;; esac
        done
        if [ "${#units[@]}" -gt 0 ]; then cl_run systemctl enable "${units[@]}"; fi
        cl_run rm -f -- "$CL_STATE_DIR/domain-sockets"
    fi
    cl_run systemctl reset-failed 'sssd*.service' 'sssd*.socket'
    return 0
}

cl_domain_join() {
    local domain account password addr name text
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -n "$J_DOMAIN" ]; then cl_note INFO 'Already a member' "This computer is a member of $J_DOMAIN. To join another domain, leave this one first (L)."; return 0; fi
    cl_ask 'Name of the domain, like lab.example.com' "$J_GUESS" cl_domain_is_name 'Type the full name of the domain, with its dots, like lab.example.com (not the short name like LAB).' || return 0
    domain=${CL_ANSWER,,}
    name=$(hostname 2>/dev/null)
    name=${name%%.*}
    if [ "${#name}" -gt 15 ]; then
        cl_note FAIL 'The computer name is too long' "The name of this computer ($name) has ${#name} characters. A member of a Windows domain can have 15 at most. Rename it first: Network > H. Nothing was changed."
        return 0
    fi
    cl_busy "Looking for the domain $domain..."
    addr=''
    for text in $(LC_ALL=C timeout 6 getent ahostsv4 "$domain" 2>/dev/null | awk '{print $1}' | sort -u | head -n 8); do
        [ -z "$addr" ] && addr=$text
        if cl_tcp_open "$text" 389 2; then addr=$text; break; fi
    done
    if [ -z "$addr" ]; then
        cl_note FAIL 'Domain not found' "The name $domain could not be found. The DNS server of this computer must be a DNS server of the domain (usually the domain controller). Set it under Network > A, then come back. Nothing was changed."
        return 0
    fi
    if ! cl_tcp_open "$addr" 389 4 || ! cl_tcp_open "$addr" 88 4; then
        cl_note FAIL 'No domain controller answers' "The name $domain leads to $addr, but that computer does not answer as a domain controller (ports 389 and 88). A firewall may be in the way, or the DNS settings point at the wrong server. Nothing was changed."
        return 0
    fi
    if cl_sntp_offset "$addr" && [ "${CL_OUT#-}" -gt 300 ]; then
        cl_domain_time_text "$CL_OUT"
        cl_note FAIL 'The clocks differ too much' "The clock of this computer and the clock of the domain controller are $CL_OUT. Over five minutes a join fails. Set the time first (Time and time zone). Nothing was changed."
        return 0
    fi
    if [ "${#J_MISSING[@]}" -gt 0 ]; then
        text=''
        cl_pkg_plan "${J_MISSING[@]}" && text=$CL_OUT
        cl_confirm 'Install the programs a join needs?' "They are: ${J_MISSING[*]}" "${text:+That is $text.}" || return 0
        cl_pkg_install 'Installing the programs for a domain join' "${J_MISSING[@]}" || { cl_note FAIL 'Not installed' "$CL_OUT" 'Nothing else was changed.'; return 0; }
    fi
    cl_busy "Asking the domain $domain about itself..."
    if ! cl_read -t 40 realm discover "$domain" || [[ $CL_OUT != *'active-directory'* ]]; then
        cl_note FAIL 'Not a Windows domain' "The toolbox reached $domain, but it did not answer as a Windows domain (Active Directory). Nothing was changed."
        return 0
    fi
    cl_ask "An account of the domain that may add computers to it (without the domain in front)" 'Administrator' cl_domain_is_account 'Type the account name only, like Administrator.' || return 0
    account=$CL_ANSWER
    cl_ask_secret "Password of $account in $domain" || return 0
    password=$CL_SECRET
    CL_SECRET=''
    if ! cl_confirm "Join the domain $domain now?" "- this computer gets an account of its own in the domain, named ${name^^}
- people of the domain can then sign in here as name@$domain; every account of the domain may (P changes that afterwards)
- a home folder is made for each of them at their first sign-in
- the local accounts of this computer keep working as before" 'This cannot be undone with "Put it back". L (leave the domain) is the way back.'; then password=''; return 0; fi
    cl_busy "Joining $domain... (this can take a minute)"
    cl_run_in "$password" realm join --verbose --user="$account" "$domain"
    password=''
    if [ "$CL_RC" -ne 0 ]; then
        cl_log WARN "join output: $(printf '%s' "$CL_OUT" | tail -n 12 | tr '\n' '|')"
        cl_domain_fail_text "$CL_OUT"
        cl_note FAIL 'Not joined' "$CL_OUT" 'The details are in the log (Toolbox > What the toolbox did).'
        return 0
    fi
    cl_run env DEBIAN_FRONTEND=noninteractive pam-auth-update --enable mkhomedir
    cl_domain_quiet_sockets
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    cl_busy 'Checking that the domain answers...'
    text=''
    for addr in 1 2 3 4 5 6 7 8; do
        text=$(LC_ALL=C timeout 8 getent passwd "$account@$domain" 2>/dev/null)
        [ -n "$text" ] && break
        sleep 2
    done
    cl_domain_controllers "$domain"
    if [ -n "$text" ]; then
        cl_note OK 'Joined' "This computer is now a member of $domain." "Checked: it can look up $account@$domain." "People sign in as name@$domain. Over SSH that needs sign-in with a password: Remote sign-in (SSH) > P."
        # the look-up can work now and fail later when DNS gives an address of the domain controller that cannot be
        # reached from here: offer the fix right away
        if [ -n "$J_DCBAD" ] && [ -n "$J_DCGOOD" ] && [ "$J_PINNED" != 1 ]; then cl_domain_pin; fi
        return 0
    fi
    if [ -n "$J_DCBAD" ] && [ -n "$J_DCGOOD" ] && [ "$J_PINNED" != 1 ]; then
        cl_note WARN 'Joined, but the domain does not answer look-ups' "This computer is now a member of $domain, but it cannot look up $account@$domain. The likely reason: DNS gives more than one address for the domain controller $J_DCNAME, and $J_DCBAD cannot be reached from here."
        cl_domain_pin
    else
        cl_note WARN 'Joined, but the look-up did not answer yet' "This computer is now a member of $domain, but it could not look up $account@$domain yet. Give it a minute and try T (look up an account)."
    fi
    return 0
}

cl_domain_leave() {
    local account password out rc name kept=0 why
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$J_DOMAIN" ]; then cl_note INFO 'Not a member' 'This computer is not a member of a domain.'; return 0; fi
    cl_confirm "Leave the domain $J_DOMAIN?" 'After that no account of the domain can sign in here any more. Their home folders and files stay on this computer. The local accounts keep working.' 'This cannot be undone with "Put it back". J (join) is the way back.' || return 0
    if cl_confirm 'Also delete the account of this computer in the domain?' 'Yes needs an account of the domain that may do that. No leaves the computer account in the domain (an administrator can delete it there later). Esc stops here, and the computer stays in the domain.'; then
        cl_ask 'An account of the domain that may remove computers (without the domain in front)' 'Administrator' cl_domain_is_account 'Type the account name only, like Administrator.' || return 0
        account=$CL_ANSWER
        cl_ask_secret "Password of $account in $J_DOMAIN" || return 0
        password=$CL_SECRET
        CL_SECRET=''
        # The leave itself goes through even when the delete in the domain is refused. So the account and its
        # password are checked first with a question that changes nothing: a typing mistake must not end in
        # "left, but the computer account is still there".
        if cl_have adcli && [ -n "$J_DC" ] && [ "$CL_DRYRUN" != 1 ]; then
            cl_busy "Checking the account $account..."
            out=$(printf '%s' "$password" | LC_ALL=C timeout 30 adcli show-computer --domain="$J_DOMAIN" --domain-controller="$J_DC" --login-user="$account" --stdin-password 2>&1)
            rc=$?
            if [ "$rc" -ne 0 ]; then
                case $out in
                    *'Preauthentication failed'* | *'Password incorrect'* | *'not found in Kerberos'* | *'Clock skew too great'* | *'credentials have been revoked'* | *'Password has expired'*)
                        password=''
                        cl_log WARN "leave: the account check failed: $(printf '%s' "$out" | tail -n 2 | tr '\n' '|')"
                        cl_domain_fail_text "$out"
                        cl_note FAIL 'Not left' "$CL_OUT" 'This computer is still a member. Nothing was changed.'
                        return 0
                        ;;
                esac
            fi
        fi
        cl_busy "Leaving $J_DOMAIN..."
        cl_run_in "$password" realm leave --verbose --remove --user="$account" "$J_DOMAIN"
        password=''
        if [ "$CL_RC" -eq 0 ]; then
            case $CL_OUT in
                *'adcli: deleting'*'failed'* | *'to delete computer account'* | *"Couldn't authenticate"* | *"couldn't connect to"*)
                    kept=1
                    case $CL_OUT in
                        *'Insufficient permissions'* | *'INSUFF_ACCESS_RIGHTS'*) why="the account $account may not delete computers in the domain" ;;
                        *"Couldn't authenticate"* | *'Preauthentication failed'*) why='the domain did not accept the account or its password' ;;
                        *) why='the domain refused it or did not answer' ;;
                    esac
                    cl_log WARN "leave: the computer account was not deleted: $(printf '%s' "$CL_OUT" | grep -E '^ !|^adcli:' | tail -n 3 | tr '\n' '|')"
                    ;;
            esac
        fi
    elif [ "$CL_ESC" = 1 ]; then
        cl_note INFO 'Not left' 'You left the question with Esc. Nothing was changed.'
        return 0
    else
        cl_busy "Leaving $J_DOMAIN..."
        cl_run realm leave --verbose "$J_DOMAIN"
    fi
    if [ "$CL_RC" -ne 0 ]; then
        cl_log WARN "leave output: $(printf '%s' "$CL_OUT" | tail -n 12 | tr '\n' '|')"
        cl_domain_fail_text "$CL_OUT"
        cl_note FAIL 'Not left' "$CL_OUT" 'This computer is still a member. The details are in the log.'
        return 0
    fi
    if [ -f "$J_SUDO_FILE" ]; then cl_run rm -f -- "$J_SUDO_FILE"; fi
    cl_domain_restore_sockets
    # the saved sign-in settings of that membership must not come back later
    cl_undo_forget domain
    [ "$CL_DRYRUN" = 1 ] && { cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; }
    if [ "$kept" = 1 ]; then
        name=$(hostname 2>/dev/null)
        name=${name%%.*}
        cl_note WARN 'Left, but the computer account is still in the domain' "This computer is no longer a member of $J_DOMAIN. Its account in the domain (${name^^}) could not be deleted: $why." 'An administrator of the domain can delete it there (Active Directory Users and Computers > Computers). If it stays, a later join of this computer uses it again.'
    else
        cl_note OK 'Left the domain' "This computer is no longer a member of $J_DOMAIN."
    fi
    return 0
}

cl_domain_permit() {
    # Who of the domain may sign in here.
    local group
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$J_DOMAIN" ]; then cl_note INFO 'Not a member' 'This computer is not a member of a domain. Join one first (J).'; return 0; fi
    cl_pick 'Who of the domain may sign in on this computer?' 'Every account of the domain' 'Only the members of one group of the domain' 'Nobody of the domain (local accounts only)' || return 0
    case $CL_PICK in
        0)
            cl_confirm 'Let every account of the domain sign in here?' || return 0
            cl_domain_save "Domain: every account of $J_DOMAIN may sign in" || return 0
            cl_run realm permit --all
            ;;
        1)
            cl_ask 'Name of the group, as it is written in the domain (like Domain Admins)' '' cl_domain_is_account 'Type the name of the group only, without the domain.' || return 0
            group=$CL_ANSWER
            cl_busy "Looking up the group $group..."
            if [ "$CL_DRYRUN" != 1 ] && [ -z "$(LC_ALL=C timeout 15 getent group "${group,,}@$J_DOMAIN" 2>/dev/null)" ]; then
                cl_note FAIL 'Group not found' "The domain has no group called $group (or the domain did not answer). Nothing was changed."
                return 0
            fi
            cl_confirm "Let only the members of $group sign in here?" 'Other accounts of the domain are refused. The local accounts of this computer keep working.' || return 0
            cl_domain_save "Domain: only the group $group of $J_DOMAIN may sign in" || return 0
            cl_run realm deny --all && cl_run realm permit -g "${group,,}@$J_DOMAIN"
            ;;
        *)
            cl_confirm 'Refuse every account of the domain here?' 'Only the local accounts of this computer can sign in then. The computer stays a member of the domain.' || return 0
            cl_domain_save "Domain: no account of $J_DOMAIN may sign in" || return 0
            cl_run realm deny --all
            ;;
    esac
    if [ "$CL_RC" -ne 0 ]; then cl_note FAIL 'Not changed' "The tool said: $(printf '%s' "$CL_OUT" | tail -n 1)" 'If something was half changed: Toolbox > Put it back.'; return 0; fi
    [ "$CL_DRYRUN" = 1 ] && { cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; }
    cl_note OK 'Changed' 'The new rule counts from the next sign-in. To take it back: Toolbox > Put it back.'
    return 0
}

cl_domain_save() {
    # cl_domain_save TEXT - an undo record of the sign-in service's settings file. 1 (after a note) when it cannot be saved.
    if ! cl_undo_begin domain "$1" || ! cl_undo_save /etc/sssd/sssd.conf; then
        cl_undo_drop
        cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'
        return 1
    fi
    cl_undo_end
    return 0
}

cl_domain_admins() {
    # Administrator rights (sudo, with their own password) for one group of the domain.
    local group shown escaped text tmp
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -z "$J_DOMAIN" ]; then cl_note INFO 'Not a member' 'This computer is not a member of a domain. Join one first (J).'; return 0; fi
    if [ -f "$J_SUDO_FILE" ]; then
        if cl_confirm 'Take the administrator rights of the domain group away again?' "The toolbox gave them with the file $J_SUDO_FILE. Yes removes that file."; then
            if cl_undo_begin domain 'Domain: administrator rights of the domain group taken away' && cl_undo_save "$J_SUDO_FILE"; then cl_undo_end; else cl_undo_drop; cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; fi
            cl_run rm -f -- "$J_SUDO_FILE"
            cl_note OK 'Taken away' 'The group of the domain has no administrator rights on this computer any more.'
        fi
        return 0
    fi
    cl_ask 'Which group of the domain gets administrator rights on this computer?' 'Domain Admins' cl_domain_is_account 'Type the name of the group only, without the domain.' || return 0
    shown=$CL_ANSWER
    group=${CL_ANSWER,,}
    cl_busy "Looking up the group $shown..."
    if [ "$CL_DRYRUN" != 1 ] && [ -z "$(LC_ALL=C timeout 15 getent group "$group@$J_DOMAIN" 2>/dev/null)" ]; then
        cl_note FAIL 'Group not found' "The domain has no group called $shown (or the domain did not answer). Nothing was changed."
        return 0
    fi
    cl_confirm "Give the members of $shown administrator rights on this computer?" 'They can then run any command as root with sudo, after typing their own password. Only do this for a group you trust with this computer.' || return 0
    escaped=${group// /\\ }
    text="# Written by the CyberLAB toolbox: the members of this group of the domain may use sudo (with their own password).
%$escaped@$J_DOMAIN ALL=(ALL:ALL) ALL"
    if [ "$CL_DRYRUN" = 1 ]; then cl_log DRY "write $J_SUDO_FILE"; cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    # the rule is checked by the system's own checker before it is put in place: a bad file there can break sudo
    tmp=$(mktemp /tmp/cyberlab-sudo.XXXXXX) || { cl_note FAIL 'Not changed' 'A work file could not be made.'; return 0; }
    printf '%s\n' "$text" >"$tmp"
    if ! LC_ALL=C visudo -cf "$tmp" >/dev/null 2>&1; then
        rm -f -- "$tmp"
        cl_note FAIL 'Not changed' 'The system refused the rule for that group name, so nothing was changed.'
        return 0
    fi
    rm -f -- "$tmp"
    if cl_undo_begin domain "Domain: administrator rights for the group $shown of $J_DOMAIN" && cl_undo_save "$J_SUDO_FILE"; then cl_undo_end; else cl_undo_drop; cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; fi
    if cl_write_file "$J_SUDO_FILE" 0440 "$text"; then cl_note OK 'Done' "The members of $shown (of $J_DOMAIN) can use sudo on this computer, with their own password. To take it back: this key again, or Toolbox > Put it back."
    else cl_note FAIL 'Not changed' "The file $J_SUDO_FILE could not be written."; fi
    return 0
}

cl_domain_lookup() {
    # Looks one account of the domain up, to see that the membership works.
    local name line groups
    if [ -z "$J_DOMAIN" ]; then cl_note INFO 'Not a member' 'This computer is not a member of a domain, so it cannot look up domain accounts. Join one first (J).'; return 0; fi
    cl_ask "Account of the domain to look up (without the domain)" '' cl_domain_is_account 'Type the account name only.' || return 0
    name=${CL_ANSWER,,}
    cl_busy "Asking the domain about $name..."
    line=$(LC_ALL=C timeout 20 getent passwd "$name@$J_DOMAIN" 2>/dev/null)
    if [ -z "$line" ]; then
        cl_note WARN 'Not found' "The domain $J_DOMAIN gave no account called $name. Either there is none, or the domain did not answer (then sign-in with domain accounts does not work either)."
        return 0
    fi
    groups=$(LC_ALL=C timeout 20 id -nG "$name@$J_DOMAIN" 2>/dev/null)
    cl_page_begin "Account $name@$J_DOMAIN"
    cl_line OK 'The domain knows this account, and this computer can look it up.'
    cl_kv 'Signs in as' "$name@$J_DOMAIN"
    cl_kv 'Full name' "$(printf '%s' "$line" | cut -d: -f5)"
    cl_kv 'Home folder' "$(printf '%s' "$line" | cut -d: -f6)  (made at the first sign-in)"
    cl_kv 'Groups' "${groups:-could not be read}"
    cl_page_show 'Esc back'
    return 0
}

cl_job_domain() {
    local fix
    while :; do
        cl_busy 'Looking at the domain settings...'
        cl_domain_read
        cl_domain_page
        # F is offered only while there is something to fix
        fix=''
        if [ -n "$J_DCBAD" ] && [ -n "$J_DCGOOD" ] && [ "$J_PINNED" != 1 ]; then fix='   F use the address that answers'; fi
        if [ -n "$J_DOMAIN" ]; then
            cl_page_show "P who may sign in   A admin rights for a group   T look up an account$fix   L leave   Esc back" "PATL${fix:+F}"
        else
            cl_page_show "J join a domain$fix   Esc back" "J${fix:+F}"
        fi
        case $CL_KEY in
            J) cl_domain_join ;;
            F) cl_domain_pin ;;
            L) cl_domain_leave ;;
            P) cl_domain_permit ;;
            A) cl_domain_admins ;;
            T) cl_domain_lookup ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 60-users.sh - Users and passwords: the accounts of the people on this computer on one
# page (administrator or not, password, last sign-in, signed in now), add a person, set
# a password, administrator rights on or off, lock or unlock, remove a person.
#
# Never done here: any change to root or to an account of the system itself; locking,
# demoting or removing the person who started the toolbox or the last administrator;
# any change to the sudo settings files; sudo without a password; an empty password.
# Account changes are not listed under "Put it back": every question says how to undo.
# ======================================================================================

# 1: every list of people ends with a line for root that cannot be chosen for a change: taking it shows why root is
# never changed here. 0: root is not in the lists at all (the page still says why).
U_ROOT_LINE=1
U_MIN=1000
U_OK=1
U_WHO=1
U_MAINGRP=''
U_GRPS=()
U_HOMEBASE='/home'
U_LOGIN_DEFS='/etc/login.defs'
U_SUDOERS='/etc/sudoers'
U_SUDOERS_DIR='/etc/sudoers.d'
U_ADDUSER_CONF='/etc/adduser.conf'
U_DELUSER_CONF='/etc/deluser.conf'
U_MOUNTS='/proc/mounts'
U_NAME=()
U_UID=()
U_GID=()
U_FULL=()
U_HOME=()
U_SHELL=()
U_ADMIN=()
U_OTHER=()
U_PW=()
U_KIND=()
U_EXPIRED=()
U_LOCKED=()
U_LAST=()
U_NOW=()
U_FILE=()
U_NOPASS=()
U_ST_PW='unknown'
U_ST_KIND=''
U_ST_EXPIRED=0
U_ST_LOCKED=0
U_PICKED=0
U_TAKE=''
U_WHY=''
U_RC=0
U_SAID=''
U_DEL_HOME=0
U_DEL_ALL=0
U_DEL_HOME_IN=''
U_DEL_ALL_IN=''

cl_users_trial() {
    # 0 in a trial run (CL_DRYRUN=1): nothing was changed, so there is nothing to check afterwards
    [ "$CL_DRYRUN" = 1 ]
}

cl_users_sane() {
    # 0 when NAME is an account name the toolbox works with: letters, digits, _ . - (never a leading -)
    [[ ${1:-} =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*[$]?$ ]]
}

cl_users_is_fullname() {
    # Check for cl_ask: 0 when TEXT can be the full name of an account. It may be empty. No colon and no comma (they
    # separate the fields of the account list), no control character, at most 60 characters.
    local text=${1:-}
    [ "${#text}" -le 60 ] || return 1
    [[ $text != *[:,]* ]] || return 1
    [[ $text != *[[:cntrl:]]* ]] || return 1
    [[ $text != -* ]] || return 1
    return 0
}

cl_users_cell() {
    # cl_users_cell WIDTH TEXT -> CL_OUT, exactly WIDTH characters: cut with ".." when longer, filled with spaces
    local width=$1 text=$2 pad
    if [ "${#text}" -gt "$width" ]; then
        text=${text:0:width-2}
        text="${text%"${text##*[![:space:]]}"}.."
    fi
    printf -v pad '%*s' $((width - ${#text})) ''
    CL_OUT="$text$pad"
}

cl_users_err() {
    # What a command printed when it failed, as one short clean line -> CL_OUT ('' when it printed nothing)
    local text
    text=$(printf '%s' "$CL_OUT" | tail -n 3 | tr '\n' ' ')
    cl_clean "$text"
    cl_trim "$CL_OUT"
    CL_OUT=${CL_OUT:0:240}
}

cl_users_said() {
    # Right after cl_run: keeps what came of it, before the next reading command overwrites CL_RC and CL_OUT.
    # -> U_RC the exit code, U_SAID what the command printed when it failed, as a sentence ('' when it worked)
    U_RC=$CL_RC
    U_SAID=''
    if [ "$U_RC" -ne 0 ]; then
        cl_users_err
        [ -z "$CL_OUT" ] || U_SAID="The system said: $CL_OUT"
    fi
    return 0
}

cl_users_no_tool() {
    cl_note FAIL 'Not possible on this computer' "The command $1 is missing here, and the toolbox needs it for this. Nothing was changed."
}

cl_users_trial_note() {
    cl_note INFO 'Trial run' 'Nothing was changed. The log lists what would have been done.'
}

cl_users_join() {
    # cl_users_join TEXT... -> CL_OUT: the texts that are not empty, as one paragraph
    local text out=''
    for text in "$@"; do
        [ -z "$text" ] || out+="${out:+ }$text"
    done
    CL_OUT=$out
}

cl_users_pw_why() {
    # After cl_set_password said no -> CL_OUT: why the system refused the password, or '' when the person gave up
    # (or it was too short, or typed differently the second time: cl_set_password has said that itself).
    # Set CL_RC=0 right before cl_set_password: a code that is not 0 afterwards then comes from the command that
    # sets the password, so a command that failed without printing anything is not taken for "given up".
    case $CL_OUT in
        'too short' | 'not the same') CL_OUT='' ;;
        '') [ "$CL_RC" -eq 0 ] || CL_OUT="the command for it ended with error code $CL_RC and gave no reason." ;;
        *) cl_users_err ;;
    esac
    return 0
}

cl_users_exists() {
    # 0 when an account of that name (or with that number) exists right now
    cl_read getent passwd "$1" && [ -n "$CL_OUT" ]
}

cl_users_in_sudo() {
    # 0 when the account is in the member list of the group sudo right now (asked again, not taken from the page)
    local name=$1 list
    cl_read getent group sudo || return 1
    list=",${CL_OUT##*:},"
    [[ $list == *",$name,"* ]]
}

cl_users_last() {
    # cl_users_last NAME -> CL_OUT: the last sign-in as '2026-12-27 15:40', 'never', or '?' when the system cannot
    # say. "lastlog -u" prints a heading and one line that ends like: Sun Dec 27 15:40:01 +0000 2026
    local line month
    local re='([A-Z][a-z][a-z]) +([0-9]{1,2}) +([0-9]{2}):([0-9]{2}):[0-9]{2} +([-+][0-9]{4} +)?([0-9]{4})[[:space:]]*$'
    if ! cl_read lastlog -u "$1"; then CL_OUT='?'; return 0; fi
    line=${CL_OUT#*$'\n'}
    line=${line%%$'\n'*}
    if [[ $line == *'Never logged in'* ]]; then CL_OUT='never'; return 0; fi
    CL_OUT='?'
    [[ $line =~ $re ]] || return 0
    case ${BASH_REMATCH[1]} in
        Jan) month=01 ;; Feb) month=02 ;; Mar) month=03 ;; Apr) month=04 ;; May) month=05 ;; Jun) month=06 ;;
        Jul) month=07 ;; Aug) month=08 ;; Sep) month=09 ;; Oct) month=10 ;; Nov) month=11 ;; Dec) month=12 ;;
        *) return 0 ;;
    esac
    printf -v CL_OUT '%s-%s-%02d %s:%s' "${BASH_REMATCH[6]}" "$month" "$((10#${BASH_REMATCH[2]}))" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"
    return 0
}

cl_users_state() {
    # cl_users_state NAME - how the sign-in of one account stands right now:
    #   U_ST_PW       has | locked | none | unknown   (cl_password_state)
    #   U_ST_KIND     hash (a password is stored) | lockedhash (a password is stored, switched off) |
    #                 nohash (no password was ever stored) | empty | '' (cannot be read without root rights)
    #   U_ST_EXPIRED  1 when the account itself is closed (its end date has passed - that is what L sets)
    #   U_ST_LOCKED   1 when L would unlock it: closed, or its password switched off
    # The stored password itself never reaches the toolbox: awk sorts the field into one of the words above.
    local name=$1 line kind exp today
    U_ST_PW='unknown'; U_ST_KIND=''; U_ST_EXPIRED=0; U_ST_LOCKED=0
    cl_password_state "$name"
    U_ST_PW=$CL_OUT
    line=$({ LC_ALL=C timeout 10 getent shadow "$name" 2>/dev/null || LC_ALL=C awk -F: -v n="$name" '$1 == n' /etc/shadow 2>/dev/null; } </dev/null | LC_ALL=C awk -F: '{
        p = $2; k = "hash"
        if (p == "") k = "empty"
        else if (p ~ /^[!*]+$/) k = "nohash"
        else if (substr(p, 1, 1) == "!") k = "lockedhash"
        else if (substr(p, 1, 1) == "*") k = "nohash"
        print k ":" $8
        exit }' 2>/dev/null)
    kind=${line%%:*}
    exp=${line#*:}
    case $kind in hash | lockedhash | nohash | empty) U_ST_KIND=$kind ;; *) exp='' ;; esac
    if [ "$U_ST_PW" = 'unknown' ]; then
        case $U_ST_KIND in
            hash) U_ST_PW='has' ;;
            empty) U_ST_PW='none' ;;
            lockedhash | nohash) U_ST_PW='locked' ;;
        esac
    fi
    printf -v today '%(%s)T' -1
    today=$((today / 86400))
    if [[ $exp =~ ^[0-9]{1,7}$ ]] && [ "$((10#$exp))" -le "$today" ]; then U_ST_EXPIRED=1; fi
    if [ "$U_ST_EXPIRED" = 1 ] || [ "$U_ST_KIND" = 'lockedhash' ]; then U_ST_LOCKED=1
    elif [ -z "$U_ST_KIND" ] && [ "$U_ST_PW" = 'locked' ]; then U_ST_LOCKED=1; fi
    return 0
}

cl_users_sudoers() {
    # Which people do the sudo settings files name directly (a line like "anna ALL=(ALL) ALL")? -> U_FILE, U_NOPASS.
    # Only read: the toolbox never changes these files. Without root rights they cannot be read; then nothing is found.
    # U_NOPASS is only set for a rule like "NAME ALL=(ALL) NOPASSWD: ALL": every command, as root, without a password.
    # A rule that lifts the password for single commands, or for commands as another account than root, does not
    # make somebody an administrator who gets by without a password.
    local file first rest i shown compact
    local all_re='=(\((ALL|root)(:[^)]*)?\))?([A-Z_]+:)*NOPASSWD:ALL($|[^A-Za-z0-9_])'
    for file in "$U_SUDOERS" "$U_SUDOERS_DIR"/*; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        if [ "$file" != "$U_SUDOERS" ]; then
            # sudo itself skips files in that folder whose name ends in ~ or has a dot
            case ${file##*/} in *~ | *.*) continue ;; esac
        fi
        cl_clean "$file"
        shown=$CL_OUT
        while read -r first rest || [ -n "$first" ]; do
            [[ $rest == *=* ]] || continue
            [[ $first != [#%@+]* ]] || continue
            compact=${rest//[[:space:]]/}
            for i in "${!U_NAME[@]}"; do
                [ "${U_UID[i]}" -ne 0 ] || continue
                [[ ",$first," == *",${U_NAME[i]},"* ]] || continue
                U_FILE[i]=$shown
                if [[ $compact =~ $all_re ]]; then U_NOPASS[i]=1; fi
            done
        done <"$file"
    done 2>/dev/null
    return 0
}

cl_users_read() {
    # Reads everything the page shows. Changes nothing.
    local out name pass uid gid gecos home shell key value rest group round admin other
    local seen=$'\n'
    local -A members=() gids=() sessions=()
    cl_person
    U_NAME=(); U_UID=(); U_GID=(); U_FULL=(); U_HOME=(); U_SHELL=(); U_ADMIN=(); U_OTHER=(); U_PW=(); U_KIND=()
    U_EXPIRED=(); U_LOCKED=(); U_LAST=(); U_NOW=(); U_FILE=(); U_NOPASS=()
    U_MIN=1000; U_OK=1; U_WHO=1; U_MAINGRP=''; U_GRPS=(); U_HOMEBASE='/home'

    # from which number on an account belongs to a person (a value that cannot be right is not believed)
    if [ -r "$U_LOGIN_DEFS" ]; then
        while read -r key value rest || [ -n "$key" ]; do
            if [ "$key" = 'UID_MIN' ] && [[ $value =~ ^[0-9]{1,9}$ ]]; then U_MIN=$((10#$value)); fi
        done <"$U_LOGIN_DEFS"
    fi
    [ "$U_MIN" -ge 500 ] || U_MIN=1000

    # where a new account gets its home folder
    if cl_read useradd -D; then
        while IFS='=' read -r key value; do
            if [ "$key" = 'HOME' ] && [[ $value == /?* ]]; then U_HOMEBASE=${value%/}; fi
        done <<<"$CL_OUT"
    fi

    # the groups that make an administrator (getent ends with code 2 when one of them does not exist; what it found
    # is printed all the same)
    cl_read getent group sudo admin wheel
    out=$CL_OUT
    if [ "$CL_RC" -eq 127 ] && [ -r /etc/group ]; then out=$(cat /etc/group 2>/dev/null); fi
    while IFS=: read -r name pass gid rest; do
        case $name in sudo | admin | wheel) ;; *) continue ;; esac
        [ -z "${members[$name]:-}" ] || continue
        U_GRPS+=("$name")
        gids[$name]=$gid
        members[$name]=",$rest,"
    done <<<"$out"
    for group in sudo wheel admin; do
        if [ -n "${members[$group]:-}" ]; then U_MAINGRP=$group; break; fi
    done

    # who is signed in at this moment
    if cl_read who; then
        while read -r name rest; do
            cl_users_sane "$name" || continue
            sessions[$name]=$((${sessions[$name]:-0} + 1))
        done <<<"$CL_OUT"
    else
        U_WHO=0
    fi

    # the accounts: first the people, then root
    cl_read getent passwd
    out=$CL_OUT
    if [ -z "$out" ] && [ -r /etc/passwd ]; then out=$(cat /etc/passwd 2>/dev/null); fi
    [ -n "$out" ] || U_OK=0
    for round in people root; do
        while IFS=: read -r name pass uid gid gecos home shell; do
            [ -n "$name" ] || continue
            [[ $uid =~ ^[0-9]{1,10}$ ]] || continue
            uid=$((10#$uid))
            if [ "$round" = 'root' ]; then
                [ "$uid" -eq 0 ] || continue
            else
                { [ "$uid" -ge "$U_MIN" ] && [ "$uid" -lt 65534 ]; } || continue
            fi
            [[ $seen != *$'\n'"$name"$'\n'* ]] || continue
            seen+="$name"$'\n'
            cl_clean "${gecos%%,*}"
            cl_trim "$CL_OUT"
            U_NAME+=("$name"); U_UID+=("$uid"); U_GID+=("$gid"); U_FULL+=("$CL_OUT"); U_HOME+=("$home"); U_SHELL+=("$shell")
            admin=0
            other=''
            for group in ${U_GRPS[@]+"${U_GRPS[@]}"}; do
                if [[ ${members[$group]} == *",$name,"* ]] || [ "$gid" = "${gids[$group]}" ]; then
                    if [ "$group" = "$U_MAINGRP" ]; then admin=1; else other+="${other:+ and }$group"; fi
                fi
            done
            U_ADMIN+=("$admin"); U_OTHER+=("$other"); U_FILE+=(''); U_NOPASS+=(0)
            if cl_users_sane "$name"; then
                cl_users_state "$name"
                U_PW+=("$U_ST_PW"); U_KIND+=("$U_ST_KIND"); U_EXPIRED+=("$U_ST_EXPIRED"); U_LOCKED+=("$U_ST_LOCKED")
                cl_users_last "$name"
                U_LAST+=("$CL_OUT")
                if [ "$U_WHO" = 1 ]; then U_NOW+=("${sessions[$name]:-0}"); else U_NOW+=('?'); fi
            else
                U_PW+=('unknown'); U_KIND+=(''); U_EXPIRED+=(0); U_LOCKED+=(0); U_LAST+=('?'); U_NOW+=('?')
            fi
        done <<<"$out"
    done
    cl_users_sudoers
    return 0
}

cl_users_pw_word() {
    # cl_users_pw_word INDEX -> CL_OUT, the word of the Password column: has one | not set | locked | EMPTY | ?
    local i=$1
    if [ "${U_LOCKED[i]}" = 1 ]; then CL_OUT='locked'; return 0; fi
    case ${U_PW[i]} in
        has) CL_OUT='has one' ;;
        none) CL_OUT='EMPTY' ;;
        locked) CL_OUT='not set' ;;
        *) CL_OUT='?' ;;
    esac
    return 0
}

cl_users_page() {
    # Builds the page from what cl_users_read found.
    local i n=0 admins=0 row mark name full adm pw now text empties='' root_empty='' words=' '
    cl_page_begin 'Users and passwords'
    for i in "${!U_NAME[@]}"; do
        if [ "${U_UID[i]}" -eq 0 ]; then
            if [ "${U_PW[i]}" = 'none' ] && [ "${U_LOCKED[i]}" != 1 ] && [ -z "$root_empty" ]; then root_empty=${U_NAME[i]}; fi
            continue
        fi
        n=$((n + 1))
        if [ "${U_ADMIN[i]}" = 1 ] || [ -n "${U_OTHER[i]}" ]; then admins=$((admins + 1)); fi
        if [ "${U_PW[i]}" = 'none' ] && [ "${U_LOCKED[i]}" != 1 ]; then empties+="${empties:+, }${U_NAME[i]}"; fi
    done

    # the verdict
    if [ "$U_OK" != 1 ]; then
        cl_line '??' 'The list of accounts could not be read on this computer, so the table below is empty.'
    elif [ -n "$empties" ] || [ -n "$root_empty" ]; then
        if [ -n "$empties" ]; then
            cl_line WARN "Empty password: $empties. Anybody who gets to the sign-in screen of this computer can sign in under that name without typing a password. P sets one."
        fi
        if [ -n "$root_empty" ]; then
            text="$root_empty, the account that may do everything, has an empty password: anybody at the sign-in screen gets in as $root_empty. The toolbox never changes that account, so somebody who knows Linux should lock it today"
            if cl_users_sane "$root_empty"; then text+=" (the command for it: sudo passwd -l $root_empty)"; fi
            cl_line WARN "$text."
        fi
    elif [ "$n" -eq 0 ]; then
        cl_line INFO 'No person has an account of their own on this computer yet. A adds one.'
    elif [ -z "$U_MAINGRP" ]; then
        text="$n people have an account on this computer."
        [ "$n" -eq 1 ] && text='1 person has an account on this computer.'
        cl_line INFO "$text Who is an administrator cannot be said here: this computer has no group sudo."
    else
        if [ "$n" -eq 1 ]; then
            text='1 person has an account on this computer and is not an administrator.'
            [ "$admins" -eq 1 ] && text='1 person has an account on this computer and is an administrator.'
        else
            text="$n people have an account on this computer; "
            case $admins in
                0) text+='none of them is an administrator.' ;;
                1) text+='1 of them is an administrator.' ;;
                *) text+="$admins of them are administrators." ;;
            esac
        fi
        cl_line OK "$text Nothing here needs attention."
    fi

    # the table (73 characters wide)
    cl_head 'The accounts for people'
    cl_row 'Name              Full name        Admin  Password  Last sign-in      Now'
    for i in "${!U_NAME[@]}"; do
        mark=''
        [ "${U_NAME[i]}" = "$CL_PERSON" ] && mark=' (you)'
        cl_clean "${U_NAME[i]}"
        cl_users_cell $((16 - ${#mark})) "$CL_OUT"
        cl_trim "$CL_OUT"
        cl_users_cell 16 "$CL_OUT$mark"
        name=$CL_OUT
        cl_users_cell 15 "${U_FULL[i]:--}"
        full=$CL_OUT
        if [ "${U_UID[i]}" -eq 0 ]; then adm='-'
        elif [ -z "$U_MAINGRP" ]; then adm='?'
        elif [ "${U_ADMIN[i]}" = 1 ] || [ -n "${U_OTHER[i]}" ]; then adm='yes'
        else adm='no'; fi
        if [ "${U_UID[i]}" -ne 0 ] && { [ -n "${U_OTHER[i]}" ] || [ -n "${U_FILE[i]}" ]; }; then adm+='*'; fi
        cl_users_cell 5 "$adm"
        adm=$CL_OUT
        cl_users_pw_word "$i"
        [ "${U_UID[i]}" -eq 0 ] || words+="$CL_OUT "
        cl_users_cell 8 "$CL_OUT"
        pw=$CL_OUT
        case ${U_NOW[i]} in 0) now='no' ;; '?') now='?' ;; *) now='yes' ;; esac
        if [ "${U_LAST[i]}" = '?' ] || [ "$now" = '?' ]; then words+='? '; fi
        if [ "${U_UID[i]}" -ne 0 ] && [ "${U_LAST[i]}" = 'never' ]; then words+='never '; fi
        cl_users_cell 16 "${U_LAST[i]}"
        cl_row "$name  $full  $adm  $pw  $CL_OUT  $now"
    done
    cl_blank

    # what the columns mean
    text='Admin = administrator: may run commands as root with sudo, after typing their own password.'
    case $U_MAINGRP in
        '') text+=' This computer has no group for administrators (sudo), so the table cannot say who is one.' ;;
        sudo) text+=' Here that is every member of the group sudo.' ;;
        *) text+=" Here that is every member of the group $U_MAINGRP." ;;
    esac
    cl_line '' "$text"
    if [[ $words == *' not set '* ]]; then cl_line '' 'Password "not set": the account never got a password, so nobody can sign in to it with one. P sets one.'; fi
    if [[ $words == *' locked '* ]]; then cl_line '' 'Password "locked": the account is locked, nobody can sign in to it. L unlocks it.'; fi
    if [[ $words == *' never '* ]]; then cl_line '' 'Last sign-in "never": no sign-in at the screen or in a terminal window over SSH. Programs that connect without one are not counted.'; fi
    if [[ $words == *' ? '* ]]; then cl_line '' 'A "?" means: the toolbox could not read that on this computer.'; fi
    for i in "${!U_NAME[@]}"; do
        [ "${U_UID[i]}" -eq 0 ] || continue
        cl_users_pw_word "$i"
        case $CL_OUT in
            'has one') cl_line '' "${U_NAME[i]} is the built-in account that may do everything. It has a password of its own here, so whoever knows it can sign in as ${U_NAME[i]}. The toolbox never changes ${U_NAME[i]}." ;;
            '?' | 'EMPTY') cl_line '' "${U_NAME[i]} is the built-in account that may do everything. The toolbox never changes ${U_NAME[i]}." ;;
            *) cl_line '' "${U_NAME[i]} is the built-in account that may do everything. It has no password here: people use sudo instead. The toolbox never changes ${U_NAME[i]}." ;;
        esac
    done

    # the * in the Admin column
    for i in "${!U_NAME[@]}"; do
        [ "${U_UID[i]}" -ne 0 ] || continue
        cl_clean "${U_NAME[i]}"
        name=$CL_OUT
        if [ -n "${U_OTHER[i]}" ]; then
            cl_line INFO "* $name is in the group ${U_OTHER[i]}, which usually gives administrator rights too. The toolbox only switches the group sudo."
        fi
        if [ -n "${U_FILE[i]}" ]; then
            if [ "${U_NOPASS[i]}" = 1 ]; then
                cl_line INFO "* $name may use sudo without typing a password: a settings file of sudo says so (${U_FILE[i]}). The toolbox never changes such files."
            else
                cl_line INFO "* A settings file of sudo names $name directly (${U_FILE[i]}): rights that do not depend on the group sudo. The toolbox never changes such files."
            fi
        fi
    done
    return 0
}

cl_users_root_note() {
    cl_note INFO 'root is not changed here' \
        'root is the built-in account that may do everything on this computer (like the built-in Administrator of Windows).' \
        'The safe set-up is that root has no password of its own, so that nobody signs in as root directly: people sign in with their own account and use sudo, and the system log then shows who did what.' \
        'That is why the toolbox gives root no password and never locks, removes or changes root. Nothing was changed.'
}

cl_users_pick() {
    # cl_users_pick TITLE - choose one of the people -> U_PICKED (its place in the U_ lists). 1 when given up, when
    # there is nobody to choose, or when the last line (root) was taken: a note then says why root is not offered.
    local i text
    local -a items=() map=()
    for i in "${!U_NAME[@]}"; do
        [ "${U_UID[i]}" -ne 0 ] || continue
        text=${U_NAME[i]}
        [ "$text" = "$CL_PERSON" ] && text+=' (you)'
        [ -n "${U_FULL[i]}" ] && text+=" - ${U_FULL[i]}"
        cl_clean "$text"
        cl_users_cell 60 "$CL_OUT"
        cl_trim "$CL_OUT"
        items+=("$CL_OUT")
        map+=("$i")
    done
    if [ "${#map[@]}" -eq 0 ]; then
        cl_note INFO 'Nobody to choose' 'No person has an account of their own on this computer yet. A adds one.'
        return 1
    fi
    [ "$U_ROOT_LINE" = 1 ] && items+=('root - not changed here (choose it to read why)')
    cl_pick "$1" "${items[@]}" || return 1
    if [ "$CL_PICK" -ge "${#map[@]}" ]; then cl_users_root_note; return 1; fi
    U_PICKED=${map[CL_PICK]}
    return 0
}

cl_users_other_admins() {
    # cl_users_other_admins INDEX -> CL_OUT: how many OTHER people are administrators who can still use that.
    # Counted with care: in the group sudo, not locked, with a program to sign in with - and with a password (sudo
    # asks for it), or sudo without a password by a settings file, or the person who runs the toolbox right now.
    local i n=0
    for i in "${!U_NAME[@]}"; do
        [ "$i" -ne "$1" ] || continue
        [ "${U_UID[i]}" -ne 0 ] || continue
        [ "${U_ADMIN[i]}" = 1 ] || continue
        [ "${U_LOCKED[i]}" != 1 ] || continue
        case ${U_SHELL[i]} in */nologin | */false) continue ;; esac
        if [ "${U_PW[i]}" != 'has' ] && [ "${U_NOPASS[i]}" != 1 ] && [ "${U_NAME[i]}" != "$CL_PERSON" ]; then continue; fi
        n=$((n + 1))
    done
    CL_OUT=$n
}

cl_users_allowed() {
    # cl_users_allowed WHAT INDEX - the rules that hold for every change. WHAT: password | promote | demote | lock |
    # unlock | remove. -> 0 the change may go on. 1 it may not: a note has said why, and nothing was changed.
    local what=$1 i=$2 name uid skip now=''
    name=${U_NAME[i]}
    uid=${U_UID[i]}
    if [ "$uid" -eq 0 ] || [ "$name" = 'root' ]; then cl_users_root_note; return 1; fi
    if [ "$uid" -lt "$U_MIN" ] || [ "$uid" -ge 65534 ]; then
        cl_note INFO 'Not changed' "$name is an account of the system itself (number $uid, below $U_MIN). The toolbox never changes those. Nothing was changed."
        return 1
    fi
    if ! cl_users_sane "$name"; then
        cl_note INFO 'Not changed' 'The name of this account has characters that the toolbox does not work with. Nothing was changed.'
        return 1
    fi
    # is the account still the one the page showed?
    if cl_read getent passwd "$name"; then IFS=: read -r skip skip now skip <<<"$CL_OUT"; fi
    if [ "$now" != "$uid" ]; then
        cl_note INFO 'Not changed' "The account $name is no longer the way the page showed it: somebody changed or removed it in the meantime. Nothing was changed. The page is read again now."
        return 1
    fi
    case $what in
        demote | lock | remove)
            if [ "$name" = "$CL_PERSON" ]; then
                case $what in
                    demote) cl_note INFO 'Not changed: that is your own account' "You started the toolbox as $name. Without administrator rights you could not start it again, and nobody is meant to shut themselves out by accident." "If $name really must lose these rights: sign in with another administrator account and do it from there. Nothing was changed." ;;
                    lock) cl_note INFO 'Not locked: that is your own account' "You started the toolbox as $name. A locked account cannot sign in any more, so you would shut yourself out of this computer." "If $name really must be locked: sign in with another administrator account and do it from there. Nothing was changed." ;;
                    *) cl_note INFO 'Not removed: that is your own account' "You started the toolbox as $name. The toolbox does not remove the account it was started from." "If $name really must go: sign in with another administrator account and do it from there. Nothing was changed." ;;
                esac
                return 1
            fi
            if [ "${U_ADMIN[i]}" = 1 ] || [ -n "${U_OTHER[i]}" ] || [ -n "${U_FILE[i]}" ]; then
                cl_users_other_admins "$i"
                if [ "$CL_OUT" -eq 0 ]; then
                    cl_note INFO 'Not changed: the last administrator' "$name is the last administrator who can still sign in: no other person in the group sudo has a usable account with a password. Without an administrator, nobody can change settings on this computer any more - not with this toolbox either." 'Give another person administrator rights first (S), then do this again. Nothing was changed.'
                    return 1
                fi
            fi
            ;;
    esac
    return 0
}

cl_users_busy() {
    # cl_users_busy INDEX - is that person signed in, or are programs of theirs still running?
    # -> 0 yes, or the toolbox cannot tell (U_WHY says which, in words). 1 no.
    local name=${U_NAME[$1]} uid=${U_UID[$1]} first rest sessions=0 programs=''
    local -a pids=()
    U_WHY=''
    if cl_read who; then
        while read -r first rest; do
            [ "$first" != "$name" ] || sessions=$((sessions + 1))
        done <<<"$CL_OUT"
    fi
    cl_read pgrep -u "$uid"
    case $CL_RC in
        0) mapfile -t pids <<<"$CL_OUT"; programs=${#pids[@]} ;;
        1)
            programs=0
            # the system also refuses to remove an account while a program runs that this account STARTED and that
            # works with other rights now (somebody at a password prompt, for example): look for those as well
            if cl_read pgrep -U "$uid" && [ -n "$CL_OUT" ]; then mapfile -t pids <<<"$CL_OUT"; programs=${#pids[@]}; fi
            ;;
        *)
            # no pgrep here: every running program has a folder in /proc that belongs to its account
            cl_read find /proc -maxdepth 1 -name '[0-9]*' -uid "$uid"
            if [ -n "$CL_OUT" ]; then mapfile -t pids <<<"$CL_OUT"; programs=${#pids[@]}
            elif [ "$CL_RC" -eq 0 ]; then programs=0; fi
            ;;
    esac
    if [ -z "$programs" ]; then
        U_WHY="The toolbox could not check whether programs of $name are still running on this computer."
        return 0
    fi
    rest="$programs programs of this account are"
    [ "$programs" -eq 1 ] && rest='1 program of this account is'
    if [ "$sessions" -gt 0 ] && [ "$programs" -gt 0 ]; then U_WHY="$name is signed in right now, and $rest running."
    elif [ "$sessions" -gt 0 ]; then U_WHY="$name is signed in right now."
    elif [ "$programs" -gt 0 ]; then U_WHY="$name does not show as signed in, but $rest still running."
    else return 1; fi
    return 0
}

cl_users_name_free() {
    # cl_users_name_free NAME - may a new account get this name? -> 0 yes; U_TAKE is then '' or the number of a home
    # folder left over from a removed account, which the new account takes over. 1 no: a note has said why.
    local name=$1 home skip uid owner=''
    U_TAKE=''
    home="$U_HOMEBASE/$name"
    if cl_users_exists "$name"; then
        IFS=: read -r skip skip uid skip <<<"$CL_OUT"
        if [[ $uid =~ ^[0-9]{1,10}$ ]] && [ "$uid" -ge "$U_MIN" ] && [ "$uid" -lt 65534 ]; then
            cl_note INFO 'That name is taken' "There is already an account called $name: it is in the table. Choose another name. Nothing was added."
        else
            cl_note INFO 'That name is taken' "The name $name belongs to an account of the system itself. Choose another name. Nothing was added."
        fi
        return 1
    fi
    if cl_read getent group "$name" && [ -n "$CL_OUT" ]; then
        cl_note INFO 'That name is taken' "The system already uses the name $name for a group (a set of accounts), and every new person gets a group of their own name. Choose another name. Nothing was added."
        return 1
    fi
    if [ -e "$home" ] || [ -L "$home" ]; then
        if [ -d "$home" ] && [ ! -L "$home" ] && cl_read stat -c %u -- "$home"; then owner=$CL_OUT; fi
        if [[ $owner =~ ^[0-9]{1,10}$ ]] && [ "$owner" -ge "$U_MIN" ] && [ "$owner" -lt 65534 ] && ! cl_users_exists "$owner"; then
            U_TAKE=$owner
            return 0
        fi
        cl_note INFO 'That name cannot be used' "A new account called $name would get the home folder $home, and something of that name is there already. It is not a folder left over from a removed account: it belongs to another account or to the system, or it is not a folder. The toolbox does not put a new account on top of it." 'Choose another name. Nothing was added.'
        return 1
    fi
    return 0
}

cl_users_is_new_name() {
    # Check for cl_ask: 0 for a name by the rules of the toolbox - and for nothing, which means "give up"
    [ -z "${1:-}" ] || cl_is_username "$1"
}

cl_users_add() {
    # A: a new person - name, full name, summary, the account, a password, administrator yes or no.
    local name full home text why='' pw_set=0 admin='no'
    local -a args=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have useradd || { cl_users_no_tool useradd; return 0; }
    while :; do
        cl_ask 'Sign-in name of the new person - small letters and digits without spaces, for example anna or lab-user2 (empty = give up)' '' cl_users_is_new_name \
            'Small letters, digits, - or _; a letter first; at most 32.' || return 0
        name=$CL_ANSWER
        [ -n "$name" ] || return 0
        cl_users_name_free "$name" && break
        [ "$CL_TESTMODE" = 1 ] && return 0
    done
    home="$U_HOMEBASE/$name"
    cl_ask "Full name of $name, for example Anna Smith (may stay empty)" '' cl_users_is_fullname \
        'No colon and no comma; at most 60 characters.' || return 0
    cl_trim "$CL_ANSWER"
    full=$CL_OUT

    text="Sign-in name: $name"$'\n'"Full name: ${full:-(none)}"$'\n'
    if [ -n "$U_TAKE" ]; then
        text+="Home folder: $home - it is there already, left over from a removed account. The new account takes it over with the files in it. Careful: keys for signing in (SSH) left in it work for the new account too."
    else
        text+="Home folder: $home (new)"
    fi
    cl_confirm "Add the account $name?" "$text" \
        'Next you type a password for the new account, then you are asked whether it gets administrator rights.' \
        'This is not listed under "Put it back". To undo: D removes the account again.' || return 0

    args=(-m -s /bin/bash)
    [ -n "$U_TAKE" ] && args+=(-u "$U_TAKE")
    [ -n "$full" ] && args+=(-c "$full")
    cl_busy "Adding $name..."
    cl_run useradd "${args[@]}" "$name"
    cl_users_said
    if ! cl_users_trial; then
        if ! cl_users_exists "$name"; then
            cl_note FAIL 'Not added' "The account $name could not be added." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
            return 0
        fi
        if [ "$U_RC" -ne 0 ]; then
            cl_note WARN 'Added, but the system reported a problem' "The account $name is there now, but not everything went well while it was added." "$U_SAID" "Look at the home folder $home before the account is used. D removes the account again."
        fi
    fi

    CL_RC=0
    if cl_set_password "$name"; then
        pw_set=1
    else
        cl_users_pw_why
        why=$CL_OUT
        cl_note WARN 'No password yet' "The account $name is there, but it has no password: nobody can sign in to it with a password yet. P sets one." "${why:+The system did not take the password: $why}"
    fi

    if [ "$U_MAINGRP" = 'sudo' ] && cl_have gpasswd; then
        if cl_confirm "Give $name administrator rights?" \
            "Yes: this person may run commands as root with sudo, after typing their own password - and so can change everything on this computer, other people's accounts included." \
            'No: this person can sign in and work, but cannot change the system. That is right for most people.' \
            'Either answer can be changed later with S.'; then
            cl_run gpasswd -a "$name" sudo
            cl_users_said
            if [ "$U_RC" -eq 0 ] && { cl_users_trial || cl_users_in_sudo "$name"; }; then admin='yes'; else admin='failed'; fi
        fi
    else
        admin='none'
    fi

    if cl_users_trial; then cl_users_trial_note; return 0; fi
    if [ "$pw_set" = 1 ]; then text="$name signs in with the password you typed. Over SSH that only works while sign-in with a password is switched on: see Remote sign-in (SSH) in the menu."
    else text="$name has no password yet: P sets one."; fi
    case $admin in
        yes)
            if [ "$pw_set" = 1 ]; then text+=' Administrator: yes.'
            else text+=' Administrator: yes - but sudo asks for the password, so that only works once one is set.'; fi
            ;;
        failed)
            cl_note WARN 'Added, but not an administrator' "The account $name was added. Home folder: $home." "$text" \
                "The administrator rights could not be given. S tries it again. $U_SAID"
            return 0
            ;;
        none) text+=' Administrator: no. The toolbox cannot change that on this computer (it has no group sudo, or the command gpasswd is missing).' ;;
        *) text+=' Administrator: no (S changes that).' ;;
    esac
    cl_note OK 'Added' "The account $name was added. Home folder: $home." "$text"
    return 0
}

cl_users_password() {
    # P: a new password for one person. Never for root.
    local i name word detail extra='' own='' undo
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have chpasswd || { cl_users_no_tool chpasswd; return 0; }
    cl_users_pick 'Set a password - for whom?' || return 0
    i=$U_PICKED
    name=${U_NAME[i]}
    cl_users_allowed password "$i" || return 0
    cl_users_pw_word "$i"
    word=$CL_OUT
    undo='This is not listed under "Put it back". To undo: L locks the account, or P sets another password.'
    case ${U_KIND[i]}:${U_PW[i]} in
        lockedhash:*)
            detail='You type the new password twice. It replaces the password this account had before the lock.'
            undo='This cannot be put back: the old password is gone. To undo: set another password with P.'
            ;;
        *:has)
            detail='You type the new password twice. The password this account has now stops working at once.'
            undo='This cannot be put back: the old password is gone. To undo: set another password with P.'
            ;;
        *:none) detail='You type the new password twice. This account has an empty password now; afterwards signing in needs the new one.' ;;
        nohash:*) detail='You type the new password twice. This account has no password yet.' ;;
        *) detail='You type the new password twice. This account has no usable password now.' ;;
    esac
    if [ "${U_EXPIRED[i]}" = 1 ]; then extra='The account is locked, and a new password does not unlock it: use L afterwards.'
    elif [ "$word" = 'locked' ]; then extra="The password of this account is locked at the moment. The new password works at once: $name can sign in with it."; fi
    [ "$name" = "$CL_PERSON" ] && own='This is your own account: from now on you need the new password to sign in and for sudo.'
    cl_users_join "$extra" "$own"
    cl_confirm "Set a new password for $name?" "$detail" "$CL_OUT" "$undo" || return 0
    CL_RC=0
    if ! cl_set_password "$name"; then
        cl_users_pw_why
        [ -z "$CL_OUT" ] || cl_note FAIL 'Password not set' "The system did not take the new password: $CL_OUT" "For $name everything is as it was before."
        return 0
    fi
    if cl_users_trial; then cl_users_trial_note; return 0; fi
    cl_users_state "$name"
    if [ "$U_ST_PW" != 'has' ] && [ "$U_ST_PW" != 'unknown' ]; then
        cl_note FAIL 'Password not set' "The system took the command, but $name still has no usable password. The step is in the log (Toolbox > What the toolbox did)."
        return 0
    fi
    if [ "$U_ST_EXPIRED" = 1 ]; then
        cl_note OK 'Password set' "$name has a new password. The account itself is still locked, so nobody can sign in to it yet: L unlocks it."
    elif [ "$word" = 'locked' ]; then
        cl_note OK 'Password set' "$name has a new password. The password was locked before; with the new one $name can sign in with a password again."
    elif [ "$word" = 'not set' ]; then
        cl_note OK 'Password set' "$name has a password now and can sign in with it. Before, the account had none."
    elif [ "$word" = 'EMPTY' ]; then
        cl_note OK 'Password set' "$name has a password now. The empty password is gone: signing in needs the new one."
    else
        cl_note OK 'Password set' "$name signs in with the new password from now on. The old one no longer works." "$own"
    fi
    return 0
}

cl_users_admin() {
    # S: administrator rights on or off = member of the group sudo or not.
    local i name extra='' file='' other=''
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have gpasswd || { cl_users_no_tool gpasswd; return 0; }
    if [ "$U_MAINGRP" != 'sudo' ]; then
        cl_note INFO 'Not possible on this computer' 'This computer has no group called sudo, and that group is how the toolbox gives administrator rights. Nothing was changed.'
        return 0
    fi
    cl_users_pick 'Administrator rights on or off - for whom?' || return 0
    i=$U_PICKED
    name=${U_NAME[i]}
    [ -n "${U_OTHER[i]}" ] && other="This account is also in the group ${U_OTHER[i]}, which usually gives administrator rights too; the toolbox leaves that group alone."

    if [ "${U_ADMIN[i]}" = 1 ]; then
        cl_users_allowed demote "$i" || return 0
        [ -n "${U_FILE[i]}" ] && file="Careful: a settings file of sudo (${U_FILE[i]}) names this account directly. What it gives stays: the toolbox never changes such files."
        cl_users_join "$file" "$other"
        extra=$CL_OUT
        cl_confirm "$name is an administrator now. Take the administrator rights away?" \
            'Then this person can no longer run commands as root with sudo. The account, its password and its files stay. It takes effect at the next sign-in: a session that is open now keeps the rights until it is closed.' \
            "$extra" \
            'This is not listed under "Put it back". To undo: S again.' || return 0
        cl_run gpasswd -d "$name" sudo
        cl_users_said
        if [ "$U_RC" -ne 0 ] || { ! cl_users_trial && cl_users_in_sudo "$name"; }; then
            cl_note FAIL 'Not changed' "$name could not be taken out of the group sudo and is still an administrator." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
            return 0
        fi
        if cl_users_trial; then cl_users_trial_note; return 0; fi
        cl_note OK 'Administrator rights taken away' "$name is no longer in the group sudo. It takes effect at the next sign-in: a session that is open now keeps the rights until it is closed." "$extra" 'To undo: S again.'
        return 0
    fi

    if [ -n "$other" ]; then
        cl_note INFO 'Nothing to switch here' "$name is not in the group sudo, but in the group ${U_OTHER[i]}, which usually gives administrator rights too. The toolbox only switches the group sudo and leaves that one alone. Nothing was changed."
        return 0
    fi
    cl_users_allowed promote "$i" || return 0
    if [ "${U_PW[i]}" = 'none' ] || [ "${U_KIND[i]}" = 'empty' ]; then
        # an administrator with an empty password would hand the rights of root to everybody
        if [ "${U_LOCKED[i]}" = 1 ]; then extra="$name has an EMPTY password. The account is locked at the moment, but once it is unlocked anybody could sign in to it without typing a password - and, with administrator rights, do everything on this computer."
        else extra="$name has an EMPTY password: anybody can sign in to this account without typing one. With administrator rights, anybody could then do everything on this computer."; fi
        cl_note INFO 'Not changed: the password is empty' "$extra" 'Set a password first (P), then do this again. Nothing was changed.'
        return 0
    fi
    cl_users_pw_word "$i"
    case $CL_OUT in
        'not set') extra='This account has no password yet, and sudo asks for it: set one with P as well, or the rights are of no use.' ;;
        'locked') extra='This account is locked at the moment. The rights count once it is unlocked (L).' ;;
    esac
    [ -n "${U_FILE[i]}" ] && file="A settings file of sudo (${U_FILE[i]}) names this account directly already. What it gives stays as it is: the toolbox never changes such files."
    cl_users_join "$extra" "$file"
    extra=$CL_OUT
    cl_confirm "$name is not an administrator now. Give this person administrator rights?" \
        "Then $name may run commands as root with sudo, after typing their own password - and so can change everything on this computer, other people's accounts included. It takes effect at the next sign-in." \
        "$extra" \
        'This is not listed under "Put it back". To undo: S again.' || return 0
    cl_run gpasswd -a "$name" sudo
    cl_users_said
    if [ "$U_RC" -ne 0 ] || { ! cl_users_trial && ! cl_users_in_sudo "$name"; }; then
        cl_note FAIL 'Not changed' "$name could not be put into the group sudo and is still not an administrator." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
        return 0
    fi
    if cl_users_trial; then cl_users_trial_note; return 0; fi
    cl_note OK 'Administrator rights given' "$name is in the group sudo now and may run commands as root with sudo. It takes effect at the next sign-in." "$extra" 'To undo: S again.'
    return 0
}

cl_users_lock() {
    # L: lock an account (no sign-in at all, nothing is deleted) or unlock it again.
    local i name extra='' kind nopw=0 pw_set=0
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have usermod || { cl_users_no_tool usermod; return 0; }
    cl_users_pick 'Lock or unlock - whom?' || return 0
    i=$U_PICKED
    name=${U_NAME[i]}

    if [ "${U_LOCKED[i]}" != 1 ]; then
        cl_users_allowed lock "$i" || return 0
        if [ "${U_NOW[i]}" != 0 ] && [ "${U_NOW[i]}" != '?' ]; then
            extra="$name is signed in right now. That session is NOT ended: it goes on until it is closed or the computer is restarted."
        else
            extra='Sessions and programs of this account that are running now are NOT ended: they go on until they are closed or the computer is restarted.'
        fi
        [ "${U_ADMIN[i]}" = 1 ] && extra+=' The account stays in the list of administrators, but cannot use that while it is locked.'
        cl_confirm "Lock the account $name?" \
            'Then nobody can sign in to this account any more: not with a password and not with a key (SSH). Nothing is deleted: the account, the home folder and all files stay.' \
            "$extra" \
            'This is not listed under "Put it back". To undo: L again unlocks the account.' || return 0
        cl_run usermod -L -e 1 "$name"
        cl_users_said
        if [ "$U_RC" -eq 0 ] && ! cl_users_trial; then
            cl_users_state "$name"
            [ "$U_ST_EXPIRED" = 1 ] || U_RC=1
        fi
        if [ "$U_RC" -ne 0 ]; then
            cl_note FAIL 'Not locked' "The account $name could not be locked." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
            return 0
        fi
        if cl_users_trial; then cl_users_trial_note; return 0; fi
        cl_note OK 'Locked' "Nobody can sign in as $name any more, neither with a password nor with a key. The account and all its files are still there." "$extra" 'To undo: L again unlocks the account.'
        return 0
    fi

    cl_users_allowed unlock "$i" || return 0
    kind=${U_KIND[i]}
    if [ "$kind" = 'empty' ] || [ "${U_PW[i]}" = 'none' ]; then
        cl_note INFO 'Not unlocked: the password is empty' "The account $name is locked, and its password is EMPTY. Unlocked, anybody could sign in to it without typing a password." 'Set a password first (P) - the account stays locked while you do. Then unlock it with L. Nothing was changed.'
        return 0
    fi
    if [ "$kind" = 'nohash' ]; then
        extra='This account has no password. After unlocking you are asked whether to set one; without a password it can only be used with a key (SSH).'
    elif [ "${U_EXPIRED[i]}" = 1 ]; then
        extra="Then $name can sign in again, the same way as before the lock."
    else
        extra="Only the password of this account is locked. Afterwards $name can sign in with that password again."
    fi
    cl_confirm "$name is locked. Unlock the account?" "$extra" \
        'This is not listed under "Put it back". To undo: L again locks the account.' || return 0
    if [ "$kind" = 'nohash' ]; then
        # there is no password to switch on again (usermod -U would refuse): only the lock on the account is lifted
        cl_run usermod -e '' "$name"
    else
        cl_run usermod -U -e '' "$name"
    fi
    cl_users_said
    if cl_users_trial; then
        [ "$kind" = 'nohash' ] && nopw=1
    else
        cl_users_state "$name"
        if [ "$U_ST_EXPIRED" = 1 ] && [ "$kind" != 'nohash' ]; then
            # the account is still closed (the system may refuse to switch a password on that is not there, and then
            # does nothing at all): lift the lock on the account by itself
            cl_run usermod -e '' "$name"
            cl_users_said
            cl_users_state "$name"
        fi
        if [ "$U_ST_EXPIRED" = 1 ] || [ "$U_ST_KIND" = 'lockedhash' ]; then
            cl_note FAIL 'Not unlocked' "The account $name could not be unlocked." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
            return 0
        fi
        case $U_ST_PW in
            locked) nopw=1 ;;
            none)
                cl_note WARN 'Unlocked - with an empty password' "$name can sign in again, and the password of this account is empty: anybody can sign in to it without typing one. P sets a password."
                return 0
                ;;
            *)
                cl_note OK 'Unlocked' "$name can sign in again, the same way as before the lock." 'To undo: L again locks the account.'
                return 0
                ;;
        esac
    fi
    if [ "$nopw" = 1 ] && cl_confirm "$name is unlocked, but has no password. Set one now?" 'Without a password this account can only be used with a key (SSH). You can also set it later with P.'; then
        CL_RC=0
        if cl_set_password "$name"; then
            pw_set=1
        else
            cl_users_pw_why
            [ -z "$CL_OUT" ] || cl_note FAIL 'Password not set' "The system did not take the new password: $CL_OUT"
        fi
    fi
    if cl_users_trial; then cl_users_trial_note; return 0; fi
    if [ "$pw_set" = 1 ]; then
        cl_note OK 'Unlocked' "$name can sign in again, with the new password." 'To undo: L again locks the account.'
    else
        cl_note OK 'Unlocked' "The lock is off, but $name has no password: until P sets one, the account can only be used with a key (SSH)." 'To undo: L again locks the account.'
    fi
    return 0
}

cl_users_deluser_conf() {
    # Is this computer set up to delete files whenever an account is removed? (settings of the deluser command)
    # -> U_DEL_HOME=1: always the home folder, U_DEL_ALL=1: every file of the account, wherever it is;
    #    U_DEL_HOME_IN, U_DEL_ALL_IN: the settings file that says so (for the note).
    # Read the way deluser reads it: first /etc/adduser.conf, then /etc/deluser.conf, the later line wins; the name
    # in any case, the value with or without quotes, and every value except nothing and 0 switches the setting on.
    local file key value
    U_DEL_HOME=0
    U_DEL_ALL=0
    U_DEL_HOME_IN=$U_DELUSER_CONF
    U_DEL_ALL_IN=$U_DELUSER_CONF
    for file in "$U_ADDUSER_CONF" "$U_DELUSER_CONF"; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        while IFS= read -r value || [ -n "$value" ]; do
            [[ $value == *=* ]] || continue
            cl_trim "${value%%=*}"
            key=${CL_OUT^^}
            case $key in REMOVE_HOME | REMOVE_ALL_FILES) ;; *) continue ;; esac
            value=${value#*=}
            value=${value#"${value%%[![:space:]]*}"}
            if [[ $value == \"*\" ]] || [[ $value == \'*\' ]]; then value=${value:1:${#value}-2}; fi
            case $value in
                '' | 0) if [ "$key" = 'REMOVE_HOME' ]; then U_DEL_HOME=0; else U_DEL_ALL=0; fi ;;
                *) if [ "$key" = 'REMOVE_HOME' ]; then U_DEL_HOME=1; U_DEL_HOME_IN=$file; else U_DEL_ALL=1; U_DEL_ALL_IN=$file; fi ;;
            esac
        done <"$file"
    done
    return 0
}

cl_users_mounted_in() {
    # cl_users_mounted_in FOLDER - 0 when another disk or a network share is attached (mounted) at that folder or
    # anywhere inside it, or when the toolbox cannot tell. The system command that deletes a home folder does not
    # stop at such a place: it would delete the files on that disk or share as well. 1 when nothing is attached.
    local folder=$1 real dev point rest text piece
    [ -r "$U_MOUNTS" ] || return 0
    # the list names every place by its real path. When a folder above this one is only a pointer to another place
    # (a link, like /home -> /data/home), the same folder is listed under that other name: look for both names
    cl_read readlink -f -- "$folder" || return 0
    real=$CL_OUT
    [[ $real == /* ]] || return 0
    while read -r dev point rest; do
        # the list writes a space, a tab, a line end and a backslash in a name as \040 \011 \012 \134
        if [[ $point == *\\* ]]; then
            text=$point
            point=''
            while [[ $text == *\\* ]]; do
                point+=${text%%\\*}
                text=${text#*\\}
                if [[ $text =~ ^[0-7]{3} ]]; then
                    printf -v piece '%b' "\\0${text:0:3}"
                    point+=$piece
                    text=${text:3}
                else
                    point+='\'
                fi
            done
            point+=$text
        fi
        if [ "$point" = "$folder" ] || [[ $point == "$folder"/* ]]; then return 0; fi
        if [ "$point" = "$real" ] || [[ $point == "$real"/* ]]; then return 0; fi
    done <"$U_MOUNTS"
    return 1
}

cl_users_remove() {
    # D: remove an account. Two separate questions: the account, then the home folder.
    local i name uid full home text undo folder='none' delete=0 value other skip file='' why
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_have deluser || { cl_users_no_tool deluser; return 0; }
    cl_users_pick 'Remove a person - whom?' || return 0
    i=$U_PICKED
    name=${U_NAME[i]}
    uid=${U_UID[i]}
    home=${U_HOME[i]}
    cl_users_allowed remove "$i" || return 0
    cl_clean "$home"
    if [ "$CL_OUT" != "$home" ]; then
        cl_note INFO 'Not removed' "The home folder of $name has a name with characters that the toolbox does not work with. Nothing was changed."
        return 0
    fi
    if cl_users_busy "$i"; then
        cl_note INFO 'Not removed' "$U_WHY" \
            "An account is only removed while nothing of it is running. Ask $name to sign out, then try again. If that is not possible: L locks the account now, and after the next restart of the computer nothing of it is running any more." \
            'Nothing was changed.'
        return 0
    fi
    cl_users_deluser_conf
    if [ "$U_DEL_ALL" = 1 ]; then
        cl_note INFO 'Not removed' "This computer is set up to delete every file of an account that is removed, wherever the file is (the setting REMOVE_ALL_FILES in $U_DEL_ALL_IN). The toolbox only ever deletes a home folder, and only when you say so. So it does not remove accounts on this computer." 'Nothing was changed.'
        return 0
    fi

    # the home folder: only the usual one of this account is ever offered for deleting
    #   usual = deleted when the person says so, odd and mount = always stays (the question says why),
    #   none = there is none
    if [ -n "$home" ] && { [ -e "$home" ] || [ -L "$home" ]; }; then
        folder='odd'
        if [ "$home" = "$U_HOMEBASE/$name" ] && [ -d "$home" ] && [ ! -L "$home" ]; then
            # no other account may live in the same folder or in a folder inside it (a list of accounts that cannot
            # be read counts as "somebody does")
            if cl_read getent passwd && [ -n "$CL_OUT" ]; then
                folder='usual'
                while IFS=: read -r other skip skip skip skip value skip; do
                    [ "$other" != "$name" ] || continue
                    if [ "$value" = "$home" ] || [[ $value == "$home"/* ]]; then folder='odd'; fi
                done <<<"$CL_OUT"
            fi
            # and no other disk and no network share may be attached inside it: deleting would go on into that
            if [ "$folder" = 'usual' ] && cl_users_mounted_in "$home"; then folder='mount'; fi
        fi
    fi
    why='not the usual place, shared with another account, or not a plain folder'
    [ "$folder" != 'mount' ] || why='another disk or a network share is attached at this folder or inside it, and deleting the folder would delete the files on that as well'
    if [ "$U_DEL_HOME" = 1 ] && { [ "$folder" = 'odd' ] || [ "$folder" = 'mount' ]; }; then
        cl_note INFO 'Not removed' "This computer is set up to delete the home folder of every account that is removed (the setting REMOVE_HOME in $U_DEL_HOME_IN). The home folder of $name is $home, and that is not a folder the toolbox deletes ($why)." 'Nothing was changed.'
        return 0
    fi
    undo='To undo: A adds the account again, with a new password.'
    case $folder in
        usual)
            text="Yes removes the account. One more question comes first: whether the home folder $home is deleted too or kept."
            undo='To undo: A adds the account again, with a new password - and with the old files only if the folder is kept.'
            ;;
        odd | mount) text="The home folder is $home. That is not a folder the toolbox deletes ($why): it stays as it is, with all its files." ;;
        *) text='This account has no home folder on this computer, so no files are touched.' ;;
    esac
    cl_users_cell 50 "${U_FULL[i]}"
    cl_trim "$CL_OUT"
    full='After this nobody can sign in to this account, and the name is gone from this computer.'
    [ -z "$CL_OUT" ] || full="Full name: $CL_OUT"$'\n'"$full"
    cl_confirm "Remove the account $name?" "$full" "$text" \
        "This cannot be put back with \"Put it back\". $undo" || return 0

    if [ "$folder" = 'usual' ]; then
        if cl_confirm "Also delete the folder $home with all its files? This cannot be undone." \
            'Yes: the account is removed, and the folder with everything in it is deleted for good.' \
            'No: the account is removed, and the folder stays where it is with all its files.' \
            'The account is removed with Y and with N; only the folder depends on this answer. Esc stops here, and nothing is removed.'; then
            delete=1
        elif [ "$CL_ESC" = 1 ]; then
            cl_note INFO 'Not removed' 'You left the question with Esc. Nothing was changed.'
            return 0
        fi
    fi
    if [ "$delete" = 0 ] && [ "$folder" = 'usual' ] && [ "$U_DEL_HOME" = 1 ]; then
        # "keep the folder" cannot be promised here
        cl_note INFO 'Not removed' "This computer is set up to delete the home folder of every account that is removed (the setting REMOVE_HOME in $U_DEL_HOME_IN). So the toolbox cannot remove $name and keep the folder $home." 'Nothing was changed.'
        return 0
    fi
    # look once more: the questions took time
    if cl_users_busy "$i"; then
        cl_note INFO 'Not removed' "$U_WHY" 'An account is only removed while nothing of it is running.' 'Nothing was changed.'
        return 0
    fi
    if [ "$delete" = 1 ] && cl_users_mounted_in "$home"; then
        cl_note INFO 'Not removed' "In the meantime another disk or a network share was attached at or inside the folder $home. Deleting the folder would delete the files on that as well, so the toolbox stopped." 'Nothing was changed.'
        return 0
    fi

    if [ "$delete" = 1 ]; then
        cl_busy "Removing $name and the folder $home..."
        cl_run -t 900 deluser --remove-home "$name"
    else
        cl_busy "Removing $name..."
        cl_run deluser "$name"
    fi
    cl_users_said
    if cl_users_trial; then cl_users_trial_note; return 0; fi
    if cl_users_exists "$name"; then
        if [ "$delete" = 1 ] && [ ! -e "$home" ]; then
            cl_note FAIL 'Not removed' "The account $name is still there. Careful: its folder $home is deleted already." "$U_SAID" \
                'What to do: try D again. If a program of this account was in the way, end it or restart the computer first. The step is in the log (Toolbox > What the toolbox did).'
        elif [ "$delete" = 1 ]; then
            cl_note FAIL 'Not removed' "The account $name could not be removed. Look into its folder $home: the system may have deleted files in it already." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
        else
            cl_note FAIL 'Not removed' "The account $name could not be removed." "$U_SAID" 'The step is in the log (Toolbox > What the toolbox did).'
        fi
        return 0
    fi
    [ -n "${U_FILE[i]}" ] && file="A settings file of sudo (${U_FILE[i]}) still names this account. The toolbox never changes such files: an account of the same name that is added later gets those rights again."
    case $folder in
        usual)
            if [ "$delete" = 1 ] && [ -e "$home" ]; then
                cl_note WARN 'Removed, but the folder is still there' "The account $name was removed. The folder $home could not be deleted completely; what is left of it is still there." "$U_SAID" "$file"
            elif [ "$delete" = 1 ]; then
                cl_note OK 'Removed' "The account $name was removed, and the folder $home was deleted with all its files." "$file"
            else
                cl_note OK 'Removed' "The account $name was removed. The folder $home was kept with all its files." \
                    "The files in it still carry the number of the removed account ($uid). A new account could get that number later and would then own them, so do not leave the folder there for long. A new account called $name takes the folder over." "$file"
            fi
            ;;
        odd | mount) cl_note OK 'Removed' "The account $name was removed. Its home folder $home was not touched." "$file" ;;
        *) cl_note OK 'Removed' "The account $name was removed." "$file" ;;
    esac
    return 0
}

cl_job_users() {
    while :; do
        cl_busy 'Reading the accounts of this computer...'
        cl_users_read
        cl_users_page
        cl_page_show 'A add   P password   S admin on/off   L lock/unlock   D remove   Esc back' 'APSLD'
        case $CL_KEY in
            A) cl_users_add ;;
            P) cl_users_password ;;
            S) cl_users_admin ;;
            L) cl_users_lock ;;
            D) cl_users_remove ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 65-disk.sh - Disk space: how full the file systems are, which of them could be larger
# (the disk was made larger in the lab platform, or the installer left part of it unused),
# one key that grows a file system, one that looks for a new disk size, the biggest folders.
#
# Grown here: ext4 / ext3 / ext2 and xfs, directly on a partition or on LVM whose volume
# group has exactly one physical volume that is a partition. Everything else is refused in
# plain words and left alone.
# Never done here: making anything smaller, deleting, formatting, making partitions.
#
# D_SYS is where the kernel lists the disks and partitions. A test run can point it at a
# copy (D_SYS=/some/folder in front of the command); nobody else needs to set it.
# ======================================================================================

D_SYS="${D_SYS:-/sys/class/block}"
D_MIB=1048576
D_MIN_GAIN=4194304
D_MIN_FS_GAP=16777216
D_OK_FS=0
D_OK_BLK=0
D_LVM='none'
D_GROWPART=0
D_GP=(growpart)
D_PG_GAIN=0
D_PG_EST=0
D_PG_WHY='unknown'
declare -A D_KV=()
declare -A D_PG=()
D_F=()
D_DISKS=()
D_FS_MNT=()
D_FS_SRC=()
D_FS_TYPE=()
D_FS_SIZE=()
D_FS_USED=()
D_FS_AVAIL=()
D_FS_PCT=()
D_FS_STATE=()
D_FS_GAIN=()
D_FS_WHERE=()
D_FS_WHY=()
D_FS_PLAN=()
D_FS_ALT=()
D_FS_ALTGAIN=()
D_FS_EST=()
D_FS_PGAIN=()
D_FS_DEV=()
D_FS_DISK=()
D_FS_PART=()
D_FS_PNUM=()
D_FS_PV=()
D_FS_VG=()
D_FS_LV=()
D_FS_OTHERS=()
D_B_NAME=()
D_B_KNAME=()
D_B_PK=()
D_B_MM=()
D_B_SIZE=()
D_B_TYPE=()
D_B_FSTYPE=()
declare -A D_B_FIRST=()
declare -A D_B_PARENTS=()
declare -A D_B_OF_MM=()
D_PV_NAME=()
D_PV_VG=()
D_PV_SIZE=()
D_PV_DEVSIZE=()
D_PV_PESTART=()
D_PV_EXT=()
D_VG_NAME=()
D_VG_FREE=()
D_VG_PVS=()
D_LV_VG=()
D_LV_SIZE=()
D_LV_PATH=()
D_LV_ATTR=()
D_LV_KNAME=()

# ---- small helpers --------------------------------------------------------------------

cl_disk_num() {
    # cl_disk_num TEXT -> CL_OUT: the whole number in TEXT ("  40797995008B" -> 40797995008). 1 and '' when it is not one.
    local text=$1
    cl_trim "$text"
    text=${CL_OUT%B}
    if [[ $text =~ ^[0-9]{1,18}$ ]]; then CL_OUT=$((10#$text)); return 0; fi
    CL_OUT=''
    return 1
}

cl_disk_short() {
    # cl_disk_short TEXT WIDTH -> CL_OUT: the text without control characters, cut to WIDTH (with ... at the end)
    local width=$2
    cl_clean "$1"
    if [ "${#CL_OUT}" -gt "$width" ]; then CL_OUT="${CL_OUT:0:width-3}..."; fi
}

cl_disk_unescape() {
    # cl_disk_unescape TEXT -> CL_OUT: lsblk -P writes a special character as \x followed by two hex digits
    # ("my\x20disk"); this turns each of them back into the character, from left to right, once.
    local text=$1 out='' pre rest ch
    while [[ $text == *\\x[0-9A-Fa-f][0-9A-Fa-f]* ]]; do
        pre=${text%%\\x[0-9A-Fa-f][0-9A-Fa-f]*}
        rest=${text:${#pre}}
        printf -v ch '%b' "${rest:0:4}"
        out+=$pre$ch
        text=${rest:4}
    done
    CL_OUT=$out$text
}

cl_disk_pairs() {
    # cl_disk_pairs LINE -> D_KV: the values of one line of NAME="value" pairs, as lsblk -P prints them.
    # A name like MAJ:MIN is kept as MAJ_MIN. Nothing of the line is run.
    local line=$1 key value
    D_KV=()
    while [[ $line =~ ^[[:space:]]*([A-Za-z0-9_:%-]+)=\"([^\"]*)\"(.*)$ ]]; do
        key=${BASH_REMATCH[1]}
        value=${BASH_REMATCH[2]}
        line=${BASH_REMATCH[3]}
        key=${key//[:%-]/_}
        if [[ $value == *\\x* ]]; then cl_disk_unescape "$value"; value=$CL_OUT; fi
        D_KV[$key]=$value
    done
}

cl_disk_fields() {
    # cl_disk_fields LINE -> D_F: the fields of one line of an LVM list (with | between them, or with spaces)
    local line=$1 i
    D_F=()
    if [[ $line == *'|'* ]]; then IFS='|' read -ra D_F <<<"$line"; else read -ra D_F <<<"$line"; fi
    for i in "${!D_F[@]}"; do
        cl_trim "${D_F[i]}"
        D_F[i]=$CL_OUT
    done
}

cl_disk_sys() {
    # cl_disk_sys DEVICE FILE -> CL_OUT: the number the kernel keeps in /sys/class/block/DEVICE/FILE (1 and '' when
    # there is none). "size" and "start" there are always counted in pieces of 512 bytes.
    local path="$D_SYS/$1/$2" line=''
    CL_OUT=''
    [ -n "$1" ] && [ -r "$path" ] || return 1
    IFS= read -r line <"$path" 2>/dev/null || [ -n "$line" ] || return 1
    cl_disk_num "$line"
}

cl_disk_row() {
    # cl_disk_row DEVICE-PATH -> CL_OUT: the number of that device's line in D_B_* (1 and '' when it is not there).
    # The path is followed to the kernel's own name (/dev/mapper/ubuntu--vg-ubuntu--lv -> dm-0); a name is never
    # taken apart.
    local path=$1 name real
    CL_OUT=''
    [[ $path == /dev/?* ]] || return 1
    name=${path#/dev/}
    name=${name//\//!}
    if [ -n "${D_B_FIRST[$name]:-}" ]; then CL_OUT=${D_B_FIRST[$name]}; return 0; fi
    cl_read readlink -f -- "$path"
    real=$CL_OUT
    CL_OUT=''
    [[ $real == /dev/?* ]] || return 1
    name=${real#/dev/}
    name=${name//\//!}
    [ -n "${D_B_FIRST[$name]:-}" ] || return 1
    CL_OUT=${D_B_FIRST[$name]}
    return 0
}

cl_disk_find() {
    # cl_disk_find MOUNTPOINT -> CL_OUT: the number of that file system in D_FS_* (1 when it is not in the list)
    local f
    CL_OUT=''
    for f in "${!D_FS_MNT[@]}"; do
        if [ "${D_FS_MNT[f]}" = "$1" ]; then CL_OUT=$f; return 0; fi
    done
    return 1
}

cl_disk_join() {
    # cl_disk_join TEXT... -> CL_OUT: "a", "a and b", "a, b and c"
    local out='' n=$# i=0 text
    for text in "$@"; do
        i=$((i + 1))
        if [ "$i" -eq 1 ]; then out=$text
        elif [ "$i" -eq "$n" ]; then out+=" and $text"
        else out+=", $text"; fi
    done
    CL_OUT=$out
}

cl_disk_said() {
    # cl_disk_said TEXT [ROWS] -> CL_OUT: what a command printed, made fit for a message box: its last lines that
    # say something (three at most, and not more than ROWS rows of a box in an 80 column window - six when not
    # given), without control characters, each cut to 120 characters. All of it is in the log.
    local text=$1 max=${2:-6} line out='' i rows=0 count=0
    local -a keep=()
    while IFS= read -r line; do
        cl_clean "$line"
        cl_trim "$CL_OUT"
        line=$CL_OUT
        [ -n "$line" ] || continue
        case $line in 'File descriptor '*' leaked on '*) continue ;; esac
        keep+=("${line:0:120}")
    done <<<"$text"
    for ((i = ${#keep[@]} - 1; i >= 0 && count < 3; i--)); do
        cl_wrap 62 "${keep[i]}"
        [ $((rows + ${#CL_WRAPPED[@]})) -le "$max" ] || break
        rows=$((rows + ${#CL_WRAPPED[@]}))
        count=$((count + 1))
        out="${keep[i]}${out:+$'\n'}$out"
    done
    [ -n "$out" ] || out='(it printed nothing)'
    CL_OUT=$out
}

# ---- reading (changes nothing) --------------------------------------------------------

cl_disk_read_blk() {
    # The disks, partitions and LVM volumes of this computer and what each one sits on -> D_B_*
    local line name kname pk n
    D_B_NAME=(); D_B_KNAME=(); D_B_PK=(); D_B_MM=(); D_B_SIZE=(); D_B_TYPE=(); D_B_FSTYPE=()
    D_B_FIRST=(); D_B_PARENTS=(); D_B_OF_MM=(); D_OK_BLK=0
    cl_read lsblk -b -P -o NAME,KNAME,PKNAME,MAJ:MIN,SIZE,TYPE,FSTYPE,MOUNTPOINT
    # an lsblk that does not know one of these columns prints nothing: ask for the ones every lsblk has
    [ -n "$CL_OUT" ] || cl_read lsblk -b -P -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,PKNAME
    [ -n "$CL_OUT" ] || return 0
    while IFS= read -r line; do
        cl_disk_pairs "$line"
        name=${D_KV[NAME]:-}
        [ -n "$name" ] || continue
        kname=${D_KV[KNAME]:-}
        if [ -z "$kname" ]; then
            # without the kernel's own name: it is the name itself, except for LVM and other mapped devices
            kname=$name
            if [ ! -e "$D_SYS/$kname" ]; then
                cl_read readlink -f -- "/dev/mapper/$name"
                case $CL_OUT in /dev/?*) kname=${CL_OUT#/dev/} ;; *) kname=$name ;; esac
            fi
        fi
        pk=${D_KV[PKNAME]:-}
        n=${#D_B_NAME[@]}
        cl_disk_num "${D_KV[SIZE]:-}"
        D_B_NAME+=("$name"); D_B_KNAME+=("$kname"); D_B_PK+=("$pk"); D_B_MM+=("${D_KV[MAJ_MIN]:-}")
        D_B_SIZE+=("${CL_OUT:-0}"); D_B_TYPE+=("${D_KV[TYPE]:-}"); D_B_FSTYPE+=("${D_KV[FSTYPE]:-}")
        [ -n "${D_B_FIRST[$kname]:-}" ] || D_B_FIRST[$kname]=$n
        if [ -n "$pk" ] && [[ " ${D_B_PARENTS[$kname]:-} " != *" $pk "* ]]; then
            D_B_PARENTS[$kname]="${D_B_PARENTS[$kname]:+${D_B_PARENTS[$kname]} }$pk"
        fi
        if [ -n "${D_KV[MAJ_MIN]:-}" ] && [ -z "${D_B_OF_MM[${D_KV[MAJ_MIN]}]:-}" ]; then D_B_OF_MM[${D_KV[MAJ_MIN]}]=$n; fi
    done <<<"$CL_OUT"
    [ "${#D_B_NAME[@]}" -gt 0 ] && D_OK_BLK=1
    return 0
}

cl_disk_lvm_list() {
    # cl_disk_lvm_list COMMAND FIELDS FEWER_FIELDS -> CL_OUT: one line per item. First with | between the fields
    # and plain numbers; when this LVM does not know one of the fields, the short list that every LVM prints.
    if cl_read "$1" --noheadings --units b --nosuffix --separator '|' -o "$2"; then return 0; fi
    cl_read "$1" --noheadings --units b -o "$3"
}

cl_disk_read_lvm() {
    # LVM, when this computer uses it: physical volumes, volume groups, logical volumes -> D_PV_*, D_VG_*, D_LV_*
    # D_LVM: none (not used here) | ok | fail (used, but its programs are missing or gave no answer)
    local b used=0 line kname
    D_LVM='none'
    D_PV_NAME=(); D_PV_VG=(); D_PV_SIZE=(); D_PV_DEVSIZE=(); D_PV_PESTART=(); D_PV_EXT=()
    D_VG_NAME=(); D_VG_FREE=(); D_VG_PVS=()
    D_LV_VG=(); D_LV_SIZE=(); D_LV_PATH=(); D_LV_ATTR=(); D_LV_KNAME=()
    for b in "${!D_B_TYPE[@]}"; do
        if [ "${D_B_TYPE[b]}" = 'lvm' ] || [ "${D_B_FSTYPE[b]}" = 'LVM2_member' ]; then used=1; break; fi
    done
    [ "$used" = 1 ] || return 0
    D_LVM='fail'

    cl_disk_lvm_list pvs 'pv_name,vg_name,pv_size,pv_free,dev_size,pe_start,vg_extent_size' 'pv_name,vg_name,pv_size,pv_free,dev_size' || return 0
    while IFS= read -r line; do
        cl_disk_fields "$line"
        # a physical volume that belongs to no volume group has an empty second field
        if [[ $line != *'|'* ]] && [ "${#D_F[@]}" -eq 4 ]; then D_F=("${D_F[0]}" '' "${D_F[1]}" "${D_F[2]}" "${D_F[3]}"); fi
        [ "${#D_F[@]}" -ge 5 ] && [ -n "${D_F[0]}" ] || continue
        D_PV_NAME+=("${D_F[0]}"); D_PV_VG+=("${D_F[1]}")
        cl_disk_num "${D_F[2]}"; D_PV_SIZE+=("$CL_OUT")
        cl_disk_num "${D_F[4]}"; D_PV_DEVSIZE+=("$CL_OUT")
        cl_disk_num "${D_F[5]:-}"; D_PV_PESTART+=("$CL_OUT")
        cl_disk_num "${D_F[6]:-}"; D_PV_EXT+=("$CL_OUT")
    done <<<"$CL_OUT"

    cl_disk_lvm_list vgs 'vg_name,vg_size,vg_free,pv_count' 'vg_name,vg_size,vg_free' || return 0
    while IFS= read -r line; do
        cl_disk_fields "$line"
        [ "${#D_F[@]}" -ge 3 ] && [ -n "${D_F[0]}" ] || continue
        D_VG_NAME+=("${D_F[0]}")
        cl_disk_num "${D_F[2]}"; D_VG_FREE+=("${CL_OUT:-0}")
        cl_disk_num "${D_F[3]:-}"; D_VG_PVS+=("$CL_OUT")
    done <<<"$CL_OUT"

    cl_disk_lvm_list lvs 'lv_name,vg_name,lv_size,lv_path,lv_attr' 'lv_name,vg_name,lv_size,lv_path' || return 0
    while IFS= read -r line; do
        cl_disk_fields "$line"
        [ "${#D_F[@]}" -ge 3 ] && [ -n "${D_F[0]}" ] || continue
        D_LV_VG+=("${D_F[1]}")
        cl_disk_num "${D_F[2]}"; D_LV_SIZE+=("${CL_OUT:-0}")
        D_LV_PATH+=("${D_F[3]:-}"); D_LV_ATTR+=("${D_F[4]:-}")
        kname=''
        if [ -n "${D_F[3]:-}" ] && cl_disk_row "${D_F[3]}"; then kname=${D_B_KNAME[CL_OUT]}; fi
        D_LV_KNAME+=("$kname")
    done <<<"$CL_OUT"
    D_LVM='ok'
    return 0
}

cl_disk_fs_add() {
    # cl_disk_fs_add SOURCE KIND SIZE USED AVAIL PERCENT MOUNTPOINT - one more line for the table, when it is a file
    # system on a disk of this computer (not memory, not the network, not a read-only image like a snap or a CD).
    # SIZE, USED and AVAIL are whole numbers (the caller has checked that); a zero in front does no harm.
    local src=$1 kind=$2 size=$((10#$3)) used=$((10#$4)) avail=$((10#$5)) pct=$6 mnt=$7
    case $src in
        /dev/?*) ;;
        *) [ "$kind" = 'zfs' ] || return 0 ;;
    esac
    if [ -z "$kind" ] && cl_disk_row "$src"; then kind=${D_B_FSTYPE[CL_OUT]}; fi
    case $kind in squashfs | iso9660 | udf | erofs | cramfs | romfs) return 0 ;; esac
    [ "$size" -gt 0 ] || return 0
    if [[ $pct =~ ^[0-9]{1,3}$ ]]; then
        pct=$((10#$pct))
    else
        pct=''
        [ $((used + avail)) -gt 0 ] && pct=$(((used * 100 + used + avail - 1) / (used + avail)))
    fi
    # a percentage that is none (numbers too large to reckon with) is left out
    if [ -n "$pct" ] && { [ "$pct" -lt 0 ] || [ "$pct" -gt 100 ]; }; then pct=''; fi
    D_FS_MNT+=("$mnt"); D_FS_SRC+=("$src"); D_FS_TYPE+=("$kind"); D_FS_SIZE+=("$size"); D_FS_USED+=("$used")
    D_FS_AVAIL+=("$avail"); D_FS_PCT+=("$pct")
    return 0
}

cl_disk_read_fs() {
    # The file systems and how full they are -> D_FS_* (sorted by where they are mounted)
    local line src kind size used avail pct mnt
    D_FS_MNT=(); D_FS_SRC=(); D_FS_TYPE=(); D_FS_SIZE=(); D_FS_USED=(); D_FS_AVAIL=(); D_FS_PCT=()
    # what cl_disk_chain works out per file system starts empty too (a file system can be gone since the last look)
    D_FS_STATE=(); D_FS_GAIN=(); D_FS_WHERE=(); D_FS_WHY=(); D_FS_PLAN=(); D_FS_ALT=(); D_FS_ALTGAIN=(); D_FS_EST=()
    D_FS_PGAIN=(); D_FS_DEV=(); D_FS_DISK=(); D_FS_PART=(); D_FS_PNUM=(); D_FS_PV=(); D_FS_VG=(); D_FS_LV=(); D_FS_OTHERS=()
    D_OK_FS=0
    # df ends with an error when one mount point cannot be read, but still lists the others: judge by what it printed
    cl_read df -l -B1 --output=source,fstype,size,used,avail,pcent,target
    if [ -n "$CL_OUT" ]; then
        D_OK_FS=1
        while IFS= read -r line; do
            read -r src kind size used avail pct mnt <<<"$line"
            [[ $size =~ ^[0-9]{1,18}$ && $used =~ ^[0-9]{1,18}$ && $avail =~ ^[0-9]{1,18}$ && $mnt == /* ]] || continue
            cl_disk_fs_add "$src" "$kind" "$size" "$used" "$avail" "${pct%\%}" "$mnt"
        done < <(printf '%s\n' "$CL_OUT" | LC_ALL=C sort -b -k7 2>/dev/null)
        return 0
    fi
    # a df that does not know these options: the list every df can print, in pieces of 1024 bytes, without the kind
    cl_read df -P -k
    [ -n "$CL_OUT" ] || return 0
    D_OK_FS=1
    while IFS= read -r line; do
        read -r src size used avail pct mnt <<<"$line"
        [[ $size =~ ^[0-9]{1,15}$ && $used =~ ^[0-9]{1,15}$ && $avail =~ ^[0-9]{1,15}$ && $mnt == /* ]] || continue
        cl_disk_fs_add "$src" '' "$((10#$size * 1024))" "$((10#$used * 1024))" "$((10#$avail * 1024))" "${pct%\%}" "$mnt"
    done < <(printf '%s\n' "$CL_OUT" | LC_ALL=C sort -b -k6 2>/dev/null)
    return 0
}

cl_disk_fs_bytes() {
    # cl_disk_fs_bytes KIND DEVICE MOUNTPOINT -> CL_OUT: how large the file system itself says it is, in bytes
    # (1 and '' when that cannot be read). df cannot say this: it leaves the file system's own bookkeeping out.
    local kind=$1 dev=$2 mnt=$3 line blocks='' bsize=''
    case $kind in
        ext2 | ext3 | ext4)
            cl_read dumpe2fs -h "$dev"
            while IFS= read -r line; do
                case $line in
                    'Block count:'*) blocks=${line#*:} ;;
                    'Block size:'*) bsize=${line#*:} ;;
                esac
            done <<<"$CL_OUT"
            ;;
        xfs)
            cl_read xfs_info "$mnt"
            while IFS= read -r line; do
                if [[ $line =~ ^data[[:space:]]*=.*bsize=([0-9]+)[[:space:]]+blocks=([0-9]+) ]]; then
                    bsize=${BASH_REMATCH[1]}
                    blocks=${BASH_REMATCH[2]}
                fi
            done <<<"$CL_OUT"
            ;;
    esac
    CL_OUT=''
    cl_disk_num "$blocks" || return 1
    blocks=$CL_OUT
    cl_disk_num "$bsize" || return 1
    bsize=$CL_OUT
    CL_OUT=''
    [ "$blocks" -gt 0 ] && [ "$bsize" -ge 512 ] && [ "$bsize" -le 65536 ] || return 1
    CL_OUT=$((blocks * bsize))
    return 0
}

cl_disk_room() {
    # cl_disk_room FOLDER - 0 when small files can be made in that folder: it can be written to, and df says that at
    # least 1 MiB is left there (or cannot say how much). df counts the room for ordinary people; what a file system
    # keeps back for root is not in it, so this says "no room" a little early. Only looks.
    local line avail=''
    [ -n "$1" ] && [ -d "$1" ] && [ -w "$1" ] || return 1
    cl_read df -B1 --output=avail -- "$1"
    while IFS= read -r line; do
        if cl_disk_num "$line"; then avail=$CL_OUT; fi
    done <<<"$CL_OUT"
    [ -z "$avail" ] || [ "$avail" -ge "$D_MIB" ]
}

cl_disk_growpart_cmd() {
    # -> D_GP: the words that start the helper program growpart. growpart keeps a few small files in the folder
    # for temporary files while it works, and stops with "failed to make temp dir" when it cannot make them - on a
    # disk that is full, which is just when it is needed, or one that can only be read. So when that folder has no
    # room (see cl_disk_room), growpart is given a folder that is kept in memory instead (/run, or /dev/shm), and
    # its line in the log starts with "env TMPDIR=...". With room, it is started as "growpart" and nothing else.
    local try
    D_GP=(growpart)
    cl_disk_room "${TMPDIR:-/tmp}" && return 0
    for try in /run /dev/shm; do
        if cl_disk_room "$try"; then D_GP=(env "TMPDIR=$try" growpart); return 0; fi
    done
    return 0
}

cl_disk_part_gain() {
    # cl_disk_part_gain DISK PARTITION NUMBER - how much larger can this partition be made?
    # -> D_PG_GAIN  bytes (0: not at all)
    #    D_PG_EST   1 when that is the toolbox's own estimate, because the helper program growpart is not installed
    #    D_PG_WHY   why not: end (the disk ends there) | next:NAME (that partition follows) | refused (growpart
    #               says no) | failed:TEXT (growpart could not look, and what it said) | unknown
    local disk=$1 part=$2 pnum=$3 key="$1:$3" start size dsize end next nextname='' q qs gap=-1 line old='' new='' bytes sector can
    D_PG_GAIN=0; D_PG_EST=0; D_PG_WHY='unknown'
    if [ -n "${D_PG[$key]:-}" ]; then
        IFS='|' read -r D_PG_GAIN D_PG_EST D_PG_WHY <<<"${D_PG[$key]}"
        return 0
    fi
    cl_disk_sys "$part" start; start=$CL_OUT
    cl_disk_sys "$part" size; size=$CL_OUT
    cl_disk_sys "$disk" size; dsize=$CL_OUT
    if [ -n "$start" ] && [ -n "$size" ] && [ -n "$dsize" ]; then
        # the room behind the partition ends where the next partition starts, or where the disk ends
        end=$((start + size))
        next=$dsize
        for q in "${!D_B_KNAME[@]}"; do
            [ "${D_B_PK[q]}" = "$disk" ] && [ "${D_B_TYPE[q]}" = 'part' ] && [ "${D_B_KNAME[q]}" != "$part" ] || continue
            cl_disk_sys "${D_B_KNAME[q]}" start || continue
            qs=$CL_OUT
            if [ "$qs" -ge "$end" ] && [ "$qs" -lt "$next" ]; then next=$qs; nextname=${D_B_KNAME[q]}; fi
        done
        gap=$(((next - end) * 512))
        D_PG_WHY='end'
        [ -n "$nextname" ] && D_PG_WHY="next:$nextname"
        # a little room always stays free behind the last partition; less than a gain worth offering is "none"
        if [ "$gap" -lt "$D_MIN_GAIN" ]; then
            D_PG[$key]="0|0|$D_PG_WHY"
            return 0
        fi
    fi
    if [ "$D_GROWPART" = 1 ]; then
        # growpart with --dry-run only looks: exit 0 and a line "CHANGE: ..." = can grow, exit 1 "NOCHANGE: ..." = cannot
        cl_disk_growpart_cmd
        cl_read -t 30 "${D_GP[@]}" --dry-run "/dev/${disk//!//}" "$pnum"
        can=0
        while IFS= read -r line; do
            [[ $line == 'CHANGE:'* ]] || continue
            can=1
            if [[ $line =~ old:\ size=([0-9]{1,15})\ .*new:\ size=([0-9]{1,15}) ]]; then old=$((10#${BASH_REMATCH[1]})); new=$((10#${BASH_REMATCH[2]})); fi
        done <<<"$CL_OUT"
        if [ "$CL_RC" -eq 0 ] && [ "$can" = 1 ]; then
            # growpart counts in sectors of the disk; one sector is the partition's size in bytes through its old count
            bytes=0
            [ -n "$size" ] && bytes=$((size * 512))
            [ "$bytes" -gt 0 ] || bytes=${D_B_SIZE[${D_B_FIRST[$part]:-0}]:-0}
            if [ -n "$old" ] && [ "$old" -gt 0 ] && [ "$new" -gt "$old" ] && [ "$bytes" -gt 0 ] && [ $((bytes % old)) -eq 0 ] && [ $((bytes / old)) -ge 512 ]; then
                sector=$((bytes / old))
                D_PG_GAIN=$(((new - old) * sector))
                D_PG_WHY=''
            elif [ "$gap" -ge "$D_MIN_GAIN" ]; then
                # it can grow, but its numbers could not be read: the room behind the partition, less a little
                D_PG_GAIN=$((gap - D_MIB))
                D_PG_WHY=''
            else
                D_PG_WHY='unknown'
            fi
        elif [ "$CL_RC" -eq 1 ]; then
            # room is there (or could not be measured), and growpart says no
            D_PG_WHY='refused'
        elif [ "$CL_RC" -ne 127 ] && [ "$CL_RC" -ne 124 ] && [ -n "$CL_OUT" ]; then
            # growpart could not look at it: keep its last line for the page
            cl_disk_said "$CL_OUT"
            line=${CL_OUT##*$'\n'}
            line=${line//|//}
            D_PG_WHY="failed:${line:0:90}"
        else
            D_PG_WHY='unknown'
        fi
    elif [ "$gap" -ge "$D_MIN_GAIN" ]; then
        # no growpart to ask: the room behind the partition, less a little that the partition table needs for itself
        D_PG_GAIN=$((gap - D_MIB))
        D_PG_EST=1
        D_PG_WHY=''
    fi
    D_PG[$key]="$D_PG_GAIN|$D_PG_EST|$D_PG_WHY"
    return 0
}

cl_disk_chain() {
    # cl_disk_chain INDEX - follows one file system down to its disk (file system -> LVM volume -> volume group ->
    # physical volume -> partition -> disk), notes where unused space is and which steps would use it.
    # -> D_FS_STATE  grow     G can make it larger; D_FS_PLAN holds the steps (part pv lv fs), D_FS_GAIN the bytes
    #                blocked  unused space is there, but in a layout this version does not handle (D_FS_WHY)
    #                no       nothing to gain right now (D_FS_WHY)
    #                cannot   a layout this version does not handle, and no unused space seen (D_FS_WHY)
    #                unknown  could not be worked out (D_FS_WHY)
    local f=$1
    local mnt=${D_FS_MNT[f]} kind=${D_FS_TYPE[f]} src=${D_FS_SRC[f]}
    local r='' node='' kname btype ntype='' nk='' sup=1 why='' reason='' i n q pg_why='unknown' logical=0
    local vg='' lv='' pv='' p=-1 v=-1 j=-1 others=0 lvsize=0
    local disk='' pnum='' dtype='' drow=''
    local devsize=0 part_gain=0 part_est=0 pv_now=0 pv_after=0 vg_free=0 fs_gap=0 final=0 fsb='' total=0 alt_total=0
    local pvdev='' pvsize='' pe='' ext=''
    local -a where=() plan=() alt=()

    D_FS_STATE[f]='unknown'; D_FS_GAIN[f]=0; D_FS_WHERE[f]=''; D_FS_WHY[f]=''; D_FS_PLAN[f]=''; D_FS_ALT[f]=''
    D_FS_ALTGAIN[f]=0; D_FS_EST[f]=0; D_FS_PGAIN[f]=0; D_FS_DEV[f]=''; D_FS_DISK[f]=''; D_FS_PART[f]=''
    D_FS_PNUM[f]=''; D_FS_PV[f]=''; D_FS_VG[f]=''; D_FS_LV[f]=''; D_FS_OTHERS[f]=0

    if [ "$kind" = 'zfs' ]; then
        D_FS_STATE[f]='cannot'
        D_FS_WHY[f]='it is a ZFS file system, and this version grows only ext4, ext3, ext2 and xfs'
        return 0
    fi
    if [ "$D_OK_BLK" != 1 ]; then
        D_FS_WHY[f]='the toolbox could not look at the disks (the program lsblk is missing or gave no answer)'
        return 0
    fi
    if cl_disk_row "$src"; then r=$CL_OUT
    elif cl_read mountpoint -d "$mnt" && [ -n "$CL_OUT" ] && [ -n "${D_B_OF_MM[$CL_OUT]:-}" ]; then r=${D_B_OF_MM[$CL_OUT]}; fi
    if [ -z "$r" ]; then
        cl_disk_short "$src" 40
        D_FS_WHY[f]="the toolbox could not find the device it is on ($CL_OUT)"
        return 0
    fi
    kname=${D_B_KNAME[r]}; btype=${D_B_TYPE[r]}; devsize=${D_B_SIZE[r]}
    if [ -b "$src" ]; then D_FS_DEV[f]=$src; else D_FS_DEV[f]="/dev/${kname//!//}"; fi

    case $kind in
        ext2 | ext3 | ext4 | xfs) ;;
        *) sup=0; why="it is a file system of the kind ${kind:-that the toolbox does not know}, and this version grows only ext4, ext3, ext2 and xfs" ;;
    esac

    node=$r
    if [ "$btype" = 'lvm' ]; then
        if [ "$D_LVM" != 'ok' ]; then
            D_FS_WHY[f]='it is on LVM, and the LVM programs (pvs, vgs, lvs) are missing or gave no answer'
            return 0
        fi
        for i in "${!D_LV_KNAME[@]}"; do
            if [ "${D_LV_KNAME[i]}" = "$kname" ]; then j=$i; break; fi
        done
        if [ "$j" -lt 0 ]; then
            D_FS_WHY[f]='it is on LVM, but the toolbox could not find its volume in the list of LVM volumes'
            return 0
        fi
        vg=${D_LV_VG[j]}; lv=${D_LV_PATH[j]}; lvsize=${D_LV_SIZE[j]}
        [ "$lvsize" -gt 0 ] && devsize=$lvsize
        if [ "$sup" = 1 ] && [ -n "${D_LV_ATTR[j]}" ] && [ "${D_LV_ATTR[j]:0:1}" != '-' ]; then
            sup=0; why='its LVM volume is of a special kind (a mirror, a snapshot or a thin volume)'
        fi
        for i in "${!D_VG_NAME[@]}"; do
            if [ "${D_VG_NAME[i]}" = "$vg" ]; then v=$i; break; fi
        done
        [ "$v" -ge 0 ] && vg_free=${D_VG_FREE[v]}
        n=0
        for i in "${!D_PV_VG[@]}"; do
            if [ "${D_PV_VG[i]}" = "$vg" ]; then n=$((n + 1)); p=$i; fi
        done
        if [ "$v" -ge 0 ] && [ -n "${D_VG_PVS[v]}" ] && [ "${D_VG_PVS[v]}" -gt "$n" ]; then n=${D_VG_PVS[v]}; fi
        for i in "${!D_LV_VG[@]}"; do
            [ "${D_LV_VG[i]}" = "$vg" ] && [ "$i" -ne "$j" ] && others=$((others + 1))
        done
        node=''
        if [ "$n" -gt 1 ]; then
            [ "$sup" = 1 ] && { sup=0; why="its storage pool (the LVM volume group $vg) is spread over $n partitions or disks"; }
        elif [ "$n" -lt 1 ] || [ "$v" -lt 0 ]; then
            [ "$sup" = 1 ] && { sup=0; why="the toolbox could not find the partition that its storage pool (the LVM volume group $vg) is on"; }
        else
            pv=${D_PV_NAME[p]}
            if cl_disk_row "$pv"; then node=$CL_OUT
            elif [ "$sup" = 1 ]; then sup=0; why="the toolbox could not find the partition that its storage pool (the LVM volume group $vg) is on"; fi
        fi
    fi

    if [ -n "$node" ]; then
        nk=${D_B_KNAME[node]}; ntype=${D_B_TYPE[node]}
        reason=''
        case $ntype in
            part)
                disk=${D_B_PARENTS[$nk]:-}
                drow=''
                [ -n "$disk" ] && [[ $disk != *' '* ]] && drow=${D_B_FIRST[$disk]:-}
                [ -n "$drow" ] && dtype=${D_B_TYPE[drow]}
                case $dtype in
                    disk | loop)
                        if cl_disk_sys "$nk" partition; then
                            pnum=$CL_OUT
                            # an old MBR disk keeps its partitions from number 5 on inside an "extended" partition,
                            # which the kernel lists as one of a few KiB. growpart does not handle those.
                            if [ "$pnum" -ge 5 ]; then
                                for q in "${!D_B_KNAME[@]}"; do
                                    [ "${D_B_PK[q]}" = "$disk" ] && [ "${D_B_TYPE[q]}" = 'part' ] || continue
                                    [ "${D_B_SIZE[q]}" -gt 0 ] && [ "${D_B_SIZE[q]}" -le 4096 ] && logical=1
                                done
                            fi
                            if [ "$logical" = 1 ]; then
                                reason="the partition $nk lies inside another partition (an \"extended\" partition, an old way to lay out a disk)"
                            else
                                cl_disk_part_gain "$disk" "$nk" "$pnum"
                                part_gain=$D_PG_GAIN; part_est=$D_PG_EST; pg_why=$D_PG_WHY
                            fi
                        fi
                        ;;
                    '') reason="the toolbox could not find the disk that the partition $nk is on" ;;
                    *) reason="the partition $nk is not on a plain disk, but on a device of the kind $dtype" ;;
                esac
                ;;
            disk | loop)
                if [ "$btype" = 'lvm' ]; then reason="its storage pool (the LVM volume group $vg) uses the whole disk $nk, without a partition"
                else reason="the file system is on the whole disk $nk, without a partition"; fi
                ;;
            crypt)
                if [ "$btype" = 'lvm' ]; then reason="its storage pool (the LVM volume group $vg) is on an encrypted device (LUKS)"
                else reason='it is encrypted (LUKS)'; fi
                ;;
            raid* | md*) reason='it is on a software RAID (several disks that work as one)' ;;
            mpath) reason='it is on a disk that is reached over several paths (multipath)' ;;
            lvm) reason="its storage pool (the LVM volume group $vg) is on another LVM volume" ;;
            *) reason="it is on a device of the kind ${ntype:-that the toolbox does not know}" ;;
        esac
        if [ -n "$reason" ] && [ "$sup" = 1 ]; then sup=0; why=$reason; fi
    fi

    # how much the storage pool would gain: now, and after the partition has grown
    if [ "$btype" = 'lvm' ] && [ "$p" -ge 0 ] && [ -n "$node" ]; then
        pvdev=${D_PV_DEVSIZE[p]}; pvsize=${D_PV_SIZE[p]}; pe=${D_PV_PESTART[p]}; ext=${D_PV_EXT[p]}
        [ -n "$pvdev" ] || pvdev=${D_B_SIZE[node]}
        if [ -n "$pvsize" ] && [ "$pvdev" -gt 0 ]; then
            if [ -n "$pe" ] && [ -n "$ext" ] && [ "$ext" -gt 0 ] && [ "$pvdev" -gt "$pe" ]; then
                # LVM hands out whole pieces ("extents") only, after a small area of its own at the start
                pv_now=$(((pvdev - pe) / ext * ext - pvsize))
                pv_after=$(((pvdev + part_gain - pe) / ext * ext - pvsize))
            else
                # this LVM did not say how it cuts the space: the usual 1 MiB at the start and pieces of 4 MiB,
                # and only a clear difference counts
                pv_now=$(((pvdev - D_MIB) / 4194304 * 4194304 - pvsize))
                [ "$pv_now" -ge 67108864 ] || pv_now=0
                pv_after=$(((pvdev + part_gain - D_MIB) / 4194304 * 4194304 - pvsize))
            fi
            [ "$pv_now" -gt 0 ] || pv_now=0
            [ "$pv_after" -gt 0 ] || pv_after=0
        fi
    fi
    if [ "$btype" = 'lvm' ]; then final=$((devsize + vg_free + pv_after)); else final=$((devsize + part_gain)); fi

    # is the file system itself smaller than what it is on?
    case $kind in
        ext2 | ext3 | ext4 | xfs)
            if cl_disk_fs_bytes "$kind" "${D_FS_DEV[f]}" "$mnt" && [ "$CL_OUT" -le "$devsize" ]; then
                fsb=$CL_OUT
                fs_gap=$((devsize - fsb))
                [ "$fs_gap" -ge "$D_MIN_FS_GAP" ] || fs_gap=0
            fi
            ;;
    esac
    if [ -n "$fsb" ]; then total=$((final - fsb)); else total=$((final - devsize)); fi

    # the steps, from the highest place that has space down to the file system
    if [ "$part_gain" -gt 0 ]; then
        plan=(part)
        [ "$btype" = 'lvm' ] && plan+=(pv lv)
        plan+=(fs)
    fi
    if [ "$pv_now" -gt 0 ]; then alt=(pv lv fs)
    elif [ "$vg_free" -gt 0 ]; then alt=(lv fs)
    elif [ "$fs_gap" -gt 0 ]; then alt=(fs); fi
    [ "${#plan[@]}" -gt 0 ] || plan=(${alt[@]+"${alt[@]}"})
    if [ "${#alt[@]}" -gt 0 ]; then
        if [ "$btype" = 'lvm' ]; then alt_total=$((devsize + vg_free + pv_now)); else alt_total=$devsize; fi
        if [ -n "$fsb" ]; then alt_total=$((alt_total - fsb)); else alt_total=$((alt_total - devsize)); fi
        [ "$alt_total" -ge "$D_MIN_GAIN" ] || alt=()
    fi

    if [ "$part_gain" -gt 0 ]; then
        cl_human "$part_gain"
        where+=("the disk $disk has $CL_OUT of unused space right behind the partition $nk")
    fi
    if [ "$pv_now" -gt 0 ]; then
        cl_human "$pv_now"
        where+=("the partition $nk has $CL_OUT that its storage pool (LVM) does not use yet")
    fi
    if [ "$vg_free" -gt 0 ]; then
        cl_human "$vg_free"
        where+=("the storage pool $vg (an LVM volume group) has $CL_OUT that were never given to a volume")
    fi
    if [ "$fs_gap" -gt 0 ]; then
        cl_human "$fs_gap"
        case $btype in
            lvm) where+=("the file system is $CL_OUT smaller than the LVM volume it is on") ;;
            part) where+=("the file system is $CL_OUT smaller than the partition it is on") ;;
            *) where+=("the file system is $CL_OUT smaller than the device it is on") ;;
        esac
    fi
    cl_disk_join ${where[@]+"${where[@]}"}
    D_FS_WHERE[f]=$CL_OUT
    D_FS_DISK[f]=$disk; D_FS_PART[f]=$nk; D_FS_PNUM[f]=$pnum; D_FS_PV[f]=$pv; D_FS_VG[f]=$vg; D_FS_LV[f]=$lv
    D_FS_OTHERS[f]=$others; D_FS_PGAIN[f]=$part_gain; D_FS_EST[f]=$part_est

    if [ "${#plan[@]}" -gt 0 ] && [ "$total" -ge "$D_MIN_GAIN" ]; then
        D_FS_GAIN[f]=$total
        if [ "$sup" = 1 ]; then
            D_FS_STATE[f]='grow'
            D_FS_PLAN[f]="${plan[*]}"
            if [ "$part_gain" -gt 0 ] && [ "${#alt[@]}" -gt 0 ]; then D_FS_ALT[f]="${alt[*]}"; D_FS_ALTGAIN[f]=$alt_total; fi
        else
            D_FS_STATE[f]='blocked'
            D_FS_WHY[f]=$why
        fi
        return 0
    fi
    if [ "$sup" != 1 ]; then
        D_FS_STATE[f]='cannot'
        D_FS_WHY[f]=$why
        return 0
    fi
    # nothing to gain: say why, in a few words
    D_FS_STATE[f]='no'
    case $pg_why in
        end) reason="the disk $disk is in use up to its end" ;;
        next:*)
            q=${pg_why#next:}
            if [ "${D_B_FSTYPE[${D_B_FIRST[$q]:-0}]:-}" = 'swap' ]; then reason="the swap partition $q comes right behind the partition $nk on the disk $disk"
            else reason="the partition $q comes right behind the partition $nk on the disk $disk"; fi
            ;;
        refused) reason="the partition $nk cannot be made larger (the helper program growpart says so)" ;;
        '') reason="the unused space behind the partition $nk is too small to be worth it" ;;
        failed:*)
            D_FS_STATE[f]='unknown'
            reason="the helper program growpart could not look at the partition $nk (it said: ${pg_why#failed:})"
            ;;
        *)
            D_FS_STATE[f]='unknown'
            reason="the toolbox could not find out whether the partition $nk can be made larger"
            ;;
    esac
    if [ "$btype" = 'lvm' ]; then D_FS_WHY[f]="its storage pool $vg (LVM) is handed out in full, and $reason"
    else D_FS_WHY[f]=$reason; fi
    return 0
}

cl_disk_read_disks() {
    # The real disks of this computer -> D_DISKS (kernel names). zram, RAM disks and the like are left out: a real
    # disk has a "device" entry in /sys.
    local b name
    D_DISKS=()
    for b in "${!D_B_KNAME[@]}"; do
        [ "${D_B_TYPE[b]}" = 'disk' ] || continue
        name=${D_B_KNAME[b]}
        [ "${D_B_FIRST[$name]}" = "$b" ] && [ "${D_B_SIZE[b]}" -gt 0 ] || continue
        if [ -d "$D_SYS" ] && [ ! -e "$D_SYS/$name/device" ]; then continue; fi
        D_DISKS+=("$name")
    done
    return 0
}

cl_disk_read() {
    # Reads everything the page shows. Changes nothing.
    local f
    D_GROWPART=0
    D_PG=()
    cl_have growpart && D_GROWPART=1
    cl_disk_read_blk
    cl_disk_read_lvm
    cl_disk_read_fs
    for f in "${!D_FS_MNT[@]}"; do cl_disk_chain "$f"; done
    cl_disk_read_disks
    return 0
}

# ---- the page -------------------------------------------------------------------------

cl_disk_note_of() {
    # cl_disk_note_of DISK -> CL_OUT: a few words on how the disk is used ('' when the toolbox cannot tell)
    local disk=$1 b f parts=0 kids=0 known=1 maxend=0 start size dsize tail
    for b in "${!D_B_KNAME[@]}"; do
        [ "${D_B_PK[b]}" = "$disk" ] || continue
        kids=$((kids + 1))
        [ "${D_B_TYPE[b]}" = 'part' ] || continue
        parts=$((parts + 1))
        if cl_disk_sys "${D_B_KNAME[b]}" start; then start=$CL_OUT; else known=0; continue; fi
        if cl_disk_sys "${D_B_KNAME[b]}" size; then size=$CL_OUT; else known=0; continue; fi
        [ $((start + size)) -gt "$maxend" ] && maxend=$((start + size))
    done
    CL_OUT=''
    if [ "$parts" -eq 0 ]; then
        b=${D_B_FIRST[$disk]:-}
        [ -n "$b" ] || return 0
        for f in "${!D_FS_DEV[@]}"; do
            [ "${D_FS_DEV[f]}" = "/dev/${disk//!//}" ] && kids=$((kids + 1))
        done
        if [ -n "${D_B_FSTYPE[b]}" ] || [ "$kids" -gt 0 ]; then CL_OUT='in use as a whole, without partitions'
        else CL_OUT='empty: no partition, no file system'; fi
        return 0
    fi
    [ "$known" = 1 ] && cl_disk_sys "$disk" size || { CL_OUT=''; return 0; }
    dsize=$CL_OUT
    tail=$(((dsize - maxend) * 512))
    if [ "$tail" -ge "$((2 * D_MIB))" ]; then
        cl_human "$tail"
        CL_OUT="$CL_OUT at its end belong to no partition"
    else
        CL_OUT='in use up to its end'
    fi
    return 0
}

cl_disk_page() {
    # Builds the page from what cl_disk_read found.
    local f mnt pct row bar mark size used avail text gain tag
    local n_fail=0 n_warn=0 n_grow=0 n_full_grow=0 hint='' empty=0 name b
    local -a full=()
    cl_page_begin 'Disk space'

    for f in "${!D_FS_MNT[@]}"; do
        pct=${D_FS_PCT[f]}
        [ "${D_FS_STATE[f]}" = 'grow' ] && n_grow=$((n_grow + 1))
        [ -n "$pct" ] && [ "$pct" -ge 90 ] || continue
        if [ "$pct" -ge 97 ]; then n_fail=$((n_fail + 1)); else n_warn=$((n_warn + 1)); fi
        cl_disk_short "${D_FS_MNT[f]}" 30
        full+=("$CL_OUT ($pct %)")
        [ "${D_FS_STATE[f]}" = 'grow' ] && n_full_grow=$((n_full_grow + 1))
    done
    # what helps: more room when it can grow, otherwise a look at what takes the space
    hint='B shows what takes the space.'
    if [ "$n_full_grow" -gt 0 ]; then
        if [ "${#full[@]}" -eq 1 ]; then hint='G can make it larger; B shows what takes the space.'
        elif [ "$n_full_grow" -eq "${#full[@]}" ]; then hint='G can make them larger; B shows what takes the space.'
        elif [ "$n_full_grow" -eq 1 ]; then hint='G can make one of them larger; B shows what takes the space.'
        else hint="G can make $n_full_grow of them larger; B shows what takes the space."; fi
    fi
    if [ "$D_OK_FS" != 1 ]; then
        cl_line '??' 'The toolbox could not read how full the file systems are (the program df is missing or gave no answer).'
    elif [ "${#D_FS_MNT[@]}" -eq 0 ]; then
        cl_line INFO 'No file system on a disk of this computer was found. Inside a container that is normal.'
    elif [ "${#full[@]}" -gt 0 ]; then
        tag='WARN'
        [ "$n_fail" -gt 0 ] && tag='FAIL'
        cl_disk_join "${full[@]}"
        if [ "${#full[@]}" -eq 1 ] && [ "$n_fail" -gt 0 ]; then text="One file system is almost full: $CL_OUT. When it is full, programs stop working."
        elif [ "${#full[@]}" -eq 1 ]; then text="One file system is filling up: $CL_OUT."
        elif [ "$n_fail" -gt 0 ]; then text="${#full[@]} file systems are filling up or almost full: $CL_OUT. When one is full, programs stop working."
        else text="${#full[@]} file systems are filling up: $CL_OUT."; fi
        cl_line "$tag" "$text $hint"
    elif [ "$n_grow" -eq 1 ]; then
        cl_line OK 'No file system is close to full. One of them can be made larger: G.'
    elif [ "$n_grow" -gt 1 ]; then
        cl_line OK "No file system is close to full. $n_grow of them can be made larger: G."
    else
        cl_line OK 'No file system is close to full.'
    fi

    if [ "${#D_FS_MNT[@]}" -gt 0 ]; then
        cl_head 'File systems (where the files are kept)'
        printf -v row '%-20s %9s %9s %9s  %s' 'Mounted on' 'Size' 'Used' 'Free' 'How full'
        cl_row "$row"
        for f in "${!D_FS_MNT[@]}"; do
            cl_clean "${D_FS_MNT[f]}"
            mnt=$CL_OUT
            pct=${D_FS_PCT[f]}
            cl_human "${D_FS_SIZE[f]}"; size=$CL_OUT
            cl_human "${D_FS_USED[f]}"; used=$CL_OUT
            cl_human "${D_FS_AVAIL[f]}"; avail=$CL_OUT
            cl_bar "${pct:-0}" 10
            bar=$CL_OUT
            mark=''
            if [ -n "$pct" ] && [ "$pct" -ge 97 ]; then mark=' !!'
            elif [ -n "$pct" ] && [ "$pct" -ge 90 ]; then mark=' !'; fi
            # a long mount point gets a line of its own, so that the numbers stay in their columns
            if [ "${#mnt}" -gt 20 ]; then
                cl_disk_short "$mnt" 72
                cl_row "$CL_OUT"
                mnt=''
            fi
            printf -v row '%-20s %9s %9s %9s  %s %3s %%%s' "$mnt" "$size" "$used" "$avail" "$bar" "${pct:-?}" "$mark"
            cl_row "$row"
        done
        for f in "${!D_FS_MNT[@]}"; do
            pct=${D_FS_PCT[f]}
            [ -n "$pct" ] && [ "$pct" -ge 90 ] || continue
            cl_disk_short "${D_FS_MNT[f]}" 40
            mnt=$CL_OUT
            cl_human "${D_FS_AVAIL[f]}"
            text="$mnt is $pct % full: $CL_OUT are left."
            if [ "$pct" -ge 97 ]; then tag='FAIL'; text+=' When nothing is left, programs that write there stop working.'; else tag='WARN'; fi
            text+=' B shows the biggest folders.'
            [ "${D_FS_STATE[f]}" = 'grow' ] && text+=' G makes the file system larger.'
            cl_line "$tag" "$text"
        done

        cl_head 'Can a file system be made larger?'
        for f in "${!D_FS_MNT[@]}"; do
            cl_disk_short "${D_FS_MNT[f]}" 40
            mnt=$CL_OUT
            cl_human "${D_FS_GAIN[f]}"
            gain=$CL_OUT
            case ${D_FS_STATE[f]} in
                grow)
                    text="$mnt can grow by about $gain: ${D_FS_WHERE[f]}. G grows it."
                    if [ "${D_FS_EST[f]}" = 1 ]; then text+=' The helper program that makes a partition larger (growpart) is not installed yet: G installs it first, after asking.'; fi
                    if [ "${D_FS_OTHERS[f]}" -eq 1 ] && [[ " ${D_FS_PLAN[f]} " == *' lv '* ]]; then text+=' All free space of the pool then goes to this one file system; the pool also holds one other volume.'
                    elif [ "${D_FS_OTHERS[f]}" -gt 1 ] && [[ " ${D_FS_PLAN[f]} " == *' lv '* ]]; then text+=" All free space of the pool then goes to this one file system; the pool also holds ${D_FS_OTHERS[f]} other volumes."; fi
                    cl_line INFO "$text"
                    ;;
                blocked) cl_line INFO "$mnt has about $gain of unused space under it (${D_FS_WHERE[f]}), but this version of the toolbox cannot grow it, because ${D_FS_WHY[f]}." ;;
                no) cl_line '' "$mnt cannot grow right now: ${D_FS_WHY[f]}." ;;
                cannot) cl_line '' "$mnt: this version of the toolbox cannot grow it, because ${D_FS_WHY[f]}." ;;
                *) cl_line '??' "$mnt: the toolbox cannot tell whether it can grow, because ${D_FS_WHY[f]}." ;;
            esac
        done
        if [ "$n_grow" -eq 0 ]; then
            cl_line '' 'Was the disk made larger in the lab platform, and it still has its old size here? R asks the disks for their size again.'
        fi
    fi

    if [ "${#D_DISKS[@]}" -gt 0 ]; then
        cl_head 'Disks'
        for name in "${D_DISKS[@]}"; do
            b=${D_B_FIRST[$name]}
            cl_human "${D_B_SIZE[b]}"
            size=$CL_OUT
            cl_disk_note_of "$name"
            [[ $CL_OUT == empty* ]] && empty=1
            [ -n "$CL_OUT" ] || CL_OUT='(the toolbox could not read how it is divided)'
            cl_disk_short "$CL_OUT" 48
            text=$CL_OUT
            cl_disk_short "$name" 12
            printf -v row '%-12s %9s   %s' "$CL_OUT" "$size" "$text"
            cl_row "$row"
        done
        [ "$empty" = 1 ] && cl_line '' 'An empty disk is a new one that nobody has set up yet. This version of the toolbox does not set up new disks.'
    elif [ "$D_OK_BLK" != 1 ]; then
        cl_head 'Disks'
        cl_line '??' 'The toolbox could not list the disks (the program lsblk is missing or gave no answer).'
    fi
    return 0
}

# ---- G: grow a file system ------------------------------------------------------------

cl_disk_failed() {
    # cl_disk_failed STEP STEPS WHAT [KIND] - the message after a step that did not work (CL_OUT holds what the
    # command printed, CL_RC its exit code; KIND is the step: part, pv, lv or fs)
    local step=$1 steps=$2 what=$3 kind=${4:-} before='' rc=$CL_RC all=$CL_OUT first said next rows
    if [ "$step" -gt 1 ]; then before='The steps before it were done and stay done. '; fi
    next='Nothing was deleted, and the file system works as before. When the cause is solved, G carries on from where it stopped. Every step is in the log (Toolbox > What the toolbox did).'
    if [ "$kind" != 'fs' ]; then
        case $all in
            *'No space left on device'* | *'metadata archive failed'* | *'temporary archive name'* | *'failed to make temp dir'*)
                # the system disk is full to the last byte: growpart and the LVM programs cannot write their own
                # small files (stretching a file system needs none, and its program uses these words for other
                # things)
                next='Nothing was deleted. The disk looks full to the last byte, and this step needs a little room for its own notes. Free a few megabytes first, for example with: sudo apt-get clean (it only removes downloaded package files, which the system can fetch again). Then press G again: it carries on from here.'
                ;;
        esac
    fi
    first="The step \"$what\" did not work. The program said:"
    # the message box shows 16 rows in a window of 24 rows: two of them are the empty rows between the three texts,
    # and what the first and the last text leave is for the program's own words (six rows at most, three at least)
    cl_wrap 62 "$first"
    rows=$((14 - ${#CL_WRAPPED[@]}))
    cl_wrap 62 "$before$next"
    rows=$((rows - ${#CL_WRAPPED[@]}))
    [ "$rows" -le 6 ] || rows=6
    [ "$rows" -ge 3 ] || rows=3
    cl_disk_said "$all" "$rows"
    said=$CL_OUT
    # 124: the step took longer than cl_run allows, and was ended
    if [ "$rc" -eq 124 ]; then said='(it did not finish in the time the toolbox allows for one step, and was stopped)'; fi
    cl_note FAIL "Stopped at step $step of $steps" "$first" "$said" "$before$next"
}

cl_disk_run_plan() {
    # cl_disk_run_plan INDEX STEP... - runs the steps in this order, each through cl_run, and stops at the first one
    # that fails, with the command's own message. -> 0 when every step ran
    local f=$1 step n=0 steps what
    shift
    steps=$#
    for step in "$@"; do
        n=$((n + 1))
        case $step in
            part)
                what="make the partition ${D_FS_PART[f]} larger"
                cl_busy "Step $n of $steps: making the partition ${D_FS_PART[f]} larger..."
                cl_disk_growpart_cmd
                cl_run -t 300 "${D_GP[@]}" "/dev/${D_FS_DISK[f]//!//}" "${D_FS_PNUM[f]}"
                # exit 1 with NOCHANGE: the partition already has that size. Not an error.
                if [ "$CL_RC" -ne 0 ] && ! { [ "$CL_RC" -eq 1 ] && [[ $CL_OUT == *NOCHANGE* ]]; }; then cl_disk_failed "$n" "$steps" "$what" part; return 1; fi
                ;;
            pv)
                cl_disk_short "${D_FS_VG[f]}" 30
                what="let the storage pool $CL_OUT use the whole partition"
                cl_busy "Step $n of $steps: telling the storage pool about the larger partition..."
                cl_run env LVM_SUPPRESS_FD_WARNINGS=1 pvresize "${D_FS_PV[f]}"
                if [ "$CL_RC" -ne 0 ]; then cl_disk_failed "$n" "$steps" "$what" pv; return 1; fi
                ;;
            lv)
                what='give the free space of the pool to the volume'
                cl_busy "Step $n of $steps: giving the free space of the pool to the volume..."
                cl_run env LVM_SUPPRESS_FD_WARNINGS=1 lvextend -l +100%FREE "${D_FS_LV[f]}"
                # exit 5 with "matches existing size": the volume already has everything. Not an error.
                if [ "$CL_RC" -ne 0 ] && ! { [ "$CL_RC" -eq 5 ] && [[ $CL_OUT == *'matches existing size'* ]]; }; then cl_disk_failed "$n" "$steps" "$what" lv; return 1; fi
                ;;
            fs)
                what='stretch the file system'
                cl_busy "Step $n of $steps: stretching the file system. On a large disk this can take a few minutes..."
                case ${D_FS_TYPE[f]} in
                    xfs) cl_run -t 3600 xfs_growfs "${D_FS_MNT[f]}" ;;
                    *) cl_run -t 3600 resize2fs "${D_FS_DEV[f]}" ;;
                esac
                if [ "$CL_RC" -ne 0 ]; then cl_disk_failed "$n" "$steps" "$what" fs; return 1; fi
                ;;
        esac
    done
    return 0
}

cl_disk_grow_report() {
    # cl_disk_grow_report MOUNTPOINT SIZE_BEFORE FREE_BEFORE - after the steps: reads everything again and says
    # before -> after. -> 0 when the file system is larger now
    local mnt=$1 old_size=$2 old_avail=$3 show f a b c d
    cl_disk_short "$mnt" 40
    show=$CL_OUT
    cl_busy 'Reading the sizes again...'
    cl_disk_read
    if ! cl_disk_find "$mnt"; then
        cl_note WARN 'Done, but not checked' "Every step ran without an error, but the toolbox cannot find $show in the list of file systems any more to compare the sizes."
        return 0
    fi
    f=$CL_OUT
    cl_human "$old_size"; a=$CL_OUT
    cl_human "${D_FS_SIZE[f]}"; b=$CL_OUT
    cl_human "$old_avail"; c=$CL_OUT
    cl_human "${D_FS_AVAIL[f]}"; d=$CL_OUT
    if [ "${D_FS_SIZE[f]}" -gt "$old_size" ]; then
        cl_note OK 'The file system is larger' "$show grew from $a to $b. Free space: $c before, $d now." 'Programs see the new size right away. No restart is needed.'
        return 0
    fi
    cl_note WARN 'The size did not change' "Every step ran without an error, but $show still has $b ($d free)." 'The log shows what each step printed (Toolbox > What the toolbox did).'
    return 1
}

cl_disk_grow() {
    # cl_disk_grow MOUNTPOINT - makes the file system that is mounted there as large as the space under it allows.
    # It reads everything again itself, refuses what this version does not handle, shows the plan, asks, runs the
    # steps in order and reports before -> after. -> 0 grown (or a trial run), 1 nothing was changed or a step failed
    local mnt=$1 show f step n=0 gain text kind need old_size old_avail others='' prog pkg
    local -a plan=() lines=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 1; }
    cl_disk_short "$mnt" 40
    show=$CL_OUT
    cl_busy "Looking at what $show is on..."
    cl_disk_read
    if ! cl_disk_find "$mnt"; then
        cl_note INFO 'Not changed' "$show is not a file system on a disk of this computer (or it is not mounted any more). Nothing was changed."
        return 1
    fi
    f=$CL_OUT
    case ${D_FS_STATE[f]} in
        grow) ;;
        blocked | cannot)
            cl_note INFO 'Not changed' "This version of the toolbox cannot grow $show, because ${D_FS_WHY[f]}." 'Nothing was changed.'
            return 1
            ;;
        no)
            cl_note INFO 'Nothing to grow' "$show cannot grow right now: ${D_FS_WHY[f]}." 'Nothing was changed.'
            return 1
            ;;
        *)
            cl_note INFO 'Not changed' "The toolbox cannot tell whether $show can grow, because ${D_FS_WHY[f]}." 'Nothing was changed.'
            return 1
            ;;
    esac
    read -ra plan <<<"${D_FS_PLAN[f]}"
    gain=${D_FS_GAIN[f]}

    # the partition step needs the helper program growpart
    if [ "${D_FS_EST[f]}" = 1 ]; then
        text=''
        if cl_pkg_plan cloud-guest-utils; then text="The package tool says: $CL_OUT."; fi
        need='Without it the toolbox cannot make the partition larger, so nothing is changed.'
        [ -n "${D_FS_ALT[f]}" ] && need='With "no" the partition stays as it is, and the toolbox offers what it can do without the helper.'
        if cl_confirm 'Install the helper program growpart first?' "To make the partition ${D_FS_PART[f]} larger the toolbox uses a small helper program, growpart. It is not on this computer yet. It comes from the system's own package source (the package cloud-guest-utils) and needs the internet or the lab's package server. $text" "$need"; then
            if ! cl_pkg_install 'Installing the helper program growpart' cloud-guest-utils; then
                cl_note FAIL 'Not installed' "$CL_OUT" 'Nothing else was changed.'
                return 1
            fi
            if [ "$CL_DRYRUN" != 1 ]; then
                cl_busy "Looking at $show again..."
                cl_disk_read
                if ! cl_disk_find "$mnt"; then cl_note INFO 'Not changed' "$show is not mounted any more. Nothing else was changed."; return 1; fi
                f=$CL_OUT
                if [ "$D_GROWPART" != 1 ]; then
                    cl_note FAIL 'Not installed' 'The package was installed, but the program growpart is still not there. Nothing else was changed.'
                    return 1
                fi
                if [ "${D_FS_STATE[f]}" != 'grow' ]; then
                    cl_note INFO 'Nothing to grow after all' "The helper program is installed now, and it says that $show cannot grow: ${D_FS_WHY[f]}." 'Nothing else was changed.'
                    return 1
                fi
                read -ra plan <<<"${D_FS_PLAN[f]}"
                gain=${D_FS_GAIN[f]}
            fi
        elif [ -n "${D_FS_ALT[f]}" ]; then
            read -ra plan <<<"${D_FS_ALT[f]}"
            gain=${D_FS_ALTGAIN[f]}
        else
            return 1
        fi
    fi

    kind=${D_FS_TYPE[f]}
    # every program the steps need must be there before the first step runs (growpart was seen to above)
    for step in "${plan[@]}"; do
        case $step in
            pv) prog='pvresize'; pkg='lvm2' ;;
            lv) prog='lvextend'; pkg='lvm2' ;;
            fs) if [ "$kind" = 'xfs' ]; then prog='xfs_growfs'; pkg='xfsprogs'; else prog='resize2fs'; pkg='e2fsprogs'; fi ;;
            *) continue ;;
        esac
        if ! cl_have "$prog"; then
            cl_note INFO 'Not changed' "To grow $show the toolbox needs the program $prog, and it is not installed on this computer (it comes with the package $pkg)." 'Nothing was changed.'
            return 1
        fi
    done
    for step in "${plan[@]}"; do
        n=$((n + 1))
        case $step in
            part)
                cl_human "${D_FS_PGAIN[f]}"
                lines+=("$n. Make the partition ${D_FS_PART[f]} larger (+$CL_OUT)")
                ;;
            pv) lines+=("$n. Let the storage pool ${D_FS_VG[f]} use the whole partition") ;;
            lv)
                lines+=("$n. Give all free space of the pool to this volume")
                if [ "${D_FS_OTHERS[f]}" -eq 1 ]; then others='The pool holds one other volume as well. After this the pool has no free space left for it.'
                elif [ "${D_FS_OTHERS[f]}" -gt 1 ]; then others="The pool holds ${D_FS_OTHERS[f]} other volumes as well. After this the pool has no free space left for them."; fi
                ;;
            fs) lines+=("$n. Stretch the file system ($kind) over the new space") ;;
        esac
    done
    cl_human "$gain"
    cl_confirm "Make the file system on $show larger by about $CL_OUT?" "$(printf '%s\n' "${lines[@]}")" "$others" 'It works while the computer runs, and nothing is deleted. The toolbox cannot put it back afterwards. If you can, take a snapshot of the VM first.' || return 1

    old_size=${D_FS_SIZE[f]}; old_avail=${D_FS_AVAIL[f]}
    cl_log INFO "disk: growing $mnt (${D_FS_DEV[f]}), steps: ${plan[*]}"
    cl_disk_run_plan "$f" "${plan[@]}" || return 1
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    cl_disk_grow_report "$mnt" "$old_size" "$old_avail"
}

cl_disk_grow_key() {
    # G on the page: which file system (when more than one has unused space under it), then cl_disk_grow.
    local f unsure=0
    local -a list=() names=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    for f in "${!D_FS_MNT[@]}"; do
        case ${D_FS_STATE[f]} in
            grow | blocked)
                cl_disk_short "${D_FS_MNT[f]}" 60
                list+=("$f"); names+=("$CL_OUT")
                ;;
            unknown) unsure=$((unsure + 1)) ;;
        esac
    done
    if [ "${#list[@]}" -eq 0 ]; then
        if [ "$D_OK_FS" != 1 ]; then
            cl_note INFO 'Nothing to grow' 'The toolbox could not read the file systems of this computer (the program df is missing or gave no answer), so it cannot grow one.'
        elif [ "${#D_FS_MNT[@]}" -eq 0 ]; then
            cl_note INFO 'Nothing to grow' 'The toolbox found no file system on a disk of this computer.'
        elif [ "$unsure" -gt 0 ]; then
            # not "no unused space": for at least one the toolbox could not find out
            cl_note INFO 'Nothing to grow' 'The toolbox found no file system that it can make larger right now. For at least one it could not find out whether there is unused space: the page says why, in the lines marked [ ?? ].' 'Nothing was changed.'
        else
            cl_note INFO 'Nothing to grow' 'No file system on this computer can be made larger right now: the toolbox found no unused space that it could give to one. The page says why, for each file system.' 'If the disk was made larger in the lab platform and still has its old size on the page: R asks the disks for their size again.'
        fi
        return 0
    fi
    f=${list[0]}
    if [ "${#list[@]}" -gt 1 ]; then
        cl_pick 'Which file system should grow?' "${names[@]}" || return 0
        f=${list[CL_PICK]}
    fi
    cl_disk_grow "${D_FS_MNT[f]}"
    return 0
}

# ---- R: look for a new disk size ------------------------------------------------------

cl_disk_rescan() {
    # R: a disk that was made larger while the computer runs is only seen after it was asked again ("rescan").
    # Asks every disk that can be asked, then says which one has a new size.
    local name path failed=''
    local -a names=() pairs=() all=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "${#D_DISKS[@]}" -gt 0 ]; then
        all=("${D_DISKS[@]}")
    else
        # the list of disks could not be read: everything the kernel offers a rescan for
        for path in "$D_SYS"/*/device/rescan; do
            [ -e "$path" ] || continue
            name=${path%/device/rescan}
            all+=("${name##*/}")
        done
    fi
    for name in ${all[@]+"${all[@]}"}; do
        [ -e "$D_SYS/$name/device/rescan" ] || continue
        cl_disk_sys "$name" size
        names+=("$name"); pairs+=("$name=${CL_OUT:-0}")
    done
    if [ "${#names[@]}" -eq 0 ]; then
        cl_note INFO 'Nothing to ask' 'The disks of this computer cannot be asked for their size again: disks of this kind report a new size by themselves, or at the next start.' 'If a disk still has its old size on the page: enlarge the disk in the lab platform first, or restart the VM.'
        return 0
    fi
    cl_disk_join "${names[@]}"
    cl_disk_short "$CL_OUT" 60
    cl_confirm 'Ask the disks for their size again?' "The toolbox asks each disk ($CL_OUT) to report its size again (a \"rescan\"). Nothing on the disks is changed, and it is safe while the computer runs." 'After that the page shows the new size, and G can grow a file system into it.' || return 0
    cl_busy 'Asking the disks for their size...'
    for name in "${names[@]}"; do
        cl_run sh -c 'printf 1 >"$1"' _ "$D_SYS/$name/device/rescan" || failed+="${failed:+, }$name"
    done
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    cl_disk_rescan_report "$failed" "${pairs[@]}"
    return 0
}

cl_disk_rescan_report() {
    # cl_disk_rescan_report FAILED DISK=PIECES_BEFORE... - after the disks were asked: which one has a new size?
    # FAILED: the disks that could not be asked ('' when all could). PIECES: the size in pieces of 512 bytes.
    local failed=$1 pair name before now text=''
    shift
    for pair in "$@"; do
        name=${pair%%=*}; before=${pair#*=}
        cl_disk_sys "$name" size || continue
        [ "$CL_OUT" != "$before" ] || continue
        cl_human $((CL_OUT * 512)); now=$CL_OUT
        cl_human $((before * 512))
        text+="${text:+$'\n'}$name: $CL_OUT before, $now now."
    done
    if [ -n "$text" ]; then
        cl_note OK 'A disk has a new size' "$text" 'The page now shows which file system can use the new space. G grows it.'
    elif [ -n "$failed" ]; then
        cl_note WARN 'Could not ask every disk' "The system did not let the toolbox ask these disks: $failed. The others have the size they had before." 'If a disk should be larger: enlarge the disk in the lab platform first, or restart the VM.'
    else
        cl_note INFO 'No new size' 'Every disk has the size it had before.' 'If a disk should be larger: enlarge the disk in the lab platform first, or restart the VM.'
    fi
    return 0
}

# ---- B: the biggest folders -----------------------------------------------------------

cl_disk_biggest() {
    # B: the 15 largest folders of one file system, on a page of its own. Only reads.
    local mnt show line size path total='' sum=0 n=0 row rc share rest
    local -a sizes=() paths=() names=()
    if [ "${#D_FS_MNT[@]}" -eq 0 ]; then
        cl_note INFO 'Nothing to look into' 'The toolbox found no file system on a disk of this computer.'
        return 0
    fi
    for n in "${!D_FS_MNT[@]}"; do
        cl_disk_short "${D_FS_MNT[n]}" 60
        names+=("$CL_OUT")
    done
    cl_pick 'Biggest folders: in which file system?' "${names[@]}" || return 0
    mnt=${D_FS_MNT[CL_PICK]}
    cl_disk_short "$mnt" 40
    show=$CL_OUT
    cl_busy "Adding up the folders in $show. This can take a minute..."
    # -x: stay inside this one file system. du ends with an error when one folder cannot be read, and timeout ends
    # it after a minute: what it printed until then is still good.
    cl_read -t 60 du -x -B1 --max-depth=1 -- "$mnt"
    rc=$CL_RC
    while IFS=$'\t' read -r size path; do
        [[ $size =~ ^[0-9]{1,18}$ ]] && [ -n "$path" ] || continue
        size=$((10#$size))
        if [ "$path" = "$mnt" ]; then total=$size; continue; fi
        sizes+=("$size"); paths+=("$path")
        sum=$((sum + size))
    done < <(printf '%s\n' "$CL_OUT" | LC_ALL=C sort -rn 2>/dev/null)
    if [ "${#sizes[@]}" -eq 0 ] && [ -z "$total" ]; then
        if [ "$rc" -eq 124 ]; then cl_note WARN 'Not finished in a minute' "Adding up the folders in $show took longer than a minute, so the toolbox stopped. That happens on a very large or a slow disk." 'Nothing was changed.'
        else cl_note WARN 'Could not add up' "The toolbox could not read the folders in $show (the program du is missing or gave no answer)." 'Nothing was changed.'; fi
        return 0
    fi

    cl_page_begin "Biggest folders in $show"
    if [ "$rc" -eq 124 ]; then
        cl_line WARN 'Adding up took longer than a minute, so the toolbox stopped. The list is not complete: it holds the folders that were finished by then.'
    elif [ -n "$total" ]; then
        cl_human "$total"
        cl_line INFO "The files in $show take $CL_OUT in all. The largest folders come first. The toolbox only reads here; it deletes nothing."
    else
        cl_line INFO "The largest folders in $show come first. The toolbox only reads here; it deletes nothing."
    fi
    cl_blank
    printf -v row '%9s  %5s  %s' 'Size' 'Share' 'Folder'
    cl_row "$row"
    for n in "${!sizes[@]}"; do
        [ "$n" -lt 15 ] || break
        cl_human "${sizes[n]}"
        size=$CL_OUT
        share=''
        if [ -n "$total" ] && [ "$total" -gt 0 ]; then share="$((sizes[n] * 100 / total)) %"; fi
        cl_disk_short "${paths[n]}" 54
        printf -v row '%9s  %5s  %s' "$size" "$share" "$CL_OUT"
        cl_row "$row"
    done
    [ "${#sizes[@]}" -eq 0 ] && cl_line '' 'There is no folder in it.'
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ]; then cl_line '' 'Not every folder could be read, so some of these sizes can be too small.'; fi
    [ "${#sizes[@]}" -gt 15 ] && cl_line '' "And $((${#sizes[@]} - 15)) smaller folders."
    if [ -n "$total" ] && [ "$rc" -ne 124 ]; then
        rest=$((total - sum))
        if [ "$rest" -ge "$D_MIB" ]; then
            cl_human "$rest"
            cl_line '' "Files that are directly in $show, not in one of its folders: $CL_OUT."
        fi
    fi
    cl_page_show 'Up/Down scroll   Esc back'
    return 0
}

cl_job_disk() {
    while :; do
        cl_busy 'Reading the disks and file systems...'
        cl_disk_read
        cl_disk_page
        cl_page_show 'G grow a file system   R look for a new disk size   B big folders   Esc back' 'GRB'
        case $CL_KEY in
            G) cl_disk_grow_key ;;
            R) cl_disk_rescan ;;
            B) cl_disk_biggest ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 70-time.sh - Time and time zone: the clock, the time zone and whether a time server
# keeps the clock right, on one page; set the time zone, switch synchronising on, make
# this computer ask your own time server.
#
# Never done here: setting the clock by hand, switching synchronising off.
# ======================================================================================

Z_DROPIN='/etc/systemd/timesyncd.conf.d/90-cyberlab.conf'
Z_WAIT=15
Z_TRUST=30
Z_UNITS=(systemd-timesyncd.service chrony.service chronyd.service ntpsec.service ntp.service ntpd.service openntpd.service)
Z_ZONE=''
Z_LOCAL=''
Z_SHIFT=''
Z_UTC=''
Z_SYNC=''
Z_LAST=''
Z_RESET=0
Z_HOST=''
Z_HOSTONLY=0
Z_SVC='none'
Z_SVC_TEXT=''
Z_UNIT=''
Z_ACTIVE=0
Z_ENABLED=0
Z_MASKED=0
Z_STATUS=0
Z_ADDR=''
Z_NAME=''
Z_DIFF=''
Z_ANSWERED=0
Z_OWN_FILE=0
Z_OWN=''
Z_VERDICT='??'
Z_WHY=''
Z_CAN_ON=0

# ---- small helpers (pure) -------------------------------------------------------------

cl_time_is_zone() {
    # 0 when TEXT can be the name of a time zone, like Australia/Sydney or Etc/GMT+10
    [[ ${1:-} =~ ^[A-Za-z0-9][A-Za-z0-9_+/-]{0,63}$ ]]
}

cl_time_words() {
    # cl_time_words TEXT -> CL_OUT: the words of TEXT (separated by spaces, commas or semicolons) with one space
    # between them, each word only once
    local word out=' '
    local -a words=()
    cl_clean "${1//[,;]/ }"
    read -ra words <<<"$CL_OUT"
    for word in ${words[@]+"${words[@]}"}; do
        [[ $out == *" $word "* ]] || out+="$word "
    done
    cl_trim "$out"
}

cl_time_short() {
    # cl_time_short LIST -> CL_OUT: LIST as it is when it has at most 80 characters, else its first names and how
    # many more there are ('dc01.lab.local dc02.lab.local and 3 more'), never longer than 80.
    # For questions and messages, so that they stay short. The page and the
    # settings file always have the whole list.
    local list=$1 word out='' n=0
    local -a words=()
    if [ "${#list}" -le 80 ]; then CL_OUT=$list; return 0; fi
    read -ra words <<<"$list"
    for word in ${words[@]+"${words[@]}"}; do
        if [ "$n" -eq 0 ]; then
            [ "${#word}" -gt 66 ] && word="${word:0:63}..."
            out=$word
        elif [ $((${#out} + 1 + ${#word})) -le 66 ]; then out+=" $word"
        else break; fi
        n=$((n + 1))
    done
    if [ "$n" -lt "${#words[@]}" ]; then out+=" and $((${#words[@]} - n)) more"; fi
    CL_OUT=$out
}

cl_time_is_servers() {
    # CHECK of cl_ask: nothing at all, or names and IPv4 addresses of time servers separated by spaces.
    # Digits and dots only must be a whole address (10.0.0.555 is a slip of the finger, not a name).
    local word
    local -a words=()
    cl_time_words "${1:-}"
    read -ra words <<<"$CL_OUT"
    for word in ${words[@]+"${words[@]}"}; do
        if [[ $word =~ ^[0-9.]+$ ]]; then cl_is_ipv4 "$word" || return 1
        else cl_is_hostname "$word" || return 1; fi
    done
    return 0
}

cl_time_shift() {
    # cl_time_shift +1100 -> CL_OUT 'UTC+11:00', the way Windows writes it ('' when TEXT is not such a number)
    if [[ ${1:-} =~ ^([+-])([0-9]{2})([0-9]{2})$ ]]; then CL_OUT="UTC${BASH_REMATCH[1]}${BASH_REMATCH[2]}:${BASH_REMATCH[3]}"
    else CL_OUT=''; fi
}

cl_time_stamp() {
    # cl_time_stamp ZONE SECONDS -> CL_OUT like 'Mon 2026-12-28 03:34:30 AEDT|+1100': that moment (seconds since
    # 1970) as a clock in that time zone shows it. ZONE '' = the time zone this computer is set to (not the one of
    # the person's own session). '' when it cannot be said.
    # A short name that is only a number again (like -03) is left out.
    local zone=$1 when=$2 stamp='' short='' off=''
    if [ -n "$zone" ]; then cl_read -t 5 env TZ=":$zone" date -d "@$when" '+%a %Y-%m-%d %H:%M:%S|%Z|%z'
    else cl_read -t 5 env -u TZ date -d "@$when" '+%a %Y-%m-%d %H:%M:%S|%Z|%z'; fi
    if [ "$CL_RC" -ne 0 ] || [[ $CL_OUT != *'|'*'|'* ]]; then CL_OUT=''; return 0; fi
    cl_clean "$CL_OUT"
    IFS='|' read -r stamp short off <<<"$CL_OUT"
    case $short in '' | [+-]*) ;; *) stamp+=" $short" ;; esac
    CL_OUT="$stamp|$off"
}

cl_time_server_text() {
    # -> CL_OUT: the time server systemd-timesyncd names, like 'ntp.ubuntu.com (185.125.190.56)' ('' when none)
    if [ -n "$Z_NAME" ] && [ -n "$Z_ADDR" ] && [ "$Z_NAME" != "$Z_ADDR" ]; then CL_OUT="$Z_NAME ($Z_ADDR)"
    else CL_OUT=${Z_NAME:-$Z_ADDR}; fi
}

cl_time_one_of() {
    # cl_time_one_of LIST - 0 when the time server in use (its name or its address) is one of the words of LIST
    local word
    local -a words=()
    read -ra words <<<"$1"
    for word in ${words[@]+"${words[@]}"}; do
        if [ -n "$Z_NAME" ] && [ "${word,,}" = "${Z_NAME,,}" ]; then return 0; fi
        if [ -n "$Z_ADDR" ] && [ "$word" = "$Z_ADDR" ]; then return 0; fi
    done
    return 1
}

# ---- reading (changes nothing) --------------------------------------------------------

cl_time_read_service() {
    # Which service keeps the clock right, and is it switched on?
    # Z_SVC: timesyncd | chrony | other (a time service the toolbox only knows by name) | none
    local unit pick=''
    Z_SVC='none'; Z_SVC_TEXT=''; Z_UNIT=''; Z_ACTIVE=0; Z_ENABLED=0; Z_MASKED=0
    cl_have systemctl || return 0
    # the one that runs now; when none runs, the first one this computer has that may start; then the first one
    # that is forbidden to start (a mask can stay behind when its service was taken off the computer long ago)
    for unit in "${Z_UNITS[@]}"; do
        if cl_unit_active "$unit"; then pick=$unit; break; fi
    done
    if [ -z "$pick" ]; then
        for unit in "${Z_UNITS[@]}"; do
            if cl_unit_exists "$unit" && ! cl_unit_masked "$unit"; then pick=$unit; break; fi
        done
    fi
    if [ -z "$pick" ]; then
        for unit in "${Z_UNITS[@]}"; do
            if cl_unit_exists "$unit"; then pick=$unit; break; fi
        done
    fi
    [ -n "$pick" ] || return 0
    case $pick in
        systemd-timesyncd.service) Z_SVC='timesyncd' ;;
        chrony.service | chronyd.service) Z_SVC='chrony' ;;
        *) Z_SVC='other' ;;
    esac
    Z_UNIT=$pick
    Z_SVC_TEXT=${pick%.service}
    [ "$Z_SVC" = 'chrony' ] && Z_SVC_TEXT='chrony'
    cl_unit_active "$pick" && Z_ACTIVE=1
    cl_unit_enabled "$pick" && Z_ENABLED=1
    cl_unit_masked "$pick" && Z_MASKED=1
    return 0
}

cl_time_read_sync() {
    # Is the clock synchronised, and what does systemd-timesyncd say about its time server?
    # Needs Z_SVC and Z_ACTIVE (cl_time_read_service). Z_STATUS 1 = the service answered the question,
    # Z_ANSWERED 1 = a time server has answered the service since the service was started.
    local out='' line='' value='' packets=''
    Z_SYNC=''; Z_STATUS=0; Z_ADDR=''; Z_NAME=''; Z_DIFF=''; Z_ANSWERED=0; Z_LAST=''
    if cl_read -t 5 timedatectl show -p NTPSynchronized --value; then
        case $CL_OUT in yes | no) Z_SYNC=$CL_OUT ;; esac
    fi
    # asked only while the service runs: the question itself can start a service that is switched off
    if [ "$Z_SVC" != 'timesyncd' ] || [ "$Z_ACTIVE" != 1 ]; then return 0; fi
    cl_read -t 5 timedatectl timesync-status || return 0
    out=$CL_OUT
    [[ $out == *'Server:'* ]] || return 0
    Z_STATUS=1
    while IFS= read -r line; do
        cl_clean "$line"
        cl_trim "$CL_OUT"
        line=$CL_OUT
        case $line in
            'Server:'*)
                cl_trim "${line#Server:}"
                value=$CL_OUT
                Z_ADDR=${value%% *}
                Z_NAME=''
                if [[ $value == *'('*')'* ]]; then Z_NAME=${value#*\(}; Z_NAME=${Z_NAME%%\)*}; fi
                case $Z_ADDR in 'n/a' | '(null)' | '-') Z_ADDR='' ;; esac
                case $Z_NAME in 'n/a' | 'null' | '-') Z_NAME='' ;; esac
                ;;
            'Offset:'*) cl_trim "${line#Offset:}"; Z_DIFF=$CL_OUT ;;
            'Packet count:'*) cl_trim "${line#Packet count:}"; packets=$CL_OUT ;;
        esac
    done <<<"$out"
    if [ -n "$Z_DIFF" ]; then Z_ANSWERED=1
    elif [[ $packets =~ ^[0-9]{1,15}$ ]] && [ "$((10#$packets))" -gt 0 ]; then Z_ANSWERED=1; fi
    if [ "$Z_ANSWERED" = 1 ] && cl_time_last_answer; then Z_LAST=$CL_OUT; fi
    return 0
}

cl_time_read_host() {
    # Does VMware Tools also set this clock, from the computer that runs the VM? Z_HOST: on | off | '' (no VMware
    # Tools here, or it did not say). Only asks; "timesync status" changes nothing.
    Z_HOST=''
    cl_have vmware-toolbox-cmd || return 0
    cl_read -t 5 vmware-toolbox-cmd timesync status
    cl_trim "$CL_OUT"
    case $CL_OUT in
        Enabled) Z_HOST='on' ;;
        Disabled) Z_HOST='off' ;;
    esac
    return 0
}

cl_time_last_answer() {
    # How many seconds ago did a time server last answer systemd-timesyncd? -> CL_OUT, 1 when that cannot be read.
    # Ask only while the service runs: the question itself can start a service that is switched off.
    local when='' then='' now=''
    if ! cl_read -t 5 env TZ=UTC0 timedatectl show-timesync -p NTPMessage --value; then CL_OUT=''; return 1; fi
    when=$CL_OUT
    CL_OUT=''
    [[ $when == *'DestinationTimestamp='* ]] || return 1
    when=${when#*DestinationTimestamp=}
    when=${when%%,*}
    # "Sun 2026-12-27 22:07:52 UTC": the day of the week is left out, the rest is what date reads
    [[ $when =~ ([0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2})\ UTC ]] || return 1
    when=${BASH_REMATCH[1]}
    if ! cl_read -t 5 env TZ=UTC0 date -d "$when UTC" +%s; then CL_OUT=''; return 1; fi
    then=$CL_OUT
    CL_OUT=''
    [[ $then =~ ^[0-9]{1,15}$ ]] || return 1
    printf -v now '%(%s)T' -1
    # the clock may have been set back since the answer came: then it came "now"
    if [ "$now" -lt "$then" ]; then CL_OUT=0; else CL_OUT=$((now - then)); fi
    return 0
}

cl_time_in_touch() {
    # 0 when the time service heard from a time server not long ago (Z_LAST; its longest pause between two questions
    # is 34 minutes). With that, a clock that does not count as synchronised was set by something else a moment ago
    # (the platform after a pause or a snapshot of the VM, VMware Tools, somebody by hand) and is put right again
    # by the service itself: nothing to worry about, and not "no time server answers".
    [[ $Z_LAST =~ ^[0-9]+$ ]] && [ "$Z_LAST" -le 2400 ]
}

cl_time_read_clock() {
    # The time zone and the time of day as this computer has them now.
    local now='' line=''
    Z_ZONE=''; Z_LOCAL=''; Z_SHIFT=''; Z_UTC=''
    if cl_read -t 5 timedatectl show -p Timezone --value && cl_time_is_zone "$CL_OUT"; then Z_ZONE=$CL_OUT; fi
    # when the system does not say: where /etc/localtime points (that is what the clock follows), then /etc/timezone
    if [ -z "$Z_ZONE" ]; then
        cl_read readlink -f /etc/localtime
        line=$CL_OUT
        if [[ $line == */zoneinfo/* ]] && cl_time_is_zone "${line##*/zoneinfo/}"; then Z_ZONE=${line##*/zoneinfo/}; fi
    fi
    if [ -z "$Z_ZONE" ] && [ -r /etc/timezone ]; then
        line=''
        IFS= read -r line </etc/timezone
        cl_trim "$line"
        cl_time_is_zone "$CL_OUT" && Z_ZONE=$CL_OUT
    fi
    printf -v now '%(%s)T' -1
    cl_time_stamp '' "$now"
    if [ -n "$CL_OUT" ]; then
        Z_LOCAL=${CL_OUT%%|*}
        cl_time_shift "${CL_OUT##*|}"
        Z_SHIFT=$CL_OUT
    fi
    if cl_read -t 5 env TZ=UTC0 date -d "@$now" '+%a %Y-%m-%d %H:%M:%S UTC'; then
        cl_clean "$CL_OUT"
        Z_UTC=$CL_OUT
    fi
    return 0
}

cl_time_read_own() {
    # The time servers the toolbox set earlier: the NTP= lines of its own settings file, read the way the time
    # service reads them (an empty NTP= clears what came before, every other one adds to the list).
    local line='' all=''
    Z_OWN_FILE=0; Z_OWN=''
    [ -f "$Z_DROPIN" ] || return 0
    Z_OWN_FILE=1
    [ -r "$Z_DROPIN" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        case $line in
            'NTP='*)
                cl_trim "${line#NTP=}"
                if [ -z "$CL_OUT" ]; then all=''; else all+=" $CL_OUT"; fi
                ;;
        esac
    done <"$Z_DROPIN"
    cl_time_words "$all"
    Z_OWN=$CL_OUT
    return 0
}

cl_time_judge() {
    # The verdict from what was read: Z_VERDICT (OK | WARN | ??), Z_WHY (what is wrong and which key helps),
    # Z_CAN_ON (1 when S has something to switch on).
    local svc="the time service ($Z_SVC_TEXT)" fix=''
    Z_VERDICT='OK'; Z_WHY=''; Z_CAN_ON=0; Z_RESET=0; Z_HOSTONLY=0
    if [ "$Z_SVC" = 'none' ]; then
        case $Z_SYNC in
            yes) ;;
            no) Z_VERDICT='WARN'; Z_WHY='The clock is not synchronised, and the toolbox found no time service on this computer that could do it. On Ubuntu the package systemd-timesyncd brings one; this version of the toolbox does not install it.' ;;
            *) Z_VERDICT='??' ;;
        esac
        return 0
    fi
    if [ "$Z_MASKED" = 1 ] || [ "$Z_ACTIVE" != 1 ] || [ "$Z_ENABLED" != 1 ]; then
        Z_VERDICT='WARN'
        if [ "$Z_MASKED" = 1 ]; then
            Z_WHY="Synchronising is switched off: $svc is forbidden to start (masked), so nothing keeps the clock right."
            fix=' S lifts that and switches it on.'
        elif [ "$Z_ACTIVE" != 1 ]; then
            Z_WHY="Synchronising is switched off: $svc does not run, so nothing keeps the clock right."
            fix=' S switches it on.'
        else
            Z_WHY="Synchronising only lasts until the next restart: $svc runs now, but does not start by itself with the computer."
            fix=' S makes it start by itself.'
        fi
        if [ "$Z_SVC" = 'other' ]; then Z_WHY+=' The toolbox does not know this service well enough to switch it on.'
        else Z_CAN_ON=1; Z_WHY+=$fix; fi
        return 0
    fi
    case $Z_SYNC in
        no)
            if [ "$Z_SVC" = 'timesyncd' ] && [ "$Z_ANSWERED" = 1 ] && cl_time_in_touch; then Z_RESET=1; return 0; fi
            Z_VERDICT='WARN'
            if [ "$Z_ANSWERED" = 1 ]; then Z_WHY='Synchronising is switched on, but the clock is no longer synchronised: no time server has answered for a long time.'
            else Z_WHY='Synchronising is switched on, but no time server has answered yet, so the clock is not synchronised.'; fi
            ;;
        yes)
            # the system's "synchronised" only says that something has set the clock: VMware Tools does that too,
            # without any time server. So "a time server keeps it right" is said only when one has answered.
            if [ "$Z_SVC" = 'timesyncd' ] && [ "$Z_STATUS" = 1 ] && [ "$Z_ANSWERED" != 1 ]; then
                if [ "$Z_HOST" = 'on' ]; then Z_HOSTONLY=1
                else
                    Z_VERDICT='WARN'
                    Z_WHY='The system counts the clock as synchronised, but no time server has answered since the time service was last started, so nothing that the toolbox can see keeps it right now.'
                fi
            fi
            ;;
        *) Z_VERDICT='??' ;;
    esac
    if [ "$Z_VERDICT" = 'WARN' ] && [ "$Z_SVC" = 'timesyncd' ]; then
        if [ -n "$Z_OWN" ]; then
            cl_time_short "$Z_OWN"
            Z_WHY+=" It asks your own time servers ($CL_OUT): check that they are right and switched on. N changes them."
        else Z_WHY+=' In a closed lab network the public time servers cannot be reached: N sets your own.'; fi
    fi
    return 0
}

cl_time_read() {
    # Reads everything the page shows. Changes nothing.
    cl_time_read_service
    cl_time_read_sync
    cl_time_read_host
    cl_time_read_clock
    cl_time_read_own
    cl_time_judge
    return 0
}

cl_time_settled() {
    # 0 when the time service has what it needs: systemd-timesyncd got an answer from a time server since it was
    # started; with another service, the clock counts as synchronised.
    if [ "$Z_SVC" = 'timesyncd' ]; then
        [ "$Z_ANSWERED" = 1 ] && return 0
        return 1
    fi
    [ "$Z_SYNC" = 'yes' ] && return 0
    return 1
}

cl_time_wait() {
    # Looks once a second, for up to Z_WAIT seconds, whether a time server has answered -> 0 when one has.
    # It counts its looks as well as the seconds: the seconds come from the very clock that may be set while this
    # waits, and after a jump backwards a wait measured by the clock alone would last as long as the jump.
    local end=$((SECONDS + Z_WAIT)) looks=0
    while :; do
        cl_time_read_service
        cl_time_read_sync
        cl_time_settled && return 0
        looks=$((looks + 1))
        [ "$looks" -le "$Z_WAIT" ] && [ "$SECONDS" -lt "$end" ] || return 1
        sleep 1
    done
}

cl_time_why_silent() {
    # cl_time_why_silent SECONDS_SINCE_1970 -> CL_OUT: what the time service wrote into the system log since that
    # moment about servers it could not use: 'refused' (a server answered, but its time is not trusted), 'timeout'
    # (no answer came back), or '' when the log says nothing the toolbox knows. Reads only.
    local since=$1 out=''
    CL_OUT=''
    [[ $since =~ ^[0-9]+$ ]] || return 0
    cl_read journalctl -u "$Z_UNIT" --since "@$since" -n 50 -o cat --no-pager -q
    out=$CL_OUT
    CL_OUT=''
    case $out in
        *'too large root distance'*) CL_OUT='refused' ;;
        *'Timed out waiting for reply'*) CL_OUT='timeout' ;;
    esac
    return 0
}

cl_time_trial() {
    # 0 in a trial run (CL_DRYRUN): nothing was changed, so there is nothing to wait for and nothing to report.
    [ "$CL_DRYRUN" = 1 ] || return 1
    cl_note INFO 'Trial run' 'Nothing was changed.'
    return 0
}

# ---- the page -------------------------------------------------------------------------

cl_time_page() {
    # Builds the page from what cl_time_read found.
    local text='' svc="The time service ($Z_SVC_TEXT)"
    cl_page_begin 'Time and time zone'
    case $Z_VERDICT in
        OK)
            if [ "$Z_RESET" = 1 ]; then cl_line OK 'The time service of this computer is in touch with a time server and keeps the clock right.'
            elif [ "$Z_HOSTONLY" = 1 ]; then cl_line OK 'VMware Tools keeps the clock of this VM in step with the computer that runs it. No time server has answered the time service of this system itself.'
            else cl_line OK 'The clock of this computer is synchronised with a time server.'; fi
            ;;
        WARN) cl_line WARN "$Z_WHY" ;;
        *) cl_line '??' 'The toolbox could not find out whether the clock of this computer is synchronised: the system did not answer that question.' ;;
    esac
    cl_line INFO 'Why it matters: sign-in to a Windows domain fails when the clocks differ by more than five minutes, and logs from different machines only line up with the right time.'

    cl_head 'The clock'
    if [ -n "$Z_LOCAL" ]; then cl_kv 'Local time' "$Z_LOCAL"
    else cl_line '??' 'Local time: the toolbox could not read the clock.'; fi
    if [ -n "$Z_ZONE" ]; then cl_kv 'Time zone' "$Z_ZONE${Z_SHIFT:+ ($Z_SHIFT)}"
    else cl_line '??' "Time zone: the toolbox could not read its name${Z_SHIFT:+ (the clock is shown in $Z_SHIFT)}."; fi
    [ -n "$Z_UTC" ] && cl_kv 'Universal time' "$Z_UTC"
    case $Z_ZONE in
        Etc/UTC | UTC | Etc/UCT | UCT | Etc/Universal | Universal | Etc/Zulu | Zulu)
            cl_line INFO 'The time zone is UTC, as on a freshly installed server: local time has no offset for your country. Z sets your time zone.'
            ;;
    esac

    cl_head 'Keeping the clock right'
    case $Z_SYNC in
        yes)
            if [ "$Z_SVC" = 'timesyncd' ] && [ "$Z_STATUS" = 1 ] && [ "$Z_ANSWERED" != 1 ]; then cl_line OK 'The clock counts as synchronised: the system says that something has set it.'
            else cl_line OK 'The clock counts as synchronised: a time server has set it.'; fi
            ;;
        no)
            if [ "$Z_RESET" = 1 ]; then
                cl_updates_ago "$Z_LAST"
                cl_line INFO "Something other than the time service set the clock a moment ago - for example the platform that runs this VM, after a pause or a snapshot, or somebody by hand. The time service puts it right again by itself: a time server answered it $CL_OUT."
            else cl_line WARN 'The clock is not synchronised: no time server keeps it right now.'; fi
            ;;
        *) cl_line '??' 'Synchronised or not: the system did not say.' ;;
    esac
    if [ "$Z_SVC" = 'none' ]; then
        if [ "$Z_SYNC" = 'yes' ]; then cl_line INFO 'The toolbox found no time service that it knows on this computer (systemd-timesyncd or chrony), so it cannot say what keeps the clock right.'
        else cl_line WARN 'The toolbox found no time service on this computer (it looks for systemd-timesyncd and chrony), so it seems that nothing keeps the clock right.'; fi
    elif [ "$Z_MASKED" = 1 ]; then cl_line WARN "$svc is forbidden to start (masked)."
    elif [ "$Z_ACTIVE" != 1 ]; then cl_line WARN "$svc is switched off."
    elif [ "$Z_ENABLED" != 1 ]; then cl_line WARN "$svc runs now, but does not start by itself with the computer."
    else cl_line OK "$svc is on and starts by itself."; fi
    if [ "$Z_SVC" = 'timesyncd' ] && [ "$Z_ACTIVE" = 1 ]; then
        cl_time_server_text
        text=$CL_OUT
        if [ "$Z_STATUS" != 1 ]; then cl_line '??' 'Time server in use: the time service did not say.'
        elif [ "$Z_ANSWERED" = 1 ]; then
            cl_kv 'Time server in use' "${text:-none at the moment}"
            case $Z_DIFF in
                '') ;;
                *us) cl_kv 'Last difference' "$Z_DIFF (us = millionths of a second)" ;;
                *ms) cl_kv 'Last difference' "$Z_DIFF (ms = thousandths of a second)" ;;
                *) cl_kv 'Last difference' "$Z_DIFF" ;;
            esac
        elif [ "$Z_HOSTONLY" = 1 ]; then cl_line INFO "No time server has answered since the time service was last started.${text:+ It is asking: $text.}"
        else cl_line WARN "No time server has answered since the time service was last started.${text:+ It is asking: $text.}"; fi
    elif [ "$Z_ACTIVE" = 1 ] && { [ "$Z_SVC" = 'chrony' ] || [ "$Z_SVC" = 'other' ]; }; then
        cl_line INFO 'Which time server it asks is not shown here: this version of the toolbox reads that only from systemd-timesyncd, the time service that comes with Ubuntu.'
    fi
    case $Z_HOST in
        on) cl_kv 'VMware Tools' 'also sets this clock: it keeps it in step with the computer that runs this VM' ;;
        off) cl_kv 'VMware Tools' 'does not set this clock (its time sync is switched off)' ;;
    esac
    if [ "$Z_OWN_FILE" = 1 ]; then
        if [ -z "$Z_OWN" ]; then cl_line INFO "The toolbox's own file for time servers is there ($Z_DROPIN), but it names no server."
        elif [ "$Z_SVC" = 'timesyncd' ]; then cl_line INFO "Time servers set with this toolbox: $Z_OWN. N changes them or takes them away again."
        else cl_line INFO "Time servers set with this toolbox earlier: $Z_OWN. They are not in use: they were written for systemd-timesyncd, which is not the time service here."; fi
    fi
}

# ---- Z: the time zone -----------------------------------------------------------------

cl_time_zone() {
    # Z: choose a time zone from the system's own list and set it. The old one is remembered for Put it back.
    local old=$Z_ZONE new='' line='' now='' before='' after='' dir='' text=''
    local title='Time zone - type a part of the name, like syd'
    local -a zones=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_busy 'Reading the list of time zones...'
    if cl_read -t 15 timedatectl list-timezones; then
        while IFS= read -r line; do
            cl_time_is_zone "$line" && zones+=("$line")
        done <<<"$CL_OUT"
    fi
    if [ "${#zones[@]}" -eq 0 ]; then
        cl_note FAIL 'No list of time zones' 'The system did not give the toolbox its list of time zones, so the toolbox cannot change the time zone on this computer. Nothing was changed.'
        return 0
    fi
    # the list only narrows while typing on the coloured screen; as plain text it takes a whole name
    [ "$CL_MODE" = 'tui' ] || title='Time zone - type its whole name, like Australia/Sydney'
    cl_pick "$title" "${zones[@]}" || return 0
    new=${zones[CL_PICK]}
    if [ "$new" = "$old" ]; then cl_note INFO 'Nothing to change' "The time zone of this computer is $new already."; return 0; fi

    printf -v now '%(%s)T' -1
    cl_time_stamp '' "$now"
    if [ -n "$CL_OUT" ]; then
        before=${CL_OUT%%|*}
        cl_time_shift "${CL_OUT##*|}"
        before+="${CL_OUT:+ ($CL_OUT)}"
    fi
    cl_time_stamp "$new" "$now"
    if [ -n "$CL_OUT" ]; then
        after=${CL_OUT%%|*}
        cl_time_shift "${CL_OUT##*|}"
        after+="${CL_OUT:+ ($CL_OUT)}"
    fi
    if [ -n "$before" ] && [ -n "$after" ]; then text="Local time now: $before. With $new it is: $after."; fi
    if [ -n "$old" ]; then
        cl_confirm "Change the time zone from $old to $new?" "$text" 'Only the time zone changes; the clock itself is not touched. Programs that run already may show the old time zone until they are started again. A restart of the computer makes sure.' "Toolbox > Put it back sets it to $old again." || return 0
        cl_undo_begin time "Time: time zone set to $new" || { cl_note FAIL 'Not changed' 'The note for Put it back could not be saved, so nothing was changed.'; return 0; }
        dir=$CL_UNDO_DIR
        cl_undo_note oldzone "$old"
        cl_undo_end
    else
        cl_confirm "Set the time zone to $new?" "$text" 'Only the time zone changes; the clock itself is not touched. Programs that run already may show the old time zone until they are started again. A restart of the computer makes sure.' 'The toolbox could not read which time zone is set now, so Put it back cannot undo this change.' || return 0
    fi
    cl_busy 'Setting the time zone...'
    if ! cl_run timedatectl set-timezone "$new"; then
        cl_clean "$CL_OUT"
        text=$CL_OUT
        [ -n "$dir" ] && cl_put_back "$dir"
        cl_time_read_clock
        cl_note FAIL 'Not changed' "The system did not take the time zone $new${text:+: $text}" "The time zone of this computer is ${Z_ZONE:-not readable} now."
        return 0
    fi
    cl_time_trial && return 0
    cl_time_read
    if [ "$Z_ZONE" != "$new" ]; then
        cl_note WARN 'The time zone did not take' "The system accepted the change, but it still names ${Z_ZONE:-no time zone} as its time zone. The page shows what is set."
        return 0
    fi
    cl_note OK 'Time zone set' "The time zone of this computer is now $new${Z_SHIFT:+ ($Z_SHIFT)}. Local time: ${Z_LOCAL:-not readable}." 'Programs that were running already may show the old time zone until they are started again. A restart of the computer makes sure.' "${old:+To undo it: Toolbox > Put it back.}"
    return 0
}

# ---- S: synchronising on --------------------------------------------------------------

cl_time_sync_on() {
    # S: switches the time service on, now and at every start of the computer. Never switches it off.
    local masked=$Z_MASKED text='' server='' hint='' cmd=''
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "$Z_CAN_ON" != 1 ]; then
        case $Z_SVC in
            none) cl_note INFO 'No time service here' 'The toolbox found no time service on this computer, so there is nothing to switch on. This version of the toolbox does not install one. On Ubuntu the one that comes with the system is the package systemd-timesyncd. Nothing was changed.' ;;
            other) cl_note INFO 'Not in this version' "The clock of this computer is kept by $Z_SVC_TEXT. This version of the toolbox only switches systemd-timesyncd and chrony on, so it cannot do that here. Nothing was changed." ;;
            *)
                if [ "$Z_VERDICT" = 'WARN' ]; then cl_note INFO 'It is switched on already' "$Z_WHY" 'Nothing was changed.'
                else cl_note OK 'It is switched on already' 'Synchronising is switched on. Nothing was changed.'; fi
                ;;
        esac
        return 0
    fi
    if [ "$Z_ACTIVE" = 1 ] && [ "$masked" != 1 ]; then
        cl_confirm 'Let the time service start by itself with the computer?' "The time service of this computer ($Z_SVC_TEXT) runs now, but it would not start again after a restart of the computer. The toolbox switches that on, so that the clock is kept right from then on too." 'This is not in the list under Put it back: the toolbox never switches synchronising off.' || return 0
    else
        [ "$masked" = 1 ] && text='The service was forbidden to start (masked). The toolbox lifts that first.'
        cl_confirm 'Switch synchronising of the clock on?' "The time service of this computer ($Z_SVC_TEXT) is started, and from now on it starts by itself with the computer. It asks a time server for the right time and keeps the clock by it - what Windows calls Internet time. If the clock is wrong now, it jumps to the right time when a server answers." "$text" 'This is not in the list under Put it back: the toolbox never switches synchronising off.' || return 0
    fi
    cl_busy 'Switching synchronising on...'
    if [ "$masked" = 1 ] && ! cl_run systemctl unmask "$Z_UNIT"; then
        cl_clean "$CL_OUT"
        cl_note FAIL 'Not switched on' "The time service is still forbidden to start${CL_OUT:+: $CL_OUT}" 'Nothing was changed.'
        return 0
    fi
    if ! cl_run timedatectl set-ntp true; then
        cl_clean "$CL_OUT"
        text=''
        [ "$masked" = 1 ] && text='The time service is no longer forbidden to start; that part was done.'
        cl_note FAIL 'Not switched on' "The system did not switch synchronising on${CL_OUT:+: $CL_OUT}" "$text" 'Every step is in the log (Toolbox > What the toolbox did).'
        return 0
    fi
    cl_time_trial && return 0
    cl_busy "Waiting for a time server to answer (up to $Z_WAIT seconds)..."
    cl_time_wait
    cl_time_read
    if [ "$Z_CAN_ON" = 1 ]; then
        if [ "$Z_MASKED" = 1 ]; then text='is still forbidden to start'
        elif [ "$Z_ACTIVE" != 1 ]; then
            text='still does not run'
            # the command is a text of its own, so that it stands whole on one line of the message
            hint='Why it did not start is in the system log. This command shows the last lines of it:'
            cmd="sudo journalctl -u ${Z_UNIT%.service} -n 20"
        else text='still does not start by itself with the computer'; fi
        cl_note FAIL 'Not switched on' "The system accepted the request, but the time service ($Z_SVC_TEXT) $text." 'What the toolbox ran is in the log (Toolbox > What the toolbox did).' "$hint" "$cmd"
    elif [ "$Z_VERDICT" = 'OK' ]; then
        # "synchronised with ..." only when a server has answered since the start: the system's own yes stays for
        # hours after the last answer, so by itself it does not show that the service has reached a server now
        cl_time_server_text
        server=$CL_OUT
        if [ "$Z_ANSWERED" = 1 ] && [ -n "$server" ]; then text="The clock of this computer is synchronised with the time server $server."
        else text="The time service${Z_SVC_TEXT:+ ($Z_SVC_TEXT)} is switched on, and the system counts the clock as synchronised."; fi
        cl_note OK 'Synchronising is on' "$text Local time: ${Z_LOCAL:-not readable}." 'From now on the time service starts by itself with the computer.'
    elif [ "$Z_VERDICT" = 'WARN' ]; then
        cl_note WARN 'Switched on, but no time server answered yet' "$Z_WHY" 'The time service keeps trying by itself. The page shows it as soon as a time server has answered.'
    else
        cl_note INFO 'Switched on' 'Synchronising is switched on. The system did not say whether the clock is synchronised yet; the page shows it when it does.'
    fi
    return 0
}

# ---- N: your own time server ----------------------------------------------------------

cl_time_servers_off() {
    # N with an empty answer: takes the toolbox's own time servers away again. Its file is removed (a copy is kept
    # for Put it back) and the time service is started again.
    local dir='' text='' server='' short=''
    cl_time_short "$Z_OWN"
    short=$CL_OUT
    if [ -n "$Z_OWN" ]; then text="Set now: $short. The toolbox removes its own settings file with them and starts the time service again."
    else text='The settings file of the toolbox names no time server now. The toolbox removes that file and starts the time service again.'; fi
    cl_confirm 'Take your own time servers away again?' "$text" 'After that this computer asks the time servers it had before: the public one of the system, or the one the network hands out.' 'Toolbox > Put it back brings the file back.' || return 0
    cl_undo_begin time "Time: own time servers taken away${short:+ ($short)}" || { cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; }
    dir=$CL_UNDO_DIR
    cl_undo_save "$Z_DROPIN" || { cl_undo_drop; cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; }
    cl_undo_end
    cl_busy 'Taking your own time servers away...'
    if ! cl_run rm -f -- "$Z_DROPIN"; then
        cl_clean "$CL_OUT"
        text=$CL_OUT
        cl_put_back "$dir"
        cl_note FAIL 'Not changed' "The file $Z_DROPIN could not be removed${text:+: $text}"
        return 0
    fi
    if ! cl_run systemctl restart "$Z_UNIT"; then
        cl_clean "$CL_OUT"
        cl_note FAIL 'The time service did not start again' "The file with your own time servers is removed, but the time service could not be started again${CL_OUT:+: $CL_OUT}" 'S on the page switches it on again. Toolbox > Put it back brings the file back.'
        return 0
    fi
    cl_time_trial && return 0
    cl_busy "Waiting for a time server to answer (up to $Z_WAIT seconds)..."
    cl_time_wait
    cl_time_read
    cl_time_server_text
    server=$CL_OUT
    if [ "$Z_ANSWERED" = 1 ] && [ -n "$server" ]; then
        cl_note OK 'Taken away' "Your own time servers are gone. This computer now gets its time from $server."
    else
        cl_note WARN 'Taken away, but no time server answered yet' "Your own time servers are gone, but in $Z_WAIT seconds no other time server has answered.${server:+ The time service is asking: $server.}" 'In a closed lab network the public time servers cannot be reached: N sets your own again, or Toolbox > Put it back brings the old ones back.'
    fi
    return 0
}

cl_time_servers_report() {
    # cl_time_servers_report SERVERS SINCE - after the time service was started again with the person's own
    # servers: says which server answered, or that none did and what to check.
    local servers=$1 since=$2 server='' why='' from="from: $1" named=" ($1)"
    local check='What to check: the name or address (can this computer find it?); that the server is switched on and gives out the time; that port 123 (UDP) is open between this computer and the server.'
    local stays='The change stays: this computer keeps asking, and the page shows it when a server answers. To go back to how it was: Toolbox > Put it back.'
    if [ "${#servers}" -gt 80 ]; then from='from the time servers you named'; named=''; fi
    cl_time_server_text
    server=$CL_OUT
    if [ "$Z_ANSWERED" = 1 ] && [ -n "$server" ]; then
        if cl_time_one_of "$servers"; then
            cl_note OK 'The time server answered' "This computer now gets its time from $server.${Z_DIFF:+ When it answered, the clock differed from it by $Z_DIFF.}" "Local time: ${Z_LOCAL:-not readable}." 'To go back to how it was: Toolbox > Put it back.'
        else
            # a name of any length can come from the network: the whole of it is on the page
            [ "${#server}" -le 60 ] || server="${server:0:57}..."
            cl_note WARN 'Another time server answered' "A time server answered, but not one you named: $server. The network hands that one out, and this computer asks it as long as it gets no answer $from." "$check" "$stays"
        fi
        return 0
    fi
    if [ "$Z_STATUS" != 1 ]; then
        cl_note WARN 'Set, but the answer is not known' "Your time servers are set$named and the time service was started again, but it did not tell the toolbox whether a server has answered." "$stays"
        return 0
    fi
    cl_time_why_silent "$since"
    case $CL_OUT in
        refused)
            cl_note WARN 'A time server answered, but is not followed' "The toolbox waited $Z_WAIT seconds. The system log says a server did answer, but that server says of itself that its clock may be off by more than $Z_TRUST seconds, and this computer does not follow such a server. So nothing sets the clock yet." 'That is decided on the server: it needs a time source of its own that it trusts. Or name another time server.' "$stays"
            return 0
            ;;
        timeout) why='The system log says the question was sent, but no answer came back.' ;;
    esac
    cl_note WARN 'No time server answered yet' "The toolbox waited $Z_WAIT seconds, and no answer has come so far $from.${why:+ $why}" "$check" "$stays"
    return 0
}

cl_time_servers() {
    # N: makes systemd-timesyncd ask the person's own time servers, with one settings file of the toolbox's own.
    local servers='' label='' dir='' text='' since='' public='' ask='' one='' two=''
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    case $Z_SVC in
        timesyncd) ;;
        none)
            cl_note INFO 'No time service here' 'The toolbox found no time service on this computer, so there is nothing it could give a time server to. This version of the toolbox cannot do that here. Nothing was changed.'
            return 0
            ;;
        *)
            text=''
            [ "$Z_SVC" = 'chrony' ] && text='With chrony the time servers are named in its own settings files, in the folder /etc/chrony.'
            cl_note INFO 'Not in this version' "The clock of this computer is kept by $Z_SVC_TEXT. This version of the toolbox sets your own time server only for systemd-timesyncd, the time service that comes with Ubuntu, so it cannot do that here. Nothing was changed." "$text"
            return 0
            ;;
    esac
    if [ "$Z_MASKED" = 1 ] || [ "$Z_ACTIVE" != 1 ]; then
        cl_note INFO 'Synchronising is switched off' 'Switch it on first: S on the page. After that N sets your own time server. Nothing was changed.'
        return 0
    fi
    label='The name or the address of your own time server, for example the domain controller of the lab (several: with a space between them)'
    if [ "$Z_OWN_FILE" = 1 ]; then
        if [ -z "$Z_OWN" ]; then label+='. Leave it empty to take the settings file of the toolbox away again'
        elif [ "${#Z_OWN}" -le 60 ]; then label+=". Set now: $Z_OWN - leave it empty to take them away again"
        else label+='. Leave it empty to take the ones that are set now away again'; fi
    fi
    cl_ask "$label" '' cl_time_is_servers 'Only names like dc01.lab.local or addresses like 10.0.0.5.' || return 0
    cl_time_words "$CL_ANSWER"
    servers=$CL_OUT
    if [ -z "$servers" ]; then
        if [ "$Z_OWN_FILE" = 1 ]; then cl_time_servers_off
        else cl_note INFO 'Nothing typed' 'No time server was typed, so nothing was changed.'; fi
        return 0
    fi
    cl_time_is_servers "$servers" || { cl_note INFO 'Not changed' 'That is not a list of names or addresses of time servers. Nothing was changed.'; return 0; }

    # The question should fit into its window without scrolling (16 lines of 62 characters on an 80 x 24 screen). So
    # what is named in passing stays short, and a long list gets its explanation as one paragraph instead of three.
    if [ "${#servers}" -gt 80 ]; then public=''
    elif [ -n "$Z_OWN" ]; then
        public=', no longer what was set before'
        [ "${#Z_OWN}" -le 40 ] && public+=" ($Z_OWN)"
    elif [ -n "${Z_NAME:-$Z_ADDR}" ]; then
        public=', no longer the one it uses now'
        text=${Z_NAME:-$Z_ADDR}
        [ "${#text}" -le 40 ] && public+=" ($text)"
    else public=', no longer the public one of the system'; fi
    text='The toolbox writes this into a settings file of its own. Toolbox > Put it back takes it away again.'
    if [[ $servers == *' '* ]]; then
        ask="Use these time servers from now on?  $servers"
        one="This computer then asks these servers for the time$public. It also follows a server that does not check its own clock against a better one, as a domain controller in a closed lab does."
        two='The time service is started again. When a server answers, the clock is set by it; if it is wrong now, it jumps.'
    else
        ask="Use this time server from now on?  $servers"
        one="This computer then asks that server for the time$public. It also follows a server that does not check its own clock against a better one, as a domain controller in a closed lab does."
        two='The time service is started again. When the server answers, the clock is set by it; if it is wrong now, it jumps.'
    fi
    if [ "${#servers}" -gt 80 ]; then cl_confirm "$ask" "$one $two $text" || return 0
    else cl_confirm "$ask" "$one" "$two" "$text" || return 0; fi
    cl_time_short "$servers"
    cl_undo_begin time "Time: own time servers set ($CL_OUT)" || { cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; }
    dir=$CL_UNDO_DIR
    cl_undo_save "$Z_DROPIN" || { cl_undo_drop; cl_note FAIL 'Not changed' 'The copy of the old settings could not be saved, so nothing was changed.'; return 0; }
    cl_undo_end
    cl_busy 'Setting your own time servers...'
    if ! cl_run mkdir -p -- "${Z_DROPIN%/*}"; then
        cl_clean "$CL_OUT"
        text=$CL_OUT
        cl_put_back "$dir"
        cl_note FAIL 'Not changed' "The folder ${Z_DROPIN%/*} could not be made${text:+: $text}"
        return 0
    fi
    if ! cl_write_file "$Z_DROPIN" 0644 "# Written by the CyberLAB toolbox (Time and time zone): the time servers this computer asks.
# The empty NTP= line clears servers named in other settings files, so that only these are asked.
# RootDistanceMaxSec lets this computer follow a server that does not check its own clock
# against a better one, like a domain controller in a closed lab.
# To take this file away: in the CyberLAB toolbox, Toolbox > Put it back.
[Time]
NTP=
NTP=$servers
RootDistanceMaxSec=$Z_TRUST"; then
        cl_put_back "$dir"
        cl_note FAIL 'Not changed' "The file $Z_DROPIN could not be written."
        return 0
    fi
    printf -v since '%(%s)T' -1
    if ! cl_run systemctl restart "$Z_UNIT"; then
        cl_clean "$CL_OUT"
        cl_note FAIL 'The time service did not start again' "Your time servers are written, but the time service could not be started again${CL_OUT:+: $CL_OUT}" 'To go back to how it was: Toolbox > Put it back. If the page then shows synchronising as switched off, S on the page switches it on again.'
        return 0
    fi
    cl_time_trial && return 0
    cl_busy "Waiting for a time server to answer (up to $Z_WAIT seconds)..."
    cl_time_wait
    cl_time_read
    cl_time_servers_report "$servers" "$since"
    return 0
}

# ---- Put it back ----------------------------------------------------------------------

cl_undo_after_time() {
    # After a record of this job is put back: the old time zone is set again (when the record remembers one), and
    # the time service is started again when the record holds the toolbox's own file with time servers, so that
    # the service reads what is in force now. A service that is switched off stays off.
    local dir=$1 zone='' n='' path='' existed='' rc=0 problem=''
    if cl_undo_get "$dir" oldzone && [ -n "$CL_OUT" ]; then
        zone=$CL_OUT
        if ! cl_time_is_zone "$zone"; then rc=1; problem='the record does not name a time zone that can be set'
        elif ! cl_run timedatectl set-timezone "$zone"; then rc=1; problem="the time zone could not be set back to $zone"; fi
    fi
    if [ -r "$dir/files.tsv" ]; then
        while IFS=$'\t' read -r n path existed; do
            [ "$path" = "$Z_DROPIN" ] || continue
            # no such service on this computer (any more): the file is back, and there is nothing to start again
            cl_unit_exists systemd-timesyncd.service || break
            if ! cl_run systemctl try-restart systemd-timesyncd.service; then
                rc=1
                problem="${problem:+$problem; }the time service could not be started again, so it still asks the time servers from before"
            fi
            break
        done <"$dir/files.tsv"
    fi
    CL_OUT=$problem
    return "$rc"
}

cl_undo_warn_time() {
    # What the person should know before a record of this job is put back -> CL_OUT
    if cl_undo_get "${1:-}" oldzone && [ -n "$CL_OUT" ]; then
        cl_clean "$CL_OUT"
        CL_OUT="The time zone of this computer goes back to $CL_OUT."
        return 0
    fi
    CL_OUT='The time servers this computer asks go back to what they were before that change, and the time service is started again so that it uses them.'
    return 0
}

# ---- the job --------------------------------------------------------------------------

cl_job_time() {
    while :; do
        cl_busy 'Reading the clock and the time settings...'
        cl_time_read
        cl_time_page
        if [ "$Z_CAN_ON" = 1 ]; then cl_page_show 'Z time zone   S switch synchronising on   N your own time server   Esc back' 'ZSN'
        else cl_page_show 'Z time zone   N your own time server   Esc back' 'ZN'; fi
        case $CL_KEY in
            Z) cl_time_zone ;;
            S) cl_time_sync_on ;;
            N) cl_time_servers ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 72-share.sh - Windows shared folder: connects a folder that a Windows server shares
# (\\server\share, the S: drive of the lab) so that it shows up as a folder on this computer,
# and disconnects it again. The sister of "Shared folders" in the Windows toolbox.
#
# The password is typed, handed to the helper program on standard input and forgotten. It is
# never on a command line, in a file, in the log or in an undo record - so a connection made
# here lasts until this computer restarts. Nothing here is a change for "Put it back":
# disconnecting is the way back.
#
# Never done here: storing the password (no credentials file, no line in /etc/fstab), the
# first, unsafe version of file sharing (SMB1), sign-in as guest or without a password,
# connecting over a folder that has files in it, a forced or lazy disconnect, touching
# anything that is not a Windows shared folder (the kinds cifs and smb3).
# ======================================================================================

H_SRC=()
H_WHERE=()
H_ACCESS=()
H_USER=()
H_DOMAIN=()
H_LIST_OK=1
H_HELPER=0
H_KERNEL=1
H_M_WHERE=()
H_M_TYPE=()
H_SERVER=''
H_SHARE=''
H_ACCT=''
H_DOM=''
H_DOM_GIVEN=0
H_SECRET=''
H_MADE=()
H_SAID=''
H_KNOWN=0
H_HIT=''

# ---- reading --------------------------------------------------------------------------

cl_share_plain() {
    # cl_share_plain TEXT -> CL_OUT: a name from the system's list of connections as it really is. In that list a
    # space is written \x20 (findmnt) or \040 (/proc/self/mounts) and a backslash \x5c or \134. Anything else that
    # starts with a backslash is left as it is.
    local text=$1 out='' piece
    while [[ $text == *\\* ]]; do
        out+=${text%%\\*}
        text=${text#*\\}
        if [[ $text =~ ^x([0-9A-Fa-f]{2}) ]]; then
            printf -v piece '%b' "\\x${BASH_REMATCH[1]}"
            out+=$piece
            text=${text:3}
        elif [[ $text =~ ^([0-7]{3}) ]]; then
            printf -v piece '%b' "\\0${BASH_REMATCH[1]}"
            out+=$piece
            text=${text:3}
        else
            out+='\'
        fi
    done
    CL_OUT=$out$text
}

cl_share_unc() {
    # cl_share_unc //server/share -> CL_OUT, written the way Windows people know it: \\server\share
    CL_OUT=${1//\//\\}
}

cl_share_short() {
    # cl_share_short TEXT MAX -> CL_OUT: TEXT made safe for the screen. When it is longer than MAX, its start and its
    # end with ... between - so that a question or a message with a very long name in it still fits the screen and
    # nothing below it is cut off. Only for showing: what is done always uses the whole name.
    local max=$2 keep
    cl_clean "$1"
    [ "${#CL_OUT}" -le "$max" ] && return 0
    keep=$(((max - 3) / 2))
    CL_OUT="${CL_OUT:0:keep}...${CL_OUT:${#CL_OUT}-keep}"
    return 0
}

cl_share_helper() {
    # 0 when the helper program that connects Windows shared folders is there (mount.cifs, from the package cifs-utils)
    cl_have mount.cifs || [ -x /sbin/mount.cifs ] || [ -x /usr/sbin/mount.cifs ]
}

cl_share_kernel() {
    # 0 unless the system itself (the kernel) clearly has no part for Windows file sharing. "Cannot tell" counts as 0.
    local release file
    grep -qsw cifs /proc/filesystems && return 0
    release=$(uname -r 2>/dev/null) || return 0
    [ -n "$release" ] && [ -d "/lib/modules/$release" ] || return 0
    for file in "/lib/modules/$release"/kernel/fs/smb/client/cifs.ko* "/lib/modules/$release"/kernel/fs/cifs/cifs.ko*; do
        [ -e "$file" ] && return 0
    done
    cl_have modinfo || return 0
    # the system's own search for that part: only a clear "there is none" (code 1) counts as missing
    cl_read modinfo -n cifs
    [ "$CL_RC" -ne 1 ]
}

cl_share_mounts() {
    # Everything that is connected into the folders of this computer (every mount), the oldest first -> H_M_WHERE and
    # H_M_TYPE (its kind: ext4, cifs ...). When two things are connected at the same place, the later one is the one
    # in use. 1 when the system's list cannot be read.
    local out where kind rest
    H_M_WHERE=(); H_M_TYPE=()
    if cl_read findmnt -rn -o TARGET,FSTYPE && [ -n "$CL_OUT" ]; then
        out=$CL_OUT
        while IFS=' ' read -r where kind rest; do
            [ -n "$kind" ] || continue
            cl_share_plain "$where"
            H_M_WHERE+=("$CL_OUT")
            H_M_TYPE+=("$kind")
        done <<<"$out"
    elif [ -r /proc/self/mounts ]; then
        while IFS=' ' read -r rest where kind rest; do
            [ -n "$kind" ] || continue
            cl_share_plain "$where"
            H_M_WHERE+=("$CL_OUT")
            H_M_TYPE+=("$kind")
        done </proc/self/mounts
    fi
    [ "${#H_M_WHERE[@]}" -gt 0 ]
}

cl_share_kind_at() {
    # cl_share_kind_at PATH -> CL_OUT, the kind of what is connected exactly at PATH and in use there ('' and 1 when
    # nothing is). Uses the list of cl_share_mounts.
    local i
    CL_OUT=''
    for i in "${!H_M_WHERE[@]}"; do
        if [ "${H_M_WHERE[i]}" = "$1" ]; then CL_OUT=${H_M_TYPE[i]}; fi
    done
    [ -n "$CL_OUT" ]
}

cl_share_kind_of() {
    # cl_share_kind_of PATH -> CL_OUT, the kind of the disk or connection that PATH lies on, and H_HIT, the place
    # where that one is connected ('' and 1 when unknown). Uses the list of cl_share_mounts.
    local i where len=0
    CL_OUT=''
    H_HIT=''
    for i in "${!H_M_WHERE[@]}"; do
        where=${H_M_WHERE[i]}
        if [ "$where" = '/' ] || [ "$where" = "$1" ] || [[ $1 == "$where"/* ]]; then
            if [ "${#where}" -ge "$len" ]; then len=${#where}; CL_OUT=${H_M_TYPE[i]}; H_HIT=$where; fi
        fi
    done
    [ -n "$CL_OUT" ]
}

cl_share_far() {
    # cl_share_far PATH - 0 when PATH lies in a folder that comes from another computer (a share of a server or of the
    # host of a virtual machine) and not on a disk of this computer -> CL_OUT its kind, H_HIT the place where that one
    # is connected. The system's own disk (/) always counts as this computer. Uses the list of cl_share_mounts.
    cl_share_kind_of "$1" && [ "$H_HIT" != '/' ] || return 1
    case $CL_OUT in
        cifs | smb3 | smbfs | nfs | nfs4 | 9p | ceph | afs | vboxsf | virtiofs | fuse | fuse.*) return 0 ;;
    esac
    return 1
}

cl_share_state() {
    # cl_share_state PATH -> CL_OUT: what is connected at PATH right now, read fresh. 'ours' a Windows shared folder,
    # 'free' nothing, 'unknown' the system's list cannot be read, anything else is the kind of the other thing.
    if ! cl_share_mounts; then CL_OUT='unknown'; return 0; fi
    cl_share_kind_at "$1"
    case $CL_OUT in
        cifs | smb3) CL_OUT='ours' ;;
        '') CL_OUT='free' ;;
    esac
    return 0
}

cl_share_below() {
    # 0 when PATH is a place below /mnt, /media or /srv
    case $1 in /mnt/?* | /media/?* | /srv/?*) return 0 ;; esac
    return 1
}

cl_share_dir_empty() {
    # 0 when PATH is a folder with nothing in it (1 also when it cannot be looked into)
    local out
    [ -d "$1" ] || return 1
    out=$(find "$1" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null) || return 1
    [ -z "$out" ]
}

cl_share_list_proc() {
    # The Windows shared folders from /proc/self/mounts, for a computer without findmnt -> CL_OUT, one per line:
    # what, where, options
    local src where kind opts rest
    CL_OUT=''
    [ -r /proc/self/mounts ] || return 1
    while IFS=' ' read -r src where kind opts rest; do
        case $kind in cifs | smb3) CL_OUT+="$src $where $opts"$'\n' ;; esac
    done </proc/self/mounts
    return 0
}

cl_share_read() {
    # Reads what the page shows. Changes nothing.
    local out='' src where opts opt access user domain
    local -a items=()
    cl_person
    H_SRC=(); H_WHERE=(); H_ACCESS=(); H_USER=(); H_DOMAIN=(); H_LIST_OK=1; H_HELPER=0; H_KERNEL=1
    cl_share_helper && H_HELPER=1
    cl_share_kernel || H_KERNEL=0
    cl_share_mounts || H_LIST_OK=0
    # findmnt says 1 when nothing of these kinds is connected: that is an answer, not a failure
    cl_read findmnt -rn -t cifs,smb3 -o SOURCE,TARGET,OPTIONS
    case $CL_RC in
        0 | 1) out=$CL_OUT ;;
        *) cl_share_list_proc && out=$CL_OUT ;;
    esac
    while IFS=' ' read -r src where opts; do
        [ -n "$where" ] || continue
        access=''; user=''; domain=''
        IFS=',' read -ra items <<<"$opts"
        for opt in ${items[@]+"${items[@]}"}; do
            case $opt in
                ro | rw) [ -n "$access" ] || access=$opt ;;
                username=*) cl_share_plain "${opt#*=}"; user=$CL_OUT ;;
                domain=*) cl_share_plain "${opt#*=}"; domain=$CL_OUT ;;
            esac
        done
        cl_share_plain "$src"
        H_SRC+=("$CL_OUT")
        cl_share_plain "$where"
        H_WHERE+=("$CL_OUT")
        H_ACCESS+=("$access")
        H_USER+=("$user")
        H_DOMAIN+=("$domain")
    done <<<"$out"
    return 0
}

cl_share_page() {
    # Builds the page from what cl_share_read found.
    local i n=${#H_WHERE[@]} who release
    cl_page_begin 'Windows shared folder'
    if [ "$n" -eq 0 ] && [ "$H_LIST_OK" != 1 ]; then cl_line '??' 'The toolbox could not read which shared folders are connected to this computer: the system did not give its list.'
    elif [ "$n" -eq 0 ] && [ "$H_KERNEL" != 1 ]; then cl_line WARN 'No shared folder of a Windows server is connected, and this computer cannot connect one yet: a part of its system is missing. The lines below say which.'
    elif [ "$n" -eq 0 ] && [ "$CL_FAMILY" != 'debian' ]; then cl_line INFO 'No shared folder of a Windows server is connected to this computer right now.'
    elif [ "$n" -eq 0 ]; then cl_line INFO 'No shared folder of a Windows server is connected to this computer right now. C connects one.'
    elif [ "$n" -eq 1 ]; then cl_line OK 'One shared folder of a Windows server is connected to this computer.'
    else cl_line OK "$n shared folders of Windows servers are connected to this computer."; fi
    [ "$n" -gt 0 ] && cl_head 'Connected right now'
    for i in "${!H_WHERE[@]}"; do
        [ "$i" -gt 0 ] && cl_blank
        cl_share_unc "${H_SRC[i]}"
        cl_kv 'Shared folder' "$CL_OUT"
        cl_kv 'Shows up here as' "the folder ${H_WHERE[i]}"
        case ${H_ACCESS[i]} in
            rw) cl_kv 'This computer may' 'read and change the files' ;;
            ro) cl_kv 'This computer may' 'only read the files (read-only)' ;;
            *) cl_kv 'This computer may' 'not known: the system does not say' ;;
        esac
        if [ -n "${H_USER[i]}" ]; then
            who=${H_USER[i]}
            [ -n "${H_DOMAIN[i]}" ] && who="${H_DOMAIN[i]}\\$who"
            cl_kv 'Signed in as' "$who (the Windows account)"
        else
            cl_kv 'Signed in as' 'not shown by the system (signed in without an account name)'
        fi
    done
    cl_head 'The helper program'
    if [ "$H_HELPER" = 1 ]; then cl_line OK 'Installed: the helper program that connects Windows shared folders (the package cifs-utils).'
    elif [ "$CL_FAMILY" = 'debian' ]; then cl_line INFO 'Not installed yet: the helper program that connects Windows shared folders (the package cifs-utils). C offers to install it first.'
    else cl_line INFO 'Not installed: the helper program that connects Windows shared folders (on most systems the package cifs-utils).'; fi
    if [ "$H_KERNEL" != 1 ]; then
        release=$(uname -r 2>/dev/null) || release=''
        cl_line WARN "The system of this computer cannot do Windows file sharing: its part for that (the kernel module cifs) is missing, so C cannot connect anything. On Ubuntu that part usually comes with the package linux-modules-extra-${release:-(kernel version)}."
    fi
    cl_head 'Good to know'
    cl_line INFO 'A connection made here lasts until this computer restarts, because this version of the toolbox does not store the password. After a restart: C again.'
    cl_line '' 'For C you need: the name or the address of the server, the name of the shared folder (the share: \\server\share), and a Windows account with its password that may use it.'
    cl_line '' 'Nothing on this page is a change for Toolbox > Put it back. The way back is D: it disconnects, and the files on the server stay as they are.'
    if [ "$CL_FAMILY" != 'debian' ]; then
        cl_line INFO 'This version of the toolbox shows the shared folders here, but connects and disconnects them only on systems of the Debian family (Ubuntu, Debian, Kali).'
    fi
}

# ---- checks of typed values -----------------------------------------------------------

cl_share_is_server() {
    # 0 when TEXT can be the name of a server (letters, digits, hyphens, dots) or its address like 10.0.0.10.
    # A text made of numbers only - also numbers written the programmers' way, like 0x0a - is always taken as an
    # address by the system, never looked up as a name: for such a text only the usual form of an address is accepted.
    local text=${1:-}
    if [[ $text =~ ^(0[xX][0-9A-Fa-f]*|[0-9]*)(\.(0[xX][0-9A-Fa-f]*|[0-9]*))*$ ]]; then
        cl_is_ipv4 "$text"
        return
    fi
    cl_is_hostname "$text"
}

cl_share_is_name() {
    # 0 when TEXT can be the name of a share: letters, digits, space, _ - . $ and nothing else (so no slash and no
    # backslash), at most 80, not only dots. Spaces at the ends do not count: the caller trims them too.
    local LC_ALL=C text good='^[A-Za-z0-9_.$-]([A-Za-z0-9_.$ -]*[A-Za-z0-9_.$-])?$'
    cl_trim "${1:-}"
    text=$CL_OUT
    [ -n "$text" ] && [ "${#text}" -le 80 ] || return 1
    [[ $text =~ $good ]] || return 1
    [[ $text == *[!.]* ]]
}

cl_share_is_user() {
    # 0 when TEXT can be an account name here: 1 to 64 characters, no space at the ends, not only dots, no control
    # characters and none of these: , % / \ @ : ; | = + * ? < > " [ ]
    # The comma would end the option the name is passed in (the list of options is separated by commas); the helper
    # program reads % as "the password follows" and / and \ as "that was the domain"; the others cannot be in a
    # Windows account name anyway.
    local text=${1:-} bad='[],%/\@:;|=+*?<>"[]'
    [ -n "$text" ] && [ "${#text}" -le 64 ] || return 1
    [[ $text != *[[:cntrl:]]* && $text != ' '* && $text != *' ' ]] || return 1
    if [[ $text =~ $bad ]]; then return 1; fi
    [[ $text == *[!.\ ]* ]]
}

cl_share_is_domain() {
    # 0 when TEXT is empty or can be a Windows domain: the short name (LAB) or the long one (lab.example.com), at
    # most 64 characters (the longest name a Windows domain can have)
    local LC_ALL=C text
    cl_trim "${1:-}"
    text=$CL_OUT
    [ -n "$text" ] || return 0
    [ "${#text}" -le 64 ] || return 1
    [[ $text =~ ^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$ ]]
}

cl_share_is_where() {
    # 0 when TEXT can be the place where a shared folder shows up: a folder below /mnt, /media or /srv, written with
    # letters, digits, _ - . and / only, no "." or ".." as a part, at most 100 characters
    local LC_ALL=C text
    cl_trim "${1:-}"
    text=$CL_OUT
    [ "${#text}" -le 100 ] || return 1
    [[ $text =~ ^/(mnt|media|srv)(/[A-Za-z0-9_.-]+)+/?$ ]] || return 1
    case "$text/" in */./* | */../*) return 1 ;; esac
    return 0
}

cl_share_split() {
    # cl_share_split TEXT -> H_SERVER, H_SHARE. TEXT is what was typed for the server: its name, its address, or a
    # pasted \\server\share (also written //server/share). H_SHARE stays empty when only the server was given.
    # 1 when it cannot be used (also for a folder inside a share: \\server\share\folder).
    local text=${1:-} rest='' a b c d
    H_SERVER=''; H_SHARE=''
    cl_trim "$text"
    text=$CL_OUT
    if [[ $text == \"*\" ]]; then text=${text#\"}; text=${text%\"}; fi
    text=${text//\\//}
    if [[ $text == //* ]]; then
        text=${text#//}
        text=${text%/}
        if [[ $text == */* ]]; then
            rest=${text#*/}
            text=${text%%/*}
            cl_share_is_name "$rest" || return 1
            cl_trim "$rest"
            rest=$CL_OUT
        fi
    fi
    cl_share_is_server "$text" || return 1
    if cl_is_ipv4 "$text"; then
        # An address is used the way it is checked here: every part as a plain number. Left as typed, the system
        # would read a part with a zero in front in base eight (010.060.000.010 as 8.48.0.8) and the sign-in would
        # go to a quite different computer.
        IFS=. read -r a b c d <<<"$text"
        text="$((10#$a)).$((10#$b)).$((10#$c)).$((10#$d))"
    fi
    H_SERVER=$text
    H_SHARE=$rest
    return 0
}

cl_share_account() {
    # cl_share_account TEXT -> H_ACCT (the name), H_DOM (its domain), H_DOM_GIVEN (1 when TEXT itself said which
    # domain). Takes name, DOMAIN\name, name@domain and .\name (the Windows way to say "an account of the server
    # itself"). 1 when it cannot be used.
    local text=${1:-} name dom='' given=0
    H_ACCT=''; H_DOM=''; H_DOM_GIVEN=0
    cl_trim "$text"
    text=$CL_OUT
    case $text in
        .\\*) name=${text#.\\}; given=1 ;;
        *\\*) dom=${text%%\\*}; name=${text#*\\}; given=1; [ -n "$dom" ] || return 1 ;;
        *@*) name=${text%@*}; dom=${text##*@}; given=1; [ -n "$dom" ] || return 1 ;;
        *) name=$text ;;
    esac
    # a space beside the \ or the @ (LAB \alice) belongs to neither name: left in, it would be sent as part of the domain
    cl_trim "$name"
    name=$CL_OUT
    cl_trim "$dom"
    dom=$CL_OUT
    cl_share_is_user "$name" || return 1
    cl_share_is_domain "$dom" || return 1
    H_ACCT=$name
    H_DOM=$dom
    H_DOM_GIVEN=$given
    return 0
}

cl_share_where_ok() {
    # cl_share_where_ok PATH - 0 when a shared folder can be connected at PATH: nothing is connected there yet, it is
    # an empty folder or not there yet, and it lies on this computer's own disk. Otherwise 1 and CL_OUT says why not.
    # Uses the list of cl_share_mounts.
    local where=$1 real dir
    if [ "${#H_M_WHERE[@]}" -eq 0 ]; then
        CL_OUT='The toolbox could not read what is connected on this computer already, so it cannot be sure that this place is free.'
        return 1
    fi
    # First what the system's list says, before the place itself is looked at: a look at (or into) a folder that
    # comes from a server which does not answer any more can hang for minutes.
    if cl_share_kind_at "$where"; then
        case $CL_OUT in
            cifs | smb3) CL_OUT="A shared folder is connected at $where already (the page lists it; D disconnects it). For one more shared folder choose another place." ;;
            *) CL_OUT="Something else is connected at $where already (the system calls its kind $CL_OUT). Choose another place." ;;
        esac
        return 1
    fi
    # a folder made inside something that comes from another computer would be made over there (the system's own
    # disk always counts as this computer)
    if cl_share_far "$where"; then
        CL_OUT="$H_HIT is not on the disk of this computer: it is itself a folder that comes from another computer (kind: $CL_OUT), and a folder made there would be made over there. Choose a place on this computer, like /mnt/${where##*/}."
        return 1
    fi
    # (with the time limit of cl_read: a link that leads into such a folder would make this look hang as well)
    real=''
    if cl_read readlink -m -- "$where"; then real=$CL_OUT; fi
    if [ "$real" != "$where" ]; then
        cl_share_short "$real" 100
        CL_OUT="$where is not the real place: a link on the way leads somewhere else${CL_OUT:+ ($CL_OUT)}. Type the real place."
        return 1
    fi
    dir=$where
    if [ -e "$where" ]; then
        if [ ! -d "$where" ]; then CL_OUT="$where is a file, not a folder. Choose another name."; return 1; fi
        if ! cl_share_dir_empty "$where"; then
            CL_OUT="The folder $where has files in it. They would be hidden for as long as the shared folder is connected over them, so the toolbox does not do that. Choose an empty folder, or a name that is not there yet."
            return 1
        fi
    else
        while [ -n "$dir" ] && [ ! -e "$dir" ]; do dir=${dir%/*}; done
        [ -n "$dir" ] || dir='/'
        if [ ! -d "$dir" ]; then CL_OUT="$dir is a file, so no folder can be made inside it. Choose another place."; return 1; fi
    fi
    CL_OUT=''
    return 0
}

cl_share_offer() {
    # cl_share_offer SHARE -> CL_OUT, the place that is offered: /mnt/<the share name in small letters, spaces as ->,
    # without the signs a place cannot have (the $ of C$) and not longer than fits the field
    local LC_ALL=C name=${1,,}
    name=${name// /-}
    name=${name//[!a-z0-9_.-]/}
    while [[ $name == .* ]]; do name=${name#.}; done
    name=${name:0:40}
    [ -n "$name" ] || name='share'
    CL_OUT="/mnt/$name"
}

# ---- can the server be reached, and why not -------------------------------------------

cl_share_dns() {
    # The DNS servers this computer asks for names -> CL_OUT like "10.0.0.10 10.0.0.2" ('' when none is found).
    # Only what looks like an address counts; of many, the first four are named.
    local line word list='' file good='^[0-9A-Fa-f:][0-9A-Fa-f:.]{1,44}([%#][A-Za-z0-9._-]{1,40})?$'
    local -a words=()
    if cl_read -t 5 resolvectl dns; then
        while IFS= read -r line; do
            [[ $line == *': '* ]] || continue
            read -ra words <<<"${line#*: }"
            for word in ${words[@]+"${words[@]}"}; do
                [[ $word =~ $good ]] || continue
                [[ " $list " == *" $word "* ]] || list+=" $word"
            done
        done <<<"$CL_OUT"
    fi
    if [ -z "$list" ]; then
        for file in /run/systemd/resolve/resolv.conf /etc/resolv.conf; do
            [ -r "$file" ] || continue
            while read -r word line; do
                [ "$word" = 'nameserver' ] || continue
                line=${line%% *}
                [[ $line =~ $good ]] || continue
                [[ " $list " == *" $line "* ]] || list+=" $line"
            done <"$file"
            [ -n "$list" ] && break
        done
    fi
    read -ra words <<<"$list"
    if [ "${#words[@]}" -gt 4 ]; then list="${words[*]:0:4} and $((${#words[@]} - 4)) more"; fi
    cl_clean "${list# }"
}

cl_share_noname() {
    # cl_share_noname SERVER -> CL_OUT: plain words for "no computer of that name was found", with the DNS servers
    # this computer asks
    local server=$1
    cl_share_dns
    if [ -n "$CL_OUT" ]; then
        CL_OUT="This computer cannot find a computer called $server: the name could not be turned into an address. For names it asks these DNS servers: $CL_OUT. If the DNS server of your lab (often the domain controller) is not among them, set it under Network - or type the address of the server instead of its name."
    else
        CL_OUT="This computer cannot find a computer called $server: the name could not be turned into an address, and no DNS server is set here that it could ask. Set one under Network - or type the address of the server instead of its name."
    fi
}

cl_share_reach() {
    # cl_share_reach SERVER - 0 when the server answers on port 445, the port of Windows file sharing. Otherwise 1
    # and CL_OUT says in plain words why not. Only looks; changes nothing.
    local server=$1 name out rc
    cl_share_short "$server" 100
    name=$CL_OUT
    if ! cl_is_ipv4 "$server" && cl_have getent; then
        cl_read -t 8 getent ahosts "$server"
        if [ "$CL_RC" -ne 0 ] || [ -z "$CL_OUT" ]; then cl_share_noname "$name"; return 1; fi
    fi
    cl_tcp_open "$server" 445 4 && return 0
    # it does not answer: once more, this time keeping what the system says, to tell the reasons apart
    out=$(LC_ALL=C timeout 4 bash -c 'exec 9<>"/dev/tcp/$1/$2"' _ "$server" 445 2>&1 </dev/null)
    rc=$?
    [ "$rc" -eq 0 ] && return 0
    case $out in
        *'Name or service not known'* | *'Temporary failure in name resolution'*) cl_share_noname "$name" ;;
        *'Connection refused'*) CL_OUT="$name is there, but it refuses connections on port 445, the port of Windows file sharing. So file sharing is not switched on at that computer - or it is not the file server." ;;
        *'Network is unreachable'*) CL_OUT="This computer has no way to reach $name: the address is in another network, and this computer has no gateway that leads there. Look at Network." ;;
        *'No route to host'*) CL_OUT="No computer answers at $name. The address is wrong, or that computer is switched off or not connected to this network." ;;
        *) CL_OUT="$name does not answer on port 445, the port of Windows file sharing (waited 4 seconds). Either the address is wrong, or a firewall is in the way - often the firewall of the server itself: on Windows the rule \"File and Printer Sharing\" must be allowed." ;;
    esac
    return 1
}

cl_share_why() {
    # cl_share_why EXIT-CODE OUTPUT SHARE WHERE -> CL_OUT: why the helper program could not connect, in plain words.
    # H_SAID = the helper's own last line, H_KNOWN = 1 when its message is one this toolbox can explain.
    local rc=$1 out=$2 share=$3 where=$4 line code='' release
    H_SAID=''; H_KNOWN=1
    while IFS= read -r line; do
        cl_trim "$line"
        [ -n "$CL_OUT" ] || continue
        [[ $CL_OUT == 'Refer to the mount.cifs'* ]] && continue
        H_SAID=$CL_OUT
    done <<<"$out"
    cl_share_short "$H_SAID" 200
    H_SAID=${CL_OUT%.}
    if [[ $out =~ mount\ error\(([0-9]+)\) ]]; then code=${BASH_REMATCH[1]}; fi
    if [ -z "$code" ] && [ "$rc" -eq 124 ]; then
        CL_OUT='The server did not answer within two minutes, so the toolbox stopped waiting.'
        return 0
    fi
    case $code in
        13) CL_OUT="The server refused the sign-in: the account name or the password is wrong, or this account may not use the share $share. An account of a domain needs its domain (LAB\\name); for an account of the server itself leave the domain empty." ;;
        2) CL_OUT="The server has no share called $share. Check the spelling: it is the part after the server name in \\\\server\\share." ;;
        112) CL_OUT='The server did not answer when the connection was set up. It did answer on port 445 a moment ago, so it may be an old server or storage box that only speaks the first, unsafe version of Windows file sharing (SMB1) - this computer refuses that version on purpose. If so, that is fixed on the server: switch on the newer versions there (SMB 2 or 3). Otherwise try again in a moment.' ;;
        110 | 113 | 115) CL_OUT='The server did not answer when the connection was set up. It may be switched off or very busy, or the network to it dropped.' ;;
        95 | 121) CL_OUT='The server only speaks an old, unsafe version of Windows file sharing (SMB1), and this computer refuses to use it. That is fixed on the server: switch on the newer versions there (SMB 2 or 3).' ;;
        16) CL_OUT="The folder $where is in use already: something is connected there, or a program is working in it. Choose another place, or try again when it is free." ;;
        79)
            release=$(uname -r 2>/dev/null) || release=''
            CL_OUT="The system of this computer lacks a part that this connection needs: the one for names with letters outside plain English (the kernel module nls_utf8). On Ubuntu such parts usually come with the package linux-modules-extra-${release:-(kernel version)}."
            ;;
        19)
            release=$(uname -r 2>/dev/null) || release=''
            CL_OUT="The system of this computer cannot do Windows file sharing: its part for that (the kernel module cifs) is missing. On Ubuntu it usually comes with the package linux-modules-extra-${release:-(kernel version)}."
            ;;
        127) CL_OUT='The server says the password or the account itself has run out (expired). Sign in to Windows with that account once and set a new password, then try again.' ;;
        128) CL_OUT='The server says this account is switched off (disabled). Ask whoever runs the server.' ;;
        *)
            H_KNOWN=0
            case $out in
                *'cifs filesystem not supported'*)
                    H_KNOWN=1
                    CL_OUT='The system of this computer cannot do Windows file sharing: its part for that (the kernel module cifs) is missing.'
                    ;;
                *'could not resolve address'*)
                    H_KNOWN=1
                    CL_OUT='The helper program could not turn the name of the server into an address. Type the address of the server instead of its name.'
                    ;;
                *)
                    if [ -n "$H_SAID" ]; then CL_OUT="The helper program could not connect the shared folder. It said: $H_SAID."
                    else CL_OUT="The helper program could not connect the shared folder and gave no reason (its exit code was $rc)."; fi
                    ;;
            esac
            ;;
    esac
    return 0
}

# ---- C: connect -----------------------------------------------------------------------

cl_share_connect_failed() {
    # cl_share_connect_failed EXIT-CODE OUTPUT WHERE SHARE - the helper program could not connect: takes away the
    # folders that were made for it a moment ago (H_MADE, the deepest first) and says in plain words why.
    local rc=$1 out=$2 where=$3 share=$4 dir gone=1 why text said=''
    for dir in ${H_MADE[@]+"${H_MADE[@]}"}; do
        [ -d "$dir" ] || continue
        cl_run rmdir -- "$dir" || gone=0
    done
    cl_share_why "$rc" "$out" "$share" "$where"
    why=$CL_OUT
    if [ "${#H_MADE[@]}" -eq 0 ]; then text='Nothing was changed.'
    elif [ "$gone" = 1 ]; then text='Nothing is left behind: the folder that was made for it a moment ago is gone again.'
    else text="The folder $where that was made for it could not be removed again. It is empty and does no harm."; fi
    if [ "$H_KNOWN" = 1 ] && [ -n "$H_SAID" ]; then said="In the helper program's own words: $H_SAID. "; fi
    cl_note FAIL 'Not connected' "$why" "$text" "${said}The system log of this computer has more technical details (sudo dmesg), for somebody who knows Linux well. You do not need to read it."
    return 0
}

cl_share_connect_worked() {
    # cl_share_connect_worked WHERE UNC WHO-CAN-USE-IT - it is connected: reads its top folder as a real check and
    # says what was done.
    local where=$1 unc=$2 who=$3 n=0 text kind='OK'
    cl_read -t 8 ls -A -- "$where"
    case $CL_RC in
        0)
            if [ -n "$CL_OUT" ]; then n=$(printf '%s\n' "$CL_OUT" | wc -l); fi
            case $n in
                0) text='It can be read: its top folder is empty right now.' ;;
                1) text='It can be read: its top folder has 1 entry (a file or a folder).' ;;
                *) text="It can be read: its top folder has $n entries (files and folders)." ;;
            esac
            ;;
        124) kind='WARN'; text='It is connected, but its top folder did not answer within 8 seconds. The server may be slow: look into the folder again in a moment.' ;;
        *) kind='WARN'; text='It is connected, but its top folder cannot be read. This account probably may not look into the share: ask whoever runs the server.' ;;
    esac
    cl_note "$kind" 'Connected' "$unc now shows up on this computer as the folder $where." "$text" "$who" 'It stays until this computer restarts (the password is not stored): then connect it again with C. To disconnect it earlier: D on this page.'
    return 0
}

cl_share_connect_now() {
    # Asks everything, looks whether the server answers, shows the plan, then connects. The password is in H_SECRET.
    local server share user domain who unc name where offer text access='rw' owner='' uid gid opts can dir rc out
    local -a plan=()
    H_MADE=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "$H_KERNEL" != 1 ]; then
        cl_note FAIL 'Not possible on this computer yet' 'The system of this computer cannot do Windows file sharing: its part for that (the kernel module cifs) is missing. The page says which package usually brings it. Nothing was changed.'
        return 0
    fi
    if ! cl_share_helper; then
        cl_busy 'Looking at what has to be installed...'
        text='The package tool could not say how much that is.'
        if cl_pkg_plan cifs-utils; then text="To install: $CL_OUT."; fi
        cl_confirm 'Install the helper program for Windows shared folders?' 'Before this computer can connect a folder that a Windows server shares, it needs a small helper program: the package cifs-utils from the package servers of the system. It is not installed yet.' "$text" 'It stays installed afterwards: "Toolbox > Put it back" does not take programs away again.' || return 0
        if ! cl_pkg_install 'Installing the helper program for Windows shared folders (cifs-utils)' cifs-utils; then
            cl_note FAIL 'Not installed' "$CL_OUT" 'Without the helper program no shared folder can be connected.'
            return 0
        fi
        if [ "$CL_DRYRUN" != 1 ] && ! cl_share_helper; then
            cl_note FAIL 'Not installed' 'The package cifs-utils is installed, but its helper program (mount.cifs) is still not there. No shared folder can be connected.'
            return 0
        fi
    fi

    cl_ask 'Which server shares the folder? Type its name (like fileserver) or its address (like 10.0.0.10). You can also paste the whole \\server\share' '' cl_share_split 'Type the name of a server (letters, digits, hyphens, dots), its address like 10.0.0.10, or \\server\share. A folder inside a share (\\server\share\folder) cannot be given.' || return 0
    cl_share_split "$CL_ANSWER" || return 0
    server=$H_SERVER
    share=$H_SHARE
    # for showing: a very long name is shortened, so that every question and message still fits the screen
    cl_share_short "$server" 100
    name=$CL_OUT
    if [ -z "$share" ]; then
        cl_ask "Name of the shared folder on $name: the part after the server in \\\\$name\\NAME" '' cl_share_is_name 'A share name has letters, digits, spaces and _ - . $ (at most 80), and no \ or /. For example: Lab-Files' || return 0
        cl_trim "$CL_ANSWER"
        share=$CL_OUT
    fi
    cl_share_short "\\\\$server\\$share" 100
    unc=$CL_OUT
    cl_ask "Windows account that may use $unc. For an account of a domain type LAB\\name or name@lab.example.com; for an account of the server itself only the name" '' cl_share_account 'Type an account name like alice, LAB\alice or alice@lab.example.com. These cannot be in the name: , % / : ; | = + * ? < > " [ ]' || return 0
    cl_share_account "$CL_ANSWER" || return 0
    user=$H_ACCT
    domain=$H_DOM
    if [ "$H_DOM_GIVEN" != 1 ]; then
        cl_ask "Domain of the account $user (like LAB or lab.example.com). Leave it empty when $user is an account of the server itself" '' cl_share_is_domain 'A domain name has letters, digits, dots and hyphens, like LAB or lab.example.com. Or leave it empty.' || return 0
        cl_trim "$CL_ANSWER"
        domain=$CL_OUT
    fi
    who=$user
    [ -n "$domain" ] && who="$domain\\$user"
    cl_share_short "$who" 62
    who=$CL_OUT
    cl_ask_secret "Password of $who on the Windows side. It is used this once and not stored" || return 0
    H_SECRET=$CL_SECRET
    CL_SECRET=''
    if [ -z "$H_SECRET" ]; then
        cl_note WARN 'No password' 'No password was typed. The toolbox does not connect a shared folder without a password. Nothing was changed.'
        return 0
    fi
    cl_share_mounts
    cl_share_offer "$share"
    offer=$CL_OUT
    while :; do
        cl_ask 'Where on this computer should it show up? A folder below /mnt, /media or /srv; it is made when it is not there yet' "$offer" cl_share_is_where 'Type a place below /mnt, /media or /srv, like /mnt/lab-files. Letters, digits and _ - . only, no spaces, at most 100 characters.' || return 0
        cl_trim "$CL_ANSWER"
        where=${CL_OUT%/}
        cl_share_mounts
        cl_share_where_ok "$where" && break
        cl_note WARN 'Not that place' "$CL_OUT" 'Nothing was changed.'
        [ "$CL_TESTMODE" = 1 ] && return 0
        offer=$where
    done
    cl_confirm 'May this computer change files there?' 'Y: files in the shared folder can be read, changed, added and deleted from this computer, as far as the Windows account is allowed to.' 'N: this computer can only read them (read-only). The safe choice when you only want to copy things from there.' || access='ro'

    # before trying: does the server answer at all?
    cl_busy "Looking for $name..."
    if ! cl_share_reach "$server"; then
        cl_note FAIL 'The server cannot be reached' "$CL_OUT" 'Nothing was changed.'
        return 0
    fi

    # the person who started the toolbox owns the files on this side, so that no sudo is needed to use them
    can='On this computer only root can use the files (with sudo).'
    if [ "$CL_PERSON" != 'root' ]; then
        uid=$(id -u -- "$CL_PERSON" 2>/dev/null) || uid=''
        gid=$(id -g -- "$CL_PERSON" 2>/dev/null) || gid=''
        if [[ $uid =~ ^[0-9]+$ ]] && [[ $gid =~ ^[0-9]+$ ]] && [ "$uid" != 0 ]; then
            owner="uid=$uid,gid=$gid,"
            can="On this computer $CL_PERSON can use the files without sudo."
        fi
    fi
    plan=("- the shared folder $unc" "- signed in there as $who")
    if [ -e "$where" ]; then plan+=("- it shows up as the folder $where (there already, empty)")
    else plan+=("- it shows up as the folder $where (made now)"); fi
    if [ "$access" = 'rw' ]; then plan+=('- this computer may read and change the files there')
    else plan+=('- this computer may only read the files there (read-only)'); fi
    if [ -n "$owner" ]; then plan+=("- on this computer $CL_PERSON can use them without sudo")
    else plan+=('- on this computer only root can use them (with sudo)'); fi
    cl_confirm 'Connect this shared folder now?' "$(printf '%s\n' "${plan[@]}")" 'It stays until this computer restarts or D disconnects it. "Toolbox > Put it back" cannot undo this: D is the way back.' || return 0

    # look once more right before: the question may have stood open for a while
    cl_share_mounts
    if ! cl_share_where_ok "$where"; then
        cl_note WARN 'Not that place' "$CL_OUT" 'Nothing was changed.'
        return 0
    fi
    # the folders that are not there yet (the deepest first), so that a failed try can take away exactly what it made
    dir=$where
    while [ -n "$dir" ] && [ ! -e "$dir" ]; do
        H_MADE+=("$dir")
        dir=${dir%/*}
    done
    cl_busy "Connecting $unc..."
    if ! cl_run mkdir -p -- "$where"; then
        cl_clean "$CL_OUT"
        text=$CL_OUT
        for dir in ${H_MADE[@]+"${H_MADE[@]}"}; do
            if [ -d "$dir" ]; then cl_run rmdir -- "$dir"; fi
        done
        cl_note FAIL 'Not connected' "The folder $where could not be made: $text" 'Nothing was connected.'
        return 0
    fi
    # the password reaches the helper program through standard input and its environment: never a command line, never a file
    opts="username=$user"
    [ -n "$domain" ] && opts+=",domain=$domain"
    opts+=",${owner}file_mode=0660,dir_mode=0770,iocharset=utf8,vers=default,$access"
    cl_run_in "$H_SECRET" sh -c 'IFS= read -r PASSWD; export PASSWD; exec mount -t cifs "$@"' _ "//$server/$share" "$where" -o "$opts"
    rc=$CL_RC
    out=$CL_OUT
    H_SECRET=''
    if [ "$CL_DRYRUN" = 1 ]; then cl_note INFO 'Trial run' 'Nothing was changed.'; return 0; fi
    # what counts is whether it is connected now, not only what the helper program reported
    cl_share_state "$where"
    case $CL_OUT in
        ours) cl_share_connect_worked "$where" "$unc" "$can" ;;
        unknown)
            if [ "$rc" -eq 0 ]; then cl_share_connect_worked "$where" "$unc" "$can"
            else cl_share_connect_failed "$rc" "$out" "$where" "$share"; fi
            ;;
        *) cl_share_connect_failed "$rc" "$out" "$where" "$share" ;;
    esac
    return 0
}

cl_share_connect() {
    # "Connect a shared folder". Whatever way it ends, the typed password is forgotten here.
    H_SECRET=''
    cl_share_connect_now
    H_SECRET=''
    CL_SECRET=''
    return 0
}

# ---- D: disconnect --------------------------------------------------------------------

cl_share_disconnect_failed() {
    # cl_share_disconnect_failed EXIT-CODE OUTPUT WHERE - says in plain words why the system did not disconnect.
    # Changes nothing: never a forced or a lazy disconnect.
    local rc=$1 out=$2 where=$3 shown line last='' text here i
    cl_share_short "$where" 100
    shown=$CL_OUT
    case $out in
        *'target is busy'* | *'device is busy'*)
            # the system says the same words when something else is connected inside the shared folder: then no
            # program has to be closed, that other thing has to go first (the list is the one read a moment ago)
            for i in "${!H_M_WHERE[@]}"; do
                if [[ ${H_M_WHERE[i]} == "$where"/* ]]; then
                    cl_share_short "${H_M_WHERE[i]}" 100
                    cl_note WARN 'Still in use: not disconnected' "Something else is connected inside this shared folder, at $CL_OUT. The system does not let go of $shown while that is there: disconnect that one first, then press D again." 'The toolbox never cuts off a shared folder that is in use. Nothing was changed.'
                    return 0
                fi
            done
            text="A program or a terminal is still working inside $shown: for example a terminal whose current folder is in there, or a file from there that is still open. Close it, or leave the folder in that terminal (type: cd), then press D again."
            here=$(pwd -P 2>/dev/null) || here=''
            if [ "$here" = "$where" ] || [[ $here == "$where"/* ]]; then
                text+=' This toolbox itself was started from inside that folder: leave the toolbox, type  cd /  and start it again.'
            fi
            cl_note WARN 'Still in use: not disconnected' "$text" 'The toolbox never cuts off a shared folder that is in use, because files that are being written could be damaged. Nothing was changed.'
            return 0
            ;;
    esac
    if [ "$rc" -eq 124 ]; then
        cl_note FAIL 'Not disconnected' 'The system did not finish within 60 seconds: the server probably does not answer any more. The toolbox did not force it.' 'The page shows whether it is still connected. A restart of this computer ends the connection in any case.'
        return 0
    fi
    while IFS= read -r line; do
        cl_trim "$line"
        [ -n "$CL_OUT" ] && last=$CL_OUT
    done <<<"$out"
    cl_share_short "$last" 200
    last=$CL_OUT
    if [ -n "$last" ]; then text="The system did not disconnect it. It said: $last"
    else text="The system did not disconnect it and gave no reason (exit code $rc)."; fi
    cl_note FAIL 'Not disconnected' "$text" 'The toolbox did not force it. Nothing was changed.'
    return 0
}

cl_share_disconnect() {
    # "Disconnect one": only Windows shared folders are offered, and only such a one is ever disconnected.
    local i=0 j where shown unc text rc out
    local -a items=()
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "${#H_WHERE[@]}" -eq 0 ]; then
        if [ "$H_LIST_OK" = 1 ]; then cl_note INFO 'Nothing to disconnect' 'No shared folder of a Windows server is connected to this computer right now.'
        else cl_note INFO 'Nothing to disconnect' 'The toolbox could not read which shared folders are connected to this computer, so it has nothing to offer here. Nothing was changed.'; fi
        return 0
    fi
    if [ "${#H_WHERE[@]}" -gt 1 ]; then
        for i in "${!H_WHERE[@]}"; do
            # the place comes first: it is what tells two connections of the same share apart
            cl_share_unc "${H_SRC[i]}"
            cl_clean "${H_WHERE[i]}   ($CL_OUT)"
            if [ "${#CL_OUT}" -gt 61 ]; then CL_OUT="${CL_OUT:0:58}..."; fi
            items+=("$CL_OUT")
        done
        cl_pick 'Which shared folder do you want to disconnect?' "${items[@]}" || return 0
        i=$CL_PICK
    fi
    where=${H_WHERE[i]}
    cl_share_short "$where" 100
    shown=$CL_OUT
    cl_share_unc "${H_SRC[i]}"
    cl_share_short "$CL_OUT" 100
    unc=$CL_OUT
    # Two connected at the same place: the system only lets go of the one that was connected last (it lies over the
    # other), whichever one is meant. So the one below is never disconnected "first" - that would take the wrong one.
    for j in "${!H_WHERE[@]}"; do
        if [ "$j" -gt "$i" ] && [ "${H_WHERE[j]}" = "$where" ]; then
            cl_share_unc "${H_SRC[j]}"
            cl_share_short "$CL_OUT" 100
            cl_note INFO 'Not this one first' "Another shared folder ($CL_OUT) was connected at the same place later and lies over $unc. The system only lets go of the one on top: disconnect that one first. It is the other entry for $shown in the list. Nothing was changed."
            return 0
        fi
    done
    # the folder is removed afterwards only where the toolbox may: below /mnt, /media or /srv and on this computer. A
    # share that somebody connected inside another share has its folder over there, on that server: it stays.
    if ! cl_share_below "$where"; then text='That folder itself stays (the toolbox only removes folders below /mnt, /media or /srv).'
    elif cl_share_far "${where%/*}"; then text='That folder itself stays: it lies inside a folder that comes from another computer, and the toolbox removes nothing there.'
    else text='That folder itself is removed afterwards when it is empty.'; fi
    cl_confirm "Disconnect $unc?" "It shows up on this computer as the folder $shown. The files stay on the server untouched; this computer just no longer shows them. $text" 'This cannot be undone with "Toolbox > Put it back". To get it again: C on this page, with the password.' || return 0

    # look once more right before: only a Windows shared folder is ever disconnected here
    cl_share_state "$where"
    case $CL_OUT in
        ours) ;;
        free) cl_note INFO 'Already disconnected' "Nothing is connected at $shown any more. Nothing was changed."; return 0 ;;
        unknown) cl_note FAIL 'Not disconnected' "The toolbox could not check what is connected at $shown right now, so it did not touch it. Nothing was changed."; return 0 ;;
        *)
            cl_clean "$CL_OUT"
            cl_note FAIL 'Not disconnected' "What is connected at $shown now is not a Windows shared folder (the system calls its kind $CL_OUT). The toolbox does not touch that. Nothing was changed."
            return 0
            ;;
    esac
    cl_busy "Disconnecting $unc..."
    cl_run -t 60 umount -- "$where"
    rc=$CL_RC
    out=$CL_OUT
    if [ "$CL_DRYRUN" = 1 ]; then
        # in a real run the folder is removed only when it is empty afterwards
        if cl_share_below "$where" && ! cl_share_far "${where%/*}"; then cl_run rmdir -- "$where"; fi
        cl_note INFO 'Trial run' 'Nothing was changed.'
        return 0
    fi
    # what counts is whether it is still connected, not only what the system reported
    cl_share_state "$where"
    case $CL_OUT in
        ours)
            if [ "$rc" -ne 0 ]; then cl_share_disconnect_failed "$rc" "$out" "$where"
            else cl_note OK 'Disconnected' "$unc was disconnected from $shown." "Another shared folder is still connected at the same place, under the one that is gone now. The page lists it. The folder $shown stays."; fi
            return 0
            ;;
        unknown)
            if [ "$rc" -ne 0 ]; then cl_share_disconnect_failed "$rc" "$out" "$where"; return 0; fi
            cl_note OK 'Disconnected' "$unc is no longer connected to this computer. The files on the server were not touched." "The folder $shown was left as it is."
            return 0
            ;;
        free) ;;
        *)
            cl_note OK 'Disconnected' "$unc is no longer connected to this computer. The files on the server were not touched." "Something else is connected at $shown now, so that folder stays."
            return 0
            ;;
    esac
    text="The folder $shown itself is still there."
    if ! cl_share_below "$where"; then
        text="The folder $shown itself is still there (the toolbox only removes folders below /mnt, /media or /srv)."
    elif cl_share_far "${where%/*}"; then
        text="The folder $shown itself is still there: it lies inside a folder that comes from another computer, and the toolbox removes nothing there."
    elif cl_share_dir_empty "$where"; then
        if cl_run rmdir -- "$where"; then text="The empty folder $shown was removed too."
        else text="The empty folder $shown could not be removed. It does no harm."; fi
    elif [ -d "$where" ]; then
        text="The folder $shown is still there, because it has files of this computer in it."
    fi
    cl_note OK 'Disconnected' "$unc is no longer connected to this computer. The files on the server were not touched." "$text" 'To get it again: C on this page (you will need the password again).'
    return 0
}

cl_job_share() {
    while :; do
        cl_busy 'Looking at the shared folders...'
        cl_share_read
        cl_share_page
        cl_page_show 'C connect a shared folder   D disconnect one   Esc back' 'CD'
        case $CL_KEY in
            C) cl_share_connect ;;
            D) cl_share_disconnect ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 75-updates.sh - Updates and software: how many updates wait, how old the list of updates
# is, whether the computer waits for a restart; install the updates, read the list again,
# install the usual tools, restart the computer.
#
# Never done here: moving the system to a newer release, removing packages, adding package
# sources, reading the list from the servers while the page only looks ("apt-get update").
#
# For trial runs only: with CL_DRYRUN=1 and P_TESTROOT=<folder> the page reads its files
# (var/lib/apt/lists, var/log/apt/history.log, var/run/reboot-required ...) from under that
# folder instead of from the real system. Without CL_DRYRUN=1 the folder is ignored.
# ======================================================================================

P_TESTROOT="${P_TESTROOT:-}"
P_ROOT=''
# the usual tools: package | another package that brings the same commands | what it is for
P_TOOLS=(
    'curl||fetches a web address (tests, downloads)'
    'wget||downloads files from the web'
    'git||gets source code and keeps its versions'
    'vim||text editor with many functions'
    'nano||simple text editor, the easy one'
    'htop||what is running, like Task Manager'
    'unzip||unpacks .zip files'
    'zip||makes .zip files'
    'jq||reads and filters JSON data'
    'net-tools||older network commands: ifconfig, netstat'
    'dnsutils|bind9-dnsutils|DNS look-ups: dig, nslookup'
    'traceroute||the way to another computer, like tracert'
    'tcpdump||records network traffic to find faults'
    'tree||shows folders as a tree'
    'tmux||keeps a session alive when the line drops'
    'rsync||copies and syncs folders, like robocopy'
    'lsof||which program has a file or port open'
    'ca-certificates||trusted certificate list, needed for https'
)
P_APT=0
P_COUNT=''
P_SEC=''
P_COUNT_BY=''
P_NAMES=()
P_LISTS='unknown'
P_LISTS_AT=''
P_LISTS_AGE=0
P_LISTS_READ=0
P_READ_AT=''
P_HIST=0
P_HIST_FROM=''
P_UPG_WHEN=''
P_UPG_AGE=''
P_REBOOT=0
P_REBOOT_FOR=()
P_AUTO='unknown'
P_AUTO_WHY=''
P_AUTO_EVERY=''
P_FREE=''
P_TOOLS_OK=0
P_MISS=()
P_MISS_ALT=()
P_MISS_WHAT=()
P_ATTN=()
P_HINT=()
P_FRESH=0
P_MARK=''
P_WHY=''
P_GOOD=0
P_BAD=0
P_HOSTS=''
P_REASON=''
P_UNKNOWN=()
P_REST=()
P_WANT=()
P_WANT_ALT=()
P_PLAN_REMOVE=()
P_PLAN_NEW=0

# ---- small helpers --------------------------------------------------------------------

cl_updates_ago() {
    # cl_updates_ago SECONDS -> CL_OUT in words: "a moment ago", "25 minutes ago", "5 hours ago", "9 days ago"
    local s=$1
    if [ "$s" -lt 120 ]; then CL_OUT='a moment ago'
    elif [ "$s" -lt 7200 ]; then CL_OUT="$((s / 60)) minutes ago"
    elif [ "$s" -lt 172800 ]; then CL_OUT="$((s / 3600)) hours ago"
    else CL_OUT="$((s / 86400)) days ago"; fi
}

cl_updates_join() {
    # cl_updates_join TEXT... -> CL_OUT like "a", "a and b", "a, b and c"
    local out='' n=$# i=0 text
    for text in "$@"; do
        i=$((i + 1))
        if [ "$i" -eq 1 ]; then out=$text
        elif [ "$i" -eq "$n" ]; then out+=" and $text"
        else out+=", $text"; fi
    done
    CL_OUT=$out
}

cl_updates_newest() {
    # cl_updates_newest FOLDER -> CL_OUT: the date (seconds since 1970) of the newest file in FOLDER. 1 when it has
    # no file, 2 when the date cannot be read. The file "lock" is always there and is not a list.
    local dir=$1 file newest=''
    CL_OUT=''
    [ -d "$dir" ] || return 1
    for file in "$dir"/*; do
        [ -f "$file" ] || continue
        [ "${file##*/}" = 'lock' ] && continue
        if [ -z "$newest" ] || [ "$file" -nt "$newest" ]; then newest=$file; fi
    done
    [ -n "$newest" ] || return 1
    CL_OUT=$(stat -c %Y -- "$newest" 2>/dev/null) || CL_OUT=''
    [[ $CL_OUT =~ ^[0-9]+$ ]] || return 2
    return 0
}

cl_updates_count_text() {
    # -> CL_OUT like "161 updates wait. 110 of them are security updates." (from P_COUNT and P_SEC)
    local text
    if [ "$P_COUNT" -eq 1 ]; then
        text='1 update waits.'
        if [ -n "$P_SEC" ]; then
            if [ "$P_SEC" -ge 1 ]; then text+=' It is a security update.'; else text+=' It is not a security update.'; fi
        fi
    else
        text="$P_COUNT updates wait."
        if [ -n "$P_SEC" ]; then
            if [ "$P_SEC" -eq 0 ]; then text+=' None of them is a security update.'
            elif [ "$P_SEC" -ge "$P_COUNT" ]; then text+=' All of them are security updates.'
            elif [ "$P_SEC" -eq 1 ]; then text+=' 1 of them is a security update.'
            else text+=" $P_SEC of them are security updates."; fi
        fi
    fi
    CL_OUT=$text
}

cl_updates_tool_there() {
    # cl_updates_tool_there NAME OTHER - 0 when the package NAME is installed, or OTHER, which brings the same commands
    cl_pkg_installed "$1" && return 0
    [ -n "$2" ] && cl_pkg_installed "$2" && return 0
    return 1
}

cl_updates_apt_name() {
    # cl_updates_apt_name NAME OTHER -> CL_OUT: the name to hand to the package tool. NAME when the package sources
    # of this computer offer a package of exactly that name, otherwise OTHER (on newer systems "dnsutils" is only
    # another name for bind9-dnsutils, and the package tool then installs that one).
    local name=$1 other=$2
    if [ -z "$other" ]; then CL_OUT=$name; return 0; fi
    if cl_read apt-cache policy "$name" && [[ $CL_OUT == *'Candidate: '* ]] && [[ $CL_OUT != *'Candidate: (none)'* ]]; then CL_OUT=$name
    else CL_OUT=$other; fi
    return 0
}

# ---- what the package tool printed -----------------------------------------------------
# A long command shows its lines on the screen and copies them to the log. To say in plain words why it failed, the
# toolbox notes how long the log is before the command and reads the new part afterwards.

cl_updates_mark() {
    P_MARK=$(stat -c %s -- "$CL_LOG" 2>/dev/null) || P_MARK=''
    if [ -z "$P_MARK" ] && [ ! -e "$CL_LOG" ]; then P_MARK=0; fi
    [[ $P_MARK =~ ^[0-9]+$ ]] || P_MARK=''
    return 0
}

cl_updates_said() {
    # -> CL_OUT: what was written to the log since cl_updates_mark ('' when the log cannot be read)
    CL_OUT=''
    [ -n "$P_MARK" ] || return 1
    [ -r "$CL_LOG" ] || return 1
    CL_OUT=$(tail -c "+$((P_MARK + 1))" -- "$CL_LOG" 2>/dev/null | tr -d '\000')
    return 0
}

cl_updates_net_text() {
    # 0 when the lines of the package tool say that it could not reach a server
    [[ $1 == *'Temporary failure resolving'* || $1 == *'Could not resolve'* || $1 == *'Could not connect'* ||
        $1 == *'Unable to connect'* || $1 == *'Failed to fetch'* || $1 == *'Network is unreachable'* ||
        $1 == *'Connection timed out'* ]]
}

cl_updates_fetch() {
    # cl_updates_fetch TEXT - the lines of "reading the list again" -> P_GOOD (answers from package sources), P_BAD
    # (lines about sources that did not answer), P_HOSTS (up to three of their names, ready for a sentence)
    local line host seen=' ' n=0
    P_GOOD=0; P_BAD=0; P_HOSTS=''
    while IFS= read -r line; do
        case $line in
            Hit:[0-9]*' '* | Get:[0-9]*' '*) P_GOOD=$((P_GOOD + 1)) ;;
            'W: Failed to fetch '* | 'E: Failed to fetch '*) P_BAD=$((P_BAD + 1)) ;;
            Err:[0-9]*' '*)
                P_BAD=$((P_BAD + 1))
                host=${line#* }
                host=${host%% *}
                # only sources on another computer have a name to show (not a folder or a disc of this one)
                [[ $host =~ ^([a-z]+\+)?(https?|ftp):// ]] || continue
                host=${host#*://}
                host=${host%%/*}
                host=${host##*@}
                [[ $host =~ ^[A-Za-z0-9._:-]+$ ]] || continue
                [[ $seen == *" $host "* ]] && continue
                seen+="$host "
                n=$((n + 1))
                [ "$n" -le 3 ] && P_HOSTS+="${P_HOSTS:+, }$host"
                ;;
        esac
    done <<<"$1"
    return 0
}

cl_updates_why() {
    # cl_updates_why EXIT_CODE TEXT STEP - why did the package tool not do its work? STEP: list (reading the list
    # again) or install. -> P_WHY: '' (nothing wrong found), broken, lock, remove, space, clock, time, stale, pkg,
    # net, tool or other; CL_OUT: the likely reason in plain words.
    local rc=$1 text=$2 step=$3 said='' line names='' on=0
    P_WHY=''
    CL_OUT=''
    if [ "$rc" -eq 0 ]; then
        # reading the list ends "well" even when no server answered: only its lines tell
        if [ "$step" = 'list' ] && cl_updates_net_text "$text"; then P_WHY='net'; fi
    elif [[ $text == *'dpkg was interrupted'* ]]; then P_WHY='broken'
    elif [[ $text == *'E: Could not get lock'* || $text == *'E: Unable to lock '* || $text == *'is another process using it'* ]]; then P_WHY='lock'
    elif [[ $text == *'remove is disabled'* || $text == *'not supposed to delete stuff'* ]]; then P_WHY='remove'
    elif [[ $text == *'No space left on device'* || $text == *'enough free space in'* ]]; then P_WHY='space'
    elif [[ $text == *'is not valid yet'* ]]; then P_WHY='clock'
    elif [ "$rc" -eq 124 ]; then P_WHY='time'
    elif [[ $text == *'404  Not Found'* ]]; then
        if [ "$step" = 'install' ]; then P_WHY='stale'; else P_WHY='other'; fi
    elif [[ $text == *'Errors were encountered while processing:'* || $text == *'Sub-process /usr/bin/dpkg returned an error code'* ]]; then P_WHY='pkg'
    elif cl_updates_net_text "$text"; then P_WHY='net'
    elif [ "$rc" -eq 126 ] || [ "$rc" -eq 127 ]; then P_WHY='tool'
    else P_WHY='other'; fi
    case $P_WHY in
        broken) CL_OUT='An earlier installation on this computer was cut off half-way. The package tool does no other work until that is repaired. The repair command is:'$'\n''    sudo dpkg --configure -a'$'\n''The toolbox does not run it for you: type it at the command line, watch what it reports, then try again here.' ;;
        lock) CL_OUT='Another package job is running on this computer right now (often the automatic check for updates, shortly after the computer has started). Only one can work at a time. Try again in a few minutes.' ;;
        remove) CL_OUT='For this the package tool would remove other programs from this computer. The toolbox does not let it do that, so it stopped and nothing was installed. Whether those programs may go is for a person to decide.' ;;
        space) CL_OUT='The disk is full: the package tool had no room left for its files. Make room on the disk, then try again.' ;;
        clock) CL_OUT='The date or time of this computer is wrong (it is behind), so it does not accept what the package servers send. Set the clock right, then try again.' ;;
        time)
            if [ "$step" = 'list' ]; then CL_OUT='Reading the list took longer than 5 minutes and was stopped. Mostly that means that the package servers cannot be reached from here, or answer very slowly.'
            else CL_OUT='It took longer than the toolbox allows and was stopped. Packages may be half installed now. If the next try says that an installation was cut off, the repair command is:'$'\n''    sudo dpkg --configure -a'; fi
            ;;
        stale) CL_OUT='The package servers no longer have a file that the list on this computer names, so the list is out of date. Read it again (C on the page), then try once more.' ;;
        net) CL_OUT='This computer has no way to the package servers: they did not answer. In a closed lab network that is normal, and then nothing can be fetched from here. Otherwise check the network settings and the DNS server of this computer.' ;;
        tool) CL_OUT='The package tool (apt-get) could not be started on this computer.' ;;
        pkg)
            # the package tool names the packages it could not finish, one to a line, under this heading
            while IFS= read -r line; do
                if [ "$on" = 1 ]; then
                    case $line in ' '*) ;; *) break ;; esac
                    cl_trim "$line"
                    [[ $CL_OUT =~ ^[A-Za-z0-9][A-Za-z0-9+._:-]*$ ]] || continue
                    [ "${#names}" -lt 120 ] && names+="${names:+, }$CL_OUT"
                elif [[ $line == *'Errors were encountered while processing:'* ]]; then
                    on=1
                fi
            done <<<"$(grep -A 12 'Errors were encountered while processing:' <<<"$text" 2>/dev/null)"
            CL_OUT="The package tool could not finish setting up one of the packages${names:+ ($names)} and stopped there. That is a fault in that package or in its settings on this computer. Somebody who knows Linux should look at the lines in the log."
            ;;
        other)
            said=$(grep -m 1 '^E: ' <<<"$text" 2>/dev/null) || said=''
            cl_clean "${said:0:200}"
            said=$CL_OUT
            CL_OUT="The package tool stopped with an error (code $rc)."
            [ -n "$said" ] && CL_OUT+=" It said:  $said"
            ;;
    esac
    return 0
}

cl_updates_held_why() {
    # cl_updates_held_why TEXT - the lines of the installation -> CL_OUT: why some updates still wait afterwards
    if [[ $1 == *'deferred due to phasing'* ]]; then CL_OUT='Ubuntu hands these out step by step over some days and has not released them to this computer yet. They come later by themselves.'
    elif [[ $1 == *'have been kept back'* ]]; then CL_OUT='The package tool keeps them back for now. Mostly that is on purpose: some updates are handed out step by step over some days, and an update that would remove another program is left to a person.'
    else CL_OUT='The package tool holds them back for now.'; fi
}

cl_updates_unknown() {
    # cl_updates_unknown TEXT - which packages did the package tool not find in its sources? -> P_UNKNOWN
    local line name
    P_UNKNOWN=()
    while IFS= read -r line; do
        case $line in
            'E: Unable to locate package '*) name=${line#E: Unable to locate package } ;;
            "E: Package '"*"' has no installation candidate")
                name=${line#E: Package \'}
                name=${name%%\'*}
                ;;
            *) continue ;;
        esac
        [[ $name =~ ^[a-z0-9][a-z0-9+.-]*$ ]] && P_UNKNOWN+=("$name")
    done <<<"$1"
    return 0
}

# ---- reading ----------------------------------------------------------------------------

cl_updates_read_counts() {
    # How many updates wait? First the quick counter of Ubuntu (its two numbers "updates;security" come on standard
    # error), then the names from "apt list". The list itself is never fetched here.
    local check="$P_ROOT/usr/lib/update-notifier/apt-check" out='' line last='' name prev='' suite sec=0 odd=0
    P_COUNT=''; P_SEC=''; P_COUNT_BY=''; P_NAMES=()
    if [ -f "$check" ] && [ -x "$check" ]; then
        out=$(LC_ALL=C timeout 20 "$check" 2>&1 >/dev/null </dev/null)
        out=${out//$'\r'/}
        while IFS= read -r line; do
            [ -n "$line" ] && last=$line
        done <<<"$out"
        cl_trim "$last"
        if [[ $CL_OUT =~ ^([0-9]{1,6})\;([0-9]{1,6})$ ]]; then
            P_COUNT=$((10#${BASH_REMATCH[1]}))
            P_SEC=$((10#${BASH_REMATCH[2]}))
            P_COUNT_BY='check'
            [ "$P_SEC" -gt "$P_COUNT" ] && P_SEC=''
        fi
    fi
    if cl_read -t 20 apt list --upgradable; then
        while IFS= read -r line; do
            case $line in '' | 'Listing'* | 'N: '* | 'W: '*) continue ;; esac
            name=${line%%/*}
            if [[ $line != */*' [upgradable from: '* ]] || ! [[ $name =~ ^[a-z0-9][a-z0-9+.-]*$ ]]; then odd=$((odd + 1)); continue; fi
            [ "$name" = "$prev" ] && continue
            prev=$name
            suite=${line#*/}
            suite=${suite%% *}
            [[ $suite == *security* ]] && sec=$((sec + 1))
            P_NAMES+=("$name")
        done <<<"$CL_OUT"
        # an answer with lines the toolbox does not understand is no answer: better "not known" than a wrong number
        if [ "$odd" -gt 0 ]; then P_NAMES=()
        elif [ -z "$P_COUNT" ]; then
            P_COUNT=${#P_NAMES[@]}
            P_SEC=$sec
            P_COUNT_BY='list'
        fi
    fi
    return 0
}

cl_updates_read_lists() {
    # How old is the list of updates on this computer? -> P_LISTS: have, none or unknown; P_LISTS_AT, P_LISTS_AGE;
    # P_LISTS_READ=1 when the date is the exact time of the last reading (the package tool of Ubuntu leaves a mark
    # for that), 0 when it is only the date of the newest file of the list.
    local dir="$P_ROOT/var/lib/apt/lists" mark="$P_ROOT/var/lib/apt/periodic/update-success-stamp" at='' now
    P_LISTS='unknown'; P_LISTS_AT=''; P_LISTS_AGE=0; P_LISTS_READ=0
    if [ ! -d "$dir" ]; then
        [ "$P_APT" = 1 ] && P_LISTS='none'
        return 0
    fi
    cl_updates_newest "$dir"
    case $? in
        0) ;;
        1) P_LISTS='none'; return 0 ;;
        *) return 0 ;;
    esac
    P_LISTS='have'
    P_LISTS_AT=$CL_OUT
    if [ -e "$mark" ]; then
        at=$(stat -c %Y -- "$mark" 2>/dev/null) || at=''
        if [[ $at =~ ^[0-9]+$ ]] && [ "$at" -ge "$P_LISTS_AT" ]; then P_LISTS_AT=$at; P_LISTS_READ=1; fi
    fi
    if [ -n "$P_READ_AT" ] && [ "$P_READ_AT" -ge "$P_LISTS_AT" ]; then P_LISTS_AT=$P_READ_AT; P_LISTS_READ=1; fi
    printf -v now '%(%s)T' -1
    P_LISTS_AGE=$((now - P_LISTS_AT))
    return 0
}

cl_updates_read_history() {
    # When did a package last get a newer version? From the package tool's own log, the newest file first (it
    # starts a new file every month). -> P_HIST (1: such a log could be read and understood), P_HIST_FROM (the oldest date seen),
    # P_UPG_WHEN ("2026-12-27 16:12:55", '' when no update is in the log), P_UPG_AGE (seconds, '' when unknown)
    local base="$P_ROOT/var/log/apt/history.log" file n out upg first now
    local prog='/^Start-Date: /{d=$2" "$3; if(f=="")f=d} /^Upgrade: /{if(d!="")u=d} END{print u; print f}'
    local -a files=()
    P_HIST=0; P_HIST_FROM=''; P_UPG_WHEN=''; P_UPG_AGE=''
    files=("$base")
    for n in 1 2 3 4 5 6 7 8 9 10 11 12; do files+=("$base.$n" "$base.$n.gz"); done
    for file in "${files[@]}"; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        case $file in
            *.gz)
                cl_have zcat || continue
                out=$(zcat -- "$file" 2>/dev/null | LC_ALL=C awk "$prog" 2>/dev/null) || continue
                ;;
            *) out=$(LC_ALL=C awk "$prog" "$file" 2>/dev/null) || continue ;;
        esac
        P_HIST=1
        upg=''; first=''
        { IFS= read -r upg; IFS= read -r first; } <<<"$out"
        if [[ $first =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then P_HIST_FROM=$first; fi
        [ -n "$upg" ] || continue
        if [[ $upg =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then P_UPG_WHEN=$upg
        else P_HIST=0; fi
        break
    done
    if [ -n "$P_UPG_WHEN" ] && cl_read date -d "$P_UPG_WHEN" +%s && [[ $CL_OUT =~ ^[0-9]+$ ]]; then
        printf -v now '%(%s)T' -1
        [ "$now" -ge "$CL_OUT" ] && P_UPG_AGE=$((now - CL_OUT))
    fi
    return 0
}

cl_updates_read_restart() {
    # Does the computer wait for a restart? Ubuntu and Debian leave a small file as a note when an update needs
    # one, and beside it the names of the packages that asked for it.
    local file line seen=' '
    P_REBOOT=0; P_REBOOT_FOR=()
    for file in "$P_ROOT/var/run/reboot-required" "$P_ROOT/run/reboot-required"; do
        [ -e "$file" ] || continue
        P_REBOOT=1
        if [ -r "$file.pkgs" ]; then
            while IFS= read -r line || [ -n "$line" ]; do
                cl_trim "$line"
                line=$CL_OUT
                [[ $line =~ ^[A-Za-z0-9][A-Za-z0-9+._:-]*$ ]] || continue
                [[ $seen == *" $line "* ]] && continue
                seen+="$line "
                P_REBOOT_FOR+=("$line")
            done <"$file.pkgs"
        fi
        break
    done
    return 0
}

cl_updates_read_auto() {
    # Does the system install security updates by itself (unattended upgrades)? Information only.
    # -> P_AUTO: on, off or unknown; P_AUTO_WHY: '' or what keeps it from working; P_AUTO_EVERY: the setting's value
    local file="$P_ROOT/etc/apt/apt.conf.d/20auto-upgrades" value='' line known=0
    P_AUTO='unknown'; P_AUTO_WHY=''; P_AUTO_EVERY=''
    if [ -z "$P_ROOT" ] && cl_read apt-config dump APT::Periodic::Unattended-Upgrade; then
        # the setting as the package tool itself sees it, from all its settings files together
        known=1
        if [[ $CL_OUT =~ Unattended-Upgrade\ \"([^\"]*)\" ]]; then value=${BASH_REMATCH[1]}; fi
    elif [ -r "$file" ]; then
        known=1
        while IFS= read -r line || [ -n "$line" ]; do
            cl_trim "$line"
            line=$CL_OUT
            case $line in '//'* | '#'*) continue ;; esac
            if [[ $line =~ ^APT::Periodic::Unattended-Upgrade[[:space:]]+\"([^\"]*)\" ]]; then value=${BASH_REMATCH[1]}; fi
        done <"$file"
    elif [ "$P_APT" = 1 ]; then
        known=1
    fi
    [ "$known" = 1 ] || return 0
    case $value in
        '' | 0 | 00 | false | no) P_AUTO='off'; return 0 ;;
    esac
    P_AUTO='on'
    P_AUTO_EVERY=$value
    if [ ! -x "$P_ROOT/usr/bin/unattended-upgrade" ] && [ ! -x "$P_ROOT/usr/bin/unattended-upgrades" ]; then
        P_AUTO='off'
        P_AUTO_WHY='program'
    elif cl_unit_exists apt-daily-upgrade.timer && ! cl_unit_enabled apt-daily-upgrade.timer; then
        P_AUTO='off'
        P_AUTO_WHY='timer'
    fi
    return 0
}

cl_updates_read_space() {
    # Free space on the system disk (/) in bytes -> P_FREE ('' when it cannot be read)
    local kb
    P_FREE=''
    cl_read df -Pk / || return 0
    kb=$(printf '%s\n' "$CL_OUT" | awk 'END { print $(NF - 2) }' 2>/dev/null) || kb=''
    if [[ $kb =~ ^[0-9]+$ ]]; then P_FREE=$((kb * 1024)); fi
    return 0
}

cl_updates_read_tools() {
    # Which of the usual tools are not installed? -> P_MISS, P_MISS_ALT, P_MISS_WHAT (same order);
    # P_TOOLS_OK=0 when this system cannot be asked (then the page leaves the tools out)
    local entry name other what
    P_TOOLS_OK=0; P_MISS=(); P_MISS_ALT=(); P_MISS_WHAT=()
    cl_have dpkg-query || return 0
    P_TOOLS_OK=1
    for entry in "${P_TOOLS[@]}"; do
        IFS='|' read -r name other what <<<"$entry"
        cl_updates_tool_there "$name" "$other" && continue
        P_MISS+=("$name")
        P_MISS_ALT+=("$other")
        P_MISS_WHAT+=("$what")
    done
    return 0
}

cl_updates_read() {
    # Reads everything the page shows. Changes nothing.
    local text
    P_ROOT=''
    if [ "$CL_DRYRUN" = 1 ] && [ -n "$P_TESTROOT" ] && [ -d "$P_TESTROOT" ]; then P_ROOT=${P_TESTROOT%/}; fi
    P_APT=0
    if cl_have apt-get && cl_have dpkg-query; then P_APT=1; fi
    cl_updates_read_counts
    cl_updates_read_lists
    # without a list on this computer the package tool answers "nothing waits", and that would not be true
    if [ "$P_LISTS" = 'none' ]; then P_COUNT=''; P_SEC=''; fi
    cl_updates_read_history
    cl_updates_read_restart
    cl_updates_read_auto
    cl_updates_read_space
    cl_updates_read_tools

    # what needs attention, in a few words each, and the key that helps
    P_ATTN=(); P_HINT=()
    if [ "$P_LISTS" = 'none' ]; then
        P_ATTN+=('this computer has no list of updates yet')
        P_HINT+=('C reads it')
    elif [ -n "$P_COUNT" ] && [ "$P_COUNT" -gt 0 ]; then
        if [ "$P_COUNT" -eq 1 ]; then
            if [ -n "$P_SEC" ] && [ "$P_SEC" -ge 1 ]; then text='1 security update waits'; else text='1 update waits'; fi
        else
            text="$P_COUNT updates wait"
            if [ -n "$P_SEC" ] && [ "$P_SEC" -gt 0 ]; then text+=" ($P_SEC for security)"; fi
        fi
        P_ATTN+=("$text")
        if [ "$P_COUNT" -eq 1 ]; then P_HINT+=('U installs it'); else P_HINT+=('U installs them'); fi
    fi
    if [ "$P_LISTS" = 'have' ]; then
        if [ "$P_LISTS_AGE" -lt -300 ]; then
            P_ATTN+=('the clock of this computer looks wrong')
            P_HINT+=('')
        elif [ "$P_LISTS_AGE" -gt 604800 ]; then
            P_ATTN+=("the list of updates is $((P_LISTS_AGE / 86400)) days old")
            P_HINT+=('C reads it again')
        fi
    fi
    if [ "$P_REBOOT" = 1 ]; then
        P_ATTN+=('the computer waits for a restart')
        P_HINT+=('R restarts it')
    fi
    if [ -n "$P_FREE" ] && [ "$P_FREE" -lt 1073741824 ]; then
        P_ATTN+=('the system disk is nearly full')
        P_HINT+=('')
    fi
    return 0
}

# ---- the page ---------------------------------------------------------------------------

cl_updates_page() {
    # Builds the page from what cl_updates_read found.
    local n=${#P_ATTN[@]} text date row i shown total
    cl_page_begin 'Updates and software'
    if [ "$n" -gt 1 ]; then
        cl_updates_join "${P_ATTN[@]}"
        cl_line WARN "${CL_OUT^}. The lines below say what to do."
    elif [ "$n" -eq 1 ]; then
        text="${P_ATTN[0]^}."
        if [ -n "${P_HINT[0]}" ]; then text+=" ${P_HINT[0]}."; else text+=' The lines below say more.'; fi
        cl_line WARN "$text"
    elif [ -z "$P_COUNT" ]; then
        cl_line '??' 'The toolbox could not find out whether updates wait on this computer. The lines below say what it does know.'
    else
        cl_line OK 'Nothing here needs attention: no updates wait and no restart is needed.'
    fi

    cl_head 'Updates'
    if [ "$P_LISTS" = 'none' ]; then
        cl_line WARN 'This computer has no list of updates yet (it was never read, or somebody cleaned it away), so nobody can tell what waits. C reads it.'
    elif [ -z "$P_COUNT" ] && [ "$P_APT" != 1 ]; then
        cl_line '??' "The toolbox counts updates only where the package tool apt is used (Ubuntu, Debian and their relatives). On this system ($CL_PRETTY) it cannot tell what waits."
    elif [ -z "$P_COUNT" ]; then
        cl_line '??' 'The package tool did not say how many updates wait (no answer within 20 seconds, or an answer the toolbox does not understand).'
    elif [ "$P_COUNT" -eq 0 ]; then
        cl_line OK 'No updates wait.'
        total=${#P_NAMES[@]}
        if [ "$P_COUNT_BY" = 'check' ] && [ "$total" -gt 0 ]; then
            text=''
            for ((i = 0; i < total && i < 6; i++)); do text+="${text:+, }${P_NAMES[i]}"; done
            [ "$total" -gt 6 ] && text+=' and more'
            if [ "$total" -eq 1 ]; then cl_line INFO "1 package has a newer version that is held back for now ($text). Ubuntu hands some updates out step by step over a few days, and a package can be kept on purpose. Nothing to do."
            else cl_line INFO "$total packages have a newer version that is held back for now ($text). Ubuntu hands some updates out step by step over a few days, and a package can be kept on purpose. Nothing to do."; fi
        fi
    else
        cl_updates_count_text
        if [ "$P_COUNT" -eq 1 ]; then cl_line WARN "$CL_OUT U installs it."; else cl_line WARN "$CL_OUT U installs them."; fi
        total=${#P_NAMES[@]}
        if [ "$total" -gt 0 ]; then
            text=''
            for ((i = 0; i < total && i < 12; i++)); do text+="${text:+, }${P_NAMES[i]}"; done
            if [ "$total" -gt 12 ]; then cl_line '' "Packages with a newer version (the first 12 by name): $text, and more."
            else cl_line '' "Packages with a newer version: $text."; fi
        fi
    fi
    if [ "$P_LISTS" = 'have' ]; then
        printf -v date '%(%Y-%m-%d %H:%M)T' "$P_LISTS_AT"
        if [ "$P_LISTS_AGE" -lt -300 ]; then
            cl_line WARN "The list of updates is dated $date, and that is later than the clock of this computer says now. The date or time of this computer is probably wrong; updates fail while that is so."
        elif [ "$P_LISTS_AGE" -gt 604800 ]; then
            if [ "$P_LISTS_READ" = 1 ]; then cl_line WARN "The list of updates was last read $((P_LISTS_AGE / 86400)) days ago ($date): it may be out of date, so more may wait than is shown here. C reads it again."
            else cl_line WARN "The list of updates on this computer is $((P_LISTS_AGE / 86400)) days old (its newest part is from $date): it may be out of date, so more may wait than is shown here. C reads it again."; fi
        else
            cl_updates_ago "$P_LISTS_AGE"
            if [ "$P_LISTS_READ" = 1 ]; then cl_line OK "The list of updates was last read $CL_OUT ($date)."
            else cl_line OK "The list of updates on this computer is from $date ($CL_OUT)."; fi
        fi
    fi
    if [ -n "$P_UPG_WHEN" ]; then
        if [ -n "$P_UPG_AGE" ]; then
            cl_updates_ago "$P_UPG_AGE"
            cl_line INFO "Updates were last installed $CL_OUT (${P_UPG_WHEN:0:16})."
        else
            cl_line INFO "Updates were last installed on ${P_UPG_WHEN:0:16}."
        fi
    elif [ "$P_HIST" = 1 ] && [ -n "$P_HIST_FROM" ]; then
        # an empty log (a new one is started every month) says nothing, so then the line is left out
        cl_line INFO "The package tool's own log shows no installed updates (it goes back to ${P_HIST_FROM:0:10})."
    fi
    case $P_AUTO in
        on)
            case $P_AUTO_EVERY in
                1 | always) cl_line INFO 'Security updates are installed by the system itself, about once a day (unattended upgrades).' ;;
                *) cl_line INFO 'Security updates are installed by the system itself from time to time (unattended upgrades).' ;;
            esac
            ;;
        off)
            case $P_AUTO_WHY in
                program) cl_line INFO 'Security updates are not installed automatically on this computer: the setting for it is on, but the program for it (unattended-upgrades) is not installed. They wait for U.' ;;
                timer) cl_line INFO 'Security updates are not installed automatically on this computer: the setting for it is on, but the daily timer that would start it is switched off. They wait for U.' ;;
                *) cl_line INFO 'Security updates are not installed automatically on this computer. They wait until somebody installs them with U.' ;;
            esac
            ;;
    esac

    cl_head 'Restart and disk space'
    if [ "$P_REBOOT" = 1 ]; then
        text=''
        total=${#P_REBOOT_FOR[@]}
        for ((i = 0; i < total && i < 5; i++)); do text+="${text:+, }${P_REBOOT_FOR[i]}"; done
        [ "$total" -gt 5 ] && text+=' and more'
        cl_line WARN "This computer waits for a restart: updates that are installed only take effect after it${text:+ (asked for by: $text)}. R restarts it."
    elif [ "$P_APT" = 1 ]; then
        cl_line OK 'No restart is needed.'
    fi
    if [ -n "$P_FREE" ]; then
        cl_human "$P_FREE"
        if [ "$P_FREE" -lt 1073741824 ]; then cl_line WARN "Only $CL_OUT are free on the system disk (/). Updates may fail when the disk is full: make room first."
        else cl_line OK "$CL_OUT are free on the system disk (/)."; fi
    else
        cl_line '??' 'The toolbox could not read how much space is free on the system disk (/).'
    fi

    if [ "$P_TOOLS_OK" = 1 ]; then
        cl_head 'The usual tools'
        total=${#P_TOOLS[@]}
        shown=${#P_MISS[@]}
        if [ "$shown" -eq 0 ]; then
            cl_line OK "All $total usual tools are installed (curl, git, unzip, tcpdump and the like)."
        else
            if [ "$shown" -eq 1 ]; then cl_line INFO "1 of the $total usual tools is not installed. T installs it."
            elif [ "$shown" -eq "$total" ]; then cl_line INFO "None of the $total usual tools is installed. T installs them."
            else cl_line INFO "$shown of the $total usual tools are not installed. T installs them."; fi
            for i in "${!P_MISS[@]}"; do
                printf -v row '%-15s %s' "${P_MISS[i]}" "${P_MISS_WHAT[i]}"
                cl_row "$row"
            done
        fi
    fi
}

# ---- the keys -----------------------------------------------------------------------------
# Each key has a part that does the work and a part that only reports (cl_updates_..._report). The report gets the
# exit code and the lines of the package tool, looks again at the computer and says in plain words what happened.

cl_updates_list_state() {
    # cl_updates_list_state EXIT_CODE TEXT - how did "reading the list again" go? -> CL_OUT: ok (every package source
    # answered), part (some did) or fail (none did, or the package tool could not work at all). Leaves P_WHY,
    # P_REASON (the likely reason in plain words), P_GOOD, P_BAD and P_HOSTS for the caller.
    local rc=$1 text=$2
    cl_updates_fetch "$text"
    cl_updates_why "$rc" "$text" list
    P_REASON=$CL_OUT
    if [ "$rc" -eq 0 ] && [ "$P_BAD" -eq 0 ]; then CL_OUT='ok'; return 0; fi
    case $P_WHY in lock | space | clock | time | tool) CL_OUT='fail'; return 0 ;; esac
    if [ "$P_GOOD" -gt 0 ]; then CL_OUT='part'; else CL_OUT='fail'; fi
    return 0
}

cl_updates_planned() {
    # cl_updates_planned TEXT -> CL_OUT: how many packages the installation put in (newer versions and new ones
    # together), from the package tool's own summary line; '' when that line is not there
    CL_OUT=''
    if [[ $1 =~ ([0-9]+)\ upgraded,\ ([0-9]+)\ newly\ installed,\ ([0-9]+)\ to\ remove\ and\ ([0-9]+)\ not\ upgraded ]]; then
        CL_OUT=$((10#${BASH_REMATCH[1]} + 10#${BASH_REMATCH[2]}))
    fi
    return 0
}

cl_updates_install_last() {
    # cl_updates_install_last LIST_STATE EXIT_CODE TEXT -> CL_OUT: the last line under the lines of the installation
    if [ "$1" = 'fail' ]; then CL_OUT='The updates were NOT installed. The next screen says why.'; return 0; fi
    if [ "$2" -ne 0 ]; then CL_OUT='The installation stopped with an error. The next screen says why.'; return 0; fi
    cl_updates_planned "$3"
    # without the package tool's own summary line (the log could not be read) nothing is claimed here
    if [ "$CL_OUT" = 0 ]; then CL_OUT='There was nothing to install.'
    elif [ -n "$CL_OUT" ]; then CL_OUT='The updates are installed.'
    else CL_OUT='The package tool finished without an error.'; fi
    return 0
}

cl_updates_install_report() {
    # cl_updates_install_report BEFORE RC1 TEXT1 RC2 TEXT2 [BY] - the message after U. BEFORE: how many updates
    # waited just before the installation ('' when not known); RC1 and TEXT1: reading the list again; RC2 and TEXT2:
    # the installation (0 and '' when it was not started because the list could not be read); BY: which counter
    # made BEFORE (P_COUNT_BY at that moment).
    local before=$1 rc1=$2 said1=$3 rc2=$4 said2=$5 by=${6:-} state why1 reason hosts good n='' left title kind='OK' text
    local -a parts=()
    cl_updates_list_state "$rc1" "$said1"
    state=$CL_OUT
    why1=$P_WHY
    reason=$P_REASON
    hosts=$P_HOSTS
    good=$P_GOOD
    if [ "$state" = 'ok' ]; then printf -v P_READ_AT '%(%s)T' -1; fi
    cl_busy 'Looking again at what waits...'
    cl_updates_read
    left=$P_COUNT
    # two counts can only be compared when the same counter made them: Ubuntu's own counter also counts packages
    # that come new, the list of the package tool does not (and after a failed installation the first may refuse)
    if [ -n "$by" ] && [ "$by" != "$P_COUNT_BY" ]; then before=''; fi

    if [ "$state" = 'fail' ]; then
        [ -n "$reason" ] || reason='The package tool could not read the list of updates from its servers.'
        if [ "$why1" = 'net' ] && [ -n "$hosts" ]; then reason+=" No answer from: $hosts."; fi
        if [ "$good" -gt 0 ]; then text='Nothing was installed. Parts of the list of updates may have been renewed.'
        else text='Nothing was installed and nothing was changed.'; fi
        cl_note FAIL 'The updates were not installed' "$reason" "$text" "Every line the package tool printed is in the log: $CL_LOG"
        return 0
    fi
    if [ "$rc2" -ne 0 ]; then
        cl_updates_why "$rc2" "$said2" install
        parts+=("$CL_OUT")
        # how much went in before it stopped: only the difference between before and now can tell
        title='The installation did not finish'
        text=''
        if [ -n "$before" ] && [ -n "$left" ] && [ "$before" -gt "$left" ]; then
            n=$((before - left))
            title='Not all updates were installed'
            if [ "$n" -eq 1 ]; then text='1 update was installed before it stopped.'; else text="$n updates were installed before it stopped."; fi
            if [ "$left" -eq 1 ]; then text+=' 1 still waits.'; elif [ "$left" -gt 1 ]; then text+=" $left still wait."; fi
        elif [ -n "$before" ] && [ -n "$left" ] && [ "$before" -eq "$left" ] && [ "$left" -gt 0 ]; then
            title='The updates were not installed'
            if [ "$left" -eq 1 ]; then text='1 update still waits, as before: nothing was installed.'
            else text="$left updates still wait, as many as before: nothing was installed."; fi
        elif [ -n "$left" ] && [ "$left" -gt 0 ]; then
            if [ "$left" -eq 1 ]; then text='1 update still waits.'; else text="$left updates still wait."; fi
        fi
        if [ "$P_REBOOT" = 1 ]; then text+="${text:+ }The computer waits for a restart (R on the page)."; fi
        [ -n "$text" ] && parts+=("$text")
        parts+=("Every line the package tool printed is in the log: $CL_LOG")
        cl_note FAIL "$title" "${parts[@]}"
        return 0
    fi
    cl_updates_planned "$said2"
    n=$CL_OUT
    if [ -z "$n" ] && [ -n "$before" ] && [ -n "$left" ] && [ "$before" -ge "$left" ]; then n=$((before - left)); fi
    if [ "$n" = 0 ]; then
        title='Nothing to install'
        text='The list of updates was read again, and there was nothing to install.'
    else
        title='Updates installed'
        if [ -z "$n" ]; then text='The updates were installed.'
        elif [ "$n" -eq 1 ]; then text='1 update was installed.'
        else text="$n updates were installed."; fi
    fi
    if [ -n "$left" ] && [ "$left" -gt 0 ]; then
        cl_updates_held_why "$said2"
        if [ "$left" -eq 1 ]; then text+=" 1 update still waits. $CL_OUT"; else text+=" $left updates still wait. $CL_OUT"; fi
    elif [ -n "$left" ] && [ "$n" != 0 ]; then
        text+=' Nothing waits any more.'
    fi
    parts+=("$text")
    if [ "$P_REBOOT" = 1 ]; then parts+=('The computer now waits for a restart: the new parts only take effect after it. Press R on the page when it suits.')
    else parts+=('No restart is needed.'); fi
    if [ "$state" = 'part' ]; then
        kind='WARN'
        text="The list could not be read from every package source${hosts:+ (trouble with: $hosts)}. For those the old part of the list was used, so there may be more updates than the toolbox could see."
        if [ "$why1" = 'other' ]; then text+=" $reason"; fi
        parts+=("$text")
    fi
    cl_note "$kind" "$title" "${parts[@]}"
    return 0
}

cl_updates_install() {
    # U: reads the list again and installs everything that waits.
    local before=$P_COUNT by=$P_COUNT_BY question rc1 rc2=0 said1 said2='' state
    local -a ask=()
    P_FRESH=1
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ -n "$before" ] && [ "$before" -gt 1 ]; then question="Install the $before updates now?"
    elif [ "$before" = 1 ]; then question='Install the update now?'
    else question='Look for new updates and install them now?'; fi
    ask+=('First the toolbox reads the list of updates again, then it installs everything that waits. This can take several minutes and cannot be stopped half-way.')
    ask+=('Services that get an update may restart while it runs. Afterwards the computer itself may need a restart.')
    ask+=("No program is removed and the system stays on the same release${CL_VER:+ ($CL_VER)}. This cannot be taken back with Put it back.")
    if [ -n "$P_FREE" ] && [ "$P_FREE" -lt 1073741824 ]; then
        cl_human "$P_FREE"
        ask+=("Careful: only $CL_OUT are free on the system disk. The installation may stop half-way.")
    fi
    cl_confirm "$question" "${ask[@]}" || return 0

    cl_show_begin 'Installing the updates'
    cl_updates_mark
    cl_apt -t 300 update
    rc1=$CL_RC
    cl_updates_said
    said1=$CL_OUT
    cl_updates_list_state "$rc1" "$said1"
    state=$CL_OUT
    # when the list could not be read at all (no server answers, or another job holds the package tool), the
    # installation is not started: it could only fail, and after a long wait
    if [ "$state" != 'fail' ]; then
        # The number on the page came from the old list. Now that the list is new, what waits is counted once more
        # (reading only), so that the message afterwards compares like with like when it says how many went in.
        if [ "$CL_DRYRUN" != 1 ]; then
            cl_updates_read_counts
            before=$P_COUNT
            by=$P_COUNT_BY
        fi
        cl_updates_mark
        cl_apt -t 3600 upgrade --with-new-pkgs
        rc2=$CL_RC
        cl_updates_said
        said2=$CL_OUT
    fi
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_show_end 'Trial run: nothing was installed.'
        cl_note INFO 'Trial run' 'Nothing was installed and nothing was changed.'
        return 0
    fi
    cl_updates_install_last "$state" "$rc2" "$said2"
    cl_show_end "$CL_OUT"
    cl_updates_install_report "$before" "$rc1" "$said1" "$rc2" "$said2" "$by"
    return 0
}

cl_updates_refresh_report() {
    # cl_updates_refresh_report EXIT_CODE TEXT - the message after C
    local rc=$1 said=$2 state why reason hosts good text
    local -a parts=()
    cl_updates_list_state "$rc" "$said"
    state=$CL_OUT
    why=$P_WHY
    reason=$P_REASON
    hosts=$P_HOSTS
    good=$P_GOOD
    if [ "$state" = 'ok' ]; then printf -v P_READ_AT '%(%s)T' -1; fi
    cl_busy 'Looking again at what waits...'
    cl_updates_read
    if [ "$state" = 'fail' ]; then
        [ -n "$reason" ] || reason='The package tool could not read the list from its servers.'
        if [ "$why" = 'net' ] && [ -n "$hosts" ]; then reason+=" No answer from: $hosts."; fi
        if [ "$good" -gt 0 ]; then text='Some package sources did answer, so parts of the list may have been renewed. The rest stays as it was.'
        else text='The list on this computer stays as it is.'; fi
        cl_note FAIL 'The list was not read again' "$reason" "$text" "Every line the package tool printed is in the log: $CL_LOG"
        return 0
    fi
    if [ -z "$P_COUNT" ]; then text='The toolbox could not count what waits now.'
    elif [ "$P_COUNT" -eq 0 ]; then text='No updates wait.'
    else
        cl_updates_count_text
        if [ "$P_COUNT" -eq 1 ]; then text="$CL_OUT U installs it."; else text="$CL_OUT U installs them."; fi
    fi
    if [ "$state" = 'ok' ]; then
        cl_note OK 'The list was read again' "$text"
        return 0
    fi
    parts+=("The list could not be read from every package source${hosts:+ (trouble with: $hosts)}. For those the old part of the list stays in use.")
    if [ "$why" = 'other' ]; then parts+=("$reason"); fi
    parts+=("As far as the list goes now: $text")
    cl_note WARN 'The list was read only in part' "${parts[@]}"
    return 0
}

cl_updates_refresh() {
    # C: reads the list of updates again from the package servers. Installs nothing.
    local rc said
    P_FRESH=1
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_confirm 'Read the list of updates again?' 'The toolbox asks the package servers of this system what is new. That needs a way to the internet, or to a package server inside your network, and can take a few minutes.' 'Only the list is renewed (the old one is replaced for good). No program is installed or changed.' || return 0
    cl_show_begin 'Reading the list of updates again'
    cl_updates_mark
    cl_apt -t 300 update
    rc=$CL_RC
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_show_end 'Trial run: the list was not read.'
        cl_note INFO 'Trial run' 'Nothing was changed.'
        return 0
    fi
    cl_updates_said
    said=$CL_OUT
    cl_updates_list_state "$rc" "$said"
    case $CL_OUT in
        ok) cl_show_end 'The list was read again.' ;;
        part) cl_show_end 'The list was read again only in part. The next screen says more.' ;;
        *) cl_show_end 'The list was NOT read again. The next screen says why.' ;;
    esac
    cl_updates_refresh_report "$rc" "$said"
    return 0
}

cl_updates_tools_rest() {
    # cl_updates_tools_rest TEXT PACKAGE... - the package tool installs all or nothing: one tool that its sources do
    # not offer stops the others too. -> P_UNKNOWN: the packages it did not find; P_REST: the others, to try once
    # more without those (empty when there is nothing to gain)
    local text=$1 pkg
    shift
    P_REST=()
    cl_updates_unknown "$text"
    [ "${#P_UNKNOWN[@]}" -gt 0 ] || return 0
    for pkg in "$@"; do
        [[ " ${P_UNKNOWN[*]} " == *" $pkg "* ]] || P_REST+=("$pkg")
    done
    [ "${#P_REST[@]}" -lt $# ] || P_REST=()
    return 0
}

cl_updates_last_code() {
    # cl_updates_last_code TEXT DEFAULT -> CL_OUT: the exit code of the last command that failed, from the line the
    # toolbox writes to its log for it ("exit code 100 from: ..."); DEFAULT when there is no such line
    local line
    CL_OUT=$2
    line=$(grep -o 'exit code [0-9]* from: ' <<<"$1" 2>/dev/null | tail -n 1) || line=''
    line=${line#exit code }
    line=${line%% *}
    if [[ $line =~ ^[0-9]{1,3}$ ]]; then CL_OUT=$((10#$line)); fi
    return 0
}

cl_updates_tools_report() {
    # cl_updates_tools_report RESULT TEXT - the message after T. RESULT: 0 when the installation said it went well.
    # The tools that were asked for are in P_WANT and P_WANT_ALT, the packages that the sources of this computer do
    # not offer in P_UNKNOWN.
    local rc=$1 said=$2 i text nolist=0
    local -a got=() still=() gone=() parts=()
    for i in "${!P_WANT[@]}"; do
        if cl_updates_tool_there "${P_WANT[i]}" "${P_WANT_ALT[i]}"; then got+=("${P_WANT[i]}"); continue; fi
        still+=("${P_WANT[i]}")
        # not on offer: under its own name or under the other name that was handed to the package tool
        if [[ " ${P_UNKNOWN[*]-} " == *" ${P_WANT[i]} "* ]] || { [ -n "${P_WANT_ALT[i]}" ] && [[ " ${P_UNKNOWN[*]-} " == *" ${P_WANT_ALT[i]} "* ]]; }; then
            gone+=("${P_WANT[i]}")
        fi
    done
    if [ "${#still[@]}" -eq 0 ]; then
        cl_updates_join ${got[@]+"${got[@]}"}
        cl_note OK 'Installed' "On this computer now: $CL_OUT."
        return 0
    fi
    cl_updates_join "${still[@]}"
    text="Not installed: $CL_OUT."
    if [ "${#gone[@]}" -gt 0 ]; then
        if [[ $said == *'Some index files failed to download'* || $said == *'W: Failed to fetch'* ]]; then
            # The list of packages could not be read just now. Then "not found" need not mean "not on offer": the
            # list on this computer may be missing or old (a fresh image in a closed lab network has none), and
            # the reason to give is the one that kept the list from being read.
            nolist=1
            if [ "${#gone[@]}" -eq "${#still[@]}" ]; then text+=' The package tool does not find them in the list of packages on this computer, and that list could not be read again just now.'
            else
                cl_updates_join "${gone[@]}"
                text+=" The package tool does not find $CL_OUT in the list of packages on this computer, and that list could not be read again just now."
            fi
        else
            if [ "${#gone[@]}" -eq "${#still[@]}" ]; then text+=' The package sources of this computer do not offer them.'
            else
                cl_updates_join "${gone[@]}"
                text+=" The package sources of this computer do not offer $CL_OUT."
            fi
            if [ "$CL_ID" = 'ubuntu' ]; then text+=' On Ubuntu such tools come from the part of the sources called universe.'; fi
            text+=' The toolbox does not add package sources.'
        fi
    fi
    parts+=("$text")
    if [ "${#still[@]}" -gt "${#gone[@]}" ] || [ "$nolist" = 1 ]; then
        # the exit code of the package tool itself is in the line the toolbox wrote to its log for it
        CL_OUT=''
        if [ "$rc" -ne 0 ]; then
            cl_updates_last_code "$said" ''
            if [ -n "$CL_OUT" ]; then cl_updates_why "$CL_OUT" "$said" install; fi
        fi
        [ -n "$CL_OUT" ] || CL_OUT='The package tool did not install them. Its lines say why.'
        parts+=("$CL_OUT")
    fi
    if [ "${#got[@]}" -gt 0 ]; then
        cl_updates_join "${got[@]}"
        cl_note WARN 'Not everything was installed' "Installed now: $CL_OUT." "${parts[@]}" "Every line the package tool printed is in the log: $CL_LOG"
    else
        cl_note FAIL 'Not installed' "${parts[@]}" "Every line the package tool printed is in the log: $CL_LOG"
    fi
    return 0
}

cl_updates_size() {
    # cl_updates_size BYTES -> CL_OUT like '406 KB', '1.9 MB', '2.3 GB'
    local bytes=$1
    if [ "$bytes" -ge 1073741824 ]; then cl_human "$bytes"
    elif [ "$bytes" -ge 1048576 ]; then CL_OUT="$((bytes / 1048576)).$(((bytes % 1048576) * 10 / 1048576)) MB"
    elif [ "$bytes" -ge 1024 ]; then CL_OUT="$((bytes / 1024)) KB"
    else CL_OUT="$bytes bytes"; fi
}

cl_updates_plan() {
    # cl_updates_plan PACKAGE... - what would installing them need? From a simulation ("apt-get -s"), which changes
    # nothing, also when the toolbox runs as root. -> CL_OUT like "8 new packages, 1.9 MB to download, about 5.2 MB
    # on the disk"; P_PLAN_NEW: that number of packages; P_PLAN_REMOVE: the packages it would remove (the toolbox
    # then does not install). 1 when the package tool cannot say.
    # Like the frame's cl_pkg_plan (both only simulate the installation), but it also says what would be removed.
    local line name count='' gone=0 down=0 disk=0 sized=0 text
    local -a names=()
    P_PLAN_REMOVE=()
    P_PLAN_NEW=0
    cl_read -t 60 apt-get -s install "$@" || { CL_OUT=''; return 1; }
    while IFS= read -r line; do
        case $line in
            'Inst '*)
                name=${line#Inst }
                name=${name%% *}
                [[ $name =~ ^[a-z0-9][a-z0-9+.:-]*$ ]] && names+=("$name")
                ;;
            'Remv '*)
                name=${line#Remv }
                name=${name%% *}
                [[ $name =~ ^[a-z0-9][a-z0-9+.:-]*$ ]] && P_PLAN_REMOVE+=("$name")
                ;;
            *' newly installed, '*' to remove and '*)
                if [[ $line =~ ([0-9]+)\ newly\ installed,\ ([0-9]+)\ to\ remove ]]; then
                    count=$((10#${BASH_REMATCH[1]}))
                    gone=$((10#${BASH_REMATCH[2]}))
                fi
                ;;
        esac
    done <<<"$CL_OUT"
    [ -n "$count" ] || { CL_OUT=''; return 1; }
    P_PLAN_NEW=$count
    # a removal that is only given as a number counts too
    if [ "$gone" -gt 0 ] && [ "${#P_PLAN_REMOVE[@]}" -eq 0 ]; then P_PLAN_REMOVE=('other packages'); fi
    if [ "$count" -eq 1 ]; then text='1 new package'; else text="$count new packages"; fi
    # how much that is: the size fields of the package records (the download in bytes, on the disk in KiB)
    if [ "${#names[@]}" -gt 0 ] && cl_read apt-cache show --no-all-versions "${names[@]}"; then
        while IFS= read -r line; do
            case $line in
                'Size: '*)
                    name=${line#Size: }
                    if [[ $name =~ ^[0-9]{1,12}$ ]]; then down=$((down + 10#$name)); sized=$((sized + 1)); fi
                    ;;
                'Installed-Size: '*)
                    name=${line#Installed-Size: }
                    if [[ $name =~ ^[0-9]{1,12}$ ]]; then disk=$((disk + 10#$name * 1024)); fi
                    ;;
            esac
        done <<<"$CL_OUT"
        if [ "$sized" -eq "${#names[@]}" ]; then
            cl_updates_size "$down"
            text+=", $CL_OUT to download"
            cl_updates_size "$disk"
            text+=", about $CL_OUT on the disk"
        fi
    fi
    CL_OUT=$text
    return 0
}

cl_updates_tools_done() {
    # cl_updates_tools_done RESULT PACKAGE... - after the installation (RESULT 0: it said all went well): one more
    # try without the packages that the sources of this computer do not offer, then the message.
    local rc=$1 said
    shift
    cl_updates_said
    said=$CL_OUT
    cl_updates_tools_rest "$said" "$@"
    if [ "$rc" -ne 0 ] && [ "${#P_REST[@]}" -gt 0 ]; then
        cl_updates_mark
        cl_pkg_install 'Installing the usual tools that are on offer' --no-remove "${P_REST[@]}"
        rc=$?
        cl_updates_said
        said=$CL_OUT
    fi
    cl_updates_tools_report "$rc" "$said"
    return 0
}

cl_updates_tools() {
    # T: installs the usual tools that are missing.
    local i n rc list='' names='' size question
    local -a pkgs=()
    P_FRESH=1
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    cl_updates_read_tools
    if [ "$P_TOOLS_OK" != 1 ]; then
        cl_note FAIL 'Cannot tell what is installed' 'The toolbox cannot ask this system which packages are installed (the command dpkg-query is missing). Nothing was changed.'
        return 0
    fi
    n=${#P_MISS[@]}
    if [ "$n" -eq 0 ]; then
        cl_note OK 'Nothing to install' "All ${#P_TOOLS[@]} usual tools are on this computer already."
        return 0
    fi
    P_WANT=("${P_MISS[@]}")
    P_WANT_ALT=("${P_MISS_ALT[@]}")
    for i in "${!P_MISS[@]}"; do
        cl_updates_apt_name "${P_MISS[i]}" "${P_MISS_ALT[i]}"
        pkgs+=("$CL_OUT")
        names+="${names:+, }${P_MISS[i]}"
        list+="${list:+$'\n'}${P_MISS[i]} - ${P_MISS_WHAT[i]}"
    done
    cl_busy 'Asking the package tool how much this needs...'
    if cl_updates_plan "${pkgs[@]}"; then
        if [ "$P_PLAN_NEW" -le "$n" ]; then size="In all: $CL_OUT."
        elif [ "$n" -eq 1 ]; then size="With the other packages it needs, that is: $CL_OUT."
        else size="With the other packages they need, that is: $CL_OUT."; fi
    else
        size='The package tool could not say beforehand how much this needs to download.'
    fi
    if [ "${#P_PLAN_REMOVE[@]}" -gt 0 ]; then
        cl_updates_join "${P_PLAN_REMOVE[@]:0:8}"
        cl_note WARN 'Not installed' "To install these tools the package tool would remove other programs from this computer: $CL_OUT." 'The toolbox does not remove programs, so it leaves this to a person. Nothing was changed.'
        return 0
    fi
    # the question stays short: a long list is given by name only (the page says what each one is for)
    if [ "$n" -gt 5 ]; then list="$names"$'\n''(What each one is for is on the page, under The usual tools.)'; fi
    if [ "$n" -eq 1 ]; then question='Install this tool?'; else question="Install these $n tools?"; fi
    cl_confirm "$question" "$list" "$size" 'The list of updates is read again first when it is older than a day; nothing else is changed. Put it back cannot undo this, but the package tool can remove a tool again later.' || return 0

    # --no-remove: the package tool stops instead of removing a program. The look beforehand (cl_updates_plan) is
    # not enough for that promise: it can fail, the list may be read again in between, and a second try installs
    # another set. The frame's check of what got installed skips words that start with "-".
    cl_updates_mark
    cl_pkg_install 'Installing the usual tools' --no-remove "${pkgs[@]}"
    rc=$?
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_note INFO 'Trial run' 'Nothing was installed and nothing was changed.'
        return 0
    fi
    P_FRESH=0
    cl_updates_tools_done "$rc" "${pkgs[@]}"
    return 0
}

cl_updates_restart() {
    # R: restarts the computer. The toolbox ends with it.
    local why
    P_FRESH=1
    cl_need_family debian || { cl_note INFO 'Not on this system yet' "$CL_OUT"; return 0; }
    if [ "$P_REBOOT" = 1 ]; then why='This computer waits for a restart: updates that are installed only take effect after it.'
    else why='Nothing on this computer waits for a restart right now.'; fi
    cl_confirm 'Restart this computer now?' "$why" 'Everybody who is connected is cut off. Unsaved work in programs on this computer is lost. It is back in about a minute.' 'The toolbox ends too. Connect again after about a minute.' || return 0
    cl_log INFO 'restart of the computer asked for (Updates and software, key R)'
    cl_busy 'Restarting the computer...'
    cl_run systemctl reboot
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_note INFO 'Trial run' 'The computer was not restarted.'
        return 0
    fi
    if [ "$CL_RC" -ne 0 ]; then
        cl_clean "${CL_OUT:0:300}"
        cl_note FAIL 'Not restarted' 'The system did not take the order to restart. Nothing was changed.' "${CL_OUT:+It said:  $CL_OUT}" 'Try again in a minute. If it fails again, the command for somebody who knows Linux is:  sudo systemctl reboot'
        return 0
    fi
    # The order is given: leave at once, while the connection is still there to put the screen back as it was. (A
    # message that waits for Enter would keep the toolbox's own screen up until the system ends the toolbox, and a
    # window on another computer could then be left without its normal screen. The question said what comes next.)
    cl_log INFO 'restart of the computer: the system took the order, the toolbox ends'
    cl_leave 0
}

cl_job_updates() {
    P_FRESH=0
    while :; do
        if [ "$P_FRESH" != 1 ]; then
            cl_busy 'Asking the package tool what waits...'
            cl_updates_read
        fi
        P_FRESH=0
        cl_updates_page
        cl_page_show 'U install updates   C read list again   T usual tools   R restart   Esc back' 'UCTR'
        case $CL_KEY in
            U) cl_updates_install ;;
            C) cl_updates_refresh ;;
            T) cl_updates_tools ;;
            R) cl_updates_restart ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 77-bundle.sh - Support bundle: one key collects the state of this computer into ONE file
# (/var/tmp/cyberlab-support-<computer>-<date>-<time>.tar.gz) that can be sent to a colleague
# or to support. G puts a copy into the home folder of the person, D deletes bundles and copies.
#
# Never inside a bundle: passwords and password hashes (/etc/shadow, /etc/gshadow), private
# keys (/etc/ssh/ssh_host_*, ~/.ssh), what is written in the files in /etc/netplan, sudoers
# files, shell histories, environment variables, what is in people's home folders, the
# Machine ID. No collector reads those. As a second line of defence every line that goes into
# a bundle passes cl_bundle_scrub_line, which blanks the value on lines that look like a secret.
#
# The one exception to "every change goes through cl_run": the collectors write their text
# files directly into the work folder (they are the bundle's own files). Making the work
# folder, packing it, the rights of the file, moving it in place and removing the work folder
# go through cl_run. With CL_DRYRUN=1 nothing is collected.
#
# For the tests: CL_BUNDLE_DIR=<folder> makes the job work in that folder instead of /var/tmp.
# (The globals here start with B_ but are never B_H, B_V, B_TL, B_TR, B_BL, B_BR: those are
# the border characters of 20-ui.sh.)
# ======================================================================================

B_DIR="${CL_BUNDLE_DIR:-/var/tmp}"
B_LIMIT=15
B_MAX=307200
B_MARK='[removed by the toolbox]'
# The name may go on behind the word (DB_PASSWORD_1, password"], \"token\" in text that holds quotes with a backslash in
# front), and any number of spaces or tabs may stand before the = or : (settings printed in columns).
B_SECRET_RE='(password|passwd|secret|token|api[_-]?key|private[_-]?key)[]["'"'"'\\a-z0-9_.)}-]{0,64}[[:space:]]*[=:]'
# The same words as an option of a command, with the value as the next word: --password VALUE, -token VALUE.
B_OPTION_RE='(^|[[:space:]"'"'"'=])--?[a-z0-9_.-]{0,40}(password|passwd|secret|token|api[_-]?key|private[_-]?key)[a-z0-9_.-]{0,40}[[:space:]]+[^-[:space:]]'
B_URL_RE='(://[^/:@[:space:]]*):[^/[:space:]]+@'
B_TOPIC=(system.txt hardware.txt network.txt time.txt services.txt packages.txt people.txt ssh.txt errors.txt toolbox.txt README.txt)
B_ABOUT=(
    'which system and version, how long it has been running, what kind of machine it is'
    'processor, memory, the disks and how full they are'
    'adapters, addresses, routes, DNS servers, the ports that listen, the rules of the firewall; of the settings files in /etc/netplan only the names and sizes'
    'clock, time zone, and whether the clock is set over the network'
    'the services that failed and the services that run'
    'the installed programs with their versions, whether a restart is waiting, the last installs'
    'the accounts for people (name, home folder, shell), who may use sudo, who is signed in, the last sign-ins'
    'the settings the SSH service works with'
    'the errors in the system log since the last start, the last messages of the kernel, the state of every service that failed'
    'what this toolbox did here: the end of its log and its list of changes'
    'when and where the bundle was made, this list, and what is never inside'
)
B_NEVER=(
    'passwords and password hashes (/etc/shadow, /etc/gshadow are not read)'
    'private keys (nothing under /etc/ssh/ssh_host_* or in an .ssh folder)'
    'what is written in the files in /etc/netplan (maybe a Wi-Fi password)'
    'the sudoers files (who may do what with sudo)'
    'shell histories (the commands people typed)'
    'environment variables'
    'what is in the home folders of people'
    'the Machine ID (the number that identifies this installation)'
)
B_HOST='computer'
B_ADDR=''
B_ADDRS=''
B_PORT=22
B_HOME=''
B_PERSON_WHY=''
B_FILES=()
B_SIZES=()
B_WHEN=()
B_COPIES=()
B_CSIZES=()
B_CWHEN=()
B_LIST=()
B_LSIZE=()
B_LWHEN=()
B_LEFT=()
B_HIDE=()
B_ASKED=0
B_GONE=0
B_SLOW=0

# ---- the filter (pure: text in, text out) ---------------------------------------------

cl_bundle_scrub_line() {
    # cl_bundle_scrub_line TEXT -> CL_OUT: the line, with the value blanked when the line looks like it holds a
    # secret. Pure: it reads nothing and changes nothing.
    # A line looks like a secret when one of the words password, passwd, secret, token, api key (api_key, api-key,
    # apikey) or private key (any case, also inside a longer name like DB_PASSWORD or aws_secret_access_key) is
    # followed by = or : and a value. Everything after that = or : is replaced; the name stays, so that the reader
    # sees that something stood there. The same when one of those words is an option of a command and the value is
    # the next word (--password VALUE, --enrollment-token VALUE). Also blanked: the password in an address like
    # https://name:password@server.
    # Everything is done byte by byte (LC_ALL=C), so that odd bytes in a line cannot hide the rest of it.
    local LC_ALL=C
    local line=${1:-} lower hit before keep cut=-1 pad='' n=0
    lower=${line,,}
    case $lower in
        *pass* | *secret* | *token* | *key*)
            if [[ $lower =~ $B_SECRET_RE ]]; then
                # The first place in the line where it fits: everything behind it goes. (%% and not #: cutting from
                # the right end finds that place in one pass, also in a line of 300 kB.)
                hit=${BASH_REMATCH[0]}
                before=${lower%%"$hit"*}
                keep=$((${#before} + ${#hit}))
                if [[ ${lower:keep} == *[![:space:]]* ]]; then cut=$keep; pad=' '; fi
            fi
            if [[ $lower == *-* ]] && [[ $lower =~ $B_OPTION_RE ]]; then
                # what fits ends with the first character of the value: everything from that character on goes
                hit=${BASH_REMATCH[0]}
                before=${lower%%"$hit"*}
                keep=$((${#before} + ${#hit} - 1))
                if [ "$cut" -lt 0 ] || [ "$keep" -lt "$cut" ]; then cut=$keep; pad=''; fi
            fi
            if [ "$cut" -ge 0 ]; then line="${line:0:cut}$pad$B_MARK"; fi
            ;;
    esac
    while [ "$n" -lt 10 ] && [[ $line == *://*@* ]] && [[ $line =~ $B_URL_RE ]]; do
        hit=${BASH_REMATCH[0]}
        before=${line%%"$hit"*}
        line="$before${BASH_REMATCH[1]}:$B_MARK@${line:${#before}+${#hit}}"
        n=$((n + 1))
    done
    # more than ten such addresses in one line: from the eleventh on, the rest of the line goes as a whole
    if [ "$n" -ge 10 ] && [[ $line == *://*@* ]] && [[ $line =~ $B_URL_RE ]]; then
        hit=${BASH_REMATCH[0]}
        line="${line%%"$hit"*}${BASH_REMATCH[1]}:$B_MARK"
    fi
    CL_OUT=$line
}

cl_bundle_scrub() {
    # cl_bundle_scrub MAX_BYTES [WORD...] - standard input to standard output, every line through
    # cl_bundle_scrub_line. Besides: each WORD (the Machine ID of this computer) is replaced wherever it stands, a
    # private key that some program printed is left out as a whole, and control characters (they could steer the
    # screen of the person who reads the file) become spaces. Reads at most MAX_BYTES (0 = no limit).
    # -> 0, or 3 when the input was longer and was cut, or 4 when there was no input at all
    local LC_ALL=C
    local max=${1:-0} line word nl seen=0 cut=0 skip=0 keep
    [ $# -gt 0 ] && shift
    while :; do
        if IFS= read -r line; then nl=1; else nl=0; [ -n "$line" ] || break; fi
        seen=$((seen + ${#line} + nl))
        if [ "$max" -gt 0 ] && [ "$seen" -gt "$max" ]; then
            cut=1
            keep=$((${#line} + nl - (seen - max)))
            [ "$keep" -le 0 ] && break
            line=${line:0:keep}
        fi
        if [ "$skip" -gt 0 ]; then
            skip=$((skip - 1))
            case $line in *'-----END'*) skip=0 ;; esac
        else
            case $line in
                *'-----BEGIN'*'PRIVATE KEY'*)
                    printf '%s\n' '[a private key stood here: removed by the toolbox]'
                    case $line in *'-----END'*) ;; *) skip=200 ;; esac
                    ;;
                *)
                    for word in "$@"; do
                        [ -n "$word" ] && line=${line//"$word"/[Machine ID removed by the toolbox]}
                    done
                    line=${line//[$'\001'-$'\010'$'\013'-$'\037'$'\177']/ }
                    cl_bundle_scrub_line "$line"
                    printf '%s\n' "$CL_OUT"
                    ;;
            esac
        fi
        if [ "$cut" = 1 ] || [ "$nl" = 0 ]; then break; fi
    done
    [ "$cut" = 1 ] && return 3
    [ "$seen" -eq 0 ] && return 4
    return 0
}

# ---- checks (pure apart from looking at the path) -------------------------------------

cl_bundle_is_work() {
    # 0 when PATH is a work folder of this job: directly in the bundle folder, named cyberlab-bundle.XXXXXX, a real
    # folder (not a link) that belongs to the account the toolbox runs as, and with nothing in it but what this job
    # puts there (a folder and a packed file, both named cyberlab-support-...). Only such a folder is ever removed:
    # a folder of that name with anything else in it is not ours, whoever put it there.
    local path=${1:-} entry
    [[ $B_DIR == /* ]] || return 1
    [ "${path%/*}" = "$B_DIR" ] || return 1
    [[ ${path##*/} =~ ^cyberlab-bundle\.[A-Za-z0-9]{6}$ ]] || return 1
    [ -d "$path" ] && [ ! -L "$path" ] && [ -O "$path" ] || return 1
    for entry in "$path"/* "$path"/.[!.]* "$path"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        [[ ${entry##*/} =~ ^cyberlab-support-[A-Za-z0-9._-]{1,80}$ ]] || return 1
    done
    return 0
}

cl_bundle_is_bundle() {
    # 0 when PATH is a bundle file as this job makes them: named cyberlab-support-<...>.tar.gz with harmless
    # characters only, and a real file (not a link, not a folder). Only such a file is ever copied or deleted.
    local path=${1:-}
    [[ ${path##*/} =~ ^cyberlab-support-[A-Za-z0-9._-]{1,80}\.tar\.gz$ ]] || return 1
    [ -f "$path" ] && [ ! -L "$path" ]
}

cl_bundle_shown() {
    # cl_bundle_shown COMMAND ARGS... -> CL_OUT: the command line the way a person would type it
    local out='' word q="'" r="'\\''"
    for word in "$@"; do
        if [[ $word =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then out+="$word "; else out+="'${word//$q/$r}' "; fi
    done
    CL_OUT=${out% }
}

# ---- reading (changes nothing) --------------------------------------------------------

cl_bundle_list() {
    # cl_bundle_list FOLDER [mine] -> B_LIST (paths), B_LSIZE (bytes), B_LWHEN ("2026-12-28 03:15"), newest first:
    # the bundle files directly in FOLDER. With "mine" only the ones that belong to the account the toolbox runs
    # as (in /var/tmp anybody can put a file, and a file of somebody else is not a bundle of the toolbox).
    # A file whose size and date cannot be read is listed all the same, with "?" and "unknown".
    local dir=${1:-} mine=${2:-} path size when line
    B_LIST=(); B_LSIZE=(); B_LWHEN=()
    [ -n "$dir" ] && [ -d "$dir" ] || return 0
    while IFS=$'\t' read -r when size path; do
        [ -n "$path" ] || continue
        if [ "$size" = '?' ]; then when='unknown'; else printf -v when '%(%Y-%m-%d %H:%M)T' "$when"; fi
        B_LIST+=("$path"); B_LSIZE+=("$size"); B_LWHEN+=("$when")
    done < <(
        for path in "$dir"/cyberlab-support-*.tar.gz; do
            cl_bundle_is_bundle "$path" || continue
            if [ -n "$mine" ] && [ ! -O "$path" ]; then continue; fi
            line=$(LC_ALL=C stat -c '%Y %s' -- "$path" 2>/dev/null) || line=''
            [[ $line =~ ^[0-9]{1,12}\ [0-9]{1,18}$ ]] || line='0 ?'
            printf '%s\t%s\t%s\n' "${line%% *}" "${line##* }" "$path"
        done | LC_ALL=C sort -t "$(printf '\t')" -k1,1nr -k3,3r | head -n 200
    )
    return 0
}

cl_bundle_size() {
    # cl_bundle_size BYTES -> CL_OUT: the size the way a person reads it ("410 KB"), or "?" when it is not known
    if [[ ${1:-} =~ ^[0-9]+$ ]]; then cl_human "$1"; else CL_OUT='?'; fi
}

cl_bundle_person() {
    # Who is a copy for? -> CL_PERSON, B_HOME (the home folder) and
    # B_PERSON_WHY: '' when a copy can be made for that account, otherwise root | unknown | nohome.
    local name pw uid gid gecos home shell
    cl_person
    B_HOME=''; B_PERSON_WHY=''
    if [ "$CL_PERSON" = 'root' ]; then B_PERSON_WHY='root'; return 0; fi
    name=''; uid=''; gid=''; home=''
    IFS=: read -r name pw uid gid gecos home shell < <(LC_ALL=C timeout 5 getent passwd "$CL_PERSON" 2>/dev/null </dev/null)
    if [ -z "$name" ] || ! [[ $uid =~ ^[0-9]+$ ]]; then B_PERSON_WHY='unknown'; return 0; fi
    if [ "$uid" -eq 0 ]; then B_PERSON_WHY='root'; return 0; fi
    home=${home%/}
    if [[ $home != /* ]] || [ ! -d "$home" ] || [ "$(LC_ALL=C stat -c '%u' -- "$home" 2>/dev/null)" != "$uid" ]; then B_PERSON_WHY='nohome'; return 0; fi
    B_HOME=$home
    return 0
}

cl_bundle_host() {
    # -> B_HOST: the name of this computer the way it goes into a file name (the short name; letters, digits, hyphens)
    local LC_ALL=C
    local name
    name=$(LC_ALL=C hostname 2>/dev/null) || name=''
    name=${name%%.*}
    name=${name//[!A-Za-z0-9-]/-}
    name=${name:0:32}
    [ -n "$name" ] || name='computer'
    B_HOST=$name
}

cl_bundle_port_from() {
    # cl_bundle_port_from TEXT -> CL_OUT: the first port in the settings the SSH service prints (lines "port 22"),
    # or 22 when there is none. Pure.
    local key value rest
    CL_OUT=22
    while read -r key value rest; do
        if [ "$key" = 'port' ] && cl_is_port "$value"; then CL_OUT=$((10#$value)); return 0; fi
    done <<<"${1:-}"
    return 0
}

cl_bundle_read() {
    # Reads what the page shows: the person, the addresses, the bundles and the copies. Changes nothing.
    local idx dev fam addr rest path sshd
    [[ $B_DIR == /* ]] || B_DIR='/var/tmp'
    [ "$B_DIR" = '/' ] || B_DIR=${B_DIR%/}
    cl_bundle_person
    cl_bundle_host
    B_ADDR=''; B_ADDRS=''
    while read -r idx dev fam addr rest; do
        [ "$fam" = 'inet' ] || continue
        addr=${addr%/*}
        cl_is_ipv4 "$addr" || continue
        [ -z "$B_ADDR" ] && B_ADDR=$addr
        B_ADDRS+="${B_ADDRS:+, }$addr"
    done < <(LC_ALL=C timeout 5 ip -o -4 addr show scope global 2>/dev/null </dev/null)
    # the SSH port, so that the line for the Windows PC is right where SSH does not use 22 (only root can ask)
    B_PORT=22
    if [ "$(id -u 2>/dev/null)" = '0' ]; then
        sshd=$(command -v sshd 2>/dev/null) || sshd=''
        if [ -z "$sshd" ] && [ -x /usr/sbin/sshd ]; then sshd=/usr/sbin/sshd; fi
        if [ -n "$sshd" ]; then
            cl_bundle_port_from "$(LC_ALL=C timeout 5 "$sshd" -T 2>/dev/null </dev/null)"
            B_PORT=$CL_OUT
        fi
    fi
    cl_bundle_list "$B_DIR" mine
    B_FILES=(${B_LIST[@]+"${B_LIST[@]}"}); B_SIZES=(${B_LSIZE[@]+"${B_LSIZE[@]}"}); B_WHEN=(${B_LWHEN[@]+"${B_LWHEN[@]}"})
    cl_bundle_list "$B_HOME"
    B_COPIES=(${B_LIST[@]+"${B_LIST[@]}"}); B_CSIZES=(${B_LSIZE[@]+"${B_LSIZE[@]}"}); B_CWHEN=(${B_LWHEN[@]+"${B_LWHEN[@]}"})
    # work folders that a try left behind when it was cut off (the connection ended, the computer was switched off)
    B_LEFT=()
    for path in "$B_DIR"/cyberlab-bundle.*; do
        if cl_bundle_is_work "$path"; then B_LEFT+=("$path"); fi
    done
    return 0
}

cl_bundle_scp() {
    # cl_bundle_scp NAME -> CL_OUT: the line that fetches the copy NAME from the home folder, typed on a Windows PC
    local opt=''
    [ "$B_PORT" != 22 ] && opt=" -P $B_PORT"
    CL_OUT="scp$opt $CL_PERSON@${B_ADDR:-ADDRESS}:$B_HOME/$1 ."
}

cl_bundle_row() {
    # cl_bundle_row NAME BYTES WHEN - one line of the table of files (a long name gets a line of its own)
    local row size
    cl_bundle_size "$2"
    size=$CL_OUT
    if [ "${#1}" -le 45 ]; then
        printf -v row '%-45s %9s  %s' "$1" "$size" "$3"
        cl_row "$row"
    else
        cl_line '' "$1"
        printf -v row '%-45s %9s  %s' '' "$size" "$3"
        cl_row "$row"
    fi
}

cl_bundle_page() {
    # Builds the page from what cl_bundle_read found.
    local n=${#B_FILES[@]} i row text name scp made=''
    cl_page_begin 'Support bundle'
    if [ ! -d "$B_DIR" ]; then cl_line WARN "This computer has no folder $B_DIR, so the toolbox cannot make a bundle here."
    elif [ "$n" -eq 0 ]; then cl_line INFO 'No support bundle has been made on this computer yet. M makes one.'
    else
        if [ "${B_WHEN[0]}" != 'unknown' ]; then made=", made ${B_WHEN[0]}"; fi
        if [ "$n" -eq 1 ]; then cl_line OK "One support bundle is on this computer$made. G gives you a copy that your Windows PC can fetch."
        else cl_line OK "$n support bundles are on this computer${made/, made/, the newest made}. G gives you a copy that your Windows PC can fetch."; fi
    fi

    cl_head 'What a support bundle is'
    cl_line '' 'One file with the state of this computer as text: which system it is, its disks and memory, its network settings, its services and the last errors. You send that one file to a colleague or to support, and they see what is going on here without signing in.'
    cl_line '' 'Making a bundle only reads. Nothing on this computer is changed, apart from the new file.'

    cl_head 'What goes in (one text file for each)'
    for i in "${!B_TOPIC[@]}"; do cl_kv "${B_TOPIC[i]}" "${B_ABOUT[i]}"; done

    cl_head 'What never goes in'
    for text in "${B_NEVER[@]}"; do cl_line '' "- $text"; done
    cl_line '' "A second check on top of that: every line that is collected goes through a filter. Where one of the words password, passwd, secret, token, api key or private key is followed by = or : and a value, the value is replaced by $B_MARK."
    cl_line '' 'What does go in are names: of this computer, of its accounts and programs, and its network addresses. And the toolbox cannot know a secret that some program wrote into an error message. If a bundle leaves your company, look through its files first.'

    cl_head 'Where the file is written'
    cl_kv 'Folder' "$B_DIR"
    cl_kv 'Name' "cyberlab-support-$B_HOST-<date>-<time>.tar.gz"
    cl_kv 'Who can read it' 'root only'
    cl_kv 'What it is' 'a packed folder. On Windows, 7-Zip opens it, or in PowerShell: tar -xf and the name of the file'

    cl_head "Bundles on this computer ($B_DIR)"
    if [ "$n" -eq 0 ]; then cl_line '' 'None.'
    else
        printf -v row '%-45s %9s  %s' 'File' 'Size' 'Made'
        cl_row "$row"
        for i in "${!B_FILES[@]}"; do cl_bundle_row "${B_FILES[i]##*/}" "${B_SIZES[i]}" "${B_WHEN[i]}"; done
    fi
    for text in ${B_LEFT[@]+"${B_LEFT[@]}"}; do
        cl_line INFO "A work folder of an earlier try that was cut off is still there: $text. The next M removes it first."
    done

    case $B_PERSON_WHY in
        '')
            cl_head "Copies in your home folder ($B_HOME)"
            if [ "${#B_COPIES[@]}" -eq 0 ]; then cl_line '' 'None. G makes one.'
            else
                printf -v row '%-45s %9s  %s' 'File' 'Size' 'Copied'
                cl_row "$row"
                for i in "${!B_COPIES[@]}"; do cl_bundle_row "${B_COPIES[i]##*/}" "${B_CSIZES[i]}" "${B_CWHEN[i]}"; done
            fi
            cl_head 'How to get a bundle onto your Windows PC'
            cl_line '' "1. On this computer: G. The bundles in $B_DIR can be read by root only, so your account ($CL_PERSON) cannot fetch them. G puts a copy into your home folder that belongs to you."
            if [ "${#B_COPIES[@]}" -gt 0 ]; then name=${B_COPIES[0]##*/}
            elif [ "$n" -gt 0 ]; then name=${B_FILES[0]##*/}
            else name='NAME-OF-THE-FILE'; fi
            cl_bundle_scp "$name"
            scp=$CL_OUT
            if [ -z "$B_ADDR" ]; then
                cl_line WARN 'This computer has no network address right now, so nothing can be fetched from it over the network. See Network in the main menu.'
            else
                cl_line '' '2. On the Windows PC: open PowerShell or the Command Prompt and type this as ONE line. The dot at the end belongs to it and means: put the file into the folder I am in.'
                cl_line '' "$scp"
                cl_line '' 'If the window breaks that line: it is the word scp, a space, then everything up to the end of the file name without any space, a space, and the dot.'
                if [ "${#B_COPIES[@]}" -eq 0 ] && [ "$n" -gt 0 ]; then cl_line '' '(That is the line for the newest bundle, once G has made its copy.)'
                elif [ "$n" -eq 0 ] && [ "${#B_COPIES[@]}" -eq 0 ]; then cl_line '' '(M and then G show the line with the real name of the file.)'; fi
                cl_line '' "It signs in to this computer as $CL_PERSON, the way SSH does: it asks for the password of that account, or uses your key. If it is refused or nothing answers, see Remote sign-in (SSH) in the main menu."
                text=''
                [ "$B_PORT" != 22 ] && text=" (port $B_PORT, not the usual 22)"
                cl_line '' "Or with WinSCP: connect to $B_ADDR$text with the account $CL_PERSON. The file is in the folder that opens first (your home folder)."
                if [[ $B_ADDRS == *,* ]]; then cl_line INFO "This computer has more than one address ($B_ADDRS). If the first one does not answer from your PC, take the one that is in the same network as your PC."; fi
            fi
            ;;
        root)
            cl_head 'How to get a bundle onto your Windows PC'
            cl_line INFO "You started the toolbox as root itself, so there is no account of your own that a copy could go to. The bundles are in $B_DIR, readable by root."
            cl_line '' 'To get a copy you can fetch: sign in with your own account, start the toolbox with sudo and press G here.'
            ;;
        *)
            cl_head 'How to get a bundle onto your Windows PC'
            cl_line INFO "Your account ($CL_PERSON) has no home folder of its own on this computer, so G has no place for a copy. The bundles are in $B_DIR, readable by root."
            ;;
    esac
}

# ---- the collectors: they only read, and write their text into the bundle's own files ----------

cl_bundle_out() {
    # cl_bundle_out TEXT - one line of the toolbox's own (a command line, a note) to standard output, through the
    # filter like every other line of a bundle
    local line=$1 word
    for word in ${B_HIDE[@]+"${B_HIDE[@]}"}; do
        [ -n "$word" ] && line=${line//"$word"/[Machine ID removed by the toolbox]}
    done
    cl_bundle_scrub_line "$line"
    printf '%s\n' "$CL_OUT"
}

cl_bundle_say() {
    # cl_bundle_say FILE WHAT TEXT - a collector that has nothing to show: the line "$ WHAT" and one line that says why
    { cl_bundle_out "\$ $2"; cl_bundle_out "($3)"; printf '\n'; } 2>/dev/null >>"$1"
    return 0
}

cl_bundle_cmd() {
    # cl_bundle_cmd FILE [-p FUNCTION] [-n NOTE] COMMAND ARGS... - one collector. Appends to FILE: the command line,
    # then what the command prints (its error messages too). The command gets B_LIMIT seconds and no input; what it
    # prints is cut after B_MAX bytes and goes through cl_bundle_scrub. FUNCTION (standard input to standard output)
    # leaves fields or lines out before that. A command that is missing, ends with an error or does not answer in
    # time leaves one line that says so. Never fails: the bundle is made anyway.
    # (timeout -k: a command that does not end when it is asked to after B_LIMIT seconds is ended by force 5 seconds
    # later, which shows as exit code 137.)
    # The command does not get the two connections to the terminal that the toolbox keeps open (3 and 4): it has no
    # business there, and the disk tools vgs, lvs and pvs print a warning into the bundle for each one they find
    # (LVM_SUPPRESS_FD_WARNINGS switches that warning off as well).
    local file=$1 post='' note='' rc=0 end=0 began=$SECONDS
    local -a st=()
    shift
    while :; do
        case ${1:-} in
            -p) post=$2; shift 2 ;;
            -n) note=$2; shift 2 ;;
            *) break ;;
        esac
    done
    [ $# -gt 0 ] || return 0
    cl_bundle_shown "$@"
    B_ASKED=$((B_ASKED + 1))
    {
        cl_bundle_out "\$ $CL_OUT${note:+   ($note)}"
        if ! cl_have "$1"; then
            B_GONE=$((B_GONE + 1))
            cl_bundle_out "(not collected: this computer has no command \"${1##*/}\")"
        else
            if [ -n "$post" ]; then
                LC_ALL=C LVM_SUPPRESS_FD_WARNINGS=1 timeout -k 5 "$B_LIMIT" "$@" 2>&1 </dev/null 3<&- 4>&- | "$post" | head -c "$((B_MAX + 1))" | cl_bundle_scrub "$B_MAX" ${B_HIDE[@]+"${B_HIDE[@]}"}
                st=("${PIPESTATUS[@]}")
                rc=${st[0]:-0}; end=${st[3]:-0}
            else
                LC_ALL=C LVM_SUPPRESS_FD_WARNINGS=1 timeout -k 5 "$B_LIMIT" "$@" 2>&1 </dev/null 3<&- 4>&- | head -c "$((B_MAX + 1))" | cl_bundle_scrub "$B_MAX" ${B_HIDE[@]+"${B_HIDE[@]}"}
                st=("${PIPESTATUS[@]}")
                rc=${st[0]:-0}; end=${st[2]:-0}
            fi
            if [ "$end" -eq 3 ]; then cl_bundle_out "(cut here: the command printed more than $((B_MAX / 1024)) kB)"
            elif [ "$rc" -eq 124 ] || { [ "$rc" -eq 137 ] && [ $((SECONDS - began)) -ge "$B_LIMIT" ]; }; then
                B_SLOW=$((B_SLOW + 1))
                cl_bundle_out "(stopped: the command did not finish within $B_LIMIT seconds)"
            elif [ "$rc" -ne 0 ]; then cl_bundle_out "(the command ended with exit code $rc)"
            elif [ "$end" -eq 4 ]; then cl_bundle_out '(the command printed nothing)'; fi
        fi
        printf '\n'
    } 2>/dev/null >>"$file"
    return 0
}

cl_bundle_file() {
    # cl_bundle_file FILE PATH [LINES] [FUNCTION NOTE] - a collector for a text file: all of it (cat), or its last
    # LINES lines (tail). FUNCTION and NOTE as in cl_bundle_cmd. Only ever called with the handful of files named in
    # this module; never with a file of the "never inside" list.
    local file=$1 path=$2 lines=${3:-} post=${4:-} note=${5:-}
    local -a opts=()
    case $path in /*) ;; *) path="./$path" ;; esac
    if [ ! -e "$path" ]; then cl_bundle_say "$file" "cat $path" "not collected: there is no file $path on this computer"; return 0; fi
    if [ ! -f "$path" ] || [ ! -r "$path" ]; then cl_bundle_say "$file" "cat $path" "not collected: $path cannot be read as a file"; return 0; fi
    if [ -n "$post" ]; then opts=(-p "$post" -n "$note"); fi
    if [ -n "$lines" ]; then cl_bundle_cmd "$file" ${opts[@]+"${opts[@]}"} tail -n "$lines" "$path"
    else cl_bundle_cmd "$file" ${opts[@]+"${opts[@]}"} cat "$path"; fi
    return 0
}

cl_bundle_apt_lines() {
    # Standard input: the history of the package tool. Standard output: the same with one package on a line. The log
    # puts hundreds of packages on one line; like this it can be read, and when the filter blanks a line because a
    # package is called "passwd" (it reads passwd:amd64 as a name and a value), only that one package goes.
    local line sep='), ' new=$')\n    '
    while IFS= read -r line || [ -n "$line" ]; do
        case $line in
            Install:* | Upgrade:* | Remove:* | Purge:* | Reinstall:* | Downgrade:*) printf '%s\n' "${line//"$sep"/$new}" ;;
            *) printf '%s\n' "$line" ;;
        esac
    done
    return 0
}

cl_bundle_no_env() {
    # Standard input to standard output (the settings of the SSH service), with what stands behind "setenv" taken
    # out: those are environment variables, and they never go into a bundle.
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ ${line,,} =~ ^[[:space:]]*setenv[[:space:]] ]]; then printf '%s\n' "setenv $B_MARK"; else printf '%s\n' "$line"; fi
    done
    return 0
}

cl_bundle_no_ids() {
    # Standard input to standard output without the lines "Machine ID" and "Boot ID" (of hostnamectl).
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        [[ ${line,,} =~ ^[[:space:]]*(machine|boot)[[:space:]]+id[[:space:]]*: ]] && continue
        printf '%s\n' "$line"
    done
    return 0
}

cl_bundle_people() {
    # Standard input: the lines of "getent passwd". Standard output: the accounts for people (root, and the user
    # numbers from 1000 on) as name, user number, home folder and shell. The password field and the full name are
    # never copied, and a line that cannot be read as an account is left out as a whole.
    local name pw uid gid gecos home shell n=0
    printf '%-24s %10s  %-30s %s\n' 'NAME' 'NUMBER' 'HOME FOLDER' 'SHELL'
    while IFS=: read -r name pw uid gid gecos home shell; do
        [[ $uid =~ ^[0-9]{1,10}$ ]] || continue
        uid=$((10#$uid))
        if [ "$uid" -eq 0 ] || { [ "$uid" -ge 1000 ] && [ "$uid" -ne 65534 ] && [ "$uid" -ne 65535 ]; }; then
            n=$((n + 1))
            if [ "$n" -gt 500 ]; then printf '%s\n' '(more than 500 accounts: the rest is left out)'; break; fi
            printf '%-24s %10s  %-30s %s\n' "$name" "$uid" "$home" "$shell"
        fi
    done
    [ "$n" -eq 0 ] && printf '%s\n' '(no account for a person was found)'
    return 0
}

cl_bundle_members() {
    # Standard input: lines of "getent group". Standard output: the group and its members (the password field of the
    # group is never copied).
    local name pw gid members
    while IFS=: read -r name pw gid members; do
        [[ $gid =~ ^[0-9]+$ ]] || continue
        printf '%-10s %s\n' "$name" "${members:-(nobody is listed)}"
    done
    return 0
}

cl_bundle_get_system() {
    local f=$1
    cl_bundle_file "$f" /etc/os-release
    cl_bundle_cmd "$f" uname -a
    cl_bundle_cmd "$f" uptime
    cl_bundle_cmd "$f" -p cl_bundle_no_ids -n 'without the lines Machine ID and Boot ID' hostnamectl
    cl_bundle_cmd "$f" -n 'which kind of virtual machine this is; "none" with exit code 1 means: not a virtual machine' systemd-detect-virt
    cl_bundle_cmd "$f" who -b
}

cl_bundle_get_hardware() {
    local f=$1
    cl_bundle_cmd "$f" lscpu
    cl_bundle_cmd "$f" free -h
    cl_bundle_cmd "$f" lsblk
    cl_bundle_cmd "$f" df -hT
    cl_bundle_cmd "$f" vgs
    cl_bundle_cmd "$f" lvs
    cl_bundle_cmd "$f" pvs
}

cl_bundle_get_network() {
    local f=$1
    cl_bundle_cmd "$f" ip -br link
    cl_bundle_cmd "$f" ip addr
    cl_bundle_cmd "$f" ip route
    cl_bundle_cmd "$f" ip -6 route
    cl_bundle_cmd "$f" resolvectl status
    cl_bundle_file "$f" /etc/hosts
    cl_bundle_cmd "$f" networkctl list
    cl_bundle_cmd "$f" ss -ltnup
    cl_bundle_cmd "$f" ufw status verbose
    # of the network settings files only the names and sizes: what is written in them is never read
    if [ -d /etc/netplan ]; then cl_bundle_cmd "$f" -n 'names and sizes only: what is written in these files is never collected' ls -la /etc/netplan
    else cl_bundle_say "$f" 'ls -la /etc/netplan' 'not collected: there is no folder /etc/netplan on this computer'; fi
}

cl_bundle_get_time() {
    local f=$1
    cl_bundle_cmd "$f" timedatectl
    cl_bundle_cmd "$f" timedatectl timesync-status
}

cl_bundle_get_services() {
    local f=$1
    cl_bundle_cmd "$f" systemctl --failed --no-pager
    cl_bundle_cmd "$f" systemctl list-units --type=service --state=running --no-pager
}

cl_bundle_get_packages() {
    local f=$1 path found=0
    cl_bundle_cmd "$f" dpkg-query -W -f '${Package} ${Version}\n'
    for path in /var/run/reboot-required*; do
        [ -f "$path" ] || continue
        found=1
        cl_bundle_file "$f" "$path"
    done
    [ "$found" = 0 ] && cl_bundle_say "$f" 'cat /var/run/reboot-required*' 'there is no such file: the system does not ask for a restart'
    cl_bundle_file "$f" /var/log/apt/history.log 150 cl_bundle_apt_lines 'one package on a line'
}

cl_bundle_get_people() {
    local f=$1 group
    local -a groups=()
    cl_bundle_cmd "$f" -p cl_bundle_people -n 'the accounts for people: name, user number, home folder and shell; the password field is left out' getent passwd
    # (with a time limit like every other command here: Ctrl+C is switched off while the collectors run, so a look-up
    # that waits for a directory server that does not answer must not hold everything up)
    for group in sudo admin wheel; do
        if LC_ALL=C timeout 5 getent group "$group" >/dev/null 2>&1 </dev/null; then groups+=("$group"); fi
    done
    if [ "${#groups[@]}" -gt 0 ]; then cl_bundle_cmd "$f" -p cl_bundle_members -n 'who may use sudo: group and members only' getent group "${groups[@]}"
    else cl_bundle_say "$f" 'getent group sudo admin wheel' 'this computer has none of these groups'; fi
    cl_bundle_cmd "$f" who
    cl_bundle_cmd "$f" last -n 30
    cl_bundle_cmd "$f" lastlog -u root
    cl_bundle_cmd "$f" lastlog -u 1000-
}

cl_bundle_get_ssh() {
    local f=$1 sshd
    sshd=$(command -v sshd 2>/dev/null) || sshd=''
    if [ -z "$sshd" ] && [ -x /usr/sbin/sshd ]; then sshd=/usr/sbin/sshd; fi
    if [ -z "$sshd" ]; then cl_bundle_say "$f" 'sshd -T' 'not collected: the SSH service is not installed on this computer'
    elif [ "$(id -u 2>/dev/null)" != '0' ]; then cl_bundle_say "$f" 'sshd -T' 'not collected: only root can ask the SSH service for its settings'
    else cl_bundle_cmd "$f" -p cl_bundle_no_env -n 'the settings the SSH service works with; they hold no passwords and no keys' "$sshd" -T; fi
    if [ -d /etc/ssh/sshd_config.d ]; then cl_bundle_cmd "$f" ls -la /etc/ssh/sshd_config.d
    else cl_bundle_say "$f" 'ls -la /etc/ssh/sshd_config.d' 'not collected: there is no folder /etc/ssh/sshd_config.d on this computer'; fi
}

cl_bundle_get_errors() {
    local f=$1 unit rest n=0 re='^[A-Za-z0-9:_.@\\-]+\.[a-z]+$'
    local -a units=()
    cl_bundle_cmd "$f" journalctl -p 3 -b --no-pager -n 400
    cl_bundle_cmd "$f" journalctl -k -b --no-pager -n 200
    if ! cl_have systemctl; then cl_bundle_say "$f" 'systemctl status of every unit that failed' 'not collected: this computer has no command "systemctl"'; return 0; fi
    while read -r unit rest; do
        # without --plain some versions put a mark in front of the name
        [[ $unit == *.* ]] || unit=${rest%% *}
        [[ $unit =~ $re ]] || continue
        units+=("$unit")
        [ "${#units[@]}" -ge 20 ] && break
    done < <(LC_ALL=C timeout -k 5 "$B_LIMIT" systemctl --failed --no-legend --plain --no-pager 2>/dev/null </dev/null)
    if [ "${#units[@]}" -eq 0 ]; then cl_bundle_say "$f" 'systemctl status of every unit that failed' 'no unit has failed'; return 0; fi
    # "--": a unit may be called "-.mount". And systemctl status ends with exit code 3 for every unit that does not
    # run, so that code is no error here.
    for unit in "${units[@]}"; do
        cl_bundle_cmd "$f" -n 'exit code 3 is normal here: it only says that the unit does not run' systemctl status --no-pager --full --lines=20 -- "$unit"
    done
}

cl_bundle_undo_lines() {
    # Standard input: the folders of the records of what the toolbox changed (one path on a line). Standard output:
    # of every record its name, its state and the first line of its what.txt. The saved copies themselves (files/)
    # are never read: they can be settings files with secrets.
    local dir what state n=0
    while IFS= read -r dir; do
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        what=''
        if [ -f "$dir/what.txt" ] && [ -r "$dir/what.txt" ]; then IFS= read -r what <"$dir/what.txt" || true; fi
        if [ -f "$dir/put-back" ]; then state='put back'
        elif [ -f "$dir/done" ]; then state='can be put back'
        else state='never finished'; fi
        n=$((n + 1))
        if [ "$n" -gt 300 ]; then printf '%s\n' '(more than 300 records: the rest is left out)'; break; fi
        printf '%s  [%s]  %s\n' "${dir##*/}" "$state" "$what"
    done < <(LC_ALL=C sort)
    [ "$n" -eq 0 ] && printf '%s\n' '(no record: the toolbox has not changed a file on this computer yet)'
    return 0
}

cl_bundle_get_toolbox() {
    # The end of the toolbox's own log, and its list of changes (see cl_bundle_undo_lines).
    local f=$1 dir="$CL_STATE_DIR/undo"
    cl_bundle_file "$f" "$CL_LOG" 500
    if [ -d "$dir" ]; then
        cl_bundle_cmd "$f" -p cl_bundle_undo_lines -n 'the records of what the toolbox changed: name, state, the first line of what.txt' find "$dir" -mindepth 1 -maxdepth 1 -type d
    else
        cl_bundle_say "$f" "find $dir -mindepth 1 -maxdepth 1 -type d" 'there is no such folder: the toolbox has not changed a file on this computer yet'
    fi
}

cl_bundle_readme() {
    # cl_bundle_readme FOLDER - README.txt: when the bundle was made, by which version, on which computer, the files
    # in it, and what is never inside.
    local dir=$1 when i name size text
    printf -v when '%(%Y-%m-%d %H:%M:%S %Z)T' -1
    {
        printf '%s\n' 'CyberLAB support bundle' '=======================' ''
        printf 'Made:      %s\n' "$when"
        printf 'Made by:   %s v%s (%s), started by the account %s\n' "$CL_NAME" "$CL_VERSION" "$CL_DATE" "${CL_PERSON:-unknown}"
        printf 'Computer:  %s (%s)\n' "$(LC_ALL=C hostname 2>/dev/null)" "$CL_PRETTY"
        printf '%s\n' '' 'WHAT THIS IS' \
            'The state of that computer as text files, collected in one go, so that a colleague or support can see' \
            'what is going on there without signing in. Collecting only read: nothing on the computer was changed.' \
            '' 'HOW TO READ THE FILES' \
            'A line that starts with "$ " is the command that was run; under it is what the command printed.' \
            'A line in round brackets is a note of the toolbox, for example that a command is not installed.' \
            '' 'THE FILES'
        for i in "${!B_TOPIC[@]}"; do
            name=${B_TOPIC[i]}
            size=''
            if [ -f "$dir/$name" ]; then size=$(LC_ALL=C stat -c '%s' -- "$dir/$name" 2>/dev/null) || size=''; fi
            if [ "$name" = 'README.txt' ]; then printf '  %-13s (this file)\n' "$name"
            elif [ -n "$size" ]; then printf '  %-13s %s bytes\n' "$name" "$size"
            else printf '  %-13s (missing: it could not be written)\n' "$name"; fi
            cl_wrap 92 "${B_ABOUT[i]}"
            printf '      %s\n' "${CL_WRAPPED[@]}"
        done
        printf '%s\n' '' 'HOW IT WAS COLLECTED'
        printf '%s commands were run. Each had %s seconds and was cut after %s kB of text.\n' "$B_ASKED" "$B_LIMIT" "$((B_MAX / 1024))"
        printf 'Not installed on that computer: %s of them. No answer in time: %s. The files say which.\n' "$B_GONE" "$B_SLOW"
        printf '%s\n' '' 'NEVER INSIDE A BUNDLE'
        for text in "${B_NEVER[@]}"; do printf '  - %s\n' "$text"; done
        printf '%s\n' '' \
            'A second check on top of that: every line went through a filter. Where a word like password, passwd,' \
            'secret, token, api key or private key is followed by = or : and a value, the value was replaced by' \
            "$B_MARK. The same was done with the value behind an option of a command that" \
            'has one of those words in its name, with the password in an address of the kind' \
            'name:password@server, with a private key that a program printed, and with the Machine ID wherever it' \
            'stood. The filter is careful rather than clever, so it can also blank a harmless line.' \
            '' 'WHAT IS INSIDE ALL THE SAME' \
            'Names: of the computer, of its accounts and programs, and its network addresses. And the toolbox cannot' \
            'know a secret that some program wrote into an error message. If the bundle leaves your company, look' \
            'through its files first.'
    } 2>/dev/null | cl_bundle_scrub 0 ${B_HIDE[@]+"${B_HIDE[@]}"} 2>/dev/null >"$dir/README.txt"
    return 0
}

cl_bundle_collect() {
    # cl_bundle_collect FOLDER - writes the text files of a bundle into FOLDER (it must exist and be empty). It only
    # READS the system: the one thing it writes are those files. Nothing in here goes through cl_run - whether it is
    # called at all (never in a trial run) is decided by cl_bundle_make.
    local dir=$1 id='' i=0 name
    B_ASKED=0; B_GONE=0; B_SLOW=0
    # the Machine ID is read only to take it OUT of whatever a command prints
    B_HIDE=()
    if [ -r /etc/machine-id ]; then IFS= read -r id </etc/machine-id || true; fi
    if [[ $id =~ ^[0-9a-f]{32}$ ]]; then B_HIDE=("$id" "${id:0:8}-${id:8:4}-${id:12:4}-${id:16:4}-${id:20:12}"); fi
    for name in system hardware network time services packages people ssh errors toolbox; do
        i=$((i + 1))
        cl_busy "Collecting, part $i of 10 ($name). A command that does not answer is given up after $B_LIMIT seconds."
        "cl_bundle_get_$name" "$dir/$name.txt"
    done
    cl_bundle_readme "$dir"
    B_HIDE=()
    return 0
}

# ---- the keys --------------------------------------------------------------------------

cl_bundle_drop_work() {
    # cl_bundle_drop_work PATH - removes a work folder of this job with everything in it, after checking that it IS
    # one (cl_bundle_is_work). In a trial run the folder that was never made is only named in the log.
    local path=$1
    if [ "$CL_DRYRUN" = 1 ] && [ ! -e "$path" ] && [ ! -L "$path" ]; then cl_run rm -rf -- "$path"; return 0; fi
    if ! cl_bundle_is_work "$path"; then cl_log WARN "not removed, it is not a work folder of the bundle job: $path"; return 1; fi
    cl_run rm -rf -- "$path"
}

cl_bundle_stop() {
    # cl_bundle_stop WORK TEXT [DETAIL] - a step of "make a bundle" failed. Removes the work folder (WORK; '' when
    # there is none yet), LOOKS whether it is gone, and tells the person what happened and what to do. DETAIL is what
    # the failed command printed; it comes last, so that a long one cannot push the rest out of the box.
    local work=$1 text=$2 detail=${3:-} left='' nl=$'\n'
    if [ -n "$work" ]; then
        cl_bundle_drop_work "$work"
        if [ -e "$work" ] || [ -L "$work" ]; then left=" The work folder $work could not be removed: only root can open it, and the next M removes it first."
        else left=' The work folder was removed again.'; fi
    fi
    cl_note FAIL 'No bundle was made' "$text$left Nothing else on this computer was changed." \
        "What to do: try M again. If it fails the same way, look whether the disk that holds $B_DIR is full (System overview in the main menu)." \
        "${detail:+What the system said:$nl$detail}"
    return 0
}

cl_bundle_make() {
    # "Make a bundle": collect into a work folder that only root can open, pack it, put the file in place, remove
    # the work folder.
    local stamp name work final packed path text free n=0
    if [ ! -d "$B_DIR" ]; then cl_note INFO 'Not possible here' "This computer has no folder $B_DIR, the place where the toolbox writes its bundles. Nothing was collected."; return 0; fi
    for name in tar mktemp; do
        if ! cl_have "$name"; then cl_note INFO 'Not possible here' "This computer has no \"$name\", a program the toolbox needs to pack the bundle into one file. Nothing was collected."; return 0; fi
    done
    if cl_read df -k --output=avail -- "$B_DIR"; then
        # two lines: the word "Avail", then the free room in kB
        free=${CL_OUT##*$'\n'}
        free=${free//[[:space:]]/}
        if [[ $free =~ ^[0-9]{1,15}$ ]] && [ "$free" -lt 20480 ]; then
            if [ "$free" -lt 1024 ]; then text='less than 1 MB'; else text="only $((free / 1024)) MB"; fi
            cl_note WARN 'Not enough room' "The disk that holds $B_DIR has $text free. A bundle is small, but the toolbox wants 20 MB free to be safe. Nothing was collected." \
                'What to do: make room on that disk (D deletes all bundles), then press M again.'
            return 0
        fi
    fi
    text=''
    if [ "${#B_LEFT[@]}" -gt 0 ]; then text="A work folder that an earlier try left behind is removed first: ${B_LEFT[*]}"; fi
    cl_confirm 'Make a support bundle now?' \
        "The toolbox reads the state of this computer and packs it into one new file in $B_DIR that only root can read. Nothing else on this computer is changed." \
        "It usually takes less than half a minute. No passwords, no keys and nothing from the home folders go in; the page lists what does." \
        "$text" || return 0
    for path in ${B_LEFT[@]+"${B_LEFT[@]}"}; do cl_bundle_drop_work "$path"; done

    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    name="cyberlab-support-$B_HOST-$stamp"
    final="$B_DIR/$name.tar.gz"
    cl_busy 'Making the work folder...'
    if ! cl_run mktemp -d "$B_DIR/cyberlab-bundle.XXXXXX"; then
        cl_bundle_stop '' "The work folder could not be made in $B_DIR." "$CL_OUT"
        return 0
    fi
    work=${CL_OUT##*$'\n'}
    if [ "$CL_DRYRUN" = 1 ]; then work="$B_DIR/cyberlab-bundle.XXXXXX"
    elif ! cl_bundle_is_work "$work"; then
        cl_bundle_stop '' "The work folder could not be made in $B_DIR." "$CL_OUT"
        return 0
    fi
    packed="$work/$name.tar.gz"
    if ! cl_run chmod 0700 -- "$work" || ! cl_run mkdir -m 0700 -- "$work/$name"; then
        cl_bundle_stop "$work" 'The work folder could not be made ready.' "$CL_OUT"
        return 0
    fi

    if [ "$CL_DRYRUN" = 1 ]; then
        cl_log DRY "collect into $work/$name: ${B_TOPIC[*]} (reading only; each command at most $B_LIMIT s and $((B_MAX / 1024)) kB, secrets blanked)"
    else
        # collecting only reads, but a half-made work folder is no use to anybody: Ctrl+C waits until it is done
        cl_int_off
        cl_bundle_collect "$work/$name"
        cl_int_on
        for path in "$work/$name"/*.txt; do
            if [ -s "$path" ]; then n=$((n + 1)); fi
        done
        cl_log INFO "bundle: $n text files collected from $B_ASKED commands ($B_GONE not installed, $B_SLOW gave no answer in time)"
        if [ "$n" -eq 0 ]; then
            cl_bundle_stop "$work" "Nothing could be written into the work folder in $B_DIR."
            return 0
        fi
    fi

    cl_busy 'Packing the files into one...'
    if ! cl_run -t 300 tar -czf "$packed" -C "$work" "$name"; then
        cl_bundle_stop "$work" 'The text files were collected, but they could not be packed into one file.' "$CL_OUT"
        return 0
    fi
    # the rights are set while the file is still inside the work folder (which only root can open), and only then
    # is it moved in place: nobody else can read it at any moment, and nothing that waits under its name is followed
    if ! cl_run chmod 0600 -- "$packed" || ! cl_run mv -fT -- "$packed" "$final"; then
        cl_bundle_stop "$work" "The packed file could not be put in place as $final." "$CL_OUT"
        return 0
    fi
    cl_bundle_drop_work "$work"
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_note INFO 'Trial run' "Nothing was collected and no file was written. A real run would have made $final."
        return 0
    fi
    cl_bundle_made "$final" "$n" "$work"
    return 0
}

cl_bundle_made() {
    # cl_bundle_made FILE COUNT WORK - after "make a bundle": looks whether the file is there and tells the person
    # (its name, its size, what to do next). Reads only.
    local final=$1 n=$2 work=$3 bytes size text
    if ! cl_bundle_is_bundle "$final"; then
        cl_note FAIL 'No bundle was made' "The file $final is not there, although every step said it worked." \
            'What to do: try M again. The log has the details (Toolbox > What the toolbox did).'
        return 0
    fi
    bytes=$(LC_ALL=C stat -c '%s' -- "$final" 2>/dev/null) || bytes=''
    cl_bundle_size "$bytes"
    size=$CL_OUT
    cl_log INFO "bundle made: $final (${bytes:-?} bytes)"
    text="It holds $n text files, made from $B_ASKED commands."
    if [ "$B_GONE" -gt 0 ] || [ "$B_SLOW" -gt 0 ]; then
        text+=" Not installed on this computer: $B_GONE of those commands. No answer in time: $B_SLOW. The bundle says which, and it is complete all the same."
    fi
    if [ -e "$work" ] || [ -L "$work" ]; then text+=" The work folder $work could not be removed; the next M tries again."; fi
    cl_note OK 'The bundle is made' \
        "The file is $final ($size). Only root can read it." \
        "$text" \
        'What to do next: G puts a copy into your home folder and shows how to fetch it from your Windows PC.'
    return 0
}

cl_bundle_give() {
    # "Give me a copy I can fetch": a copy of one bundle in the home folder of the person, readable by that account only
    local i=0 src name dest text='' nl=$'\n'
    local -a items=()
    case $B_PERSON_WHY in
        root)
            if [ "${#B_FILES[@]}" -eq 0 ]; then text="There is no bundle yet. When M has made one, it is in $B_DIR, readable by root."
            else text="What M has made stays where it is: it is in $B_DIR, readable by root."; fi
            cl_note INFO 'No copy for root' \
                "You started the toolbox as root itself, so there is no account of your own that a copy could go to. $text" \
                'To get a copy you can fetch: sign in with your own account, start the toolbox with sudo and press G.'
            return 0
            ;;
        unknown | nohome)
            cl_note INFO 'No place for a copy' "Your account ($CL_PERSON) has no home folder of its own on this computer, so there is no place for a copy. The bundles stay where they are: in $B_DIR, readable by root. Nothing was copied."
            return 0
            ;;
    esac
    if [ "${#B_FILES[@]}" -eq 0 ]; then cl_note INFO 'No bundle yet' "There is no bundle in $B_DIR to copy. M makes one."; return 0; fi
    if [ "${#B_FILES[@]}" -gt 1 ]; then
        for i in "${!B_FILES[@]}"; do cl_bundle_size "${B_SIZES[i]}"; items+=("${B_FILES[i]##*/}   $CL_OUT"); done
        cl_pick 'Which bundle do you want a copy of? (the newest is first)' "${items[@]}" || return 0
        i=$CL_PICK
    fi
    src=${B_FILES[i]}
    name=${src##*/}
    dest="$B_HOME/$name"
    if ! cl_bundle_is_bundle "$src"; then cl_note FAIL 'Not copied' "The bundle $src is not there any more. Nothing was copied. The page shows which bundles are there now; M makes a new one."; return 0; fi
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        if ! cl_bundle_is_bundle "$dest"; then
            cl_note FAIL 'Not copied' "Your home folder already holds something called $name that is not a plain file (a folder or a link). The toolbox does not touch it. Nothing was copied." \
                'What to do: rename or remove it yourself, then press G again.'
            return 0
        fi
        text='A copy with this name is already there. It is replaced.'
    fi
    cl_confirm 'Put a copy of this bundle into your home folder?' \
        "$name" \
        "The copy goes to $B_HOME. It belongs to $CL_PERSON, and only that account can read it. The bundle in $B_DIR stays where it is." \
        "$text" || return 0
    cl_busy 'Copying...'
    if ! cl_put_own "$CL_PERSON" "$dest" 0600 <"$src"; then
        cl_note FAIL 'Not copied' "The copy could not be written to $dest. The bundle in $B_DIR is still there." \
            'What to do: look whether the disk that holds your home folder is full (System overview in the main menu), then press G again.' \
            "${CL_OUT:+What the system said:$nl$CL_OUT}"
        return 0
    fi
    if [ "$CL_DRYRUN" = 1 ]; then
        cl_bundle_scp "$name"
        cl_note INFO 'Trial run' "Nothing was copied. A real run would have put the copy at $dest and shown this line for your Windows PC:" "$CL_OUT"
        return 0
    fi
    cl_bundle_given "$dest"
    return 0
}

cl_bundle_given() {
    # cl_bundle_given COPY - after "give me a copy": looks whether the copy is there and tells the person how to
    # fetch it from a Windows PC. Reads only.
    local dest=$1 scp port=''
    cl_bundle_scp "${dest##*/}"
    scp=$CL_OUT
    [ "$B_PORT" != 22 ] && port=", port $B_PORT"
    if ! cl_bundle_is_bundle "$dest"; then cl_note FAIL 'Not copied' "The copy is not there ($dest), although the system reported no error." 'What to do: press G again. The log has the details (Toolbox > What the toolbox did).'; return 0; fi
    if [ -z "$B_ADDR" ]; then
        cl_note OK 'Your copy is ready' \
            "The copy is $dest. It belongs to $CL_PERSON; nobody else can read it." \
            'This computer has no network address right now, so the copy cannot be fetched over the network yet. Give it an address first (Network in the main menu); this page then shows the line to type on your Windows PC.'
        return 0
    fi
    cl_note OK 'Your copy is ready' \
        "The copy is $dest. It belongs to $CL_PERSON; nobody else can read it." \
        'On your Windows PC, in PowerShell or the Command Prompt, type this as ONE line (the dot at the end belongs to it):' \
        "$scp" \
        "Or with WinSCP: address $B_ADDR$port, account $CL_PERSON; the file is in the folder that opens first (your home folder)."
    return 0
}

cl_bundle_delete() {
    # "Delete all bundles": every bundle in the bundle folder and every copy in the home folder of the person - the
    # files of the two lists the page shows, each checked once more, each deleted by a call of its own.
    local path gone=0 kept=0 shown=0 total room=8 where left=0
    local -a list=() lines=()
    for path in ${B_FILES[@]+"${B_FILES[@]}"} ${B_COPIES[@]+"${B_COPIES[@]}"}; do
        if cl_bundle_is_bundle "$path"; then list+=("$path"); fi
    done
    total=${#list[@]}
    if [ "$total" -eq 0 ]; then
        if [ -n "$B_HOME" ]; then cl_note INFO 'Nothing to delete' "There is no bundle in $B_DIR and no copy in $B_HOME."
        else cl_note INFO 'Nothing to delete' "There is no bundle in $B_DIR."; fi
        return 0
    fi
    for path in "${list[@]}"; do
        # the box of the question holds 16 lines in a small window: 8 of them are for the names
        room=$((room - (${#path} + 61) / 62))
        if [ "$room" -lt 0 ]; then lines+=("... and $((total - shown)) more: the page lists every one of them"); break; fi
        lines+=("$path")
        shown=$((shown + 1))
    done
    if [ "$total" -eq 1 ]; then
        cl_confirm 'Delete this file?' "$(printf '%s\n' "${lines[@]}")" 'Only this file is deleted. It cannot be put back, but M makes a new bundle at any time.' || return 0
    else
        if [ "${#B_COPIES[@]}" -eq 0 ]; then where="all in $B_DIR"
        elif [ "${#B_FILES[@]}" -eq 0 ]; then where='all in your home folder'
        else where="${#B_FILES[@]} in $B_DIR, ${#B_COPIES[@]} in your home folder"; fi
        cl_confirm "Delete these $total files?" "$(printf '%s\n' "${lines[@]}")" "Only these files are deleted ($where). They cannot be put back, but M makes a new bundle at any time." || return 0
    fi
    cl_busy 'Deleting...'
    for path in "${list[@]}"; do
        # once more, right before it goes: still that plain file?
        if ! cl_bundle_is_bundle "$path"; then kept=$((kept + 1)); continue; fi
        cl_run rm -f -- "$path"
        if [ "$CL_DRYRUN" = 1 ] || { [ ! -e "$path" ] && [ ! -L "$path" ]; }; then gone=$((gone + 1)); else kept=$((kept + 1)); fi
    done
    if [ "$CL_DRYRUN" = 1 ]; then
        if [ "$total" -eq 1 ]; then cl_note INFO 'Trial run' 'Nothing was deleted. A real run would have deleted that one file.'
        else cl_note INFO 'Trial run' "Nothing was deleted. A real run would have deleted these $total files."; fi
        return 0
    fi
    if [ "$kept" -eq 0 ]; then
        # is really nothing left? (the lists hold at most 200 files of each kind)
        cl_bundle_list "$B_DIR" mine
        left=${#B_LIST[@]}
        cl_bundle_list "$B_HOME"
        left=$((left + ${#B_LIST[@]}))
        if [ "$left" -gt 0 ]; then where="$left more are still there: the page lists them, and D deletes those too."
        elif [ -n "$B_HOME" ]; then where="No bundle is left in $B_DIR and no copy in $B_HOME."
        else where="No bundle is left in $B_DIR."; fi
        if [ "$gone" -eq 1 ]; then cl_note OK 'Deleted' "The file was deleted. $where"
        else cl_note OK 'Deleted' "$gone files were deleted. $where"; fi
    else
        cl_note WARN 'Not everything was deleted' "Deleted: $gone. Not deleted: $kept. The page shows what is still there, and D tries again; the log says why it did not work (Toolbox > What the toolbox did)."
    fi
    return 0
}

cl_job_bundle() {
    while :; do
        cl_busy 'Looking for bundles...'
        cl_bundle_read
        cl_bundle_page
        cl_page_show 'M make a bundle   G a copy I can fetch   D delete all bundles   Esc back' 'MGD'
        case $CL_KEY in
            M) cl_bundle_make ;;
            G) cl_bundle_give ;;
            D) cl_bundle_delete ;;
            *) return 0 ;;
        esac
    done
}

# ======================================================================================
# 80-toolbox.sh - the Toolbox menu: put a change back, the cyberlab command, the log, about.
# ======================================================================================

CL_COMMAND_PATH='/usr/local/bin/cyberlab'
CL_COMMAND_SEEN=1

cl_command_place() {
    # Where the command goes -> CL_COMMAND_PATH: /usr/local/bin, the folder for programs an administrator adds -
    # unless sudo on this computer does not look for programs there (the sudo of Kali does not): then /usr/bin,
    # so that "sudo cyberlab" is found. CL_COMMAND_SEEN=0: a copy from before lies where sudo does not look.
    local list=''
    CL_COMMAND_PATH='/usr/local/bin/cyberlab'
    CL_COMMAND_SEEN=1
    if cl_read -t 5 sudo -V; then
        list=$(sed -n 's/^Value to override user.s \$PATH with: *//p' <<<"$CL_OUT" | head -n 1)
    fi
    [ -n "$list" ] || return 0
    case ":$list:" in
        *:/usr/local/bin:*) return 0 ;;
        *:/usr/bin:*) ;;
        *) return 0 ;;
    esac
    if [ -f /usr/local/bin/cyberlab ] && [ ! -f /usr/bin/cyberlab ]; then CL_COMMAND_SEEN=0; return 0; fi
    CL_COMMAND_PATH='/usr/bin/cyberlab'
    return 0
}

cl_job_putback() {
    # Lists what the toolbox changed and puts one of it back.
    local i warn
    local -a items=()
    while :; do
        cl_undo_list
        if [ "${#CL_U_DIR[@]}" -eq 0 ]; then
            cl_note INFO 'Put it back' 'There is nothing to put back: the toolbox has not changed a file on this computer yet (or everything is back already).'
            return 0
        fi
        items=()
        for i in "${!CL_U_DIR[@]}"; do items+=("${CL_U_WHEN[i]}  ${CL_U_TEXT[i]}"); done
        cl_pick 'Put it back - choose what to undo (newest first)' "${items[@]}" || return 0
        i=$CL_PICK
        warn=''
        if [ -n "${CL_U_TAG[i]}" ] && declare -F "cl_undo_warn_${CL_U_TAG[i]}" >/dev/null; then "cl_undo_warn_${CL_U_TAG[i]}" "${CL_U_DIR[i]}"; warn=$CL_OUT; fi
        if ! cl_confirm "Put this back?  ${CL_U_TEXT[i]}" "The files that the toolbox changed on ${CL_U_WHEN[i]} get their old content again. Anything changed in those files since then is lost too." "$warn"; then
            [ "$CL_TESTMODE" = 1 ] && return 0
            continue
        fi
        cl_busy 'Putting it back...'
        if cl_put_back "${CL_U_DIR[i]}"; then
            cl_note OK 'Put back' "${CL_U_TEXT[i]}" 'The old settings are in use again.'
        else
            cl_note FAIL 'Not everything is back' "$CL_OUT" "The saved copies are still in ${CL_U_DIR[i]}/files (the list of names is in files.tsv there)."
        fi
        [ "$CL_TESTMODE" = 1 ] && return 0
    done
}

cl_job_command() {
    # Installs (or removes) the short command "cyberlab".
    local have=0 same=0 other='' detail=''
    cl_page_begin 'The cyberlab command'
    cl_command_place
    if [ -f "$CL_COMMAND_PATH" ]; then
        have=1
        if [ -n "$CL_SELF" ] && cmp -s -- "$CL_SELF" "$CL_COMMAND_PATH"; then same=1; fi
    fi
    cl_line '' 'With the command installed, anybody on this computer who may use sudo starts the toolbox by typing:  sudo cyberlab'
    cl_blank
    if [ "$have" = 1 ] && [ "$same" = 1 ]; then cl_line OK "Installed: $CL_COMMAND_PATH (this version, $CL_VERSION)."
    elif [ "$have" = 1 ]; then
        other=$(sed -n "s/^CL_VERSION='\([0-9A-Za-z._-]*\)'.*/\1/p" "$CL_COMMAND_PATH" 2>/dev/null | head -n 1)
        if [ -n "$other" ] && grep -q "^CL_NAME='CyberLAB Toolbox" -- "$CL_COMMAND_PATH" 2>/dev/null; then
            cl_line WARN "Installed, but not this copy: $CL_COMMAND_PATH is version $other, this one is $CL_VERSION. I installs this one over it."
            detail="The command that is there now (version $other) is replaced. A copy of it is kept first: Toolbox > Put it back."
        else
            other=''
            cl_line WARN "A file called $CL_COMMAND_PATH is there already, and it is not this toolbox. I would replace it."
            detail="The file that is there now is NOT this toolbox. It is replaced. A copy of it is kept first: Toolbox > Put it back."
        fi
    else cl_line INFO 'Not installed yet.'; fi
    if [ "$have" = 1 ] && [ "$CL_COMMAND_SEEN" = 0 ]; then
        cl_line WARN "sudo on this computer does not look for programs in the folder of $CL_COMMAND_PATH, so \"sudo cyberlab\" is not found. Remove the command with R and install it again with I: it then goes to /usr/bin, where sudo finds it."
    fi
    if [ "$have" = 1 ]; then cl_page_show 'I install this version   R remove the command   Esc back' 'IR'
    else cl_page_show 'I install the command   Esc back' 'I'; fi
    case $CL_KEY in
        I)
            if [ -z "$CL_SELF" ] || [ ! -f "$CL_SELF" ]; then
                cl_note FAIL 'Cannot install' 'The toolbox was not started from a file, so there is nothing to copy. Save it as a file first (cyberlab-toolbox.sh) and start it with: sudo bash cyberlab-toolbox.sh'
                return 0
            fi
            if [ "$CL_SELF" = "$CL_COMMAND_PATH" ]; then cl_note OK 'Already installed' "You started the toolbox with the command itself ($CL_COMMAND_PATH)."; return 0; fi
            if [ "$same" = 1 ]; then cl_note OK 'Already installed' "$CL_COMMAND_PATH is this version already. Nothing was changed."; return 0; fi
            cl_confirm "Install the command $CL_COMMAND_PATH?" 'A copy of this toolbox is put there. After that, anybody on this computer who may use sudo starts it by typing:  sudo cyberlab' "$detail" || return 0
            if [ "$have" = 1 ]; then
                # something else is there: keep it first
                if ! { cl_undo_begin command "The cyberlab command: version $CL_VERSION installed over ${other:+version }${other:-another file}" && cl_undo_save "$CL_COMMAND_PATH" && cl_undo_end; }; then
                    cl_undo_drop
                    cl_note FAIL 'Not installed' 'The copy of the file that is there now could not be saved, so nothing was changed.'
                    return 0
                fi
            fi
            if cl_run install -m 0755 -o root -g root -- "$CL_SELF" "$CL_COMMAND_PATH"; then
                cl_note OK 'Installed' "From now on:  sudo cyberlab" "The file is $CL_COMMAND_PATH. To take it away again: Toolbox > The cyberlab command > R."
            else
                cl_note FAIL 'Not installed' "The file could not be written: $CL_OUT"
            fi
            ;;
        R)
            cl_confirm "Remove the command $CL_COMMAND_PATH?" 'Only the command is removed. The log and the saved copies for "Put it back" stay.' || return 0
            if [ "$same" != 1 ]; then
                # not the copy that is running: keep it, so that it can be put back
                if ! { cl_undo_begin command "The cyberlab command removed" && cl_undo_save "$CL_COMMAND_PATH" && cl_undo_end; }; then
                    cl_undo_drop
                    cl_note FAIL 'Not removed' 'The copy of the file could not be saved, so nothing was changed.'
                    return 0
                fi
            fi
            if cl_run rm -f -- "$CL_COMMAND_PATH"; then cl_note OK 'Removed' 'The command cyberlab is gone. The toolbox file you started from is still there.'
            else cl_note FAIL 'Not removed' "$CL_OUT"; fi
            ;;
    esac
    return 0
}

cl_job_log() {
    # The last lines of the toolbox's own log.
    local line n=0
    cl_page_begin 'What the toolbox did (the log)'
    cl_line '' "The whole log is the file $CL_LOG. Newest lines first:"
    cl_blank
    if [ -r "$CL_LOG" ]; then
        while IFS= read -r line; do
            cl_line '' "$line"
            n=$((n + 1))
        done < <(tail -n 200 -- "$CL_LOG" 2>/dev/null | tac)
    fi
    [ "$n" -eq 0 ] && cl_line INFO 'The log is empty or cannot be read.'
    cl_page_show 'Up/Down PgUp/PgDn scroll   Esc back'
    return 0
}

cl_job_about() {
    cl_page_begin 'About'
    cl_kv 'Tool' "$CL_NAME"
    cl_kv 'Version' "$CL_VERSION ($CL_DATE)"
    cl_kv 'Started from' "${CL_SELF:-not a file}"
    cl_kv 'This computer' "$CL_PRETTY"
    if [ "$CL_TESTED" = 1 ]; then cl_kv 'Tested here' 'yes: this version was tested in full on Ubuntu Server 24.04'
    elif [ "$CL_TRIED" = 1 ]; then cl_kv 'Tested here' "tried: the full tests ran on Ubuntu Server 24.04. $CL_TRIED_TEXT"
    else cl_kv 'Tested here' 'no: tested on Ubuntu Server 24.04 only. Pages that only read should work everywhere; a job that cannot be done here says so.'; fi
    cl_kv 'Log' "$CL_LOG"
    cl_kv 'Saved copies' "$CL_STATE_DIR/undo  (Toolbox > Put it back)"
    cl_blank
    cl_line '' 'The toolbox asks before every change and writes each change to the log. Before it changes a settings file it keeps a copy of it: Toolbox > Put it back.'
    cl_line '' 'Other ways to start it:  --plain (numbered lists instead of the coloured screen),  --ascii (plain border lines),  --list (the jobs),  --run NAME (one job).'
    cl_page_show 'Esc back'
    return 0
}

# ======================================================================================
# 89-menu.sh - what is in the menus. One line per item:
#   cl_menu_add PARENT SHORT-NAME KEY LABEL HELP [FUNCTION]      (no FUNCTION: the item opens a menu)
# ======================================================================================

cl_menu_setup() {
    cl_menu_add main overview 1 'System overview' 'This computer on one page: what needs attention first, then system, memory, disk, network, time, remote sign-in, people and updates. It only reads and changes nothing.' cl_job_overview
    cl_menu_add main network 2 'Network' 'The adapters of this computer with address, gateway and DNS servers. Give an adapter a fixed address or an automatic one, set the DNS servers, rename the computer. A change that nobody confirms is taken back by itself.' cl_job_network
    cl_menu_add main remote 3 'Remote access' 'Getting onto this computer from another one: with a text window (SSH), or with a picture of a desktop (VNC). Each page says what stands in the way, can force it on, and shows whether a connection from outside arrives.'
    cl_menu_add remote ssh 1 'Remote sign-in (SSH)' 'Answers why nobody can sign in to this computer over SSH: the service, the port, the firewall, your account, and who tried from outside. F repairs what is wrong after showing the list; T tries your password, W waits for a connection, U puts it all back.' cl_job_ssh
    cl_menu_add remote vnc 2 'Remote desktop (VNC)' 'Checks everything a VNC connection to this computer needs: a desktop, a VNC server, its own password, the port, the firewall, your account. F sets all of it up after showing the list; other keys start or stop your VNC server, set its password, or watch whether a connection arrives.' cl_job_vnc
    cl_menu_add main nettest 4 'Connection test' 'Finds out why this computer cannot reach another one: it checks the adapter, the gateway, the DNS servers, names and the internet, and names the most likely cause. It can also test one computer and one port, and it changes nothing.' cl_job_nettest
    cl_menu_add main users 5 'Users and passwords' 'The accounts of the people on this computer: who is an administrator, who has a password, who signed in last. Add or remove a person, set a password, give or take administrator rights, lock an account.' cl_job_users
    cl_menu_add main disk 6 'Disk space' 'How full the disks are and which folders take the space. If the disk of the VM was made larger in the lab platform but Linux still shows the old size, one key grows the file system into the new space.' cl_job_disk
    cl_menu_add main time 7 'Time and time zone' 'The time, the time zone and whether a time server keeps the clock right. Sets the time zone, switches synchronising on, or makes this computer ask your own time server, for example the domain controller of a closed lab.' cl_job_time
    cl_menu_add main updates 8 'Updates and software' 'How many updates wait, how many of them are security updates, and whether the computer waits for a restart. Keys install the updates, read the list of updates again, install the usual tools (curl, git, unzip and more) or restart the computer.' cl_job_updates
    cl_menu_add main windows 9 'Windows domain, shared folder' 'Two things for a lab with Windows servers: make this computer a member of a Windows domain (Active Directory), and connect a folder that a Windows server shares.'
    cl_menu_add windows domain 1 'Windows domain' 'Is this computer a member of a Windows domain (Active Directory), and what does a join need? Join or leave, choose who of the domain may sign in here, look up a domain account.' cl_job_domain
    cl_menu_add windows share 2 'Windows shared folder' 'Connects a folder that a Windows server shares (\\server\share, like the S: drive of the lab) so that it shows up as a folder on this computer, and disconnects it again. The password is asked each time and never stored, so a connection lasts until the next restart.' cl_job_share
    cl_menu_add main toolbox 0 'Toolbox' 'Put a change back, install the short command "cyberlab", read the log.'
    cl_menu_add toolbox putback 1 'Put it back' 'Before the toolbox changes a settings file it keeps a copy. Here you see what was changed and can put one of those changes back.' cl_job_putback
    cl_menu_add toolbox command 2 'The cyberlab command' 'Installs the toolbox as the command "cyberlab", so that it starts from anywhere with: sudo cyberlab' cl_job_command
    cl_menu_add toolbox log 3 'What the toolbox did (the log)' 'The last lines of the log: every change the toolbox made on this computer, with date and time.' cl_job_log
    cl_menu_add toolbox about 4 'About' 'Version, where the log and the saved copies are, other ways to start the toolbox.' cl_job_about
    cl_menu_add toolbox bundle 5 'Support bundle' 'Collects the state of this computer (system, network, services, the last errors) into one file that you can send to a colleague or to support. No passwords and no keys go into it; the page says exactly what does.' cl_job_bundle
}

# ======================================================================================
# 90-main.sh - the start: options, administrator rights, the main menu.
# ======================================================================================

cl_usage() {
    cat <<USAGE
$CL_NAME v$CL_VERSION ($CL_DATE)

  sudo bash cyberlab-toolbox.sh            start the toolbox (arrow keys, Enter, Esc)
  sudo bash cyberlab-toolbox.sh --plain    the same as numbered lists (for a console that shows the screen badly)
  sudo bash cyberlab-toolbox.sh --ascii    the coloured screen with border lines of plain characters like + and -
  sudo bash cyberlab-toolbox.sh --list     the jobs and their short names
  sudo bash cyberlab-toolbox.sh --run JOB  one job only, then end (JOB: a short name from --list)
  bash cyberlab-toolbox.sh --version       the version
USAGE
}

cl_list_jobs() {
    # The jobs with their short names, for --list and --run.
    local i
    for i in "${!CL_M_TAG[@]}"; do
        if [ -n "${CL_M_FN[i]}" ]; then printf '  %-16s %s\n' "${CL_M_TAG[i]}" "${CL_M_LABEL[i]}"; fi
    done
}

cl_need_root() {
    # The toolbox changes system settings, so it runs as root. Started without: it starts itself again through sudo.
    if [ "$(id -u)" -eq 0 ]; then return 0; fi
    if [ "${CL_NOROOT:-0}" = 1 ]; then return 0; fi
    if [ -n "$CL_SELF" ] && cl_have sudo; then
        printf 'The CyberLAB toolbox needs administrator rights. Starting it again with sudo...\n'
        exec sudo -- bash "$CL_SELF" "$@"
    fi
    printf 'The CyberLAB toolbox needs administrator rights. Start it like this:\n  sudo bash cyberlab-toolbox.sh\n' >&2
    exit 1
}

cl_main() {
    local run='' answers='' arg list=0 putback=''
    local -a args=("$@")
    # Where the toolbox was started from. Read from a pipe (the letter s in $-) there is no file: BASH_SOURCE then
    # names bash itself, and that must never be taken for the toolbox.
    case $- in
        *s*) CL_SELF='' ;;
        *) if [ -f "${BASH_SOURCE[0]:-}" ]; then CL_SELF=$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null) || CL_SELF=''; fi ;;
    esac
    if [ -n "$CL_SELF" ] && ! grep -q "^CL_NAME='CyberLAB Toolbox" -- "$CL_SELF" 2>/dev/null; then CL_SELF=''; fi
    while [ $# -gt 0 ]; do
        arg=$1
        shift
        case $arg in
            --version | -V) printf '%s\n' "$CL_VERSION"; exit 0 ;;
            --help | -h) cl_usage; exit 0 ;;
            --plain) CL_PLAIN=1 ;;
            --ascii) CL_ASCII=1 ;;
            --list) list=1 ;;
            --run) run=${1:-}; [ $# -gt 0 ] && shift ;;
            --answers) answers=${1:-}; [ $# -gt 0 ] && shift; CL_TESTMODE=1 ;;
            --dry-run) CL_DRYRUN=1 ;;
            --put-back) putback=${1:-}; [ $# -gt 0 ] && shift ;;
            *) printf 'Unknown option: %s\n\n' "$arg" >&2; cl_usage >&2; exit 2 ;;
        esac
    done
    cl_detect_system
    cl_menu_setup
    if [ "$list" = 1 ]; then cl_list_jobs; exit 0; fi
    cl_need_root ${args[@]+"${args[@]}"}
    cl_person
    if [ -n "$putback" ]; then
        # started by the guard (a systemd timer): put one record back without asking anybody
        cl_log INFO "started to put back $putback"
        case $putback in "$CL_STATE_DIR/undo/"*) ;; *) cl_log WARN "not a record of this toolbox: $putback"; exit 2 ;; esac
        cl_put_back "$putback"
        exit $?
    fi
    if [ "$CL_TESTMODE" = 1 ]; then
        # --answers, for tests: the answers to every question, one after the other, separated by |. It changes the
        # computer for real unless --dry-run is given too. Never a real password there: others can read a command line.
        local IFS='|'
        read -ra CL_ANSWERS <<<"$answers"
        unset IFS
    fi
    if [ -n "$run" ] && [ "$CL_TESTMODE" != 1 ]; then CL_PLAIN=${CL_PLAIN:-0}; fi
    trap 'cl_at_exit' EXIT
    cl_int_on
    trap 'cl_leave 129' HUP
    trap 'cl_leave 143' TERM
    cl_ui_start
    if [ "$CL_MODE" = 'tui' ]; then
        # what bash or a stray command writes to the error channel would be lost under the coloured screen
        CL_ERRFILE=$(mktemp 2>/dev/null) || CL_ERRFILE=''
        if [ -n "$CL_ERRFILE" ]; then exec 2>"$CL_ERRFILE" || CL_ERRFILE=''; fi
    fi
    cl_log INFO "started: v$CL_VERSION on $CL_PRETTY, mode $CL_MODE, by $(id -un 2>/dev/null)${SUDO_USER:+ (sudo from $SUDO_USER)}"
    if [ "$run" = 'confirm' ]; then
        # after a guarded change: answer its question from a new connection
        cl_status_update
        cl_guard_pending
        cl_leave 0
    fi
    if [ -n "$run" ]; then
        local i found=0
        # a change that still waits for its yes comes first here too
        if [ "$CL_TESTMODE" != 1 ]; then cl_status_update; cl_guard_pending; fi
        for i in "${!CL_M_TAG[@]}"; do
            if [ "${CL_M_TAG[i]}" = "$run" ] && [ -n "${CL_M_FN[i]}" ]; then
                found=1
                CL_WHERE=${CL_M_LABEL[i]}
                cl_status_update
                "${CL_M_FN[i]}"
                break
            fi
        done
        if [ "$found" = 0 ]; then
            CL_LEAVING=1
            cl_ui_stop
            printf 'There is no job called "%s". The jobs are:\n' "$run"
            cl_list_jobs
            exit 2
        fi
        cl_leave 0
    fi
    cl_status_update
    cl_guard_pending
    if [ "$CL_TESTED" != 1 ] && [ "$CL_TESTMODE" != 1 ]; then
        local sysnote='The pages that only read should work here too. A job that cannot be done on this system says so and changes nothing.'
        [ "$CL_FAMILY" = 'debian' ] && sysnote='Everything is offered here as well, but none of it was tested on this system: read each question before you say yes.'
        if [ "$CL_TRIED" = 1 ]; then
            cl_note INFO 'Tested on Ubuntu Server, tried on Kali' "This version of the toolbox was tested in full on Ubuntu Server 24.04. This computer runs $CL_PRETTY." "$CL_TRIED_TEXT" 'Read each question before you say yes.'
        else
            cl_note INFO 'Not the tested system' "This version of the toolbox was tested on Ubuntu Server 24.04 only. This computer runs $CL_PRETTY." "$sysnote"
        fi
    fi
    while :; do
        cl_menu main 'Main menu'
        [ $? -eq 2 ] && break
        if [ "$CL_MODE" != 'tui' ]; then break; fi
        if cl_confirm 'Leave the toolbox?'; then break; fi
    done
    cl_leave 0
}


cl_main "$@"
