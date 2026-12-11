-- Collaborative Planning v1. Additive; no clinical content or participant identifiers.
create table public.family_plan_workspaces (
 id uuid primary key default gen_random_uuid(),
 participant_id uuid not null references public.participants(id),
 title text not null check(char_length(title) between 1 and 200),
 purpose text not null check(char_length(purpose) between 1 and 8000),
 coordinator_id uuid not null references auth.users(id),
 required_parent_roles text[] not null default array['parent_1','parent_2']::text[]
   check(cardinality(required_parent_roles) between 1 and 2 and required_parent_roles <@ array['parent_1','parent_2']::text[]),
 active boolean not null default true,
 created_at timestamptz not null default now()
);
create table private.family_plan_access (
 plan_id uuid not null references public.family_plan_workspaces(id),
 email text not null check(email=lower(trim(email)) and char_length(email) between 3 and 320),
 label text not null check(char_length(label) between 1 and 120),
 role text not null check(role in ('coordinator','parent_1','parent_2','contributor','viewer')),
 active boolean not null default true,
 bound_user_id uuid references auth.users(id),
 consent_attested_at timestamptz,
 granted_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 primary key(plan_id,email)
);
create unique index family_plan_single_parent_seat on private.family_plan_access(plan_id,role)
 where active and role in ('coordinator','parent_1','parent_2');
create table private.family_plan_access_history (
 id uuid primary key default gen_random_uuid(),
 plan_id uuid not null references public.family_plan_workspaces(id),
 actor_id uuid not null references auth.users(id),
 action text not null check(action in ('grant','revoke')),
 email text not null,
 label text not null,
 role text not null,
 created_at timestamptz not null default now()
);
alter table private.family_plan_access enable row level security;
alter table private.family_plan_access_history enable row level security;
revoke all on private.family_plan_access,private.family_plan_access_history from public,anon,authenticated;

create function private.family_plan_role(p_plan uuid)
returns text language sql stable security definer set search_path='' as $$
 select a.role from private.family_plan_access a
 join public.family_plan_workspaces w on w.id=a.plan_id
 join auth.users u on u.id=auth.uid() and lower(u.email)=a.email and u.email_confirmed_at is not null
 where a.plan_id=p_plan and a.active and w.active and auth.uid() is not null
 and a.bound_user_id=u.id
 and (a.role<>'coordinator' or w.coordinator_id=u.id)
 limit 1
$$;
revoke all on function private.family_plan_role(uuid) from public,anon;
grant usage on schema private to authenticated;
grant execute on function private.family_plan_role(uuid) to authenticated;

create table public.family_plan_sections (
 plan_id uuid not null references public.family_plan_workspaces(id),
 section_key text not null check(section_key ~ '^[a-z0-9_]{1,64}$'),
 position integer not null,
 title text not null check(char_length(title) between 1 and 200),
 purpose text not null default '',
 lead_label text not null default '',
 prompts jsonb not null default '[]'::jsonb check(jsonb_typeof(prompts)='array'),
 primary key(plan_id,section_key)
);
create table public.family_plan_entries (
 id uuid primary key default gen_random_uuid(),
 plan_id uuid not null,
 section_key text not null,
 prompt_key text,
 parent_id uuid,
 kind text not null check(kind in ('response','comment','correction','proposal','action','progress','resource','link','decision','synthesis','meeting')),
 payload jsonb not null check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=65000),
 author_id uuid not null references auth.users(id),
 author_label text not null,
 author_role text not null check(author_role in ('coordinator','parent_1','parent_2','contributor','viewer')),
 created_at timestamptz not null default now(),
 unique(plan_id,section_key,id),
 foreign key(plan_id,section_key) references public.family_plan_sections(plan_id,section_key),
 foreign key(plan_id,section_key,parent_id) references public.family_plan_entries(plan_id,section_key,id)
);
create index family_plan_entry_list on public.family_plan_entries(plan_id,section_key,created_at,id);
create index family_plan_entry_parent on public.family_plan_entries(parent_id);
create index family_plan_entry_author on public.family_plan_entries(author_id);

