"""Generate an offline inventory of model assets and local launch budgets."""

from html import escape
from pathlib import Path

from atomic_files import write_text
from library import ROOT


def cells(values, tag="td"):
    return (
        "<tr>"
        + "".join(f"<{tag}>{escape(str(value))}</{tag}>" for value in values)
        + "</tr>"
    )


def generate(output, snapshot):
    rows = []
    for model in snapshot["models"]:
        rows.append(
            cells(
                (
                    model["name"],
                    model["kind"],
                    "Verified" if model["ready"] else "Pending",
                    len(model["profiles"]),
                    sum(
                        p.get("gpu_required_mib") is not None for p in model["profiles"]
                    ),
                )
            )
        )
    budgets = [
        cells(
            (
                p["model"],
                p["id"],
                p["sessions"],
                f"{p['context']:,}",
                f"{p['gpu_required_mib']:,}",
                f"{p['host_required_bytes'] / 2**20:,.0f}"
                if "host_required_bytes" in p
                else "—",
            )
        )
        for p in snapshot["profiles"]
        if "gpu_required_mib" in p
    ]
    page = """<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>AI Vault · Local inventory</title><style>
:root {color-scheme:dark}body{background:#202430;color:#e2e7ef;font:16px system-ui,sans-serif;margin:clamp(1rem,4vw,4rem);max-width:90rem}
h1{margin-bottom:.3em}h2{margin-top:2em}p{color:#bdc9d6}table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums}th,td{text-align:left;padding:.55em .85em;border-bottom:1px solid #404858}
th{background:#303744}section{overflow:auto}</style><main><h1>AI Vault</h1>
<p>Local model inventory and measured launch budgets.</p><h2>Models</h2><section><table><thead>"""
    page += (
        cells(("Model", "Type", "Required assets", "Presets", "Local budgets"), "th")
        + "</thead><tbody>"
        + "".join(rows)
        + "</tbody></table></section><h2>Local launch budgets</h2>"
    )
    if budgets:
        page += (
            "<section><table><thead>"
            + cells(
                (
                    "Model",
                    "Preset",
                    "Sessions",
                    "Tokens per session",
                    "GPU MiB",
                    "Host MiB",
                ),
                "th",
            )
            + "</thead><tbody>"
            + "".join(budgets)
            + "</tbody></table></section>"
        )
    else:
        page += "<p>Register a measured peak with <code>ai-vault calibrate</code> to include it here.</p>"
    path = Path(output) if output else ROOT / "reports/inventory.html"
    write_text(path, page + "</main></html>\n")
    return path
