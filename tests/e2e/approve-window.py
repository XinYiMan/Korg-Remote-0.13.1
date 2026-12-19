#!/usr/bin/env python3
"""Korg Remote e2e: plays the person in front of the assisted computer.

Waits for the approval window ("Korg Remote - richiesta di accesso") on the
given X display (the nested Xephyr of the test, never the user's desktop),
saves a screenshot of the display, then clicks "Consenti" (or "Rifiuta")
with XTest.

    approve-window.py <display> <allow|refuse> <timeout s> [<screenshot.png>]

Exit code: 0 window found and clicked, 1 window not found.
Needs python3-xlib (and python3-pil for the screenshot).
"""
import sys
import time

from Xlib import X, display
from Xlib.ext import xtest

TITLE = 'Korg Remote - richiesta di accesso'
# TFormApproval (remote/KorgRemote/uHostApproval.pas), designed 460x300:
# Consenti at (Width-220, Height-48) 96x32, Rifiuta at (Width-112, Height-48),
# anchored to the bottom right corner. Centre of each button as the distance
# from that corner at design size; the LCL scales the form to the display
# DPI (Application.Scaled; Xephyr reports 75 DPI), so the distances are
# scaled by the real width / 460.
DESIGN_WIDTH = 460
BUTTONS = {'allow': (220 - 48, 48 - 16), 'refuse': (112 - 48, 48 - 16)}


def find(win, depth=0):
    try:
        name = win.get_wm_name()
    except Exception:
        name = None
    if name == TITLE:
        geo = win.get_geometry()
        if geo.width > 100 and geo.height > 100:
            return win
    if depth > 4:
        return None
    try:
        children = win.query_tree().children
    except Exception:
        return None
    for c in children:
        r = find(c, depth + 1)
        if r is not None:
            return r
    return None


def screenshot(d, path):
    try:
        from PIL import Image
    except ImportError:
        return
    root = d.screen().root
    g = root.get_geometry()
    raw = root.get_image(0, 0, g.width, g.height, X.ZPixmap, 0xffffffff)
    Image.frombytes('RGB', (g.width, g.height), raw.data, 'raw', 'BGRX').save(path)


def main():
    disp, action, timeout = sys.argv[1], sys.argv[2], float(sys.argv[3])
    shot = sys.argv[4] if len(sys.argv) > 4 else None
    d = display.Display(disp)
    root = d.screen().root
    deadline = time.time() + timeout
    win = None
    while time.time() < deadline:
        win = find(root)
        if win is not None:
            break
        time.sleep(0.3)
    if win is None:
        print('approval window not found')
        return 1
    time.sleep(0.8)  # fully drawn
    if shot:
        screenshot(d, shot)
    pos = win.translate_coords(root, 0, 0)
    geo = win.get_geometry()
    f = geo.width / DESIGN_WIDTH
    dx, dy = BUTTONS[action]
    x = -pos.x + geo.width - round(dx * f)
    y = -pos.y + geo.height - round(dy * f)
    xtest.fake_input(d, X.MotionNotify, x=x, y=y)
    d.sync()
    time.sleep(0.2)
    xtest.fake_input(d, X.ButtonPress, 1)
    d.sync()
    time.sleep(0.1)
    xtest.fake_input(d, X.ButtonRelease, 1)
    d.sync()
    print('approval window found, clicked %s at %d,%d' % (action, x, y))
    return 0


if __name__ == '__main__':
    sys.exit(main())
