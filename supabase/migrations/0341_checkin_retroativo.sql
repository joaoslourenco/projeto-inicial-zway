-- =====================================================================================================
-- 0341 · CHECK-IN RETROATIVO CAIA NA TEMPORADA CERTA
-- Aplique DEPOIS da 0321. Recria só a função fazer_checkin (mesmas regras e permissões da 0202).
-- Mudança: o lançamento de presença passa a ter ocorrido_em = menor entre "agora" e o FIM do evento. Antes era sempre
-- "agora", então um check-in feito em janeiro para um encontro de dezembro pontuava na temporada de janeiro.
-- Não altera dados existentes. Reaplicável.
-- =====================================================================================================
begin;

create or replace function public.fazer_checkin(p_evento uuid, p_membro uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); e public.eventos; pr public.presencas; l_id uuid;
begin
  select * into e from public.eventos where id = p_evento for update;
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  if e.cancelado then raise exception 'Este evento foi cancelado.' using errcode = 'ZW409'; end if;
  if not exists (select 1 from public.membros where id = p_membro and papel = 'membro' and ativo) then
    raise exception 'O check-in é feito para membros ativos.' using errcode = 'ZW404';
  end if;

  select * into pr from public.presencas where evento_id = p_evento and membro_id = p_membro for update;
  if pr.id is not null and pr.checkin_em is not null then
    raise exception 'Esse check-in já foi feito.' using errcode = 'ZW409';
  end if;
  begin
    if pr.id is null then
      insert into public.presencas (evento_id, membro_id, status, checkin_em, checkin_por, checkin_metodo)
      values (p_evento, p_membro, 'confirmado', now(), v, 'gestor') returning * into pr;
    else
      update public.presencas set status = 'confirmado', checkin_em = now(), checkin_por = v, checkin_metodo = 'gestor'
       where id = pr.id returning * into pr;
    end if;
  exception when unique_violation then
    raise exception 'Esse check-in já foi feito.' using errcode = 'ZW409';
  end;

  if e.pontos > 0 then
    -- Check-in retroativo: o ponto "ocorreu" quando o evento terminou (nunca no futuro), então cai na temporada daquela data.
    insert into public.lancamentos (membro_id, pontos, tipo, origem, evento_id, presenca_id, descricao, criado_por, ocorrido_em)
    values (p_membro, e.pontos, 'presenca', 'evento', p_evento, pr.id, left('Presença: ' || e.titulo, 200), v, least(now(), e.fim))
    returning id into l_id;
  end if;
  perform interno.apos_checkin(p_evento, p_membro);
  perform interno.auditar('fazer_checkin', 'evento', p_evento::text, jsonb_build_object('membro', p_membro, 'pontos', e.pontos));
  return jsonb_build_object('presenca_id', pr.id, 'checkin_em', pr.checkin_em, 'pontos', e.pontos, 'lancamento_id', l_id);
end $$;

commit;
