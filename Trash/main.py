from fastapi import FastAPI, UploadFile, File
from fastapi.responses import JSONResponse, FileResponse
import shutil
import os
import uuid
from pydantic import BaseModel
import httpx
from pathlib import Path

# さっき作ったyolo_tracker.pyから関数を読み込む
from yolo_tracker import analyze_video, preload_models

app = FastAPI()

# フォルダの準備（自動作成）
UPLOAD_DIR = Path("uploads")
OUTPUT_DIR = Path("outputs")
UPLOAD_DIR.mkdir(exist_ok=True)
OUTPUT_DIR.mkdir(exist_ok=True)

# サーバー起動時にモデルをプリロード（リクエストごとの読み込みを回避）
pose_model, ball_model = preload_models()

# アプリから動画を受け取って解析するエンドポイント
@app.post("/analyze")
async def analyze_endpoint(file: UploadFile = File(...)):
    try:
        # 1. セキュリティ対策: オリジナルのファイル名は使わず UUID で安全な名前を生成
        file_extension = Path(file.filename).suffix
        if not file_extension:
            file_extension = ".mp4" # デフォルト
        
        safe_filename = f"{uuid.uuid4()}{file_extension}"
        video_path = UPLOAD_DIR / safe_filename
        
        # ファイルを保存
        with video_path.open("wb") as buffer:
            shutil.copyfileobj(file.file, buffer)
        
        print(f"\n📲 ----------------------------------------")
        print(f"動画を受信・安全に保存しました: {safe_filename} (元: {file.filename})")
        print(f"解析を開始します...")
        
        # 2. YOLOで解析実行 (プリロード済みモデルを渡す)
        result_data = analyze_video(str(video_path), str(OUTPUT_DIR),
                                    pose_model=pose_model, ball_model=ball_model)
        
        print(f"✅ 解析が完了しました！")
        print(f"----------------------------------------\n")
        
        # 3. SwiftがデコードしやすいJSON形式でレスポンスを返す
        return JSONResponse(content={
            "status": "success",
            "video_id": safe_filename,
            "download_url": f"/video/{safe_filename}", 
            "frames": result_data["frames"]
        })

    except Exception as e:
        print(f"❌ エラー発生: {e}")
        return JSONResponse(status_code=500, content={"status": "error", "message": str(e)})

# MARK: - フィードバック生成エンドポイント (Ollama連携)

class FeedbackRequest(BaseModel):
    total_score: int
    skill_type: str

@app.post("/feedback")
async def generate_feedback(req: FeedbackRequest):
    try:
        # Ollama のローカル API にリクエストを送信
        # プロンプトを構築
        prompt = f"""あなたはプロのサッカーコーチです。
生徒の「{req.skill_type}」の動作を分析した結果、総合スコアは 100点中 {req.total_score}点 でした。
ボディのスコアは「{req.body_score}」、足のスコアは「{req.foot_score}」でした。
このスコアに基づいて、改善のための具体的で励ましになるアドバイスを日本語で2〜3文で出力してください。
挨拶や余計な説明は省き、アドバイスの本文のみを出力してください。また、選手本人が実行できるアドバイスのみにしてください
具体的に修正すべき点をいくつか提案してください。
"""
        
        print(f"🤖 Ollama にフィードバック生成をリクエスト中... (スコア: {req.total_score})")
        
        async with httpx.AsyncClient() as client:
            print(f"📡 Ollama にリクエスト送信中... (モデル: gemma4:latest)")
            try:
                response = await client.post("http://localhost:11434/api/generate", json={
                    "model": "gemma4:latest",  # 明示的に :latest を指定
                    "prompt": prompt,
                    "stream": False
                }, timeout=90.0) # タイムアウトを少し長めに設定
                
                if response.status_code != 200:
                    print(f"⚠️ Ollama がステータスコード {response.status_code} を返しました: {response.text}")
                
                response.raise_for_status()
                data = response.json()
                feedback_text = data.get("response", "").strip()
                
                if not feedback_text:
                    feedback_text = "スコアに基づいたアドバイスを生成できませんでしたが、基礎練習を継続してください！"
                    
                print(f"✅ フィードバック生成完了: {feedback_text}")
                return {"feedback": feedback_text}
            
            except httpx.ConnectError:
                print("❌ Ollama サーバーに接続できません。Ollama が起動しているか確認してください。")
                raise
            except httpx.TimeoutException:
                print("❌ Ollama の応答がタイムアウトしました。モデルの読み込みに時間がかかっている可能性があります。")
                raise
            except Exception as e:
                import traceback
                print(f"❌ Ollama リクエスト中に予期しないエラーが発生しました:\n{traceback.format_exc()}")
                raise
            
    except Exception as e:
        # 最終的なフォールバック
        return {"feedback": f"素晴らしいトライです！スコアは {req.total_score}点 でした。さらに反復練習を続けてフォームを定着させましょう。"}


# アプリから「解析済みの動画」を再生・ダウンロードするための窓口
@app.get("/video/{filename}")
async def get_video(filename: str):
    # セキュリティ対策: パス・トラバーサルを防ぐためファイル名のみを取り出す
    safe_name = Path(filename).name
    name, ext = os.path.splitext(safe_name)
    analyzed_path = OUTPUT_DIR / f"{name}_analyzed{ext}"
    
    if analyzed_path.exists():
        return FileResponse(str(analyzed_path), media_type="video/mp4")
    return JSONResponse(status_code=404, content={"message": "動画が見つかりません"})

if __name__ == "__main__":
    import uvicorn
    # サーバーを起動 (ポート8000番)
    uvicorn.run(app, host="127.0.0.1", port=8000)