-- حساباتي — المرحلة الثانية (الأساس): إعدادات خاصة بمنصة Supabase
-- كل كتلة تتحقق من وجود المكوّن أولاً، فتعمل الملفات نفسها على قاعدة اختبار محلية بلا Supabase.

-- حاوية خاصة لملفات المشاريع: اللوجو والخلفيات والإيصالات.
-- المسار: <project_id>/<النوع>/<الملف>، ولا يُفتح ملف إلا لعضو في المشروع.
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage')
     and exists (select 1 from pg_tables where schemaname = 'storage' and tablename = 'buckets') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('project-files', 'project-files', false, 10485760,
            array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf'])
    on conflict (id) do nothing;

    execute $p$
      create policy "project files read" on storage.objects for select to authenticated
      using (bucket_id = 'project-files'
             and public.is_project_member(((storage.foldername(name))[1])::uuid))$p$;
    execute $p$
      create policy "project files upload" on storage.objects for insert to authenticated
      with check (bucket_id = 'project-files'
                  and (public.has_permission(((storage.foldername(name))[1])::uuid, 'txn.create')
                       or public.has_permission(((storage.foldername(name))[1])::uuid, 'project.manage')))$p$;
  end if;
end $$;

-- التحديث اللحظي: تصل التغييرات إلى كل الأجهزة المفتوحة، وتخضع لسياسات RLS نفسها
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table
      public.journal_entries, public.account_balances, public.accounts,
      public.categories, public.projects, public.project_members;
  end if;
end $$;
