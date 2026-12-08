-- =====================================================================================
-- 0252_planos_acesso_funcoes.sql  ·  PLANOS E CONTROLE DE ACESSO: funções e travas no banco
-- Aplique DEPOIS do 0251. Reaplicável ("create or replace"). Só RECRIA funções (nenhum dado é alterado).
-- Códigos de erro: ZW001 dado inválido · ZW403 sem permissão · ZW404 não encontrado · ZW409 conflito
--
-- O que garante o controle de acesso DENTRO do banco (não só na tela):
--  * membro_atual() (usado por toda função de membro) recusa quem está com acesso inativo.
--  * Presença em evento presencial por plano Básico é barrada por TRIGGER na tabela presencas
--    (vale para confirmar, voltar da fila, check-in do gestor ou qualquer caminho futuro).
--  * Pontos novos só entram para quem tem acesso ativo (TRIGGER em lancamentos; estornos continuam permitidos).
--  * Ranking e retrato da temporada ignoram quem está inativo.
-- =====================================================================================

begin;

-- ===================================================================== apoio (schema interno)

create or replace function interno.ler_inteiro(p text, p_rotulo text, p_min integer, p_max integer) returns integer
language plpgsql immutable set search_path = '' as $$
declare n integer;
begin
  begin
    n := p::integer;
  exception when others then
    raise exception '%: informe um número inteiro.', p_rotulo using errcode = 'ZW001';
  end;
  if n is null or n < p_min or n > p_max then
    raise exception '%: informe um valor entre % e %.', p_rotulo, p_min, p_max using errcode = 'ZW001';
  end if;
  return n;
end $$;

-- Quem está logado (conta existente, não excluída), MESMO com acesso inativo. Só para o que o inativo precisa fazer.
create or replace function interno.membro_logado() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := auth.uid();
begin
  if v is null then
    raise exception 'Entre na sua conta para continuar.' using errcode = 'ZW403';
  end if;
  if not exists (select 1 from public.membros where id = v and ativo and anonimizado_em is null) then
    raise exception 'Sua conta está inativa.' using errcode = 'ZW403';
  end if;
  return v;
end $$;

-- A pessoa tem acesso à área de participantes? Gestores sempre; membros só com acesso "ativo".
create or replace function interno.acesso_ativo(p_membro uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.membros m
    where m.id = p_membro and m.ativo and m.anonimizado_em is null
      and (m.papel = 'gestor' or exists (select 1 from public.acessos a where a.membro_id = m.id and a.status = 'ativo')));
$$;

-- Versão para as políticas RLS (usa quem está logado).
create or replace function interno.tem_acesso() returns boolean
language sql stable security definer set search_path = '' as $$
  select interno.acesso_ativo(auth.uid());
$$;
revoke execute on function interno.tem_acesso() from public, anon;
grant execute on function interno.tem_acesso() to authenticated;

-- Substitui a versão da fase 1: além de logado e ativo, exige ACESSO ativo (gestores sempre passam).
create or replace function interno.membro_atual() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_logado();
begin
  if not interno.acesso_ativo(v) then
    raise exception 'Seu acesso à ZWAY está inativo. Fale com a equipe para reativá-lo.' using errcode = 'ZW403';
  end if;
  return v;
end $$;

