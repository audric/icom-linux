#!/usr/bin/env python3
"""
Icom CS cloning-software installer — graphical front-end.

Requires: python3-tk  (apt-get install python3-tk)
Drives:   install-icom-cs.sh  (must live in the same directory as this script)

Usage:
    python3 icom-cs-gui.py
"""

import os
import re
import shutil
import subprocess
import threading
import tkinter as tk
from tkinter import font as tkfont
from tkinter import messagebox
from tkinter import ttk

# ---------------------------------------------------------------------------
# Model table — mirrors MODELS in install-icom-cs.sh.
# (key, radio, cs-program, source-type)
# ---------------------------------------------------------------------------
MODELS = [
    ("31plus",  "ID-31 PLUS",   "CS-31PLUS",  "download"),
    ("50",      "IC-50",        "CS-50",       "download"),
    ("51",      "ID-51 PLUS",   "CS-51PLUS",   "download"),
    ("51plus2", "ID-51 PLUS2",  "CS-51PLUS2",  "download"),
    ("52",      "ID-52",        "CS-52",        "download"),
    ("52plus",  "ID-52A PLUS",  "CS-52PLUS",   "download"),
    ("92",      "IC-92",        "CS-92",        "CD only"),
    ("705",     "IC-705",       "CS-705",       "download"),
    ("880",     "ID-880",       "CS-80-880",   "download"),
    ("905",     "ID-905",       "CS-905",       "download"),
    ("2820",    "IC-2820",      "CS-2820",      "CD only"),
    ("4100",    "ID-4100",      "CS-4100",      "download"),
    ("5100",    "ID-5100",      "CS-5100",      "download"),
    ("5200",    "ID-5200",      "CS-5200",      "download"),
    ("7100",    "IC-7100",      "CS-7100",      "CD + updater"),
    ("9700",    "IC-9700",      "CS-9700",      "download"),
    ("rp3",     "ID-RP3 rptr",  "ID-RP3",       "download"),
]

WINEPREFIX = os.path.expanduser("~/.wine-icom")
ICOM_ROOTS = [
    os.path.join(WINEPREFIX, "drive_c", "Icom"),
    os.path.join(WINEPREFIX, "drive_c", "Program Files (x86)", "Icom"),
    os.path.join(WINEPREFIX, "drive_c", "Program Files", "Icom"),
]

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                      "install-icom-cs.sh")

# ---------------------------------------------------------------------------
# Colours
# ---------------------------------------------------------------------------
ICOM_RED  = "#cc0000"
BG        = "#1e1e1e"
BG2       = "#252525"
FG        = "#ececec"
FG_DIM    = "#888888"
SEL_BG    = "#2d4a6e"
SEL_FG    = "#ffffff"
HDR_BG    = "#161616"
LOG_BG    = "#141414"
LOG_FG    = "#d4d4d4"
LOG_OK    = "#4ec94e"
LOG_WARN  = "#e5c07b"
LOG_ERR   = "#e06c75"
LOG_HEAD  = "#61afef"
BTN_BG    = "#2e2e2e"
BTN_FG    = FG
BTN_ACT   = "#3a3a3a"
BORDER    = "#3a3a3a"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def is_installed(cs: str) -> bool:
    return installed_dir(cs) is not None


def installed_dir(cs: str) -> str | None:
    """Return the installation directory for a CS program, or None."""
    for root in ICOM_ROOTS:
        path = os.path.join(root, cs)
        if os.path.isdir(path):
            return path
    # loose match for non-CS utilities
    stem = cs[3:] if cs.upper().startswith("CS-") else cs
    for root in ICOM_ROOTS:
        try:
            for entry in os.listdir(root):
                if stem.upper() in entry.upper() and \
                        os.path.isdir(os.path.join(root, entry)):
                    return os.path.join(root, entry)
        except FileNotFoundError:
            pass
    return None


def script_exists() -> bool:
    return os.path.isfile(SCRIPT) and os.access(SCRIPT, os.X_OK)


