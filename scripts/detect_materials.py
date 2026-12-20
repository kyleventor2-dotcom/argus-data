"""YOLO inference adapter. Pixel boxes are not geographic geometries."""
from pathlib import Path
import json, os
from common import storage_download, sha256_file

def detect_images(image_paths, output_dir: Path, confidence: float):
    model_path=Path(os.getenv("YOLO_MODEL_PATH","weights/approved-model.pt"))
    if not model_path.exists() and os.getenv("YOLO_MODEL_STORAGE_KEY"):
        storage_download(os.environ["YOLO_MODEL_STORAGE_KEY"],model_path)
    if not model_path.exists():
        raise RuntimeError("Set YOLO_MODEL_PATH to approved weights or YOLO_MODEL_STORAGE_KEY to a private argus-private object key.")
    try:
        from ultralytics import YOLO
    except ImportError as exc:
        raise RuntimeError("Install the worker requirements, including ultralytics.") from exc
    expected=os.getenv("YOLO_MODEL_SHA256")
    if expected and sha256_file(model_path).lower()!=expected.lower():
        raise RuntimeError("The downloaded model weights SHA-256 does not match YOLO_MODEL_SHA256.")
    model=YOLO(str(model_path)); output_dir.mkdir(parents=True,exist_ok=True); results=[]
    for image in image_paths:
        predictions=model.predict(source=str(image),conf=confidence,save=False,verbose=False)
        for pred in predictions:
            names=pred.names or {}
            boxes=pred.boxes
            if boxes is None: continue
            for i in range(len(boxes)):
                xyxy=boxes.xyxy[i].tolist(); score=float(boxes.conf[i].item()); cls=int(boxes.cls[i].item())
                results.append({"class_label":str(names.get(cls,cls)),"model_confidence":score,"bbox":{"format":"pixel_xyxy","coordinates":xyxy},"source_image":str(image),"geographic_geometry":None,"processing_metadata":{"model_task":"object_detection","coordinate_space":"image_pixels","requires_georeferencing":True}})
    (output_dir/"detections.json").write_text(json.dumps(results,indent=2),encoding="utf-8")
    return results
