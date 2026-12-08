-- =====================================================================================================
-- 0311 · EMBAIXADORES (cargo INTERNO, nunca citado nas páginas públicas)
-- Aplique DEPOIS da 0301. Só ACRESCENTA tabelas/funções e recria algumas funções (nenhum dado existente muda).
--
-- Regras (aprovadas):
--  * Quem designa é SEMPRE um gestor, manualmente, com auditoria. Teto de embaixadores ativos configurável (padrão 10).
--  * Embaixador: plano Completo grátis (100% só na MENSALIDADE). Em loja/eventos vale o desconto do plano Completo
--    (e, se configurado, o desconto próprio de embaixador, padrão 0; vale o MAIOR, sem somar).
--  * Pausa por inatividade (padrão 60 dias sem check-in, contados da designação ou do último check-in): calculada na hora,
--    sem rotina agendada. Pausado perde a gratuidade, mantém o título e volta sozinho no próximo check-in.
--  * Na lista de espera de eventos, embaixador passa na frente de TODOS os que não são embaixadores (inclusive quem já
--    esperava); entre embaixadores vale a ordem de chegada.
--  * Quem vira embaixador deixa a vaga de promotor (motivo "Promovido a embaixador"); a vaga volta a ser preenchida pelo
--    próximo da fila do pré-cadastro enquanto o pré-cadastro estiver aberto (a conta de vagas já é calculada na hora).
--  * Selos (calculados, não gravados): "Promotor Geração 1" (fica como histórico) e "Embaixador". Os dois podem coexistir.
--  * Dormentes (só colunas de configuração; sem tabelas de pagamento): comissão por indicado pagante, ingresso grátis ao
--    vender X ingressos, "indique e ganhe" dos promotores. Nada disso é aplicado ainda.
--  * Regra para a fase 3 (registrada aqui): embaixador NÃO é rebaixado por nível/pontos.
-- Rode uma vez; os "create or replace" e "if not exists" permitem reaplicar sem estragar.
-- =====================================================================================================

begin;

-- ---------------------------------------------------------------- configuração (uma linha)
create table if not exists public.config_embaixadores (
  id                          boolean primary key default true check (id),
  teto                        integer not null default 10 check (teto between 1 and 1000),
  pausa_dias                  integer not null default 60 check (pausa_dias between 1 and 3650),
  desconto_loja_eventos_pct   integer not null default 0 check (desconto_loja_eventos_pct between 0 and 100),
  -- dormentes (ainda sem efeito): preencher só quando houver pagamento integrado
  comissao_pct                integer check (comissao_pct is null or comissao_pct between 0 and 100),
  comissao_mensalidades       integer check (comissao_mensalidades is null or comissao_mensalidades between 1 and 120),
  ingresso_gratis_a_cada      integer check (ingresso_gratis_a_cada is null or ingresso_gratis_a_cada between 1 and 100000),
  indique_ganhe_promotor_pct  integer check (indique_ganhe_promotor_pct is null or indique_ganhe_promotor_pct between 0 and 100),
  atualizado_em               timestamptz not null default now()
);
insert into public.config_embaixadores (id) values (true) on conflict (id) do nothing;

-- ---------------------------------------------------------------- embaixadores (uma linha por designação)
create table if not exists public.embaixadores (
  id               uuid primary key default gen_random_uuid(),
  membro_id        uuid not null references public.membros(id),
  designado_em     timestamptz not null default now(),
  designado_por    uuid references public.membros(id),       -- null = comando SQL direto
  motivo           text check (motivo is null or char_length(motivo) <= 200),
  encerrado_em     timestamptz,
  encerrado_por    uuid references public.membros(id),
  motivo_encerramento text check (motivo_encerramento is null or char_length(motivo_encerramento) <= 200),
  check ((encerrado_em is null) = (motivo_encerramento is null))
);
create unique index if not exists embaixadores_membro_ativo_uq on public.embaixadores (membro_id) where encerrado_em is null;

alter table public.config_embaixadores enable row level security;
alter table public.embaixadores        enable row level security;
revoke all on public.config_embaixadores, public.embaixadores from anon, authenticated;
grant select on public.config_embaixadores, public.embaixadores to authenticated;

