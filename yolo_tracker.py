import cv2
import csv
import os
from ultralytics import YOLO

def analyze_video(video_path: str, output_dir: str):
    """
    動画を読み込み、YOLOv11で解析して結果を返す関数
    """
    # 1. モデルの読み込み (M4 Macのパワーを引き出す 'mps' 指定)
    # 初回のみモデルファイルが自動ダウンロードされます
    model = YOLO("yolo11n-pose.pt")

    # 2. 出力パスの設定
    filename = os.path.basename(video_path)
    name, ext = os.path.splitext(filename)
    output_video_path = os.path.join(output_dir, f"{name}_analyzed{ext}")
    output_csv_path = os.path.join(output_dir, f"{name}.csv")

    # 3. 動画の読み込み準備
    cap = cv2.VideoCapture(video_path)
    fps = int(cap.get(cv2.CAP_PROP_FPS))
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))

    # 解析済み動画の書き出し設定
    fourcc = cv2.VideoWriter_fourcc(*'mp4v')
    out = cv2.VideoWriter(output_video_path, fourcc, fps, (width, height))

    frame_index = 0
    json_frames = [] # Swiftに返すためのJSONデータ

    # 4. CSVファイルを開いて1フレームずつ解析
    with open(output_csv_path, mode='w', newline='') as f:
        writer = csv.writer(f)
        
        # CSVのヘッダーを作成
        header = ['frame_index', 'person_box']
        for i in range(17):
            header.extend([f'kp_{i}_x', f'kp_{i}_y', f'kp_{i}_conf'])
        writer.writerow(header)

        while cap.isOpened():
            ret, frame = cap.read()
            if not ret:
                break

            # 推論実行（デバイスに mps を指定）
            results = model(frame, device="mps", verbose=False)

            # 1フレーム分のデータ構造（SwiftDataのモデルに合わせる）
            frame_data = {
                "frame_index": frame_index,
                "person_box": [],
                "keypoints": [],
                "ball_box": None # ボール検知モデルを追加した場合はここに入れる
            }

            # 人（骨格）が検知された場合
            if len(results) > 0 and results[0].keypoints is not None:
                result = results[0]
                
                # バウンディングボックス（人を囲む枠）
                if len(result.boxes) > 0:
                    box = result.boxes[0].xyxy[0].tolist() # [x1, y1, x2, y2]
                    frame_data["person_box"] = box
                    
                # キーポイント（17個の関節）
                if len(result.keypoints) > 0:
                    kps = result.keypoints.data[0].tolist() 
                    csv_row = [frame_index, frame_data["person_box"]]
                    
                    for kp in kps:
                        x, y, conf = kp[0], kp[1], kp[2]
                        # JSON用に追加
                        frame_data["keypoints"].append({
                            "x": x,
                            "y": y,
                            "confidence": conf
                        })
                        # CSV用に追加
                        csv_row.extend([f"{x:.2f}", f"{y:.2f}", f"{conf:.4f}"])
                    
                    writer.writerow(csv_row)

            # 配列に保存
            json_frames.append(frame_data)
            
            # 骨格が書き込まれたフレームを動画として保存
            annotated_frame = results[0].plot()
            out.write(annotated_frame)
            
            frame_index += 1

    # 終了処理
    cap.release()
    out.release()
    
    return {
        "analyzed_video_path": output_video_path,
        "csv_path": output_csv_path,
        "frames": json_frames
    }