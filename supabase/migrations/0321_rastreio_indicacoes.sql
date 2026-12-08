-- =====================================================================================================
-- 0321 · RASTREIO DE INDICAÇÕES (quem trouxe quem) e "pagante"
-- Aplique DEPOIS da 0311. Só ACRESCENTA tabelas/colunas/funções e recria `pre_cadastrar` (aceita `ref_codigo`).
--
-- Regras (aprovadas):
--  * Cada indicador tem um CÓDIGO (tabela codigos_indicacao). Todo membro ganha o dele (os que já existem migram para cá).
--    Gestores criam códigos para quem ainda não tem conta (ex.: embaixador de fora) e ligam depois, à mão ou pelo e-mail.
--  * O link `lancamento.html?ref=CODIGO` preenche "Quem te indicou?" no pré-cadastro. Código inválido, desativado ou da
--    própria pessoa é IGNORADO sem avisar (nunca bloqueia o pré-cadastro, nunca revela quais códigos existem).
--  * O pré-cadastro guarda o indicador; ao virar membro, ele herda. Só gestor muda "quem indicou" depois (com auditoria).
--  * Só conta indicação DIRETA. "Pagante" = acesso ativo + assinatura "ativa" (marcada por gestor em definir_acesso até haver
--    gateway), e NÃO é embaixador com gratuidade ativa. Teste grátis não é pagante. `acessos.pagante_desde` marca o início.
-- =====================================================================================================

begin;

