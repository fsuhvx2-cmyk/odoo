#!/usr/bin/env python3
"""Talaria Control — start/stop Odoo, LAN/Hotspot, QR for /app/."""

from __future__ import annotations

import io
import sys
import threading
import tkinter as tk
import webbrowser
from pathlib import Path
from tkinter import messagebox, ttk

# Allow running from source tree
sys.path.insert(0, str(Path(__file__).resolve().parent))

from talaria_net import (  # noqa: E402
    app_url,
    compose_dir,
    detect_hotspot_ipv4,
    detect_lan_ipv4,
    ensure_firewall_rules,
    http_app_url,
    https_ok,
    load_state,
    odoo_http_ok,
    start_https_proxy,
    start_odoo,
    stop_odoo,
    try_set_hotspot,
    use_docker_backend,
)

try:
    import qrcode
except ImportError:  # pragma: no cover
    qrcode = None  # type: ignore


class TalariaControlApp(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("Talaria Control")
        self.geometry("420x560")
        self.minsize(380, 520)
        self._mode = tk.StringVar(value="lan")
        self._status = tk.StringVar(value="…")
        self._ip = tk.StringVar(value="—")
        self._url = tk.StringVar(value="—")
        self._msg = tk.StringVar(
            value="Docker: Start = compose up. Phone QR = HTTPS :8443 (live camera)."
        )
        self._qr_label: tk.Label | None = None
        self._qr_photo: tk.PhotoImage | None = None
        self._build()
        self.refresh()
        self.after(3000, self._poll)

    def _build(self) -> None:
        pad = {"padx": 12, "pady": 6}
        frm = ttk.Frame(self, padding=12)
        frm.pack(fill=tk.BOTH, expand=True)

        ttk.Label(frm, text="Talaria", font=("Segoe UI", 16, "bold")).pack(anchor=tk.W)
        ttk.Label(frm, textvariable=self._status).pack(anchor=tk.W, **pad)

        mode = ttk.LabelFrame(frm, text="Сеть", padding=8)
        mode.pack(fill=tk.X, **pad)
        ttk.Radiobutton(
            mode, text="LAN (та же Wi‑Fi)", variable=self._mode, value="lan", command=self.refresh
        ).pack(anchor=tk.W)
        ttk.Radiobutton(
            mode,
            text="Mobile Hotspot",
            variable=self._mode,
            value="hotspot",
            command=self.refresh,
        ).pack(anchor=tk.W)

        row = ttk.Frame(frm)
        row.pack(fill=tk.X, **pad)
        ttk.Button(row, text="Start Odoo", command=self._start).pack(side=tk.LEFT, padx=2)
        ttk.Button(row, text="Stop", command=self._stop).pack(side=tk.LEFT, padx=2)
        ttk.Button(row, text="Refresh IP", command=self.refresh).pack(side=tk.LEFT, padx=2)

        row2 = ttk.Frame(frm)
        row2.pack(fill=tk.X, **pad)
        ttk.Button(row2, text="Hotspot ON", command=lambda: self._hotspot(True)).pack(
            side=tk.LEFT, padx=2
        )
        ttk.Button(row2, text="Hotspot OFF", command=lambda: self._hotspot(False)).pack(
            side=tk.LEFT, padx=2
        )
        ttk.Button(row2, text="Firewall 8069+8443", command=self._firewall).pack(
            side=tk.LEFT, padx=2
        )
        ttk.Button(row2, text="HTTPS (legacy)", command=self._https).pack(side=tk.LEFT, padx=2)

        ttk.Label(frm, text="IP:").pack(anchor=tk.W)
        ttk.Label(frm, textvariable=self._ip, font=("Consolas", 12)).pack(anchor=tk.W)
        ttk.Label(frm, text="QR URL (HTTPS, камера):").pack(anchor=tk.W, pady=(8, 0))
        ttk.Label(frm, textvariable=self._url, font=("Consolas", 10), wraplength=380).pack(
            anchor=tk.W
        )

        row3 = ttk.Frame(frm)
        row3.pack(fill=tk.X, **pad)
        ttk.Button(row3, text="Копировать URL", command=self._copy).pack(side=tk.LEFT, padx=2)
        ttk.Button(row3, text="Открыть в браузере", command=self._open_browser).pack(
            side=tk.LEFT, padx=2
        )

        qr_frame = ttk.LabelFrame(
            frm, text="QR → телефон / iPhone (https://…:8443/app/)", padding=8
        )
        qr_frame.pack(fill=tk.BOTH, expand=True, **pad)
        self._qr_label = ttk.Label(qr_frame)
        self._qr_label.pack(expand=True)

        ttk.Label(frm, textvariable=self._msg, wraplength=380).pack(anchor=tk.W, **pad)

    def _port(self) -> int:
        return int(load_state().get("http_port") or 8069)

    def _current_ip(self) -> str:
        if self._mode.get() == "hotspot":
            return detect_hotspot_ipv4() or detect_lan_ipv4() or "192.168.137.1"
        return detect_lan_ipv4() or "127.0.0.1"

    def refresh(self) -> None:
        up = odoo_http_ok(self._port())
        tls = https_ok()
        backend = "Docker" if use_docker_backend() else "Service"
        status = f"[{backend}] Odoo: OK" if up else f"[{backend}] Odoo: down :8069"
        status += " | HTTPS: OK" if tls else " | HTTPS: down"
        cdir = compose_dir()
        if cdir:
            status += f" | {cdir.name}"
        self._status.set(status)
        ip = self._current_ip()
        self._ip.set(ip)
        url = app_url(ip)  # https://IP:8443/app/
        self._url.set(url)
        self._render_qr(url)
        if up and not tls:
            self._msg.set(
                f"Odoo OK. Для камеры нужен HTTPS. HTTP-запасной: {http_app_url(ip, self._port())}"
            )

    def _render_qr(self, url: str) -> None:
        if not self._qr_label:
            return
        if qrcode is None:
            self._qr_label.configure(
                text="Установите: pip install -r requirements.txt\n" + url
            )
            return
        img = qrcode.make(url)
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        data = buf.getvalue()
        # tk PhotoImage can load PNG from data on Tcl 8.6+
        try:
            self._qr_photo = tk.PhotoImage(data=data)
            # Scale down if huge
            w = self._qr_photo.width()
            if w > 280:
                factor = max(1, w // 260)
                self._qr_photo = self._qr_photo.subsample(factor, factor)
            self._qr_label.configure(image=self._qr_photo, text="")
        except tk.TclError:
            # Fallback via PPM
            try:
                from PIL import Image, ImageTk

                pil = Image.open(io.BytesIO(data)).resize((240, 240))
                self._qr_photo = ImageTk.PhotoImage(pil)
                self._qr_label.configure(image=self._qr_photo, text="")
            except Exception as exc:  # noqa: BLE001
                self._qr_label.configure(text=f"QR error: {exc}\n{url}")

    def _bg(self, fn, done_msg: str | None = None) -> None:
        def worker() -> None:
            try:
                ok, msg = fn()
            except Exception as exc:  # noqa: BLE001
                ok, msg = False, str(exc)
            self.after(0, lambda: self._done(ok, msg if done_msg is None else f"{done_msg}: {msg}"))

        threading.Thread(target=worker, daemon=True).start()

    def _done(self, ok: bool, msg: str) -> None:
        self._msg.set(msg)
        if not ok:
            messagebox.showwarning("Talaria", msg)
        elif msg and ("HTTPS :" in msg or "HTTPS already" in msg):
            messagebox.showinfo("Talaria", msg)
        self.refresh()

    def _start(self) -> None:
        self._msg.set("Запуск Odoo…")
        self._bg(start_odoo)

    def _stop(self) -> None:
        self._msg.set("Остановка Odoo…")
        self._bg(stop_odoo)

    def _hotspot(self, enabled: bool) -> None:
        self._mode.set("hotspot")
        self._msg.set("Hotspot…")

        def fn() -> tuple[bool, str]:
            return try_set_hotspot(enabled)

        self._bg(fn)

    def _firewall(self) -> None:
        def fn() -> tuple[bool, str]:
            return ensure_firewall_rules()

        self._bg(fn)

    def _https(self) -> None:
        self._msg.set("Запуск HTTPS proxy…")

        def fn() -> tuple[bool, str]:
            ensure_firewall_rules()
            return start_https_proxy()

        self._bg(fn)

    def _copy(self) -> None:
        url = self._url.get()
        self.clipboard_clear()
        self.clipboard_append(url)
        self._msg.set("URL скопирован")

    def _open_browser(self) -> None:
        webbrowser.open(self._url.get())

    def _poll(self) -> None:
        up = odoo_http_ok(self._port())
        tls = https_ok()
        status = "Odoo: работает" if up else "Odoo: не отвечает на :8069"
        status += " · HTTPS: OK" if tls else " · HTTPS: нет"
        self._status.set(status)
        # Refresh QR if IP/mode URL changed
        ip = self._current_ip()
        url = app_url(ip)
        if url != self._url.get() or ip != self._ip.get():
            self._ip.set(ip)
            self._url.set(url)
            self._render_qr(url)
        self.after(4000, self._poll)


def main() -> None:
    app = TalariaControlApp()
    app.mainloop()


if __name__ == "__main__":
    main()
