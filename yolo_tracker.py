import cv2
import csv
import os
from ultralytics import YOLO

def preload_models():
    """サーバー起動時に一度だけ呼び出し、モデルをメモリに保持する"""
    print("🔄 YOLOモデルをプリロード中...")
    pose_model = YOLO("yolo11n-pose.pt")
    ball_model = YOLO("yolo11n.pt")
    print("✅ モデルのプリロード完了")
    return pose_model, ball_model

def analyze_video(video_path: str, output_dir: str,
                  pose_model=None, ball_model=None, frame_skip: int = 2):
    """
    動画を読み込み、YOLOv11で解析して結果を返すメイン関数
    
    Args:
        video_path: 入力動画のパス
        output_dir: 出力先ディレクトリ
        pose_model: プリロード済みの姿勢推定モデル（Noneなら内部で読み込む）
        ball_model: プリロード済みのボール検知モデル（Noneなら内部で読み込む）
        frame_skip: 何フレームに1回解析するか（2 = 2フレームに1回）
    """
    # 1. 準備 (モデルと入出力)
    if pose_model is None or ball_model is None:
        pose_model, ball_model = _init_models()
    
    cap, out, fps, width, height, output_video_path, output_csv_path = _setup_io(video_path, output_dir)

    frame_index = 0
    json_frames = [] # Swiftに返すためのJSONデータ

    # 2. 解析ループ
    with open(output_csv_path, mode='w', newline='') as f:
        writer = csv.writer(f)
        _write_csv_header(writer)

        while cap.isOpened():
            ret, frame = cap.read()
            if not ret:
                break

            # フレームスキップ: 全フレーム解析しなくても精度は十分
            if frame_index % frame_skip != 0:
                out.write(frame)  # 未解析フレームはそのまま書き出し
                frame_index += 1
                continue

            # 1フレームの解析
            frame_data, annotated_frame = _process_frame(frame, pose_model, ball_model, frame_index)
            
            # 結果の保存 (CSV/動画/JSON)
            _save_frame_results(writer, frame_data, json_frames)
            out.write(annotated_frame)
            
            frame_index += 1

    # 3. 終了処理
    cap.release()
    out.release()
    
    print(f"📊 解析完了: 総フレーム {frame_index}, 解析フレーム {len(json_frames)}")
    
    return {
        "analyzed_video_path": output_video_path,
        "csv_path": output_csv_path,
        "frames": json_frames
    }

# --- 内部用ヘルパー関数 ---

def _init_models():
    """モデルの読み込み (M4 Macのパワーを引き出す 'mps' 指定)"""
    pose_model = YOLO("yolo11n-pose.pt")
    ball_model = YOLO("yolo11n.pt")
    return pose_model, ball_model

def _setup_io(video_path, output_dir):
    """動画の読み込みと書き出しの準備"""
    filename = os.path.basename(video_path)
    name, ext = os.path.splitext(filename)
    output_video_path = os.path.join(output_dir, f"{name}_analyzed{ext}")
    output_csv_path = os.path.join(output_dir, f"{name}.csv")

    cap = cv2.VideoCapture(video_path)
    fps = int(cap.get(cv2.CAP_PROP_FPS))
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))

    fourcc = cv2.VideoWriter_fourcc(*'mp4v')
    out = cv2.VideoWriter(output_video_path, fourcc, fps, (width, height))
    
    return cap, out, fps, width, height, output_video_path, output_csv_path

def _write_csv_header(writer):
    """CSVのヘッダーを作成"""
    header = ['frame_index', 'person_box', 'ball_box']
    for i in range(17):
        header.extend([f'kp_{i}_x', f'kp_{i}_y', f'kp_{i}_conf'])
    writer.writerow(header)

def _process_frame(frame, pose_model, ball_model, frame_index):
    """1フレーム分の検知と描画を行う"""
    # 推論 (MPSデバイス指定)
    pose_results = pose_model(frame, device="mps", verbose=False)
    ball_results = ball_model(frame, device="mps", verbose=False, classes=[32])

    frame_data = {
        "frame_index": frame_index,
        "person_box": [],
        "keypoints": [],
        "ball_box": None,
        "csv_kps": [] # CSV用の一時データ
    }

    # ボール検知
    if len(ball_results) > 0 and len(ball_results[0].boxes) > 0:
        frame_data["ball_box"] = ball_results[0].boxes[0].xyxy[0].tolist()

    # 人物・骨格検知
    if len(pose_results) > 0 and pose_results[0].keypoints is not None:
        pose_res = pose_results[0]
        if len(pose_res.boxes) > 0:
            frame_data["person_box"] = pose_res.boxes[0].xyxy[0].tolist()
            
        if len(pose_res.keypoints) > 0:
            for kp in pose_res.keypoints.data[0].tolist():
                x, y, conf = kp[0], kp[1], kp[2]
                frame_data["keypoints"].append({"x": x, "y": y, "confidence": conf})
                frame_data["csv_kps"].extend([f"{x:.2f}", f"{y:.2f}", f"{conf:.4f}"])

    # 描画済みフレームの作成
    annotated_frame = pose_results[0].plot()
    if frame_data["ball_box"] is not None:
        annotated_frame = ball_results[0].plot(img=annotated_frame)
        
    return frame_data, annotated_frame

def _save_frame_results(writer, frame_data, json_frames):
    """結果をCSVとJSON配列に保存"""
    csv_row = [frame_data["frame_index"], frame_data["person_box"], frame_data["ball_box"]]
    csv_row.extend(frame_data["csv_kps"])
    writer.writerow(csv_row)
    
    # 不要な一時データを消して保存
    del frame_data["csv_kps"]
    json_frames.append(frame_data)