alter table public.family_plan_workspaces enable row level security;
alter table public.family_plan_sections enable row level security;
alter table public.family_plan_entries enable row level security;
revoke all on public.family_plan_workspaces,public.family_plan_sections,public.family_plan_entries from public,anon,authenticated;
grant select on public.family_plan_workspaces,public.family_plan_sections,public.family_plan_entries to authenticated;
grant insert(plan_id,section_key,prompt_key,parent_id,kind,payload) on public.family_plan_entries to authenticated;
create policy fp_workspace_read on public.family_plan_workspaces for select to authenticated using(private.family_plan_role(id) is not null);
create policy fp_section_read on public.family_plan_sections for select to authenticated using(private.family_plan_role(plan_id) is not null);
create policy fp_entry_read on public.family_plan_entries for select to authenticated using(private.family_plan_role(plan_id) is not null);
create policy fp_entry_create on public.family_plan_entries for insert to authenticated with check(
 author_id=auth.uid() and private.family_plan_role(plan_id) in ('coordinator','parent_1','parent_2','contributor')
 and (kind<>'decision' or private.family_plan_role(plan_id) in ('parent_1','parent_2'))
 and (kind not in ('synthesis','meeting') or private.family_plan_role(plan_id)='coordinator')
);
-- Entries are append-only. A correction/revised proposal is a new attributed record.
create function private.family_plan_stamp()
returns trigger language plpgsql security definer set search_path='' as $$
declare r text; target_kind text; target_prompt text; target_role text; target_author uuid;
begin
 r:=private.family_plan_role(new.plan_id);
 if auth.uid() is null or r is null or r='viewer' then raise exception 'No contribution access'; end if;
 new.id:=gen_random_uuid(); new.author_id:=auth.uid(); new.author_role:=r; new.created_at:=now();
 select a.label into new.author_label from private.family_plan_access a join auth.users u on u.id=auth.uid() and lower(u.email)=a.email where a.plan_id=new.plan_id and a.active;
 if new.parent_id is not null then
  select e.kind,e.prompt_key,e.author_role,e.author_id into target_kind,target_prompt,target_role,target_author from public.family_plan_entries e
   where e.plan_id=new.plan_id and e.section_key=new.section_key and e.id=new.parent_id;
  if not found then raise exception 'Linked entry must belong to this section'; end if;
  if new.prompt_key is null then new.prompt_key:=target_prompt; end if;
  if new.prompt_key is distinct from target_prompt then raise exception 'Linked entry must use the same question'; end if;
 end if;
 if new.prompt_key is not null and not exists (
  select 1 from public.family_plan_sections s cross join lateral jsonb_array_elements(s.prompts) p
   where s.plan_id=new.plan_id and s.section_key=new.section_key and p->>'id'=new.prompt_key
 ) then raise exception 'Unknown question'; end if;
 if new.kind='decision' then
  if r not in ('parent_1','parent_2') or new.parent_id is null or target_kind not in ('proposal','action') then raise exception 'Only a family decision-maker can decide a specific proposal'; end if;
  if coalesce(new.payload->>'choice','') not in ('confirm','changes','veto','defer') then raise exception 'Invalid decision'; end if;
 elsif new.kind='progress' then
  if new.parent_id is null or target_kind<>'action' or coalesce(new.payload->>'status','') not in ('requested','in_progress','blocked','completed','cancelled') then raise exception 'Progress must refer to an action'; end if;
 elsif new.kind in ('synthesis','meeting') and r<>'coordinator' then
  raise exception 'Only the coordinator can record a consolidated review';
 elsif new.kind='response' then
  if new.prompt_key is null or (new.payload->>'text' is null and new.payload->'choices' is null) then raise exception 'Select a question and add a response'; end if;
 elsif new.kind in ('proposal','action') then
  if char_length(trim(coalesce(new.payload->>'title',''))) not between 1 and 240 then raise exception 'A proposal or action needs a title'; end if;
  if new.parent_id is not null and target_kind in ('proposal','action') and target_author<>auth.uid() and r not in ('parent_1','parent_2','coordinator') then raise exception 'Reply or propose separately; do not revise another contributor’s proposal'; end if;
  if new.kind='action' and new.payload->>'due' is not null and (new.payload->>'due')<>'' then
   perform (new.payload->>'due')::date;
  end if;
 elsif new.kind='link' then
  if coalesce(new.payload->>'url','') !~* '^https://[^[:space:]]+$' then raise exception 'Use a valid HTTPS link'; end if;
 elsif new.kind='resource' then
  if not exists(select 1 from storage.objects o where o.bucket_id='family-plan-documents' and o.name=new.payload->>'path'
   and split_part(o.name,'/',1)=new.plan_id::text and split_part(o.name,'/',2)=auth.uid()::text) then raise exception 'Upload the file before sharing it'; end if;
  if new.payload->>'header_photo'='true' then
   if r not in ('coordinator','parent_1','parent_2') or new.payload->>'photo_permission' is distinct from 'true' or coalesce(new.payload->>'path','') !~* '\.(png|jpe?g)$' then raise exception 'A family photo requires an authorised image and consent'; end if;
  end if;
 elsif new.kind in ('comment','correction') then
  if trim(coalesce(new.payload->>'text',''))='' then raise exception 'Add your comment or correction'; end if;
 end if;
 return new;
