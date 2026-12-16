# icom-linux

Run Icom's Windows-only CS-xx radio programming ("cloning") software on Linux.

![The graphical installer: a list of radios to tick on the left, the installer's output on the right](screenshots/main.png)

*The installer.*

![CS-2820, CS-705, CS-5200 and CS-9700 running on a Raspberry Pi desktop, with the Icom entry in the applications menu](screenshots/rpi-screen.png)

*Four CS programs running on a Raspberry Pi 5, with the "Icom" entry in the
applications menu.*

## Supported systems

| System | How the Windows programs run |
|---|---|
| Raspberry Pi 5, 64-bit Raspberry Pi OS (arm64) | [Hangover](https://github.com/AndreRH/hangover): ARM-native Wine with Box64/FEX x86 emulation |
| Debian PC (amd64, or 32-bit i386) | Debian's own Wine, no emulation |

Developed on Debian 13 (trixie). Nothing has to be installed beforehand: the
installer handles everything itself, including Wine. On the Pi that means
downloading Hangover from its GitHub releases (about 300 MB), which is also
published for Debian 12 and recent Ubuntu releases.

Tested on:

- Raspberry Pi 5, Raspberry Pi OS (Debian 13), default desktop (labwc, Wayland)
- PC (amd64), Debian 13, KDE Plasma 6 on X11

The graphical installer has been tested on both.

## Usage

Run this as your normal user, **not** with `sudo`, in a terminal on the
machine's own desktop (or a VNC/remote-desktop session). Wine and each Icom
installer open setup windows you have to click through — over plain SSH or on
a text console there is nowhere for them to appear.

```sh
bash <(wget -qO- https://raw.githubusercontent.com/audric/icom-linux/main/install-icom-cs.sh)
```

The script installs `python3-tk` if it is missing, then opens the window.
There is no menu entry for the installer itself: run the same command again
whenever you want it back, to add a program or remove one.

Both X11 and Wayland desktops are fine. The window and Wine draw through X11,
so on a Wayland desktop they go through XWayland, which the usual desktops
(including Raspberry Pi OS) start automatically.

### Installing

Tick the programs you want and click **Install selected**. Click a row or
press space to tick it. When packages have to be installed, a dialog asks for
your password (the same one `sudo` asks for).

The Icom setup wizard then opens for each program in turn — accept the default
install location and click through. The installer waits for each wizard to
close before starting the next. **Cancel** stops the run and closes the wizard
that is open.

Programs already present are marked "installed". Ticking one of those
reinstalls it, which is how you take a newer release from Icom.

### Running the programs

Once installed, programs appear under the **Icom** entry in the applications
menu. Desktops with a classic applications menu (Raspberry Pi desktop, KDE,
XFCE, LXQt, MATE, Cinnamon) get the "Icom" submenu. GNOME has no submenus,
so look for "Icom CS-705" and so on in the app grid or search. With a bare
window manager and no menu, run `icom-cs CS-705` in a terminal (`icom-cs`
alone lists what is installed). A file can be given too:
`icom-cs CS-705 myradio.icf`.

### Uninstalling

Right-click a program in the list and choose **Uninstall**. That removes the
program, its menu entry and its icon.

To remove everything, delete the Wine prefix and the launchers:

```sh
rm -rf ~/.wine-icom ~/.local/share/icom-cs ~/.cache/icom-cs \
       ~/.local/share/icons/icom-cs ~/.local/bin/icom-cs \
       ~/.local/share/applications/icom-*.desktop \
       ~/.local/share/desktop-directories/[Ii]com.directory \
       ~/.config/menus/applications-merged/icom.menu
```

Wine itself (or Hangover) is an ordinary system package and stays until you
remove it with `apt`.

### From a copy of this repository, or without the window

```sh
./install-icom-cs.sh                 # the window
./install-icom-cs.sh 705 9700        # install just those, no window
./install-icom-cs.sh --list          # the supported models and their keys
```

`icom-cs-gui.py` has to stay next to `install-icom-cs.sh`. The Icom setup
wizards still open when you install without the window, so a desktop is needed
either way.

### Where things are kept

| Path | What |
|---|---|
| `~/.wine-icom` | The Wine prefix holding the installed programs |
| `~/.local/bin/icom-cs` | The launcher the menu entries use |
| `~/.local/share/icom-cs` | The installer's own copy, when run straight from GitHub |
| `~/.cache/icom-cs` | Installers downloaded from Icom, kept so a reinstall does not fetch them again |
| `~/Icom` | Where you put your own CD copies (see below) |

## Supported software

| Source | Models |
|---|---|
| Downloaded from Icom | ID-31 PLUS, IC-50, ID-51 PLUS, ID-51 PLUS2, ID-52, ID-52A PLUS, IC-705, ID-880, ID-905, ID-4100, ID-5100, ID-5200, IC-9700, ID-RP3 repeater utility |
| Your CD copy, then Icom's updater | IC-7100 |
| Your CD copy only | IC-92, IC-2820 |

For the models that need your CD copy (IC-7100 included), put the installer
folder or zip in `~/Icom` (or set `ICOM_SRC`) before running the installer.

## Serial ports

The cloning cable is mapped to `COM1` (further USB serial adapters to
`COM2`–`COM4`) each time a program is launched, so you can plug it in after
installing. Your user must be in the `dialout` group:

```sh
sudo usermod -aG dialout "$USER"    # then log out and back in
```

The **COM ports** button redoes that mapping and shows what is attached to
each port. A radio connected with its own USB cable (an ID-52A PLUS or IC-705,
for example) is recognised by model and serial number. A radio on a plain
cloning cable cannot be identified, because only the cable's chip is visible
to the computer; the port still works.

The **Search...** button in the programs' own COM port window finds radios by
USB ID rather than by trying the ports, and Wine does not provide that list.
The launcher fills it in for Icom radios connected with their own USB cable.
Connect the radio and turn it on *before* starting the program. Search is known
to work with the ID-52A PLUS, and should with the IC-50 and ID-52. It does not
work in CS-705, and is untested in CS-9700. Whenever Search finds nothing,
choose the port by hand: `COM1` unless several adapters are attached.

## License

Released under the [MIT License](LICENSE).

## Notes

This project is not affiliated with Icom. The cloning software is Icom's and
is downloaded from icomjapan.com under Icom's own licence terms.
