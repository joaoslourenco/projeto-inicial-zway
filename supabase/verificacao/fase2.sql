-- =====================================================================================
-- Verificação da FASE 2 (cumulativa). Rode DEPOIS de aplicar 0201 e 0202.
-- Resultado esperado: a coluna "ok" TRUE em todas as linhas. (Só lê o catálogo; não grava nada.)
-- =====================================================================================
with esperadas(t) as (
  values ('eventos'), ('presencas'), ('lancamentos'), ('temporadas'), ('premios_temporada'),
         ('resultados_temporada'), ('premios_entregues')
)
select 'Tabelas da fase 2 existem' as verificacao, '7' as esperado,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t)::text as obtido,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t) = 7 as ok
union all
select 'RLS ligado em TODAS as tabelas do schema public', '0 sem RLS', count(*)::text, count(*) = 0
from pg_tables where schemaname = 'public' and not rowsecurity
union all
select 'Visitante (anon) sem nenhum privilégio em tabelas', '0', count(*)::text, count(*) = 0
from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'
union all
select 'Usuário logado só tem SELECT nas tabelas (nada de insert/update/delete)', '0 outros privilégios', count(*)::text, count(*) = 0
from information_schema.role_table_grants where grantee = 'authenticated' and table_schema = 'public' and privilege_type <> 'SELECT'
union all
select 'Funções que o visitante (anon) pode executar', 'contador_embaixadores, validar_cadastro',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'contador_embaixadores, validar_cadastro'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'interno') and has_function_privilege('anon', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Funções do schema interno que o usuário logado pode executar', 'eh_gestor',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'eh_gestor'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'interno' and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Total de funções públicas que o usuário logado pode chamar (fases 1 e 2)', '28',
       count(*)::text, count(*) = 28
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Histórico protegido (lancamentos e resultados): UPDATE/DELETE e TRUNCATE', '4 triggers', count(*)::text, count(*) = 4
from pg_trigger
where tgname in ('zw_lancamentos_imutavel', 'zw_lancamentos_sem_truncate', 'zw_resultados_imutavel', 'zw_resultados_sem_truncate') and not tgisinternal
union all
select 'Estorno único por lançamento (índice único em estorno_de)', '1 índice', count(*)::text, count(*) = 1
from pg_indexes where schemaname = 'public' and indexname = 'lancamentos_estorno_unico_uq'
union all
select 'Temporadas sem sobreposição (restrição de exclusão)', '1 restrição', count(*)::text, count(*) = 1
from pg_constraint where conrelid = 'public.temporadas'::regclass and contype = 'x'
union all
select 'Uma presença por evento e membro (restrição única)', '1 restrição', count(*)::text, count(*) = 1
from pg_constraint where conrelid = 'public.presencas'::regclass and contype = 'u'
  and (select array_agg(attname::text order by attname) from pg_attribute where attrelid = conrelid and attnum = any (conkey)) = array['evento_id', 'membro_id']
order by 1;
