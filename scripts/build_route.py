"""Create a simple route geometry from ordered, user-supplied coordinates.
This is a visualization helper, not a routing or security-access analysis service.
"""
import json
from pathlib import Path

def build_route(coordinates, output_path: Path):
    if len(coordinates)<2: raise ValueError("At least two coordinate pairs are required.")
    if any(len(p)!=2 for p in coordinates): raise ValueError("Coordinates must be [longitude, latitude].")
    geo={"type":"FeatureCollection","features":[{"type":"Feature","properties":{"kind":"user_supplied_route_line"},"geometry":{"type":"LineString","coordinates":coordinates}}]}
    output_path.parent.mkdir(parents=True,exist_ok=True);output_path.write_text(json.dumps(geo,indent=2),encoding="utf-8");return output_path
