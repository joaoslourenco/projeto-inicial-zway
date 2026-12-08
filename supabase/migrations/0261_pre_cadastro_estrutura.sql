-- =====================================================================================
-- 0261_pre_cadastro_estrutura.sql  ·  PRÉ-CADASTRO (LP de lançamento): estrutura
-- Aplique DEPOIS do 0251. Reaplicável. Só ACRESCENTA.
--
-- O visitante NUNCA lê estas tabelas: só insere pela função pública pre_cadastrar (0262). Só gestores leem.
-- A ordem (`ordem`) é sequencial e define a ordem das vagas de Embaixador Geração 1.
-- =====================================================================================

begin;

create table if not exists public.pre_cadastros (
  id                    uuid primary key default gen_random_uuid(),
  ordem                 bigint generated always as identity unique,
  nome                  text,
  email                 text,
  whatsapp              text,
  data_nascimento       date,
  responsavel_email     text,
  responsavel_ciente_em timestamptz,
  plano_interesse       text not null check (plano_interesse in ('basico', 'completo')),
  aceite_privacidade_em timestamptz,
  aceite_contato_em     timestamptz,
  versao_privacidade    text,
  status                text not null default 'novo' check (status in ('novo', 'convidado', 'concluido', 'descartado')),
  motivo_descarte       text check (motivo_descarte is null or char_length(motivo_descarte) <= 200),
  ip_hash               text,
  convite_id            uuid references public.convites(id),
  membro_id             uuid references public.membros(id) on delete set null,
  plano_ativado         text check (plano_ativado is null or plano_ativado in ('basico', 'completo')),
  oferta_lancamento     boolean not null default false,
  ativado_por           uuid references public.membros(id),
  ativado_em            timestamptz,
  anonimizado_em        timestamptz,
  criado_em             timestamptz not null default now(),
  -- enquanto não anonimizado, os dados de contato são obrigatórios
  check (anonimizado_em is not null or (nome is not null and email is not null and whatsapp is not null and data_nascimento is not null
                                        and aceite_privacidade_em is not null and aceite_contato_em is not null)),
  check (email is null or (email = lower(email) and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')),
  check (nome is null or char_length(nome) between 2 and 60),
  check (whatsapp is null or whatsapp ~ '^[0-9]{10,13}$'),
  check ((responsavel_email is null) = (responsavel_ciente_em is null) or anonimizado_em is not null)
);
-- Um e-mail só pode ter UM pré-cadastro em andamento (descartados liberam o e-mail).
create unique index if not exists pre_cadastros_email_uq on public.pre_cadastros (email) where status <> 'descartado' and email is not null;
create index if not exists pre_cadastros_status_ix on public.pre_cadastros (status, ordem);

alter table public.convites drop constraint if exists convites_pre_cadastro_fk;
alter table public.convites add constraint convites_pre_cadastro_fk foreign key (pre_cadastro_id) references public.pre_cadastros(id);

-- Tentativas (controle de repetição e limite diário). Só guarda o HASH do IP, nunca o IP.
create table if not exists public.pre_cadastro_tentativas (
  id        bigint generated always as identity primary key,
  ip_hash   text,
  criado_em timestamptz not null default now()
);
create index if not exists pre_cadastro_tentativas_ip_ix on public.pre_cadastro_tentativas (ip_hash, criado_em);
create index if not exists pre_cadastro_tentativas_ts_ix on public.pre_cadastro_tentativas (criado_em);

alter table public.pre_cadastros           enable row level security;
alter table public.pre_cadastro_tentativas enable row level security;
revoke all on public.pre_cadastros, public.pre_cadastro_tentativas from anon, authenticated;
grant select on public.pre_cadastros to authenticated;       -- filtrado pela política: só gestores

drop policy if exists pre_cadastros_leitura on public.pre_cadastros;
create policy pre_cadastros_leitura on public.pre_cadastros for select to authenticated using (interno.eh_gestor());
-- pre_cadastro_tentativas: sem política e sem privilégio = ninguém no navegador acessa (só as funções do banco).

commit;
