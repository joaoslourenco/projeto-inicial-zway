-- =====================================================================================
-- 0103_ajustes_fase1.sql  ·  FASE 1: ajustes apontados pelo consultor de segurança do Supabase
-- Só altera permissões/atributos de funções. Não toca em tabelas nem em dados. Reaplicável.
-- =====================================================================================

begin;

-- (1) Função de validação sem search_path fixo (lint 0011). Mesmo código, agora com search_path vazio.
create or replace function interno.interesses_validos(p text[]) returns boolean
language sql immutable parallel safe set search_path = '' as $$
  select p is not null and cardinality(p) <= 8
     and not exists (select 1 from unnest(p) i where char_length(btrim(i)) = 0 or char_length(i) > 30);
$$;
revoke execute on function interno.interesses_validos(text[]) from public, anon, authenticated;

-- (2) rls_auto_enable() é uma função do próprio Supabase (event trigger que liga RLS em tabelas novas).
--     Event triggers não dependem de EXECUTE no momento em que disparam, e a função não é chamável pela API
--     (só como gatilho). Mesmo assim, não há motivo para visitante ou usuário logado ter EXECUTE nela.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;

commit;
