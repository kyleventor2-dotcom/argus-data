"""Render the reusable Jinja2 report to PDF. Output remains QA draft until human approval."""
from pathlib import Path
from jinja2 import Environment, FileSystemLoader, select_autoescape
import json

def render_report(audit_path: Path, output_path: Path):
    data=json.loads(audit_path.read_text(encoding="utf-8"))
    env=Environment(loader=FileSystemLoader("templates"),autoescape=select_autoescape(["html"]))
    html=env.get_template("report_template.html").render(audit=data)
    output_path.parent.mkdir(parents=True,exist_ok=True)
    try:
        from weasyprint import HTML
    except ImportError as exc: raise RuntimeError("WeasyPrint is required to generate PDF reports.") from exc
    HTML(string=html,base_url=str(Path.cwd()/"templates")).write_pdf(str(output_path))
    return output_path

if __name__=="__main__":
    import argparse
    p=argparse.ArgumentParser();p.add_argument("audit_json");p.add_argument("--out",default="build/argus-report.pdf");a=p.parse_args()
    print(render_report(Path(a.audit_json),Path(a.out)))
