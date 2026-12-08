-- =====================================================================================
-- 0102_base_funcoes.sql  ·  FASE 1 (base): funções, triggers e permissões de execução
-- Aplique DEPOIS do 0101_base_estrutura.sql. Pode ser reaplicado ("create or replace").
--
-- Códigos de erro (SQLSTATE) usados nas mensagens em português que o front exibe:
--   ZW001 = dado inválido   ZW403 = sem permissão   ZW404 = não encontrado   ZW409 = conflito
-- =====================================================================================

begin;

-- ===================================================================== apoio (schema interno)

-- Código legível e imprevisível (48 bits) no formato AB12-CD34-EF56.
create or replace function interno.gerar_codigo() returns text
language sql volatile set search_path = '' as $$
  select upper(substr(h, 1, 4) || '-' || substr(h, 5, 4) || '-' || substr(h, 9, 4))
  from (select replace(gen_random_uuid()::text, '-', '') as h) x;
$$;

-- Quem está logado e ativo. Barra visitantes e contas excluídas/inativas.
create or replace function interno.membro_atual() returns uuid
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

create or replace function interno.exigir_gestor() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
begin
  if not interno.eh_gestor() then
    raise exception 'Apenas gestores podem fazer isso.' using errcode = 'ZW403';
  end if;
  return v;
end $$;

