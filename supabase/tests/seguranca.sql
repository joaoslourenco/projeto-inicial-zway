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
  -- fase 2
  p uuid := gen_random_uuid(); q uuid := gen_random_uuid(); r uuid := gen_random_uuid(); s uuid := gen_random_uuid(); w uuid := gen_random_uuid();
  ev1 uuid; ev2 uuid; ev3 uuid; ev4 uuid; orig uuid; lan1 uuid; lan2 uuid; lan_antigo uuid; temp1 uuid; res_q uuid; j jsonb;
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

  -- ##############################################################################################
  -- FASE 2: eventos, presença com lista de espera, check-in, lançamentos, estorno, ranking, temporadas
  -- ##############################################################################################
  perform pg_temp.registra('F2 · cadastro dos membros de teste p, q, r, s, w',
    pg_temp.cadastra(p, 'p@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null and pg_temp.cadastra(q, 'q@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null
    and pg_temp.cadastra(r, 'r@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null and pg_temp.cadastra(s, 's@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null
    and pg_temp.cadastra(w, 'w@t.com', pg_temp.meta('TESTE-CONV-0001', adulto)) is null);

  -- ---------------- eventos: quem pode criar
  perform pg_temp.deve_falhar('F2 · membro não cria evento (função)', pg_temp.tenta('authenticated', p, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z"}')$q$));
  perform pg_temp.deve_falhar('F2 · membro não insere evento direto', pg_temp.tenta('authenticated', p, $q$insert into public.eventos (titulo, tipo, inicio, fim) values ('x', 'debate', now(), now() + interval '1 hour')$q$));
  perform pg_temp.deve_falhar('F2 · visitante não lista eventos', pg_temp.tenta('anon', null, 'select public.get_eventos()'));
  perform pg_temp.deve_falhar('F2 · visitante não lê a tabela de eventos', pg_temp.tenta('anon', null, 'select * from public.eventos'));

  txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Evento 1 (2 vagas)','tipo','debate','inicio',now()+interval '2 days','fim',now()+interval '2 days 2 hours','pontos',20,'vagas',2)::text));
  perform pg_temp.registra('F2 · gestor cria evento com limite de vagas e pontos', txt ~ '^[0-9a-f-]{36}$', txt);
  ev1 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Evento 2 (sem limite)','tipo','esporte','online',true,'inicio',now()+interval '3 days','fim',now()+interval '3 days 1 hour','pontos',10)::text));
  ev2 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Evento 3 (já terminou)','tipo','livros','inicio',now()-interval '3 days','fim',now()-interval '3 days' + interval '2 hours','pontos',15)::text));
  ev3 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Evento 4 (cancelado)','tipo','palestra','inicio',now()+interval '5 days','fim',now()+interval '5 days 1 hour','pontos',5)::text));
  ev4 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  perform pg_temp.registra('F2 · evento online guardado como online', (select online from public.eventos where id = ev2));
  perform pg_temp.deve_falhar('F2 · evento: fim antes do início', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T11:00:00Z","fim":"2030-01-01T10:00:00Z"}')$q$));
  perform pg_temp.deve_falhar('F2 · evento: pontos negativos', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z","pontos":-5}')$q$));
  perform pg_temp.deve_falhar('F2 · evento: pontos acima de 1000', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z","pontos":5000}')$q$));
  perform pg_temp.deve_falhar('F2 · evento: limite de vagas zero', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z","vagas":0}')$q$));
  perform pg_temp.deve_falhar('F2 · evento: tipo inválido', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"festa","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z"}')$q$));
  perform pg_temp.deve_falhar('F2 · evento: campo não permitido (cancelado)', pg_temp.tenta('authenticated', g, $q$select public.salvar_evento('{"titulo":"x","tipo":"debate","inicio":"2030-01-01T10:00:00Z","fim":"2030-01-01T11:00:00Z","cancelado":true}')$q$));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.cancelar_evento(%L, 'teste')$q$, ev4));
  perform pg_temp.registra('F2 · gestor cancela evento sem check-ins', txt is null and (select cancelado from public.eventos where id = ev4));
  perform pg_temp.deve_falhar('F2 · membro não cancela evento', pg_temp.tenta('authenticated', p, format($q$select public.cancelar_evento(%L)$q$, ev2)));

  -- ---------------- presença, vagas e lista de espera
  perform pg_temp.registra('F2 · p confirma presença (vaga 1 de 2)', pg_temp.valor('authenticated', p, format($q$select public.confirmar_presenca(%L) -> 'minha_presenca' ->> 'situacao'$q$, ev1)) = 'confirmado');
  perform pg_temp.registra('F2 · q confirma presença (vaga 2 de 2)', pg_temp.valor('authenticated', q, format($q$select public.confirmar_presenca(%L) -> 'minha_presenca' ->> 'situacao'$q$, ev1)) = 'confirmado');
  perform pg_temp.registra('F2 · r entra na LISTA DE ESPERA (evento lotado)', pg_temp.valor('authenticated', r, format($q$select public.confirmar_presenca(%L) -> 'minha_presenca' ->> 'situacao'$q$, ev1)) = 'espera');
  perform pg_temp.registra('F2 · r vê a posição 1 na espera, lotado, 2 confirmados e 0 vagas',
    pg_temp.valor('authenticated', r, format($q$select concat_ws(',', (x -> 'minha_presenca' ->> 'posicao_espera'), (x ->> 'lotado'), (x ->> 'confirmados'), (x ->> 'vagas_restantes'), (x ->> 'na_espera')) from (select public.get_evento(%L) x) y$q$, ev1)) = '1,true,2,0,1');
  txt := pg_temp.tenta('authenticated', p, format($q$select public.confirmar_presenca(%L)$q$, ev1));
  perform pg_temp.registra('F2 · confirmar duas vezes não duplica a presença',
    txt is null and (select count(*) from public.presencas where evento_id = ev1 and membro_id = p) = 1);
  perform pg_temp.registra('F2 · membro só enxerga as PRÓPRIAS presenças', pg_temp.valor('authenticated', s, 'select count(*)::text from public.presencas') = '0'
    and pg_temp.valor('authenticated', r, 'select count(*)::text from public.presencas') = '1');
  perform pg_temp.deve_falhar('F2 · membro não lista presenças do evento (gestor)', pg_temp.tenta('authenticated', p, format($q$select public.get_presencas(%L)$q$, ev1)));
  perform pg_temp.registra('F2 · gestor lista as 3 presenças do evento', pg_temp.valor('authenticated', g, format($q$select jsonb_array_length(public.get_presencas(%L))::text$q$, ev1)) = '3');
  perform pg_temp.deve_falhar('F2 · não dá para confirmar presença em evento que terminou', pg_temp.tenta('authenticated', p, format($q$select public.confirmar_presenca(%L)$q$, ev3)));
  perform pg_temp.deve_falhar('F2 · não dá para confirmar presença em evento cancelado', pg_temp.tenta('authenticated', p, format($q$select public.confirmar_presenca(%L)$q$, ev4)));
  perform pg_temp.deve_falhar('F2 · evento inexistente', pg_temp.tenta('authenticated', p, $q$select public.confirmar_presenca(gen_random_uuid())$q$));
  perform pg_temp.deve_falhar('F2 · membro não escreve em presencas direto', pg_temp.tenta('authenticated', p, format($q$insert into public.presencas (evento_id, membro_id, status) values (%L, %L, 'confirmado')$q$, ev2, p)));
  perform pg_temp.deve_falhar('F2 · membro não faz check-in em si mesmo mexendo na tabela', pg_temp.tenta('authenticated', p, format($q$update public.presencas set checkin_em = now() where membro_id = %L$q$, p)));

  txt := pg_temp.tenta('authenticated', p, format($q$select public.cancelar_presenca(%L)$q$, ev1));
  perform pg_temp.registra('F2 · p cancela e o PRIMEIRO DA FILA (r) é promovido automaticamente',
    txt is null
    and (select status from public.presencas where evento_id = ev1 and membro_id = r) = 'confirmado'
    and (select status from public.presencas where evento_id = ev1 and membro_id = p) = 'cancelado');
  txt := pg_temp.valor('authenticated', p, format($q$select public.confirmar_presenca(%L) -> 'minha_presenca' ->> 'situacao'$q$, ev1));
  perform pg_temp.registra('F2 · p reconfirma: reaproveita a mesma linha e vai para o FIM da fila (evento lotado de novo)',
    txt = 'espera'
    and (select count(*) from public.presencas where evento_id = ev1 and membro_id = p) = 1);

  -- ---------------- check-in e pontos
  perform pg_temp.deve_falhar('F2 · membro não faz check-in', pg_temp.tenta('authenticated', p, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, p)));
  perform pg_temp.deve_falhar('F2 · visitante não faz check-in', pg_temp.tenta('anon', null, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, p)));
  perform pg_temp.deve_falhar('F2 · membro não desfaz check-in', pg_temp.tenta('authenticated', p, format($q$select public.desfazer_checkin(%L, %L)$q$, ev1, q)));
  txt := pg_temp.valor('authenticated', g, format($q$select public.fazer_checkin(%L, %L) ->> 'pontos'$q$, ev1, q));
  perform pg_temp.registra('F2 · gestor faz check-in de q e gera +20 (pontos do evento)', txt = '20', txt);
  perform pg_temp.registra('F2 · lançamento de presença criado (tipo, origem, ator e evento)',
    (select count(*) from public.lancamentos where membro_id = q and tipo = 'presenca' and pontos = 20 and origem = 'evento' and evento_id = ev1 and criado_por = g) = 1);
  perform pg_temp.deve_falhar('F2 · check-in duplicado é recusado', pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, q)));
  perform pg_temp.registra('F2 · check-in duplicado NÃO gerou segundo lançamento', (select count(*) from public.lancamentos where membro_id = q and tipo = 'presenca') = 1);
  perform pg_temp.deve_falhar('F2 · q não pode cancelar presença depois do check-in', pg_temp.tenta('authenticated', q, format($q$select public.cancelar_presenca(%L)$q$, ev1)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, p));
  perform pg_temp.registra('F2 · check-in de quem estava na espera: vira confirmado (mesmo acima do limite)',
    txt is null
    and (select status from public.presencas where evento_id = ev1 and membro_id = p) = 'confirmado');
  txt := pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, s));
  perform pg_temp.registra('F2 · check-in de quem chegou sem confirmar (s)', txt is null
    and exists (select 1 from public.presencas where evento_id = ev1 and membro_id = s and checkin_em is not null));
  perform pg_temp.deve_falhar('F2 · check-in só para membros (gestor como alvo)', pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev2, g)));
  perform pg_temp.deve_falhar('F2 · check-in em evento cancelado', pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev4, q)));
  perform pg_temp.registra('F2 · membro vê só o PRÓPRIO extrato (RLS)',
    pg_temp.valor('authenticated', q, 'select count(*)::text from public.lancamentos') = '1' and pg_temp.valor('authenticated', q, format($q$select count(*)::text from public.lancamentos where membro_id <> %L$q$, q)) = '0');
  perform pg_temp.deve_falhar('F2 · membro não lê o extrato de outro (função)', pg_temp.tenta('authenticated', q, format($q$select public.get_extrato(%L)$q$, p)));
  perform pg_temp.registra('F2 · gestor lê o extrato de qualquer um', pg_temp.valor('authenticated', g, format($q$select jsonb_array_length(public.get_extrato(%L))::text$q$, q)) = '1');

  -- ---------------- histórico imutável e regras do lançamento
  perform pg_temp.deve_falhar('F2 · membro não insere lançamento', pg_temp.tenta('authenticated', q, format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao) values (%L, 999, 'outro', 'manual', 'hack')$q$, q)));
  perform pg_temp.deve_falhar('F2 · visitante não insere lançamento', pg_temp.tenta('anon', null, format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao) values (%L, 999, 'outro', 'manual', 'hack')$q$, q)));
  perform pg_temp.deve_falhar('F2 · membro não altera lançamento', pg_temp.tenta('authenticated', q, $q$update public.lancamentos set pontos = 999$q$));
  perform pg_temp.deve_falhar('F2 · membro não apaga lançamento', pg_temp.tenta('authenticated', q, $q$delete from public.lancamentos$q$));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco altera lançamento (trigger)', pg_temp.tenta('postgres', null, $q$update public.lancamentos set pontos = 999$q$));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco apaga lançamento (trigger)', pg_temp.tenta('postgres', null, $q$delete from public.lancamentos$q$));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco dá TRUNCATE em lançamentos (trigger)', pg_temp.tenta('postgres', null, 'truncate public.lancamentos'));
  perform pg_temp.deve_falhar('F2 · lançamento negativo que não é estorno é recusado (CHECK)', pg_temp.tenta('postgres', null, format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao) values (%L, -10, 'outro', 'manual', 'x')$q$, q)));
  perform pg_temp.deve_falhar('F2 · estorno sem lançamento de origem é recusado (CHECK)', pg_temp.tenta('postgres', null, format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao) values (%L, -10, 'estorno', 'manual', 'x')$q$, q)));
  perform pg_temp.deve_falhar('F2 · lançamento positivo com estorno_de é recusado (CHECK)', pg_temp.tenta('postgres', null, format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao, estorno_de) values (%L, 10, 'outro', 'manual', 'x', (select id from public.lancamentos limit 1))$q$, q)));

  -- ---------------- desfazer check-in: estorno, histórico completo
  select id into orig from public.lancamentos where membro_id = q and tipo = 'presenca' limit 1;
  perform pg_temp.registra('F2 · gestor desfaz o check-in de q (gera estorno)', pg_temp.tenta('authenticated', g, format($q$select public.desfazer_checkin(%L, %L)$q$, ev1, q)) is null);
  perform pg_temp.registra('F2 · presença sem check-in e saldo de q volta a 0',
    exists (select 1 from public.presencas where evento_id = ev1 and membro_id = q and checkin_em is null and status = 'confirmado')
    and (select sum(pontos) from public.lancamentos where membro_id = q) = 0);
  perform pg_temp.registra('F2 · o lançamento ORIGINAL permanece e há um estorno de -20 ligado a ele',
    exists (select 1 from public.lancamentos where id = orig and pontos = 20)
    and (select count(*) from public.lancamentos where membro_id = q and tipo = 'estorno' and pontos = -20 and estorno_de = orig) = 1);
  perform pg_temp.registra('F2 · o estorno herda a data (ocorrido_em) do original',
    (select e.ocorrido_em = o.ocorrido_em from public.lancamentos e join public.lancamentos o on o.id = e.estorno_de where e.estorno_de = orig));
  perform pg_temp.deve_falhar('F2 · não há check-in para desfazer de novo', pg_temp.tenta('authenticated', g, format($q$select public.desfazer_checkin(%L, %L)$q$, ev1, q)));
  perform pg_temp.deve_falhar('F2 · segundo estorno do MESMO lançamento é bloqueado pelo banco (índice único)', pg_temp.tenta('postgres', null,
    format($q$insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao, estorno_de) values (%L, -20, 'estorno', 'manual', 'duplicado', %L)$q$, q, orig)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.fazer_checkin(%L, %L)$q$, ev1, q));
  perform pg_temp.registra('F2 · novo check-in depois do estorno gera novo +20 (histórico: +20, -20, +20)',
    txt is null
    and (select count(*) from public.lancamentos where membro_id = q) = 3 and (select sum(pontos) from public.lancamentos where membro_id = q) = 20);

  -- ---------------- lançamento manual (só debate, outro e amigo; sempre positivo)
  txt := pg_temp.valor('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"debate","pontos":50}') ->> 'id'$q$, r));
  perform pg_temp.registra('F2 · gestor lança +50 por conduzir debate', txt ~ '^[0-9a-f-]{36}$', txt);
  lan1 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  perform pg_temp.deve_falhar('F2 · lançamento manual negativo é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":-10}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de zero é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":0}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual acima de 1000 é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":5000}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de "presenca" é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"presenca","pontos":10}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de "livro_do_mes" é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"livro_do_mes","pontos":40}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de "desafio" é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"desafio","pontos":30}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de "indicar_livro" é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"indicar_livro","pontos":10}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento manual de "estorno" é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"estorno","pontos":10}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · lançamento para um gestor é recusado', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":10}')$q$, g)));
  perform pg_temp.deve_falhar('F2 · lançamento com campo não permitido (criado_por)', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":10,"criado_por":"%s"}')$q$, r, r)));
  perform pg_temp.deve_falhar('F2 · membro não lança pontos', pg_temp.tenta('authenticated', r, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":999}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · visitante não lança pontos', pg_temp.tenta('anon', null, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":999}')$q$, r)));
  -- amigo
  perform pg_temp.deve_falhar('F2 · "trazer amigo" sem informar o amigo', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30}')$q$, r)));
  perform pg_temp.deve_falhar('F2 · "trazer amigo": amigo que ainda não fez check-in (w)', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30,"amigo_id":"%s"}')$q$, r, w)));
  perform pg_temp.deve_falhar('F2 · "trazer amigo": o amigo não pode ser a própria pessoa', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30,"amigo_id":"%s"}')$q$, p, p)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30,"amigo_id":"%s"}')$q$, r, p));
  perform pg_temp.registra('F2 · "trazer amigo" com check-in do amigo (p) funciona: +30 para r',
    txt is null
    and exists (select 1 from public.lancamentos where membro_id = r and tipo = 'amigo' and pontos = 30 and amigo_id = p and referencia = 'amigo:' || p::text));
  perform pg_temp.deve_falhar('F2 · o MESMO amigo não rende pontos duas vezes (nem para outra pessoa)', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30,"amigo_id":"%s"}')$q$, q, p)));
  perform pg_temp.registra('F2 · outro amigo (s) rende pontos para q (+30)', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"amigo","pontos":30,"amigo_id":"%s"}')$q$, q, s)) is null);

  -- ---------------- estornar lançamento
  perform pg_temp.deve_falhar('F2 · membro não estorna lançamento', pg_temp.tenta('authenticated', r, format($q$select public.estornar_lancamento(%L)$q$, lan1)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.estornar_lancamento(%L, 'lançado por engano')$q$, lan1));
  perform pg_temp.registra('F2 · gestor estorna o lançamento de debate (+50 → -50, original permanece)',
    txt is null
    and exists (select 1 from public.lancamentos where id = lan1 and pontos = 50)
    and exists (select 1 from public.lancamentos where estorno_de = lan1 and pontos = -50));
  perform pg_temp.deve_falhar('F2 · estornar duas vezes o mesmo lançamento', pg_temp.tenta('authenticated', g, format($q$select public.estornar_lancamento(%L)$q$, lan1)));
  perform pg_temp.deve_falhar('F2 · estornar um estorno', pg_temp.tenta('authenticated', g, format($q$select public.estornar_lancamento((select id from public.lancamentos where estorno_de = %L))$q$, lan1)));
  perform pg_temp.deve_falhar('F2 · estornar presença direto (deve desfazer o check-in)', pg_temp.tenta('authenticated', g, format($q$select public.estornar_lancamento(%L)$q$, orig)));

  -- ---------------- ranking
  -- saldos esperados: q = 20 + 30 = 50 · r = 50 - 50 + 30 = 30 · p = 20 · s = 20 (p e s EMPATAM)
  perform pg_temp.deve_falhar('F2 · visitante não lê o ranking', pg_temp.tenta('anon', null, $q$select public.get_ranking('geral')$q$));
  perform pg_temp.deve_falhar('F2 · ranking com escopo inválido', pg_temp.tenta('authenticated', p, $q$select public.get_ranking('xyz')$q$));
  j := pg_temp.valor('authenticated', p, $q$select public.get_ranking('geral')::text$q$)::jsonb;
  perform pg_temp.registra('F2 · ranking geral: q 50 (1º), r 30 (2º), p e s empatados com 20 (3º)',
    (select string_agg((x -> 'membro' ->> 'id') || '=' || (x ->> 'pontos') || '@' || (x ->> 'posicao'), ',' order by x ->> 'posicao', x -> 'membro' ->> 'id')
       from jsonb_array_elements(j) x where (x -> 'membro' ->> 'id') in (q::text, r::text, p::text, s::text))
    = (select string_agg(z, ',' order by split_part(z, '@', 2), z) from unnest(array[q::text || '=50@1', r::text || '=30@2', p::text || '=20@3', s::text || '=20@3']) z));
  perform pg_temp.registra('F2 · gestores NÃO aparecem no ranking', not exists (select 1 from jsonb_array_elements(j) x where (x -> 'membro' ->> 'id') in (g::text, d4::text)));
  perform pg_temp.registra('F2 · ranking mostra só dados públicos (sem e-mail)', not exists (select 1 from jsonb_array_elements(j) x where x -> 'membro' ? 'email' or x -> 'membro' ? 'data_nascimento'));

  -- ---------------- temporadas
  perform pg_temp.deve_falhar('F2 · membro não cria temporada', pg_temp.tenta('authenticated', p, $q$select public.criar_temporada('{"nome":"X","inicio":"2030-01-01T00:00:00Z","fim":"2030-03-31T23:59:59Z"}')$q$));
  perform pg_temp.registra('F2 · sem temporada, ranking da temporada vem vazio', pg_temp.valor('authenticated', p, $q$select public.get_ranking('temporada')::text$q$) = '[]');
  txt := pg_temp.valor('authenticated', g, format($q$select public.criar_temporada(%L::jsonb) ->> 'id'$q$,
    jsonb_build_object('nome','Temporada de teste','inicio',now()-interval '30 days','fim',now()+interval '30 days',
      'premios', jsonb_build_array(jsonb_build_object('posicoes','1º lugar','premio','Peça da coleção'), jsonb_build_object('posicoes','Top 10','premio','Selo')))::text));
  perform pg_temp.registra('F2 · gestor cria a temporada (com 2 prêmios)', txt ~ '^[0-9a-f-]{36}$', txt);
  temp1 := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
  perform pg_temp.deve_falhar('F2 · temporada que se sobrepõe a outra é bloqueada', pg_temp.tenta('authenticated', g, format($q$select public.criar_temporada(%L::jsonb)$q$,
    jsonb_build_object('nome','Sobreposta','inicio',now(),'fim',now()+interval '10 days')::text)));
  perform pg_temp.deve_falhar('F2 · temporada com fim antes do início', pg_temp.tenta('authenticated', g, $q$select public.criar_temporada('{"nome":"X","inicio":"2031-02-01T00:00:00Z","fim":"2031-01-01T00:00:00Z"}')$q$));
  perform pg_temp.registra('F2 · get_temporada: nome, 2 prêmios, não encerrada e ~30 dias restantes',
    pg_temp.valor('authenticated', p, $q$select concat_ws(',', x ->> 'nome', jsonb_array_length(x -> 'premios'), x ->> 'encerrada', ((x ->> 'dias_restantes')::int between 29 and 31)::text) from (select public.get_temporada() x) y$q$) = 'Temporada de teste,2,false,true');
  -- um lançamento ANTIGO (400 dias atrás, fora da temporada) conta no geral, mas não na temporada
  insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao, ocorrido_em) values (p, 100, 'outro', 'manual', 'Contribuição antiga (teste)', now() - interval '400 days') returning id into lan_antigo;
  txt := pg_temp.valor('authenticated', p, $q$select public.get_ranking('geral')::text$q$);
  perform pg_temp.registra('F2 · lançamento antigo: p tem 120 no GERAL e 20 na TEMPORADA',
    (select (x ->> 'pontos') from jsonb_array_elements(txt::jsonb) x where x -> 'membro' ->> 'id' = p::text) = '120'
    and (select (x ->> 'pontos') from jsonb_array_elements(pg_temp.valor('authenticated', p, $q$select public.get_ranking('temporada')::text$q$)::jsonb) x where x -> 'membro' ->> 'id' = p::text) = '20');
  txt := pg_temp.tenta('authenticated', g, format($q$select public.estornar_lancamento(%L, 'teste')$q$, lan_antigo));
  perform pg_temp.registra('F2 · estornar o lançamento antigo: o estorno herda a data e NÃO desconta da temporada atual',
    txt is null
    and (select (x ->> 'pontos') from jsonb_array_elements(pg_temp.valor('authenticated', p, $q$select public.get_ranking('geral')::text$q$)::jsonb) x where x -> 'membro' ->> 'id' = p::text) = '20'
    and (select (x ->> 'pontos') from jsonb_array_elements(pg_temp.valor('authenticated', p, $q$select public.get_ranking('temporada')::text$q$)::jsonb) x where x -> 'membro' ->> 'id' = p::text) = '20');

  -- ---------------- encerrar temporada (retrato final) e prêmios
  perform pg_temp.deve_falhar('F2 · membro não encerra temporada', pg_temp.tenta('authenticated', p, format($q$select public.encerrar_temporada(%L, true)$q$, temp1)));
  perform pg_temp.deve_falhar('F2 · não encerra antes do fim sem confirmar o encerramento antecipado', pg_temp.tenta('authenticated', g, format($q$select public.encerrar_temporada(%L)$q$, temp1)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.encerrar_temporada(%L, true)$q$, temp1));
  perform pg_temp.registra('F2 · gestor encerra (antecipado) e o retrato é gravado',
    txt is null
    and (select encerrada_em is not null and fim <= now() from public.temporadas where id = temp1)
    and (select count(*) from public.resultados_temporada where temporada_id = temp1) >= 4);
  perform pg_temp.registra('F2 · retrato: q em 1º com 50, r 2º com 30, p e s empatados em 3º com 20',
    (select string_agg(membro_id::text || '=' || pontos || '@' || posicao, ',' order by posicao, membro_id::text) from public.resultados_temporada where temporada_id = temp1 and membro_id in (q, r, p, s))
    = (select string_agg(z, ',' order by split_part(z, '@', 2), z) from unnest(array[q::text || '=50@1', r::text || '=30@2', p::text || '=20@3', s::text || '=20@3']) z));
  perform pg_temp.registra('F2 · retrato só tem MEMBROS (nenhum gestor) com pontos positivos',
    not exists (select 1 from public.resultados_temporada r join public.membros m on m.id = r.membro_id where r.temporada_id = temp1 and (m.papel <> 'membro' or r.pontos <= 0)));
  perform pg_temp.deve_falhar('F2 · temporada já encerrada não encerra de novo', pg_temp.tenta('authenticated', g, format($q$select public.encerrar_temporada(%L, true)$q$, temp1)));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco altera o retrato (trigger)', pg_temp.tenta('postgres', null, $q$update public.resultados_temporada set pontos = 999$q$));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco apaga o retrato (trigger)', pg_temp.tenta('postgres', null, $q$delete from public.resultados_temporada$q$));
  perform pg_temp.deve_falhar('F2 · NEM o dono do banco dá TRUNCATE no retrato (trigger)', pg_temp.tenta('postgres', null, 'truncate public.resultados_temporada'));
  perform pg_temp.deve_falhar('F2 · membro não escreve no retrato', pg_temp.tenta('authenticated', p, format($q$insert into public.resultados_temporada (temporada_id, membro_id, posicao, pontos) values (%L, %L, 1, 9999)$q$, temp1, p)));
  txt := pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos('{"membro_id":"%s","tipo":"outro","pontos":500}')$q$, p));
  perform pg_temp.registra('F2 · lançamento DEPOIS do encerramento não muda o retrato (mas muda o ranking geral)',
    txt is null
    and (select pontos from public.resultados_temporada where temporada_id = temp1 and membro_id = p) = 20
    and (select (x ->> 'pontos') from jsonb_array_elements(pg_temp.valor('authenticated', p, $q$select public.get_ranking('geral')::text$q$)::jsonb) x where x -> 'membro' ->> 'id' = p::text) = '520');
  perform pg_temp.registra('F2 · membro lê o resultado final da temporada', pg_temp.valor('authenticated', p, format($q$select (jsonb_array_length(public.get_resultados_temporada(%L)) >= 4)::text$q$, temp1)) = 'true');
  perform pg_temp.deve_falhar('F2 · visitante não lê resultados', pg_temp.tenta('anon', null, format($q$select public.get_resultados_temporada(%L)$q$, temp1)));
  select id into res_q from public.resultados_temporada where temporada_id = temp1 and membro_id = q;
  perform pg_temp.deve_falhar('F2 · membro não marca prêmio como entregue', pg_temp.tenta('authenticated', q, format($q$select public.marcar_premio_entregue(%L, 'Peça da coleção')$q$, res_q)));
  perform pg_temp.registra('F2 · gestor registra a entrega do prêmio', pg_temp.tenta('authenticated', g, format($q$select public.marcar_premio_entregue(%L, 'Peça da coleção', 'Entregue no encontro')$q$, res_q)) is null);
  perform pg_temp.deve_falhar('F2 · prêmio já entregue não é marcado de novo', pg_temp.tenta('authenticated', g, format($q$select public.marcar_premio_entregue(%L, 'Peça da coleção')$q$, res_q)));
  perform pg_temp.registra('F2 · só o vencedor (q) e os gestores veem a entrega do prêmio',
    pg_temp.valor('authenticated', q, 'select count(*)::text from public.premios_entregues') = '1'
    and pg_temp.valor('authenticated', p, 'select count(*)::text from public.premios_entregues') = '0'
    and pg_temp.valor('authenticated', g, 'select count(*)::text from public.premios_entregues') = '1');
  perform pg_temp.deve_falhar('F2 · membro não escreve em premios_entregues', pg_temp.tenta('authenticated', q, format($q$insert into public.premios_entregues (resultado_id, premio, entregue_por) values (%L, 'x', %L)$q$, res_q, q)));
  perform pg_temp.registra('F2 · depois de encerrada, get_temporada mostra a temporada como encerrada', pg_temp.valor('authenticated', p, $q$select (public.get_temporada() ->> 'encerrada')$q$) = 'true');

  -- ---------------- conta excluída: some do ranking, mas os lançamentos ficam
  txt := pg_temp.tenta('authenticated', s, 'select public.excluir_minha_conta()');
  perform pg_temp.registra('F2 · s exclui a conta: some do ranking, mas os lançamentos permanecem',
    txt is null
    and not exists (select 1 from jsonb_array_elements(pg_temp.valor('authenticated', p, $q$select public.get_ranking('geral')::text$q$)::jsonb) x where x -> 'membro' ->> 'id' = s::text)
    and (select count(*) from public.lancamentos where membro_id = s) = 1
    and exists (select 1 from public.resultados_temporada where temporada_id = temp1 and membro_id = s));
  perform pg_temp.registra('F2 · tabelas da fase 2 com RLS e sem privilégio de escrita para o navegador',
    (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0
    and (select count(*) from information_schema.role_table_grants where grantee in ('anon', 'authenticated') and table_schema = 'public' and privilege_type <> 'SELECT' and grantee = 'authenticated') = 0);

  -- ================================================================ RELATÓRIO
  select count(*), count(*) filter (where ok), count(*) filter (where not ok) into total, passou, falhou from pg_temp.resultado_testes;
  select string_agg(case when ok then '  ✔ ' || descricao else '  ✘ ' || descricao || '  →  ' || coalesce(detalhe, '') end, E'\n' order by ordem) into relatorio from pg_temp.resultado_testes;
  raise exception E'\n===== RESULTADO: % testes · % OK · % FALHARAM =====\n(este "erro" é proposital: ele desfaz tudo o que o teste criou)\n\n%', total, passou, falhou, relatorio;
end
$teste$;