_ANSI = re.compile(r'\x1b\[[0-9;]*m')

def strip_ansi(text: str) -> str:
    return _ANSI.sub('', text)


# ---------------------------------------------------------------------------
# ttk style
# ---------------------------------------------------------------------------

def _apply_style(root: tk.Tk):
    style = ttk.Style(root)
    style.theme_use("clam")

    # General
    style.configure(".",
        background=BG, foreground=FG,
        bordercolor=BORDER, darkcolor=BG, lightcolor=BG,
        troughcolor=BG2, focuscolor=ICOM_RED,
        selectbackground=SEL_BG, selectforeground=SEL_FG,
        fieldbackground=BG2, font=("DejaVu Sans", 10))

    # Treeview
    style.configure("Treeview",
        background=BG2, foreground=FG,
        fieldbackground=BG2, rowheight=26,
        borderwidth=0, relief="flat")
    style.configure("Treeview.Heading",
        background=HDR_BG, foreground=FG_DIM,
        relief="flat", borderwidth=0,
        font=("DejaVu Sans", 9, "bold"))
    style.map("Treeview",
        background=[("selected", SEL_BG)],
        foreground=[("selected", SEL_FG)])
    style.map("Treeview.Heading",
        background=[("active", HDR_BG)])

    # Scrollbar — slim and unobtrusive
    style.configure("Vertical.TScrollbar",
        gripcount=0, background=BG2, darkcolor=BG2, lightcolor=BG2,
        troughcolor=BG, bordercolor=BG, arrowcolor=FG_DIM, arrowsize=12,
        width=10)
    style.map("Vertical.TScrollbar",
        background=[("active", BORDER), ("!active", BG2)])

    # Buttons
    style.configure("TButton",
        background=BTN_BG, foreground=BTN_FG,
        borderwidth=0, relief="flat", padding=(10, 5),
        font=("DejaVu Sans", 10))
    style.map("TButton",
        background=[("active", BTN_ACT), ("disabled", BG2)],
        foreground=[("disabled", FG_DIM)])

    # Primary (red) button
    style.configure("Primary.TButton",
        background=ICOM_RED, foreground="white",
        font=("DejaVu Sans", 10, "bold"), padding=(14, 6))
    style.map("Primary.TButton",
        background=[("active", "#aa0000"), ("disabled", "#6a0000")],
        foreground=[("disabled", "#aaaaaa")])

    # Separator
    style.configure("TSeparator", background=BORDER)

    # Panedwindow sash
    style.configure("TPanedwindow", background=BORDER)


# ---------------------------------------------------------------------------
# Main window
# ---------------------------------------------------------------------------

