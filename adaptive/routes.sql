-- The public 4.1.8 weighted interface has ten columns. Incompatible forks must stop.
create or replace function public.zorg_weighted_recall_context(p_query text,p_limit integer default 10)
returns table(source_type text,source_id text,path text,line_start integer,line_end integer,priority text,content text,relevance_score numeric,score_reason text,weight_breakdown jsonb)
language sql as $$select source_type,source_id,path,line_start,line_end,priority,content,score,score_reason,metadata from zorg5.recall($1,$2,jsonb_build_object('session_key',current_setting('zorg.session_key',true)))$$;
create or replace function public.al1_live(q text,n integer,ctx jsonb)
returns table(source_type text,source_id text,path text,line_start integer,line_end integer,priority text,content text,recall_mode text,rank integer,score numeric,score_reason text,metadata jsonb)
language sql as $$select * from zorg5.recall($1,$2,$3)$$;
