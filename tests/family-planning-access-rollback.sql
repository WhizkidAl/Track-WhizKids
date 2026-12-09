-- Transaction-only permission regression test, using synthetic plan content.
-- Run as database administrator; verified test identities are selected from
-- existing accounts but no changes or invitations survive the rollback.
begin;
do $$
declare
  w uuid; pid uuid; co uuid; par uuid; vw uuid; outsider uuid; co_email text; par_email text; vw_email text;
  proposal_id uuid; n bigint; denied boolean;
begin
  select participant_id,coordinator_id into strict pid,co from public.family_plan_workspaces where active order by created_at limit 1;
  select lower(email) into strict co_email from auth.users where id=co;
  select id,lower(email) into strict par,par_email from auth.users where id<>co and email_confirmed_at is not null order by id limit 1;
  select id,lower(email) into strict vw,vw_email from auth.users where id not in (co,par) and email_confirmed_at is not null order by id limit 1;
  select id into strict outsider from auth.users where id not in (co,par,vw) and email_confirmed_at is not null order by id limit 1;
  insert into public.family_plan_workspaces(participant_id,title,purpose,coordinator_id,required_parent_roles)
    values(pid,'ROLLBACK TEST','Synthetic test only',co,array['parent_1']::text[]) returning id into w;
  insert into private.family_plan_access(plan_id,email,label,role,bound_user_id,granted_by,consent_attested_at) values
    (w,co_email,'Test coordinator','coordinator',co,co,null),
    (w,par_email,'Test parent','parent_1',par,co,now()),
    (w,vw_email,'Test viewer','viewer',vw,co,now());
  insert into public.family_plan_sections(plan_id,section_key,position,title,prompts)
    values(w,'test',1,'Synthetic section','[{"id":"question","label":"Synthetic question"}]');
  perform set_config('request.jwt.claim.sub',co::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',co,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  if current_user<>'authenticated' or auth.uid() is distinct from co then raise exception 'Role simulation failed'; end if;
  select count(*) into n from public.family_plan_workspaces where id=w;
  if n<>1 then raise exception 'Coordinator cannot read test workspace'; end if;
  insert into public.family_plan_entries(plan_id,section_key,prompt_key,kind,payload)
    values(w,'test','question','proposal','{"title":"Synthetic proposal"}') returning id into proposal_id;
  if not exists(select 1 from public.family_plan_entries where id=proposal_id and author_id=co and author_role='coordinator') then raise exception 'Attribution failed'; end if;
  if not private.family_plan_file_access(w::text||'/'||co::text||'/test.pdf',true) then raise exception 'Coordinator file upload denied'; end if;
  denied:=false;
  begin
    insert into public.family_plan_entries(plan_id,section_key,prompt_key,parent_id,kind,payload)
      values(w,'test','question',proposal_id,'decision','{"choice":"confirm"}');
  exception when others then denied:=true; end;
  if not denied then raise exception 'Coordinator allowed to approve as parent'; end if;
  execute 'reset role';

  perform set_config('request.jwt.claim.sub',par::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',par,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  select count(*) into n from public.family_plan_workspaces where id=w;
  if n<>1 then raise exception 'Parent cannot read own workspace'; end if;
  insert into public.family_plan_entries(plan_id,section_key,prompt_key,parent_id,kind,payload)
    values(w,'test','question',proposal_id,'decision','{"choice":"veto","text":"Synthetic veto"}');
  if not exists(select 1 from public.family_plan_entries where parent_id=proposal_id and author_id=par and author_role='parent_1' and payload->>'choice'='veto') then raise exception 'Parent decision not attributed'; end if;
  denied:=false;
  begin
    perform public.family_plan_manage_member(w,'synthetic@example.invalid','Synthetic','viewer',true,false);
  exception when others then denied:=true; end;
  if not denied then raise exception 'Parent can grant new workspace access'; end if;
  execute 'reset role';

  perform set_config('request.jwt.claim.sub',vw::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',vw,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  select count(*) into n from public.family_plan_workspaces where id=w;
  if n<>1 then raise exception 'Viewer cannot read own workspace'; end if;
  denied:=false;
  begin
    insert into public.family_plan_entries(plan_id,section_key,prompt_key,kind,payload)
      values(w,'test','question','response','{"text":"Must not save"}');
  exception when others then denied:=true; end;
  if not denied then raise exception 'Viewer allowed to write'; end if;
  if private.family_plan_file_access(w::text||'/'||vw::text||'/test.pdf',true) then raise exception 'Viewer allowed upload'; end if;
  execute 'reset role';

  perform set_config('request.jwt.claim.sub',outsider::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  if exists(select 1 from public.family_plan_workspaces where id=w) or exists(select 1 from public.family_plan_sections where plan_id=w) or exists(select 1 from public.family_plan_entries where plan_id=w) then raise exception 'Unassigned account can read workspace'; end if;
  if private.family_plan_file_access(w::text||'/'||co::text||'/test.pdf',false) then raise exception 'Unassigned account can read file'; end if;
  denied:=false;
  begin
    perform public.family_plan_roster(w);
  exception when others then denied:=true; end;
  if not denied then raise exception 'Unassigned account can read roster'; end if;
  execute 'reset role';

  -- Revoke the synthetic parent and verify immediate denial.
  update private.family_plan_access set active=false where plan_id=w and bound_user_id=par;
  perform set_config('request.jwt.claim.sub',par::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',par,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  if exists(select 1 from public.family_plan_workspaces where id=w) then raise exception 'Revoked access still active'; end if;
  execute 'reset role';
  perform set_config('request.jwt.claim.sub','',true);
  perform set_config('request.jwt.claims','{}',true);
end $$;
rollback;
select 'PASS: coordinator read/write, attribution, parent veto, viewer restrictions, unassigned isolation, storage checks, revocation. All synthetic records rolled back.' as result;