-- Plano em vigor agora: null = sem acesso; "completo" durante o teste; senão o plano contratado. Gestores: completo.
create or replace function interno.plano_efetivo(p_membro uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when m.papel = 'gestor' then 'completo'
    else (select case when a.status <> 'ativo' then null
                      when a.teste_completo_ate is not null and now() <= a.teste_completo_ate then 'completo'
                      else a.plano end
          from public.acessos a where a.membro_id = m.id) end
  from public.membros m where m.id = p_membro and m.ativo and m.anonimizado_em is null;
$$;

-- Básico: só eventos online. Completo: todos. Evento híbrido deve ser cadastrado como presencial (online = false).
create or replace function interno.evento_liberado(p_online boolean, p_plano text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_plano = 'completo' or (p_plano = 'basico' and p_online), false);
$$;

-- Desconto (%) que a pessoa tem em: 'loja', 'eventos' ou 'mensalidade'.
-- Loja e eventos: vale o MAIOR entre o do plano e o de embaixador (sem somar). Mensalidade: só o de embaixador.
-- Quem perde o título de embaixador (vaga liberada) perde o desconto.
create or replace function interno.desconto_pct(p_membro uuid, p_destino text) returns integer
language plpgsql stable security definer set search_path = '' as $$
declare v_plano text := interno.plano_efetivo(p_membro); pl public.planos; v_plano_pct integer := 0; v_emb integer := 0;
begin
  if v_plano is null then return 0; end if;
  if p_destino not in ('loja', 'eventos', 'mensalidade') then
    raise exception 'Destino de desconto inválido.' using errcode = 'ZW001';
  end if;
  select * into pl from public.planos where slug = v_plano;
  if p_destino = 'loja' then v_plano_pct := coalesce(pl.desconto_loja_pct, 0);
  elsif p_destino = 'eventos' then v_plano_pct := coalesce(pl.desconto_eventos_pct, 0);
  end if;
  if exists (select 1 from public.embaixadores where membro_id = p_membro and liberada_em is null) then
    select desconto_embaixador_pct into v_emb from public.config_acesso;
  end if;
  return greatest(v_plano_pct, coalesce(v_emb, 0));
end $$;

-- ===================================================================== travas (triggers)

-- Presença: acesso ativo e plano que inclua o evento. Vale para INSERT, para voltar de "cancelado" e para o check-in.
-- (Promoção da fila de espera não passa por aqui: o downgrade já cancela as presenças fora do plano.)
create or replace function interno.ao_gravar_presenca() returns trigger
language plpgsql security definer set search_path = '' as $$
declare e public.eventos;
begin
  if new.status = 'cancelado' then return new; end if;
  if tg_op = 'INSERT' or old.status = 'cancelado' or (old.checkin_em is null and new.checkin_em is not null) then
    select * into e from public.eventos where id = new.evento_id;
    if not interno.acesso_ativo(new.membro_id) then
      raise exception 'O acesso deste membro está inativo.' using errcode = 'ZW403';
    end if;
    if not interno.evento_liberado(e.online, interno.plano_efetivo(new.membro_id)) then
      raise exception 'Este encontro é presencial e faz parte do plano Completo. Faça o upgrade do seu plano para participar.' using errcode = 'ZW403';
    end if;
  end if;
  return new;
end $$;
revoke execute on function interno.ao_gravar_presenca() from public, anon, authenticated;

drop trigger if exists zw_presenca_plano on public.presencas;
create trigger zw_presenca_plano before insert or update on public.presencas
  for each row execute function interno.ao_gravar_presenca();

-- Pontos: ganho novo só para quem tem acesso ativo. Estorno (negativo) sempre pode.
create or replace function interno.ao_gravar_lancamento() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.tipo <> 'estorno' and new.pontos > 0 and not interno.acesso_ativo(new.membro_id) then
    raise exception 'Este membro está com o acesso inativo: não é possível lançar pontos novos.' using errcode = 'ZW403';
  end if;
  return new;
end $$;
revoke execute on function interno.ao_gravar_lancamento() from public, anon, authenticated;

drop trigger if exists zw_lancamento_acesso on public.lancamentos;
create trigger zw_lancamento_acesso before insert on public.lancamentos
  for each row execute function interno.ao_gravar_lancamento();

-- ===================================================================== ranking e eventos (recriados)

-- Inativos NÃO aparecem no ranking nem no retrato final da temporada (os pontos ficam guardados e voltam ao reativar).
-- p_incluir_inativos = true mantém contas EXCLUÍDAS (anonimizadas) no retrato, como na fase 2.
create or replace function interno.ranking_linhas(p_inicio timestamptz, p_fim timestamptz, p_incluir_inativos boolean default false)
returns table (membro_id uuid, pontos integer, posicao integer)
language sql stable security definer set search_path = '' as $$
  select m.id,
         coalesce(sum(l.pontos), 0)::integer,
         (rank() over (order by coalesce(sum(l.pontos), 0) desc))::integer
  from public.membros m
  left join public.lancamentos l
         on l.membro_id = m.id and (p_inicio is null or (l.ocorrido_em >= p_inicio and l.ocorrido_em <= p_fim))
  where m.papel = 'membro'
    and (interno.acesso_ativo(m.id) or (p_incluir_inativos and not m.ativo))
  group by m.id;
$$;

-- Descrição do evento para a tela. Evento fora do plano da pessoa vem TRANCADO: só título, tipo e datas.
create or replace function interno.descrever_evento(p_evento uuid, p_eu uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.eventos; v_conf integer; v_chk integer; v_esp integer; v_min public.presencas; v_pos integer; v_plano text; v_pct integer;
begin
  select * into e from public.eventos where id = p_evento;
  if e.id is null then return null; end if;
  v_plano := interno.plano_efetivo(p_eu);
  if not interno.evento_liberado(e.online, v_plano) then
    return jsonb_build_object('id', e.id, 'titulo', e.titulo, 'tipo', e.tipo, 'inicio', e.inicio, 'fim', e.fim,
      'online', false, 'cancelado', e.cancelado, 'encerrado', e.fim < now(),
      'bloqueado', true, 'plano_necessario', 'completo',
      'mensagem_upgrade', 'Este encontro é presencial e faz parte do plano Completo.');
  end if;
  select count(*) filter (where status = 'confirmado'), count(*) filter (where checkin_em is not null), count(*) filter (where status = 'espera')
    into v_conf, v_chk, v_esp from public.presencas where evento_id = p_evento;
  select * into v_min from public.presencas where evento_id = p_evento and membro_id = p_eu and status <> 'cancelado';
  if v_min.id is not null and v_min.status = 'espera' then
    select count(*) into v_pos from public.presencas
     where evento_id = p_evento and status = 'espera' and (entrou_fila_em, id) <= (v_min.entrou_fila_em, v_min.id);
  end if;
  v_pct := interno.desconto_pct(p_eu, 'eventos');
  return to_jsonb(e) || jsonb_build_object(
    'bloqueado', false,
    'confirmados', v_conf, 'checkins', v_chk, 'na_espera', v_esp,
    'vagas_restantes', case when e.vagas is null then null else greatest(0, e.vagas - v_conf) end,
    'lotado', e.vagas is not null and v_conf >= e.vagas,
    'encerrado', e.fim < now(),
    'desconto_pct', v_pct,
    'preco_final_centavos', case when e.preco_centavos is null then null else round(e.preco_centavos * (100 - v_pct) / 100.0)::integer end,
    'minha_presenca', case when v_min.id is null then null else jsonb_build_object(
        'situacao', v_min.status, 'posicao_espera', v_pos, 'checkin', v_min.checkin_em is not null) end);
end $$;

-- Preço opcional do evento (centavos). Separado de salvar_evento para não reescrever a função da fase 2.
create or replace function public.definir_preco_evento(p_evento uuid, p_preco_centavos integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); e public.eventos;
begin
  if p_preco_centavos is not null and p_preco_centavos not between 0 and 10000000 then
    raise exception 'Preço: informe um valor entre 0 e 100.000,00 (em centavos), ou deixe em branco para evento gratuito.' using errcode = 'ZW001';
  end if;
  select * into e from public.eventos where id = p_evento for update;
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  update public.eventos set preco_centavos = p_preco_centavos where id = p_evento;
  perform interno.auditar('definir_preco_evento', 'evento', p_evento::text,
    jsonb_build_object('antes', e.preco_centavos, 'depois', p_preco_centavos));
end $$;

-- ===================================================================== acesso (gestores)

-- Cancela presenças FUTURAS (sem check-in) em eventos que o plano/status atual da pessoa não inclui, e anda as filas.
-- Histórico, pontos e presenças passadas ficam intactos.
create or replace function interno.cancelar_presencas_fora_do_plano(p_membro uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_plano text := interno.plano_efetivo(p_membro); v_eventos uuid[]; ev uuid; n integer := 0; v_i integer;
begin
  select coalesce(array_agg(distinct p.evento_id order by p.evento_id), '{}') into v_eventos
  from public.presencas p join public.eventos e on e.id = p.evento_id
  where p.membro_id = p_membro and p.status in ('confirmado', 'espera') and p.checkin_em is null
    and e.inicio > now() and not e.cancelado and not interno.evento_liberado(e.online, v_plano);
  foreach ev in array v_eventos loop
    perform 1 from public.eventos where id = ev for update;                 -- mesma ordem de trava das outras funções
    update public.presencas p set status = 'cancelado'
     where p.evento_id = ev and p.membro_id = p_membro and p.status in ('confirmado', 'espera') and p.checkin_em is null;
    get diagnostics v_i = row_count;
    n := n + v_i;
    perform interno.promover_espera(ev);
  end loop;
  return n;
end $$;

-- Núcleo: cria/atualiza o acesso. p_ator = gestor que chamou (null = comando SQL direto). Tudo vai para a auditoria.
create or replace function interno.definir_acesso_core(p_membro uuid, p_dados jsonb, p_ator uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  k text; t text; antes public.acessos; a public.acessos; v_cancel integer; v_motivo text;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('plano', 'status', 'teste_completo_ate', 'assinatura_status', 'vencimento_em', 'gateway',
                 'gateway_cliente_id', 'gateway_assinatura_id', 'motivo') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  if not exists (select 1 from public.membros where id = p_membro and papel = 'membro' and anonimizado_em is null) then
    raise exception 'Membro não encontrado.' using errcode = 'ZW404';
  end if;

  select * into antes from public.acessos where membro_id = p_membro for update;
  a := antes;
  if antes.membro_id is null then
    a.membro_id := p_membro; a.plano := 'basico'; a.status := 'inativo'; a.origem := 'gestor'; a.assinatura_status := 'nenhuma';
  end if;

  if p_dados ? 'plano' then
    a.plano := p_dados ->> 'plano';
    if a.plano is null or a.plano not in ('basico', 'completo') then raise exception 'Plano inválido: use "basico" ou "completo".' using errcode = 'ZW001'; end if;
  end if;
  if p_dados ? 'status' then
    a.status := p_dados ->> 'status';
    if a.status is null or a.status not in ('ativo', 'inativo') then raise exception 'Status inválido: use "ativo" ou "inativo".' using errcode = 'ZW001'; end if;
  end if;
  if p_dados ? 'teste_completo_ate' then
    t := nullif(btrim(coalesce(p_dados ->> 'teste_completo_ate', '')), '');
    a.teste_completo_ate := case when t is null then null else interno.ler_timestamp(t, 'Fim do teste') end;
  end if;
  if p_dados ? 'assinatura_status' then
    a.assinatura_status := p_dados ->> 'assinatura_status';
    if a.assinatura_status is null or a.assinatura_status not in ('nenhuma', 'teste', 'ativa', 'pendente', 'atrasada', 'cancelada') then
      raise exception 'Situação da assinatura inválida.' using errcode = 'ZW001';
    end if;
  end if;
  if p_dados ? 'vencimento_em' then
    t := nullif(btrim(coalesce(p_dados ->> 'vencimento_em', '')), '');
    a.vencimento_em := case when t is null then null else interno.ler_timestamp(t, 'Vencimento') end;
  end if;
  if p_dados ? 'gateway' then a.gateway := nullif(btrim(coalesce(p_dados ->> 'gateway', '')), ''); end if;
  if p_dados ? 'gateway_cliente_id' then a.gateway_cliente_id := nullif(btrim(coalesce(p_dados ->> 'gateway_cliente_id', '')), ''); end if;
  if p_dados ? 'gateway_assinatura_id' then a.gateway_assinatura_id := nullif(btrim(coalesce(p_dados ->> 'gateway_assinatura_id', '')), ''); end if;
  if char_length(coalesce(a.gateway, '')) > 30 or char_length(coalesce(a.gateway_cliente_id, '')) > 100
     or char_length(coalesce(a.gateway_assinatura_id, '')) > 100 then
    raise exception 'Dados do gateway muito longos.' using errcode = 'ZW001';
  end if;
  v_motivo := btrim(coalesce(p_dados ->> 'motivo', ''));
  if char_length(v_motivo) > 200 then raise exception 'Motivo: no máximo 200 caracteres.' using errcode = 'ZW001'; end if;
  if a.status = 'inativo' and coalesce(antes.status, 'inativo') = 'ativo' and char_length(v_motivo) < 3 then
    raise exception 'Informe o motivo para desativar o acesso.' using errcode = 'ZW001';
  end if;

  insert into public.acessos (membro_id, plano, status, teste_completo_ate, origem, assinatura_status, gateway, gateway_cliente_id,
                              gateway_assinatura_id, vencimento_em, atualizado_por, atualizado_em)
  values (a.membro_id, a.plano, a.status, a.teste_completo_ate, a.origem, a.assinatura_status, a.gateway, a.gateway_cliente_id,
          a.gateway_assinatura_id, a.vencimento_em, p_ator, now())
  on conflict (membro_id) do update set
    plano = excluded.plano, status = excluded.status, teste_completo_ate = excluded.teste_completo_ate,
    assinatura_status = excluded.assinatura_status, gateway = excluded.gateway, gateway_cliente_id = excluded.gateway_cliente_id,
    gateway_assinatura_id = excluded.gateway_assinatura_id, vencimento_em = excluded.vencimento_em,
    atualizado_por = excluded.atualizado_por, atualizado_em = excluded.atualizado_em;

  v_cancel := interno.cancelar_presencas_fora_do_plano(p_membro);
  perform interno.auditar('definir_acesso', 'membro', p_membro::text, jsonb_build_object(
    'antes', case when antes.membro_id is null then null else jsonb_build_object('plano', antes.plano, 'status', antes.status, 'teste_completo_ate', antes.teste_completo_ate) end,
    'depois', jsonb_build_object('plano', a.plano, 'status', a.status, 'teste_completo_ate', a.teste_completo_ate, 'assinatura_status', a.assinatura_status),
    'motivo', v_motivo, 'presencas_canceladas', v_cancel));
  return to_jsonb(a) || jsonb_build_object('presencas_canceladas', v_cancel);
end $$;

create or replace function public.definir_acesso(p_membro uuid, p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.definir_acesso_core(p_membro, p_dados, v);
end $$;

create or replace function interno.listar_acessos_core() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'membro', jsonb_build_object('id', m.id, 'nome', m.nome),
    'email', mp.email,
    'plano', a.plano, 'status', coalesce(a.status, 'inativo'),
    'plano_efetivo', interno.plano_efetivo(m.id),
    'teste_completo_ate', a.teste_completo_ate,
    'teste_terminando', a.teste_completo_ate is not null and a.teste_completo_ate between now() and now() + interval '7 days',
    'teste_vencido', a.teste_completo_ate is not null and a.teste_completo_ate < now(),
    'assinatura_status', a.assinatura_status, 'vencimento_em', a.vencimento_em, 'origem', a.origem,
    'embaixador', exists (select 1 from public.embaixadores e where e.membro_id = m.id and e.liberada_em is null)
  ) order by m.nome, m.id), '[]'::jsonb)
  from public.membros m
  left join public.acessos a on a.membro_id = m.id
  left join public.membros_privado mp on mp.membro_id = m.id
  where m.papel = 'membro' and m.anonimizado_em is null;
$$;

create or replace function public.listar_acessos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.listar_acessos_core();
end $$;

-- Depois do fim do teste (sem desativação automática): cancela as presenças futuras presenciais de quem ficou no Básico.
create or replace function public.aplicar_fim_de_teste() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); r record; n integer := 0; m integer := 0; x integer;
begin
  for r in select membro_id from public.acessos where status = 'ativo' and plano = 'basico' and teste_completo_ate is not null and teste_completo_ate < now()
  loop
    x := interno.cancelar_presencas_fora_do_plano(r.membro_id);
    if x > 0 then n := n + x; m := m + 1; end if;
  end loop;
  perform interno.auditar('aplicar_fim_de_teste', 'sistema', null, jsonb_build_object('membros', m, 'presencas_canceladas', n));
  return jsonb_build_object('membros', m, 'presencas_canceladas', n);
end $$;

-- Comandos para o SQL Editor enquanto o login de gestor não existe no app (sem permissão para o navegador).
--   select interno.admin_definir_acesso('pessoa@email.com', '{"plano":"completo","status":"ativo"}');
create or replace function interno.admin_definir_acesso(p_email text, p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  select membro_id into v_id from public.membros_privado where email = lower(btrim(coalesce(p_email, '')));
  if v_id is null then raise exception 'Nenhum membro com esse e-mail.' using errcode = 'ZW404'; end if;
  return interno.definir_acesso_core(v_id, p_dados, null);
end $$;

create or replace function interno.admin_listar_acessos() returns jsonb
language sql stable security definer set search_path = '' as $$ select interno.listar_acessos_core(); $$;

-- ===================================================================== o próprio membro

-- Situação do meu acesso. Funciona MESMO com acesso inativo (é como a tela mostra "seu acesso está inativo").
create or replace function public.meu_acesso() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_logado(); a public.acessos; v_gestor boolean := interno.eh_gestor(); v_efetivo text;
begin
  if v_gestor then
    return jsonb_build_object('gestor', true, 'plano', 'completo', 'plano_efetivo', 'completo', 'status', 'ativo');
  end if;
  select * into a from public.acessos where membro_id = v;
  v_efetivo := interno.plano_efetivo(v);
  return jsonb_build_object(
    'gestor', false, 'plano', a.plano, 'status', coalesce(a.status, 'inativo'), 'plano_efetivo', v_efetivo,
    'teste_completo_ate', a.teste_completo_ate, 'assinatura_status', coalesce(a.assinatura_status, 'nenhuma'),
    'vencimento_em', a.vencimento_em,
    'mensagem', case when coalesce(a.status, 'inativo') <> 'ativo'
                     then 'Seu acesso à ZWAY está inativo. Fale com a equipe para reativá-lo. Seus dados e seu histórico estão guardados.' end);
end $$;

create or replace function public.meu_desconto() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
begin
  return jsonb_build_object(
    'eventos_pct', interno.desconto_pct(v, 'eventos'), 'loja_pct', interno.desconto_pct(v, 'loja'),
    'mensalidade_pct', interno.desconto_pct(v, 'mensalidade'),
    'embaixador', exists (select 1 from public.embaixadores where membro_id = v and liberada_em is null));
end $$;

-- Substitui a da fase 1: a exclusão (LGPD) precisa funcionar também com acesso inativo.
create or replace function public.excluir_minha_conta() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.membro_logado();
begin
  if interno.eh_gestor() and (select count(*) from public.membros where papel = 'gestor' and ativo) <= 1 then
    raise exception 'Você é o único gestor ativo. Promova outra pessoa a gestora antes de excluir sua conta.' using errcode = 'ZW409';
  end if;
  perform interno.auditar('conta_excluida', 'membro', v::text);
  update public.membros set nome = 'Ex-membro', foto_path = null, estuda_ou_faz = '', construindo_agora = '',
         interesses = '{}', link_social = null, ativo = false, anonimizado_em = now()
  where id = v;
  delete from public.membros_privado where membro_id = v;
  delete from auth.users where id = v;
end $$;

-- ===================================================================== configuração (gestores)

create or replace function public.salvar_plano(p_slug text, p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); k text; pl public.planos; t text; arr text[];
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('nome', 'descricao', 'beneficios', 'preco_centavos', 'desconto_loja_pct', 'desconto_eventos_pct') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  select * into pl from public.planos where slug = p_slug for update;
  if pl.slug is null then raise exception 'Plano não encontrado.' using errcode = 'ZW404'; end if;
  if p_dados ? 'nome' then
    t := btrim(coalesce(p_dados ->> 'nome', ''));
    if char_length(t) not between 1 and 40 then raise exception 'Nome: use de 1 a 40 caracteres.' using errcode = 'ZW001'; end if;
    pl.nome := t;
  end if;
  if p_dados ? 'descricao' then
    t := btrim(coalesce(p_dados ->> 'descricao', ''));
    if char_length(t) > 300 then raise exception 'Descrição: no máximo 300 caracteres.' using errcode = 'ZW001'; end if;
    pl.descricao := t;
  end if;
  if p_dados ? 'beneficios' then
    if jsonb_typeof(p_dados -> 'beneficios') <> 'array' then raise exception 'Benefícios inválidos.' using errcode = 'ZW001'; end if;
    select coalesce(array_agg(btrim(e) order by o), '{}') into arr
      from jsonb_array_elements_text(p_dados -> 'beneficios') with ordinality as a(e, o) where btrim(e) <> '';
    if cardinality(arr) > 10 or exists (select 1 from unnest(arr) i where char_length(i) > 80) then
      raise exception 'Benefícios: no máximo 10 itens de até 80 caracteres.' using errcode = 'ZW001';
    end if;
    pl.beneficios := arr;
  end if;
  if p_dados ? 'preco_centavos' then
    t := nullif(btrim(coalesce(p_dados ->> 'preco_centavos', '')), '');
    pl.preco_centavos := case when t is null then null else interno.ler_inteiro(t, 'Preço (centavos)', 0, 10000000) end;
  end if;
  if p_dados ? 'desconto_loja_pct' then pl.desconto_loja_pct := interno.ler_inteiro(p_dados ->> 'desconto_loja_pct', 'Desconto na loja (%)', 0, 100); end if;
  if p_dados ? 'desconto_eventos_pct' then pl.desconto_eventos_pct := interno.ler_inteiro(p_dados ->> 'desconto_eventos_pct', 'Desconto em eventos (%)', 0, 100); end if;
  update public.planos set nome = pl.nome, descricao = pl.descricao, beneficios = pl.beneficios, preco_centavos = pl.preco_centavos,
         desconto_loja_pct = pl.desconto_loja_pct, desconto_eventos_pct = pl.desconto_eventos_pct, atualizado_em = now()
   where slug = p_slug;
  perform interno.auditar('salvar_plano', 'plano', p_slug, p_dados);
  return to_jsonb(pl);
end $$;

create or replace function public.salvar_config_acesso(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); k text; c public.config_acesso;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('teste_padrao_ate', 'desconto_embaixador_pct', 'retencao_pre_cadastro_dias', 'limite_pre_cadastro_ip_dia',
                 'limite_pre_cadastro_dia', 'tempo_minimo_segundos') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  select * into c from public.config_acesso for update;
  if p_dados ? 'teste_padrao_ate' then c.teste_padrao_ate := interno.ler_timestamp(p_dados ->> 'teste_padrao_ate', 'Fim do teste padrão'); end if;
  if p_dados ? 'desconto_embaixador_pct' then c.desconto_embaixador_pct := interno.ler_inteiro(p_dados ->> 'desconto_embaixador_pct', 'Desconto de embaixador (%)', 0, 100); end if;
  if p_dados ? 'retencao_pre_cadastro_dias' then c.retencao_pre_cadastro_dias := interno.ler_inteiro(p_dados ->> 'retencao_pre_cadastro_dias', 'Retenção do pré-cadastro (dias)', 1, 3650); end if;
  if p_dados ? 'limite_pre_cadastro_ip_dia' then c.limite_pre_cadastro_ip_dia := interno.ler_inteiro(p_dados ->> 'limite_pre_cadastro_ip_dia', 'Limite por IP ao dia', 1, 1000); end if;
  if p_dados ? 'limite_pre_cadastro_dia' then c.limite_pre_cadastro_dia := interno.ler_inteiro(p_dados ->> 'limite_pre_cadastro_dia', 'Limite geral ao dia', 1, 100000); end if;
  if p_dados ? 'tempo_minimo_segundos' then c.tempo_minimo_segundos := interno.ler_inteiro(p_dados ->> 'tempo_minimo_segundos', 'Tempo mínimo de preenchimento (s)', 0, 60); end if;
  update public.config_acesso set teste_padrao_ate = c.teste_padrao_ate, desconto_embaixador_pct = c.desconto_embaixador_pct,
         retencao_pre_cadastro_dias = c.retencao_pre_cadastro_dias, limite_pre_cadastro_ip_dia = c.limite_pre_cadastro_ip_dia,
         limite_pre_cadastro_dia = c.limite_pre_cadastro_dia, tempo_minimo_segundos = c.tempo_minimo_segundos, atualizado_em = now()
   where id;
  perform interno.auditar('salvar_config_acesso', 'config', 'acesso', p_dados);
  return to_jsonb(c);
end $$;

-- ===================================================================== permissões de execução
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno') and p.prokind = 'f'
      and p.proname in ('ler_inteiro','membro_logado','acesso_ativo','tem_acesso','membro_atual','plano_efetivo','evento_liberado',
        'desconto_pct','ao_gravar_presenca','ao_gravar_lancamento','ranking_linhas','descrever_evento','definir_preco_evento',
        'cancelar_presencas_fora_do_plano','definir_acesso_core','definir_acesso','listar_acessos_core','listar_acessos',
        'aplicar_fim_de_teste','admin_definir_acesso','admin_listar_acessos','meu_acesso','meu_desconto','excluir_minha_conta',
        'salvar_plano','salvar_config_acesso')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

grant execute on function interno.tem_acesso() to authenticated;
grant execute on function public.definir_preco_evento(uuid, integer) to authenticated;
grant execute on function public.definir_acesso(uuid, jsonb) to authenticated;
grant execute on function public.listar_acessos() to authenticated;
grant execute on function public.aplicar_fim_de_teste() to authenticated;
grant execute on function public.meu_acesso() to authenticated;
grant execute on function public.meu_desconto() to authenticated;
grant execute on function public.excluir_minha_conta() to authenticated;
grant execute on function public.salvar_plano(text, jsonb) to authenticated;
grant execute on function public.salvar_config_acesso(jsonb) to authenticated;

commit;
