#!/usr/bin/env bash
# Icom CS cloning-software installer for Debian-family Linux:
#   - Raspberry Pi 5 (arm64): via Hangover (ARM-native Wine, with Box64/FEX
#     providing the x86 emulation)
#   - PC (amd64, or 32-bit i386): via Debian's ordinary Wine, no emulation
#
# Runs Icom's Windows-only CS-xx programming tools. Installers are fetched
# straight from Icom's download API, no browser needed.
#
# IMPORTANT: run it in a terminal ON THE MACHINE'S OWN DESKTOP (or a VNC /
# remote-desktop session of it), with the graphical interface running. Wine
# and each Icom installer open setup windows that you have to click through;
# over plain SSH or on a text console there is nowhere for them to appear.
#
# Run it as your normal user, NOT with sudo: everything lands in your home
# directory, and the script asks for sudo itself when it installs packages.
#
#   ./install-icom-cs.sh                 # menus
#   ./install-icom-cs.sh 705 9700        # just those models
#   ./install-icom-cs.sh --list          # show what's supported
#
# Run with no arguments and everything is driven from menus; the model keys
# above are only there for scripted runs. Whatever you tick gets installed,
# and ticking something already installed reinstalls it -- which is how you
# take a newer release.
#
# Note that Icom files some cloning-software CD images under the *radio* name
# rather than the CS-xx name -- the CS-4100 disc, for example, is listed as
# "ID-4100A, ID-4100E" -- so those are pinned by page ID below rather than
# looked up by name.
#
# Only IC-92 and IC-2820 have nothing published at all; for those (and for the
# CS-7100 base, where Icom ships an updater only), drop the installer folder
# or zip into $LOCAL_SRC (default ~/Icom) and this script installs from there.

set -euo pipefail

WINEPREFIX_DIR="$HOME/.wine-icom"
LOCAL_SRC="${ICOM_SRC:-$HOME/Icom}"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"
ICONS_DIR="$HOME/.local/share/icons/icom-cs"
CACHE_DIR="$HOME/.cache/icom-cs"
BASE="https://www.icomjapan.com"
UA="Mozilla/5.0 (X11; Linux $(uname -m))"

# Which Wine this machine uses. arm64 has no native way to run x86 Windows
# code, so it goes through Hangover; a PC just runs Debian's Wine directly.
ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"
case "$ARCH" in
  aarch64)      ARCH=arm64 ;;
  x86_64)       ARCH=amd64 ;;
  i[3-6]86)     ARCH=i386 ;;
esac

# Where the CS programs end up. Older InstallShield packages (CS-50, CS-705,
# CS-9700 ...) default to C:\Icom; newer ones (CS-31PLUS) default to
# C:\Program Files (x86)\Icom. Both have to be searched.
ICOM_ROOTS=(
  "$WINEPREFIX_DIR/drive_c/Icom"
  "$WINEPREFIX_DIR/drive_c/Program Files (x86)/Icom"
  "$WINEPREFIX_DIR/drive_c/Program Files/Icom"
)

export WINEPREFIX="$WINEPREFIX_DIR"
export WINEDEBUG="${WINEDEBUG:--all}"
# Disable Wine's .NET layer. Without this, an installer that touches .NET
# makes Wine pop up its "install Wine Mono?" dialog and pull a ~90 MB package
# nothing here needs. "mscoree=d" makes Wine report .NET as absent instead.
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree=d}"
# Everything from here to FALLBACK_HODLL concerns Hangover and is used on
# arm64 only; HODLL is never exported on a PC.
#
# Hangover backend. Box64 is the default because FEX faults in win32u.dll on
# a 16K-page kernel -- which is what Raspberry Pi OS boots on a Pi 5 -- giving
# an access violation at startup in every CS program, plus a follow-up error.
# Box64 has no such trouble on either page size. (FEX is the better choice for
# some other vendors' software, e.g. the AnyTone CPS, hence the override.)
[[ "$ARCH" == arm64 ]] && export HODLL="${HODLL:-wowbox64.dll}"

# ...but the InstallShield installers are the other way round: Box64 spins
# forever in some of them (the CS-5100 disc is one), while FEX drives them
# fine. So installers run under FEX and the installed programs under Box64.
INSTALLER_HODLL="${INSTALLER_HODLL:-libwow64fex.dll}"
# If an installer spins at 100% CPU on the backend above, it is killed and
# retried on this one automatically.
FALLBACK_HODLL="${FALLBACK_HODLL:-wowbox64.dll}"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

log()  { printf '\033[1;34m==>\033[0m %s\n' "$1"; }
ok()   { printf '\033[1;32m  ok\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m  !!\033[0m %s\n' "$1" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$1" >&2; exit 1; }

# key | radio | CS program (= C:\Icom\<dir>) | source
#
# source is one of:
#   <slug>       Icom publishes it under the CS-xx name and ships several
#                versions; resolve the newest page and download it
#   P:<product>~<prefix>~<id>
#                Icom files the CD image under the *radio* name rather than the
#                CS-xx name (e.g. the CS-4100 disc is listed as "ID-4100A,
#                ID-4100E"), so searching for "CS-4100" finds nothing. Query by
#                radio instead, keep only files starting with <prefix> (the
#                listing mixes firmware in with the disc images) and take the
#                newest. <id> is the known-good page, used only if the lookup
#                comes back empty, so a new disc revision is picked up but a
#                site change cannot break the entry.
#   ID:<post_id> Page pinned by ID, for entries the product filter cannot
#                reach. These do NOT track new releases.
#   UPD:<slug>   Icom publishes only an updater -- the base install has to come
#                from the CD copy in $LOCAL_SRC, then the updater is applied
#   CD           nothing published at all; CD copy in $LOCAL_SRC only
# Listed in model-number order, which is the order the menus show.
MODELS=(
  "31plus|ID-31 PLUS|CS-31PLUS|P:ID-31A+PLUS~CD-~2466"
  "50|IC-50|CS-50|CS-50"
  # The product filter has no reachable token for the ID-51 PLUS disc, so this
  # one stays pinned and will not notice a new revision on its own.
  "51|ID-51 PLUS|CS-51PLUS|ID:2446"
  "51plus2|ID-51 PLUS2|CS-51PLUS2|P:ID-51A+PLUS2~CD-~2456"
  "52|ID-52|CS-52|CS-52"
  "52plus|ID-52A PLUS|CS-52PLUS|CS-52PLUS"
  "92|IC-92|CS-92|CD"
  "705|IC-705|CS-705|CS-705"
  "880|ID-880|CS-80-880|P:ID-880H~CD-~2440"
  "905|ID-905|CS-905|CS-905"
  "2820|IC-2820|CS-2820|CD"
  "4100|ID-4100|CS-4100|P:ID-4100A~CD-~2436"
  "5100|ID-5100|CS-5100|P:ID-5100A~CD-~2628"
  "5200|ID-5200|CS-5200|CS-5200"
  "7100|IC-7100|CS-7100|UPD:CS-7100"
  "9700|IC-9700|CS-9700|CS-9700"
  # The ID-RP3 is a D-STAR repeater, not a transceiver, so it is set up with
  # Icom's "Utility for ID-RP3" rather than a CS-xx cloning program. That
  # utility is published (page 4004), but it picks its own install directory,
  # which is why installed_dir() falls back to a loose match.
  "rp3|ID-RP3 repeater|ID-RP3|ID:4004"
)

# Short human description of where a model's installer comes from.
src_label() {
  case "$1" in
    CD)     printf 'CD copy in %s' "$LOCAL_SRC" ;;
    UPD:*)  printf 'CD copy + Icom updater' ;;
    *)      printf 'download' ;;
  esac
}

