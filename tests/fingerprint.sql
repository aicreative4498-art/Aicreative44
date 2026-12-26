select k, count(*) n, md5(string_agg(x, '|' order by x collate "C")) h from (
 select 'functions' k, p.oid::regprocedure::text||p.prosecdef||p.provolatile::text||coalesce(p.proconfig::text,'')||md5(p.prosrc) x from pg_proc p where pronamespace in ('app'::regnamespace,'public'::regnamespace)
 union all select 'columns', table_schema||table_name||column_name||udt_name||is_nullable||coalesce(column_default,'')||coalesce(numeric_precision::text,'')||coalesce(numeric_scale::text,'') from information_schema.columns where table_schema in ('app','public')
 union all select 'constraints', conrelid::regclass::text||pg_get_constraintdef(oid) from pg_constraint where connamespace in ('app'::regnamespace,'public'::regnamespace) and contype <> 'n'
 union all select 'indexes', indexdef from pg_indexes where schemaname in ('app','public')
 union all select 'triggers', tgrelid::regclass::text||pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgrelid in (select oid from pg_class where relnamespace='public'::regnamespace)
 union all select 'policies', schemaname||tablename||policyname||cmd||roles::text||coalesce(qual,'')||coalesce(with_check,'') from pg_policies where schemaname='public'
 union all select 'rls_off', relname::text from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity
 union all select 'fn_grants', p.oid::regprocedure::text||r from pg_proc p, unnest(array['anon','authenticated']) r where pronamespace in ('app'::regnamespace,'public'::regnamespace) and has_function_privilege(r, p.oid, 'execute')
 union all select 'tbl_grants', c.relname||r||pr from pg_class c, unnest(array['anon','authenticated']) r, unnest(array['select','insert','update','delete','truncate']) pr where relnamespace='public'::regnamespace and relkind in ('r','v') and has_table_privilege(r, c.oid, pr)
 union all select 'views', viewname||md5(regexp_replace(definition,'\s','','g')) from pg_views where schemaname='public'
 union all select 'seed', role_code||permission from public.role_permissions union all select 'seed', slug||name_fr||name_ar||name_en from public.categories union all select 'seed', code||name_fr||name_ar||name_en||is_active||pay_after_delivery from public.payment_methods union all select 'seed', key||value||description from public.settings union all select 'seed', code||description from public.permissions
) z group by k order by k;
