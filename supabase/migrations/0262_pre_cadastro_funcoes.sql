-- =====================================================================================
-- 0262_pre_cadastro_funcoes.sql  ·  PRÉ-CADASTRO (LP de lançamento): funções
-- Aplique DEPOIS do 0252 e do 0261. Reaplicável ("create or replace"). Só RECRIA funções.
-- Códigos de erro: ZW001 dado inválido · ZW403 sem permissão · ZW404 não encontrado · ZW409 conflito
--
-- Visitante (anon) só pode: pre_cadastrar (insere), lp_status e contador_embaixadores (números), validar_cadastro.
-- Ordem das vagas de Embaixador Geração 1 = ordem do pré-cadastro (não a do cadastro final).
-- =====================================================================================

begin;

-- ===================================================================== apoio (schema interno)

-- O pré-cadastro foi feito dentro da janela do programa de embaixadores?
create or replace function interno.pre_cadastro_na_janela(p_criado timestamptz) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_criado <= c.cadastro_fim and (c.cadastro_inicio is null or p_criado >= c.cadastro_inicio) from public.config_embaixadores c;
$$;

-- Pré-cadastros que "seguram" uma vaga: em andamento, ou concluídos que AINDA ocupam uma vaga de embaixador.
-- (Concluído sem vaga, ou com a vaga liberada depois, não segura nada.)
create or replace function interno.pre_cadastros_validos() returns setof public.pre_cadastros
language sql stable security definer set search_path = '' as $$
  select x.* from public.pre_cadastros x
  where interno.pre_cadastro_na_janela(x.criado_em)
    and (x.status in ('novo', 'convidado')
         or (x.status = 'concluido' and exists (select 1 from public.embaixadores e where e.membro_id = x.membro_id and e.liberada_em is null)));
$$;

-- Posição (1, 2, 3...) na fila de vagas de embaixador.
create or replace function interno.posicao_pre_cadastro(p_id uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer from interno.pre_cadastros_validos() x
  where x.ordem <= (select ordem from public.pre_cadastros where id = p_id);
$$;

-- Vagas ocupadas: pré-cadastros válidos + embaixadores que não vieram de pré-cadastro (ex.: criados por comando SQL).
create or replace function interno.vagas_embaixador_ocupadas() returns integer
language sql stable security definer set search_path = '' as $$
  select ((select count(*) from interno.pre_cadastros_validos())
        + (select count(*) from public.embaixadores e
            where e.liberada_em is null and not exists (select 1 from public.pre_cadastros pc where pc.membro_id = e.membro_id)))::integer;
$$;

-- ===================================================================== contador e status público (visitante)

-- Substitui a da fase 1: conta os PRÉ-CADASTROS válidos (não só os cadastros concluídos). Devolve só dois números.
create or replace function public.contador_embaixadores() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'preenchidas', least(c.vagas_total, interno.vagas_embaixador_ocupadas()),
    'total',       c.vagas_total)
  from public.config_embaixadores c;
$$;

-- LP: o formulário está aberto? Quantas vagas restam? Nada mais.
create or replace function public.lp_status() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'aberto',           now() <= c.cadastro_fim and (c.cadastro_inicio is null or now() >= c.cadastro_inicio),
    'fecha_em',         c.cadastro_fim,
    'vagas_total',      c.vagas_total,
    'vagas_restantes',  greatest(0, c.vagas_total - interno.vagas_embaixador_ocupadas()))
  from public.config_embaixadores c;
$$;

