-- =====================================================================================
-- 0202_eventos_pontos_funcoes.sql  ·  FASE 2: funções
-- Eventos, presença com lista de espera, check-in, lançamentos, estorno, ranking, temporadas.
-- Aplique DEPOIS do 0201. Reaplicável ("create or replace").
-- Códigos de erro: ZW001 dado inválido · ZW403 sem permissão · ZW404 não encontrado · ZW409 conflito
--
-- Princípios: nada de pontos, presença ou temporada é escrito pelo navegador. Cada função confere quem chamou
-- (membro ativo ou gestor) e trava a linha do evento durante mudanças de vaga (evita duas pessoas pegando a última vaga).
-- =====================================================================================

begin;

-- ===================================================================== apoio (schema interno)

create or replace function interno.ler_timestamp(p text, p_rotulo text) returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  if p is null or btrim(p) = '' then
    raise exception '%: informe a data e o horário.', p_rotulo using errcode = 'ZW001';
  end if;
  return p::timestamptz;
exception when others then
  raise exception '%: data ou horário inválido.', p_rotulo using errcode = 'ZW001';
end $$;

-- Temporada "atual": a que contém agora; senão a última que terminou; senão a próxima a começar.
create or replace function interno.temporada_atual() returns public.temporadas
language plpgsql stable security definer set search_path = '' as $$
declare t public.temporadas;
begin
  select * into t from public.temporadas where now() between inicio and fim order by inicio limit 1;
  if t.id is null then select * into t from public.temporadas where fim < now() order by fim desc limit 1; end if;
  if t.id is null then select * into t from public.temporadas order by inicio limit 1; end if;
  return t;
end $$;

-- Ranking: soma dos lançamentos de cada MEMBRO (gestores não competem). Empates dividem a posição.
-- p_inicio/p_fim nulos = ranking geral. O estorno entra com o ocorrido_em do original (descontando na temporada certa).
create or replace function interno.ranking_linhas(p_inicio timestamptz, p_fim timestamptz, p_incluir_inativos boolean default false)
returns table (membro_id uuid, pontos integer, posicao integer)
language sql stable security definer set search_path = '' as $$
  select m.id,
         coalesce(sum(l.pontos), 0)::integer,
         (rank() over (order by coalesce(sum(l.pontos), 0) desc))::integer
  from public.membros m
  left join public.lancamentos l
         on l.membro_id = m.id and (p_inicio is null or (l.ocorrido_em >= p_inicio and l.ocorrido_em <= p_fim))
  where m.papel = 'membro' and (p_incluir_inativos or m.ativo)
  group by m.id;
$$;

