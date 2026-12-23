-- Portable adaptive profile for the public 4.1.8 schema. Run as the database owner.
create schema if not exists zorg5;
revoke all on schema zorg5 from public;
set local search_path=zorg5,public,pg_catalog;
create table if not exists settings(singleton boolean primary key default true check(singleton), adaptive boolean not null default true check(adaptive), model text not null check(length(model)>0));
insert into settings(model) values(:'model') on conflict do nothing;
select 1 / count(*) from settings where adaptive and model=:'model';
create table if not exists observations(id uuid primary key default gen_random_uuid(),session_key text not null,cue text not null,via text not null,seen timestamptz default clock_timestamp());
create table if not exists choices(observation uuid references observations, pos int, target text not null, base_pos int not null, eligible boolean not null,primary key(observation,pos));
create table if not exists receipts(id uuid primary key default gen_random_uuid(),session_key text not null,turn_id text not null,call_id text not null,tool text not null,digest text not null check(digest ~ '^[0-9a-f]{64}$'),observation uuid not null,pos int not null,foreign key(observation,pos) references choices,unique(session_key,turn_id,call_id));
create table if not exists verdicts(seq bigint generated always as identity primary key,receipt uuid not null references receipts,proof text unique not null check(length(btrim(proof))>0),direction int not null check(direction in (-1,0,1)),applied boolean not null default false,created timestamptz default clock_timestamp());
create index if not exists verdict_by_receipt on verdicts(receipt,seq desc);
create table if not exists links(cue text,via text,target text,w numeric not null check(abs(w)<=4),primary key(cue,via,target));
create index if not exists link_target on links(target,via);
create table if not exists documents(target text primary key,body text not null,model text not null,embedding vector(768) not null);
create index if not exists zorg5_hnsw on documents using hnsw(embedding vector_cosine_ops);
create or replace view sources as select id::text target,concat_ws(E'\n',memory_key,memory_value) body,memory_priority::text priority from public.zorg_memory where memory_active and length(concat_ws('',memory_key,memory_value))>0;
create or replace view latest as select distinct on (v.receipt) v.*,o.cue,o.via,c.target,c.pos,c.base_pos from verdicts v join receipts r on r.id=v.receipt join choices c on (c.observation,c.pos)=(r.observation,r.pos) join observations o on o.id=c.observation order by v.receipt,v.seq desc;
create or replace function tick() returns integer language plpgsql set search_path=zorg5,public,pg_catalog as $$
declare rec record; d integer; val numeric; n integer:=0; begin
 if not pg_try_advisory_xact_lock(50413091) then return 0; end if;
 for rec in select distinct cue,via,target from latest where not applied limit 100 loop
  val:=0;
  for d in select direction from latest where (cue,via,target)=(rec.cue,rec.via,rec.target) and direction<>0 order by seq loop
   val:=round(val*0.75+d,5);
  end loop;
  insert into links values(rec.cue,rec.via,rec.target,val) on conflict(cue,via,target) do update set w=excluded.w;
  update verdicts set applied=true where not applied and receipt in (select receipt from latest where (cue,via,target)=(rec.cue,rec.via,rec.target));n:=n+1;
 end loop;return n;end$$;
create or replace function verify(r uuid,d integer,p text) returns void language plpgsql set search_path=zorg5,public,pg_catalog as $$begin
 perform pg_advisory_xact_lock(50413091);
 if not exists(select from receipts a join observations o on o.id=a.observation and o.session_key=a.session_key join choices c on c.observation=o.id and c.pos=a.pos where a.id=r and c.eligible) then raise exception 'ineligible receipt';end if;
 insert into verdicts(receipt,direction,proof) values(r,d,p) on conflict(proof) do nothing;
 if not exists(select from verdicts where proof=p and receipt=r and direction=d) then raise exception 'proof reused';end if;
