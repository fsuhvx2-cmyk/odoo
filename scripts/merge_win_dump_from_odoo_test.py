#!/usr/bin/env python3
"""Merge users + nomenclature from odoo_test.sql into a Windows Odoo dump.sql.

Windows dump has empty product tables and only system users. Source dump has
Vallheim seed profiles and products. UOM ids differ (grams: src 14 → win 13).
Taxes are skipped (Windows dump has no account_tax rows).

Usage:
  python3 scripts/merge_win_dump_from_odoo_test.py \\
    --win-dump /path/to/dump.sql \\
    --src-dump odoo_test.sql \\
    --out /path/to/out/dump.sql
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path


COPY_RE = re.compile(r"^COPY public\.(\w+) \((.*)\) FROM stdin;\s*$")
SETVAL_RE = re.compile(
    r"^SELECT pg_catalog\.setval\('public\.(\w+)',\s*(-?\d+),\s*(true|false)\);"
)


def parse_copy_blocks(text: str) -> dict[str, tuple[list[str], list[str], str]]:
    """table -> (columns, rows, full_header_line)."""
    lines = text.splitlines(keepends=True)
    blocks: dict[str, tuple[list[str], list[str], str]] = {}
    i = 0
    while i < len(lines):
        m = COPY_RE.match(lines[i].rstrip("\n"))
        if not m:
            i += 1
            continue
        table = m.group(1)
        cols = [c.strip() for c in m.group(2).split(",")]
        header = lines[i].rstrip("\n")
        i += 1
        rows: list[str] = []
        while i < len(lines):
            line = lines[i].rstrip("\n")
            if line == "\\.":
                i += 1
                break
            rows.append(line)
            i += 1
        blocks[table] = (cols, rows, header)
    return blocks


def row_dict(cols: list[str], row: str) -> dict[str, str]:
    parts = row.split("\t")
    if len(parts) != len(cols):
        raise ValueError(f"column count {len(cols)} != fields {len(parts)} for {row[:80]!r}")
    return dict(zip(cols, parts))


def dict_row(cols: list[str], data: dict[str, str]) -> str:
    return "\t".join(data[c] for c in cols)


def project_row(src_cols: list[str], src_row: str, dst_cols: list[str]) -> str:
    src = row_dict(src_cols, src_row)
    missing = [c for c in dst_cols if c not in src]
    if missing:
        # fill unknowns with NULL
        for c in missing:
            src[c] = "\\N"
    return dict_row(dst_cols, src)


def filter_rows_by_id(cols: list[str], rows: list[str], keep_ids: set[int]) -> list[str]:
    out = []
    for row in rows:
        d = row_dict(cols, row)
        if int(d["id"]) in keep_ids:
            out.append(row)
    return out


def remap_product_uom(cols: list[str], row: str, uom_map: dict[str, str]) -> str:
    d = row_dict(cols, row)
    for field in ("uom_id", "uom_po_id"):
        if field in d and d[field] in uom_map:
            d[field] = uom_map[d[field]]
    return dict_row(cols, d)


def replace_copy_data(text: str, table: str, new_rows: list[str]) -> str:
    """Replace data rows of a COPY block, keep header and \\."""
    lines = text.splitlines(keepends=True)
    out: list[str] = []
    i = 0
    found = False
    while i < len(lines):
        m = COPY_RE.match(lines[i].rstrip("\n"))
        if not m or m.group(1) != table:
            out.append(lines[i])
            i += 1
            continue
        found = True
        out.append(lines[i])  # header
        i += 1
        # skip old rows
        while i < len(lines) and lines[i].rstrip("\n") != "\\.":
            i += 1
        for row in new_rows:
            out.append(row + "\n")
        if i < len(lines) and lines[i].rstrip("\n") == "\\.":
            out.append(lines[i])
            i += 1
        else:
            out.append("\\.\n")
    if not found:
        raise KeyError(f"COPY block for {table} not found")
    return "".join(out)


def patch_setval(text: str, seq: str, value: int, is_called: bool = True) -> str:
    flag = "true" if is_called else "false"
    pattern = re.compile(
        rf"^SELECT pg_catalog\.setval\('public\.{re.escape(seq)}',\s*-?\d+,\s*(true|false)\);",
        re.M,
    )
    repl = f"SELECT pg_catalog.setval('public.{seq}', {value}, {flag});"
    new_text, n = pattern.subn(repl, text, count=1)
    if n != 1:
        raise KeyError(f"setval for {seq} not found or ambiguous ({n})")
    return new_text


def merge(win_sql: str, src_sql: str) -> str:
    win_blocks = parse_copy_blocks(win_sql)
    src_blocks = parse_copy_blocks(src_sql)

    # --- products ---
    # grams: odoo_test uom 14 → windows uom 13
    uom_map = {"14": "13"}
    pt_cols_s, pt_rows_s, _ = src_blocks["product_template"]
    pp_cols_s, pp_rows_s, _ = src_blocks["product_product"]
    pt_cols_w, _, _ = win_blocks["product_template"]
    pp_cols_w, _, _ = win_blocks["product_product"]
    if pt_cols_s != pt_cols_w or pp_cols_s != pp_cols_w:
        raise SystemExit("product table columns differ between dumps")

    new_templates = [remap_product_uom(pt_cols_s, r, uom_map) for r in pt_rows_s]
    new_products = list(pp_rows_s)  # no uom on product_product

    cat_cols_s, cat_rows_s, _ = src_blocks["product_category"]
    cat_cols_w, cat_rows_w, _ = win_blocks["product_category"]
    if cat_cols_s != cat_cols_w:
        raise SystemExit("product_category columns differ")
    win_cat_ids = {int(row_dict(cat_cols_w, r)["id"]) for r in cat_rows_w}
    extra_cats = []
    for r in cat_rows_s:
        cid = int(row_dict(cat_cols_s, r)["id"])
        if cid not in win_cat_ids:
            extra_cats.append(r)
    new_categories = cat_rows_w + extra_cats

    # --- users / partners ---
    # Keep Windows system users (1-5). Add source users with id >= 6.
    u_cols_s, u_rows_s, _ = src_blocks["res_users"]
    u_cols_w, u_rows_w, _ = win_blocks["res_users"]
    if u_cols_s != u_cols_w:
        raise SystemExit("res_users columns differ")
    win_logins = {row_dict(u_cols_w, r)["login"] for r in u_rows_w}
    extra_users = []
    new_user_ids: set[int] = set()
    new_partner_ids: set[int] = set()
    for r in u_rows_s:
        d = row_dict(u_cols_s, r)
        uid = int(d["id"])
        if uid < 6:
            continue
        if d["login"] in win_logins:
            raise SystemExit(f"login collision: {d['login']}")
        extra_users.append(r)
        new_user_ids.add(uid)
        new_partner_ids.add(int(d["partner_id"]))
    new_users = u_rows_w + extra_users

    p_cols_s, p_rows_s, _ = src_blocks["res_partner"]
    p_cols_w, p_rows_w, _ = win_blocks["res_partner"]
    # Windows dump lacks global_location_number — project columns.
    extra_partners = []
    for r in p_rows_s:
        d = row_dict(p_cols_s, r)
        if int(d["id"]) in new_partner_ids:
            extra_partners.append(project_row(p_cols_s, r, p_cols_w))
    new_partners = p_rows_w + extra_partners

    # company ↔ users
    cu_cols_s, cu_rows_s, _ = src_blocks["res_company_users_rel"]
    cu_cols_w, cu_rows_w, _ = win_blocks["res_company_users_rel"]
    extra_cu = []
    for r in cu_rows_s:
        d = row_dict(cu_cols_s, r)
        if int(d["user_id"]) in new_user_ids:
            extra_cu.append(r)
    new_cu = cu_rows_w + extra_cu

    # groups
    gu_cols_s, gu_rows_s, _ = src_blocks["res_groups_users_rel"]
    gu_cols_w, gu_rows_w, _ = win_blocks["res_groups_users_rel"]
    extra_gu = []
    for r in gu_rows_s:
        d = row_dict(gu_cols_s, r)
        if int(d["uid"]) in new_user_ids:
            extra_gu.append(r)
    new_gu = gu_rows_w + extra_gu

    # users settings
    us_cols_s, us_rows_s, _ = src_blocks["res_users_settings"]
    us_cols_w, us_rows_w, _ = win_blocks["res_users_settings"]
    win_us_max = max((int(row_dict(us_cols_w, r)["id"]) for r in us_rows_w), default=0)
    extra_us = []
    next_us = win_us_max
    for r in us_rows_s:
        d = row_dict(us_cols_s, r)
        if int(d["user_id"]) in new_user_ids:
            next_us += 1
            d["id"] = str(next_us)
            extra_us.append(dict_row(us_cols_w, d))
    new_us = us_rows_w + extra_us

    # resource_resource + hr_employee for seeded profiles
    rr_cols_s, rr_rows_s, _ = src_blocks["resource_resource"]
    rr_cols_w, rr_rows_w, _ = win_blocks["resource_resource"]
    he_cols_s, he_rows_s, _ = src_blocks["hr_employee"]
    he_cols_w, he_rows_w, _ = win_blocks["hr_employee"]
    win_rr_max = max((int(row_dict(rr_cols_w, r)["id"]) for r in rr_rows_w), default=0)
    win_he_max = max((int(row_dict(he_cols_w, r)["id"]) for r in he_rows_w), default=0)

    # Map src resource_id -> new id; only for resources tied to new users
    resource_id_map: dict[int, int] = {}
    extra_rr = []
    next_rr = win_rr_max
    for r in rr_rows_s:
        d = row_dict(rr_cols_s, r)
        if int(d["user_id"]) in new_user_ids:
            next_rr += 1
            old_id = int(d["id"])
            resource_id_map[old_id] = next_rr
            d["id"] = str(next_rr)
            # keep calendar_id=1 (present in win)
            extra_rr.append(dict_row(rr_cols_w, {c: d.get(c, "\\N") for c in rr_cols_w}))
    new_rr = rr_rows_w + extra_rr

    extra_he = []
    next_he = win_he_max
    for r in he_rows_s:
        d = row_dict(he_cols_s, r)
        uid = d["user_id"]
        if uid == "\\N" or int(uid) not in new_user_ids:
            continue
        next_he += 1
        old_res = int(d["resource_id"])
        d["id"] = str(next_he)
        d["resource_id"] = str(resource_id_map[old_res])
        # address_id / work_contact must exist: company partner 1 and new partners
        extra_he.append(project_row(he_cols_s, dict_row(he_cols_s, d), he_cols_w))
    new_he = he_rows_w + extra_he

    # Apply replacements
    out = win_sql
    out = replace_copy_data(out, "product_category", new_categories)
    out = replace_copy_data(out, "product_template", new_templates)
    out = replace_copy_data(out, "product_product", new_products)
    out = replace_copy_data(out, "res_partner", new_partners)
    out = replace_copy_data(out, "res_users", new_users)
    out = replace_copy_data(out, "res_company_users_rel", new_cu)
    out = replace_copy_data(out, "res_groups_users_rel", new_gu)
    out = replace_copy_data(out, "res_users_settings", new_us)
    out = replace_copy_data(out, "resource_resource", new_rr)
    out = replace_copy_data(out, "hr_employee", new_he)

    # Sequences
    def max_id(rows: list[str], cols: list[str]) -> int:
        return max((int(row_dict(cols, r)["id"]) for r in rows), default=0)

    seq_updates = {
        "product_category_id_seq": (max_id(new_categories, cat_cols_w), True),
        "product_template_id_seq": (max_id(new_templates, pt_cols_w), True),
        "product_product_id_seq": (max_id(new_products, pp_cols_w), True),
        "res_partner_id_seq": (max_id(new_partners, p_cols_w), True),
        "res_users_id_seq": (max_id(new_users, u_cols_w), True),
        "res_users_settings_id_seq": (max_id(new_us, us_cols_w), True),
        "resource_resource_id_seq": (max_id(new_rr, rr_cols_w), True),
        "hr_employee_id_seq": (max_id(new_he, he_cols_w), True),
    }
    for seq, (val, called) in seq_updates.items():
        # empty product tables had setval(..., 1, false) — still patch
        out = patch_setval(out, seq, val if val > 0 else 1, called if val > 0 else False)

    summary = {
        "users_added": sorted(new_user_ids),
        "partners_added": sorted(new_partner_ids),
        "products": len(new_products),
        "templates": len(new_templates),
        "categories": len(new_categories),
        "employees_added": len(extra_he),
        "uom_remap": uom_map,
    }
    print("OK merge", summary, file=sys.stderr)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--win-dump", type=Path, required=True)
    ap.add_argument("--src-dump", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    win_sql = args.win_dump.read_text(encoding="utf-8", errors="replace")
    src_sql = args.src_dump.read_text(encoding="utf-8", errors="replace")
    merged = merge(win_sql, src_sql)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(merged, encoding="utf-8")
    print(f"wrote {args.out} ({args.out.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