-- Ponto de extensão: a fase 3 recria esta função para lançar pontos automáticos (ex.: "trazer um amigo").
create or replace function interno.apos_checkin(p_evento uuid, p_membro uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  null;
end $$;

-- Promove da lista de espera enquanto houver vaga. O chamador já travou o evento.
create or replace function interno.promover_espera(p_evento uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare e public.eventos; v_conf integer; v_id uuid; n integer := 0;
begin
  select * into e from public.eventos where id = p_evento;
  if e.id is null or e.vagas is null then return 0; end if;
  loop
    select count(*) into v_conf from public.presencas where evento_id = p_evento and status = 'confirmado';
    exit when v_conf >= e.vagas;
    select id into v_id from public.presencas where evento_id = p_evento and status = 'espera'
      order by entrou_fila_em, id limit 1 for update;
    exit when v_id is null;
    update public.presencas set status = 'confirmado' where id = v_id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Descrição do evento para a tela (contagens, vagas, situação de quem está olhando).
create or replace function interno.descrever_evento(p_evento uuid, p_eu uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.eventos; v_conf integer; v_chk integer; v_esp integer; v_min public.presencas; v_pos integer;
begin
  select * into e from public.eventos where id = p_evento;
  if e.id is null then return null; end if;
  select count(*) filter (where status = 'confirmado'), count(*) filter (where checkin_em is not null), count(*) filter (where status = 'espera')
    into v_conf, v_chk, v_esp from public.presencas where evento_id = p_evento;
  select * into v_min from public.presencas where evento_id = p_evento and membro_id = p_eu and status <> 'cancelado';
  if v_min.id is not null and v_min.status = 'espera' then
    select count(*) into v_pos from public.presencas
     where evento_id = p_evento and status = 'espera' and (entrou_fila_em, id) <= (v_min.entrou_fila_em, v_min.id);
  end if;
  return to_jsonb(e) || jsonb_build_object(
    'confirmados', v_conf, 'checkins', v_chk, 'na_espera', v_esp,
    'vagas_restantes', case when e.vagas is null then null else greatest(0, e.vagas - v_conf) end,
    'lotado', e.vagas is not null and v_conf >= e.vagas,
    'encerrado', e.fim < now(),
    'minha_presenca', case when v_min.id is null then null else jsonb_build_object(
        'situacao', v_min.status, 'posicao_espera', v_pos, 'checkin', v_min.checkin_em is not null) end);
end $$;

-- ===================================================================== leitura

create or replace function public.get_eventos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
begin
  return coalesce((select jsonb_agg(interno.descrever_evento(e.id, v) order by e.inicio, e.id) from public.eventos e), '[]'::jsonb);
end $$;

create or replace function public.get_evento(p_evento uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); r jsonb;
begin
  r := interno.descrever_evento(p_evento, v);
  if r is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  return r;
end $$;

-- Gestor: quem confirmou (e quem está na espera) em um evento.
create or replace function public.get_presencas(p_evento uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return coalesce((
    select jsonb_agg(to_jsonb(p) || jsonb_build_object('membro', jsonb_build_object('id', m.id, 'nome', m.nome, 'foto_path', m.foto_path))
                     order by p.entrou_fila_em, p.id)
    from public.presencas p join public.membros m on m.id = p.membro_id
    where p.evento_id = p_evento and p.status <> 'cancelado'), '[]'::jsonb);
end $$;

-- Extrato: o membro vê o próprio; o gestor vê o de qualquer um. Mais recentes primeiro, com marca "estornado".
create or replace function public.get_extrato(p_membro uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); alvo uuid;
begin
  alvo := coalesce(p_membro, v);
  if alvo <> v and not interno.eh_gestor() then
    raise exception 'Você só pode ver o seu próprio extrato.' using errcode = 'ZW403';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(l) || jsonb_build_object('estornado', exists (select 1 from public.lancamentos x where x.estorno_de = l.id))
                     order by l.criado_em desc, l.id)
    from public.lancamentos l where l.membro_id = alvo), '[]'::jsonb);
end $$;

-- Ranking da temporada (padrão) ou geral. Só membros ativos; gestores não entram.
create or replace function public.get_ranking(p_escopo text default 'temporada') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); t public.temporadas; r jsonb;
begin
  if p_escopo not in ('temporada', 'geral') then
    raise exception 'Escopo inválido: use "temporada" ou "geral".' using errcode = 'ZW001';
  end if;
  if p_escopo = 'temporada' then
    t := interno.temporada_atual();
    if t.id is null then return '[]'::jsonb; end if;
    select coalesce(jsonb_agg(jsonb_build_object('membro', jsonb_build_object('id', m.id, 'nome', m.nome, 'foto_path', m.foto_path),
                                                 'pontos', x.pontos, 'posicao', x.posicao) order by x.posicao, m.nome), '[]'::jsonb)
      into r from interno.ranking_linhas(t.inicio, t.fim) x join public.membros m on m.id = x.membro_id;
  else
    select coalesce(jsonb_agg(jsonb_build_object('membro', jsonb_build_object('id', m.id, 'nome', m.nome, 'foto_path', m.foto_path),
                                                 'pontos', x.pontos, 'posicao', x.posicao) order by x.posicao, m.nome), '[]'::jsonb)
      into r from interno.ranking_linhas(null, null) x join public.membros m on m.id = x.membro_id;
  end if;
  return r;
end $$;

