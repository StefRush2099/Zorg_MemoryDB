"""Zorg adaptive profile: client never infers a verified outcome."""
import hashlib
import json
import os
import sys
import urllib.request

import psycopg
from psycopg.types.json import Jsonb
from psycopg.rows import dict_row

MODEL = os.environ['ZORG_MODEL']


def embed(text):
    data = json.dumps({'model': MODEL, 'input': text, 'truncate': False}).encode()
    url = os.environ.get('ZORG_EMBED_URL', 'http://127.0.0.1:11434/api/embed')
    req = urllib.request.Request(url, data, {'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=120) as response:
        v = json.load(response)['embeddings'][0]
    if len(v) != 768 or not any(v):
        raise ValueError('expected a nonzero 768-dimensional embedding')
    return json.dumps(v, allow_nan=False)


def connect():
    return psycopg.connect('', row_factory=dict_row)


def sync():
    with connect() as db:
        if not db.execute('select 1 from zorg5.settings where model=%s', (MODEL,)).fetchone():
            raise ValueError('model mismatch')
        rows = db.execute('''select s.* from zorg5.sources s left join zorg5.documents d using(target)
            where d.body is distinct from s.body or d.model is distinct from %s''', (MODEL,)).fetchall()
        for row in rows:
            db.execute('''insert into zorg5.documents values(%s,%s,%s,%s::vector)
                on conflict(target) do update set body=excluded.body,model=excluded.model,embedding=excluded.embedding''',
                (row['target'], row['body'], MODEL, embed(row['body'])))
            db.commit()
        db.execute('delete from zorg5.documents d where not exists(select from zorg5.sources s where s.target=d.target)')
        return {'indexed': len(rows)}


def recall(query: str, limit: int = 10, previous_step: str = '') -> list[dict]:
    """Recall before work. Preserve each observation ID and rank for evidence attribution."""
    ctx = {'session_key': os.environ['ZORG_SESSION'], 'previous_step': previous_step}
    with connect() as db:
        db.execute('''insert into public.memory_query_embedding_cache
            (query_hash,query_text,embedding_provider,embedding_model,embedding_dim,embedding)
            values(md5(lower(btrim(%s))),%s,'local',%s,768,%s::vector)
            on conflict(query_hash,embedding_provider,embedding_model) do update
            set embedding=excluded.embedding,query_text=excluded.query_text,active=true,updated_at=now()''',
            (query, query, MODEL, embed(query)))
        return db.execute('select * from public.memory_recall_v2(%s,%s,%s)', (query,limit,Jsonb(ctx))).fetchall()


def observe(observation: str, rank: int, turn: str, call: str, tool: str, result_sha256: str) -> str:
    """Record an actual tool result digest, not raw content or an assertion of success."""
    session = os.environ['ZORG_SESSION']
    if not all(x.strip() for x in (session,turn,call,tool)):
        raise ValueError('empty identifier')
    with connect() as db:
        row = db.execute('''insert into zorg5.receipts as r(session_key,turn_id,call_id,tool,digest,observation,pos)
            select session_key,%s,%s,%s,%s,id,%s from zorg5.observations where id=%s and session_key=%s
            on conflict(session_key,turn_id,call_id) do update set digest=r.digest
            where (r.digest,r.observation,r.pos,r.tool)=(excluded.digest,excluded.observation,excluded.pos,excluded.tool)
            returning r.id''', (turn,call,tool,result_sha256,rank,observation,session)).fetchone()
        if not row:
            raise ValueError('wrong session or conflicting replay')
        return str(row['id'])


def run():
    mode, *args = sys.argv[1:]
    if mode == 'mcp':
        from mcp.server.fastmcp import FastMCP
        app = FastMCP('Zorg adaptive memory')
        app.tool()(recall)
        app.tool()(observe)
        app.run(transport='stdio')
        return
    if mode == 'sync':
        result = sync()
    elif mode == 'observe':
        result = observe(args[0], int(args[1]), *args[2:], hashlib.file_digest(sys.stdin.buffer, 'sha256').hexdigest())
    else:
        result = recall(args[0], previous_step=os.getenv('ZORG_PREVIOUS_STEP',''))
    print(json.dumps(result, default=str))


if __name__ == '__main__':
    run()
