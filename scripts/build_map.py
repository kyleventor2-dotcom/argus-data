"""Build a generalized MapLibre HTML view from a GeoJSON FeatureCollection."""
from pathlib import Path
from jinja2 import Environment, FileSystemLoader
import json

def build_map(geojson_path: Path, output_path: Path, title="Argus Asset Overview"):
    data=json.loads(geojson_path.read_text(encoding="utf-8"))
    env=Environment(loader=FileSystemLoader("templates"),autoescape=True)
    html=env.get_template("map_template.html").render(title=title,geojson=json.dumps(data))
    output_path.parent.mkdir(parents=True,exist_ok=True);output_path.write_text(html,encoding="utf-8");return output_path

if __name__=="__main__":
    import argparse
    p=argparse.ArgumentParser();p.add_argument("geojson");p.add_argument("--out",default="build/map.html");p.add_argument("--title",default="Argus Asset Overview");a=p.parse_args()
    print(build_map(Path(a.geojson),Path(a.out),a.title))