-- ===================================================================== pré-cadastro (visitante: só INSERE)
-- Camadas contra abuso: janela de datas, campo isca (honeypot), tempo mínimo de preenchimento, limite por IP (só hash),
-- limite geral diário e resposta IDÊNTICA para e-mail repetido (a lista não revela quem já está nela).
-- Nenhuma barreira barra 100% um robô determinado; um CAPTCHA (Turnstile) exigiria uma Edge Function.
create or replace function public.pre_cadastrar(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  k text; cfg public.config_embaixadores; ca public.config_acesso;
  v_nome text; v_email text; v_wpp text; v_nasc date; v_idade integer; v_menor boolean; v_resp text; v_plano text;
  v_ms numeric; v_ip text; v_hash text; v_headers jsonb; v_versao text;
  v_ok jsonb := jsonb_build_object('ok', true, 'mensagem', 'Pré-cadastro recebido! Entraremos em contato por e-mail e WhatsApp.');
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Dados inválidos.' using errcode = 'ZW001';
  end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('nome', 'email', 'whatsapp', 'data_nascimento', 'responsavel_email', 'responsavel_ciente', 'plano_interesse',
                 'aceite_privacidade', 'aceite_contato', 'website', 'tempo_preenchimento_ms') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW001';
    end if;
  end loop;

  select * into cfg from public.config_embaixadores;
  select * into ca from public.config_acesso;
  if now() > cfg.cadastro_fim or (cfg.cadastro_inicio is not null and now() < cfg.cadastro_inicio) then
    raise exception 'As inscrições do pré-cadastro estão encerradas.' using errcode = 'ZW409';
  end if;

  -- robôs: campo isca preenchido ou formulário enviado rápido demais → "sucesso" falso, nada é gravado
  if btrim(coalesce(p_dados ->> 'website', '')) <> '' then return v_ok; end if;
  begin v_ms := (p_dados ->> 'tempo_preenchimento_ms')::numeric; exception when others then v_ms := 0; end;
  if coalesce(v_ms, 0) < ca.tempo_minimo_segundos * 1000 then return v_ok; end if;

  -- validações (mensagens claras em português)
  v_nome := btrim(coalesce(p_dados ->> 'nome', ''));
  if char_length(v_nome) not between 2 and 60 then raise exception 'Informe seu nome (de 2 a 60 caracteres).' using errcode = 'ZW001'; end if;
  v_email := lower(btrim(coalesce(p_dados ->> 'email', '')));
  if char_length(v_email) > 254 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Informe um e-mail válido.' using errcode = 'ZW001';
  end if;
  v_wpp := regexp_replace(coalesce(p_dados ->> 'whatsapp', ''), '[^0-9]', '', 'g');
  if v_wpp !~ '^[0-9]{10,13}$' then raise exception 'Informe um WhatsApp válido, com DDD.' using errcode = 'ZW001'; end if;
  begin v_nasc := (p_dados ->> 'data_nascimento')::date; exception when others then v_nasc := null; end;
  if v_nasc is null or v_nasc > current_date then raise exception 'Informe uma data de nascimento válida.' using errcode = 'ZW001'; end if;
  v_idade := extract(year from age(current_date, v_nasc))::integer;
  if v_idade > 120 then raise exception 'Informe uma data de nascimento válida.' using errcode = 'ZW001'; end if;
  if v_idade < interno.idade_minima() then
    raise exception 'A idade mínima para participar é % anos.', interno.idade_minima() using errcode = 'ZW001';
  end if;
  v_menor := v_idade < 18;
  if v_menor then
    v_resp := lower(btrim(coalesce(p_dados ->> 'responsavel_email', '')));
    if v_resp !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
      raise exception 'Para menores de 18 anos, informe o e-mail de um responsável.' using errcode = 'ZW001';
    end if;
    if v_resp = v_email then raise exception 'O e-mail do responsável precisa ser diferente do seu.' using errcode = 'ZW001'; end if;
    if coalesce(p_dados ->> 'responsavel_ciente', '') not in ('true', 't', '1') then
      raise exception 'É preciso confirmar que o responsável está ciente da sua participação.' using errcode = 'ZW001';
    end if;
  end if;
  v_plano := coalesce(p_dados ->> 'plano_interesse', '');
  if not exists (select 1 from public.planos where slug = v_plano) then raise exception 'Escolha o plano de interesse.' using errcode = 'ZW001'; end if;
  if coalesce(p_dados ->> 'aceite_privacidade', '') not in ('true', 't', '1') then
    raise exception 'Para continuar, aceite a política de privacidade.' using errcode = 'ZW001';
  end if;
  if coalesce(p_dados ->> 'aceite_contato', '') not in ('true', 't', '1') then
    raise exception 'Para continuar, autorize o contato por WhatsApp e e-mail.' using errcode = 'ZW001';
  end if;

  -- limites (IP só como hash; o cabeçalho vem do gateway do Supabase)
  begin v_headers := nullif(current_setting('request.headers', true), '')::jsonb; exception when others then v_headers := null; end;
  v_ip := btrim(coalesce(v_headers ->> 'cf-connecting-ip', split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1), ''));
  if v_ip <> '' then
    v_hash := encode(sha256(convert_to((select valor from interno.segredos where chave = 'sal_ip') || v_ip, 'UTF8')), 'hex');
    if (select count(*) from public.pre_cadastro_tentativas where ip_hash = v_hash and criado_em > now() - interval '1 day') >= ca.limite_pre_cadastro_ip_dia then
      raise exception 'Muitas tentativas deste dispositivo. Tente novamente amanhã.' using errcode = 'ZW409';
    end if;
  end if;
  if (select count(*) from public.pre_cadastro_tentativas where criado_em > now() - interval '1 day') >= ca.limite_pre_cadastro_dia then
    raise exception 'Estamos recebendo muitas inscrições agora. Tente novamente em algumas horas.' using errcode = 'ZW409';
  end if;
  insert into public.pre_cadastro_tentativas (ip_hash) values (v_hash);

  -- e-mail repetido (pré-cadastro ou membro): resposta idêntica, nada é gravado, nada é revelado
  if exists (select 1 from public.pre_cadastros where email = v_email and status <> 'descartado')
     or exists (select 1 from public.membros_privado where email = v_email) then
    return v_ok;
  end if;

  v_versao := (select valor #>> '{}' from public.config_plataforma where chave = 'versao_politica_privacidade');
  begin
    insert into public.pre_cadastros (nome, email, whatsapp, data_nascimento, responsavel_email, responsavel_ciente_em, plano_interesse,
                                      aceite_privacidade_em, aceite_contato_em, versao_privacidade, ip_hash)
    values (v_nome, v_email, v_wpp, v_nasc, case when v_menor then v_resp end, case when v_menor then now() end, v_plano,
            now(), now(), v_versao, v_hash);
  exception when unique_violation then
    return v_ok;
  end;
  return v_ok;
end $$;

-- ===================================================================== cadastro (trigger em auth.users) — recriado
-- Novidades: convite individual preso ao e-mail; o acesso nasce junto com a conta (plano/status/teste vindos do convite);
-- cadastro por convite geral nasce INATIVO (aguarda ativação); a vaga de embaixador segue a ORDEM DO PRÉ-CADASTRO.
create or replace function interno.ao_criar_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  m       jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_nome  text := btrim(coalesce(m ->> 'nome', ''));
  v_email text := lower(btrim(coalesce(new.email, '')));
  v_resp  text := nullif(lower(btrim(coalesce(m ->> 'responsavel_email', ''))), '');
  v_nasc  date;
  v_val   jsonb;
  v_menor boolean;
  v_cod   text;
  v_cfg   public.config_embaixadores;
  v_vaga  integer;
  v_versao text;
  c       public.convites;
  pc      public.pre_cadastros;
begin
  begin
    v_nasc := nullif(m ->> 'data_nascimento', '')::date;
  exception when others then
    raise exception 'Informe uma data de nascimento válida.' using errcode = 'ZW001';
  end;
  if char_length(v_nome) not between 2 and 60 then
    raise exception 'Informe seu nome (de 2 a 60 caracteres).' using errcode = 'ZW001';
  end if;
  if v_email = '' then
    raise exception 'Informe um e-mail.' using errcode = 'ZW001';
  end if;

  v_val := interno.validar_dados_cadastro(
    m ->> 'codigo_convite', v_nasc, v_resp, coalesce(m ->> 'responsavel_ciente', '') in ('true', 't', '1'),
    m ->> 'codigo_indicacao', true);
  v_menor := (v_val ->> 'menor')::boolean;
  if v_menor and v_resp = v_email then
    raise exception 'O e-mail do responsável precisa ser diferente do seu.' using errcode = 'ZW001';
  end if;
  select * into c from public.convites where id = (v_val ->> 'convite_id')::uuid;
  if c.email_restrito is not null and c.email_restrito <> v_email then
    raise exception 'Este convite é pessoal e foi emitido para outro e-mail.' using errcode = 'ZW001';
  end if;
  v_versao := (select valor #>> '{}' from public.config_plataforma where chave = 'versao_aceite_responsavel');

  insert into public.membros (id, nome) values (new.id, v_nome);

  loop
    v_cod := interno.gerar_codigo();
    exit when not exists (select 1 from public.membros_privado where codigo_indicacao = v_cod);
  end loop;
  insert into public.membros_privado (membro_id, email, data_nascimento, responsavel_email, responsavel_ciente_em,
                                      responsavel_aceite_versao, codigo_indicacao, convidado_por)
  values (new.id, v_email, v_nasc,
          case when v_menor then v_resp end,
          case when v_menor then now() end,
          case when v_menor then v_versao end,
          v_cod, (v_val ->> 'convidado_por')::uuid);

  update public.convites set usos = usos + 1 where id = c.id;
  insert into public.convite_usos (convite_id, membro_id) values (c.id, new.id);

  -- Acesso: convite individual (pré-cadastro) já nasce ativo no plano escolhido; convite geral nasce inativo.
  if c.pre_cadastro_id is not null then
    insert into public.acessos (membro_id, plano, status, teste_completo_ate, origem, assinatura_status)
    values (new.id, coalesce(c.plano, 'basico'), 'ativo', c.teste_completo_ate, 'pre_cadastro',
            case when c.teste_completo_ate is not null then 'teste' else 'nenhuma' end);
  else
    insert into public.acessos (membro_id, plano, status, origem) values (new.id, 'basico', 'inativo', 'convite_geral');
  end if;

  -- Vaga de embaixador: só quem veio de um pré-cadastro feito dentro da janela e está entre os primeiros (pela ordem do pré-cadastro).
  if c.pre_cadastro_id is not null then
    perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
    select * into pc from public.pre_cadastros where id = c.pre_cadastro_id for update;
    select * into v_cfg from public.config_embaixadores;
    if interno.pre_cadastro_na_janela(pc.criado_em) and interno.posicao_pre_cadastro(pc.id) <= v_cfg.vagas_total then
      select g.n into v_vaga
      from generate_series(1, v_cfg.vagas_total) as g(n)
      where not exists (select 1 from public.embaixadores e where e.numero_vaga = g.n and e.liberada_em is null)
      order by g.n limit 1;
      if v_vaga is not null then
        insert into public.embaixadores (membro_id, numero_vaga) values (new.id, v_vaga);
      end if;
    end if;
    -- só DEPOIS de decidir a vaga (a posição na fila é calculada enquanto o pré-cadastro ainda está "convidado")
    update public.pre_cadastros set status = 'concluido', membro_id = new.id where id = pc.id;
  end if;
  return new;
end $$;

-- Se um cadastro não confirmado for removido (liberar_cadastros_pendentes), o pré-cadastro volta a "convidado".
create or replace function interno.ao_remover_membro() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.pre_cadastros set status = 'convidado', membro_id = null where membro_id = old.id and status = 'concluido';
  return old;
end $$;
revoke execute on function interno.ao_remover_membro() from public, anon, authenticated;

drop trigger if exists zw_pre_cadastro_reverter on public.membros;
create trigger zw_pre_cadastro_reverter before delete on public.membros
  for each row execute function interno.ao_remover_membro();

-- ===================================================================== gestão do pré-cadastro

create or replace function interno.listar_pre_cadastros_core(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_total integer;
begin
  if p_status is not null and p_status not in ('novo', 'convidado', 'concluido', 'descartado') then
    raise exception 'Situação inválida.' using errcode = 'ZW001';
  end if;
  select vagas_total into v_total from public.config_embaixadores;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'ordem', p.ordem, 'nome', p.nome, 'email', p.email, 'whatsapp', p.whatsapp,
      'data_nascimento', p.data_nascimento, 'responsavel_email', p.responsavel_email,
      'plano_interesse', p.plano_interesse, 'status', p.status, 'motivo_descarte', p.motivo_descarte,
      'plano_ativado', p.plano_ativado, 'oferta_lancamento', p.oferta_lancamento, 'criado_em', p.criado_em,
      'posicao_embaixador', case when p.status = 'descartado' or not interno.pre_cadastro_na_janela(p.criado_em) then null
                                 else interno.posicao_pre_cadastro(p.id) end,
      'elegivel_embaixador', p.status <> 'descartado' and interno.pre_cadastro_na_janela(p.criado_em)
                             and interno.posicao_pre_cadastro(p.id) <= v_total,
      'convite_codigo', case when p.status = 'convidado' then c.codigo end,
      'convite_expira_em', case when p.status = 'convidado' then c.expira_em end
    ) order by p.ordem)
    from public.pre_cadastros p left join public.convites c on c.id = p.convite_id
    where p_status is null or p.status = p_status), '[]'::jsonb);
