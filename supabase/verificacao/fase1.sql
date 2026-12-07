-- =====================================================================================
-- Verificação da FASE 1. Cole no SQL Editor e rode DEPOIS de aplicar 0101 e 0102.
-- Resultado esperado: a coluna "ok" TRUE em todas as linhas.
-- (Só lê o catálogo do banco; não grava nada.)
-- =====================================================================================
with esperadas(t) as (
  values ('membros'), ('membros_privado'), ('convites'), ('convite_usos'),
         ('config_embaixadores'), ('embaixadores'), ('config_plataforma'), ('auditoria_gestao')
)
select 'Tabelas da fase 1 existem' as verificacao, '8' as esperado,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t)::text as obtido,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t) = 8 as ok
union all
select 'RLS ligado em TODAS as tabelas do schema public', '0 sem RLS',
       count(*)::text, count(*) = 0
from pg_tables where schemaname = 'public' and not rowsecurity
union all
select 'Visitante (anon) sem nenhum privilégio em tabelas', '0',
       count(*)::text, count(*) = 0
from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'
union all
select 'Usuário logado só tem SELECT nas tabelas (nada de insert/update/delete)', '0 outros privilégios',
       count(*)::text, count(*) = 0
from information_schema.role_table_grants where grantee = 'authenticated' and table_schema = 'public' and privilege_type <> 'SELECT'
union all
select 'Funções que o visitante (anon) pode executar', 'contador_embaixadores, validar_cadastro',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'contador_embaixadores, validar_cadastro'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'interno') and has_function_privilege('anon', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)   -- gatilhos não são chamáveis pela API (ex.: rls_auto_enable do Supabase)
union all
select 'Funções do schema interno que o usuário logado pode executar', 'eh_gestor',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'eh_gestor'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'interno' and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Triggers de cadastro e de e-mail em auth.users', '2',
       count(*)::text, count(*) = 2
from pg_trigger where tgname in ('zw_ao_criar_usuario', 'zw_ao_mudar_email') and not tgisinternal
union all
select 'Auditoria protegida contra alteração (UPDATE/DELETE e TRUNCATE)', '2 triggers',
       count(*)::text, count(*) = 2
from pg_trigger where tgname in ('zw_auditoria_imutavel', 'zw_auditoria_sem_truncate') and not tgisinternal
union all
select 'Configuração dos embaixadores (1 linha, 50 vagas, fase ainda fechada)', '1 linha · 50 · início vazio',
       (select count(*) || ' linha · ' || coalesce(max(vagas_total), 0) || ' · início ' || coalesce(max(cadastro_inicio)::text, 'vazio') from public.config_embaixadores),
       (select count(*) = 1 and max(vagas_total) = 50 and max(cadastro_inicio) is null from public.config_embaixadores)
union all
select 'Contador público devolve só preenchidas e total', 'preenchidas,total',
       (select string_agg(k, ',' order by k) from jsonb_object_keys(public.contador_embaixadores()) k),
       (select string_agg(k, ',' order by k) from jsonb_object_keys(public.contador_embaixadores()) k) = 'preenchidas,total'
union all
select 'Tabela pública de membros NÃO tem e-mail nem nascimento', '0 colunas',
       count(*)::text, count(*) = 0
from information_schema.columns
where table_schema = 'public' and table_name = 'membros' and column_name in ('email', 'data_nascimento', 'responsavel_email')
order by 1;
