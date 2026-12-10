-- المزامنة بين أجهزة Private (ويندوز والآيفون)
-- انسخ هذا الملف كاملاً والصقه في Supabase: SQL Editor ← New query ← Run
-- كل قسم (الشركات، الملاحظات، المهام) مستند واحد لكل مستخدم، ولا يرى أي مستخدم إلا بياناته.

create table if not exists public.sync_docs (
  user_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  key        text        not null check (key in ('companies', 'notes', 'tasks')),
  data       jsonb       not null,
  version    bigint      not null default 1,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);

alter table public.sync_docs enable row level security;

drop policy if exists "sync_docs own rows" on public.sync_docs;
create policy "sync_docs own rows" on public.sync_docs
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.sync_docs from anon;
grant select, insert, update, delete on public.sync_docs to authenticated;
