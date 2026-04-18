from fastapi import FastAPI, UploadFile, File
from fastapi.responses import JSONResponse, FileResponse
import shutil
import os

# さっき作ったyolo_tracker.pyから関数を読み込む
from yolo_tracker import analyze_video

app = FastAPI()

# フォルダの準備（自動作成）
UPLOAD_DIR = "uploads"
OUTPUT_DIR = "outputs"
os.makedirs(UPLOAD_DIR, exist_ok=True)
os.makedirs(OUTPUT_DIR, exist_ok=True)

# アプリから動画を受け取って解析するエンドポイント
@app.post("/analyze")
async def analyze_endpoint(file: UploadFile = File(...)):
    try:
        # 1. 届いた動画を uploads/ フォルダに一時保存
        video_path = os.path.join(UPLOAD_DIR, file.filename)
        with open(video_path, "wb") as buffer:
            shutil.copyfileobj(file.file, buffer)
        
        print(f"\n📲 ----------------------------------------")
        print(f"動画を受信しました: {file.filename}")
        print(f"解析を開始します... (M4 GPUフル回転)")
        
        # 2. YOLOで解析実行！
        result_data = analyze_video(video_path, OUTPUT_DIR)
        
        print(f"✅ 解析が完了しました！")
        print(f"----------------------------------------\n")
        
        # 3. SwiftがデコードしやすいJSON形式でレスポンスを返す
        return JSONResponse(content={
            "status": "success",
            "video_id": file.filename,
            "download_url": f"/video/{file.filename}", # 解析済み動画のURL
            "frames": result_data["frames"] # SwiftDataに格納する座標の塊
        })

    except Exception as e:
        print(f"❌ エラー発生: {e}")
        return JSONResponse(status_code=500, content={"status": "error", "message": str(e)})

# アプリから「解析済みの動画」を再生・ダウンロードするための窓口
@app.get("/video/{filename}")
async def get_video(filename: str):
    name, ext = os.path.splitext(filename)
    analyzed_path = os.path.join(OUTPUT_DIR, f"{name}_analyzed{ext}")
    
    if os.path.exists(analyzed_path):
        return FileResponse(analyzed_path, media_type="video/mp4")
    return JSONResponse(status_code=404, content={"message": "動画が見つかりません"})

if __name__ == "__main__":
    import uvicorn
    # サーバーを起動 (ポート8000番)
    uvicorn.run(app, host="127.0.0.1", port=8000)