end$$;
create or replace view health as select (select count(*) from observations) queries,(select count(*) from receipts) observed,(select count(*) from verdicts where not applied) pending,count(*) filter(where direction<>0) samples,avg(1.0/base_pos) filter(where direction=1) baseline_mrr,avg(1.0/pos) filter(where direction=1) adaptive_mrr,count(*) filter(where direction=-1 and pos<base_pos) wrong_promotions from latest;
create or replace function recall(q text,n integer,ctx jsonb) returns table(source_type text,source_id text,path text,line_start integer,line_end integer,priority text,content text,recall_mode text,rank integer,score numeric,score_reason text,metadata jsonb) language plpgsql set search_path=zorg5,public,pg_catalog as $$
declare cue0 text:=lower(btrim(q));prev text:=coalesce(ctx->>'previous_step','');sid text:=nullif(btrim(ctx->>'session_key'),'');rid uuid;vec vector(768);m text;lim int:=least(100,greatest(1,n));begin
 select model into strict m from settings where adaptive;
 if sid is null or nullif(cue0,'') is null then raise exception 'session_key and query required';end if;
 select embedding into strict vec from public.memory_query_embedding_cache where active and query_hash=md5(cue0) and embedding_model=m and embedding_provider='local' and embedding_dim=768;
 if exists(select from sources s where not exists(select from documents a where a.target=s.target and a.body=s.body and a.model=m)) then raise exception 'index incomplete: run sync';end if;
 insert into observations(session_key,cue,via) values(sid,cue0,prev) returning id into rid;
 return query with neighbors as materialized (select a.target,1-(a.embedding <=> vec) sim from documents a where a.model=m order by a.embedding <=> vec limit greatest(64,lim*3)), candidates as (
 select 'memory'::text typ,s.target k,s.priority pr,s.body txt,100*coalesce(b.sim,0)::numeric+25*ts_rank_cd(to_tsvector('simple',s.body),plainto_tsquery('simple',q))::numeric raw,coalesce((select l.w from links l where l.target=s.target and l.via in ('',prev) and (l.cue=cue0 or (length(cue0)>=12 and similarity(l.cue,cue0)>=0.65)) order by (l.cue=cue0) desc,(l.via=prev) desc,similarity(l.cue,cue0) desc,l.cue limit 1),0) delta from sources s left join neighbors b on b.target=s.target where b.target is not null or to_tsvector('simple',s.body) @@ plainto_tsquery('simple',q)
 union all select 'logic_rule',a.id::text,a.priority,concat_ws(E'\n',a.rule_title,a.rule_text),1000::numeric,0 from public.zorg_logic_rules a where a.active and (a.priority='critical' or to_tsvector('simple',a.rule_text) @@ plainto_tsquery('simple',q))),
 protected as (select *,case when typ='logic_rule' then 0 when pr='critical' then 1 else 2 end tier from candidates),
 ranked as (select *,row_number() over(order by tier,raw desc,k)::int orig,row_number() over(order by tier,raw+case when tier=2 then delta else 0 end desc,k)::int final from protected),
 saved as (insert into choices select rid,final,k,orig,tier=2 from ranked where final<=lim or tier=0 returning pos)
 select typ,k,null::text,null::integer,null::integer,pr,txt,'adaptive'::text,final,raw+case when tier=2 then delta else 0 end,'hybrid + verified outcomes'::text,jsonb_build_object('al1_id',rid,'base_rank',orig,'mandatory',tier=0,'adjustment',case when tier=2 then delta else 0 end) from ranked join saved on final=pos order by final;
end$$;
create or replace function public.memory_recall_v2(p_query text,p_limit integer default 10,p_context jsonb default '{}') returns table(source_type text,source_id text,path text,line_start integer,line_end integer,priority text,content text,recall_mode text,rank integer,score numeric,score_reason text,metadata jsonb) language sql as $$select * from zorg5.recall($1,$2,$3)$$;
revoke execute on all functions in schema zorg5 from public;
