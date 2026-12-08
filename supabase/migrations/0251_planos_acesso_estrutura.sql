-- =====================================================================================
-- 0251_planos_acesso_estrutura.sql  ·  PLANOS E CONTROLE DE ACESSO: estrutura
-- Aplique DEPOIS da fase 2 (0201/0202). Reaplicável. Só ACRESCENTA (nenhum drop de tabela/coluna).
--
-- Regras desta estrutura:
--  * Cada membro tem UM acesso (plano + status). Só gestores alteram, por função, com auditoria.
--  * Nenhum preço ou percentual fica no código: tudo vive em `planos` e `config_acesso` (editáveis por gestores).
--  * Tabelas de acesso e configuração: o navegador só LÊ (e só o que a política permitir).
-- =====================================================================================

begin;

-- ---------------------------------------------------------------- planos (catálogo)
create table if not exists public.planos (
  slug                  text primary key check (slug in ('basico', 'completo')),
  nome                  text not null check (char_length(btrim(nome)) between 1 and 40),
  descricao             text not null default '' check (char_length(descricao) <= 300),
  beneficios            text[] not null default '{}',
  preco_centavos        integer check (preco_centavos is null or preco_centavos >= 0),   -- null = "preço anunciado em janeiro"
  desconto_loja_pct     integer not null default 0 check (desconto_loja_pct between 0 and 100),
  desconto_eventos_pct  integer not null default 0 check (desconto_eventos_pct between 0 and 100),
  ordem                 integer not null default 0,
  atualizado_em         timestamptz not null default now()
);
insert into public.planos (slug, nome, descricao, beneficios, ordem) values
  ('basico',   'Básico',   'Aplicativo da comunidade e encontros online.',
     array['Aplicativo da comunidade', 'Encontros online'], 1),
  ('completo', 'Completo', 'Tudo do Básico, mais encontros presenciais e descontos.',
     array['Aplicativo da comunidade', 'Encontros online', 'Encontros presenciais', 'Desconto na loja', 'Desconto em eventos pagos'], 2)
on conflict (slug) do nothing;

-- ---------------------------------------------------------------- configuração de acesso (uma única linha)
create table if not exists public.config_acesso (
  id                         boolean primary key default true check (id),
  teste_padrao_ate           timestamptz not null default timestamptz '2027-01-31 23:59:59-03',  -- fim do teste "janeiro grátis"
  desconto_embaixador_pct    integer not null default 40 check (desconto_embaixador_pct between 0 and 100),
  retencao_pre_cadastro_dias integer not null default 90 check (retencao_pre_cadastro_dias between 1 and 3650),
  limite_pre_cadastro_ip_dia integer not null default 5   check (limite_pre_cadastro_ip_dia between 1 and 1000),
  limite_pre_cadastro_dia    integer not null default 500 check (limite_pre_cadastro_dia between 1 and 100000),
  tempo_minimo_segundos      integer not null default 3   check (tempo_minimo_segundos between 0 and 60),
  atualizado_em              timestamptz not null default now()
);
insert into public.config_acesso (id) values (true) on conflict (id) do nothing;

-- A fase de cadastro dos embaixadores (e do pré-cadastro) termina em 31/12/2026. É dado de configuração.
update public.config_embaixadores set cadastro_fim = timestamptz '2026-12-31 23:59:59-03', atualizado_em = now()
 where id and cadastro_fim = timestamptz '2027-02-28 23:59:59-03';

insert into public.config_plataforma (chave, valor) values
  ('versao_politica_privacidade', '"rascunho-v0"')      -- texto da política de privacidade do pré-cadastro ainda é RASCUNHO
on conflict (chave) do nothing;

-- ---------------------------------------------------------------- acesso de cada membro
create table if not exists public.acessos (
  membro_id             uuid primary key references public.membros(id) on delete cascade,
  plano                 text not null default 'basico' check (plano in ('basico', 'completo')),
  status                text not null default 'inativo' check (status in ('ativo', 'inativo')),
  teste_completo_ate    timestamptz,                  -- até esta data o plano efetivo é "completo" (oferta de lançamento)
  origem                text not null default 'convite_geral' check (origem in ('convite_geral', 'pre_cadastro', 'gestor')),
  -- reservado para o gateway de pagamento (sem integração ainda)
  assinatura_status     text not null default 'nenhuma' check (assinatura_status in ('nenhuma', 'teste', 'ativa', 'pendente', 'atrasada', 'cancelada')),
  gateway               text check (gateway is null or char_length(gateway) <= 30),
  gateway_cliente_id    text check (gateway_cliente_id is null or char_length(gateway_cliente_id) <= 100),
  gateway_assinatura_id text check (gateway_assinatura_id is null or char_length(gateway_assinatura_id) <= 100),
  vencimento_em         timestamptz,
  atualizado_por        uuid references public.membros(id),    -- null = comando SQL direto ou sistema
  atualizado_em         timestamptz not null default now(),
  criado_em             timestamptz not null default now()
);
create index if not exists acessos_teste_ix on public.acessos (teste_completo_ate) where teste_completo_ate is not null;

-- ---------------------------------------------------------------- eventos: preço opcional
alter table public.eventos add column if not exists preco_centavos integer check (preco_centavos is null or preco_centavos >= 0);

-- ---------------------------------------------------------------- convites individuais (pré-cadastro)
alter table public.convites add column if not exists email_restrito    text check (email_restrito is null or email_restrito = lower(email_restrito));
alter table public.convites add column if not exists plano              text check (plano is null or plano in ('basico', 'completo'));
alter table public.convites add column if not exists teste_completo_ate timestamptz;
alter table public.convites add column if not exists pre_cadastro_id    uuid;     -- FK criada no 0261 (a tabela ainda não existe)

-- Segredos de uso interno (ex.: sal do hash de IP). Schema `interno` não é exposto pela API.
create table if not exists interno.segredos (chave text primary key, valor text not null);
insert into interno.segredos (chave, valor) values ('sal_ip', gen_random_uuid()::text || gen_random_uuid()::text)
on conflict (chave) do nothing;
alter table interno.segredos enable row level security;
revoke all on interno.segredos from public, anon, authenticated;

-- ---------------------------------------------------------------- RLS e privilégios (só leitura no navegador)
alter table public.planos        enable row level security;
alter table public.config_acesso enable row level security;
alter table public.acessos       enable row level security;

revoke all on public.planos, public.config_acesso, public.acessos from anon, authenticated;
grant select on public.planos, public.config_acesso, public.acessos to authenticated;

drop policy if exists planos_leitura on public.planos;
create policy planos_leitura on public.planos for select to authenticated using (true);   -- catálogo, sem dado pessoal

drop policy if exists config_acesso_leitura on public.config_acesso;
create policy config_acesso_leitura on public.config_acesso for select to authenticated using (interno.eh_gestor());

-- Dados de gateway e status de assinatura: só gestores. O membro vê o próprio acesso pela função meu_acesso().
drop policy if exists acessos_leitura on public.acessos;
create policy acessos_leitura on public.acessos for select to authenticated using (interno.eh_gestor());

commit;