-- Registra uma ação de gestão. O ator é quem chamou (null quando é um comando SQL direto).
create or replace function interno.auditar(p_acao text, p_alvo_tipo text default null, p_alvo_id text default null, p_detalhes jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.auditoria_gestao (ator, acao, alvo_tipo, alvo_id, detalhes)
  values (auth.uid(), p_acao, p_alvo_tipo, p_alvo_id, coalesce(p_detalhes, '{}'::jsonb));
end $$;

create or replace function interno.idade_minima() returns integer
language sql stable security definer set search_path = '' as $$
  select coalesce((select (valor #>> '{}')::integer from public.config_plataforma where chave = 'idade_minima'), 14);
$$;

-- ===================================================================== validação do cadastro
-- Usada pelo cadastro de verdade (trigger, com p_travar = true) e pela pré-validação com mensagens amigáveis.
create or replace function interno.validar_dados_cadastro(
  p_codigo text, p_nascimento date, p_responsavel_email text, p_responsavel_ciente boolean,
  p_codigo_indicacao text, p_travar boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_cod   text := upper(btrim(coalesce(p_codigo, '')));
  v_conv  public.convites;
  v_idade integer;
  v_menor boolean;
  v_resp  text := lower(btrim(coalesce(p_responsavel_email, '')));
  v_ind   text := upper(btrim(coalesce(p_codigo_indicacao, '')));
  v_por   uuid;
begin
  if v_cod = '' then
    raise exception 'Informe o código de convite.' using errcode = 'ZW001';
  end if;
  if p_travar then
    select * into v_conv from public.convites where codigo = v_cod for update;
  else
    select * into v_conv from public.convites where codigo = v_cod;
  end if;
  if v_conv.id is null or not v_conv.ativo then
    raise exception 'Código de convite inválido.' using errcode = 'ZW001';
  end if;
  if v_conv.expira_em is not null and v_conv.expira_em <= now() then
    raise exception 'Este código de convite expirou.' using errcode = 'ZW001';
  end if;
  if v_conv.usos >= v_conv.limite_usos then
    raise exception 'Este código de convite já foi usado o máximo de vezes.' using errcode = 'ZW001';
  end if;

  if p_nascimento is null or p_nascimento > current_date then
    raise exception 'Informe uma data de nascimento válida.' using errcode = 'ZW001';
  end if;
  v_idade := extract(year from age(current_date, p_nascimento))::integer;
  if v_idade > 120 then
    raise exception 'Informe uma data de nascimento válida.' using errcode = 'ZW001';
  end if;
  if v_idade < interno.idade_minima() then
    raise exception 'A idade mínima para participar é % anos.', interno.idade_minima() using errcode = 'ZW001';
  end if;
  v_menor := v_idade < 18;
  if v_menor then
    if v_resp !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
      raise exception 'Para menores de 18 anos, informe o e-mail de um responsável.' using errcode = 'ZW001';
    end if;
    if coalesce(p_responsavel_ciente, false) is not true then
      raise exception 'É preciso confirmar que o responsável está ciente da sua participação.' using errcode = 'ZW001';
    end if;
  end if;

  if v_ind <> '' then
    select mp.membro_id into v_por
    from public.membros_privado mp join public.membros m on m.id = mp.membro_id
    where mp.codigo_indicacao = v_ind and m.ativo;
    if v_por is null then
      raise exception 'Código de indicação inválido. Confira com quem te convidou ou deixe o campo em branco.' using errcode = 'ZW001';
    end if;
  end if;

  return jsonb_build_object('convite_id', v_conv.id, 'menor', v_menor, 'convidado_por', v_por);
end $$;

-- Pré-validação para o formulário de cadastro (visitante sem login). Não cria nada.
create or replace function public.validar_cadastro(
  p_codigo_convite text, p_data_nascimento date, p_responsavel_email text default null,
  p_responsavel_ciente boolean default false, p_codigo_indicacao text default null)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform interno.validar_dados_cadastro(p_codigo_convite, p_data_nascimento, p_responsavel_email, p_responsavel_ciente, p_codigo_indicacao, false);
  return true;
end $$;

-- ===================================================================== cadastro: trigger em auth.users
-- Roda dentro da transação do cadastro. Se algo falhar, o cadastro inteiro é desfeito (não existe conta sem convite).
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

  update public.convites set usos = usos + 1 where id = (v_val ->> 'convite_id')::uuid;
  insert into public.convite_usos (convite_id, membro_id) values ((v_val ->> 'convite_id')::uuid, new.id);

  -- Vaga de embaixador: por ordem de cadastro, só durante a fase e enquanto houver vaga.
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  select * into v_cfg from public.config_embaixadores;
  if v_cfg.cadastro_inicio is not null and now() >= v_cfg.cadastro_inicio and now() <= v_cfg.cadastro_fim then
    select g.n into v_vaga
    from generate_series(1, v_cfg.vagas_total) as g(n)
    where not exists (select 1 from public.embaixadores e where e.numero_vaga = g.n and e.liberada_em is null)
    order by g.n limit 1;
    if v_vaga is not null then
      insert into public.embaixadores (membro_id, numero_vaga) values (new.id, v_vaga);
    end if;
  end if;
  return new;
end $$;

drop trigger if exists zw_ao_criar_usuario on auth.users;
create trigger zw_ao_criar_usuario after insert on auth.users
  for each row execute function interno.ao_criar_usuario();

-- Mantém o e-mail privado em dia quando a pessoa troca o e-mail (o Auth só altera depois da confirmação).
create or replace function interno.ao_mudar_email() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.email is not null and new.email is distinct from old.email then
    update public.membros_privado set email = lower(btrim(new.email)) where membro_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists zw_ao_mudar_email on auth.users;
create trigger zw_ao_mudar_email after update of email on auth.users
  for each row execute function interno.ao_mudar_email();

-- ===================================================================== funções chamadas pelo front

-- Contador público da landing: SÓ o número de vagas preenchidas e o total.
create or replace function public.contador_embaixadores() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'preenchidas', (select count(*) from public.embaixadores where liberada_em is null),
    'total',       (select vagas_total from public.config_embaixadores));
$$;

-- Edição do PRÓPRIO perfil. Só aceita as chaves listadas; qualquer outra (papel, ativo...) é recusada.
create or replace function public.atualizar_meu_perfil(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v      uuid := interno.membro_atual();
  k      text;
  r      public.membros;
  t      text;
  v_arr  text[];
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Dados inválidos.' using errcode = 'ZW001';
  end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('nome', 'estuda_ou_faz', 'construindo_agora', 'interesses', 'link_social', 'foto_path') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;

  select * into r from public.membros where id = v for update;

  if p_dados ? 'nome' then
    t := btrim(coalesce(p_dados ->> 'nome', ''));
    if char_length(t) not between 2 and 60 then raise exception 'Nome: use de 2 a 60 caracteres.' using errcode = 'ZW001'; end if;
    r.nome := t;
  end if;
  if p_dados ? 'estuda_ou_faz' then
    t := btrim(coalesce(p_dados ->> 'estuda_ou_faz', ''));
    if char_length(t) > 80 then raise exception 'O que você estuda ou faz: no máximo 80 caracteres.' using errcode = 'ZW001'; end if;
    r.estuda_ou_faz := t;
  end if;
  if p_dados ? 'construindo_agora' then
    t := btrim(coalesce(p_dados ->> 'construindo_agora', ''));
    if char_length(t) > 200 then raise exception 'O que você está construindo agora: no máximo 200 caracteres.' using errcode = 'ZW001'; end if;
    r.construindo_agora := t;
  end if;
  if p_dados ? 'interesses' then
    if jsonb_typeof(p_dados -> 'interesses') <> 'array' then raise exception 'Interesses inválidos.' using errcode = 'ZW001'; end if;
    select coalesce(array_agg(x order by o), '{}') into v_arr
    from (select btrim(e) as x, min(o) as o from jsonb_array_elements_text(p_dados -> 'interesses') with ordinality as a(e, o)
          where btrim(e) <> '' group by btrim(e)) s;
    if cardinality(v_arr) > 8 then raise exception 'Interesses: no máximo 8.' using errcode = 'ZW001'; end if;
    if exists (select 1 from unnest(v_arr) i where char_length(i) > 30) then raise exception 'Cada interesse pode ter até 30 caracteres.' using errcode = 'ZW001'; end if;
    r.interesses := v_arr;
  end if;
  if p_dados ? 'link_social' then
    t := btrim(coalesce(p_dados ->> 'link_social', ''));
    if t = '' then
      r.link_social := null;
    else
      if t !~* '^[a-z][a-z0-9+.-]*:' then t := 'https://' || t; end if;
      if t !~* '^https?://[^[:space:]]+$' then raise exception 'Link de Instagram ou LinkedIn: use um endereço que comece com http ou https.' using errcode = 'ZW001'; end if;
      if char_length(t) > 300 then raise exception 'Link muito longo.' using errcode = 'ZW001'; end if;
      r.link_social := t;
    end if;
  end if;
  if p_dados ? 'foto_path' then
    t := nullif(btrim(coalesce(p_dados ->> 'foto_path', '')), '');
    if t is not null and (left(t, char_length(v::text) + 1) <> v::text || '/' or char_length(t) > 200) then
      raise exception 'A foto precisa ser enviada para a sua própria pasta.' using errcode = 'ZW403';
    end if;
    r.foto_path := t;
  end if;

  update public.membros set nome = r.nome, estuda_ou_faz = r.estuda_ou_faz, construindo_agora = r.construindo_agora,
         interesses = r.interesses, link_social = r.link_social, foto_path = r.foto_path
  where id = v;
  return to_jsonb(r) - 'papel' - 'ativo' - 'anonimizado_em';
end $$;

-- LGPD: anonimiza o perfil, apaga os dados privados e o login, e MANTÉM os lançamentos (ranking e histórico).
-- A vaga de embaixador NÃO é liberada automaticamente (só um gestor, por liberar_vaga_embaixador).
-- Nas próximas fases esta função é recriada para também apagar comentários, textos de feedback etc.
create or replace function public.excluir_minha_conta() returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.membro_atual();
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

-- ---------------------------------------------------------------- convites (gestores)
create or replace function public.criar_convite(p_limite_usos integer, p_descricao text default '', p_expira_em timestamptz default null)
returns text language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); v_cod text;
begin
  if p_limite_usos is null or p_limite_usos not between 1 and 1000 then
    raise exception 'O limite de usos deve estar entre 1 e 1000.' using errcode = 'ZW001';
  end if;
  if p_expira_em is not null and p_expira_em <= now() then
    raise exception 'A validade precisa ser uma data futura.' using errcode = 'ZW001';
  end if;
  if char_length(coalesce(p_descricao, '')) > 100 then
    raise exception 'Descrição: no máximo 100 caracteres.' using errcode = 'ZW001';
  end if;
  loop
    v_cod := interno.gerar_codigo();
    exit when not exists (select 1 from public.convites where codigo = v_cod);
  end loop;
  insert into public.convites (codigo, descricao, limite_usos, expira_em, criado_por)
  values (v_cod, btrim(coalesce(p_descricao, '')), p_limite_usos, p_expira_em, v);
  perform interno.auditar('criar_convite', 'convite', v_cod, jsonb_build_object('limite_usos', p_limite_usos));
  return v_cod;
end $$;

create or replace function public.definir_convite_ativo(p_convite_id uuid, p_ativo boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  update public.convites set ativo = coalesce(p_ativo, false) where id = p_convite_id;
  if not found then raise exception 'Convite não encontrado.' using errcode = 'ZW404'; end if;
  perform interno.auditar(case when p_ativo then 'reativar_convite' else 'desativar_convite' end, 'convite', p_convite_id::text);
end $$;

-- ---------------------------------------------------------------- embaixadores (gestores)
create or replace function public.salvar_config_embaixadores(
  p_cadastro_inicio timestamptz, p_cadastro_fim timestamptz, p_vagas_total integer,
  p_prazo_checkins timestamptz, p_minimo_checkins integer)
returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); v_ativas integer;
begin
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  if p_cadastro_fim is null or p_prazo_checkins is null then
    raise exception 'Informe o fim do cadastro e o prazo dos check-ins.' using errcode = 'ZW001';
  end if;
  if p_cadastro_inicio is not null and p_cadastro_fim <= p_cadastro_inicio then
    raise exception 'O fim do cadastro precisa ser depois do início.' using errcode = 'ZW001';
  end if;
  if p_vagas_total is null or p_vagas_total not between 1 and 1000 then
    raise exception 'O total de vagas deve estar entre 1 e 1000.' using errcode = 'ZW001';
  end if;
  if p_minimo_checkins is null or p_minimo_checkins < 0 then
    raise exception 'O mínimo de check-ins não pode ser negativo.' using errcode = 'ZW001';
  end if;
  select count(*) into v_ativas from public.embaixadores where liberada_em is null;
  if p_vagas_total < v_ativas then
    raise exception 'Já existem % vagas ocupadas. Libere vagas antes de reduzir o total.', v_ativas using errcode = 'ZW409';
  end if;
  update public.config_embaixadores
     set cadastro_inicio = p_cadastro_inicio, cadastro_fim = p_cadastro_fim, vagas_total = p_vagas_total,
         prazo_checkins = p_prazo_checkins, minimo_checkins = p_minimo_checkins, atualizado_em = now()
   where id;
  perform interno.auditar('salvar_config_embaixadores', 'config', 'embaixadores',
    jsonb_build_object('cadastro_inicio', p_cadastro_inicio, 'cadastro_fim', p_cadastro_fim, 'vagas_total', p_vagas_total,
                       'prazo_checkins', p_prazo_checkins, 'minimo_checkins', p_minimo_checkins));
end $$;

-- Libera manualmente a vaga de quem se cadastrou e não participou ou excluiu a conta.
-- A vaga volta a ficar disponível enquanto a fase de cadastro estiver aberta. Fica registrada na auditoria.
create or replace function public.liberar_vaga_embaixador(p_membro_id uuid, p_motivo text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); e public.embaixadores; t text := btrim(coalesce(p_motivo, ''));
begin
  if char_length(t) < 3 then
    raise exception 'Informe o motivo da liberação.' using errcode = 'ZW001';
  end if;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  select * into e from public.embaixadores where membro_id = p_membro_id and liberada_em is null for update;
  if e.id is null then
    raise exception 'Esse membro não ocupa uma vaga de embaixador.' using errcode = 'ZW404';
  end if;
  update public.embaixadores set liberada_em = now(), liberada_por = v, motivo_liberacao = t where id = e.id;
  perform interno.auditar('liberar_vaga_embaixador', 'membro', p_membro_id::text,
    jsonb_build_object('vaga', e.numero_vaga, 'motivo', t));
  return e.numero_vaga;
end $$;

-- ---------------------------------------------------------------- "quem convidou" (exceção manual, gestores)
create or replace function public.definir_convidado_por(p_membro_id uuid, p_convidador_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  if p_membro_id is null or not exists (select 1 from public.membros where id = p_membro_id) then
    raise exception 'Membro não encontrado.' using errcode = 'ZW404';
  end if;
  if p_convidador_id is not null then
    if p_convidador_id = p_membro_id then raise exception 'A pessoa não pode ter convidado a si mesma.' using errcode = 'ZW001'; end if;
    if not exists (select 1 from public.membros where id = p_convidador_id and papel = 'membro' and ativo) then
      raise exception 'Quem convidou precisa ser um membro ativo.' using errcode = 'ZW404';
    end if;
  end if;
  update public.membros_privado set convidado_por = p_convidador_id where membro_id = p_membro_id;
  perform interno.auditar('definir_convidado_por', 'membro', p_membro_id::text, jsonb_build_object('convidador', p_convidador_id));
end $$;

-- ---------------------------------------------------------------- limpeza de cadastros não confirmados (gestores)
-- Remove contas que nunca confirmaram o e-mail, devolve o uso do convite e libera a vaga de embaixador.
create or replace function public.liberar_cadastros_pendentes(p_horas integer default 48) returns integer
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); r record; n integer := 0;
begin
  if p_horas is null or p_horas < 1 then
    raise exception 'Informe um número de horas válido.' using errcode = 'ZW001';
  end if;
  perform pg_advisory_xact_lock(hashtext('zway.embaixadores'));
  for r in
    select u.id from auth.users u join public.membros m on m.id = u.id
    where u.email_confirmed_at is null and u.created_at < now() - make_interval(hours => p_horas)
  loop
    update public.convites c set usos = greatest(c.usos - 1, 0)
      from public.convite_usos cu where cu.convite_id = c.id and cu.membro_id = r.id;
    delete from public.convite_usos where membro_id = r.id;
    delete from public.embaixadores where membro_id = r.id;
    delete from public.membros where id = r.id;           -- apaga membros_privado em cascata
    delete from auth.users where id = r.id;
    n := n + 1;
  end loop;
  perform interno.auditar('liberar_cadastros_pendentes', 'sistema', null, jsonb_build_object('horas', p_horas, 'removidos', n));
  return n;
end $$;

-- ---------------------------------------------------------------- promoção a gestor (SÓ por comando SQL)
-- Não tem permissão para o navegador. Uso (SQL Editor):  select interno.promover_a_gestor('email@dominio.com');
create or replace function interno.promover_a_gestor(p_email text) returns text
language plpgsql security definer set search_path = '' as $$
declare v uuid; e text := lower(btrim(coalesce(p_email, '')));
begin
  select membro_id into v from public.membros_privado where email = e;
  if v is null then
    raise exception 'Nenhum membro cadastrado com o e-mail %.', e using errcode = 'ZW404';
  end if;
  update public.membros set papel = 'gestor' where id = v;
  update public.embaixadores set liberada_em = now(), motivo_liberacao = 'Promovido a gestor'
   where membro_id = v and liberada_em is null;
  perform interno.auditar('promover_a_gestor', 'membro', v::text);
  return 'ok: ' || e || ' agora é gestor';
end $$;

-- ===================================================================== permissões de execução
-- Padrão do Postgres: toda função nasce executável por qualquer um (PUBLIC). Aqui fechamos tudo e abrimos só o necessário.
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno')
      and p.prokind = 'f'
      and p.proname in (
        'gerar_codigo','membro_atual','exigir_gestor','auditar','idade_minima','validar_dados_cadastro','validar_cadastro',
        'ao_criar_usuario','ao_mudar_email','contador_embaixadores','atualizar_meu_perfil','excluir_minha_conta',
        'criar_convite','definir_convite_ativo','salvar_config_embaixadores','liberar_vaga_embaixador',
        'definir_convidado_por','liberar_cadastros_pendentes','promover_a_gestor')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

-- Visitante (sem login): só pré-validar o cadastro e ver o contador da landing.
grant execute on function public.validar_cadastro(text, date, text, boolean, text) to anon, authenticated;
grant execute on function public.contador_embaixadores() to anon, authenticated;

-- Logado: cada função valida internamente quem é (membro ativo ou gestor).
grant execute on function public.atualizar_meu_perfil(jsonb) to authenticated;
grant execute on function public.excluir_minha_conta() to authenticated;
grant execute on function public.criar_convite(integer, text, timestamptz) to authenticated;
grant execute on function public.definir_convite_ativo(uuid, boolean) to authenticated;
grant execute on function public.salvar_config_embaixadores(timestamptz, timestamptz, integer, timestamptz, integer) to authenticated;
grant execute on function public.liberar_vaga_embaixador(uuid, text) to authenticated;
grant execute on function public.definir_convidado_por(uuid, uuid) to authenticated;
grant execute on function public.liberar_cadastros_pendentes(integer) to authenticated;
-- Se o "membro_atual/exigir_gestor" forem chamados por políticas/funções do próprio usuário, o definer cobre.
-- promover_a_gestor e os triggers ficam SEM permissão para anon e authenticated.

commit;