-- Quem é embaixador não é público: só gestores leem a lista. O membro lê (se tiver acesso) apenas a PRÓPRIA linha.
drop policy if exists config_embaixadores_leitura on public.config_embaixadores;
create policy config_embaixadores_leitura on public.config_embaixadores for select to authenticated using ((select interno.eh_gestor()));
drop policy if exists embaixadores_leitura on public.embaixadores;
create policy embaixadores_leitura on public.embaixadores for select to authenticated
  using ((select interno.eh_gestor()) or (membro_id = (select auth.uid()) and (select interno.tem_acesso())));

-- ---------------------------------------------------------------- travas no banco (valem para qualquer caminho de escrita)
-- Teto e elegibilidade: só membro ativo, não gestor, não excluído; e nunca mais embaixadores ativos que o teto.
create or replace function interno.ao_designar_embaixador() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_teto integer; v_ativos integer;
begin
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores.teto'));
  if not exists (select 1 from public.membros where id = new.membro_id and papel = 'membro' and ativo and anonimizado_em is null) then
    raise exception 'Só um membro ativo (não gestor) pode ser embaixador.' using errcode = 'ZW409';
  end if;
  select teto into v_teto from public.config_embaixadores;
  select count(*) into v_ativos from public.embaixadores e join public.membros m on m.id = e.membro_id
   where e.encerrado_em is null and m.ativo and m.anonimizado_em is null;
  if v_ativos >= v_teto then
    raise exception 'O teto de % embaixadores já foi atingido.', v_teto using errcode = 'ZW409';
  end if;
  return new;
end $$;
revoke execute on function interno.ao_designar_embaixador() from public, anon, authenticated;

drop trigger if exists zw_embaixador_teto on public.embaixadores;
create trigger zw_embaixador_teto before insert on public.embaixadores
  for each row execute function interno.ao_designar_embaixador();