-- ---------------------------------------------------------------- códigos de indicação
create table if not exists public.codigos_indicacao (
  id         uuid primary key default gen_random_uuid(),
  codigo     text not null unique check (codigo ~ '^[A-Z0-9][A-Z0-9-]{2,28}[A-Z0-9]$'),
  rotulo     text check (rotulo is null or char_length(rotulo) between 1 and 80),
  email      text check (email is null or (email = lower(email) and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')),
  membro_id  uuid references public.membros(id) on delete cascade,
  ativo      boolean not null default true,
  criado_por uuid references public.membros(id),          -- null = automático (cadastro) ou comando SQL
  criado_em  timestamptz not null default now()
);
create index if not exists codigos_indicacao_membro_ix on public.codigos_indicacao (membro_id) where membro_id is not null;
create index if not exists codigos_indicacao_email_ix  on public.codigos_indicacao (email) where email is not null;

alter table public.membros_privado add column if not exists indicado_por_codigo uuid references public.codigos_indicacao(id) on delete set null;
alter table public.pre_cadastros   add column if not exists indicado_por_codigo uuid references public.codigos_indicacao(id) on delete set null;
create index if not exists membros_privado_indicado_ix on public.membros_privado (indicado_por_codigo) where indicado_por_codigo is not null;
create index if not exists pre_cadastros_indicado_ix   on public.pre_cadastros (indicado_por_codigo) where indicado_por_codigo is not null;

alter table public.acessos add column if not exists pagante_desde timestamptz;

alter table public.codigos_indicacao enable row level security;
revoke all on public.codigos_indicacao from anon, authenticated;
grant select on public.codigos_indicacao to authenticated;
drop policy if exists codigos_indicacao_leitura on public.codigos_indicacao;
create policy codigos_indicacao_leitura on public.codigos_indicacao for select to authenticated using ((select interno.eh_gestor()));

-- Os códigos que os membros já têm passam a existir também na tabela nova (reaplicar não duplica).
insert into public.codigos_indicacao (codigo, membro_id, email)
select mp.codigo_indicacao, mp.membro_id, mp.email from public.membros_privado mp
where mp.codigo_indicacao ~ '^[A-Z0-9][A-Z0-9-]{2,28}[A-Z0-9]$'
on conflict (codigo) do nothing;

-- ---------------------------------------------------------------- travas e automatismos (valem para qualquer caminho de escrita)
-- Cadastro de membro: cria o código dele na tabela nova; liga códigos manuais criados para o mesmo e-mail;
-- e, se foi indicado por um membro (cadastro com código), registra também o código desse indicador.
create or replace function interno.ao_gravar_membro_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.convidado_por is not null and new.indicado_por_codigo is null then
      select c.id into new.indicado_por_codigo from public.codigos_indicacao c
       where c.membro_id = new.convidado_por and c.ativo order by c.criado_em, c.id limit 1;
    end if;
  end if;
  if new.indicado_por_codigo is not null and exists (
       select 1 from public.codigos_indicacao c where c.id = new.indicado_por_codigo and c.membro_id = new.membro_id) then
    raise exception 'Ninguém pode ter sido indicado pelo próprio código.' using errcode = 'ZW001';
  end if;
  return new;
end $$;
revoke execute on function interno.ao_gravar_membro_privado() from public, anon, authenticated;

drop trigger if exists zw_membro_privado_indicacao on public.membros_privado;
create trigger zw_membro_privado_indicacao before insert or update of indicado_por_codigo on public.membros_privado
  for each row execute function interno.ao_gravar_membro_privado();


-- Pré-cadastro que vira membro: o membro herda o indicador (sem nunca indicar a si mesmo).
create or replace function interno.herdar_indicacao_pre_cadastro() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.codigos_indicacao;
begin
  if new.membro_id is not null and new.indicado_por_codigo is not null and old.membro_id is distinct from new.membro_id then
    select * into c from public.codigos_indicacao where id = new.indicado_por_codigo;
    if c.id is not null and c.membro_id is distinct from new.membro_id
       and not exists (select 1 from public.membros_privado mp where mp.membro_id = new.membro_id and mp.email = c.email) then
      update public.membros_privado
         set indicado_por_codigo = coalesce(indicado_por_codigo, c.id),
             convidado_por = coalesce(convidado_por, c.membro_id)
       where membro_id = new.membro_id;
    end if;
  end if;
  return new;
end $$;
revoke execute on function interno.herdar_indicacao_pre_cadastro() from public, anon, authenticated;

drop trigger if exists zw_pre_cadastro_herda_indicacao on public.pre_cadastros;
create trigger zw_pre_cadastro_herda_indicacao after update of membro_id on public.pre_cadastros
  for each row execute function interno.herdar_indicacao_pre_cadastro();

-- pagante_desde: marca quando a assinatura passa a "ativa" (e recomeça se ela sair e voltar).
create or replace function interno.ao_gravar_acesso_pagante() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.assinatura_status = 'ativa' and (tg_op = 'INSERT' or old.assinatura_status is distinct from 'ativa') then
    new.pagante_desde := now();
  end if;
  return new;
end $$;
revoke execute on function interno.ao_gravar_acesso_pagante() from public, anon, authenticated;

drop trigger if exists zw_acesso_pagante on public.acessos;
create trigger zw_acesso_pagante before insert or update of assinatura_status on public.acessos
  for each row execute function interno.ao_gravar_acesso_pagante();

-- ---------------------------------------------------------------- pagante (calculado na hora)
create or replace function interno.eh_pagante(p_membro uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.membros m join public.acessos a on a.membro_id = m.id
    where m.id = p_membro and m.papel = 'membro' and m.ativo and m.anonimizado_em is null
      and a.status = 'ativo' and a.assinatura_status = 'ativa'
      and coalesce(interno.estado_embaixador(m.id), '') <> 'ativo');          -- embaixador com gratuidade ativa não paga
$$;

-- ---------------------------------------------------------------- pre_cadastrar (recriada: aceita ref_codigo)
create or replace FUNCTION public.pre_cadastrar(p_dados jsonb)
 returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  k text; cfg public.config_promotores; ca public.config_acesso;
  v_nome text; v_email text; v_wpp text; v_nasc date; v_idade integer; v_menor boolean; v_resp text; v_plano text;
  v_ms numeric; v_ref uuid; v_refcod text; v_ip text; v_hash text; v_headers jsonb; v_versao text;
  v_ok jsonb := jsonb_build_object('ok', true, 'mensagem', 'Pré-cadastro recebido! Entraremos em contato por e-mail e WhatsApp.');
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Dados inválidos.' using errcode = 'ZW001';
  end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('nome', 'email', 'whatsapp', 'data_nascimento', 'responsavel_email', 'responsavel_ciente', 'plano_interesse',
                 'aceite_privacidade', 'aceite_contato', 'website', 'tempo_preenchimento_ms', 'ref_codigo') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW001';
    end if;
  end loop;

  select * into cfg from public.config_promotores;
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

  -- quem indicou (link ?ref=): código inexistente, desativado ou da própria pessoa é IGNORADO em silêncio (nunca bloqueia, nunca revela)
  v_refcod := upper(btrim(coalesce(p_dados ->> 'ref_codigo', '')));
  if v_refcod <> '' then
    select c.id into v_ref from public.codigos_indicacao c
     where c.codigo = v_refcod and c.ativo
       and c.email is distinct from v_email
       and not exists (select 1 from public.membros_privado mp where mp.membro_id = c.membro_id and mp.email = v_email);
  end if;

  v_versao := (select valor #>> '{}' from public.config_plataforma where chave = 'versao_politica_privacidade');
  begin
    insert into public.pre_cadastros (nome, email, whatsapp, data_nascimento, responsavel_email, responsavel_ciente_em, plano_interesse,
                                      aceite_privacidade_em, aceite_contato_em, versao_privacidade, ip_hash, indicado_por_codigo)
    values (v_nome, v_email, v_wpp, v_nasc, case when v_menor then v_resp end, case when v_menor then now() end, v_plano,
            now(), now(), v_versao, v_hash, v_ref);
  exception when unique_violation then
    return v_ok;
  end;
  return v_ok;
end $$;

-- ---------------------------------------------------------------- ligar um código a um membro (gestores)
-- Quem já tinha sido indicado por esse código (sem membro ligado) passa a constar como convidado por esse membro.
create or replace function interno.ligar_codigo_indicacao(p_codigo uuid, p_membro uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.codigos_indicacao set membro_id = p_membro where id = p_codigo;
  update public.membros_privado set convidado_por = p_membro
   where indicado_por_codigo = p_codigo and convidado_por is null and membro_id <> p_membro;
end $$;

create or replace function interno.apos_criar_membro_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if new.codigo_indicacao ~ '^[A-Z0-9][A-Z0-9-]{2,28}[A-Z0-9]$' then
    insert into public.codigos_indicacao (codigo, membro_id, email) values (new.codigo_indicacao, new.membro_id, new.email)
    on conflict (codigo) do nothing;
  end if;
  for r in select id from public.codigos_indicacao where membro_id is null and email is not null and email = new.email loop
    perform interno.ligar_codigo_indicacao(r.id, new.membro_id);
  end loop;
  return new;
end $$;
revoke execute on function interno.apos_criar_membro_privado() from public, anon, authenticated;

drop trigger if exists zw_membro_privado_codigo on public.membros_privado;
create trigger zw_membro_privado_codigo after insert on public.membros_privado
  for each row execute function interno.apos_criar_membro_privado();

-- Conta excluída (LGPD): os dados privados somem, então o e-mail do código também some e o código é desativado.
create or replace function interno.ao_apagar_membro_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.codigos_indicacao set ativo = false, email = null where membro_id = old.membro_id;
  return old;
end $$;
revoke execute on function interno.ao_apagar_membro_privado() from public, anon, authenticated;

drop trigger if exists zw_membro_privado_apagado on public.membros_privado;
create trigger zw_membro_privado_apagado after delete on public.membros_privado
  for each row execute function interno.ao_apagar_membro_privado();

-- ---------------------------------------------------------------- gestão dos códigos (gestores)
create or replace function public.criar_codigo_indicacao(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); k text; v_cod text; v_rot text; v_email text; v_membro uuid; v_id uuid;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then raise exception 'Dados inválidos.' using errcode = 'ZW001'; end if;
  for k in select jsonb_object_keys(p_dados) loop
    if k not in ('codigo', 'rotulo', 'email', 'membro_id') then
      raise exception 'Campo não permitido: %.', k using errcode = 'ZW403';
    end if;
  end loop;
  v_rot := nullif(btrim(coalesce(p_dados ->> 'rotulo', '')), '');
  if v_rot is not null and char_length(v_rot) > 80 then raise exception 'Rótulo: no máximo 80 caracteres.' using errcode = 'ZW001'; end if;
  v_email := nullif(lower(btrim(coalesce(p_dados ->> 'email', ''))), '');
  if v_email is not null and (char_length(v_email) > 254 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$') then
    raise exception 'Informe um e-mail válido.' using errcode = 'ZW001';
  end if;
  if nullif(p_dados ->> 'membro_id', '') is not null then
    begin v_membro := (p_dados ->> 'membro_id')::uuid; exception when others then raise exception 'Membro inválido.' using errcode = 'ZW001'; end;
    if not exists (select 1 from public.membros where id = v_membro and papel = 'membro' and anonimizado_em is null) then
      raise exception 'Membro não encontrado.' using errcode = 'ZW404';
    end if;
  elsif v_email is not null then
    select membro_id into v_membro from public.membros_privado where email = v_email;     -- já tem conta: liga sozinho
  end if;
  v_cod := upper(btrim(coalesce(p_dados ->> 'codigo', '')));
  if v_cod = '' then
    loop
      v_cod := interno.gerar_codigo();
      exit when not exists (select 1 from public.codigos_indicacao where codigo = v_cod);
    end loop;
  elsif v_cod !~ '^[A-Z0-9][A-Z0-9-]{2,28}[A-Z0-9]$' then
    raise exception 'Código: use de 4 a 30 letras, números ou hífen.' using errcode = 'ZW001';
  elsif exists (select 1 from public.codigos_indicacao where codigo = v_cod) then
    raise exception 'Este código já existe.' using errcode = 'ZW409';
  end if;
  insert into public.codigos_indicacao (codigo, rotulo, email, membro_id, criado_por) values (v_cod, v_rot, v_email, v_membro, v) returning id into v_id;
  perform interno.auditar('criar_codigo_indicacao', 'codigo_indicacao', v_id::text,
    jsonb_build_object('codigo', v_cod, 'rotulo', v_rot, 'membro_id', v_membro));
  return jsonb_build_object('id', v_id, 'codigo', v_cod);
end $$;

create or replace function public.vincular_codigo_indicacao(p_codigo uuid, p_membro uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  if not exists (select 1 from public.codigos_indicacao where id = p_codigo) then raise exception 'Código não encontrado.' using errcode = 'ZW404'; end if;
  if not exists (select 1 from public.membros where id = p_membro and papel = 'membro' and anonimizado_em is null) then
    raise exception 'Membro não encontrado.' using errcode = 'ZW404';
  end if;
  if exists (select 1 from public.membros_privado where indicado_por_codigo = p_codigo and membro_id = p_membro) then
    raise exception 'A pessoa não pode ter sido indicada pelo próprio código.' using errcode = 'ZW001';
  end if;
  perform interno.ligar_codigo_indicacao(p_codigo, p_membro);
  perform interno.auditar('vincular_codigo_indicacao', 'codigo_indicacao', p_codigo::text, jsonb_build_object('membro_id', p_membro));
end $$;

create or replace function public.definir_codigo_indicacao_ativo(p_codigo uuid, p_ativo boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  update public.codigos_indicacao set ativo = coalesce(p_ativo, false) where id = p_codigo;
  if not found then raise exception 'Código não encontrado.' using errcode = 'ZW404'; end if;
  perform interno.auditar('definir_codigo_indicacao_ativo', 'codigo_indicacao', p_codigo::text, jsonb_build_object('ativo', coalesce(p_ativo, false)));
end $$;

create or replace function interno.listar_codigos_indicacao_core() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'codigo', c.codigo, 'rotulo', c.rotulo, 'email', c.email, 'ativo', c.ativo, 'criado_em', c.criado_em,
    'membro', case when m.id is null then null else jsonb_build_object('id', m.id, 'nome', m.nome) end,
    'pre_cadastros', (select count(*) from public.pre_cadastros p where p.indicado_por_codigo = c.id and p.status in ('novo', 'convidado')),
    'cadastrados', (select count(*) from public.membros_privado x where x.indicado_por_codigo = c.id),
    'pagantes', (select count(*) from public.membros_privado x where x.indicado_por_codigo = c.id and interno.eh_pagante(x.membro_id))
  ) order by c.criado_em, c.id), '[]'::jsonb)
  from public.codigos_indicacao c left join public.membros m on m.id = c.membro_id;
$$;

create or replace function public.listar_codigos_indicacao() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor();
begin
  return interno.listar_codigos_indicacao_core();
end $$;

-- O membro vê o PRÓPRIO código (a tela monta o link com copiar e WhatsApp). Nada de ninguém mais.
create or replace function public.meu_link_indicacao() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := interno.membro_atual(); c text;
begin
  select codigo into c from public.codigos_indicacao where membro_id = v and ativo order by criado_em, id limit 1;
  return jsonb_build_object('codigo', c);
end $$;

-- "Quem convidou" (exceção manual, gestores): agora também registra o código do indicador.
create or replace function public.definir_convidado_por(p_membro_id uuid, p_convidador_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := interno.exigir_gestor(); v_cod uuid;
begin
  if p_membro_id is null or not exists (select 1 from public.membros where id = p_membro_id) then
    raise exception 'Membro não encontrado.' using errcode = 'ZW404';
  end if;
  if p_convidador_id is not null then
    if p_convidador_id = p_membro_id then raise exception 'A pessoa não pode ter convidado a si mesma.' using errcode = 'ZW001'; end if;
    if not exists (select 1 from public.membros where id = p_convidador_id and papel = 'membro' and ativo) then
      raise exception 'Quem convidou precisa ser um membro ativo.' using errcode = 'ZW404';
    end if;
    select id into v_cod from public.codigos_indicacao where membro_id = p_convidador_id and ativo order by criado_em, id limit 1;
  end if;
  update public.membros_privado set convidado_por = p_convidador_id, indicado_por_codigo = v_cod where membro_id = p_membro_id;
  perform interno.auditar('definir_convidado_por', 'membro', p_membro_id::text, jsonb_build_object('convidador', p_convidador_id));
end $$;

-- ---------------------------------------------------------------- permissões de execução
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as assinatura
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'interno') and p.prokind = 'f'
      and p.proname in ('ao_gravar_membro_privado','apos_criar_membro_privado','herdar_indicacao_pre_cadastro','ao_gravar_acesso_pagante','ao_apagar_membro_privado',
        'eh_pagante','pre_cadastrar','ligar_codigo_indicacao','criar_codigo_indicacao','vincular_codigo_indicacao',
        'definir_codigo_indicacao_ativo','listar_codigos_indicacao_core','listar_codigos_indicacao','meu_link_indicacao','definir_convidado_por')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.assinatura);
  end loop;
end $$;

grant execute on function public.pre_cadastrar(jsonb) to anon, authenticated;
grant execute on function public.criar_codigo_indicacao(jsonb) to authenticated;
grant execute on function public.vincular_codigo_indicacao(uuid, uuid) to authenticated;
grant execute on function public.definir_codigo_indicacao_ativo(uuid, boolean) to authenticated;
grant execute on function public.listar_codigos_indicacao() to authenticated;
grant execute on function public.meu_link_indicacao() to authenticated;
grant execute on function public.definir_convidado_por(uuid, uuid) to authenticated;

commit;
