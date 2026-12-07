-- =====================================================================================
-- 0201_eventos_pontos_estrutura.sql  ·  FASE 2: estrutura
-- Eventos, presenças (lista de espera), lançamentos de pontos (histórico), temporadas e resultados.
-- Aplique DEPOIS da fase 1. Reaplicável ("if not exists"). Nenhum comando destrutivo em tabelas.
--
-- Regras que ESTA estrutura garante no próprio banco:
--  * lancamentos e resultados_temporada só crescem (trigger bloqueia UPDATE/DELETE/TRUNCATE até para o dono).
--  * Um lançamento só pode ser estornado UMA vez (índice único em estorno_de).
--  * Lançamento positivo = ganho; negativo = SOMENTE estorno (com estorno_de apontando para o original).
--  * Temporadas não se sobrepõem (restrição de exclusão).
--  * Uma presença por (evento, membro): reconfirmar reaproveita a mesma linha.
-- =====================================================================================

begin;

-- ---------------------------------------------------------------- eventos
create table if not exists public.eventos (
  id          uuid primary key default gen_random_uuid(),
  titulo      text not null check (char_length(btrim(titulo)) between 1 and 100),
  descricao   text not null default '' check (char_length(descricao) <= 600),
  tipo        text not null check (tipo in ('debate','livros','empreendedorismo','palestra','brainstorming','bemestar','esporte')),
  inicio      timestamptz not null,
  fim         timestamptz not null,
  local       text not null default '' check (char_length(local) <= 120),
  online      boolean not null default false,
  pontos      integer not null default 0 check (pontos between 0 and 1000),
  vagas       integer check (vagas is null or vagas between 1 and 10000),   -- null = sem limite
  livro_id    uuid,                                                          -- a FK para livros é criada na fase 4
  cancelado   boolean not null default false,
  criado_por  uuid references public.membros(id),
  criado_em   timestamptz not null default now(),
  check (fim > inicio)
);
create index if not exists eventos_inicio_ix on public.eventos (inicio);

-- ---------------------------------------------------------------- presenças
create table if not exists public.presencas (
  id              uuid primary key default gen_random_uuid(),
  evento_id       uuid not null references public.eventos(id),
  membro_id       uuid not null references public.membros(id),
  status          text not null default 'confirmado' check (status in ('confirmado','espera','cancelado')),
  entrou_fila_em  timestamptz not null default now(),       -- ordem da fila de espera (renovada ao reconfirmar)
  checkin_em      timestamptz,
  checkin_por     uuid references public.membros(id),
  checkin_metodo  text check (checkin_metodo is null or checkin_metodo in ('gestor')),   -- 'codigo' entra no futuro
  criado_em       timestamptz not null default now(),
  unique (evento_id, membro_id),
  check ((checkin_em is null) = (checkin_por is null) and (checkin_em is null) = (checkin_metodo is null)),
  check (checkin_em is null or status = 'confirmado')
);
create index if not exists presencas_evento_ix on public.presencas (evento_id, status, entrou_fila_em);
create index if not exists presencas_membro_ix on public.presencas (membro_id);

-- ---------------------------------------------------------------- lançamentos de pontos (histórico que só cresce)
create table if not exists public.lancamentos (
  id           uuid primary key default gen_random_uuid(),
  membro_id    uuid not null references public.membros(id),
  pontos       integer not null,
  tipo         text not null check (tipo in ('presenca','amigo','debate','livro_do_mes','indicar_livro','desafio',
                                             'perfil_completo','feedback_evento','comentario','outro','estorno')),
  origem       text not null check (origem in ('evento','manual','automatico')),
  evento_id    uuid references public.eventos(id),
  presenca_id  uuid references public.presencas(id),
  estorno_de   uuid references public.lancamentos(id),
  referencia   text,                                        -- chave de deduplicação (ex.: 'amigo:<id>', 'feedback:<evento>')
  amigo_id     uuid references public.membros(id),
  descricao    text not null check (char_length(descricao) between 1 and 200),
  criado_por   uuid references public.membros(id),          -- null = lançado pelo sistema (automático)
  criado_em    timestamptz not null default now(),
  ocorrido_em  timestamptz not null default now(),          -- define a temporada; o estorno herda o do original
  -- ganho (+) para qualquer tipo; negativo SOMENTE como estorno de outro lançamento
  check ((tipo = 'estorno' and pontos < 0 and estorno_de is not null)
      or (tipo <> 'estorno' and pontos > 0 and estorno_de is null)),
  check (pontos between -1000 and 1000)
);
create unique index if not exists lancamentos_estorno_unico_uq on public.lancamentos (estorno_de) where estorno_de is not null;
create index if not exists lancamentos_membro_ix  on public.lancamentos (membro_id, ocorrido_em);
create index if not exists lancamentos_evento_ix  on public.lancamentos (evento_id) where evento_id is not null;
create index if not exists lancamentos_ref_ix     on public.lancamentos (membro_id, tipo, referencia) where referencia is not null;

