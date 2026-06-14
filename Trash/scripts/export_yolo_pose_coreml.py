from pathlib import Path
import shutil

from ultralytics import YOLO


ROOT = Path(__file__).resolve().parents[1]
SOURCE_MODEL = ROOT / "yolo11n-pose.pt"
APP_DIR = ROOT / "Soccer Form Check"
OUTPUT_NAME = "yolo11n-pose.mlpackage"


def main() -> None:
    if not SOURCE_MODEL.exists():
        raise FileNotFoundError(f"Source model not found: {SOURCE_MODEL}")

    model = YOLO(str(SOURCE_MODEL))
    exported_path = Path(
        model.export(
            format="coreml",
            imgsz=640,
            nms=False,
            half=False,
            int8=False,
        )
    )

    destination = APP_DIR / OUTPUT_NAME
    if destination.exists():
        shutil.rmtree(destination)

    shutil.move(str(exported_path), str(destination))
    print(f"Exported Core ML pose model to: {destination}")


if __name__ == "__main__":
    main()
