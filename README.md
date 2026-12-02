# icom-linux

Run Icom's Windows-only CS-xx radio programming ("cloning") software on Linux.

`install-icom-cs.sh` downloads the installers from Icom's website, runs them
under Wine in a dedicated prefix (`~/.wine-icom`), and adds a launcher and
menu entry for each program.

![CS-2820, CS-705, CS-5200 and CS-9700 running on a Raspberry Pi desktop, with the Icom entry in the applications menu](screenshots/rpi-screen.png)

*Four CS programs running on a Raspberry Pi 5, with the "Icom" entry in the
applications menu.*

## Supported systems

| System | How the Windows programs run |
|---|---|
| Raspberry Pi 5, 64-bit Raspberry Pi OS (arm64) | [Hangover](https://github.com/AndreRH/hangover): ARM-native Wine with Box64/FEX x86 emulation |
| Debian PC (amd64, or 32-bit i386) | Debian's own Wine, no emulation |

Developed on Debian 13 (trixie). Nothing has to be installed beforehand: the
script installs everything it needs itself, including Wine. On the Pi that
means downloading Hangover from its GitHub releases (about 300 MB), which is
also published for Debian 12 and recent Ubuntu releases.

Tested on:

- Raspberry Pi 5, Raspberry Pi OS (Debian 13), default desktop (labwc, Wayland)
- PC (amd64), Debian 13, KDE Plasma 6 on X11

## Usage

> **Run the script in a terminal on the machine's own desktop, with the
> graphical interface running.** Wine and each Icom installer open setup
> windows that you have to click through by hand. Over plain SSH or on a text
> console there is nowhere for those windows to appear, and the script stops
> with an error. A VNC or remote-desktop session of the machine works too.

Both X11 and Wayland desktops are fine. Wine draws through X11, so on a
Wayland desktop it goes through XWayland, which the usual desktops (including
Raspberry Pi OS) start automatically. A Wayland session with no XWayland at
all is untested: Wine would fall back to its newer native Wayland driver.

Run it as your normal user, **not** with `sudo`. Everything is installed into
your home directory, and the script asks for `sudo` itself when it needs to
install packages.

The quickest way is to run it straight from GitHub, with nothing to download
first:

```sh
bash <(wget -qO- https://raw.githubusercontent.com/audric/icom-linux/main/install-icom-cs.sh)
```

Or, from a copy of this repository:

```sh
./install-icom-cs.sh
```

A menu lets you tick the programs to install. For every program you selected, the Icom setup wizard opens in turn: click
through it and accept the default install location. The script waits for each
wizard to close before starting the next.

Afterwards, start a program from the "Icom" entry in the applications menu.

Any window manager should do, but where the programs show up depends on the
desktop. Desktops with a classic applications menu (Raspberry Pi desktop, KDE,
XFCE, LXQt, MATE, Cinnamon) get the "Icom" submenu. GNOME has no submenus, so
look for "Icom CS-705" and so on in the app grid or search. With a bare window
manager and no menu, run `icom-cs CS-705` in a terminal (`icom-cs` alone lists
what is installed).

## Installer screenshots

The main menu:

![Main menu](screenshots/menu-main.png)

Choosing what to install. Programs that are already installed are shown as
such and left unticked; ticking one reinstalls it.

![Model selection](screenshots/menu-models.png)

What is installed now:

![Installed programs](screenshots/menu-installed.png)

Which device each COM port points to, and whether an Icom radio was recognised:

![COM port mapping](screenshots/menu-ports.png)

## Supported software

| Source | Models |
|---|---|
| Downloaded from Icom | ID-31 PLUS, IC-50, ID-51 PLUS, ID-51 PLUS2, ID-52, ID-52A PLUS, IC-705, ID-880, ID-905, ID-4100, ID-5100, ID-5200, IC-9700, ID-RP3 repeater utility |
| Your CD copy, then Icom's updater | IC-7100 |
| Your CD copy only | IC-92, IC-2820 |

For the CD-only models, put the installer folder or zip in `~/Icom` (or set
`ICOM_SRC`) before running the script.

## Serial ports

The cloning cable is mapped to `COM1` (further USB serial adapters to
`COM2`–`COM4`) each time a program is launched, so you can plug it in after
installing. Your user must be in the `dialout` group:

```sh
sudo usermod -aG dialout "$USER"    # then log out and back in
```

The "Detect and show COM ports" entry in the installer's menu shows what is
attached to each port. A radio connected with its own USB cable (an ID-52 PLUS
or IC-705, for example) is recognised by model and serial number. A radio on a
plain cloning cable cannot be identified, because only the cable's chip is
visible to the computer; the port still works.

## License

The script and this documentation are released under the [MIT License](LICENSE).

## Notes

This project is not affiliated with Icom. The cloning software is Icom's and
is downloaded from icomjapan.com under Icom's own licence terms.
