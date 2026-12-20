"""Prepare a small manifest for a Colab/Kaggle YOLO training handoff."""
from pathlib import Path
import json, os
from common import write_json

def main():
    dataset=Path(os.getenv("YOLO_DATASET_DIR","data/training"))
    images=list(dataset.rglob("*.jpg"))+list(dataset.rglob("*.png"))+list(dataset.rglob("*.jpeg")) if dataset.exists() else []
    manifest={"dataset_dir":str(dataset),"image_count":len(images),"model_family":"YOLO","training_platform":"Colab or Kaggle handoff","weights_are_not_committed":True,"note":"Review image licensing, labels, splits, and class definitions before training."}
    write_json(Path("build/yolo_training_handoff.json"),manifest);print(json.dumps(manifest,indent=2))
if __name__=="__main__": main()
