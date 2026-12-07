-- =====================================================================================
-- TESTES DE SEGURANÇA (acumulativo: cada fase acrescenta os seus testes ao final do bloco DO)
-- Cobertura atual: FASE 1 (cadastro por convite, menores, embaixadores, perfil, permissões, auditoria).
--
-- COMO RODAR: Supabase > SQL Editor > cole o arquivo inteiro > Run.
--
-- COMO LER O RESULTADO: o script termina PROPOSITALMENTE com um "erro" cuja mensagem é o relatório.
-- Isso garante que NADA do que o teste criou fique gravado no seu banco (tudo é desfeito).
--   * "RESULTADO: N testes · N OK · 0 FALHARAM"  -> tudo certo.
--   * Linhas com ✘ indicam um teste que falhou: a ação proibida FUNCIONOU ou algo esperado não aconteceu.
--
-- Como funciona: o script cria usuários de teste e, para cada tentativa, "vira" visitante (anon), membro
-- ou gestor (set local role + jwt) e tenta fazer coisas que deveriam ser BLOQUEADAS.
-- =====================================================================================

create temp table resultado_testes (ordem serial, ok boolean not null, descricao text not null, detalhe text);

create or replace function pg_temp.registra(p_desc text, p_cond boolean, p_detalhe text default '') returns void
language sql as $$ insert into pg_temp.resultado_testes (ok, descricao, detalhe) values (coalesce(p_cond, false), p_desc, p_detalhe) $$;

-- Espera que a ação seja BLOQUEADA (p_erro vem preenchido). Se p_erro é nulo, a ação funcionou: FALHA.
create or replace function pg_temp.deve_falhar(p_desc text, p_erro text) returns void
language sql as $$ select pg_temp.registra(p_desc, p_erro is not null, coalesce('bloqueado: ' || p_erro, 'A AÇÃO FUNCIONOU (deveria ser bloqueada)')) $$;

-- Executa um comando "como" um papel/usuário. Devolve NULL se funcionou, ou a mensagem de erro se falhou.
create or replace function pg_temp.tenta(p_role text, p_uid uuid, p_sql text) returns text
language plpgsql as $$
begin
  begin
    perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
    perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_role)::text end, true);
    execute format('set local role %I', p_role);
    execute p_sql;
    execute 'reset role';
    return null;
  exception when others then
    return sqlerrm;
  end;
end $$;

-- Executa uma consulta "como" um papel/usuário e devolve o resultado como texto (ou 'ERRO: ...').
create or replace function pg_temp.valor(p_role text, p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare v text;
begin
  begin
    perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
    perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_role)::text end, true);
    execute format('set local role %I', p_role);
    execute p_sql into v;
    execute 'reset role';
    return v;
  exception when others then
    return 'ERRO: ' || sqlerrm;
  end;
end $$;

-- Cria uma conta pelo caminho real do cadastro (insert em auth.users dispara o trigger). NULL = deu certo.
create or replace function pg_temp.cadastra(p_id uuid, p_email text, p_meta jsonb, p_criado timestamptz default now()) returns text
language plpgsql as $$
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role, created_at, updated_at)
  values (p_id, p_email, p_meta, 'authenticated', 'authenticated', p_criado, p_criado);
  return null;
exception when others then
  return sqlerrm;
end $$;

create or replace function pg_temp.meta(p_codigo text, p_nasc date, p_extra jsonb default '{}'::jsonb) returns jsonb
language sql as $$
  select jsonb_build_object('nome', 'Pessoa Teste', 'codigo_convite', p_codigo, 'data_nascimento', p_nasc) || p_extra
$$;

do $teste$
declare
  adulto date := (current_date - interval '25 years')::date;
  jovem  date := (current_date - interval '16 years')::date;
  crianca date := (current_date - interval '10 years')::date;
  a uuid := gen_random_uuid();   -- membro A
  b uuid := gen_random_uuid();   -- membro B (convidado por A)
  m uuid := gen_random_uuid();   -- menor de 18
  g uuid := gen_random_uuid();   -- futuro gestor
  d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid(); d3 uuid := gen_random_uuid(); d4 uuid := gen_random_uuid();
  u uuid := gen_random_uuid();   -- cadastro antigo não confirmado
  cod_a text;
  novo_cod text;
  n integer; txt text;
  relatorio text; total integer; passou integer; falhou integer;
