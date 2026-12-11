# icom-linux

Run Icom's Windows-only CS-xx radio programming ("cloning") software on Linux.

![Icom CS cloning software graphical installer](screenshots/main.png)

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

## Usage

Run this as your normal user, **not** with `sudo`, in a terminal on the
machine's own desktop (or a VNC/remote-desktop session). Wine and each Icom
installer open setup windows you have to click through — over plain SSH or on
a text console there is nowhere for them to appear.

```sh
bash <(wget -qO- https://raw.githubusercontent.com/audric/icom-linux/main/install-icom-cs.sh)
```

Nothing needs to be installed first. The launcher installs `python3-tk` if
needed, then opens the window.

Tick the programs you want and click **Install selected**. The Icom setup
wizard opens for each one in turn — accept the default install location and
click through. The installer waits for each wizard to close before starting
the next.

Once installed, programs appear under the **Icom** entry in the applications
menu. Desktops with a classic applications menu (Raspberry Pi desktop, KDE,
XFCE, LXQt, MATE, Cinnamon) get the "Icom" submenu. GNOME has no submenus,
so look for "Icom CS-705" and so on in the app grid or search. With a bare
window manager and no menu, run `icom-cs CS-705` in a terminal (`icom-cs`
alone lists what is installed).

## Supported software

| Source | Models |
|---|---|
| Downloaded from Icom | ID-31 PLUS, IC-50, ID-51 PLUS, ID-51 PLUS2, ID-52, ID-52A PLUS, IC-705, ID-880, ID-905, ID-4100, ID-5100, ID-5200, IC-9700, ID-RP3 repeater utility |
| Your CD copy, then Icom's updater | IC-7100 |
| Your CD copy only | IC-92, IC-2820 |

For the CD-only models, put the installer folder or zip in `~/Icom` (or set
`ICOM_SRC`) before running the installer.

## Serial ports

The cloning cable is mapped to `COM1` (further USB serial adapters to
`COM2`–`COM4`) each time a program is launched, so you can plug it in after
installing. Your user must be in the `dialout` group:

```sh
sudo usermod -aG dialout "$USER"    # then log out and back in
```

The **COM ports** button shows what is attached to each port. A radio connected
with its own USB cable (an ID-52 PLUS or IC-705, for example) is recognised by
model and serial number. A radio on a plain cloning cable cannot be identified,
because only the cable's chip is visible to the computer; the port still works.

## License

Released under the [MIT License](LICENSE).

## Notes

This project is not affiliated with Icom. The cloning software is Icom's and
is downloaded from icomjapan.com under Icom's own licence terms.