drop trigger if exists zw_lancamentos_imutavel on public.lancamentos;
create trigger zw_lancamentos_imutavel before update or delete on public.lancamentos
  for each row execute function interno.bloquear_alteracao();
drop trigger if exists zw_lancamentos_sem_truncate on public.lancamentos;
create trigger zw_lancamentos_sem_truncate before truncate on public.lancamentos
  for each statement execute function interno.bloquear_alteracao();

-- ---------------------------------------------------------------- temporadas
create table if not exists public.temporadas (
  id           uuid primary key default gen_random_uuid(),
  nome         text not null check (char_length(btrim(nome)) between 1 and 60),
  inicio       timestamptz not null,
  fim          timestamptz not null,
  encerrada_em timestamptz,
  criado_por   uuid references public.membros(id),
  criado_em    timestamptz not null default now(),
  check (fim > inicio),
  exclude using gist (tstzrange(inicio, fim, '[]') with &&)   -- nenhuma temporada sobrepõe outra
);

create table if not exists public.premios_temporada (
  id            uuid primary key default gen_random_uuid(),
  temporada_id  uuid not null references public.temporadas(id),
  ordem         integer not null default 0,
  posicoes      text not null check (char_length(posicoes) between 1 and 60),
  premio        text not null check (char_length(premio) between 1 and 200)
);
create index if not exists premios_temporada_ix on public.premios_temporada (temporada_id, ordem);

-- Retrato FINAL do ranking, gravado por encerrar_temporada. Única exceção à regra "calcular em vez de gravar":
-- o resultado de uma temporada encerrada não pode mudar. O selo "Top 10 da temporada" vem daqui.
create table if not exists public.resultados_temporada (
  id            uuid primary key default gen_random_uuid(),
  temporada_id  uuid not null references public.temporadas(id),
  membro_id     uuid not null references public.membros(id),
  posicao       integer not null check (posicao >= 1),
  pontos        integer not null,
  gerado_em     timestamptz not null default now(),
  unique (temporada_id, membro_id)
);
create index if not exists resultados_temporada_pos_ix on public.resultados_temporada (temporada_id, posicao);

drop trigger if exists zw_resultados_imutavel on public.resultados_temporada;
create trigger zw_resultados_imutavel before update or delete on public.resultados_temporada
  for each row execute function interno.bloquear_alteracao();
drop trigger if exists zw_resultados_sem_truncate on public.resultados_temporada;
create trigger zw_resultados_sem_truncate before truncate on public.resultados_temporada
  for each statement execute function interno.bloquear_alteracao();

-- Entrega MANUAL dos prêmios: o banco só registra que foi entregue.
create table if not exists public.premios_entregues (
  id            uuid primary key default gen_random_uuid(),
  resultado_id  uuid not null references public.resultados_temporada(id),
  premio        text not null check (char_length(premio) between 1 and 200),
  entregue_em   timestamptz not null default now(),
  entregue_por  uuid not null references public.membros(id),
  observacao    text not null default '' check (char_length(observacao) <= 200),
  unique (resultado_id, premio)
);

-- ---------------------------------------------------------------- RLS e privilégios (só leitura no navegador)
alter table public.eventos               enable row level security;
alter table public.presencas             enable row level security;
alter table public.lancamentos           enable row level security;
alter table public.temporadas            enable row level security;
alter table public.premios_temporada     enable row level security;
alter table public.resultados_temporada  enable row level security;
alter table public.premios_entregues     enable row level security;

revoke all on public.eventos, public.presencas, public.lancamentos, public.temporadas, public.premios_temporada,
              public.resultados_temporada, public.premios_entregues from anon, authenticated;
grant select on public.eventos, public.presencas, public.lancamentos, public.temporadas, public.premios_temporada,
                public.resultados_temporada, public.premios_entregues to authenticated;

drop policy if exists eventos_leitura on public.eventos;
create policy eventos_leitura on public.eventos for select to authenticated using (true);

drop policy if exists presencas_leitura on public.presencas;
create policy presencas_leitura on public.presencas for select to authenticated
  using (membro_id = auth.uid() or interno.eh_gestor());

drop policy if exists lancamentos_leitura on public.lancamentos;
create policy lancamentos_leitura on public.lancamentos for select to authenticated
  using (membro_id = auth.uid() or interno.eh_gestor());

drop policy if exists temporadas_leitura on public.temporadas;
create policy temporadas_leitura on public.temporadas for select to authenticated using (true);

drop policy if exists premios_temporada_leitura on public.premios_temporada;
create policy premios_temporada_leitura on public.premios_temporada for select to authenticated using (true);

drop policy if exists resultados_temporada_leitura on public.resultados_temporada;
create policy resultados_temporada_leitura on public.resultados_temporada for select to authenticated using (true);

drop policy if exists premios_entregues_leitura on public.premios_entregues;
create policy premios_entregues_leitura on public.premios_entregues for select to authenticated
  using (interno.eh_gestor() or exists (select 1 from public.resultados_temporada r where r.id = resultado_id and r.membro_id = auth.uid()));

commit;