create or replace function public.get_temporada() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); t public.temporadas;
begin
  t := interno.temporada_atual();
  if t.id is null then return null; end if;
  return jsonb_build_object(
    'id', t.id, 'nome', t.nome, 'inicio', t.inicio, 'fim', t.fim, 'encerrada_em', t.encerrada_em,
    'encerrada', t.encerrada_em is not null or now() > t.fim,
    'dias_restantes', greatest(0, ceil(extract(epoch from (t.fim - now())) / 86400))::integer,
    'dias_total', round(extract(epoch from (t.fim - t.inicio)) / 86400)::integer,
    'progresso', least(1, greatest(0, extract(epoch from (now() - t.inicio)) / extract(epoch from (t.fim - t.inicio)))),
    'premios', coalesce((select jsonb_agg(jsonb_build_object('posicoes', p.posicoes, 'premio', p.premio) order by p.ordem, p.id)
                         from public.premios_temporada p where p.temporada_id = t.id), '[]'::jsonb));
end $$;

-- Resultado final (retrato) de uma temporada encerrada, com a entrega dos prêmios.
create or replace function public.get_resultados_temporada(p_temporada uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id, 'posicao', r.posicao, 'pontos', r.pontos,
             'membro', jsonb_build_object('id', m.id, 'nome', m.nome, 'foto_path', m.foto_path),
             'premios_entregues', coalesce((select jsonb_agg(jsonb_build_object('premio', pe.premio, 'entregue_em', pe.entregue_em))
                                            from public.premios_entregues pe where pe.resultado_id = r.id), '[]'::jsonb))
           order by r.posicao, m.nome)
    from public.resultados_temporada r join public.membros m on m.id = r.membro_id
    where r.temporada_id = p_temporada), '[]'::jsonb);
end $$;

-- ===================================================================== eventos (gestores)

