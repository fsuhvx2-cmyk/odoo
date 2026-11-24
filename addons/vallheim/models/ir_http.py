"""CORS for /jsonrpc: localhost-only (Flutter web debug). Production /app is same-origin."""

from __future__ import annotations

from urllib.parse import urlparse

from odoo import models
from odoo.http import Response, request
from werkzeug.exceptions import abort

_LOCAL_HOSTS = frozenset({"localhost", "127.0.0.1", "[::1]", "::1"})


def _cors_origin_allowed(origin: str | None) -> str | None:
    if not origin:
        return None
    try:
        parsed = urlparse(origin)
    except ValueError:
        return None
    if parsed.scheme not in ("http", "https"):
        return None
    host = (parsed.hostname or "").lower()
    if host not in _LOCAL_HOSTS:
        return None
    return origin


def _apply_jsonrpc_cors(headers) -> bool:
    """Mutate real werkzeug Headers (future_response), not Odoo Response Proxy."""
    allowed = _cors_origin_allowed(request.httprequest.headers.get("Origin"))
    if not allowed:
        headers.remove("Access-Control-Allow-Origin")
        headers.remove("Access-Control-Allow-Credentials")
        headers.remove("Access-Control-Allow-Methods")
        headers.remove("Access-Control-Allow-Headers")
        headers.remove("Access-Control-Max-Age")
        return False
    headers.set("Access-Control-Allow-Origin", allowed)
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS")
    headers.set(
        "Access-Control-Allow-Headers",
        "Origin, X-Requested-With, Content-Type, Accept, Authorization",
    )
    headers.remove("Access-Control-Allow-Credentials")
    headers.set("Vary", "Origin")
    return True


class IrHttp(models.AbstractModel):
    _inherit = "ir.http"

    @classmethod
    def _pre_dispatch(cls, rule, args):
        # Before Dispatcher.pre_dispatch aborts OPTIONS with cors literal.
        if request.httprequest.path.rstrip("/") == "/jsonrpc" and request.httprequest.method == "OPTIONS":
            resp = Response(status=204)
            # Response is a Proxy — build plain headers on a real Headers via future path:
            # abort with werkzeug response constructed manually.
            from werkzeug.datastructures import Headers as WzHeaders
            from werkzeug.wrappers import Response as WzResponse

            wz_headers = WzHeaders()
            if not _apply_jsonrpc_cors(wz_headers):
                abort(Response(status=403))
            abort(WzResponse(status=204, headers=wz_headers))
        super()._pre_dispatch(rule, args)

    @classmethod
    def _post_dispatch(cls, response):
        # Set allowlist on future_response *before* inject into the Proxy Response.
        if request.httprequest.path.rstrip("/") == "/jsonrpc":
            _apply_jsonrpc_cors(request.future_response.headers)
        super()._post_dispatch(response)
