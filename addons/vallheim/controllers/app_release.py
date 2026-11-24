"""App release metadata + APK download (platform-compatible, via Odoo HTTP)."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import mimetypes
import time
from pathlib import Path
from typing import Any

from odoo import http
from odoo.http import request
from odoo.tools import config
from werkzeug.utils import send_file

_logger = logging.getLogger(__name__)

_DOWNLOAD_TTL_SEC = 3600
_WEAK_SECRETS = frozenset({"", "vallheim", "admin", "admin_passwd", "password", "secret"})


def _releases_dir() -> Path:
    custom = config.get("vallheim_releases_dir")
    if custom:
        return Path(custom).expanduser().resolve()
    return Path(__file__).resolve().parents[3] / "mobile" / "dist"


def _version_path() -> Path:
    return _releases_dir() / "version.json"


def _hmac_secret() -> bytes | None:
    """Dedicated release secret only — never fall back to admin_passwd or defaults."""
    secret = config.get("vallheim_app_release_secret")
    if secret is None:
        return None
    text = str(secret).strip()
    if not text or text.lower() in _WEAK_SECRETS or len(text) < 16:
        _logger.error(
            "vallheim_app_release_secret missing or too weak — APK download tokens disabled"
        )
        return None
    return text.encode("utf-8")


def _load_version() -> dict[str, Any]:
    path = _version_path()
    if not path.is_file():
        return {
            "latest_version_code": 1,
            "latest_version_name": "0.1.0",
            "min_version_code": 1,
            "android_file": "a.apk",
        }
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        _logger.error("Invalid version manifest %s: %s", path, exc)
        return {}
    if not isinstance(data, dict):
        return {}
    return data


def _platform_release(meta: dict[str, Any], platform: str) -> dict[str, Any]:
    nested = meta.get(platform)
    if isinstance(nested, dict):
        return nested
    if platform == "android":
        return {
            "latest_version_code": meta.get("latest_version_code", 1),
            "latest_version_name": meta.get("latest_version_name", "0.1.0"),
            "min_version_code": meta.get("min_version_code", 1),
            "file": meta.get("android_file", "a.apk"),
            "sha256": meta.get("android_sha256"),
        }
    return {}


def _download_token(*, platform: str, expires_at: int, version_code: int) -> str | None:
    secret = _hmac_secret()
    if secret is None:
        return None
    payload = f"{platform}:{version_code}:{expires_at}"
    signature = hmac.new(
        secret,
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    raw = f"{payload}:{signature}".encode("utf-8")
    return base64.urlsafe_b64encode(raw).decode("ascii").rstrip("=")


def _verify_download_token(token: str, *, platform: str, version_code: int) -> bool:
    secret = _hmac_secret()
    if secret is None:
        return False
    try:
        padded = token + "=" * (-len(token) % 4)
        decoded = base64.urlsafe_b64decode(padded).decode("utf-8")
        decoded_platform, code_raw, expires_raw, signature = decoded.split(":", 3)
        code = int(code_raw)
        expires_at = int(expires_raw)
    except (ValueError, UnicodeDecodeError):
        return False
    if platform != decoded_platform or code != version_code:
        return False
    if expires_at <= 0 or expires_at < int(time.time()):
        return False
    payload = f"{decoded_platform}:{code}:{expires_at}"
    expected = hmac.new(
        secret,
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    return hmac.compare_digest(expected, signature)


class VallheimAppReleaseController(http.Controller):
    @http.route("/vallheim/app/version", type="http", auth="public", methods=["GET"], csrf=False)
    def app_version(self, **kwargs):
        meta = _load_version()
        if not meta:
            return request.make_json_response({"detail": "version_manifest_invalid"}, status=500)

        client = (request.httprequest.headers.get("X-Vallheim-Client") or "").lower()
        platform = client if client in {"android", "windows"} else "android"
        release = _platform_release(meta, platform)
        latest_code = int(release.get("latest_version_code") or 1)
        min_code = int(release.get("min_version_code") or latest_code)
        latest_name = str(release.get("latest_version_name") or "0.0.0")
        file_name = release.get("file")
        release_path = _releases_dir() / str(file_name) if file_name else None

        client_code = 0
        header = request.httprequest.headers.get("X-Vallheim-Version-Code")
        if header:
            try:
                client_code = int(header)
            except ValueError:
                client_code = 0

        force = client_code > 0 and client_code < min_code
        available = bool(release_path and release_path.is_file())

        response: dict[str, Any] = {
            "latest_version_code": latest_code,
            "latest_version_name": latest_name,
            "min_version_code": min_code,
            "force": force,
            "android_available": platform == "android" and available,
            "windows_available": platform == "windows" and available,
            "download_sha256": release.get("sha256"),
        }
        if platform in {"android", "windows"} and available:
            token = _download_token(
                platform=platform,
                expires_at=int(time.time()) + _DOWNLOAD_TTL_SEC,
                version_code=latest_code,
            )
            if token:
                response["download_token"] = token
                response["download_token_ttl"] = _DOWNLOAD_TTL_SEC
        return request.make_json_response(response)

    @http.route("/vallheim/app/apk", type="http", auth="public", methods=["GET"], csrf=False)
    def download_apk(self, token=None, **kwargs):
        if not token or len(token) < 20:
            return request.not_found()

        meta = _load_version()
        release = _platform_release(meta, "android")
        latest_code = int(release.get("latest_version_code") or 1)
        if not _verify_download_token(token, platform="android", version_code=latest_code):
            return request.not_found()

        android_file = str(release.get("file") or "a.apk")
        path = _releases_dir() / android_file
        if not path.is_file():
            return request.not_found()

        return send_file(
            path,
            request.httprequest.environ,
            mimetype="application/vnd.android.package-archive",
            as_attachment=True,
            download_name="vallheim.apk",
            conditional=True,
        )

    def _web_root(self) -> Path:
        return _releases_dir() / "web"

    def _web_file(self, relative: str):
        root = self._web_root().resolve()
        if not root.is_dir():
            return request.not_found()
        target = (root / relative).resolve()
        try:
            target.relative_to(root)
        except ValueError:
            return request.not_found()
        if not target.is_file():
            return request.not_found()
        mimetype = mimetypes.guess_type(str(target))[0] or "application/octet-stream"
        if target.suffix == ".wasm":
            mimetype = "application/wasm"
        resp = send_file(
            target,
            request.httprequest.environ,
            mimetype=mimetype,
            as_attachment=False,
            conditional=False,
        )
        # LAN testing: never cache Flutter web shell (tablet kept stale JS via 304).
        resp.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
        resp.headers["Pragma"] = "no-cache"
        return resp

    @http.route(["/app", "/app/"], type="http", auth="public", methods=["GET"], csrf=False)
    def app_index(self, **kwargs):
        return self._web_file("index.html")

    @http.route("/app/<path:asset>", type="http", auth="public", methods=["GET"], csrf=False)
    def app_asset(self, asset, **kwargs):
        return self._web_file(asset)