-- ---------------------------------------------------------------- estado (calculado na hora)
-- null = não é embaixador · 'ativo' · 'pausado' (título mantido, gratuidade suspensa)
create or replace function interno.estado_embaixador(p_membro uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when e.id is null then null
    when now() > greatest(e.designado_em, coalesce((select max(p.checkin_em) from public.presencas p where p.membro_id = e.membro_id), e.designado_em))
                 + make_interval(days => c.pausa_dias) then 'pausado'
    else 'ativo' end
  from public.config_embaixadores c
  left join public.embaixadores e on e.membro_id = p_membro and e.encerrado_em is null
       and exists (select 1 from public.membros m where m.id = e.membro_id and m.ativo and m.anonimizado_em is null);
$$;

-- Selos do membro (calculados). "promotor_geracao_1" fica como história mesmo depois de virar embaixador.
create or replace function interno.selos_membro(p_membro uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_remove(array[
    case when exists (select 1 from public.promotores x where x.membro_id = p_membro
                        and (x.liberada_em is null or x.motivo_liberacao = 'Promovido a embaixador')) then 'promotor_geracao_1' end,
    case when interno.estado_embaixador(p_membro) is not null then 'embaixador' end], null), '{}');
$$;

-- ---------------------------------------------------------------- desconto (recriada: agora com embaixador)
-- Mensalidade: embaixador ATIVO = 100%; senão o do promotor (se for). Loja/eventos: o MAIOR entre plano, promotor e embaixador.
create or replace function interno.desconto_pct(p_membro uuid, p_destino text) returns integer
language plpgsql stable security definer set search_path = '' as $$
declare v_plano text := interno.plano_efetivo(p_membro); pl public.planos; v_plano_pct integer := 0; v_prom integer := 0; v_emb integer := 0;
        v_estado text;
begin
  if v_plano is null then return 0; end if;
  if p_destino not in ('loja', 'eventos', 'mensalidade') then
    raise exception 'Destino de desconto inválido.' using errcode = 'ZW001';
  end if;
  select * into pl from public.planos where slug = v_plano;
  if p_destino = 'loja' then v_plano_pct := coalesce(pl.desconto_loja_pct, 0);
  elsif p_destino = 'eventos' then v_plano_pct := coalesce(pl.desconto_eventos_pct, 0);
  end if;
  if exists (select 1 from public.promotores where membro_id = p_membro and liberada_em is null) then
    select desconto_promotor_pct into v_prom from public.config_acesso;
  end if;
  v_estado := interno.estado_embaixador(p_membro);
  if v_estado is not null then
    if p_destino = 'mensalidade' then
      if v_estado = 'ativo' then v_emb := 100; end if;
    else
      -- embaixador (ativo ou pausado) tem, em loja/eventos, o desconto do plano Completo e o próprio, se houver
      select case p_destino when 'loja' then p2.desconto_loja_pct else p2.desconto_eventos_pct end into v_plano_pct
        from public.planos p2 where p2.slug = 'completo';
      select desconto_loja_eventos_pct into v_emb from public.config_embaixadores;
    end if;
  end if;
  return greatest(v_plano_pct, coalesce(v_prom, 0), coalesce(v_emb, 0));
end $$;

-- ---------------------------------------------------------------- lista de espera: embaixador passa na frente
create or replace function interno.promover_espera(p_evento uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare e public.eventos; v_conf integer; v_id uuid; n integer := 0;
begin
  select * into e from public.eventos where id = p_evento;
  if e.id is null or e.vagas is null then return 0; end if;
  loop
    select count(*) into v_conf from public.presencas where evento_id = p_evento and status = 'confirmado';
    exit when v_conf >= e.vagas;
    select p.id into v_id from public.presencas p where p.evento_id = p_evento and p.status = 'espera'
      order by (interno.estado_embaixador(p.membro_id) is null), p.entrou_fila_em, p.id limit 1 for update;
    exit when v_id is null;
    update public.presencas set status = 'confirmado' where id = v_id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Posição na espera na MESMA ordem usada para promover (embaixadores primeiro).
create or replace function interno.descrever_evento(p_evento uuid, p_eu uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.eventos; v_conf integer; v_chk integer; v_esp integer; v_min public.presencas; v_pos integer; v_plano text; v_pct integer;
        v_eu_emb boolean;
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
    v_eu_emb := interno.estado_embaixador(p_eu) is not null;
    select count(*) into v_pos from public.presencas x
     where x.evento_id = p_evento and x.status = 'espera'
       and ((interno.estado_embaixador(x.membro_id) is null), x.entrou_fila_em, x.id) <= (not v_eu_emb, v_min.entrou_fila_em, v_min.id);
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

-- ---------------------------------------------------------------- designar / encerrar (gestores)
-- Núcleo: usado pela função pública e pelos comandos de SQL Editor. p_ator null = comando direto.
create or replace function interno.designar_embaixador_core(p_membro uuid, p_motivo text, p_ator uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t text := nullif(btrim(coalesce(p_motivo, '')), ''); v_vaga integer; v_id uuid;
begin
  if t is not null and char_length(t) > 200 then raise exception 'Motivo: no máximo 200 caracteres.' using errcode = 'ZW001'; end if;
  if not exists (select 1 from public.membros where id = p_membro and papel = 'membro' and anonimizado_em is null) then
    raise exception 'Membro não encontrado.' using errcode = 'ZW404';
  end if;
  if exists (select 1 from public.embaixadores where membro_id = p_membro and encerrado_em is null) then
    raise exception 'Esta pessoa já é embaixadora.' using errcode = 'ZW409';
  end if;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  insert into public.embaixadores (membro_id, designado_por, motivo) values (p_membro, p_ator, t) returning id into v_id;   -- o teto é conferido pela trava
  -- a vaga de promotor (se houver) é liberada; o próximo da fila do pré-cadastro passa a ocupá-la (conta feita na hora)
  update public.promotores set liberada_em = now(), liberada_por = p_ator, motivo_liberacao = 'Promovido a embaixador'
   where membro_id = p_membro and liberada_em is null
  returning numero_vaga into v_vaga;
  perform interno.auditar('designar_embaixador', 'membro', p_membro::text,
    jsonb_build_object('motivo', t, 'vaga_promotor_liberada', v_vaga));
  return jsonb_build_object('embaixador_id', v_id, 'vaga_promotor_liberada', v_vaga);
end $$;

create or replace function public.designar_embaixador(p_membro uuid, p_motivo text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.designar_embaixador_core(p_membro, p_motivo, v);
end $$;

create or replace function public.encerrar_embaixador(p_membro uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); t text := btrim(coalesce(p_motivo, '')); n integer;
begin
  if char_length(t) not between 3 and 200 then raise exception 'Informe o motivo (de 3 a 200 caracteres).' using errcode = 'ZW001'; end if;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  update public.embaixadores set encerrado_em = now(), encerrado_por = v, motivo_encerramento = t
   where membro_id = p_membro and encerrado_em is null;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Esta pessoa não é embaixadora.' using errcode = 'ZW404'; end if;
  perform interno.auditar('encerrar_embaixador', 'membro', p_membro::text, jsonb_build_object('motivo', t));
end $$;

-- Configuração (gestores). Parâmetros dormentes aceitam null (= desligado).
create or replace function public.salvar_config_embaixadores(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); k text; c public.config_embaixadores; v_ativos integer;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('teto', 'pausa_dias', 'desconto_loja_eventos_pct', 'comissao_pct', 'comissao_mensalidades',
                 'ingresso_gratis_a_cada', 'indique_ganhe_promotor_pct') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores.teto'));
  select * into c from public.config_embaixadores for update;
  if p_dados ? 'teto' then c.teto := interno.ler_inteiro(p_dados ->> 'teto', 'Teto de embaixadores', 1, 1000); end if;
  if p_dados ? 'pausa_dias' then c.pausa_dias := interno.ler_inteiro(p_dados ->> 'pausa_dias', 'Dias sem check-in para pausar', 1, 3650); end if;
  if p_dados ? 'desconto_loja_eventos_pct' then c.desconto_loja_eventos_pct := interno.ler_inteiro(p_dados ->> 'desconto_loja_eventos_pct', 'Desconto de embaixador em loja/eventos (%)', 0, 100); end if;
  if p_dados ? 'comissao_pct' then c.comissao_pct := case when nullif(p_dados ->> 'comissao_pct', '') is null then null else interno.ler_inteiro(p_dados ->> 'comissao_pct', 'Comissão (%)', 0, 100) end; end if;
  if p_dados ? 'comissao_mensalidades' then c.comissao_mensalidades := case when nullif(p_dados ->> 'comissao_mensalidades', '') is null then null else interno.ler_inteiro(p_dados ->> 'comissao_mensalidades', 'Mensalidades com comissão', 1, 120) end; end if;
  if p_dados ? 'ingresso_gratis_a_cada' then c.ingresso_gratis_a_cada := case when nullif(p_dados ->> 'ingresso_gratis_a_cada', '') is null then null else interno.ler_inteiro(p_dados ->> 'ingresso_gratis_a_cada', 'Ingresso grátis a cada', 1, 100000) end; end if;
  if p_dados ? 'indique_ganhe_promotor_pct' then c.indique_ganhe_promotor_pct := case when nullif(p_dados ->> 'indique_ganhe_promotor_pct', '') is null then null else interno.ler_inteiro(p_dados ->> 'indique_ganhe_promotor_pct', 'Indique e ganhe (%)', 0, 100) end; end if;
  select count(*) into v_ativos from public.embaixadores e join public.membros m on m.id = e.membro_id
   where e.encerrado_em is null and m.ativo and m.anonimizado_em is null;
  if c.teto < v_ativos then
    raise exception 'Já existem % embaixadores. Encerre algum antes de reduzir o teto.', v_ativos using errcode = 'ZW409';
  end if;
  update public.config_embaixadores set teto = c.teto, pausa_dias = c.pausa_dias, desconto_loja_eventos_pct = c.desconto_loja_eventos_pct,
         comissao_pct = c.comissao_pct, comissao_mensalidades = c.comissao_mensalidades,
         ingresso_gratis_a_cada = c.ingresso_gratis_a_cada, indique_ganhe_promotor_pct = c.indique_ganhe_promotor_pct, atualizado_em = now()
   where id;
  perform interno.auditar('salvar_config_embaixadores', 'config', 'embaixadores', p_dados);
  return to_jsonb(c);
end $$;

-- Lista para o painel (gestores).
create or replace function interno.listar_embaixadores_core() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'membro', jsonb_build_object('id', m.id, 'nome', m.nome), 'email', mp.email,
    'estado', interno.estado_embaixador(m.id), 'designado_em', e.designado_em, 'motivo', e.motivo,
    'ultimo_checkin', (select max(p.checkin_em) from public.presencas p where p.membro_id = m.id),
    'selos', to_jsonb(interno.selos_membro(m.id))) order by e.designado_em, e.id), '[]'::jsonb)
  from public.embaixadores e join public.membros m on m.id = e.membro_id
  left join public.membros_privado mp on mp.membro_id = m.id
  where e.encerrado_em is null and m.anonimizado_em is null;
$$;

create or replace function public.listar_embaixadores() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.listar_embaixadores_core();
end $$;

-- O próprio membro: selos e situação (não revela nada de ninguém além dele).
create or replace function public.meus_selos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
begin
  return jsonb_build_object('selos', to_jsonb(interno.selos_membro(v)), 'embaixador_estado', interno.estado_embaixador(v));
end $$;

-- Comandos para o SQL Editor (sem permissão para o navegador).
create or replace function interno.admin_designar_embaixador(p_email text, p_motivo text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  select membro_id into v_id from public.membros_privado where email = lower(btrim(coalesce(p_email, '')));
  if v_id is null then raise exception 'Nenhum membro com esse e-mail.' using errcode = 'ZW404'; end if;
  return interno.designar_embaixador_core(v_id, p_motivo, null);
end $$;

-- ---------------------------------------------------------------- recriadas: meu_desconto, lista de acessos, promoção a gestor
create or replace function public.meu_desconto() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); v_estado text := interno.estado_embaixador(v);
begin
  return jsonb_build_object(
    'eventos_pct', interno.desconto_pct(v, 'eventos'), 'loja_pct', interno.desconto_pct(v, 'loja'),
    'mensalidade_pct', interno.desconto_pct(v, 'mensalidade'),
    'promotor', exists (select 1 from public.promotores where membro_id = v and liberada_em is null),
    'embaixador', v_estado is not null, 'embaixador_pausado', coalesce(v_estado = 'pausado', false));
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
    'promotor', exists (select 1 from public.promotores e where e.membro_id = m.id and e.liberada_em is null),
    'embaixador', interno.estado_embaixador(m.id),
    'selos', to_jsonb(interno.selos_membro(m.id))
  ) order by m.nome, m.id), '[]'::jsonb)
  from public.membros m
  left join public.acessos a on a.membro_id = m.id
  left join public.membros_privado mp on mp.membro_id = m.id
  where m.papel = 'membro' and m.anonimizado_em is null;
