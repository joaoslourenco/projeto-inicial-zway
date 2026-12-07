-- =====================================================================================================
-- 0301 · O programa de vagas "Embaixadores Geração 1" passa a se chamar PROMOTORES (Geração 1).
-- É SÓ UMA RENOMEAÇÃO: nenhuma regra muda. "Embaixador" vai ser outra coisa (cargo interno), criada na 0311.
--   * tabelas, colunas, funções, políticas, índices e restrições com "embaixador" no nome são renomeados
--   * o corpo das funções que citam o nome antigo é recriado com o nome novo
--   * vagas padrão: 50 -> 20
-- Seguro de reaplicar? NÃO (renomear duas vezes falha de propósito). Rode uma única vez.
-- =====================================================================================================

-- ---------------------------------------------------------------- tabelas e colunas
alter table public.config_embaixadores rename to config_promotores;
alter table public.embaixadores        rename to promotores;
alter table public.config_acesso rename column desconto_embaixador_pct to desconto_promotor_pct;

-- ---------------------------------------------------------------- funções (nome)
alter function interno.vagas_embaixador_ocupadas()   rename to vagas_promotor_ocupadas;
alter function public.contador_embaixadores()        rename to contador_promotores;
alter function public.liberar_vaga_embaixador(uuid, text) rename to liberar_vaga_promotor;
alter function public.salvar_config_embaixadores(timestamptz, timestamptz, integer, timestamptz, integer) rename to salvar_config_promotores;

-- ---------------------------------------------------------------- políticas, restrições e índices
do $$
declare r record; novo text;
begin
  for r in select pol.schemaname, pol.tablename, pol.policyname from pg_policies pol where pol.policyname ilike '%embaixador%' loop
    novo := replace(replace(r.policyname, 'embaixadores', 'promotores'), 'embaixador', 'promotor');
    execute format('alter policy %I on %I.%I rename to %I', r.policyname, r.schemaname, r.tablename, novo);
  end loop;
  -- restrições nomeadas (as "not null" não são renomeadas: o nome delas segue o da tabela só por convenção)
  for r in select c.conrelid::regclass::text as tabela, c.conname from pg_constraint c
           where c.conname ilike '%embaixador%' and c.contype in ('p', 'f', 'c', 'u') loop
    novo := replace(replace(r.conname, 'embaixadores', 'promotores'), 'embaixador', 'promotor');
    execute format('alter table %s rename constraint %I to %I', r.tabela, r.conname, novo);
  end loop;
  -- índices que sobraram (os das chaves primárias já foram renomeados junto com a restrição)
  for r in select n.nspname, c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where c.relkind = 'i' and n.nspname in ('public', 'interno') and c.relname ilike '%embaixador%' loop
    novo := replace(replace(r.relname, 'embaixadores', 'promotores'), 'embaixador', 'promotor');
    execute format('alter index %I.%I rename to %I', r.nspname, r.relname, novo);
  end loop;
end $$;

-- ---------------------------------------------------------------- corpo das funções que citam o nome antigo
-- (renomear tabela NÃO atualiza o texto das funções: elas precisam ser recriadas com o nome novo).
-- Mantém privilégios (create or replace), SECURITY DEFINER e search_path, pois usa o próprio pg_get_functiondef.
do $$
declare r record; def text; novo text; n integer := 0;
begin
  for r in select p.oid, n.nspname, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'interno') and p.prosrc ilike '%embaixador%' loop
    def := pg_get_functiondef(r.oid);
    novo := replace(replace(replace(replace(def, 'embaixadores', 'promotores'), 'Embaixadores', 'Promotores'), 'embaixador', 'promotor'), 'Embaixador', 'Promotor');
    execute novo;
    n := n + 1;
  end loop;
  raise notice 'funções recriadas: %', n;
end $$;

-- ---------------------------------------------------------------- vagas: 50 -> 20 (só se ainda estiver no padrão antigo)
alter table public.config_promotores alter column vagas_total set default 20;
update public.config_promotores set vagas_total = 20 where id = true and vagas_total = 50;
