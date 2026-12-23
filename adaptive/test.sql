-- No model calls, no retained samples; execute inside a transaction.
savepoint regression;
set local search_path=zorg5,public,pg_catalog;
do $$declare o uuid; r uuid; token text:=gen_random_uuid()::text;begin
 insert into observations(session_key,cue,via) values(token,token,'previous') returning id into o;
 insert into choices values(o,1,token,2,true);
 insert into receipts(session_key,turn_id,call_id,tool,digest,observation,pos) values(token,token,token,'fixture',repeat('a',64),o,1) returning id into r;
 perform verify(r,1,token);perform verify(r,1,token);perform tick();
 if (select w from links where cue=token) is distinct from 1 or (select count(*) from verdicts where receipt=r)<>1 then raise exception 'positive or replay';end if;
 perform verify(r,-1,token||'b');perform tick();if (select w from links where cue=token) is distinct from -1 then raise exception 'correction';end if;
 perform verify(r,0,token||'c');perform tick();if (select w from links where cue=token) is distinct from 0 then raise exception 'withdrawal';end if;
 begin update settings set adaptive=false;raise exception 'adaptive disabled';exception when check_violation then null;end;
end$$;
rollback to regression;