$$;

create or replace function interno.promover_a_gestor(p_email text) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid; e text := lower(btrim(coalesce(p_email, '')));
begin
  select membro_id into v from public.membros_privado where email = e;
  if v is null then
    raise exception 'Nenhum membro cadastrado com o e-mail %.', e using errcode = 'ZW404';
  end if;
  update public.membros set papel = 'gestor' where id = v;
  update public.promotores set liberada_em = now(), motivo_liberacao = 'Promovido a gestor'
   where membro_id = v and liberada_em is null;
  update public.embaixadores set encerrado_em = now(), motivo_encerramento = 'Promovido a gestor'
   where membro_id = v and encerrado_em is null;
  perform interno.auditar('promover_a_gestor', 'membro', v::text);
  return 'ok: ' || e || ' agora é gestor';
end $$;

-- ---------------------------------------------------------------- permissões de execução
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno') and p.prokind = 'f'
      and p.proname in ('ao_designar_embaixador','estado_embaixador','selos_membro','desconto_pct','promover_espera','descrever_evento',
        'designar_embaixador_core','designar_embaixador','encerrar_embaixador','salvar_config_embaixadores','listar_embaixadores_core',
        'listar_embaixadores','meus_selos','admin_designar_embaixador','meu_desconto','listar_acessos_core','promover_a_gestor')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

grant execute on function public.designar_embaixador(uuid, text) to authenticated;
grant execute on function public.encerrar_embaixador(uuid, text) to authenticated;
grant execute on function public.salvar_config_embaixadores(jsonb) to authenticated;
grant execute on function public.listar_embaixadores() to authenticated;
grant execute on function public.meus_selos() to authenticated;
grant execute on function public.meu_desconto() to authenticated;

commit;
