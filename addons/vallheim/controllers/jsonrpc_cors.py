"""Keep /jsonrpc OPTIONS compatible; ACAO allowlist is enforced in ir_http."""

from odoo.addons.base.controllers.rpc import RPC
from odoo.http import route


class VallheimJsonrpcCors(RPC):
    # cors must be truthy so Odoo treats OPTIONS as CORS preflight (type check bypass).
    # Literal value is overwritten/stripped in ir_http before the response leaves.
    @route("/jsonrpc", type="json", auth="none", save_session=False, cors="null")
    def jsonrpc(self, service, method, args):
        return super().jsonrpc(service, method, args)