begin
  -- ---------------------------------------------------------------- preparação (como dono do banco)
  insert into public.convites (codigo, limite_usos) values ('TESTE-CONV-0001', 50);
  insert into public.convites (codigo, limite_usos, ativo) values ('TESTE-OFF-0001', 5, false);
  insert into public.convites (codigo, limite_usos, expira_em) values ('TESTE-EXP-0001', 5, now() - interval '1 day');
  insert into public.convites (codigo, limite_usos, usos) values ('TESTE-FULL-0001', 1, 1);

  -- ================================================================ CADASTRO POR CONVITE
  perform pg_temp.deve_falhar('Cadastro sem código de convite', pg_temp.cadastra(gen_random_uuid(), 'x1@t.com', jsonb_build_object('nome', 'Fulano', 'data_nascimento', adulto)));
  perform pg_temp.deve_falhar('Cadastro com código inexistente', pg_temp.cadastra(gen_random_uuid(), 'x2@t.com', pg_temp.meta('NAO-EXISTE-0000', adulto)));
  perform pg_temp.deve_falhar('Cadastro com convite desativado', pg_temp.cadastra(gen_random_uuid(), 'x3@t.com', pg_temp.meta('TESTE-OFF-0001', adulto)));
  perform pg_temp.deve_falhar('Cadastro com convite expirado', pg_temp.cadastra(gen_random_uuid(), 'x4@t.com', pg_temp.meta('TESTE-EXP-0001', adulto)));
  perform pg_temp.deve_falhar('Cadastro com convite esgotado', pg_temp.cadastra(gen_random_uuid(), 'x5@t.com', pg_temp.meta('TESTE-FULL-0001', adulto)));
  perform pg_temp.deve_falhar('Cadastro sem data de nascimento', pg_temp.cadastra(gen_random_uuid(), 'x6@t.com', jsonb_build_object('nome', 'Fulano', 'codigo_convite', 'TESTE-CONV-0001')));
  perform pg_temp.deve_falhar('Cadastro de criança abaixo da idade mínima', pg_temp.cadastra(gen_random_uuid(), 'x7@t.com', pg_temp.meta('TESTE-CONV-0001', crianca)));
  perform pg_temp.deve_falhar('Menor de 18 sem e-mail do responsável', pg_temp.cadastra(gen_random_uuid(), 'x8@t.com', pg_temp.meta('TESTE-CONV-0001', jovem, jsonb_build_object('responsavel_ciente', true))));
  perform pg_temp.deve_falhar('Menor de 18 sem o aceite do responsável', pg_temp.cadastra(gen_random_uuid(), 'x9@t.com', pg_temp.meta('TESTE-CONV-0001', jovem, jsonb_build_object('responsavel_email', 'resp@t.com'))));
  perform pg_temp.deve_falhar('Menor de 18 usando o próprio e-mail como responsável', pg_temp.cadastra(gen_random_uuid(), 'x10@t.com', pg_temp.meta('TESTE-CONV-0001', jovem, jsonb_build_object('responsavel_email', 'x10@t.com', 'responsavel_ciente', true))));
  perform pg_temp.deve_falhar('Código de indicação inexistente', pg_temp.cadastra(gen_random_uuid(), 'x11@t.com', pg_temp.meta('TESTE-CONV-0001', adulto, jsonb_build_object('codigo_indicacao', 'ZZZZ-ZZZZ-ZZZZ'))));
  perform pg_temp.registra('Nenhuma conta foi criada pelas tentativas inválidas', (select count(*) from public.membros) = 0 and (select count(*) from auth.users) = 0);
  perform pg_temp.registra('Convites inválidos não consumiram usos', (select usos from public.convites where codigo = 'TESTE-CONV-0001') = 0);

  perform pg_temp.registra('Cadastro válido de adulto (membro A)', pg_temp.cadastra(a, 'a@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);
  perform pg_temp.registra('Perfil público criado como "membro" e ativo', (select papel::text || '/' || ativo::text from public.membros where id = a) = 'membro/true');
  perform pg_temp.registra('Dados privados guardados (e-mail e nascimento) e sem responsável para adulto',
    (select email = 'a@t.com' and data_nascimento = adulto and responsavel_email is null from public.membros_privado where membro_id = a));
  perform pg_temp.registra('Uso do convite contabilizado', (select usos from public.convites where codigo = 'TESTE-CONV-0001') = 1);
  select codigo_indicacao into cod_a from public.membros_privado where membro_id = a;
  perform pg_temp.registra('Membro recebeu código de indicação (formato AAAA-BBBB-CCCC)', cod_a ~ '^[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}$', cod_a);

  perform pg_temp.registra('Cadastro com indicação válida (membro B convidado por A)',
    pg_temp.cadastra(b, 'b@t.com', pg_temp.meta('TESTE-CONV-0001', adulto, jsonb_build_object('codigo_indicacao', lower(cod_a)))) is null);
  perform pg_temp.registra('"Quem convidou" foi gravado corretamente', (select convidado_por from public.membros_privado where membro_id = b) = a);

  perform pg_temp.registra('Cadastro de menor de 18 com responsável e aceite',
    pg_temp.cadastra(m, 'm@t.com', pg_temp.meta('TESTE-CONV-0001', jovem, jsonb_build_object('responsavel_email', 'RESP@T.com', 'responsavel_ciente', true))) is null);
  perform pg_temp.registra('Dados do responsável guardados no privado (e-mail minúsculo, aceite e versão do rascunho)',
    (select responsavel_email = 'resp@t.com' and responsavel_ciente_em is not null and responsavel_aceite_versao = 'rascunho-v0' from public.membros_privado where membro_id = m));
  perform pg_temp.registra('Idade/nascimento NÃO existem no perfil público (colunas de membros)',
    (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'membros' and column_name in ('data_nascimento', 'idade', 'email', 'responsavel_email')) = 0);

  perform pg_temp.registra('Cadastro do futuro gestor', pg_temp.cadastra(g, 'g@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);

  -- ================================================================ EMBAIXADORES
  perform pg_temp.registra('Fase de embaixadores FECHADA (início vazio): ninguém ocupa vaga',
    (select count(*) from public.embaixadores) = 0);

  -- ================================================================ VISITANTE (anon)
  perform pg_temp.deve_falhar('Visitante não lê a tabela de membros', pg_temp.tenta('anon', null, 'select * from public.membros'));
  perform pg_temp.deve_falhar('Visitante não lê dados privados', pg_temp.tenta('anon', null, 'select * from public.membros_privado'));
  perform pg_temp.deve_falhar('Visitante não lê convites', pg_temp.tenta('anon', null, 'select * from public.convites'));
  perform pg_temp.deve_falhar('Visitante não lê embaixadores', pg_temp.tenta('anon', null, 'select * from public.embaixadores'));
  perform pg_temp.deve_falhar('Visitante não lê a auditoria', pg_temp.tenta('anon', null, 'select * from public.auditoria_gestao'));
  perform pg_temp.deve_falhar('Visitante não cria convite', pg_temp.tenta('anon', null, 'select public.criar_convite(5)'));
  perform pg_temp.deve_falhar('Visitante não promove ninguém a gestor', pg_temp.tenta('anon', null, $q$select interno.promover_a_gestor('a@t.com')$q$));
  perform pg_temp.deve_falhar('Visitante não edita perfil', pg_temp.tenta('anon', null, $q$select public.atualizar_meu_perfil('{"nome":"Hacker"}')$q$));
  perform pg_temp.registra('Visitante vê SÓ preenchidas e total no contador',
    pg_temp.valor('anon', null, $q$select string_agg(k, ',' order by k) from jsonb_object_keys(public.contador_embaixadores()) k$q$) = 'preenchidas,total');
  perform pg_temp.registra('Visitante consegue pré-validar o cadastro com dados corretos',
    pg_temp.valor('anon', null, format($q$select public.validar_cadastro('TESTE-CONV-0001', %L)::text$q$, adulto)) = 'true');
  perform pg_temp.deve_falhar('Pré-validação rejeita código inválido (mensagem amigável)',
    pg_temp.tenta('anon', null, format($q$select public.validar_cadastro('CODIGO-ERRADO-1', %L)$q$, adulto)));

  -- ================================================================ MEMBRO A tentando burlar
  perform pg_temp.deve_falhar('Membro não vira gestor (update direto em papel)', pg_temp.tenta('authenticated', a, format($q$update public.membros set papel = 'gestor' where id = %L$q$, a)));
  perform pg_temp.deve_falhar('Membro não altera o próprio perfil por update direto', pg_temp.tenta('authenticated', a, format($q$update public.membros set nome = 'X' where id = %L$q$, a)));
  perform pg_temp.deve_falhar('Membro não insere linha em membros', pg_temp.tenta('authenticated', a, format($q$insert into public.membros (id, nome, papel) values (gen_random_uuid(), 'Fake', 'gestor')$q$)));
  perform pg_temp.deve_falhar('Membro não apaga membros', pg_temp.tenta('authenticated', a, $q$delete from public.membros$q$));
  perform pg_temp.deve_falhar('Membro não altera dados privados', pg_temp.tenta('authenticated', a, format($q$update public.membros_privado set email = 'novo@t.com' where membro_id = %L$q$, a)));
  perform pg_temp.registra('Membro enxerga o PRÓPRIO registro privado', pg_temp.valor('authenticated', a, format($q$select count(*)::text from public.membros_privado where membro_id = %L$q$, a)) = '1');
  perform pg_temp.registra('Membro NÃO enxerga dados privados (e-mail, nascimento) de outros',
    pg_temp.valor('authenticated', a, format($q$select count(*)::text from public.membros_privado where membro_id <> %L$q$, a)) = '0');
  perform pg_temp.registra('Membro enxerga o perfil público dos outros', pg_temp.valor('authenticated', a, 'select count(*)::text from public.membros') = '4');
  perform pg_temp.registra('Membro não enxerga convites', pg_temp.valor('authenticated', a, 'select count(*)::text from public.convites') = '0');
  perform pg_temp.deve_falhar('Membro não cria convite direto', pg_temp.tenta('authenticated', a, $q$insert into public.convites (codigo, limite_usos) values ('HACK-HACK-0001', 99)$q$));
  perform pg_temp.deve_falhar('Membro não cria convite pela função', pg_temp.tenta('authenticated', a, 'select public.criar_convite(5)'));
  perform pg_temp.deve_falhar('Membro não desativa convite', pg_temp.tenta('authenticated', a, $q$select public.definir_convite_ativo((select id from public.convites limit 1), false)$q$));
  perform pg_temp.deve_falhar('Membro não se marca como embaixador (insert)', pg_temp.tenta('authenticated', a, format($q$insert into public.embaixadores (membro_id, numero_vaga) values (%L, 1)$q$, a)));
  perform pg_temp.deve_falhar('Membro não altera embaixadores (update)', pg_temp.tenta('authenticated', a, $q$update public.embaixadores set numero_vaga = 1$q$));
  perform pg_temp.deve_falhar('Membro não libera vaga de embaixador', pg_temp.tenta('authenticated', a, format($q$select public.liberar_vaga_embaixador(%L, 'teste')$q$, a)));
  perform pg_temp.deve_falhar('Membro não muda a configuração dos embaixadores', pg_temp.tenta('authenticated', a, $q$select public.salvar_config_embaixadores(now(), now() + interval '30 days', 999, now() + interval '90 days', 0)$q$));
  perform pg_temp.deve_falhar('Membro não altera config direto', pg_temp.tenta('authenticated', a, $q$update public.config_embaixadores set vagas_total = 999$q$));
  perform pg_temp.deve_falhar('Membro não define "quem convidou"', pg_temp.tenta('authenticated', a, format($q$select public.definir_convidado_por(%L, %L)$q$, b, a)));
  perform pg_temp.deve_falhar('Membro não roda limpeza de cadastros', pg_temp.tenta('authenticated', a, 'select public.liberar_cadastros_pendentes(1)'));
  perform pg_temp.deve_falhar('Membro não promove a gestor por SQL', pg_temp.tenta('authenticated', a, $q$select interno.promover_a_gestor('a@t.com')$q$));
  perform pg_temp.registra('Membro lê auditoria => sempre vazia (RLS)', pg_temp.valor('authenticated', a, 'select count(*)::text from public.auditoria_gestao') = '0');
  perform pg_temp.deve_falhar('Membro não altera auditoria', pg_temp.tenta('authenticated', a, $q$update public.auditoria_gestao set acao = 'x'$q$));
  perform pg_temp.deve_falhar('Membro não apaga auditoria', pg_temp.tenta('authenticated', a, $q$delete from public.auditoria_gestao$q$));

  -- perfil: campos proibidos e validações
  perform pg_temp.deve_falhar('Perfil: não aceita "papel"', pg_temp.tenta('authenticated', a, $q$select public.atualizar_meu_perfil('{"papel":"gestor"}')$q$));
  perform pg_temp.deve_falhar('Perfil: não aceita "ativo"', pg_temp.tenta('authenticated', a, $q$select public.atualizar_meu_perfil('{"ativo":true}')$q$));
  perform pg_temp.deve_falhar('Perfil: não aceita "id"', pg_temp.tenta('authenticated', a, $q$select public.atualizar_meu_perfil('{"id":"00000000-0000-0000-0000-000000000001"}')$q$));
  perform pg_temp.deve_falhar('Perfil: link "javascript:" é recusado', pg_temp.tenta('authenticated', a, $q$select public.atualizar_meu_perfil('{"link_social":"javascript:alert(1)"}')$q$));
  perform pg_temp.deve_falhar('Perfil: mais de 8 interesses é recusado', pg_temp.tenta('authenticated', a, $q$select public.atualizar_meu_perfil('{"interesses":["1","2","3","4","5","6","7","8","9"]}')$q$));
  perform pg_temp.deve_falhar('Perfil: foto na pasta de outra pessoa é recusada', pg_temp.tenta('authenticated', a, format($q$select public.atualizar_meu_perfil('{"foto_path":"%s/foto.png"}')$q$, b)));
  txt := pg_temp.tenta('authenticated', a, format($q$select public.atualizar_meu_perfil('{"estuda_ou_faz":"Design","interesses":["Livros"," Livros ","Corrida"],"link_social":"instagram.com/ana","foto_path":"%s/foto.png"}')$q$, a));
  perform pg_temp.registra('Perfil: edição válida funciona (e normaliza o link)',
    txt is null and (select link_social = 'https://instagram.com/ana' and interesses = array['Livros','Corrida'] and estuda_ou_faz = 'Design' and papel = 'membro' from public.membros where id = a), coalesce(txt, ''));

  -- ================================================================ GESTOR
  perform pg_temp.registra('Promoção a gestor por SQL funciona', interno.promover_a_gestor('G@t.com') like 'ok:%');
  perform pg_temp.registra('Gestor aparece como gestor', (select papel::text from public.membros where id = g) = 'gestor');
  novo_cod := pg_temp.valor('authenticated', g, 'select public.criar_convite(3, ''Turma teste'')');
  perform pg_temp.registra('Gestor cria convite (formato AAAA-BBBB-CCCC)', novo_cod ~ '^[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}$', novo_cod);
  perform pg_temp.registra('Gestor lê convites', pg_temp.valor('authenticated', g, 'select count(*)::text from public.convites')::int >= 5);
  perform pg_temp.registra('Gestor lê dados privados de todos', pg_temp.valor('authenticated', g, 'select count(*)::text from public.membros_privado') = '4');
  perform pg_temp.registra('Gestor vê a auditoria (criação de convite registrada)',
    pg_temp.valor('authenticated', g, $q$select count(*)::text from public.auditoria_gestao where acao = 'criar_convite'$q$) = '1');
  perform pg_temp.deve_falhar('Gestor não cria convite com limite absurdo', pg_temp.tenta('authenticated', g, 'select public.criar_convite(100000)'));
  perform pg_temp.deve_falhar('Gestor não apaga a auditoria (sem privilégio)', pg_temp.tenta('authenticated', g, 'delete from public.auditoria_gestao'));
  perform pg_temp.deve_falhar('Nem o dono do banco altera a auditoria (trigger)', pg_temp.tenta('postgres', null, $q$update public.auditoria_gestao set acao = 'x'$q$));
  perform pg_temp.deve_falhar('Nem o dono do banco apaga a auditoria (trigger)', pg_temp.tenta('postgres', null, 'delete from public.auditoria_gestao'));
  perform pg_temp.deve_falhar('Nem o dono do banco dá TRUNCATE na auditoria (trigger)', pg_temp.tenta('postgres', null, 'truncate public.auditoria_gestao'));
  perform pg_temp.deve_falhar('Gestor único não pode excluir a própria conta', pg_temp.tenta('authenticated', g, 'select public.excluir_minha_conta()'));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.definir_convidado_por(%L, %L)$q$, g, b));
  perform pg_temp.registra('Gestor define "quem convidou" (exceção manual)',
    txt is null and (select convidado_por from public.membros_privado where membro_id = g) = b, coalesce(txt, ''));
  perform pg_temp.deve_falhar('Ninguém convida a si mesmo', pg_temp.tenta('authenticated', g, format($q$select public.definir_convidado_por(%L, %L)$q$, b, b)));
  perform pg_temp.deve_falhar('Gestor não pode ser apontado como convidador', pg_temp.tenta('authenticated', g, format($q$select public.definir_convidado_por(%L, %L)$q$, b, g)));
  perform pg_temp.registra('Novo código criado pelo gestor funciona no cadastro', pg_temp.cadastra(gen_random_uuid(), 'novo@t.com', pg_temp.meta(novo_cod, adulto)) is null);

  -- ================================================================ EMBAIXADORES: abrir a fase (limite de 2 vagas para o teste)
  perform pg_temp.deve_falhar('Gestor não aceita fim antes do início', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_embaixadores(now(), now() - interval '1 day', 2, now() + interval '90 days', 2)$q$));
  perform pg_temp.registra('Gestor abre a fase de embaixadores (2 vagas)',
    pg_temp.tenta('authenticated', g, $q$select public.salvar_config_embaixadores(now() - interval '1 hour', now() + interval '30 days', 2, now() + interval '90 days', 2)$q$) is null);
  perform pg_temp.registra('Cadastro 1 na fase aberta', pg_temp.cadastra(d1, 'd1@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);
  perform pg_temp.registra('Cadastro 2 na fase aberta', pg_temp.cadastra(d2, 'd2@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);
  perform pg_temp.registra('Cadastro 3 (vagas esgotadas) entra como membro comum', pg_temp.cadastra(d3, 'd3@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);
  perform pg_temp.registra('Vagas dadas por ordem de cadastro: #1 e #2, e o 3º sem vaga',
    (select string_agg(numero_vaga::text, ',' order by numero_vaga) from public.embaixadores where liberada_em is null) = '1,2'
    and not exists (select 1 from public.embaixadores where membro_id = d3));
  perform pg_temp.registra('Contador público: 2 de 2', pg_temp.valor('anon', null, 'select public.contador_embaixadores()::text') like '%"preenchidas": 2%' and pg_temp.valor('anon', null, 'select public.contador_embaixadores()::text') like '%"total": 2%');
  perform pg_temp.deve_falhar('Gestor não reduz o total abaixo das vagas ocupadas', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_embaixadores(now() - interval '1 hour', now() + interval '30 days', 1, now() + interval '90 days', 2)$q$));

  -- exclusão de conta: a vaga NÃO é liberada sozinha
  perform pg_temp.registra('Embaixador exclui a própria conta', pg_temp.tenta('authenticated', d1, 'select public.excluir_minha_conta()') is null);
  perform pg_temp.registra('Conta excluída: perfil anonimizado e inativo',
    (select nome = 'Ex-membro' and not ativo and anonimizado_em is not null and estuda_ou_faz = '' from public.membros where id = d1));
  perform pg_temp.registra('Conta excluída: dados privados apagados e login removido',
    not exists (select 1 from public.membros_privado where membro_id = d1) and not exists (select 1 from auth.users where id = d1));
  perform pg_temp.registra('Conta excluída: a vaga de embaixador NÃO foi liberada automaticamente',
    exists (select 1 from public.embaixadores where membro_id = d1 and liberada_em is null)
    and pg_temp.valor('anon', null, 'select public.contador_embaixadores()::text') like '%"preenchidas": 2%');
  perform pg_temp.deve_falhar('Conta excluída não consegue mais agir (sessão antiga)', pg_temp.tenta('authenticated', d1, 'select public.atualizar_meu_perfil(''{"nome":"Volta"}'')'));

  -- gestor libera a vaga; ela volta a ficar disponível enquanto a fase está aberta
  perform pg_temp.deve_falhar('Liberar vaga exige motivo', pg_temp.tenta('authenticated', g, format($q$select public.liberar_vaga_embaixador(%L, '')$q$, d1)));
  perform pg_temp.deve_falhar('Liberar vaga de quem não tem vaga', pg_temp.tenta('authenticated', g, format($q$select public.liberar_vaga_embaixador(%L, 'teste de erro')$q$, d3)));
  perform pg_temp.registra('Gestor libera a vaga de quem excluiu a conta',
    pg_temp.valor('authenticated', g, format($q$select public.liberar_vaga_embaixador(%L, 'Excluiu a conta')::text$q$, d1)) = '1');
  perform pg_temp.registra('Liberação ficou na auditoria com motivo',
    (select count(*) from public.auditoria_gestao where acao = 'liberar_vaga_embaixador' and detalhes ->> 'motivo' = 'Excluiu a conta') = 1);
  perform pg_temp.registra('Contador público volta para 1 de 2', pg_temp.valor('anon', null, 'select public.contador_embaixadores()::text') like '%"preenchidas": 1%');
  txt := pg_temp.cadastra(d4, 'd4@t.com', pg_temp.meta('TESTE-CONV-0001', adulto));
  perform pg_temp.registra('Próximo cadastro ocupa a vaga liberada (#1)', txt is null and (select numero_vaga from public.embaixadores where membro_id = d4 and liberada_em is null) = 1, coalesce(txt, ''));
  txt := interno.promover_a_gestor('d4@t.com');
  perform pg_temp.registra('Promover a gestor libera a vaga que a pessoa ocupava', txt like 'ok:%' and not exists (select 1 from public.embaixadores where membro_id = d4 and liberada_em is null), txt);

  -- ================================================================ LIMPEZA DE CADASTROS NÃO CONFIRMADOS
  select usos into n from public.convites where codigo = 'TESTE-CONV-0001';
  perform pg_temp.registra('Cadastro antigo e não confirmado (3 dias)', pg_temp.cadastra(u, 'u@t.com', pg_temp.meta('TESTE-CONV-0001', adulto), now() - interval '3 days') is null);
  select usos into txt from public.convites where codigo = 'TESTE-CONV-0001';
  txt := pg_temp.valor('authenticated', g, 'select public.liberar_cadastros_pendentes(48)::text');
  perform pg_temp.registra('Limpeza remove só o cadastro antigo não confirmado',
    txt = '1' and not exists (select 1 from public.membros where id = u) and not exists (select 1 from auth.users where id = u)
    and exists (select 1 from public.membros where id = a), coalesce(txt, ''));
  perform pg_temp.registra('Limpeza devolveu o uso do convite', (select usos from public.convites where codigo = 'TESTE-CONV-0001')::text = n::text, n::text);

  -- ================================================================ ESTRUTURA: RLS e privilégios
  perform pg_temp.registra('RLS ligado em todas as tabelas de public', (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0);
  perform pg_temp.registra('Usuário logado não tem insert/update/delete em nenhuma tabela',
    (select count(*) from information_schema.role_table_grants where grantee = 'authenticated' and table_schema = 'public' and privilege_type <> 'SELECT') = 0);
  perform pg_temp.registra('Visitante sem privilégio em nenhuma tabela',
    (select count(*) from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public') = 0);

  -- ================================================================ RELATÓRIO
  select count(*), count(*) filter (where ok), count(*) filter (where not ok) into total, passou, falhou from pg_temp.resultado_testes;
  select string_agg(case when ok then '  ✔ ' || descricao else '  ✘ ' || descricao || '  →  ' || coalesce(detalhe, '') end, E'\n' order by ordem) into relatorio from pg_temp.resultado_testes;
  raise exception E'\n===== RESULTADO: % testes · % OK · % FALHARAM =====\n(este "erro" é proposital: ele desfaz tudo o que o teste criou)\n\n%', total, passou, falhou, relatorio;
end
$teste$;
