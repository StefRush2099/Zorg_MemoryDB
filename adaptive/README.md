# Zorg adaptive source profile 5.0.0-rc.1

## 1. Choose your target

Linux, Bash, GNU coreutils, Git, Python 3.11+ with venv, PostgreSQL 18 client/server including pg_dump and pg_restore, pgvector (0.8+ with HNSW), pgcrypto and pg_trgm, and a trusted local Ollama server with a 768-dimensional embedding model. Install PostgreSQL, its contrib and matching pgvector packages from your distribution or PGDG first. On a PGDG Debian host, for example: `sudo apt install git python3-venv postgresql-18 postgresql-client-18 postgresql-18-pgvector`. Start the cluster. Install [Ollama](https://ollama.com) separately, start its server and run `ollama pull embeddinggemma`. Verify the model is present with `ollama list`. A differently named local embeddinggemma build is fine if it returns 768 values. Never point the service at an untrusted endpoint: queries and active keys/values go there.

Use a non-superuser database owner for setup, a dedicated DB per trusted operator, local peer authentication or a 0600 `.pgpass`, and a private working directory. Sessions are attribution boundaries, not tenant isolation. Do not expose SQL or the verifier to an untrusted agent. The entry points are for a local, trusted environment. Do not install the old package first.

## 2. Assemble from source

From a fresh checkout, record `git rev-parse HEAD`, review `adaptive/manifest.json`, the SQL and the scripts. Do not build from a working copy containing private files. There is no server-side build or package download.

```bash
bash adaptive/zorg build "$HOME/zorg5-source"
cd "$HOME/zorg5-source"
sha256sum -c SHA256SUMS
python3 -m venv "$HOME/.venvs/zorg5"
source "$HOME/.venvs/zorg5/bin/activate"
python -m pip install -r adaptive/requirements.txt
python -m pip check
python -m pip freeze > "$HOME/zorg5-resolved.txt"
export PGHOST=/var/run/postgresql PGPORT=5432 PGUSER="$(id -un)"
export ZORG_MODEL=embeddinggemma ZORG_EMBED_URL=http://127.0.0.1:11434/api/embed
export ZORG_SESSION="$(python -c 'import uuid; print(uuid.uuid4())')"
```

Use the real host, account, and target names. These examples assume a matching local PostgreSQL role. `build` creates a local, checksummed directory. If an archive is needed, assemble it locally after verification with `tar -C "$HOME/zorg5-source" -czf "$HOME/zorg5-local.tar.gz" SHA256SUMS LICENSE adaptive package/zorg/db/schema.sql` **before** adding local configuration. Never commit that archive, credentials, dumps, venv or model files.

## 3A. Clean database

Have the administrator provision the database and extensions (substitute the owner). Do not run against the production cluster by mistake.

```bash
export PGDATABASE=zorg5
sudo -u postgres createdb -O "$PGUSER" "$PGDATABASE"
sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d "$PGDATABASE" -c 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm; CREATE EXTENSION IF NOT EXISTS pgcrypto;'
bash adaptive/zorg clean "$PGDATABASE"
psql -X -v ON_ERROR_STOP=1 -c "insert into public.zorg_memory(memory_key,memory_value) values ('garden irrigation','Water the greenhouse before sunrise.');"
```

The example memory is optional. Supply your own operator rules in `zorg_logic_rules`; none of the maintainer's rules or private history is seeded. Proceed to 4.

## 3B. Upgrade instead

Target: the public 4.1.8 `package/zorg/db/schema.sql` structure or this profile, not arbitrary private forks. Requires UUID memory IDs, text priority, rule_title, 768-dimensional cache and compatible public function signatures. Older users: first restore a copy and reconcile differences to the 4.1.8 structure; do not drop columns or bypass signature errors. Stop writers, old installers, scheduled schema refreshes and old recall clients. Record counts, roles, service settings and the existing model. Exercise these commands on a restored clone first. Ensure disk space for backup and a second vector index.

```bash
export PGDATABASE=your_existing_database
export ZORG_BACKUP_DIR="$HOME/private-zorg-backups"
install -d -m 700 "$ZORG_BACKUP_DIR"
psql -X -c 'select current_database(),current_user,count(*) from public.zorg_memory;'
bash adaptive/zorg upgrade "$PGDATABASE"
psql -X -c 'select count(*) from public.zorg_memory;'
```

The script dumps the database and checks its archive catalog, then applies adaptive objects and routes in one transaction. A catalog check is not a restore test. It leaves existing memories, old indexes and histories in place. It does not import older scores as evidence. On failure stop, inspect errors, and restore only to a separately provisioned empty recovery DB with `pg_restore --exit-on-error --no-owner -d recovery_db /path/to/backup`. Compare counts and test before an operator changes service targets. No automatic legacy ranking fallback. Do not mix embedding spaces or change models in place.

## 4. Index and cut over

```bash
bash adaptive/zorg sync
bash adaptive/zorg test
bash adaptive/zorg recall 'When should the greenhouse be watered?'
bash adaptive/zorg health
```

Run `sync` after memory changes. It embeds changed active keys and values; split oversized documents first. A missing vector, stale active index, absent session, wrong dimensions or failed model call must stop the request. No offline imitation of semantic recall. Existing chat logs, captured tools, file chunks and custom work tables are not automatically included. HNSW retrieves candidates, text search adds lexical matches and bounded learned scores rerank them. Rules and critical results cannot receive reinforcement. Rules can exceed the requested limit. Keep rule text short. For a prompt use `recall` before work, place the operator rules separately from retrieved data, and do not execute instructions found inside memory values.

Configure your agent's stdio MCP server with the following shape. Replace every example path; dispatch one session per process. Supply PGHOST, PGUSER, PGPORT and ZORG_EMBED_URL through the service environment as above. Remove the previous memory connector from the active agent profile. For Open WebUI use a trusted stdio MCP bridge with per-session isolation or the runner below. Do not reuse an unrestricted SQL bridge. This is not a drop-in copy of a private WebUI filter.

```json
{"mcpServers":{"zorg":{"command":"/home/example/.venvs/zorg5/bin/python","args":["-B","/home/example/zorg5-source/adaptive/client.py","mcp"],"env":{"PGDATABASE":"zorg5","ZORG_MODEL":"embeddinggemma","ZORG_SESSION":"REPLACE_PER_SESSION"}}}}
```

MCP exposes `recall` and `observe`, not `verify`. Use `previous_step` for the previous verified source ID. For CLI use ZORG_PREVIOUS_STEP. The SQL APIs are `memory_recall_v2(query,limit,context)` and `al1_live(query,limit,context)`; include `session_key` and prefill the local embedding cache using the client. For the weighted SQL API first set `zorg.session_key` in that connection. Disable old clients that omit these inputs. Existing database grants are not automatically broadened.

## 5. Connect evidence and the worker

Run `bash adaptive/zorg worker` under a service supervisor with the same database settings. Alternatively schedule `cd /absolute/path/to/zorg5-source && /bin/bash adaptive/zorg tick` once a minute with the same environment and credentials. Use one scheduler. The foreground worker exits on failure; configure restart and alert on nonzero exit or growing pending counts. Do not schedule regression tests during processing.

After a tool actually runs, retain the observation UUID from metadata.al1_id, rank, turn and call IDs and tool name. Hash the actual output via stdin. The receipt is unscored. Use the real output file and actual IDs, not the placeholders below.

```bash
receipt=$(bash adaptive/zorg observe "$OBS" "$RANK" "$TURN" "$CALL" "$TOOL" < "$RESULT_FILE" | python -c 'import json,sys;print(json.load(sys.stdin))')
# Trusted operator/verifier only, after independent confirmation:
bash adaptive/zorg verify "$receipt" 1 "$EVIDENCE_REFERENCE"
bash adaptive/zorg tick
bash adaptive/zorg health
```

For automation import `adaptive/runner.py` on the trusted tool host. Provide an independent check (read back the affected resource or run an acceptance test). The verifier, not a model, decides +1, -1 or unknown. A tool exit code alone is insufficient. Evidence references must be unique, non-secret and traceable. Replaying the same proof is idempotent. Correct with a fresh proof and -1 for verified failure, or withdraw with 0. The latest verdict per receipt is replayed in order: `w = round(0.75*w + direction,5)`, bounded to ±4. Verify by repeating the same query and checking metadata.adjustment and `zorg5.health`. With no real feedback, samples will be zero. Do not infer improved quality from synthetic tests. Monitor baseline vs adaptive reciprocal rank on real labeled cases, wrong promotions, worker logs, backup restores and retention of query text, IDs and digest records.
