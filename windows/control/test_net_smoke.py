#!/usr/bin/env python3
"""Smoke tests for URL/IP helpers (runs on Linux too)."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from talaria_net import (
    app_url,
    compose_dir,
    detect_lan_ipv4,
    http_app_url,
    load_state,
    use_docker_backend,
)


def test_app_url() -> None:
    assert app_url("192.168.1.90") == "https://192.168.1.90:8443/app/"
    assert app_url("192.168.137.1").startswith("https://")
    assert app_url("192.168.137.1").endswith("/app/")
    assert http_app_url("192.168.1.90", 8069) == "http://192.168.1.90:8069/app/"


def test_load_state_default() -> None:
    st = load_state()
    assert int(st.get("http_port") or 8069) > 0


def test_compose_discover() -> None:
    d = compose_dir()
    assert d is not None
    assert (d / "docker-compose.yml").is_file()
    assert use_docker_backend() is True


def test_detect_lan_optional() -> None:
    ip = detect_lan_ipv4()
    if ip:
        parts = ip.split(".")
        assert len(parts) == 4
        assert not ip.startswith("127.")


if __name__ == "__main__":
    test_app_url()
    test_load_state_default()
    test_compose_discover()
    test_detect_lan_optional()
    print("smoke OK:", app_url(detect_lan_ipv4() or "127.0.0.1"), "compose=", compose_dir())
