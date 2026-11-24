import html

from markupsafe import Markup


def build_pipeline_html(steps, current_key):
    """steps: list of (key, label). current_key None => все шаги завершены."""
    keys = [key for key, _label in steps]
    if current_key is None:
        current_idx = len(keys)
    elif current_key in keys:
        current_idx = keys.index(current_key)
    else:
        current_idx = 0
    parts = ['<div class="vallheim-pipe" role="list">']
    for i, (_key, label) in enumerate(steps):
        if i < current_idx:
            css = "is-done"
            mark = "✓"
        elif i == current_idx:
            css = "is-current"
            mark = str(i + 1)
        else:
            css = "is-wait"
            mark = str(i + 1)
        if i:
            parts.append('<span class="vallheim-pipe-arrow" aria-hidden="true"></span>')
        parts.append(
            '<div class="vallheim-pipe-step %s" role="listitem">'
            '<span class="vallheim-pipe-num">%s</span>'
            '<span class="vallheim-pipe-label">%s</span>'
            "</div>"
            % (css, html.escape(mark), html.escape(label))
        )
    parts.append("</div>")
    return Markup("".join(parts))