class App(tk.Tk):

    def __init__(self):
        super().__init__()
        self.title("Icom CS cloning software")
        self.configure(bg=BG)
        self.minsize(860, 540)
        self.geometry("1000x640")

        self._job     = None
        self._running = False
        # iid -> (key, BooleanVar)
        self._items: dict[str, tuple[str, tk.BooleanVar]] = {}

        _apply_style(self)
        self._setup_fonts()
        self._build_ui()
        self._refresh_rows()

        self.protocol("WM_DELETE_WINDOW", self._on_close)

    # ------------------------------------------------------------------
    # Fonts
    # ------------------------------------------------------------------

    def _setup_fonts(self):
        self.fn      = tkfont.Font(family="DejaVu Sans", size=10)
        self.fn_b    = tkfont.Font(family="DejaVu Sans", size=10, weight="bold")
        self.fn_hd   = tkfont.Font(family="DejaVu Sans", size=12, weight="bold")
        self.fn_mono = tkfont.Font(family="DejaVu Sans Mono", size=9)

    # ------------------------------------------------------------------
    # UI
    # ------------------------------------------------------------------

    def _build_ui(self):
        # ---- header ---------------------------------------------------
        hdr = tk.Frame(self, bg=HDR_BG)
        hdr.pack(fill=tk.X)

        tk.Label(hdr, text="Icom CS cloning software",
                 font=self.fn_hd, bg=HDR_BG, fg=ICOM_RED,
                 padx=14, pady=10).pack(side=tk.LEFT)

        ttk.Separator(self, orient=tk.HORIZONTAL).pack(fill=tk.X)

        # ---- main paned area ------------------------------------------
        pane = ttk.PanedWindow(self, orient=tk.HORIZONTAL)
        pane.pack(fill=tk.BOTH, expand=True, padx=12, pady=10)

        # left panel
        left = tk.Frame(pane, bg=BG)
        pane.add(left, weight=1)

        tk.Label(left, text="Select software to install",
                 font=self.fn_b, bg=BG, fg=FG,
                 anchor="w").pack(fill=tk.X, pady=(0, 6))

        self._build_tree(left)

        sel_row = tk.Frame(left, bg=BG)
        sel_row.pack(fill=tk.X, pady=(6, 0))
        ttk.Button(sel_row, text="Select all",
                   command=self._select_all).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Button(sel_row, text="Select none",
                   command=self._select_none).pack(side=tk.LEFT)

        # right panel
        right = tk.Frame(pane, bg=BG)
        pane.add(right, weight=1)

        tk.Label(right, text="Output",
                 font=self.fn_b, bg=BG, fg=FG,
                 anchor="w").pack(fill=tk.X, pady=(0, 6))

        self._build_log(right)

        # ---- separator + toolbar --------------------------------------
        ttk.Separator(self, orient=tk.HORIZONTAL).pack(fill=tk.X)

        bar = tk.Frame(self, bg=HDR_BG, pady=8)
        bar.pack(fill=tk.X, padx=12)

        self._btn_install = ttk.Button(
            bar, text="Install selected", style="Primary.TButton",
            command=self._run_install)
        self._btn_install.pack(side=tk.LEFT, padx=(0, 8))

        ttk.Button(bar, text="Show installed",
                   command=self._show_installed).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Button(bar, text="COM ports",
                   command=self._show_ports).pack(side=tk.LEFT)

        ttk.Button(bar, text="Quit",
                   command=self._on_close).pack(side=tk.RIGHT)

        self._btn_cancel = ttk.Button(
            bar, text="Cancel", command=self._cancel, state=tk.DISABLED)
        self._btn_cancel.pack(side=tk.RIGHT, padx=(0, 8))

        # ---- status bar -----------------------------------------------
        ttk.Separator(self, orient=tk.HORIZONTAL).pack(fill=tk.X)

        sb = tk.Frame(self, bg=HDR_BG)
        sb.pack(fill=tk.X)
        self._status_var = tk.StringVar(value="Ready.")
        tk.Label(sb, textvariable=self._status_var,
                 font=self.fn, bg=HDR_BG, fg=FG_DIM,
                 anchor="w", padx=10, pady=4).pack(side=tk.LEFT)

    # ------------------------------------------------------------------
    # Model list (Treeview)
    # ------------------------------------------------------------------

    def _build_tree(self, parent):
        frame = tk.Frame(parent, bg=BG)
        frame.pack(fill=tk.BOTH, expand=True)

        cols = ("radio", "program", "source", "status")
        self._tree = ttk.Treeview(frame, columns=cols, show="headings",
                                  selectmode="none")

        self._tree.heading("radio",   text="Radio")
        self._tree.heading("program", text="Program")
        self._tree.heading("source",  text="Source")
        self._tree.heading("status",  text="")

        self._tree.column("radio",   width=140, minwidth=100, anchor="w")
        self._tree.column("program", width=110, minwidth=90,  anchor="w")
        self._tree.column("source",  width=110, minwidth=90,  anchor="w")
        self._tree.column("status",  width=80,  minwidth=70,  anchor="w", stretch=False)

        sb = ttk.Scrollbar(frame, orient=tk.VERTICAL, command=self._tree.yview)
        self._tree.configure(yscrollcommand=sb.set)
        sb.pack(side=tk.RIGHT, fill=tk.Y)
        self._tree.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)

        # Row tags
        self._tree.tag_configure("checked",   background=BG2)
        self._tree.tag_configure("unchecked", background=BG)
        self._tree.tag_configure("installed", foreground=LOG_OK)

        # Click to toggle
        self._tree.bind("<Button-1>", self._on_tree_click)
        self._tree.bind("<space>",    self._on_tree_space)
        self._tree.bind("<Button-3>", self._on_tree_rightclick)

        # Mouse wheel
        self._tree.bind("<MouseWheel>", lambda e:
            self._tree.yview_scroll(int(-1*(e.delta/120)), "units"))
        self._tree.bind("<Button-4>", lambda e: self._tree.yview_scroll(-1, "units"))
        self._tree.bind("<Button-5>", lambda e: self._tree.yview_scroll( 1, "units"))

    def _check_char(self, checked: bool) -> str:
        return "☑" if checked else "☐"

    def _refresh_rows(self):
        # Remember current check state by key
        prev = {key: var.get() for key, var in
                ((k, v) for k, (_, v) in self._items.items())}

        for iid in self._tree.get_children():
            self._tree.delete(iid)
        self._items.clear()

        for key, radio, cs, source in MODELS:
            installed = is_installed(cs)
            checked   = prev.get(key, False)
            var       = tk.BooleanVar(value=checked)

            tags = ["checked" if checked else "unchecked"]
            if installed:
                tags.append("installed")

            iid = self._tree.insert(
                "", "end",
                values=(
                    f"{self._check_char(checked)}  {radio}",
                    cs,
                    source,
                    "installed" if installed else "",
                ),
                tags=tags)

            self._items[iid] = (key, var)

    def _toggle_item(self, iid: str):
        if iid not in self._items:
            return
        key, var = self._items[iid]
        checked = not var.get()
        var.set(checked)
        _, radio, cs, source = next(
            m for m in MODELS if m[0] == key)
        installed = is_installed(cs)
        tags = ["checked" if checked else "unchecked"]
        if installed:
            tags.append("installed")
        self._tree.item(iid,
            values=(
                f"{self._check_char(checked)}  {radio}",
                cs, source,
                "installed" if installed else "",
            ),
            tags=tags)

    def _on_tree_click(self, event):
        iid = self._tree.identify_row(event.y)
        if iid:
            self._toggle_item(iid)

    def _on_tree_space(self, event):
        for iid in self._tree.focus():
            self._toggle_item(iid)

    def _on_tree_rightclick(self, event):
        iid = self._tree.identify_row(event.y)
        if not iid or iid not in self._items:
            return
        key, _ = self._items[iid]
        _, radio, cs, _ = next(m for m in MODELS if m[0] == key)

        menu = tk.Menu(self, tearoff=0, bg=BG2, fg=FG,
                       activebackground=SEL_BG, activeforeground=SEL_FG,
                       relief=tk.FLAT, bd=0)

        if is_installed(cs):
            menu.add_command(
                label=f"Uninstall {cs}",
                command=lambda: self._uninstall(cs, radio))
        else:
            menu.add_command(label=f"{cs} is not installed", state=tk.DISABLED)

        menu.tk_popup(event.x_root, event.y_root)

    def _uninstall(self, cs: str, radio: str):
        if self._running:
            messagebox.showwarning("Busy",
                                   "An install is in progress. Wait for it to finish.")
            return

        if not messagebox.askokcancel(
                "Uninstall",
                f"Remove {cs} ({radio})?\n\n"
                "This deletes the program directory from the Wine prefix\n"
                "and removes the menu entry and icon."):
            return

        self._log_clear()
        self._log_append(f"==> Uninstalling {cs}\n\n")
        errors = []

        # 1. Program directory
        d = installed_dir(cs)
        if d:
            try:
                shutil.rmtree(d)
                self._log_append(f"  ok removed {d}\n")
            except OSError as e:
                errors.append(str(e))
                self._log_append(f"  !! could not remove {d}: {e}\n")
        else:
            self._log_append(f"  !! directory not found (already removed?)\n")

        # 2. Desktop entry
        desktop = os.path.join(
            os.path.expanduser("~/.local/share/applications"),
            f"icom-{cs}.desktop")
        if os.path.isfile(desktop):
            try:
                os.remove(desktop)
                self._log_append(f"  ok removed {desktop}\n")
            except OSError as e:
                errors.append(str(e))
                self._log_append(f"  !! {e}\n")

        # 3. Icon
        icon = os.path.join(
            os.path.expanduser("~/.local/share/icons/icom-cs"),
            f"{cs}.png")
        if os.path.isfile(icon):
            try:
                os.remove(icon)
                self._log_append(f"  ok removed {icon}\n")
            except OSError as e:
                errors.append(str(e))
                self._log_append(f"  !! {e}\n")

        # 4. Rebuild menu cache
        subprocess.run(
            ["update-desktop-database",
             os.path.expanduser("~/.local/share/applications")],
            capture_output=True)
        for k in ("kbuildsycoca6", "kbuildsycoca5"):
            if shutil.which(k):
                subprocess.run([k], capture_output=True)
                break

        if errors:
            self._status_var.set(f"{cs} uninstalled with errors.")
        else:
            self._log_append(f"\n  ok {cs} uninstalled\n")
            self._status_var.set(f"{cs} uninstalled.")

        self._refresh_rows()

    def _select_all(self):
        for iid in self._tree.get_children():
            key, var = self._items[iid]
            if not var.get():
                self._toggle_item(iid)

    def _select_none(self):
        for iid in self._tree.get_children():
            key, var = self._items[iid]
            if var.get():
                self._toggle_item(iid)

    def _selected_keys(self):
        return [self._items[iid][0]
                for iid in self._tree.get_children()
                if self._items[iid][1].get()]

    # ------------------------------------------------------------------
    # Log
    # ------------------------------------------------------------------

    def _build_log(self, parent):
        frame = tk.Frame(parent, bg=BG)
        frame.pack(fill=tk.BOTH, expand=True)

        self._log = tk.Text(
            frame, font=self.fn_mono, bg=LOG_BG, fg=LOG_FG,
            relief=tk.FLAT, wrap=tk.WORD, state=tk.DISABLED,
            insertbackground=FG, selectbackground=SEL_BG,
            padx=8, pady=6, bd=0)

        sb = ttk.Scrollbar(frame, orient=tk.VERTICAL, command=self._log.yview)
        self._log.configure(yscrollcommand=sb.set)
        sb.pack(side=tk.RIGHT, fill=tk.Y)
        self._log.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)

        self._log.tag_configure("head",  foreground=LOG_HEAD)
        self._log.tag_configure("ok",    foreground=LOG_OK)
        self._log.tag_configure("warn",  foreground=LOG_WARN)
        self._log.tag_configure("err",   foreground=LOG_ERR)
        self._log.tag_configure("plain", foreground=LOG_FG)

    def _log_clear(self):
        self._log.configure(state=tk.NORMAL)
        self._log.delete("1.0", tk.END)
        self._log.configure(state=tk.DISABLED)

    def _log_append(self, text: str):
        text = strip_ansi(text)
        self._log.configure(state=tk.NORMAL)

        # Split on both \n and \r, keeping the terminators so we know which
        # one ended each chunk.
        for chunk in re.split(r'(\r|\n)', text):
            if chunk == "\n":
                self._log.insert(tk.END, "\n")
            elif chunk == "\r":
                # Overwrite the current line from its start rather than
                # appending — this is how curl's progress bar works.
                self._log.delete("end-1l linestart", "end-1l lineend")
            elif chunk:
                s = chunk.lstrip()
                if s.startswith("==>"):
                    tag = "head"
                elif s.startswith("ok ") or s == "ok":
                    tag = "ok"
                elif s.startswith("!!") or "warning" in s.lower():
                    tag = "warn"
                elif s.startswith("ERROR"):
                    tag = "err"
                else:
                    tag = "plain"
                self._log.insert(tk.END, chunk, tag)

        self._log.see(tk.END)
        self._log.configure(state=tk.DISABLED)

    # ------------------------------------------------------------------
    # Install
    # ------------------------------------------------------------------

    def _run_install(self):
        if self._running:
            return

        keys = self._selected_keys()
        if not keys:
            messagebox.showinfo("Nothing selected",
                                "Tick at least one model before installing.")
            return

        if not script_exists():
            messagebox.showerror("Script not found",
                                 f"Cannot find or execute:\n{SCRIPT}\n\n"
                                 "Make sure install-icom-cs.sh is in the same "
                                 "directory as this program and is executable.")
            return

        if not self._prime_sudo():
            return

        self._log_clear()
        self._set_running(True)
        self._status_var.set(f"Installing: {', '.join(keys)} …")
        threading.Thread(target=self._install_thread, args=(keys,),
                         daemon=True).start()

    _TERMINALS = [
        ("x-terminal-emulator", "-T",      "sudo password", "-e"),
        ("lxterminal",          "--title",  "sudo password", "-e"),
        ("xterm",               "-title",   "sudo password", "-e"),
        ("gnome-terminal",      "--title",  "sudo password", "--"),
        ("xfce4-terminal",      "--title",  "sudo password", "-e"),
        ("mate-terminal",       "--title",  "sudo password", "-e"),
        ("konsole",             "--title",  "sudo password", "-e"),
    ]

    def _prime_sudo(self) -> bool:
        if subprocess.run(["sudo", "-n", "true"],
                          capture_output=True).returncode == 0:
            return True

        term_cmd = None
        for name, title_flag, title, exec_flag in self._TERMINALS:
            if shutil.which(name):
                term_cmd = [name, title_flag, title, exec_flag,
                            "sudo -v && echo OK || echo FAILED; sleep 2"]
                break

        if term_cmd is None:
            return messagebox.askokcancel(
                "sudo password required",
                "This installer needs sudo to install packages.\n\n"
                "No terminal emulator was found to show the password prompt "
                "safely. If you click OK, the prompt may appear behind this "
                "window — switch to the terminal you launched this program "
                "from to type your password.\n\n"
                "Click Cancel to abort.")

        self._log_append("==> Waiting for sudo authentication …\n")
        try:
            subprocess.run(term_cmd, check=False)
        except FileNotFoundError:
            pass

        if subprocess.run(["sudo", "-n", "true"],
                          capture_output=True).returncode == 0:
            self._log_append("  ok sudo authenticated\n")
            return True

        messagebox.showerror("Authentication failed",
                             "sudo authentication was not successful.\n"
                             "The install cannot continue.")
        return False

    def _install_thread(self, keys: list):
        cmd = ["bash", SCRIPT] + keys
        env = os.environ.copy()
        try:
            proc = subprocess.Popen(
                cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, bufsize=1, env=env)
            self._job = proc
            # Read character by character so \r progress updates from curl
            # are delivered as single chunks rather than split across calls.
            buf = ""
            for ch in iter(lambda: proc.stdout.read(1), ""):
                buf += ch
                if ch in ("\n", "\r"):
                    self.after(0, self._log_append, buf)
                    buf = ""
            if buf:
                self.after(0, self._log_append, buf)
            proc.wait()
            rc = proc.returncode
        except Exception as exc:
            self.after(0, self._log_append, f"ERROR: {exc}\n")
            rc = 1
        finally:
            self._job = None

        def _done():
            self._set_running(False)
            self._refresh_rows()
            if rc == 0:
                self._status_var.set("Done.")
            elif rc == -15:
                self._status_var.set("Cancelled.")
            else:
                self._status_var.set(f"Finished with errors (exit {rc}).")
        self.after(0, _done)

    def _cancel(self):
        if self._job:
            self._job.terminate()

    def _set_running(self, state: bool):
        self._running = state
        self._btn_install.state(["disabled"] if state else ["!disabled"])
        self._btn_cancel.state(["!disabled"] if state else ["disabled"])

    # ------------------------------------------------------------------
    # Show installed
    # ------------------------------------------------------------------

    def _show_installed(self):
        self._log_clear()
        self._log_append("==> Installed programs\n\n")
        found = False
        for _, radio, cs, _ in MODELS:
            if is_installed(cs):
                self._log_append(f"  {cs:<14}  {radio}\n")
                found = True
        known = {cs for _, _, cs, _ in MODELS}
        for root in ICOM_ROOTS:
            if not os.path.isdir(root):
                continue
            for entry in sorted(os.listdir(root)):
                if entry not in known and os.path.isdir(os.path.join(root, entry)):
                    self._log_append(f"  {entry:<14}  (not in this script)\n")
                    found = True
        if not found:
            self._log_append("  (nothing installed yet)\n")
        self._status_var.set("Installed programs listed.")

    # ------------------------------------------------------------------
    # COM ports
    # ------------------------------------------------------------------

    def _show_ports(self):
        self._log_clear()
        self._log_append("==> COM port mapping\n\n")

        dosdevices = os.path.join(WINEPREFIX, "dosdevices")
        found_any  = False
        icom_found = []

        for n in range(1, 5):
            link = os.path.join(dosdevices, f"com{n}")
            if not os.path.islink(link):
                continue
            try:
                dev = os.path.realpath(link)
            except OSError:
                continue
            found_any = True
            desc, is_icom = _describe_port(dev)
            self._log_append(f"  COM{n}  →  {dev:<18}  {desc}\n")
            if is_icom:
                icom_found.append(f"{desc} on COM{n}")

        if not found_any:
            self._log_append("  (nothing mapped — plug the radio or cloning "
                             "cable in and click again)\n")
        else:
            if icom_found:
                self._log_append(f"\n  Icom radio detected: {', '.join(icom_found)}\n")
            else:
                self._log_append("\n  No Icom radio recognised on USB.\n")
                self._log_append("  (A radio on a plain cloning cable cannot "
                                 "be identified.)\n")

        self._status_var.set("COM ports listed.")

    # ------------------------------------------------------------------
    # Close
    # ------------------------------------------------------------------

    def _on_close(self):
        if self._running:
            if not messagebox.askokcancel(
                    "Quit", "An install is in progress. Cancel it and quit?"):
                return
            self._cancel()
        self.destroy()