end $$;
revoke all on function private.family_plan_stamp() from public,anon,authenticated;
create trigger family_plan_stamp before insert on public.family_plan_entries for each row execute function private.family_plan_stamp();

create function private.family_plan_roster_impl(p_plan uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text;
begin
 r:=private.family_plan_role(p_plan);
 if r is null then raise exception 'Not authorised'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('label',a.label,'role',a.role,'active',a.active,
 'self',exists(select 1 from auth.users u where u.id=auth.uid() and lower(u.email)=a.email),
 'signed_up',exists(select 1 from auth.users u where lower(u.email)=a.email and u.email_confirmed_at is not null and a.bound_user_id=u.id),
 'email',case when r='coordinator' then a.email else null end) order by
 case a.role when 'parent_1' then 1 when 'parent_2' then 2 when 'coordinator' then 3 else 4 end,a.label)
 from private.family_plan_access a where a.plan_id=p_plan and (a.active or r='coordinator')),'[]'::jsonb);
end $$;
revoke all on function private.family_plan_roster_impl(uuid) from public,anon;
grant execute on function private.family_plan_roster_impl(uuid) to authenticated;
create function public.family_plan_roster(p_plan uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select private.family_plan_roster_impl(p_plan)
$$;
revoke all on function public.family_plan_roster(uuid) from public,anon;
grant execute on function public.family_plan_roster(uuid) to authenticated;

create function private.family_plan_manage_impl(p_plan uuid,p_email text,p_label text,p_role text,p_consent boolean,p_revoke boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare e text:=lower(trim(p_email)); old_row private.family_plan_access; uid uuid;
begin
 if auth.uid() is null or private.family_plan_role(p_plan) is distinct from 'coordinator' then raise exception 'Coordinator access required'; end if;
 if e is null or e !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter a verified email address'; end if;
 select * into old_row from private.family_plan_access where plan_id=p_plan and email=e for update;
 if old_row.role='coordinator' then raise exception 'The coordinator cannot be reassigned here'; end if;
 if p_revoke then
  if old_row.email is null then raise exception 'No such member'; end if;
  update private.family_plan_access set active=false where plan_id=p_plan and email=e;
  insert into private.family_plan_access_history(plan_id,actor_id,action,email,label,role) values(p_plan,auth.uid(),'revoke',e,old_row.label,old_row.role);
 else
  if p_consent is distinct from true then raise exception 'Confirm family consent and verify the recipient before granting access'; end if;
  if p_role is null or p_role not in ('parent_1','parent_2','contributor','viewer') or trim(coalesce(p_label,''))='' then raise exception 'Choose a role and name'; end if;
  if old_row.email is not null and old_row.role<>p_role then raise exception 'A previous role cannot be reassigned here; review the membership history with the administrator'; end if;
  if p_role in ('parent_1','parent_2') and exists(select 1 from private.family_plan_access a where a.plan_id=p_plan and a.role=p_role and a.email<>e) then raise exception 'This family decision-maker seat has already been assigned; administrator review required'; end if;
  select u.id into uid from auth.users u where lower(u.email)=e and u.email_confirmed_at is not null;
  if old_row.bound_user_id is not null and uid is distinct from old_row.bound_user_id then raise exception 'Account identity changed; administrator review required'; end if;
  insert into private.family_plan_access(plan_id,email,label,role,active,bound_user_id,consent_attested_at,granted_by)
   values(p_plan,e,trim(p_label),p_role,true,uid,now(),auth.uid())
   on conflict(plan_id,email) do update set active=true,label=excluded.label,bound_user_id=coalesce(private.family_plan_access.bound_user_id,excluded.bound_user_id),consent_attested_at=now(),granted_by=auth.uid();
  insert into private.family_plan_access_history(plan_id,actor_id,action,email,label,role) values(p_plan,auth.uid(),'grant',e,trim(p_label),p_role);
 end if;
 return true;
end $$;
revoke all on function private.family_plan_manage_impl(uuid,text,text,text,boolean,boolean) from public,anon;
grant execute on function private.family_plan_manage_impl(uuid,text,text,text,boolean,boolean) to authenticated;
create function public.family_plan_manage_member(p_plan uuid,p_email text,p_label text,p_role text,p_consent boolean,p_revoke boolean default false)
returns boolean language sql security invoker set search_path='' as $$ select private.family_plan_manage_impl(p_plan,p_email,p_label,p_role,p_consent,p_revoke) $$;
revoke all on function public.family_plan_manage_member(uuid,text,text,text,boolean,boolean) from public,anon;
grant execute on function public.family_plan_manage_member(uuid,text,text,text,boolean,boolean) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('family-plan-documents','family-plan-documents',false,10485760,array['application/pdf','image/jpeg','image/png','application/vnd.openxmlformats-officedocument.wordprocessingml.document','text/plain']);
create function private.family_plan_file_access(p_path text,p_write boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
  select 1 from public.family_plan_workspaces w where w.id::text=split_part(p_path,'/',1)
   and private.family_plan_role(w.id) is not null
   and (case when p_write then private.family_plan_role(w.id) in ('coordinator','parent_1','parent_2','contributor') and split_part(p_path,'/',2)=auth.uid()::text
       else split_part(p_path,'/',2)=auth.uid()::text or exists(select 1 from public.family_plan_entries e where e.plan_id=w.id and e.kind='resource' and e.payload->>'path'=p_path) end)
 )
$$;
revoke all on function private.family_plan_file_access(text,boolean) from public,anon;
grant execute on function private.family_plan_file_access(text,boolean) to authenticated;
create policy fp_file_upload on storage.objects for insert to authenticated with check(bucket_id='family-plan-documents' and private.family_plan_file_access(name,true));
create policy fp_file_read on storage.objects for select to authenticated using(bucket_id='family-plan-documents' and private.family_plan_file_access(name,false));
-- No public bucket, public URLs, update/delete policies, or clinical information in source.

-- Bind an explicitly invited, verified account on first sign-in. Once bound,
-- a later account with the same email cannot inherit its access.
create function private.family_plan_claim_impl()
returns integer language plpgsql security definer set search_path='' as $$
declare n integer; e text; uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Sign in first'; end if;
 select lower(u.email) into e from auth.users u where u.id=uid and u.email_confirmed_at is not null;
 if e is null then raise exception 'Verified email required'; end if;
 update private.family_plan_access a set bound_user_id=uid
 where a.email=e and a.active and a.bound_user_id is null and a.role<>'coordinator'
 and a.consent_attested_at is not null and exists(select 1 from public.family_plan_workspaces w where w.id=a.plan_id and w.active);
 get diagnostics n=row_count;
 return n;
end $$;
revoke all on function private.family_plan_claim_impl() from public,anon;
grant execute on function private.family_plan_claim_impl() to authenticated;
create function public.family_plan_claim() returns integer language sql security invoker set search_path='' as $$ select private.family_plan_claim_impl() $$;
revoke all on function public.family_plan_claim() from public,anon;
grant execute on function public.family_plan_claim() to authenticated;
