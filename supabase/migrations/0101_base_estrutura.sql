-- =====================================================================================
-- 0101_base_estrutura.sql  ·  FASE 1 (base): estrutura
-- Membros, papéis, convites, embaixadores, configuração e auditoria.
--
-- Como aplicar: Supabase > SQL Editor > New query > cole o arquivo inteiro > Run.
-- Aplique ANTES do 0102_base_funcoes.sql. Pode ser reaplicado sem estragar (usa "if not exists").
--
-- Segurança (resumo do modelo):
--  * RLS ligado em todas as tabelas. O navegador só LÊ (select) o que as políticas permitem.
--  * Toda ESCRITA acontece por funções no banco (arquivo 0102), que validam quem chama.
--  * "anon" (visitante sem login) não tem acesso a nenhuma tabela.
--  * Funções auxiliares ficam no schema "interno", que a API do Supabase não expõe.
-- =====================================================================================

begin;

create schema if not exists interno;
revoke all on schema interno from public, anon;
grant usage on schema interno to authenticated;      -- necessário para as políticas RLS chamarem interno.eh_gestor()

-- Objetos novos em "public" NÃO recebem privilégios automáticos de anon/authenticated
-- (o Supabase concede tudo por padrão; aqui trocamos por "nada, só o que for liberado explicitamente").
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from anon, authenticated;

-- ---------------------------------------------------------------- tipos
do $$ begin
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace where t.typname = 'papel_membro' and n.nspname = 'public') then
    create type public.papel_membro as enum ('membro', 'gestor');
  end if;
end $$;

-- Validação dos interesses (até 8, cada um com 1 a 30 caracteres). Imutável para poder ser usada em CHECK.
create or replace function interno.interesses_validos(p text[]) returns boolean
language sql immutable parallel safe set search_path = '' as $$
  select p is not null and cardinality(p) <= 8
     and not exists (select 1 from unnest(p) i where char_length(btrim(i)) = 0 or char_length(i) > 30);
$$;
revoke execute on function interno.interesses_validos(text[]) from public, anon, authenticated;

-- ---------------------------------------------------------------- membros (perfil PÚBLICO entre membros)
-- Não guarda nada privado: e-mail, nascimento, responsável e códigos ficam em membros_privado.
-- O id é o mesmo id do login (auth.users). Não há FK de propósito: ao excluir a conta, o login é apagado
-- mas esta linha permanece, anonimizada, para não quebrar ranking e histórico (LGPD).
create table if not exists public.membros (
  id                uuid primary key,
  nome              text not null check (char_length(btrim(nome)) between 2 and 60),
  papel             public.papel_membro not null default 'membro',
  foto_path         text check (foto_path is null or char_length(foto_path) <= 200),
  estuda_ou_faz     text not null default '' check (char_length(estuda_ou_faz) <= 80),
  construindo_agora text not null default '' check (char_length(construindo_agora) <= 200),
  interesses        text[] not null default '{}' check (interno.interesses_validos(interesses)),
  link_social       text check (link_social is null or (link_social ~* '^https?://[^[:space:]]+$' and char_length(link_social) <= 300)),
  ativo             boolean not null default true,
  anonimizado_em    timestamptz,
  criado_em         timestamptz not null default now(),
  check (anonimizado_em is null or ativo = false)
);

