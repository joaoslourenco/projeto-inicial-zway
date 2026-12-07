-- =====================================================================================
-- 0271_politicas_acesso.sql  ·  POLÍTICAS DE LEITURA com controle de acesso
-- Aplique DEPOIS do 0262. Reaplicável. Só troca políticas RLS (drop policy + create policy, sem tocar em dados).
--
-- Regra: quem está com acesso INATIVO não lê nada da área de participantes pela API (os dados continuam guardados).
-- Eventos: a leitura direta da tabela é FECHADA para membros; eles só enxergam pelas funções get_eventos/get_evento,
-- que respeitam o plano (evento presencial no Básico vem trancado, sem local nem detalhes).
-- `(select interno.tem_acesso())` é avaliado uma vez por consulta (não uma vez por linha).
-- =====================================================================================

begin;

drop policy if exists membros_leitura on public.membros;
create policy membros_leitura on public.membros for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists config_embaixadores_leitura on public.config_embaixadores;
create policy config_embaixadores_leitura on public.config_embaixadores for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists embaixadores_leitura on public.embaixadores;
create policy embaixadores_leitura on public.embaixadores for select to authenticated
  using ((select interno.eh_gestor()) or (membro_id = (select auth.uid()) and (select interno.tem_acesso())));

drop policy if exists config_plataforma_leitura on public.config_plataforma;
create policy config_plataforma_leitura on public.config_plataforma for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists eventos_leitura on public.eventos;
create policy eventos_leitura on public.eventos for select to authenticated using ((select interno.eh_gestor()));

drop policy if exists presencas_leitura on public.presencas;
create policy presencas_leitura on public.presencas for select to authenticated
  using ((select interno.eh_gestor()) or (membro_id = (select auth.uid()) and (select interno.tem_acesso())));

drop policy if exists lancamentos_leitura on public.lancamentos;
create policy lancamentos_leitura on public.lancamentos for select to authenticated
  using ((select interno.eh_gestor()) or (membro_id = (select auth.uid()) and (select interno.tem_acesso())));

drop policy if exists temporadas_leitura on public.temporadas;
create policy temporadas_leitura on public.temporadas for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists premios_temporada_leitura on public.premios_temporada;
create policy premios_temporada_leitura on public.premios_temporada for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists resultados_temporada_leitura on public.resultados_temporada;
create policy resultados_temporada_leitura on public.resultados_temporada for select to authenticated using ((select interno.tem_acesso()));

drop policy if exists premios_entregues_leitura on public.premios_entregues;
create policy premios_entregues_leitura on public.premios_entregues for select to authenticated
  using ((select interno.eh_gestor())
         or ((select interno.tem_acesso()) and exists (select 1 from public.resultados_temporada r where r.id = resultado_id and r.membro_id = (select auth.uid()))));

commit;