show_list() {
  printf '%-8s %-16s %-12s %s\n' KEY RADIO PROGRAM SOURCE
  local e key radio cs slug
  for e in "${MODELS[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    printf '%-8s %-16s %-12s %s\n' "$key" "$radio" "$cs" "$(src_label "$slug")"
  done
}

# Interactive picker, used when no model keys are given on the command line.
# Leaves the chosen entries in CHOSEN. Uses a whiptail checkbox dialog when
# available, falling back to a plain numbered prompt over a dumb terminal.
choose_models() {
  CHOSEN=()
  if command -v whiptail >/dev/null 2>&1 && [[ -t 2 ]]; then
    choose_models_tui
  else
    choose_models_plain
  fi
}

choose_models_tui() {
  local args=() i=1 e key radio cs slug label state note
  for e in "${MODELS[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    if [[ -n "$(installed_dir "$cs")" ]]; then
      # Already there: show it and leave it unticked. Ticking it anyway is
      # the reinstall/upgrade path, so no flag is needed for that.
      note="installed"
      state=OFF
    else
      note="$(src_label "$slug")"
      # Anything needing a CD copy starts unticked, so you opt in knowingly.
      case "$slug" in
        CD|UPD:*) state=OFF ;;
        *)        state=ON ;;
      esac
    fi
    label="$(printf '%-16s %-11s %s' "$radio" "$cs" "$note")"
    args+=("$i" "$label" "$state")
    i=$((i + 1))
  done

  local picks n
  picks="$(whiptail --title "Icom CS cloning software" \
            --checklist "Space toggles, Tab moves to OK, Enter confirms.\nTicking something marked 'installed' reinstalls it." \
            20 72 11 "${args[@]}" 3>&1 1>&2 2>&3)" ||
    return 1

  for n in $picks; do
    n="${n//\"/}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    ((n >= 1 && n <= ${#MODELS[@]})) || continue
    CHOSEN+=("${MODELS[n - 1]}")
  done
  ((${#CHOSEN[@]})) || return 1
}

choose_models_plain() {
  local i=1 e key radio cs slug note
  echo
  log "Which cloning software should I install?"
  echo
  for e in "${MODELS[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    if [[ -n "$(installed_dir "$cs")" ]]; then note="installed"
    else note="$(src_label "$slug")"; fi
    printf '   %2d) %-16s %-12s %s\n' "$i" "$radio" "$cs" "$note"
    i=$((i + 1))
  done
  printf '    a) all of the above\n\n'
  printf 'Enter numbers (e.g. 4 6 7), or "a" for all: '

  local reply n
  read -r reply || reply=""

  case "${reply,,}" in
    a|all) CHOSEN=("${MODELS[@]}"); return ;;
    '')    die "nothing selected" ;;
  esac

  for n in $reply; do
    if [[ ! "$n" =~ ^[0-9]+$ ]] || ((n < 1 || n > ${#MODELS[@]})); then
      warn "ignoring invalid choice '$n'"
      continue
    fi
    CHOSEN+=("${MODELS[n - 1]}")
  done
  ((${#CHOSEN[@]})) || die "nothing valid selected"
}

# What is in the prefix right now, as a printable block.
installed_report() {
  local e key radio cs slug dir out=""
  for e in "${MODELS[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    dir="$(installed_dir "$cs")"
    if [[ -n "$dir" ]]; then
      out+="$(printf '  %-12s %-16s %s\n' "$cs" "$radio" "installed")"$'\n'
    fi
  done
  # Anything in the prefix that is not in the table (installed by hand, or a
  # program this script does not know about).
  local d base r
  for r in "${ICOM_ROOTS[@]}"; do
    [[ -d "$r" ]] || continue
    for d in "$r"/*; do
      [[ -d "$d" ]] || continue
      base="$(basename "$d")"
      if ! printf '%s\n' "${MODELS[@]}" | cut -d'|' -f3 | grep -qix "$base"; then
        out+="$(printf '  %-12s %-16s %s\n' "$base" "-" "not in this script")"$'\n'
      fi
    done
  done
  [[ -n "$out" ]] || out="  (nothing installed yet)"$'\n'
  printf '%s' "$out"
}

# Top-level menu, so a plain run needs no arguments at all.
# Returns 0 to proceed with an install, 1 to quit.
main_menu() {
  local choice
  while :; do
    if command -v whiptail >/dev/null 2>&1 && [[ -t 2 ]]; then
      choice="$(whiptail --title "Icom CS software" \
                 --menu "What would you like to do?" 15 64 4 \
                 install "Install or reinstall cloning software" \
                 installed "Show what is installed now" \
                 ports "Detect and show COM ports" \
                 quit "Quit" 3>&1 1>&2 2>&3)" || return 1
    else
      echo
      log "Icom CS software"
      printf '   1) Install or reinstall cloning software\n'
      printf '   2) Show what is installed now\n'
      printf '   3) Detect and show COM ports\n'
      printf '   4) Quit\n\n'
      printf 'Choice [1]: '
      read -r choice || choice=4
      case "${choice:-1}" in
        1|'') choice=install ;;
        2)    choice=installed ;;
        3)    choice=ports ;;
        *)    choice=quit ;;
      esac
    fi

    case "$choice" in
      install)
        choose_models && return 0
        ;;  # cancelled in the checklist: fall back to this menu
      installed)
        show_block "Installed programs" "$(installed_report)"
        ;;
      ports)
        map_com_ports
        show_block "COM port mapping" "$(port_report)"
        ;;
      quit|*)
        return 1
        ;;
    esac
  done
}

# Say what is on the other end of a serial device, from what the device tells
# the system about itself (nothing is sent to the radio).
#
# Radios with their own USB port announce themselves: an ID-52 PLUS reports
# vendor 0c26 "Icom Inc.", model "ID-52PLUS" and a serial number. Some models
# sit behind a generic USB-serial chip but still carry the model in the serial
# string ("IC-9700 12345678 A"). A plain cloning cable only identifies its own
# chip, so the radio behind it cannot be known.
# Prints the description; returns 0 if it is an Icom device, 1 otherwise.
describe_port() {
  local dev="$1" props vid vendor model serial
  props="$(udevadm info -q property -n "$dev" 2>/dev/null || true)"
  prop() { printf '%s\n' "$props" | sed -n "s/^$1=//p" | head -1; }
  if [[ "$(prop ID_BUS)" != usb ]]; then
    printf 'built-in serial port'
    return 1
  fi
  vid="$(prop ID_VENDOR_ID)"
  vendor="$(prop ID_VENDOR)";      vendor="${vendor//_/ }"
  model="$(prop ID_MODEL)";        model="${model//_/ }"
  serial="$(prop ID_SERIAL_SHORT)"; serial="${serial//_/ }"

  if [[ "${vid,,}" == 0c26 || "${vendor,,}" == *icom* || "$model" =~ ^I[CD]-[0-9] ]]; then
    serial="${serial#"$model"}"; serial="${serial# }"   # "ID-52PLUS 42001452" -> "42001452"
    printf 'Icom %s' "$model"
    [[ -n "$serial" ]] && printf ' (s/n %s)' "$serial"
    return 0
  fi
  if [[ "$serial" =~ ^(I[CD]-[0-9][0-9A-Za-z]*) ]]; then
    printf 'Icom %s' "${BASH_REMATCH[1]}"
    return 0
  fi
  printf 'USB serial adapter (%s)' "$(printf '%s %s' "$vendor" "$model" | sed 's/^ *//; s/ *$//')"
  return 1
}

# Current COM port mapping in the prefix, as a printable block, with what is
# attached to each port and whether an Icom radio was recognised.
port_report() {
  local n link dev desc out="" found=()
  for n in 1 2 3 4; do
    link="$WINEPREFIX_DIR/dosdevices/com$n"
    [[ -L "$link" ]] || continue
    dev="$(readlink -f "$link")"
    if desc="$(describe_port "$dev")"; then
      found+=("${desc#Icom } on COM$n")
    fi
    out+="$(printf '  COM%-2s -> %-13s %s' "$n" "$dev" "$desc")"$'\n'
  done
  if [[ -z "$out" ]]; then
    printf '%s\n' "  (nothing attached -- plug the radio or cloning cable in and open this again)"
    return 0
  fi
  if ((${#found[@]})); then
    printf '  Icom radio detected: %s\n\n' "$(IFS=,; printf '%s' "${found[*]}" | sed 's/,/, /g')"
  else
    printf '  No Icom radio recognised on USB.\n'
    printf '  (A radio on a plain cloning cable cannot be identified.)\n\n'
  fi
  printf '%s' "$out"
}

# Yes/no prompt, via whiptail when possible. Returns 0 for yes.
ask_yesno() {
  local title="$1" body="$2" reply lines rows
  if command -v whiptail >/dev/null 2>&1 && [[ -t 2 ]]; then
    # Size to the text, but never taller than the terminal -- whiptail fails
    # outright if asked for a box that does not fit. --scrolltext covers the
    # case where the message is longer than the available rows.
    lines=$(( $(printf '%s\n' "$body" | wc -l) + 8 ))
    rows="$(tput lines 2>/dev/null || echo 24)"
    ((lines > rows)) && lines=$rows
    whiptail --title "$title" --yesno --scrolltext "$body" "$lines" 72
    return $?
  fi
  echo; log "$title"; printf '%s\n\n' "$body"
  printf 'Apply this change? [y/N]: '
  read -r reply || reply=""
  [[ "${reply,,}" == y || "${reply,,}" == yes ]]
}


# Show a block of text, via whiptail when possible.
show_block() {
  local title="$1" body="$2" lines
  lines=$(( $(printf '%s' "$body" | wc -l) + 9 ))
  ((lines > 24)) && lines=24
  if command -v whiptail >/dev/null 2>&1 && [[ -t 2 ]]; then
    whiptail --title "$title" --msgbox "$body" "$lines" 70
  else
    echo; log "$title"; printf '%s\n' "$body"
  fi
}

# "Icom" is not a registered XDG category, so a menu using it only appears if
# we also supply the directory entry and a merge file describing the submenu.
# Without these the launchers would be dropped from the menu entirely.
install_menu_category() {
  local dirs="$HOME/.local/share/desktop-directories"
  local merged="$HOME/.config/menus/applications-merged"
  mkdir -p "$dirs" "$merged"

  local icon="$ICONS_DIR/CS-705.png"
  [[ -s "$icon" ]] || icon="applications-other"

  # Menus reference the directory entry by filename and are inconsistent about
  # the capital, so provide both spellings.
  local d
  for d in icom Icom; do
    cat > "$dirs/$d.directory" <<EOF
[Desktop Entry]
Type=Directory
Name=Icom
Comment=Icom radio cloning software
Icon=$icon
EOF
  done

  # ("|| true" below: find exits non-zero when /etc/xdg/menus/applications-merged
  # does not exist, which under "set -e -o pipefail" would end the script.)
  #
  # A second merge file defining the same menu makes every entry appear twice,
  # so only add ours when no Icom menu is installed already (a previous setup
  # may have put one in /etc/xdg, which we must not duplicate or delete).
  local existing
  existing="$(find /etc/xdg/menus/applications-merged "$merged" \
                -maxdepth 1 -iname 'icom.menu' 2>/dev/null | head -1 || true)"
  if [[ -n "$existing" ]]; then
    ok "using existing Icom menu: $existing"
    return 0
  fi

  cat > "$merged/icom.menu" <<'EOF'
<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
 "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">
<Menu>
  <Name>Applications</Name>
  <Menu>
    <Name>Icom</Name>
    <Directory>icom.directory</Directory>
    <Include>
      <Category>Icom</Category>
    </Include>
  </Menu>
</Menu>
EOF
}

# Wine's winemenubuilder mirrors every Start Menu and Desktop shortcut an
# installer creates, which scatters duplicates (and stray desktop icons --
# the ID-RP3 installer ships one) outside the Icom menu. This script makes
# its own launchers, so drop Wine's copies and stop it making more.
tidy_wine_shortcuts() {
  local f removed=0
  # Desktop icons and menu entries pointing into this prefix.
  for f in "$HOME/Desktop"/*.desktop; do
    [[ -f "$f" ]] || continue
    if grep -qF "$WINEPREFIX_DIR" "$f" 2>/dev/null; then
      rm -f "$f"; removed=$((removed + 1))
    fi
  done
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    if grep -qF "$WINEPREFIX_DIR" "$f" 2>/dev/null; then
      rm -f "$f"; removed=$((removed + 1))
    fi
  done < <(find "$HOME/.local/share/applications/wine" -name '*.desktop' 2>/dev/null)
  find "$HOME/.local/share/applications/wine" -type d -empty -delete 2>/dev/null || true

  # winemenubuilder also drops a merge file per shortcut; once the .desktop
  # files are gone these just leave empty menus behind.
  for f in "$HOME/.config/menus/applications-merged"/wine-Programs-*.menu; do
    [[ -f "$f" ]] || continue
    rm -f "$f"; removed=$((removed + 1))
  done

  ((removed)) && ok "removed $removed stray Wine shortcut(s)"
  return 0
}

# Make sure every installed program has an icon and a menu entry. Run after
# installing, so a program that was already present (or whose install the
# script previously mis-detected) still gets its launcher.
refresh_launchers() {
  local e key radio cs slug dir main_exe n=0
  for e in "${MODELS[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    dir="$(installed_dir "$cs")"
    [[ -n "$dir" ]] || continue
    main_exe="$(find "$dir" -maxdepth 1 -iname '*.exe' ! -iname 'unins*' | head -1)"
    [[ -n "$main_exe" ]] || continue
    make_icon "$cs" "$main_exe"
    make_desktop_entry "$radio" "$cs" "$main_exe"
    n=$((n + 1))
  done
  install_menu_category
  tidy_wine_shortcuts
  rebuild_menu_cache
  ok "$n launcher(s) under the Icom menu"
}

# Tell the desktop its menu changed. KDE keeps its own cache (ksycoca) and
# does not always notice new files by itself.
rebuild_menu_cache() {
  update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
  local k
  for k in kbuildsycoca6 kbuildsycoca5; do
    if command -v "$k" >/dev/null 2>&1; then
      "$k" >/dev/null 2>&1 || true
      break
    fi
  done
  return 0
}

# Menu entry for one program, made as soon as it is installed -- so the menu
# fills up while a long run is still working through the other installers,
# and a run that is interrupted still leaves launchers for what it finished.
add_launcher() {
  local radio="$1" cs="$2" dir="$3" main_exe
  main_exe="$(find "$dir" -maxdepth 1 -iname '*.exe' ! -iname 'unins*' | head -1)"
  [[ -n "$main_exe" ]] || return 0
  make_icon "$cs" "$main_exe"
  make_desktop_entry "$radio" "$cs" "$main_exe"
  install_menu_category >/dev/null
  rebuild_menu_cache
}

preflight() {
  [[ -z "${SUDO_USER:-}" ]] ||
    die "run this as your normal user, not with sudo -- it installs into your home directory and asks for sudo itself when needed"
  case "$ARCH" in
    arm64)
      # Whether Hangover has a package for this release is checked when it
      # is downloaded (install_hangover).
      ;;
    amd64|i386) ;;
    *) die "needs arm64 (Raspberry Pi OS 64-bit) or a Debian PC (amd64/i386). Detected: $ARCH" ;;
  esac
  command -v apt-get >/dev/null 2>&1 ||
    die "needs a Debian-family system (apt-get not found)"
  mkdir -p "$BIN_DIR" "$APPS_DIR" "$ICONS_DIR" "$CACHE_DIR" "$LOCAL_SRC"
}

install_packages() {
  log "Installing Wine runtime and helpers"
  # fonts-noto-cjk: these programs carry Japanese resources alongside the
  # English ones, and some message boxes come out of the Japanese table. With
  # no CJK font the text renders as boxes, so errors are unreadable.
  # xdotool + x11-utils (xprop): used by the launcher to park the programs'
  # stray "owner" window off-screen -- see make_wrapper.
  local pkgs=(icoutils unzip curl whiptail fonts-noto-cjk xdotool x11-utils)
  local need_i386=""
  case "$ARCH" in
    arm64)
      # Hangover is not in any apt repository; install_hangover (below) fetches
      # it from its GitHub releases once curl and friends are in place.
      ;;
    amd64)
      # The CS programs and their InstallShield installers are 32-bit, and
      # Debian's Wine only runs 32-bit code through wine32 from the i386
      # architecture, which has to be enabled before apt can see the package.
      pkgs+=(wine wine64 wine32:i386)
      dpkg --print-foreign-architectures | grep -qx i386 || need_i386=1
      ;;
    i386)
      pkgs+=(wine wine32)
      ;;
  esac
  local missing=()
  local p
  for p in "${pkgs[@]}"; do
    dpkg -s "$p" &>/dev/null || missing+=("$p")
  done
  if ((${#missing[@]} == 0)); then
    ok "already present"
  else
    if [[ -n "$need_i386" ]]; then
      log "Enabling the i386 architecture (needed for 32-bit Wine)"
      sudo dpkg --add-architecture i386
    fi
    sudo apt-get update -qq
    sudo apt-get install -y "${missing[@]}"
  fi

  if [[ "$ARCH" == arm64 ]]; then install_hangover; fi
}

# Hangover (the Wine build for arm64) is published only as a tarball of .deb
# packages on GitHub, one per distribution release, e.g.
#   hangover_11.16_debian13_trixie_arm64.tar
# Find the newest one for this system, download it and install its packages,
# so nobody has to do that by hand first.
HANGOVER_PKGS=(hangover-wine hangover-libwow64fex hangover-libarm64ecfex
               hangover-wowbox64)
HANGOVER_API="https://api.github.com/repos/AndreRH/hangover/releases/latest"

install_hangover() {
  local p need=""
  for p in "${HANGOVER_PKGS[@]}"; do
    dpkg -s "$p" &>/dev/null || need=1
  done
  if [[ -z "$need" ]]; then
    ok "Hangover already present"
    return 0
  fi

  local codename
  codename="$(. /etc/os-release 2>/dev/null && printf '%s' "${VERSION_CODENAME:-}")"
  [[ -n "$codename" ]] || die "cannot tell which Debian/Ubuntu release this is (no VERSION_CODENAME in /etc/os-release)"

  log "Looking up the current Hangover release for $codename"
  local url
  url="$(curl -fsSL -A "$UA" "$HANGOVER_API" \
         | grep -oE "https://[^\"]+_${codename}_arm64\.tar" | head -1 || true)"
  [[ -n "$url" ]] ||
    die "Hangover publishes no arm64 package for '$codename' (or GitHub could not be reached). See https://github.com/AndreRH/hangover/releases"

  # Kept on disk rather than in /tmp: the download is ~300 MB and /tmp is
  # often a RAM disk, which a small Pi cannot spare.
  local dir="$CACHE_DIR/hangover" tarball
  tarball="$CACHE_DIR/${url##*/}"
  if [[ -s "$tarball" ]]; then
    ok "cached ${tarball##*/}"
  else
    log "Downloading ${url##*/} (about 300 MB)"
    curl -# -fL -A "$UA" -o "$tarball.part" "$url" || {
      rm -f "$tarball.part"; die "Hangover download failed"; }
    mv "$tarball.part" "$tarball"
  fi

  rm -rf "$dir"; mkdir -p "$dir"
  tar -xf "$tarball" -C "$dir" || { rm -f "$tarball"; die "Hangover archive is damaged; run again to download it afresh"; }

  local debs=() f
  for p in "${HANGOVER_PKGS[@]}"; do
    f="$(find "$dir" -name "${p}_*_arm64.deb" | head -1)"
    [[ -n "$f" ]] || die "Hangover archive has no $p package -- its layout may have changed"
    debs+=("$f")
  done

  log "Installing Hangover"
  sudo apt-get update -qq
  sudo apt-get install -y "${debs[@]}"
  # Installed now, so the 600 MB of archive and unpacked packages can go.
  rm -rf "$dir" "$tarball"
  ok "Hangover $(wine --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -1 || true) installed"
}

# Point COM1..COM4 at whatever USB serial adapters exist right now. Safe to
# call repeatedly. The same code is written into the icom-cs launcher (see
# make_wrapper), so it is kept as text and defined here with eval.
#
# How the mapping is made differs by platform:
#   arm64  Symlinks in dosdevices/, dropping any whose device has gone away.
#   PC     Stock Wine rebuilds those symlinks every time it starts, handing
#          COM1.. to the motherboard ports (/dev/ttyS*) first, so a cloning
#          cable would end up on COM5 or later and a hand-made link would be
#          overwritten. Wine's own override list in the registry
#          (HKLM\Software\Wine\Ports) is used instead. It is only read when
#          Wine starts, so after a change this waits for Wine to go idle; the
#          last mapping is remembered in .icom-ports so an unchanged set of
#          adapters costs nothing.
PORT_MAPPER="$(cat <<'EOF'
icom_map_ports() {
  local dd="$WINEPREFIX/dosdevices" l n dev devs=()
  [ -d "$dd" ] || return 0
  for dev in /dev/ttyUSB* /dev/ttyACM*; do
    [ -e "$dev" ] || continue
    devs+=("$dev")
    [ "${#devs[@]}" -ge 4 ] && break
  done

  case "$(uname -m)" in
    aarch64|arm64)
      for l in "$dd"/com*; do
        [ -L "$l" ] && [ ! -e "$l" ] && rm -f "$l"
      done
      n=1
      for dev in "${devs[@]}"; do
        ln -sfn "$dev" "$dd/com$n"
        n=$((n + 1))
      done
      return 0
      ;;
  esac

  local state="$WINEPREFIX/.icom-ports" want="${devs[*]}"
  [ "$(cat "$state" 2>/dev/null)" = "$want" ] && return 0
  command -v wine >/dev/null 2>&1 || return 0
  for n in 1 2 3 4; do
    dev="${devs[n-1]:-}"
    if [ -n "$dev" ]; then
      wine reg add 'HKLM\Software\Wine\Ports' /v "COM$n" /d "$dev" /f >/dev/null 2>&1 || true
    else
      wine reg delete 'HKLM\Software\Wine\Ports' /v "COM$n" /f >/dev/null 2>&1 || true
    fi
  done
  printf '%s\n' "$want" > "$state"
  # Let Wine shut down so the next start picks the new list up, then start it
  # once to rebuild the links. If another program in this prefix is still
  # open, Wine stays up and the change only applies once that is closed.
  if timeout 20 wineserver -w 2>/dev/null; then
    wine cmd /c exit >/dev/null 2>&1 || true
  else
    echo "icom-cs: COM ports changed; close the other Icom programs and start again to pick them up" >&2
  fi
  return 0
}
EOF
)"
eval "$PORT_MAPPER"

map_com_ports() { icom_map_ports; }

init_prefix() {
  if [[ -d "$WINEPREFIX_DIR/drive_c" ]]; then
    ok "Wine prefix $WINEPREFIX_DIR"
  else
    log "Creating Wine prefix $WINEPREFIX_DIR"
    wineboot --init >/dev/null 2>&1 || true
    # wineboot stops waiting after a couple of minutes even if the prefix is
    # still being built (a slow machine can take longer), and anything run
    # against a half-made prefix fails. Wait for Wine to go fully idle.
    wineserver -w 2>/dev/null || true
  fi
  # Stop Wine mirroring installer shortcuts into ~/Desktop and the Wine menu;
  # this script builds its own launchers under the Icom menu instead.
  wine reg add 'HKCU\Software\Wine\DllOverrides' \
    /v winemenubuilder.exe /d '' /f >/dev/null 2>&1 || true

  # Japanese message boxes are converted to the prefix's ANSI codepage before
  # being drawn, and the stock dialog fonts have no CJK glyphs, so errors come
  # out as "???" or boxes. Point the Japanese font names at Noto CJK.
  local f
  for f in "MS Shell Dlg" "MS Shell Dlg 2" "MS UI Gothic" "MS Gothic" \
           "MS PGothic" "MS Mincho" "MS PMincho"; do
    wine reg add 'HKCU\Software\Wine\Fonts\Replacements' \
      /v "$f" /d "Noto Sans CJK JP" /f >/dev/null 2>&1 || true
  done

  map_com_ports
  local l n mapped=0
  for n in 1 2 3 4; do
    l="$WINEPREFIX_DIR/dosdevices/com$n"
    [[ -L "$l" ]] || continue
    ok "COM$n -> $(readlink -f "$l")"
  done
  # A PC also lists its motherboard ports (/dev/ttyS*), so "something is
  # mapped" does not mean a cable is attached; look for the adapters.
  compgen -G '/dev/ttyUSB*' >/dev/null && mapped=1
  compgen -G '/dev/ttyACM*' >/dev/null && mapped=1
  if ! id -nG | tr ' ' '\n' | grep -qx dialout; then
    warn "you are not in the 'dialout' group, so serial ports cannot be opened."
    warn "Fix with:  sudo usermod -aG dialout $USER   (then log out and back in)"
  fi
  if ((!mapped)); then
    warn "no USB serial adapter (cloning cable) attached yet."
    warn "Plug the cloning cable in whenever you like -- the launcher remaps"
    warn "COM1..COM4 every time it starts a program, so nothing needs rerunning."
  fi
  return 0
}

# Resolve a CS-xx slug to the page offering its newest release. Icom keeps a
# page per released version; ranking happens on the filename version, not the
# page ID (see best_of_ids). Capture only the ID from the href -- the model
# number in the link text (e.g. the 7100 in CS-7100) must not be considered.
newest_post_id() {
  local slug="$1"
  curl -sL -A "$UA" "$BASE/support/firmware_driver/?product=%7C${slug}%7C&old=true" \
    | grep -oE "href=\"/support/firmware_driver/[0-9]+/\"[^>]*>${slug}<" \
    | sed -E 's|.*firmware_driver/([0-9]+)/.*|\1|' \
    | sort -nu | best_of_ids ""
}

# The license checkbox on Icom's page is client-side only; the real file URL
# is embedded in the page markup as /api/download.php?post_id=..&fl=<base64>.
# Print the download filename a page offers, or nothing.
page_filename() {
  curl -sL -A "$UA" "$BASE/support/firmware_driver/$1/" \
    | grep -oE "/api/download\.php\?post_id=[0-9]+&fl=[A-Za-z0-9+/=]+" | head -1 \
    | sed 's/.*&fl=//' | base64 -d 2>/dev/null | sed 's/%2F/\//g; s|.*/||'
}

# Of the candidate page IDs on stdin, print the one offering the newest file.
#
# Page ID order is NOT release order -- the CS-80/880 disc revision -003 sits
# on page 2440 while the older -002 sits on 2441 -- so rank by the version in
# the filename (Cs705_ver130, CD-318801-003) rather than by page ID.
# An optional prefix filters out unrelated files on the same product page.
best_of_ids() {
  local prefix="$1" id fn best_id="" best_fn=""
  while read -r id; do
    [[ -n "$id" ]] || continue
    fn="$(page_filename "$id" || true)"   # a page with no download is not an error
    [[ -n "$fn" ]] || continue
    [[ -z "$prefix" || "$fn" == "$prefix"* ]] || continue
    if [[ -z "$best_fn" ]] ||
       [[ "$(printf '%s\n%s\n' "$best_fn" "$fn" | sort -V | tail -1)" == "$fn" ]]; then
      best_fn="$fn"; best_id="$id"
    fi
  done
  printf '%s' "$best_id"
}

# Newest page for a disc filed under the radio name. Falls back to the
# known-good page if the lookup yields nothing.
newest_by_product() {
  local product="$1" prefix="$2" fallback="$3" best
  best="$(curl -sL -A "$UA" "$BASE/support/firmware_driver/?product=%7C${product}%7C&old=true" \
          | grep -oE 'href="/support/firmware_driver/[0-9]+/"' \
          | grep -oE '[0-9]+' | sort -nu | best_of_ids "$prefix" || true)"
  printf '%s' "${best:-$fallback}"
}

download_installer() {
  local src="$1" out_var="$2" label="${3:-$1}"
  local post_id page rel url fname dest spec product prefix fallback
  case "$src" in
    ID:*) post_id="${src#ID:}" ;;                     # pinned page
    P:*)                                              # disc filed by radio name
      spec="${src#P:}"
      product="${spec%%~*}"; spec="${spec#*~}"
      prefix="${spec%%~*}"; fallback="${spec##*~}"
      post_id="$(newest_by_product "$product" "$prefix" "$fallback")" ;;
    *)    post_id="$(newest_post_id "$src")" || true ;;
  esac
  [[ -n "$post_id" ]] || { warn "$label: no download page found on icomjapan.com"; return 1; }

  page="$BASE/support/firmware_driver/$post_id/"
  rel="$(curl -sL -A "$UA" "$page" \
         | grep -oE "/api/download\.php\?post_id=[0-9]+&fl=[A-Za-z0-9+/=]+" | head -1)"
  [[ -n "$rel" ]] || { warn "$label: download link not present on $page"; return 1; }

  fname="$(printf '%s' "${rel#*&fl=}" | base64 -d 2>/dev/null \
           | sed 's/%2F/\//g; s|.*/||')"
  [[ -n "$fname" ]] || fname="${src##*:}.zip"
  dest="$CACHE_DIR/$fname"

  if [[ -s "$dest" ]]; then
    ok "cached $fname"
  else
    log "$label: downloading $fname"
    curl -# -fL -A "$UA" -e "$page" -o "$dest.part" "$BASE$rel" || {
      rm -f "$dest.part"; warn "$label: download failed"; return 1; }
    mv "$dest.part" "$dest"
    ok "$(du -h "$dest" | cut -f1) $fname"
  fi
  printf -v "$out_var" '%s' "$dest"
}

# Find setup.exe for a model, either from a downloaded zip or a local copy.
find_setup_exe() {
  local zip="$1" key="$2" cs="$3" out_var="$4"
  local target="$WORK_DIR/$key" found=""
  mkdir -p "$target"

  if [[ -n "$zip" && -s "$zip" ]]; then
    unzip -qo "$zip" -d "$target" 2>/dev/null || true
    found="$(find "$target" -maxdepth 4 -iname 'setup.exe' | head -1)"
  fi

  # Local fallback: any folder or zip under $LOCAL_SRC whose setup.ini names
  # this CS program, else a name match on the directory.
  if [[ -z "$found" && -d "$LOCAL_SRC" ]]; then
    # Icom is inconsistent about the separator in setup.ini: the CS-80/880 CD
    # writes AppName=CS-80/880 while the install dir is CS-80-880. Accept
    # either character in every position.
    local ini pat
    pat="^AppName=${cs//-/[-\/]}"
    while IFS= read -r ini; do
      if grep -qiE "$pat" "$ini" 2>/dev/null; then
        found="$(dirname "$ini")/setup.exe"
        [[ -f "$found" ]] && break || found=""
      fi
    done < <(find "$LOCAL_SRC" -maxdepth 4 -iname 'setup.ini' 2>/dev/null)

    if [[ -z "$found" ]]; then
      local cand
      cand="$(find "$LOCAL_SRC" -maxdepth 2 -type d -iname "*${key}*" | head -1)"
      [[ -n "$cand" ]] && found="$(find "$cand" -maxdepth 3 -iname 'setup.exe' | head -1)"
    fi
    if [[ -z "$found" ]]; then
      local z
      z="$(find "$LOCAL_SRC" -maxdepth 2 -iname "*${key}*.zip" | head -1)"
      if [[ -n "$z" ]]; then
        unzip -qo "$z" -d "$target" 2>/dev/null || true
        found="$(find "$target" -maxdepth 4 -iname 'setup.exe' | head -1)"
      fi
    fi
  fi

  [[ -n "$found" ]] || return 1
  printf -v "$out_var" '%s' "$found"
}

# Run an installer. On a PC that is simply Wine, waited on until it exits.
#
# On arm64 it also watches for the Box64 spin failure: some InstallShield
# packages peg a core forever and never draw a window. If that happens the
# installer is killed and retried on the other backend, so a user never has
# to know which engine a given disc needs.
run_installer() {
  local cs="$1" exe="$2" dir hint
  dir="$(dirname "$exe")"
  hint="$(find "$dir" -maxdepth 1 -iname 'password.txt' | head -1)"
  if [[ -n "$hint" ]]; then
    warn "$cs setup ships a note that may be needed during setup (serial/ID):"
    sed 's/^/       /' "$hint" >&2
  fi

  # An empty backend means "plain Wine, leave HODLL alone".
  local backends=("")
  [[ "$ARCH" == arm64 ]] && backends=("$INSTALLER_HODLL" "$FALLBACK_HODLL")

  local backend
  for backend in "${backends[@]}"; do
    log "$cs: running installer (accept the defaults so it lands in C:\\Icom\\$cs)"
    ( cd "$dir" || exit 1
      if [[ -n "$backend" ]]; then export HODLL="$backend"; fi
      setsid wine "$(basename "$exe")" >/dev/null 2>&1 </dev/null & )

    # Give it time to start, then decide: progressing, or spinning uselessly?
    local waited=0 pid="" c1 c2 busy
    while ((waited < 60)); do
      sleep 5; waited=$((waited + 5))
      # "|| true": pgrep exits 1 while nothing matches, which under
      # "set -e -o pipefail" would end the whole script without a word.
      pid="$(pgrep -x setup.exe | head -1 || true)"
      [[ -n "$pid" ]] && break
    done
    if [[ -z "$pid" ]]; then
      return 0                       # finished (or never started) -- caller checks
    fi

    # No emulator, no spin failure: on a PC a busy installer is just working,
    # and there is no second backend to fall back to anyway.
    if [[ -z "$backend" ]]; then
      wait_for_installer "$pid"
      return 0
    fi

    c1="$(awk '{print $14+$15}' "/proc/$pid/stat" 2>/dev/null || echo 0)"
    sleep 10
    c2="$(awk '{print $14+$15}' "/proc/$pid/stat" 2>/dev/null || echo 0)"
    busy=$(( c2 - c1 ))               # jiffies of CPU burned in 10s; 1000 = one core flat out

    if (( busy < 700 )); then
      wait_for_installer "$pid"       # healthy: sitting in its wizard
      return 0
    fi

    pkill -x setup.exe 2>/dev/null; sleep 2
    if [[ "$backend" == "$FALLBACK_HODLL" ]]; then
      warn "$cs: installer spun on both backends; giving up on this one"
      return 1
    fi
    warn "$cs: installer spun at 100% CPU under ${backend%%.*}; retrying with ${FALLBACK_HODLL%%.*}"
  done
}

# Block until the installer exits, so the script does not race ahead of it.
wait_for_installer() {
  local pid="$1"
  while kill -0 "$pid" 2>/dev/null; do sleep 5; done
}

installed_dir() {
  local cs="$1" root hit
  for root in "${ICOM_ROOTS[@]}"; do
    [[ -d "$root" ]] || continue
    hit="$(find "$root" -maxdepth 1 -iname "$cs" -type d 2>/dev/null | head -1)"
    [[ -n "$hit" ]] && { printf '%s' "$hit"; return 0; }
  done
  # Non-CS utilities (the ID-RP3 one, for instance) choose their own folder
  # name, so fall back to a loose match on the model number.
  for root in "${ICOM_ROOTS[@]}"; do
    [[ -d "$root" ]] || continue
    hit="$(find "$root" -maxdepth 1 -iname "*${cs#CS-}*" -type d 2>/dev/null | head -1)"
    [[ -n "$hit" ]] && { printf '%s' "$hit"; return 0; }
  done
  printf ''
}

make_icon() {
  local cs="$1" exe="$2" out="$ICONS_DIR/$cs.png" raw biggest
  [[ -s "$out" ]] && return 0
  raw="$WORK_DIR/icon_$cs"; mkdir -p "$raw"
  wrestool -x -t14 -o "$raw" "$exe" >/dev/null 2>&1 || return 0
  compgen -G "$raw/*.ico" >/dev/null || return 0
  icotool -x -o "$raw" "$raw"/*.ico >/dev/null 2>&1 || true
  biggest="$(find "$raw" -iname '*.png' -printf '%s %p\n' 2>/dev/null \
             | sort -rn | head -1 | cut -d' ' -f2-)"
  [[ -n "$biggest" ]] && cp "$biggest" "$out"
}

make_desktop_entry() {
  local radio="$1" cs="$2" exe="$3"
  cat > "$APPS_DIR/icom-$cs.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Icom $cs
Comment=Icom $cs cloning software for $radio (Wine, ~/.wine-icom)
Exec=$BIN_DIR/icom-cs $cs %f
Icon=$ICONS_DIR/$cs.png
Categories=Icom;
MimeType=application/x-icom-icf;
StartupNotify=true
StartupWMClass=$(basename "$exe" | tr '[:upper:]' '[:lower:]')
EOF
}

make_wrapper() {
  {
    cat <<'EOF'
#!/bin/bash
# Launch an Icom cloning program from the ~/.wine-icom prefix.
# Usage: icom-cs CS-705 [file.icf]   (no argument: list installed programs)
export WINEPREFIX="$HOME/.wine-icom"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree=d}"   # never offer Wine Mono
# Hangover backend selection -- only meaningful on arm64 (Raspberry Pi).
case "$(uname -m)" in
  aarch64|arm64) export HODLL="${HODLL:-wowbox64.dll}" ;;
esac

# Re-point COM1..COM4 at the serial adapters attached right now, so plugging
# the cloning cable in after install needs no reinstall and no reboot.
EOF
    printf '%s\n' "$PORT_MAPPER" 'icom_map_ports'
    cat <<'EOF'

# Older packages install to C:\Icom, newer ones to C:\Program Files (x86)\Icom.
C="$WINEPREFIX/drive_c"
ROOTS="$C/Icom
$C/Program Files (x86)/Icom
$C/Program Files/Icom"

list_all() {
  echo "$ROOTS" | while IFS= read -r r; do
    [ -d "$r" ] && ls "$r"
  done | sort -u
}

if [ -z "$1" ]; then list_all; exit 0; fi
name=$(echo "$1" | tr '[:lower:]' '[:upper:]'); shift
case "$name" in CS-*) ;; CS*) name="CS-${name#CS}" ;; *) name="CS-$name" ;; esac

dir=""
while IFS= read -r r; do
  if [ -d "$r/$name" ]; then dir="$r/$name"; break; fi
done <<EOT
$ROOTS
EOT

exe=""
[ -n "$dir" ] && exe=$(ls "$dir"/*.exe 2>/dev/null | head -n1)
[ -n "$exe" ] || { echo "icom-cs: '$name' not installed. Available:" >&2; list_all >&2; exit 1; }
# Hangover prints "wrong page size, expect problems" on any non-4K kernel.
# With the Box64 backend that prediction does not hold, and the noise makes
# a normal launch look broken, so filter those two lines only. (On a PC the
# filter simply never matches.)
cd "$dir" || exit 1

# The older CS programs are Delphi applications, which keep an invisible,
# zero-size "owner" window behind their real one. Newer Wine hands that window
# to the desktop with a title bar, and a compositor that enforces a minimum
# window size (labwc on Raspberry Pi OS does) then shows it as a small empty
# window in the middle of the screen. It cannot simply be closed or hidden --
# it is the program's taskbar entry -- so park it off-screen instead.
#
# The owner is the X11 "group leader" of the program's windows. Only a small,
# on-screen leader is moved, so where the window is already invisible (1x1, as
# on a PC) nothing happens. $$ is still the program's PID after the exec below,
# so this watcher lasts exactly as long as the program does.
if [ -n "${DISPLAY:-}" ] && command -v xdotool >/dev/null 2>&1 &&
   command -v xprop >/dev/null 2>&1; then
  (
    cls=$(basename "$exe" | tr '[:upper:]' '[:lower:]')
    while kill -0 $$ 2>/dev/null; do
      sleep 2
      for w in $(xdotool search --onlyvisible --class "$cls" 2>/dev/null); do
        lead=$(xprop -id "$w" WM_HINTS 2>/dev/null | sed -n 's/.*group leader: //p')
        [ -n "$lead" ] || continue
        WIDTH=0 HEIGHT=0 X=-1
        eval "$(xdotool getwindowgeometry --shell "$lead" 2>/dev/null)"
        if [ "$WIDTH" -gt 1 ] && [ "$WIDTH" -le 160 ] &&
           [ "$HEIGHT" -le 100 ] && [ "$X" -ge 0 ]; then
          xdotool windowmove "$lead" -400 -400
        fi
      done
    done
  ) >/dev/null 2>&1 &
fi

exec wine "$exe" "$@" 2> >(grep -vE "wrong page size|wiki/Page-Size" >&2)
EOF
  } > "$BIN_DIR/icom-cs"
  chmod +x "$BIN_DIR/icom-cs"
}

main() {
  if [[ "${1:-}" == "--list" || "${1:-}" == "-l" ]]; then show_list; exit 0; fi
  if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0
  fi

  preflight

  # Pick the model set first, so nothing is installed before you have chosen:
  # explicit keys for scripted runs, otherwise drive everything from menus.
  local selected=()
  if (($# > 0)); then
    local want e key
    for want in "$@"; do
      local found=""
      for e in "${MODELS[@]}"; do
        IFS='|' read -r key _ _ _ <<< "$e"
        [[ "${want,,}" == "$key" ]] && { selected+=("$e"); found=1; break; }
      done
      [[ -n "$found" ]] || warn "unknown model '$want' (try --list)"
    done
    ((${#selected[@]})) || die "nothing to do"
  else
    [[ -t 0 ]] || die "no model keys given and no terminal for the menu (try --list)"
    main_menu || { echo; log "Nothing to do."; exit 0; }
    selected=("${CHOSEN[@]}")
  fi

  # The installers are graphical wizards and their output is discarded, so
  # without a display they would just fail silently. Stop here with a reason.
  [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] ||
    die "no graphical session found. Run this in a terminal on the machine's own desktop (or a VNC/remote-desktop session), not over plain SSH or on a text console -- the Icom installers open setup windows you have to click through."

  install_packages
  init_prefix
  make_wrapper

  local done_list=() skipped=()
  # Initialised, not merely declared: under `set -u` a declared-but-unset
  # local still aborts the script when referenced.
  local e="" key="" radio="" cs="" slug="" zip="" exe="" dir=""

  for e in "${selected[@]}"; do
    IFS='|' read -r key radio cs slug <<< "$e"
    echo
    # No skip-if-installed check here: you selected it, so it gets installed.
    # The menu shows what is already present and leaves those unticked, so a
    # tick on an installed program is a deliberate reinstall/upgrade.
    if [[ -n "$(installed_dir "$cs")" ]]; then
      log "$cs ($radio) is installed; reinstalling"
    fi

    # Only a full-installer model is fetched up front. For an updater model
    # the base must come from the CD copy first, so nothing is downloaded
    # until that is in place.
    zip=""
    case "$slug" in
      CD|UPD:*) ;;
      *)        download_installer "$slug" zip "$cs" || true ;;
    esac

    if ! find_setup_exe "$zip" "$key" "$cs" exe; then
      case "$slug" in
        UPD:*) skipped+=("$cs ($radio) - Icom publishes only an updater; copy the CD installer into $LOCAL_SRC") ;;
        CD)    skipped+=("$cs ($radio) - CD-only, not found in $LOCAL_SRC") ;;
        *)     skipped+=("$cs ($radio) - no installer obtained") ;;
      esac
      continue
    fi

    run_installer "$cs" "$exe"

    # Base is in from CD; now apply Icom's published updater on top.
    if [[ "$slug" == UPD:* && -n "$(installed_dir "$cs")" ]]; then
      local upd_zip="" upd_exe
      if download_installer "${slug#UPD:}" upd_zip "$cs updater"; then
        local upd_dir="$WORK_DIR/${key}_upd"
        mkdir -p "$upd_dir"
        unzip -qo "$upd_zip" -d "$upd_dir" 2>/dev/null || true
        upd_exe="$(find "$upd_dir" -maxdepth 3 -iname '*.exe' | head -1)"
        if [[ -n "$upd_exe" ]]; then
          log "$cs: applying Icom updater $(basename "$upd_exe")"
          ( cd "$(dirname "$upd_exe")" || exit 1
            if [[ "$ARCH" == arm64 ]]; then export HODLL="$INSTALLER_HODLL"; fi
            wine "$(basename "$upd_exe")" ) || true
        fi
      fi
    fi

    dir="$(installed_dir "$cs")"
    if [[ -z "$dir" ]]; then
      skipped+=("$cs ($radio) - setup finished but no install directory appeared")
      continue
    fi
    ok "$cs installed in ${dir#"$WINEPREFIX_DIR/drive_c/"}"
    add_launcher "$radio" "$cs" "$dir"
    done_list+=("$cs")
  done

  # Icons and menu entries for everything present, not just what was just
  # installed, so the menu always reflects reality.
  echo
  refresh_launchers

  echo
  log "Installed in $WINEPREFIX_DIR:"
  printf '%s' "$(installed_report)"
  echo
  log "Run with:  icom-cs CS-705 [file.icf]     (or from the applications menu)"

  if ((${#skipped[@]})); then
    echo
    warn "Not installed:"
    printf '       %s\n' "${skipped[@]}" >&2
    echo
    warn "Icom publishes nothing for CS-92 and CS-2820, and only an updater for"
    warn "CS-7100 - that software shipped on CD. Copy the installer folder or"
    warn "zip into $LOCAL_SRC and re-run; CS-7100 then"
    warn "gets Icom's updater applied on top automatically."
  fi
}

main "$@"