-- ---------------------------------------------------------------- membros_privado
-- Só o próprio membro e os gestores leem. Nunca aparece no perfil público.
create table if not exists public.membros_privado (
  membro_id                uuid primary key references public.membros(id) on delete cascade,
  email                    text not null check (email = lower(email) and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  data_nascimento          date not null,
  responsavel_email        text check (responsavel_email is null or (responsavel_email = lower(responsavel_email) and responsavel_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')),
  responsavel_ciente_em    timestamptz,
  responsavel_aceite_versao text,
  codigo_indicacao         text not null unique,       -- código que este membro passa adiante ("quem me convidou")
  convidado_por            uuid references public.membros(id),
  termos_aceitos_em        timestamptz,                -- reservado: termos de uso ficam para depois
  criado_em                timestamptz not null default now(),
  check (convidado_por is null or convidado_por <> membro_id),
  check ((responsavel_email is null) = (responsavel_ciente_em is null))
);
create unique index if not exists membros_privado_email_uq on public.membros_privado (email);
create index if not exists membros_privado_convidado_por_ix on public.membros_privado (convidado_por) where convidado_por is not null;

-- ---------------------------------------------------------------- convites
create table if not exists public.convites (
  id          uuid primary key default gen_random_uuid(),
  codigo      text not null unique check (codigo = upper(codigo) and char_length(codigo) between 8 and 40),
  descricao   text not null default '' check (char_length(descricao) <= 100),
  limite_usos integer not null check (limite_usos between 1 and 1000),
  usos        integer not null default 0,
  ativo       boolean not null default true,
  expira_em   timestamptz,
  criado_por  uuid references public.membros(id),      -- null = criado direto por SQL (convite dos fundadores)
  criado_em   timestamptz not null default now(),
  check (usos >= 0 and usos <= limite_usos)
);

create table if not exists public.convite_usos (
  id         uuid primary key default gen_random_uuid(),
  convite_id uuid not null references public.convites(id),
  membro_id  uuid not null unique references public.membros(id) on delete cascade,
  usado_em   timestamptz not null default now()
);
create index if not exists convite_usos_convite_ix on public.convite_usos (convite_id);

-- ---------------------------------------------------------------- embaixadores Geração 1
-- Uma única linha de configuração (id sempre true). Os gestores editam pela função salvar_config_embaixadores.
create table if not exists public.config_embaixadores (
  id              boolean primary key default true check (id),
  vagas_total     integer not null default 50 check (vagas_total between 1 and 1000),
  cadastro_inicio timestamptz,                                              -- null = fase ainda NÃO aberta (definida quando a plataforma abrir)
  cadastro_fim    timestamptz not null default timestamptz '2027-02-28 23:59:59-03',
  prazo_checkins  timestamptz not null default timestamptz '2027-03-31 23:59:59-03',
  minimo_checkins integer not null default 2 check (minimo_checkins >= 0),
  atualizado_em   timestamptz not null default now()
);
insert into public.config_embaixadores (id) values (true) on conflict (id) do nothing;

-- Cada vaga ocupada é uma linha. Liberar a vaga preenche liberada_em (a linha fica como histórico).
create table if not exists public.embaixadores (
  id               uuid primary key default gen_random_uuid(),
  membro_id        uuid not null references public.membros(id),
  numero_vaga      integer not null check (numero_vaga >= 1),
  cadastrado_em    timestamptz not null default now(),
  liberada_em      timestamptz,
  liberada_por     uuid references public.membros(id),
  motivo_liberacao text,
  check ((liberada_em is null) = (motivo_liberacao is null))
);
create unique index if not exists embaixadores_vaga_ativa_uq   on public.embaixadores (numero_vaga) where liberada_em is null;
create unique index if not exists embaixadores_membro_ativo_uq on public.embaixadores (membro_id)   where liberada_em is null;

-- ---------------------------------------------------------------- configuração geral
create table if not exists public.config_plataforma (
  chave         text primary key,
  valor         jsonb not null,
  atualizado_em timestamptz not null default now()
);
insert into public.config_plataforma (chave, valor) values
  ('idade_minima', '14'),                              -- decisão provisória; editável aqui
  ('versao_aceite_responsavel', '"rascunho-v0"')       -- texto do aceite do responsável ainda é RASCUNHO
on conflict (chave) do nothing;

-- ---------------------------------------------------------------- auditoria de ações de gestão (só cresce)
create table if not exists public.auditoria_gestao (
  id         bigint generated always as identity primary key,
  ator       uuid references public.membros(id),      -- null = comando SQL direto
  acao       text not null,
  alvo_tipo  text,
  alvo_id    text,
  detalhes   jsonb not null default '{}'::jsonb,
  criado_em  timestamptz not null default now()
);
create index if not exists auditoria_gestao_criado_ix on public.auditoria_gestao (criado_em desc);

-- Trava de tabelas "só crescem": bloqueia UPDATE, DELETE e TRUNCATE, até para o dono da tabela.
create or replace function interno.bloquear_alteracao() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Este registro é histórico e não pode ser alterado nem apagado.' using errcode = 'ZW403';
end $$;
revoke execute on function interno.bloquear_alteracao() from public, anon, authenticated;

drop trigger if exists zw_auditoria_imutavel on public.auditoria_gestao;
create trigger zw_auditoria_imutavel before update or delete on public.auditoria_gestao
  for each row execute function interno.bloquear_alteracao();
drop trigger if exists zw_auditoria_sem_truncate on public.auditoria_gestao;
create trigger zw_auditoria_sem_truncate before truncate on public.auditoria_gestao
  for each statement execute function interno.bloquear_alteracao();

-- ---------------------------------------------------------------- funções de apoio usadas pelas políticas RLS
create or replace function interno.eh_gestor() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.membros m where m.id = auth.uid() and m.papel = 'gestor' and m.ativo);
$$;
revoke execute on function interno.eh_gestor() from public, anon;
grant execute on function interno.eh_gestor() to authenticated;

-- ---------------------------------------------------------------- RLS e privilégios
alter table public.membros             enable row level security;
alter table public.membros_privado     enable row level security;
alter table public.convites            enable row level security;
alter table public.convite_usos        enable row level security;
alter table public.config_embaixadores enable row level security;
alter table public.embaixadores        enable row level security;
alter table public.config_plataforma   enable row level security;
alter table public.auditoria_gestao    enable row level security;

-- Ninguém no navegador escreve direto: só leitura, e filtrada pelas políticas abaixo.
revoke all on all tables in schema public from anon, authenticated;
grant select on public.membros, public.membros_privado, public.convites, public.convite_usos,
                public.config_embaixadores, public.embaixadores, public.config_plataforma,
                public.auditoria_gestao
  to authenticated;

drop policy if exists membros_leitura on public.membros;
create policy membros_leitura on public.membros for select to authenticated using (true);

drop policy if exists membros_privado_leitura on public.membros_privado;
create policy membros_privado_leitura on public.membros_privado for select to authenticated
  using (membro_id = auth.uid() or interno.eh_gestor());

drop policy if exists convites_leitura on public.convites;
create policy convites_leitura on public.convites for select to authenticated using (interno.eh_gestor());

drop policy if exists convite_usos_leitura on public.convite_usos;
create policy convite_usos_leitura on public.convite_usos for select to authenticated using (interno.eh_gestor());

drop policy if exists config_embaixadores_leitura on public.config_embaixadores;
create policy config_embaixadores_leitura on public.config_embaixadores for select to authenticated using (true);

drop policy if exists embaixadores_leitura on public.embaixadores;
create policy embaixadores_leitura on public.embaixadores for select to authenticated
  using (membro_id = auth.uid() or interno.eh_gestor());

drop policy if exists config_plataforma_leitura on public.config_plataforma;
create policy config_plataforma_leitura on public.config_plataforma for select to authenticated using (true);

drop policy if exists auditoria_leitura on public.auditoria_gestao;
create policy auditoria_leitura on public.auditoria_gestao for select to authenticated using (interno.eh_gestor());

commit;