create or replace function public.salvar_evento(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v uuid := interno.exigir_gestor();
  k text; e public.eventos; novo boolean; t text; n integer;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Dados inválidos.' using errcode = 'ZW001';
  end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('id','titulo','descricao','tipo','inicio','fim','local','online','pontos','vagas','livro_id') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;

  novo := coalesce(p_dados ->> 'id', '') = '';
  if novo then
    e.id := gen_random_uuid(); e.criado_por := v; e.cancelado := false;
  else
    begin
      select * into e from public.eventos where id = (p_dados ->> 'id')::uuid for update;
    exception when invalid_text_representation then
      raise exception 'Evento não encontrado.' using errcode = 'ZW404';
    end;
    if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
    if e.cancelado then raise exception 'Este evento foi cancelado e não pode ser editado.' using errcode = 'ZW409'; end if;
  end if;

  t := btrim(coalesce(p_dados ->> 'titulo', case when novo then '' else e.titulo end));
  if char_length(t) not between 1 and 100 then raise exception 'Título: use de 1 a 100 caracteres.' using errcode = 'ZW001'; end if;
  e.titulo := t;
  if p_dados ? 'descricao' or novo then
    t := btrim(coalesce(p_dados ->> 'descricao', ''));
    if char_length(t) > 600 then raise exception 'Descrição: no máximo 600 caracteres.' using errcode = 'ZW001'; end if;
    e.descricao := t;
  end if;
  if p_dados ? 'tipo' or novo then
    e.tipo := p_dados ->> 'tipo';
    if e.tipo is null or e.tipo not in ('debate','livros','empreendedorismo','palestra','brainstorming','bemestar','esporte') then
      raise exception 'Escolha o tipo do evento.' using errcode = 'ZW001';
    end if;
  end if;
  if p_dados ? 'inicio' or novo then e.inicio := interno.ler_timestamp(p_dados ->> 'inicio', 'Início'); end if;
  if p_dados ? 'fim' or novo then e.fim := interno.ler_timestamp(p_dados ->> 'fim', 'Fim'); end if;
  if e.fim <= e.inicio then raise exception 'O fim precisa ser depois do início.' using errcode = 'ZW001'; end if;
  if p_dados ? 'local' or novo then
    t := btrim(coalesce(p_dados ->> 'local', ''));
    if char_length(t) > 120 then raise exception 'Local: no máximo 120 caracteres.' using errcode = 'ZW001'; end if;
    e.local := t;
  end if;
  if p_dados ? 'online' or novo then
    e.online := coalesce(p_dados ->> 'online', 'false') in ('true', 't', '1');
  end if;
  if p_dados ? 'pontos' or novo then
    begin n := coalesce(nullif(p_dados ->> 'pontos', ''), '0')::integer;
    exception when others then raise exception 'Pontos de presença: informe um número inteiro.' using errcode = 'ZW001'; end;
    if n not between 0 and 1000 then raise exception 'Pontos de presença: entre 0 e 1000.' using errcode = 'ZW001'; end if;
    e.pontos := n;
  end if;
  if p_dados ? 'vagas' or novo then
    if nullif(p_dados ->> 'vagas', '') is null then
      e.vagas := null;
    else
      begin n := (p_dados ->> 'vagas')::integer;
      exception when others then raise exception 'Limite de vagas: informe um número inteiro.' using errcode = 'ZW001'; end;
      if n not between 1 and 10000 then raise exception 'Limite de vagas: entre 1 e 10000.' using errcode = 'ZW001'; end if;
      e.vagas := n;
    end if;
  end if;
  if p_dados ? 'livro_id' or novo then
    begin e.livro_id := nullif(p_dados ->> 'livro_id', '')::uuid;
    exception when others then raise exception 'Livro inválido.' using errcode = 'ZW001'; end;
  end if;

  if novo then
    insert into public.eventos (id, titulo, descricao, tipo, inicio, fim, local, online, pontos, vagas, livro_id, criado_por)
    values (e.id, e.titulo, e.descricao, e.tipo, e.inicio, e.fim, e.local, e.online, e.pontos, e.vagas, e.livro_id, v);
  else
    update public.eventos set titulo = e.titulo, descricao = e.descricao, tipo = e.tipo, inicio = e.inicio, fim = e.fim,
           local = e.local, online = e.online, pontos = e.pontos, vagas = e.vagas, livro_id = e.livro_id
     where id = e.id;
    perform interno.promover_espera(e.id);   -- se o limite aumentou, a fila anda
  end if;
  perform interno.auditar(case when novo then 'criar_evento' else 'editar_evento' end, 'evento', e.id::text,
                          jsonb_build_object('titulo', e.titulo, 'pontos', e.pontos, 'vagas', e.vagas));
  return interno.descrever_evento(e.id, v);
end $$;

-- Cancela o evento (não apaga). Só se ninguém recebeu check-in (senão, desfaça os check-ins antes).
create or replace function public.cancelar_evento(p_evento uuid, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); e public.eventos;
begin
  select * into e from public.eventos where id = p_evento for update;
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  if e.cancelado then return; end if;
  if exists (select 1 from public.presencas where evento_id = p_evento and checkin_em is not null) then
    raise exception 'Este evento já tem check-ins. Desfaça os check-ins antes de cancelar.' using errcode = 'ZW409';
  end if;
  update public.eventos set cancelado = true where id = p_evento;
  perform interno.auditar('cancelar_evento', 'evento', p_evento::text, jsonb_build_object('motivo', left(btrim(coalesce(p_motivo, '')), 200)));
end $$;

-- ===================================================================== presença (membros)

create or replace function public.confirmar_presenca(p_evento uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); e public.eventos; pr public.presencas; v_conf integer; v_status text;
begin
  select * into e from public.eventos where id = p_evento for update;     -- trava: duas pessoas não pegam a última vaga
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  if e.cancelado then raise exception 'Este evento foi cancelado.' using errcode = 'ZW409'; end if;
  if e.fim < now() then raise exception 'Este evento já terminou.' using errcode = 'ZW409'; end if;

  select * into pr from public.presencas where evento_id = p_evento and membro_id = v for update;
  if pr.id is not null and pr.status <> 'cancelado' then
    return interno.descrever_evento(p_evento, v);                         -- já confirmada: nada a fazer
  end if;
  select count(*) into v_conf from public.presencas where evento_id = p_evento and status = 'confirmado';
  v_status := case when e.vagas is not null and v_conf >= e.vagas then 'espera' else 'confirmado' end;
  if pr.id is null then
    insert into public.presencas (evento_id, membro_id, status) values (p_evento, v, v_status);
  else
    update public.presencas set status = v_status, entrou_fila_em = now() where id = pr.id;   -- volta ao fim da fila
  end if;
  return interno.descrever_evento(p_evento, v);
end $$;

create or replace function public.cancelar_presenca(p_evento uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); e public.eventos; pr public.presencas;
begin
  select * into e from public.eventos where id = p_evento for update;
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  select * into pr from public.presencas where evento_id = p_evento and membro_id = v and status <> 'cancelado' for update;
  if pr.id is null then return interno.descrever_evento(p_evento, v); end if;
  if pr.checkin_em is not null then
    raise exception 'Sua presença já foi registrada e não pode ser cancelada.' using errcode = 'ZW409';
  end if;
  update public.presencas set status = 'cancelado' where id = pr.id;
  if pr.status = 'confirmado' then perform interno.promover_espera(p_evento); end if;
  return interno.descrever_evento(p_evento, v);
end $$;

-- ===================================================================== check-in e pontos (gestores)

-- Marca presença e gera o lançamento de pontos do evento. Aceita quem não confirmou antes.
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
    insert into public.lancamentos (membro_id, pontos, tipo, origem, evento_id, presenca_id, descricao, criado_por)
    values (p_membro, e.pontos, 'presenca', 'evento', p_evento, pr.id, left('Presença: ' || e.titulo, 200), v)
    returning id into l_id;
  end if;
  perform interno.apos_checkin(p_evento, p_membro);
  perform interno.auditar('fazer_checkin', 'evento', p_evento::text, jsonb_build_object('membro', p_membro, 'pontos', e.pontos));
  return jsonb_build_object('presenca_id', pr.id, 'checkin_em', pr.checkin_em, 'pontos', e.pontos, 'lancamento_id', l_id);
end $$;

-- Desfaz o check-in. O lançamento original PERMANECE e um ESTORNO (pontos negativos) é registrado.
create or replace function public.desfazer_checkin(p_evento uuid, p_membro uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); e public.eventos; pr public.presencas; o public.lancamentos; l_id uuid;
begin
  select * into e from public.eventos where id = p_evento for update;
  if e.id is null then raise exception 'Evento não encontrado.' using errcode = 'ZW404'; end if;
  select * into pr from public.presencas where evento_id = p_evento and membro_id = p_membro for update;
  if pr.id is null or pr.checkin_em is null then
    raise exception 'Não há check-in para desfazer.' using errcode = 'ZW404';
  end if;
  select * into o from public.lancamentos l
   where l.presenca_id = pr.id and l.tipo = 'presenca'
     and not exists (select 1 from public.lancamentos x where x.estorno_de = l.id)
   order by l.criado_em desc, l.id limit 1;
  update public.presencas set checkin_em = null, checkin_por = null, checkin_metodo = null where id = pr.id;
  if o.id is not null then
    insert into public.lancamentos (membro_id, pontos, tipo, origem, evento_id, presenca_id, estorno_de, descricao, criado_por, ocorrido_em)
    values (p_membro, -o.pontos, 'estorno', 'evento', p_evento, pr.id, o.id, left('Estorno: ' || o.descricao, 200), v, o.ocorrido_em)
    returning id into l_id;
  end if;
  perform interno.auditar('desfazer_checkin', 'evento', p_evento::text, jsonb_build_object('membro', p_membro));
  return jsonb_build_object('presenca_id', pr.id, 'estorno_id', l_id);
end $$;

-- Lançamento MANUAL de pontos. Só: debate, outro e amigo (exceção manual). Sempre positivo: correções são estornos.
-- (Na fase 3 o valor padrão passa a vir das regras de pontuação.)
create or replace function public.lancar_pontos(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v uuid := interno.exigir_gestor();
  k text; v_membro uuid; v_amigo uuid; v_tipo text; n integer; t text; v_ref text; v_nome text; lan public.lancamentos;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('membro_id','tipo','pontos','descricao','amigo_id') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  begin v_membro := (p_dados ->> 'membro_id')::uuid; exception when others then v_membro := null; end;
  if v_membro is null or not exists (select 1 from public.membros where id = v_membro and papel = 'membro' and ativo) then
    raise exception 'Escolha um membro.' using errcode = 'ZW404';
  end if;
  v_tipo := p_dados ->> 'tipo';
  if v_tipo = 'presenca' then raise exception 'Pontos de presença são gerados pelo check-in no evento.' using errcode = 'ZW001'; end if;
  if v_tipo in ('desafio','livro_do_mes','indicar_livro','perfil_completo','feedback_evento','comentario','estorno') then
    raise exception 'Esse tipo de ponto é lançado pelo próprio fluxo (confirmação, aprovação ou automático), não à mão.' using errcode = 'ZW001';
  end if;
  if v_tipo is null or v_tipo not in ('debate','outro','amigo') then
    raise exception 'Escolha o tipo: debate, outro ou amigo.' using errcode = 'ZW001';
  end if;
  begin n := (p_dados ->> 'pontos')::integer; exception when others then n := null; end;
  if n is null or n < 1 or n > 1000 then
    raise exception 'Pontos: informe um número inteiro de 1 a 1000. Para descontar, estorne um lançamento.' using errcode = 'ZW001';
  end if;
  t := btrim(coalesce(p_dados ->> 'descricao', ''));
  if char_length(t) > 140 then raise exception 'Descrição: no máximo 140 caracteres.' using errcode = 'ZW001'; end if;

  if v_tipo = 'amigo' then
    begin v_amigo := (p_dados ->> 'amigo_id')::uuid; exception when others then v_amigo := null; end;
    select nome into v_nome from public.membros where id = v_amigo and papel = 'membro' and ativo;
    if v_nome is null then raise exception 'Escolha o amigo que foi trazido.' using errcode = 'ZW404'; end if;
    if v_amigo = v_membro then raise exception 'O amigo precisa ser outra pessoa.' using errcode = 'ZW001'; end if;
    if not exists (select 1 from public.presencas where membro_id = v_amigo and checkin_em is not null) then
      raise exception '% ainda não fez check-in em nenhum evento. Os pontos só contam depois disso.', v_nome using errcode = 'ZW409';
    end if;
    v_ref := 'amigo:' || v_amigo::text;
    perform pg_advisory_xact_lock(hashtext(v_ref));
    if exists (select 1 from public.lancamentos l where l.tipo = 'amigo' and l.referencia = v_ref
                 and not exists (select 1 from public.lancamentos x where x.estorno_de = l.id)) then
      raise exception 'Os pontos por trazer % já foram lançados.', v_nome using errcode = 'ZW409';
    end if;
    if t = '' then t := 'Trouxe um amigo: ' || v_nome; end if;
  elsif t = '' then
    t := case v_tipo when 'debate' then 'Conduziu um debate' else 'Contribuição' end;
  end if;

  insert into public.lancamentos (membro_id, pontos, tipo, origem, referencia, amigo_id, descricao, criado_por)
  values (v_membro, n, v_tipo, 'manual', v_ref, v_amigo, t, v) returning * into lan;
  perform interno.auditar('lancar_pontos', 'membro', v_membro::text, jsonb_build_object('tipo', v_tipo, 'pontos', n, 'lancamento', lan.id));
  return to_jsonb(lan);
end $$;

-- Estorna um lançamento (gera um lançamento negativo; o original continua no histórico). Uma única vez.
create or replace function public.estornar_lancamento(p_lancamento uuid, p_motivo text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); o public.lancamentos; l public.lancamentos; t text := btrim(coalesce(p_motivo, ''));
begin
  if char_length(t) > 80 then raise exception 'Motivo: no máximo 80 caracteres.' using errcode = 'ZW001'; end if;
  select * into o from public.lancamentos where id = p_lancamento for update;
  if o.id is null then raise exception 'Lançamento não encontrado.' using errcode = 'ZW404'; end if;
  if o.tipo = 'estorno' then raise exception 'Um estorno não pode ser estornado.' using errcode = 'ZW409'; end if;
  if o.tipo = 'presenca' then raise exception 'Para estornar uma presença, desfaça o check-in no evento.' using errcode = 'ZW409'; end if;
  begin
    insert into public.lancamentos (membro_id, pontos, tipo, origem, evento_id, estorno_de, descricao, criado_por, ocorrido_em)
    values (o.membro_id, -o.pontos, 'estorno', o.origem, o.evento_id, o.id,
            left('Estorno: ' || o.descricao || case when t <> '' then ' (' || t || ')' else '' end, 200), v, o.ocorrido_em)
    returning * into l;
  exception when unique_violation then
    raise exception 'Esse lançamento já foi estornado.' using errcode = 'ZW409';
  end;
  perform interno.auditar('estornar_lancamento', 'lancamento', o.id::text, jsonb_build_object('motivo', t));
  return to_jsonb(l);
end $$;

-- ===================================================================== temporadas (gestores)

create or replace function public.criar_temporada(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); k text; t_id uuid := gen_random_uuid(); v_nome text; v_ini timestamptz; v_fim timestamptz; p jsonb; i integer := 0;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('nome','inicio','fim','premios') then raise exception 'Campo não permitido: %.', k using errcode = 'ZW403'; end if;
  end loop;
  v_nome := btrim(coalesce(p_dados ->> 'nome', ''));
  if char_length(v_nome) not between 1 and 60 then raise exception 'Nome: use de 1 a 60 caracteres.' using errcode = 'ZW001'; end if;
  v_ini := interno.ler_timestamp(p_dados ->> 'inicio', 'Início');
  v_fim := interno.ler_timestamp(p_dados ->> 'fim', 'Fim');
  if v_fim <= v_ini then raise exception 'O fim precisa ser depois do início.' using errcode = 'ZW001'; end if;
  begin
    insert into public.temporadas (id, nome, inicio, fim, criado_por) values (t_id, v_nome, v_ini, v_fim, v);
  exception when exclusion_violation then
    raise exception 'As datas se sobrepõem a outra temporada.' using errcode = 'ZW409';
  end;
  if p_dados ? 'premios' and jsonb_typeof(p_dados -> 'premios') = 'array' then
    for p in select * from jsonb_array_elements(p_dados -> 'premios') loop
      i := i + 1;
      if char_length(btrim(coalesce(p ->> 'posicoes', ''))) not between 1 and 60 or char_length(btrim(coalesce(p ->> 'premio', ''))) not between 1 and 200 then
        raise exception 'Prêmio %: preencha as posições (até 60 caracteres) e o prêmio (até 200).', i using errcode = 'ZW001';
      end if;
      insert into public.premios_temporada (temporada_id, ordem, posicoes, premio) values (t_id, i, btrim(p ->> 'posicoes'), btrim(p ->> 'premio'));
    end loop;
  end if;
  perform interno.auditar('criar_temporada', 'temporada', t_id::text, jsonb_build_object('nome', v_nome));
  return jsonb_build_object('id', t_id, 'nome', v_nome, 'inicio', v_ini, 'fim', v_fim);
end $$;

-- Encerra a temporada e GRAVA o retrato final do ranking. Irreversível. Só gestores.
-- Depois do fim, encerra normalmente; antes do fim, só com p_antecipar = true (o fim passa a ser agora).
create or replace function public.encerrar_temporada(p_temporada uuid, p_antecipar boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); t public.temporadas; n integer;
begin
  select * into t from public.temporadas where id = p_temporada for update;
  if t.id is null then raise exception 'Temporada não encontrada.' using errcode = 'ZW404'; end if;
  if t.encerrada_em is not null then raise exception 'Esta temporada já foi encerrada.' using errcode = 'ZW409'; end if;
  if now() < t.inicio then raise exception 'Esta temporada ainda não começou.' using errcode = 'ZW409'; end if;
  if now() < t.fim then
    if p_antecipar is not true then
      raise exception 'A temporada só termina em %. Para encerrar antes, confirme o encerramento antecipado.', to_char(t.fim at time zone 'America/Sao_Paulo', 'DD/MM/YYYY') using errcode = 'ZW409';
    end if;
    update public.temporadas set fim = now() where id = t.id returning * into t;
  end if;
  insert into public.resultados_temporada (temporada_id, membro_id, posicao, pontos)
  select t.id, x.membro_id, x.posicao, x.pontos
  from interno.ranking_linhas(t.inicio, t.fim, true) x where x.pontos > 0;
  get diagnostics n = row_count;
  update public.temporadas set encerrada_em = now() where id = t.id;
  perform interno.auditar('encerrar_temporada', 'temporada', t.id::text, jsonb_build_object('classificados', n, 'antecipada', p_antecipar));
  return jsonb_build_object('temporada_id', t.id, 'classificados', n);
end $$;

-- Só registra que um prêmio foi entregue (a entrega em si é manual).
create or replace function public.marcar_premio_entregue(p_resultado uuid, p_premio text, p_observacao text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); t text := btrim(coalesce(p_premio, '')); o text := btrim(coalesce(p_observacao, ''));
begin
  if char_length(t) not between 1 and 200 then raise exception 'Informe qual prêmio foi entregue (até 200 caracteres).' using errcode = 'ZW001'; end if;
  if char_length(o) > 200 then raise exception 'Observação: no máximo 200 caracteres.' using errcode = 'ZW001'; end if;
  if not exists (select 1 from public.resultados_temporada where id = p_resultado) then
    raise exception 'Resultado não encontrado.' using errcode = 'ZW404';
  end if;
  begin
    insert into public.premios_entregues (resultado_id, premio, entregue_por, observacao) values (p_resultado, t, v, o);
  exception when unique_violation then
    raise exception 'Esse prêmio já foi marcado como entregue.' using errcode = 'ZW409';
  end;
  perform interno.auditar('marcar_premio_entregue', 'resultado', p_resultado::text, jsonb_build_object('premio', t));
end $$;

-- ===================================================================== permissões de execução
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno') and p.prokind = 'f'
      and p.proname in ('ler_timestamp','temporada_atual','ranking_linhas','apos_checkin','promover_espera','descrever_evento',
        'get_eventos','get_evento','get_presencas','get_extrato','get_ranking','get_temporada','get_resultados_temporada',
        'salvar_evento','cancelar_evento','confirmar_presenca','cancelar_presenca','fazer_checkin','desfazer_checkin',
        'lancar_pontos','estornar_lancamento','criar_temporada','encerrar_temporada','marcar_premio_entregue')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

grant execute on function public.get_eventos() to authenticated;
grant execute on function public.get_evento(uuid) to authenticated;
grant execute on function public.get_presencas(uuid) to authenticated;
grant execute on function public.get_extrato(uuid) to authenticated;
grant execute on function public.get_ranking(text) to authenticated;
grant execute on function public.get_temporada() to authenticated;
grant execute on function public.get_resultados_temporada(uuid) to authenticated;
grant execute on function public.salvar_evento(jsonb) to authenticated;
grant execute on function public.cancelar_evento(uuid, text) to authenticated;
grant execute on function public.confirmar_presenca(uuid) to authenticated;
grant execute on function public.cancelar_presenca(uuid) to authenticated;
grant execute on function public.fazer_checkin(uuid, uuid) to authenticated;
grant execute on function public.desfazer_checkin(uuid, uuid) to authenticated;
grant execute on function public.lancar_pontos(jsonb) to authenticated;
grant execute on function public.estornar_lancamento(uuid, text) to authenticated;
grant execute on function public.criar_temporada(jsonb) to authenticated;
grant execute on function public.encerrar_temporada(uuid, boolean) to authenticated;
grant execute on function public.marcar_premio_entregue(uuid, text, text) to authenticated;

commit;
