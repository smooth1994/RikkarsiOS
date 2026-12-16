"""Create a synthetic fixture matching BackupArchive and the Room entity columns in RikkaRs."""
import json
import sqlite3
import tempfile
import zipfile
from pathlib import Path
from uuid import UUID

assistant, provider, model, thread, node, first = [str(UUID(int=i)) for i in range(1, 7)]
settings = {
    "chatModelId": model,
    "providers": [{
        "id": provider, "type": "openai", "name": "Demo",
        "models": [{"id": model, "modelId": "demo-chat", "type": "CHAT"}],
        "baseUrl": "https://demo.invalid/v1?test=omitted", "tags": ["工作"],
        "apiKey": "omitted", "customHeaders": [{"name": "test", "value": "omitted"}],
    }],
    "assistants": [{"id": assistant, "name": "演示助手", "systemPrompt": "测试", "streamOutput": False}],
}
versions = [
    {"role": "assistant", "modelId": model, "parts": [{"type": "text", "text": "第一版"}]},
    {
        "role": "assistant", "modelId": model,
        "parts": [{"type": "reasoning", "reasoning": "推理"}, {"type": "text", "text": "第二版"}],
        "usage": {"totalTokens": 41}, "translation": "second",
    },
]
with tempfile.TemporaryDirectory() as temp:
    path = Path(temp) / "rikka_hub.db"
    db = sqlite3.connect(path)
    db.executescript("""
        CREATE TABLE ConversationEntity(id,title,assistant_id,chat_model_id,create_at,is_pinned,custom_system_prompt,folder_id);
        CREATE TABLE message_node(id, conversation_id, messages, select_index, hidden, node_index);
        CREATE TABLE conversation_folder(id,name);
        CREATE TABLE conversation_tags(id,display_name);
        CREATE TABLE conversation_tag_cross_ref(conversation_id,tag_id);
        CREATE TABLE favorites(type,ref_json);
        CREATE TABLE MemoryEntity(id,assistant_id,content,scope);
        INSERT INTO conversation_folder VALUES ('folder','收藏夹');
        INSERT INTO conversation_tags VALUES ('tag','测试');
    """)
    db.execute("INSERT INTO ConversationEntity VALUES (?,?,?,?,?,?,?,?)",
               (thread, "迁移演示", assistant, model, 1735001000000, 1, "演示", "folder"))
    db.execute("INSERT INTO conversation_tag_cross_ref VALUES (?,?)", (thread,"tag"))
    db.execute("INSERT INTO favorites VALUES (?,?)", ("node",json.dumps({"nodeId":node,"conversationId":thread})))
    db.execute("INSERT INTO MemoryEntity VALUES (?,?,?,?)", (1,assistant,"示例记忆","ASSISTANT"))
    db.execute("INSERT INTO message_node VALUES (?,?,?,?,?,?)", (node,thread,json.dumps(versions),1,0,1))
    db.execute("INSERT INTO message_node VALUES (?,?,?,?,?,?)", (first,thread,json.dumps([
        {"role":"user","parts":[{"type":"text","text":"请改写"}]}]),0,0,0))
    db.commit()
    db.close()
    with zipfile.ZipFile(Path(__file__).with_name("AndroidSample.zip"), "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("settings.json", json.dumps(settings))
        archive.write(path,"rikka_hub.db")
        archive.writestr("upload/example.txt","ignored")