# ---------------------------------------------------------------------------
# Port description
# ---------------------------------------------------------------------------

def _describe_port(dev: str):
    """Return (description_string, is_icom_bool)."""
    try:
        out = subprocess.check_output(
            ["udevadm", "info", "-q", "property", "-n", dev],
            stderr=subprocess.DEVNULL, text=True)
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ("unknown", False)

    props = {}
    for line in out.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            props[k] = v

    if props.get("ID_BUS") != "usb":
        return ("built-in serial port", False)

    vid    = props.get("ID_VENDOR_ID", "").lower()
    vendor = props.get("ID_VENDOR",    "").replace("_", " ")
    model  = props.get("ID_MODEL",     "").replace("_", " ")
    serial = props.get("ID_SERIAL_SHORT", "").replace("_", " ")

    if (vid == "0c26" or "icom" in vendor.lower()
            or re.match(r'^I[CD]-[0-9]', model)):
        serial = serial.removeprefix(model).strip()
        desc   = f"Icom {model}"
        if serial:
            desc += f" (s/n {serial})"
        return (desc, True)

    m = re.match(r'^(I[CD]-[0-9][0-9A-Za-z]*)', serial)
    if m:
        return (f"Icom {m.group(1)}", True)

    return (f"USB serial adapter ({vendor} {model})".strip(), False)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def _check_dependencies():
    if not script_exists():
        root = tk.Tk()
        root.withdraw()
        messagebox.showerror(
            "Script not found",
            f"install-icom-cs.sh not found next to this program.\n\n"
            f"Expected:\n{SCRIPT}")
        root.destroy()
        raise SystemExit(1)


if __name__ == "__main__":
    _check_dependencies()
    app = App()
    app.mainloop()
