from pathlib import Path
import shutil
from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]
APP_DIR = ROOT / "Soccer Form Check"

def export_model(model_name: str, output_name: str):
    source_model = ROOT / model_name
    if not source_model.exists():
        raise FileNotFoundError(f"Source model not found: {source_model}")

    print(f"\n🚀 Exporting {model_name} to CoreML (FP16)...")
    model = YOLO(str(source_model))
    
    # Export to CoreML format with FP16 (half=True) and no NMS (nms=False)
    exported_path = Path(
        model.export(
            format="coreml",
            imgsz=640,
            nms=False,
            half=True,
            int8=False,
        )
    )

    destination = APP_DIR / output_name
    if destination.exists():
        shutil.rmtree(destination)

    shutil.move(str(exported_path), str(destination))
    print(f"✅ Exported {output_name} to: {destination}")

def main() -> None:
    print("Starting YOLO CoreML export process...")
    # 1. Pose model
    export_model("yolo11n-pose.pt", "yolo11n-pose.mlpackage")
    # 2. Object detection model (ball)
    export_model("yolo11n.pt", "yolo11n.mlpackage")
    print("\n🎉 All models exported successfully!")

if __name__ == "__main__":
    main()