end $$;

create or replace function public.listar_pre_cadastros(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.listar_pre_cadastros_core(p_status);
end $$;

-- Ativar = escolher o plano e gerar o convite INDIVIDUAL (uso único, preso ao e-mail da pessoa).
-- Para as vagas de embaixador não se pula ninguém: ative na ordem ou descarte (com motivo) quem está antes.
create or replace function interno.ativar_pre_cadastro_core(p_id uuid, p_plano text, p_oferta boolean, p_validade_dias integer, p_ator uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare pc public.pre_cadastros; cfg public.config_embaixadores; ca public.config_acesso; v_cod text; v_conv uuid; v_dias integer;
        v_teste timestamptz; v_expira timestamptz; v_elegivel boolean;
begin
  if p_plano is null or p_plano not in ('basico', 'completo') then
    raise exception 'Escolha o plano: básico ou completo.' using errcode = 'ZW001';
  end if;
  v_dias := interno.ler_inteiro(coalesce(p_validade_dias, 30)::text, 'Validade do convite (dias)', 1, 365);
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  select * into pc from public.pre_cadastros where id = p_id for update;
  if pc.id is null then raise exception 'Pré-cadastro não encontrado.' using errcode = 'ZW404'; end if;
  if pc.status = 'descartado' or pc.anonimizado_em is not null then raise exception 'Este pré-cadastro foi descartado.' using errcode = 'ZW409'; end if;
  if pc.status = 'concluido' then raise exception 'Esta pessoa já concluiu o cadastro.' using errcode = 'ZW409'; end if;
  select * into cfg from public.config_embaixadores;
  select * into ca from public.config_acesso;

  v_elegivel := interno.pre_cadastro_na_janela(pc.criado_em) and interno.posicao_pre_cadastro(pc.id) <= cfg.vagas_total;
  if pc.status = 'novo' and v_elegivel and exists (
       select 1 from interno.pre_cadastros_validos() x where x.status = 'novo' and x.ordem < pc.ordem) then
    raise exception 'Há pré-cadastros anteriores ainda não ativados. Para respeitar a ordem das % vagas de embaixador, ative-os antes ou descarte-os (com motivo).', cfg.vagas_total
      using errcode = 'ZW409';
  end if;

  if pc.convite_id is not null then update public.convites set ativo = false where id = pc.convite_id; end if;   -- reemissão
  v_teste := case when p_oferta then ca.teste_padrao_ate end;
  v_expira := now() + make_interval(days => v_dias);
  loop
    v_cod := interno.gerar_codigo();
    exit when not exists (select 1 from public.convites where codigo = v_cod);
  end loop;
  insert into public.convites (codigo, descricao, limite_usos, expira_em, criado_por, email_restrito, plano, teste_completo_ate, pre_cadastro_id)
  values (v_cod, 'Pré-cadastro #' || pc.ordem, 1, v_expira, p_ator, pc.email, p_plano, v_teste, pc.id)
  returning id into v_conv;
  update public.pre_cadastros set status = 'convidado', convite_id = v_conv, plano_ativado = p_plano, oferta_lancamento = coalesce(p_oferta, false),
         ativado_por = p_ator, ativado_em = now()
   where id = pc.id;
  perform interno.auditar('ativar_pre_cadastro', 'pre_cadastro', pc.id::text,
    jsonb_build_object('ordem', pc.ordem, 'plano', p_plano, 'oferta', coalesce(p_oferta, false), 'vaga_embaixador_prevista', v_elegivel));
  return jsonb_build_object('codigo', v_cod, 'nome', pc.nome, 'email', pc.email, 'whatsapp', pc.whatsapp, 'plano', p_plano,
    'teste_completo_ate', v_teste, 'expira_em', v_expira, 'vaga_embaixador_prevista', v_elegivel);
end $$;

create or replace function public.ativar_pre_cadastro(p_id uuid, p_plano text, p_oferta_lancamento boolean default true, p_validade_dias integer default 30)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.ativar_pre_cadastro_core(p_id, p_plano, p_oferta_lancamento, p_validade_dias, v);
end $$;

create or replace function interno.descartar_pre_cadastro_core(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare pc public.pre_cadastros; t text := btrim(coalesce(p_motivo, ''));
begin
  if char_length(t) not between 3 and 200 then raise exception 'Informe o motivo do descarte (de 3 a 200 caracteres).' using errcode = 'ZW001'; end if;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  select * into pc from public.pre_cadastros where id = p_id for update;
  if pc.id is null then raise exception 'Pré-cadastro não encontrado.' using errcode = 'ZW404'; end if;
  if pc.status = 'concluido' then raise exception 'Esta pessoa já concluiu o cadastro e não pode ser descartada.' using errcode = 'ZW409'; end if;
  if pc.status = 'descartado' then return; end if;
  update public.pre_cadastros set status = 'descartado', motivo_descarte = t where id = p_id;
  if pc.convite_id is not null then update public.convites set ativo = false where id = pc.convite_id; end if;
  perform interno.auditar('descartar_pre_cadastro', 'pre_cadastro', p_id::text, jsonb_build_object('ordem', pc.ordem, 'motivo', t));
end $$;

create or replace function public.descartar_pre_cadastro(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  perform interno.descartar_pre_cadastro_core(p_id, p_motivo);
end $$;

-- Apaga os dados pessoais do pré-cadastro (pedido da pessoa ou fim do prazo de retenção). A linha fica, anonimizada.
create or replace function interno.anonimizar_pre_cadastro_core(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare pc public.pre_cadastros;
begin
  select * into pc from public.pre_cadastros where id = p_id for update;
  if pc.id is null then raise exception 'Pré-cadastro não encontrado.' using errcode = 'ZW404'; end if;
  if pc.convite_id is not null and pc.status <> 'concluido' then update public.convites set ativo = false where id = pc.convite_id; end if;
  update public.pre_cadastros set nome = null, email = null, whatsapp = null, data_nascimento = null, responsavel_email = null,
         responsavel_ciente_em = null, aceite_privacidade_em = null, aceite_contato_em = null, ip_hash = null,
         anonimizado_em = now(),
         status = case when status in ('novo', 'convidado') then 'descartado' else status end,
         motivo_descarte = case when status in ('novo', 'convidado') then 'Dados removidos (pedido da pessoa ou prazo de retenção)' else motivo_descarte end
   where id = p_id;
end $$;

create or replace function public.anonimizar_pre_cadastro(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  perform interno.anonimizar_pre_cadastro_core(p_id);
  perform interno.auditar('anonimizar_pre_cadastro', 'pre_cadastro', p_id::text);
end $$;

-- Rotina de retenção: anonimiza quem não converteu depois do prazo (contado do fim do pré-cadastro) e limpa tentativas antigas.
create or replace function public.limpar_pre_cadastros() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); r record; n integer := 0; t integer; ca public.config_acesso; cfg public.config_embaixadores;
begin
  select * into ca from public.config_acesso;
  select * into cfg from public.config_embaixadores;
  for r in select id from public.pre_cadastros
            where anonimizado_em is null and status in ('novo', 'convidado', 'descartado')
              and greatest(criado_em, cfg.cadastro_fim) + make_interval(days => ca.retencao_pre_cadastro_dias) < now()
  loop
    perform interno.anonimizar_pre_cadastro_core(r.id);
    n := n + 1;
  end loop;
  delete from public.pre_cadastro_tentativas where criado_em < now() - interval '3 days';
  get diagnostics t = row_count;
  perform interno.auditar('limpar_pre_cadastros', 'sistema', null, jsonb_build_object('anonimizados', n, 'tentativas_removidas', t));
  return jsonb_build_object('anonimizados', n, 'tentativas_removidas', t);
end $$;

-- Comandos para o SQL Editor enquanto o login de gestor não existe no app (sem permissão para o navegador):
--   select interno.admin_listar_pre_cadastros('novo');
--   select interno.admin_ativar_pre_cadastro('<id>', 'completo', true);
create or replace function interno.admin_listar_pre_cadastros(p_status text default null) returns jsonb
language sql stable security definer set search_path = '' as $$ select interno.listar_pre_cadastros_core(p_status); $$;
create or replace function interno.admin_ativar_pre_cadastro(p_id uuid, p_plano text, p_oferta boolean default true, p_dias integer default 30) returns jsonb
language sql security definer set search_path = '' as $$ select interno.ativar_pre_cadastro_core(p_id, p_plano, p_oferta, p_dias, null); $$;
create or replace function interno.admin_descartar_pre_cadastro(p_id uuid, p_motivo text) returns void
language sql security definer set search_path = '' as $$ select interno.descartar_pre_cadastro_core(p_id, p_motivo); $$;

-- ===================================================================== permissões de execução
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno') and p.prokind = 'f'
      and p.proname in ('pre_cadastro_na_janela','pre_cadastros_validos','posicao_pre_cadastro','vagas_embaixador_ocupadas',
        'contador_embaixadores','lp_status','pre_cadastrar','ao_criar_usuario','ao_remover_membro',
        'listar_pre_cadastros_core','listar_pre_cadastros','ativar_pre_cadastro_core','ativar_pre_cadastro',
        'descartar_pre_cadastro_core','descartar_pre_cadastro','anonimizar_pre_cadastro_core','anonimizar_pre_cadastro',
        'limpar_pre_cadastros','admin_listar_pre_cadastros','admin_ativar_pre_cadastro','admin_descartar_pre_cadastro')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

-- Visitante (sem login): números da landing e o formulário de pré-cadastro.
grant execute on function public.contador_embaixadores() to anon, authenticated;
grant execute on function public.lp_status() to anon, authenticated;
grant execute on function public.pre_cadastrar(jsonb) to anon, authenticated;
-- Gestores (cada função confere internamente quem chamou).
grant execute on function public.listar_pre_cadastros(text) to authenticated;
grant execute on function public.ativar_pre_cadastro(uuid, text, boolean, integer) to authenticated;
grant execute on function public.descartar_pre_cadastro(uuid, text) to authenticated;
grant execute on function public.anonimizar_pre_cadastro(uuid) to authenticated;
grant execute on function public.limpar_pre_cadastros() to authenticated;

commit;
