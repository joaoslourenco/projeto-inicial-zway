-- =====================================================================================
-- Verificação de PLANOS, ACESSO, PRÉ-CADASTRO e EMBAIXADORES (cumulativa: fases 1 e 2 + 0251, 0252, 0261, 0262, 0271, 0301, 0311).
-- Rode DEPOIS de aplicar essas migrations. (Depois delas, fase1.sql e fase2.sql não valem mais: contagens mudaram.)
-- Resultado esperado: a coluna "ok" TRUE em todas as linhas. (Só lê o catálogo; não grava nada.)
-- =====================================================================================
with esperadas(t) as (
  values ('eventos'), ('presencas'), ('lancamentos'), ('temporadas'), ('premios_temporada'),
         ('resultados_temporada'), ('premios_entregues'), ('planos'), ('config_acesso'), ('acessos'), ('pre_cadastros'),
         ('pre_cadastro_tentativas'), ('promotores'), ('config_promotores'), ('embaixadores'), ('config_embaixadores'), ('codigos_indicacao')
)
select 'Tabelas das fases 2 e de acesso/pré-cadastro existem' as verificacao, '17' as esperado,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t)::text as obtido,
       (select count(*) from esperadas e join pg_tables pt on pt.schemaname = 'public' and pt.tablename = e.t) = 17 as ok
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
select 'Funções que o visitante (anon) pode executar', 'contador_promotores, lp_status, pre_cadastrar, validar_cadastro',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'contador_promotores, lp_status, pre_cadastrar, validar_cadastro'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'interno') and has_function_privilege('anon', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Funções do schema interno que o usuário logado pode executar', 'eh_gestor, tem_acesso',
       coalesce(string_agg(p.proname, ', ' order by p.proname), '(nenhuma)'),
       coalesce(string_agg(p.proname, ', ' order by p.proname), '') = 'eh_gestor, tem_acesso'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'interno' and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
union all
select 'Total de funções públicas que o usuário logado pode chamar (fases 1 e 2, acesso e pré-cadastro)', '53',
       count(*)::text, count(*) = 53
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
union all
select 'Travas no banco: presença por plano, pontos só com acesso ativo, volta do pré-cadastro, teto de embaixadores', '4 triggers', count(*)::text, count(*) = 4
from pg_trigger where tgname in ('zw_presenca_plano', 'zw_lancamento_acesso', 'zw_pre_cadastro_reverter', 'zw_embaixador_teto') and not tgisinternal
union all
select 'Eventos: leitura direta só para gestores (membros usam get_eventos)', '1 política só de gestor', count(*)::text, count(*) = 1
from pg_policies where schemaname = 'public' and tablename = 'eventos' and qual ilike '%eh_gestor%' and qual not ilike '%tem_acesso%' and qual <> 'true'
union all
select 'Pré-cadastros: só gestor lê (política)', '1 política só de gestor', count(*)::text, count(*) = 1
from pg_policies where schemaname = 'public' and tablename = 'pre_cadastros' and qual ilike '%eh_gestor%'
union all
select 'Tentativas de pré-cadastro e segredos: nenhum privilégio para o navegador', '0', count(*)::text, count(*) = 0
from information_schema.role_table_grants where grantee in ('anon', 'authenticated') and
  ((table_schema = 'public' and table_name = 'pre_cadastro_tentativas') or (table_schema = 'interno' and table_name = 'segredos'))
union all
select 'Catálogo de planos: básico e completo; configuração de acesso: 1 linha', '2 planos e 1 config',
       (select count(*) from public.planos)::text || ' e ' || (select count(*) from public.config_acesso)::text,
       (select count(*) from public.planos where slug in ('basico', 'completo')) = 2 and (select count(*) from public.config_acesso) = 1
union all
select 'Comandos admin_* (SQL Editor) sem permissão para o navegador', '0', count(*)::text, count(*) = 0
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'interno' and p.proname like 'admin\_%' and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
order by 1;
