"""The Windows simulator's window as a framebuffer, for tools/screens/capture.py run by hand
(ROADMAP #042). The same interface as png.Xwd: width, height, and read() of a rectangle as RGB.

It draws the window with PrintWindow, so another window in front of the simulator doesn't
spoil a capture. Windows only, stdlib only (ctypes).
"""

import ctypes
import time
from ctypes import wintypes

user32 = ctypes.windll.user32
gdi32 = ctypes.windll.gdi32
# Real pixels, not the ones Windows' display scaling pretends to have.
user32.SetProcessDPIAware()

HANDLE = ctypes.c_void_p
user32.GetDC.restype = HANDLE
user32.GetDC.argtypes = [HANDLE]
user32.ReleaseDC.argtypes = [HANDLE, HANDLE]
user32.GetClientRect.argtypes = [HANDLE, ctypes.POINTER(wintypes.RECT)]
user32.PrintWindow.argtypes = [HANDLE, HANDLE, wintypes.UINT]
user32.IsWindowVisible.argtypes = [HANDLE]
user32.GetWindowThreadProcessId.argtypes = [HANDLE, ctypes.POINTER(wintypes.DWORD)]
gdi32.CreateCompatibleDC.restype = HANDLE
gdi32.CreateCompatibleDC.argtypes = [HANDLE]
gdi32.CreateCompatibleBitmap.restype = HANDLE
gdi32.CreateCompatibleBitmap.argtypes = [HANDLE, ctypes.c_int, ctypes.c_int]
gdi32.SelectObject.restype = HANDLE
gdi32.SelectObject.argtypes = [HANDLE, HANDLE]
gdi32.DeleteObject.argtypes = [HANDLE]
gdi32.DeleteDC.argtypes = [HANDLE]
gdi32.GetDIBits.argtypes = [HANDLE, HANDLE, wintypes.UINT, wintypes.UINT, ctypes.c_void_p, ctypes.c_void_p,
                            wintypes.UINT]

# PrintWindow: the client area only, drawn in full even where it's covered.
PW_CLIENTONLY_RENDERFULL = 1 | 2
EnumWindowsProc = ctypes.WINFUNCTYPE(wintypes.BOOL, HANDLE, HANDLE)


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [("biSize", wintypes.DWORD), ("biWidth", wintypes.LONG), ("biHeight", wintypes.LONG),
                ("biPlanes", wintypes.WORD), ("biBitCount", wintypes.WORD), ("biCompression", wintypes.DWORD),
                ("biSizeImage", wintypes.DWORD), ("biXPelsPerMeter", wintypes.LONG),
                ("biYPelsPerMeter", wintypes.LONG), ("biClrUsed", wintypes.DWORD),
                ("biClrImportant", wintypes.DWORD)]


def main_window(pid, seconds=30):
    """The largest visible window of the process, once it has one."""
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        found = []

        def check(hwnd, _):
            owner = wintypes.DWORD()
            user32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
            if owner.value == pid and user32.IsWindowVisible(hwnd):
                rect = wintypes.RECT()
                user32.GetClientRect(hwnd, ctypes.byref(rect))
                found.append((rect.right * rect.bottom, hwnd))
            return True

        user32.EnumWindows(EnumWindowsProc(check), 0)
        if found and max(found)[0] > 0:
            return max(found)[1]
        time.sleep(0.2)
    raise RuntimeError(f"no simulator window for process {pid}")


class WindowCapture:
    def __init__(self, pid):
        self.hwnd = main_window(pid)

    def _size(self):
        rect = wintypes.RECT()
        user32.GetClientRect(self.hwnd, ctypes.byref(rect))
        return rect.right, rect.bottom

    @property
    def width(self):
        return self._size()[0]

    @property
    def height(self):
        return self._size()[1]

    def read(self, x, y, width, height):
        """The rectangle as RGB bytes, top row first. It must lie inside the window: a
        minimised or shrunken simulator fails here rather than in a skewed crop."""
        full_w, full_h = self._size()
        if x < 0 or y < 0 or x + width > full_w or y + height > full_h:
            raise RuntimeError(f"the simulator window is {full_w}x{full_h}, too small for "
                               f"{width}x{height} at ({x}, {y}): is it minimised?")
        window_dc = user32.GetDC(self.hwnd)
        memory_dc = gdi32.CreateCompatibleDC(window_dc)
        bitmap = gdi32.CreateCompatibleBitmap(window_dc, full_w, full_h)
        old = gdi32.SelectObject(memory_dc, bitmap)
        try:
            user32.PrintWindow(self.hwnd, memory_dc, PW_CLIENTONLY_RENDERFULL)
            # GetDIBits needs the bitmap out of every DC, so it reads through the window's.
            gdi32.SelectObject(memory_dc, old)
            old = None
            header = BITMAPINFOHEADER(biSize=ctypes.sizeof(BITMAPINFOHEADER), biWidth=full_w, biHeight=-full_h,
                                      biPlanes=1, biBitCount=32, biCompression=0)
            buffer = ctypes.create_string_buffer(full_w * full_h * 4)
            lines = gdi32.GetDIBits(window_dc, bitmap, 0, full_h, buffer, ctypes.byref(header), 0)
        finally:
            if old is not None:
                gdi32.SelectObject(memory_dc, old)
            gdi32.DeleteObject(bitmap)
            gdi32.DeleteDC(memory_dc)
            user32.ReleaseDC(self.hwnd, window_dc)
        if lines != full_h:
            raise RuntimeError(f"could not read the simulator window ({lines} of {full_h} rows)")
        bgra = bytearray()
        raw = buffer.raw
        for row in range(y, y + height):
            start = (row * full_w + x) * 4
            bgra += raw[start:start + width * 4]
        rgb = bytearray(len(bgra) // 4 * 3)
        rgb[0::3] = bgra[2::4]
        rgb[1::3] = bgra[1::4]
        rgb[2::3] = bgra[0::4]
        return bytes(rgb)
