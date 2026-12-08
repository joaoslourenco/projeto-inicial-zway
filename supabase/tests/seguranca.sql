-- =====================================================================================
-- TESTES DE SEGURANÇA (acumulativo: cada fase acrescenta os seus testes ao final do bloco DO)
-- Cobertura atual: FASE 1 (cadastro por convite, menores, promotores, perfil, permissões, auditoria).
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
-- Convite GERAL cria o membro INATIVO (aguarda ativação). Para os testes de comportamento, `cadastra` já ativa o acesso
-- (plano completo) logo após o cadastro, como se um gestor tivesse ativado. Use p_ativar = false para testar o inativo.
create or replace function pg_temp.cadastra(p_id uuid, p_email text, p_meta jsonb, p_criado timestamptz default now(), p_ativar boolean default true) returns text
language plpgsql as $$
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role, created_at, updated_at)
  values (p_id, p_email, p_meta, 'authenticated', 'authenticated', p_criado, p_criado);
  if p_ativar then
    update public.acessos set status = 'ativo', plano = 'completo' where membro_id = p_id;
  end if;
  return null;
exception when others then
  return sqlerrm;
end $$;

create or replace function pg_temp.meta(p_codigo text, p_nasc date, p_extra jsonb default '{}'::jsonb) returns jsonb
language sql as $$
  select jsonb_build_object('nome', 'Pessoa Teste', 'codigo_convite', p_codigo, 'data_nascimento', p_nasc) || p_extra
$$;

-- Pré-cadastro como VISITANTE (anon). NULL = deu certo.
create or replace function pg_temp.dados_pre(p_email text, p_nasc date, p_extra jsonb default '{}'::jsonb) returns jsonb
language sql as $$
  select jsonb_build_object('nome', 'Pessoa Pre', 'email', p_email, 'whatsapp', '(11) 99999-8888', 'data_nascimento', p_nasc,
    'plano_interesse', 'completo', 'aceite_privacidade', true, 'aceite_contato', true, 'tempo_preenchimento_ms', 10000) || p_extra
$$;
create or replace function pg_temp.pre(p_dados jsonb) returns text
language sql as $$ select pg_temp.tenta('anon', null, format('select public.pre_cadastrar(%L::jsonb)', p_dados)) $$;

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
  pc1 uuid; pc2 uuid; pc3 uuid; pc4 uuid; cod1 text; cod2 text; cod3 text; cod4 text;
  novo_cod text;
  n integer; txt text;
  relatorio text; total integer; passou integer; falhou integer;
begin
  -- TRAVA DE SEGURANÇA: este teste cria, apaga e dá TRUNCATE em dados de teste. Só roda com o banco SEM dados reais.
  if (select count(*) from public.membros) + (select count(*) from auth.users) + (select count(*) from public.convites)
     + (select count(*) from public.pre_cadastros) + (select count(*) from public.eventos) + (select count(*) from public.lancamentos)
     + (select count(*) from public.acessos) + (select count(*) from public.auditoria_gestao) > 0 then
    raise exception 'TESTE RECUSADO: o banco já tem dados reais (membros, convites, pré-cadastros, eventos ou lançamentos). Rode este arquivo só em banco vazio ou local.';
  end if;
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

  -- ================================================================ PROMOTORES
  perform pg_temp.registra('Fase de promotores FECHADA (início vazio): ninguém ocupa vaga',
    (select count(*) from public.promotores) = 0);

  -- ================================================================ VISITANTE (anon)
  perform pg_temp.deve_falhar('Visitante não lê a tabela de membros', pg_temp.tenta('anon', null, 'select * from public.membros'));
  perform pg_temp.deve_falhar('Visitante não lê dados privados', pg_temp.tenta('anon', null, 'select * from public.membros_privado'));
  perform pg_temp.deve_falhar('Visitante não lê convites', pg_temp.tenta('anon', null, 'select * from public.convites'));
  perform pg_temp.deve_falhar('Visitante não lê promotores', pg_temp.tenta('anon', null, 'select * from public.promotores'));
  perform pg_temp.deve_falhar('Visitante não lê a auditoria', pg_temp.tenta('anon', null, 'select * from public.auditoria_gestao'));
  perform pg_temp.deve_falhar('Visitante não cria convite', pg_temp.tenta('anon', null, 'select public.criar_convite(5)'));
  perform pg_temp.deve_falhar('Visitante não promove ninguém a gestor', pg_temp.tenta('anon', null, $q$select interno.promover_a_gestor('a@t.com')$q$));
  perform pg_temp.deve_falhar('Visitante não edita perfil', pg_temp.tenta('anon', null, $q$select public.atualizar_meu_perfil('{"nome":"Hacker"}')$q$));
  perform pg_temp.registra('Visitante vê SÓ preenchidas e total no contador',
    pg_temp.valor('anon', null, $q$select string_agg(k, ',' order by k) from jsonb_object_keys(public.contador_promotores()) k$q$) = 'preenchidas,total');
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
  perform pg_temp.deve_falhar('Membro não se marca como promotor (insert)', pg_temp.tenta('authenticated', a, format($q$insert into public.promotores (membro_id, numero_vaga) values (%L, 1)$q$, a)));
  perform pg_temp.deve_falhar('Membro não altera promotores (update)', pg_temp.tenta('authenticated', a, $q$update public.promotores set numero_vaga = 1$q$));
  perform pg_temp.deve_falhar('Membro não libera vaga de promotor', pg_temp.tenta('authenticated', a, format($q$select public.liberar_vaga_promotor(%L, 'teste')$q$, a)));
  perform pg_temp.deve_falhar('Membro não muda a configuração dos promotores', pg_temp.tenta('authenticated', a, $q$select public.salvar_config_promotores(now(), now() + interval '30 days', 999, now() + interval '90 days', 0)$q$));
  perform pg_temp.deve_falhar('Membro não altera config direto', pg_temp.tenta('authenticated', a, $q$update public.config_promotores set vagas_total = 999$q$));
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

  -- ================================================================ PROMOTORES: abrir a fase (limite de 2 vagas para o teste)
  perform pg_temp.deve_falhar('Gestor não aceita fim antes do início', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_promotores(now(), now() - interval '1 day', 2, now() + interval '90 days', 2)$q$));
  perform pg_temp.registra('Gestor abre a fase de promotores (2 vagas)',
    pg_temp.tenta('authenticated', g, $q$select public.salvar_config_promotores(now() - interval '1 hour', now() + interval '30 days', 2, now() + interval '90 days', 2)$q$) is null);
  -- As vagas seguem a ORDEM DO PRÉ-CADASTRO (feito pelo visitante), não a ordem do cadastro final.
  perform pg_temp.registra('Pré-cadastros 1, 2 e 3 recebidos (visitante)',
    pg_temp.pre(pg_temp.dados_pre('d1@t.com', adulto)) is null and pg_temp.pre(pg_temp.dados_pre('d2@t.com', adulto)) is null
    and pg_temp.pre(pg_temp.dados_pre('d3@t.com', adulto)) is null);
  select id into pc1 from public.pre_cadastros where email = 'd1@t.com';
  select id into pc2 from public.pre_cadastros where email = 'd2@t.com';
  select id into pc3 from public.pre_cadastros where email = 'd3@t.com';
  perform pg_temp.deve_falhar('Gestor não pula a fila: ativar o 2º com o 1º ainda não ativado',
    pg_temp.tenta('authenticated', g, format($q$select public.ativar_pre_cadastro(%L, 'completo', true)$q$, pc2)));
  cod1 := pg_temp.valor('authenticated', g, format($q$select (public.ativar_pre_cadastro(%L, 'completo', true)) ->> 'codigo'$q$, pc1));
  cod2 := pg_temp.valor('authenticated', g, format($q$select (public.ativar_pre_cadastro(%L, 'completo', true)) ->> 'codigo'$q$, pc2));
  cod3 := pg_temp.valor('authenticated', g, format($q$select (public.ativar_pre_cadastro(%L, 'basico', false)) ->> 'codigo'$q$, pc3));
  perform pg_temp.registra('Ativação gerou os 3 convites individuais', cod1 ~ '^[0-9A-F]{4}-' and cod2 ~ '^[0-9A-F]{4}-' and cod3 ~ '^[0-9A-F]{4}-', coalesce(cod1, '') || coalesce(cod3, ''));
  perform pg_temp.registra('Cadastro 1 com convite individual', pg_temp.cadastra(d1, 'd1@t.com', pg_temp.meta(cod1, adulto), now(), false) is null);
  perform pg_temp.registra('Cadastro 2 com convite individual', pg_temp.cadastra(d2, 'd2@t.com', pg_temp.meta(cod2, adulto), now(), false) is null);
  perform pg_temp.registra('Cadastro 3 (3º da fila, vagas esgotadas) entra sem vaga de promotor', pg_temp.cadastra(d3, 'd3@t.com', pg_temp.meta(cod3, adulto), now(), false) is null);
  perform pg_temp.registra('Vagas dadas pela ORDEM DO PRÉ-CADASTRO: #1 e #2, e o 3º sem vaga',
    (select string_agg(numero_vaga::text, ',' order by numero_vaga) from public.promotores where liberada_em is null) = '1,2'
    and not exists (select 1 from public.promotores where membro_id = d3)
    and (select membro_id from public.promotores where numero_vaga = 1) = d1);
  perform pg_temp.registra('Contador público: 2 de 2', pg_temp.valor('anon', null, 'select public.contador_promotores()::text') like '%"preenchidas": 2%' and pg_temp.valor('anon', null, 'select public.contador_promotores()::text') like '%"total": 2%');
  perform pg_temp.deve_falhar('Gestor não reduz o total abaixo das vagas ocupadas', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_promotores(now() - interval '1 hour', now() + interval '30 days', 1, now() + interval '90 days', 2)$q$));

  -- exclusão de conta: a vaga NÃO é liberada sozinha
  perform pg_temp.registra('Promotor exclui a própria conta', pg_temp.tenta('authenticated', d1, 'select public.excluir_minha_conta()') is null);
  perform pg_temp.registra('Conta excluída: perfil anonimizado e inativo',
    (select nome = 'Ex-membro' and not ativo and anonimizado_em is not null and estuda_ou_faz = '' from public.membros where id = d1));
  perform pg_temp.registra('Conta excluída: dados privados apagados e login removido',
    not exists (select 1 from public.membros_privado where membro_id = d1) and not exists (select 1 from auth.users where id = d1));
  perform pg_temp.registra('Conta excluída: a vaga de promotor NÃO foi liberada automaticamente',
    exists (select 1 from public.promotores where membro_id = d1 and liberada_em is null)
    and pg_temp.valor('anon', null, 'select public.contador_promotores()::text') like '%"preenchidas": 2%');
  perform pg_temp.deve_falhar('Conta excluída não consegue mais agir (sessão antiga)', pg_temp.tenta('authenticated', d1, 'select public.atualizar_meu_perfil(''{"nome":"Volta"}'')'));

  -- gestor libera a vaga; ela volta a ficar disponível enquanto a fase está aberta
  perform pg_temp.deve_falhar('Liberar vaga exige motivo', pg_temp.tenta('authenticated', g, format($q$select public.liberar_vaga_promotor(%L, '')$q$, d1)));
  perform pg_temp.deve_falhar('Liberar vaga de quem não tem vaga', pg_temp.tenta('authenticated', g, format($q$select public.liberar_vaga_promotor(%L, 'teste de erro')$q$, d3)));
  perform pg_temp.registra('Gestor libera a vaga de quem excluiu a conta',
    pg_temp.valor('authenticated', g, format($q$select public.liberar_vaga_promotor(%L, 'Excluiu a conta')::text$q$, d1)) = '1');
  perform pg_temp.registra('Liberação ficou na auditoria com motivo',
    (select count(*) from public.auditoria_gestao where acao = 'liberar_vaga_promotor' and detalhes ->> 'motivo' = 'Excluiu a conta') = 1);
  perform pg_temp.registra('Contador público volta para 1 de 2', pg_temp.valor('anon', null, 'select public.contador_promotores()::text') like '%"preenchidas": 1%');
  perform pg_temp.pre(pg_temp.dados_pre('d4@t.com', adulto));
  select id into pc4 from public.pre_cadastros where email = 'd4@t.com';
  cod4 := pg_temp.valor('authenticated', g, format($q$select (public.ativar_pre_cadastro(%L, 'completo', true)) ->> 'codigo'$q$, pc4));
  txt := pg_temp.cadastra(d4, 'd4@t.com', pg_temp.meta(cod4, adulto));
  perform pg_temp.registra('Próximo da fila ocupa a vaga liberada (#1)', txt is null and (select numero_vaga from public.promotores where membro_id = d4 and liberada_em is null) = 1, coalesce(txt, ''));
  txt := interno.promover_a_gestor('d4@t.com');
  perform pg_temp.registra('Promover a gestor libera a vaga que a pessoa ocupava', txt like 'ok:%' and not exists (select 1 from public.promotores where membro_id = d4 and liberada_em is null), txt);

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

  -- =====================================================================================================
  -- PLANOS, CONTROLE DE ACESSO E PRÉ-CADASTRO
  -- =====================================================================================================
  declare
    bas uuid := gen_random_uuid(); ina uuid := gen_random_uuid(); ina2 uuid := gen_random_uuid(); ind uuid := gen_random_uuid();
    evp uuid; evo uuid; pci uuid; po1 uuid; po2 uuid; po3 uuid; codi text; r1 text; r2 text; lan_b uuid; n_antes integer; j2 jsonb;
    ok_msg text;
  begin
    -- ---------------------------------------------------------------- preparação
    perform pg_temp.cadastra(bas, 'bas@t.com', pg_temp.meta('TESTE-CONV-0001', adulto));
    update public.acessos set plano = 'basico' where membro_id = bas;
    perform pg_temp.cadastra(ina, 'ina@t.com', pg_temp.meta('TESTE-CONV-0001', adulto), now(), false);
    perform pg_temp.cadastra(ina2, 'ina2@t.com', pg_temp.meta('TESTE-CONV-0001', adulto), now(), false);
    txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Presencial do plano','tipo','debate','online',false,'local','Rua Secreta 123','descricao','Detalhe interno','inicio',now()+interval '2 days','fim',now()+interval '2 days 2 hours','pontos',20)::text));
    evp := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
    txt := pg_temp.valor('authenticated', g, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','Online do plano','tipo','palestra','online',true,'inicio',now()+interval '4 days','fim',now()+interval '4 days 1 hour','pontos',10)::text));
    evo := case when txt ~ '^[0-9a-f-]{36}$' then txt::uuid end;
    perform pg_temp.registra('Eventos de teste criados (presencial e online)', evp is not null and evo is not null, coalesce(txt, ''));

    -- ---------------------------------------------------------------- acesso nasce certo
    perform pg_temp.registra('Cadastro por convite GERAL nasce com acesso INATIVO (plano básico)',
      (select status || '/' || plano || '/' || origem from public.acessos where membro_id = ina) = 'inativo/basico/convite_geral');
    perform pg_temp.registra('Acesso inativo desde o cadastro: nada de plano efetivo', interno.plano_efetivo(ina) is null);

    -- ---------------------------------------------------------------- MEMBRO INATIVO: sem acesso à área, dados preservados
    perform pg_temp.deve_falhar('Inativo não lista eventos', pg_temp.tenta('authenticated', ina, 'select public.get_eventos()'));
    perform pg_temp.deve_falhar('Inativo não vê o ranking', pg_temp.tenta('authenticated', ina, 'select public.get_ranking()'));
    perform pg_temp.deve_falhar('Inativo não edita o perfil', pg_temp.tenta('authenticated', ina, 'select public.atualizar_meu_perfil(''{"nome":"Novo Nome"}'')'));
    perform pg_temp.deve_falhar('Inativo não confirma presença', pg_temp.tenta('authenticated', ina, format('select public.confirmar_presenca(%L)', evo)));
    perform pg_temp.registra('Inativo não lê membros pela API (RLS devolve 0 linhas)', pg_temp.valor('authenticated', ina, 'select count(*)::text from public.membros') = '0');
    perform pg_temp.registra('Inativo não lê config da plataforma nem temporadas (0 linhas)',
      pg_temp.valor('authenticated', ina, 'select (select count(*) from public.config_plataforma) + (select count(*) from public.temporadas) + (select count(*) from public.config_promotores)') = '0');
    perform pg_temp.registra('Inativo consegue ver a própria situação (meu_acesso) com mensagem clara',
      pg_temp.valor('authenticated', ina, 'select public.meu_acesso()::text') like '%"status": "inativo"%'
      and pg_temp.valor('authenticated', ina, 'select public.meu_acesso()::text') like '%inativo%Seus dados e seu histórico estão guardados%');
    perform pg_temp.registra('Inativo ainda pode excluir a própria conta (LGPD)', pg_temp.tenta('authenticated', ina2, 'select public.excluir_minha_conta()') is null);

    -- ---------------------------------------------------------------- PLANO BÁSICO: só online
    perform pg_temp.deve_falhar('Básico NÃO confirma evento presencial', pg_temp.tenta('authenticated', bas, format('select public.confirmar_presenca(%L)', evp)));
    perform pg_temp.registra('Mensagem do bloqueio fala em upgrade para o plano Completo',
      pg_temp.tenta('authenticated', bas, format('select public.confirmar_presenca(%L)', evp)) like '%presencial%plano Completo%upgrade%');
    perform pg_temp.registra('Básico confirma evento online', pg_temp.tenta('authenticated', bas, format('select public.confirmar_presenca(%L)', evo)) is null);
    perform pg_temp.registra('Evento presencial chega TRANCADO ao Básico (título e data, sem local, descrição nem vagas)',
      (pg_temp.valor('authenticated', bas, format($q$select (public.get_evento(%L)) ->> 'bloqueado'$q$, evp)) = 'true')
      and pg_temp.valor('authenticated', bas, format($q$select ((public.get_evento(%L)) ? 'local')::text$q$, evp)) = 'false'
      and pg_temp.valor('authenticated', bas, format($q$select ((public.get_evento(%L)) ? 'descricao')::text$q$, evp)) = 'false'
      and pg_temp.valor('authenticated', bas, format($q$select ((public.get_evento(%L)) ? 'titulo')::text$q$, evp)) = 'true'
      and pg_temp.valor('authenticated', bas, format($q$select public.get_evento(%L)::text$q$, evp)) not like '%Rua Secreta%');
    perform pg_temp.registra('get_eventos entrega o presencial trancado ao Básico (sem o endereço)',
      pg_temp.valor('authenticated', bas, 'select public.get_eventos()::text') not like '%Rua Secreta%'
      and pg_temp.valor('authenticated', bas, 'select public.get_eventos()::text') like '%"bloqueado": true%');
    perform pg_temp.registra('Básico NÃO lê a tabela eventos direto pela API (RLS: 0 linhas)', pg_temp.valor('authenticated', bas, 'select count(*)::text from public.eventos') = '0');
    perform pg_temp.registra('Completo vê o presencial com todos os detalhes',
      pg_temp.valor('authenticated', a, format($q$select public.get_evento(%L)::text$q$, evp)) like '%Rua Secreta 123%');
    begin
      insert into public.presencas (evento_id, membro_id, status) values (evp, bas, 'confirmado');
      perform pg_temp.registra('TRAVA NO BANCO: insert direto de presença do Básico em presencial é barrado', false, 'o insert funcionou');
    exception when others then
      perform pg_temp.registra('TRAVA NO BANCO: insert direto de presença do Básico em presencial é barrado', sqlerrm like '%plano Completo%', sqlerrm);
    end;
    perform pg_temp.deve_falhar('Gestor não faz check-in de Básico em evento presencial', pg_temp.tenta('authenticated', g, format('select public.fazer_checkin(%L, %L)', evp, bas)));
    perform pg_temp.registra('Gestor faz check-in de Básico em evento online', pg_temp.tenta('authenticated', g, format('select public.fazer_checkin(%L, %L)', evo, bas)) is null);
    perform pg_temp.registra('Completo confirma o presencial', pg_temp.tenta('authenticated', a, format('select public.confirmar_presenca(%L)', evp)) is null);

    -- ---------------------------------------------------------------- membro tentando mudar o PRÓPRIO plano/status
    perform pg_temp.deve_falhar('Membro não muda o próprio plano (update direto)', pg_temp.tenta('authenticated', bas, 'update public.acessos set plano = ''completo'''));
    perform pg_temp.deve_falhar('Membro não muda o próprio status (update direto)', pg_temp.tenta('authenticated', ina, 'update public.acessos set status = ''ativo'''));
    perform pg_temp.deve_falhar('Membro não cria acesso para si (insert direto)', pg_temp.tenta('authenticated', ina, format('insert into public.acessos (membro_id, plano, status) values (%L, ''completo'', ''ativo'')', ina)));
    perform pg_temp.deve_falhar('Membro não muda o plano pela função de gestão', pg_temp.tenta('authenticated', bas, format($q$select public.definir_acesso(%L, '{"plano":"completo"}')$q$, bas)));
    perform pg_temp.deve_falhar('Inativo não se reativa pela função de gestão', pg_temp.tenta('authenticated', ina, format($q$select public.definir_acesso(%L, '{"status":"ativo"}')$q$, ina)));
    perform pg_temp.deve_falhar('Membro não tenta plano/status pelo próprio perfil', pg_temp.tenta('authenticated', bas, 'select public.atualizar_meu_perfil(''{"plano":"completo"}'')'));
    perform pg_temp.deve_falhar('Membro não tenta status pelo próprio perfil', pg_temp.tenta('authenticated', bas, 'select public.atualizar_meu_perfil(''{"status":"ativo"}'')'));
    perform pg_temp.deve_falhar('Membro não lê a tabela de acessos (nem a própria linha, com dados de gateway)', (select case when pg_temp.valor('authenticated', bas, 'select count(*)::text from public.acessos') = '0' then 'ok' end));
    perform pg_temp.deve_falhar('Membro não edita planos (preços e descontos)', pg_temp.tenta('authenticated', bas, 'select public.salvar_plano(''completo'', ''{"preco_centavos":1}'')'));
    perform pg_temp.deve_falhar('Membro não edita planos (update direto)', pg_temp.tenta('authenticated', bas, 'update public.planos set preco_centavos = 1'));
    perform pg_temp.deve_falhar('Membro não edita a configuração de acesso', pg_temp.tenta('authenticated', bas, 'select public.salvar_config_acesso(''{"desconto_promotor_pct":0}'')'));
    perform pg_temp.deve_falhar('Membro não define preço de evento', pg_temp.tenta('authenticated', bas, format('select public.definir_preco_evento(%L, 1)', evo)));
    perform pg_temp.deve_falhar('Membro não lista acessos', pg_temp.tenta('authenticated', bas, 'select public.listar_acessos()'));
    perform pg_temp.deve_falhar('Membro não aplica fim de teste', pg_temp.tenta('authenticated', bas, 'select public.aplicar_fim_de_teste()'));
    perform pg_temp.deve_falhar('Comandos admin_* não são do navegador (membro)', pg_temp.tenta('authenticated', bas, 'select interno.admin_listar_acessos()'));
    perform pg_temp.deve_falhar('Comandos admin_* não são do navegador (visitante)', pg_temp.tenta('anon', null, 'select interno.admin_listar_pre_cadastros()'));
    perform pg_temp.registra('Membro lê a tabela de planos (catálogo, sem dado pessoal)', pg_temp.valor('authenticated', bas, 'select count(*)::text from public.planos') = '2');

    -- ---------------------------------------------------------------- VISITANTE x pré-cadastros
    perform pg_temp.deve_falhar('Visitante não lê pré-cadastros', pg_temp.tenta('anon', null, 'select * from public.pre_cadastros'));
    perform pg_temp.deve_falhar('Visitante não lê tentativas de pré-cadastro', pg_temp.tenta('anon', null, 'select * from public.pre_cadastro_tentativas'));
    perform pg_temp.deve_falhar('Visitante não escreve em pré-cadastros (insert direto)', pg_temp.tenta('anon', null, 'insert into public.pre_cadastros (nome, email, plano_interesse) values (''x'', ''x@x.com'', ''basico'')'));
    perform pg_temp.deve_falhar('Visitante não lê acessos nem planos nem config', pg_temp.tenta('anon', null, 'select (select count(*) from public.acessos) + (select count(*) from public.planos) + (select count(*) from public.config_acesso)'));
    perform pg_temp.deve_falhar('Visitante não lista pré-cadastros pela função', pg_temp.tenta('anon', null, 'select public.listar_pre_cadastros()'));
    perform pg_temp.deve_falhar('Visitante não ativa pré-cadastro', pg_temp.tenta('anon', null, format('select public.ativar_pre_cadastro(%L, ''completo'')', pc1)));
    perform pg_temp.deve_falhar('Membro (logado, não gestor) não lê pré-cadastros', (select case when pg_temp.valor('authenticated', a, 'select count(*)::text from public.pre_cadastros') = '0' then 'ok' end));
    perform pg_temp.deve_falhar('Membro não lista pré-cadastros pela função', pg_temp.tenta('authenticated', a, 'select public.listar_pre_cadastros()'));
    perform pg_temp.deve_falhar('Membro não ativa pré-cadastro', pg_temp.tenta('authenticated', a, format('select public.ativar_pre_cadastro(%L, ''completo'')', pc1)));
    perform pg_temp.deve_falhar('Membro não descarta pré-cadastro', pg_temp.tenta('authenticated', a, format('select public.descartar_pre_cadastro(%L, ''teste'')', pc1)));
    perform pg_temp.registra('Gestor lê os pré-cadastros', (pg_temp.valor('authenticated', g, 'select jsonb_array_length(public.listar_pre_cadastros())::text'))::integer >= 4);
    perform pg_temp.registra('Visitante só enxerga números: lp_status (aberto, fecha_em, vagas_total, vagas_restantes)',
      pg_temp.valor('anon', null, $q$select string_agg(k, ',' order by k) from jsonb_object_keys(public.lp_status()) k$q$) = 'aberto,fecha_em,vagas_restantes,vagas_total');

    -- ---------------------------------------------------------------- CONVITE INDIVIDUAL (preso ao e-mail, uso único)
    perform pg_temp.pre(pg_temp.dados_pre('ind@t.com', adulto));
    select id into pci from public.pre_cadastros where email = 'ind@t.com';
    codi := pg_temp.valor('authenticated', g, format($q$select (public.ativar_pre_cadastro(%L, 'completo', true)) ->> 'codigo'$q$, pci));
    perform pg_temp.registra('Convite individual gerado e pré-cadastro virou "convidado"', codi ~ '^[0-9A-F]{4}-' and (select status from public.pre_cadastros where id = pci) = 'convidado', coalesce(codi, ''));
    perform pg_temp.deve_falhar('Convite individual NÃO serve para outro e-mail', pg_temp.cadastra(gen_random_uuid(), 'outro@t.com', pg_temp.meta(codi, adulto), now(), false));
    perform pg_temp.registra('Convite individual com o e-mail certo funciona', pg_temp.cadastra(ind, 'ind@t.com', pg_temp.meta(codi, adulto), now(), false) is null);
    perform pg_temp.registra('Acesso nasceu ATIVO, plano completo, com teste até a data configurada, origem pré-cadastro',
      (select status = 'ativo' and plano = 'completo' and origem = 'pre_cadastro' and teste_completo_ate = (select teste_padrao_ate from public.config_acesso)
              and assinatura_status = 'teste' from public.acessos where membro_id = ind));
    perform pg_temp.registra('Pré-cadastro virou "concluido" e ligado ao membro', (select status = 'concluido' and membro_id = ind from public.pre_cadastros where id = pci));
    perform pg_temp.deve_falhar('Convite individual é de uso único', pg_temp.cadastra(gen_random_uuid(), 'ind@t.com', pg_temp.meta(codi, adulto), now(), false));
    perform pg_temp.deve_falhar('Gestor não ativa quem já concluiu o cadastro', pg_temp.tenta('authenticated', g, format('select public.ativar_pre_cadastro(%L, ''completo'')', pci)));
    perform pg_temp.deve_falhar('Gestor não descarta quem já concluiu o cadastro', pg_temp.tenta('authenticated', g, format('select public.descartar_pre_cadastro(%L, ''motivo teste'')', pci)));

    -- ---------------------------------------------------------------- ORDEM DAS VAGAS: não pula sem descartar
    perform pg_temp.registra('Gestor amplia as vagas para 5 (para testar a fila)',
      pg_temp.tenta('authenticated', g, $q$select public.salvar_config_promotores(now() - interval '1 hour', now() + interval '30 days', 5, now() + interval '90 days', 2)$q$) is null);
    perform pg_temp.pre(pg_temp.dados_pre('o1@t.com', adulto)); perform pg_temp.pre(pg_temp.dados_pre('o2@t.com', adulto)); perform pg_temp.pre(pg_temp.dados_pre('o3@t.com', adulto));
    select id into po1 from public.pre_cadastros where email = 'o1@t.com';
    select id into po2 from public.pre_cadastros where email = 'o2@t.com';
    select id into po3 from public.pre_cadastros where email = 'o3@t.com';
    perform pg_temp.registra('Posições na fila seguem a ordem do pré-cadastro (3, 4, 5)',
      interno.posicao_pre_cadastro(po1) = 3 and interno.posicao_pre_cadastro(po2) = 4 and interno.posicao_pre_cadastro(po3) = 5,
      interno.posicao_pre_cadastro(po1)::text || interno.posicao_pre_cadastro(po2)::text || interno.posicao_pre_cadastro(po3)::text);
    perform pg_temp.deve_falhar('Não se pula o 1º da fila: ativar o 2º (o1 ainda "novo")', pg_temp.tenta('authenticated', g, format('select public.ativar_pre_cadastro(%L, ''completo'')', po2)));
    perform pg_temp.deve_falhar('Descartar exige motivo', pg_temp.tenta('authenticated', g, format($q$select public.descartar_pre_cadastro(%L, '')$q$, po1)));
    perform pg_temp.registra('Gestor descarta o 1º com motivo', pg_temp.tenta('authenticated', g, format($q$select public.descartar_pre_cadastro(%L, 'Não respondeu ao contato')$q$, po1)) is null);
    perform pg_temp.registra('Descarte ficou na auditoria com o motivo',
      (select count(*) from public.auditoria_gestao where acao = 'descartar_pre_cadastro' and detalhes ->> 'motivo' = 'Não respondeu ao contato') = 1);
    perform pg_temp.registra('Com o 1º descartado, o 2º sobe na fila e pode ser ativado', interno.posicao_pre_cadastro(po2) = 3
      and pg_temp.tenta('authenticated', g, format('select public.ativar_pre_cadastro(%L, ''basico'', false)', po2)) is null);
    txt := pg_temp.pre(pg_temp.dados_pre('o1@t.com', adulto));
    perform pg_temp.registra('Descartado libera o e-mail para um novo pré-cadastro (vai para o fim da fila)',
      txt is null and (select ordem from public.pre_cadastros where email = 'o1@t.com' and status = 'novo') > (select ordem from public.pre_cadastros where id = po3), coalesce(txt, ''));
    j2 := pg_temp.valor('anon', null, 'select public.lp_status()::text')::jsonb;
    perform pg_temp.registra('lp_status e contador batem (restantes = total - preenchidas)',
      (j2 ->> 'vagas_restantes')::integer = (pg_temp.valor('anon', null, $q$select (public.contador_promotores() ->> 'total')::integer - (public.contador_promotores() ->> 'preenchidas')::integer$q$))::integer
      and (j2 ->> 'aberto')::boolean, j2::text);

    -- ---------------------------------------------------------------- VALIDAÇÕES do pré-cadastro (visitante)
    n_antes := (select count(*) from public.pre_cadastros);
    perform pg_temp.registra('Honeypot preenchido: resposta de "sucesso", mas NADA é gravado',
      pg_temp.valor('anon', null, format('select public.pre_cadastrar(%L::jsonb)::text', pg_temp.dados_pre('hp@t.com', adulto, '{"website":"http://spam"}'))) like '%"ok": true%'
      and not exists (select 1 from public.pre_cadastros where email = 'hp@t.com'));
    perform pg_temp.registra('Formulário enviado rápido demais: "sucesso" falso, nada gravado',
      pg_temp.valor('anon', null, format('select public.pre_cadastrar(%L::jsonb)::text', pg_temp.dados_pre('rapido@t.com', adulto, '{"tempo_preenchimento_ms":100}'))) like '%"ok": true%'
      and not exists (select 1 from public.pre_cadastros where email = 'rapido@t.com'));
    perform pg_temp.deve_falhar('Pré-cadastro com e-mail inválido', pg_temp.pre(pg_temp.dados_pre('naoeumemail', adulto)));
    perform pg_temp.deve_falhar('Pré-cadastro com WhatsApp inválido', pg_temp.pre(pg_temp.dados_pre('w@t.com', adulto, '{"whatsapp":"123"}')));
    perform pg_temp.deve_falhar('Pré-cadastro sem nome', pg_temp.pre(pg_temp.dados_pre('n@t.com', adulto, '{"nome":""}')));
    perform pg_temp.deve_falhar('Pré-cadastro sem data de nascimento', pg_temp.pre(pg_temp.dados_pre('dn@t.com', adulto, '{"data_nascimento":null}')));
    perform pg_temp.deve_falhar('Pré-cadastro de criança abaixo da idade mínima', pg_temp.pre(pg_temp.dados_pre('cr@t.com', crianca)));
    perform pg_temp.deve_falhar('Pré-cadastro de menor sem e-mail do responsável', pg_temp.pre(pg_temp.dados_pre('mn1@t.com', jovem, '{"responsavel_ciente":true}')));
    perform pg_temp.deve_falhar('Pré-cadastro de menor sem aceite do responsável', pg_temp.pre(pg_temp.dados_pre('mn2@t.com', jovem, '{"responsavel_email":"resp@t.com"}')));
    perform pg_temp.deve_falhar('Pré-cadastro de menor com o próprio e-mail como responsável', pg_temp.pre(pg_temp.dados_pre('mn3@t.com', jovem, '{"responsavel_email":"mn3@t.com","responsavel_ciente":true}')));
    perform pg_temp.deve_falhar('Pré-cadastro sem aceitar a política de privacidade', pg_temp.pre(pg_temp.dados_pre('pv@t.com', adulto, '{"aceite_privacidade":false}')));
    perform pg_temp.deve_falhar('Pré-cadastro sem autorizar contato', pg_temp.pre(pg_temp.dados_pre('ct@t.com', adulto, '{"aceite_contato":false}')));
    perform pg_temp.deve_falhar('Pré-cadastro com plano inexistente', pg_temp.pre(pg_temp.dados_pre('pl@t.com', adulto, '{"plano_interesse":"vip"}')));
    perform pg_temp.deve_falhar('Pré-cadastro com campo não permitido (ex.: status)', pg_temp.pre(pg_temp.dados_pre('cp@t.com', adulto, '{"status":"concluido"}')));
    perform pg_temp.registra('Nenhuma tentativa inválida gravou pré-cadastro', (select count(*) from public.pre_cadastros) = n_antes);
    txt := pg_temp.pre(pg_temp.dados_pre('menor@t.com', jovem, '{"responsavel_email":"RESP@T.com","responsavel_ciente":true}'));
    perform pg_temp.registra('Pré-cadastro de menor com responsável e aceite é aceito',
      txt is null
      and (select responsavel_email = 'resp@t.com' and responsavel_ciente_em is not null and whatsapp = '11999998888' from public.pre_cadastros where email = 'menor@t.com'));
    ok_msg := pg_temp.valor('anon', null, format('select public.pre_cadastrar(%L::jsonb)::text', pg_temp.dados_pre('rep@t.com', adulto)));
    perform pg_temp.registra('E-mail repetido: resposta IDÊNTICA à do pré-cadastro novo e nada duplicado',
      pg_temp.valor('anon', null, format('select public.pre_cadastrar(%L::jsonb)::text', pg_temp.dados_pre('rep@t.com', adulto))) = ok_msg
      and (select count(*) from public.pre_cadastros where email = 'rep@t.com') = 1, ok_msg);
    perform pg_temp.registra('E-mail de quem JÁ É MEMBRO: mesma resposta, sem revelar nada e sem gravar',
      pg_temp.valor('anon', null, format('select public.pre_cadastrar(%L::jsonb)::text', pg_temp.dados_pre('a@t.com', adulto))) = ok_msg
      and not exists (select 1 from public.pre_cadastros where email = 'a@t.com'));

    -- ---------------------------------------------------------------- limite por IP (só o hash do IP é guardado)
    update public.config_acesso set limite_pre_cadastro_ip_dia = 2;
    perform set_config('request.headers', '{"x-forwarded-for":"9.9.9.9, 10.0.0.1"}', true);
    r1 := pg_temp.pre(pg_temp.dados_pre('ip1@t.com', adulto)); r2 := pg_temp.pre(pg_temp.dados_pre('ip2@t.com', adulto));
    perform pg_temp.registra('Duas inscrições do mesmo IP passam', r1 is null and r2 is null, coalesce(r1, '') || coalesce(r2, ''));
    perform pg_temp.deve_falhar('A terceira do mesmo IP é barrada', pg_temp.pre(pg_temp.dados_pre('ip3@t.com', adulto)));
    perform pg_temp.registra('Mensagem do limite por IP é clara', pg_temp.pre(pg_temp.dados_pre('ip3@t.com', adulto)) like '%Muitas tentativas%', pg_temp.pre(pg_temp.dados_pre('ip3@t.com', adulto)));
    perform set_config('request.headers', '{"x-forwarded-for":"8.8.8.8"}', true);
    perform pg_temp.registra('Outro IP não é afetado', pg_temp.pre(pg_temp.dados_pre('ip3@t.com', adulto)) is null);
    perform pg_temp.registra('O IP NÃO fica guardado: só o hash (64 caracteres)',
      not exists (select 1 from public.pre_cadastros where ip_hash like '%9.9.9.9%' or ip_hash like '%8.8.8.8%')
      and not exists (select 1 from public.pre_cadastro_tentativas where ip_hash like '%9.9.9.9%')
      and exists (select 1 from public.pre_cadastros where ip_hash ~ '^[0-9a-f]{64}$'));
    perform set_config('request.headers', '', true);
    update public.config_acesso set limite_pre_cadastro_ip_dia = 5, limite_pre_cadastro_dia = 1;
    perform pg_temp.deve_falhar('Limite geral diário barra novas inscrições', pg_temp.pre(pg_temp.dados_pre('dia@t.com', adulto)));
    update public.config_acesso set limite_pre_cadastro_dia = 500;

    -- ---------------------------------------------------------------- fechamento automático pela data
    update public.config_promotores set cadastro_fim = now() - interval '1 hour';
    perform pg_temp.registra('Depois da data, o formulário recusa com mensagem clara', pg_temp.pre(pg_temp.dados_pre('tarde@t.com', adulto)) like '%encerradas%', coalesce(pg_temp.pre(pg_temp.dados_pre('tarde@t.com', adulto)), 'aceitou'));
    perform pg_temp.registra('lp_status mostra fechado', pg_temp.valor('anon', null, $q$select (public.lp_status() ->> 'aberto')$q$) = 'false');
    perform pg_temp.registra('Nada foi gravado depois do fechamento', not exists (select 1 from public.pre_cadastros where email = 'tarde@t.com'));

    -- ---------------------------------------------------------------- LGPD e retenção (anonimizar; 90 dias configuráveis)
    perform pg_temp.deve_falhar('Membro não anonimiza pré-cadastro', pg_temp.tenta('authenticated', a, format('select public.anonimizar_pre_cadastro(%L)', po3)));
    txt := pg_temp.tenta('authenticated', g, format('select public.anonimizar_pre_cadastro(%L)', po3));
    perform pg_temp.registra('Gestor anonimiza um pré-cadastro (pedido da pessoa)',
      txt is null
      and (select nome is null and email is null and whatsapp is null and data_nascimento is null and anonimizado_em is not null and status = 'descartado' from public.pre_cadastros where id = po3));
    update public.pre_cadastros set criado_em = now() - interval '200 days' where id = po2;
    update public.config_promotores set cadastro_fim = now() - interval '150 days';
    update public.config_acesso set retencao_pre_cadastro_dias = 90;
    perform pg_temp.deve_falhar('Membro não roda a limpeza de retenção', pg_temp.tenta('authenticated', a, 'select public.limpar_pre_cadastros()'));
    txt := pg_temp.valor('authenticated', g, 'select public.limpar_pre_cadastros()::text');
    perform pg_temp.registra('Limpeza de retenção anonimiza quem não converteu depois do prazo',
      (select anonimizado_em is not null and email is null from public.pre_cadastros where id = po2)
      and (select status = 'concluido' and anonimizado_em is null and email = 'ind@t.com' from public.pre_cadastros where id = pci), coalesce(txt, ''));
    update public.config_promotores set cadastro_fim = now() + interval '30 days';

    -- ---------------------------------------------------------------- plano efetivo, teste, desativação e reativação
    txt := pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, jsonb_build_object('teste_completo_ate', (now() + interval '1 day')::text))$q$, bas));
    perform pg_temp.registra('Antes do fim do teste o Básico com teste vale como Completo (plano efetivo)',
      txt is null and interno.plano_efetivo(bas) = 'completo', coalesce(txt, ''));
    perform pg_temp.registra('Durante o teste, o Básico confirma o presencial', pg_temp.tenta('authenticated', bas, format('select public.confirmar_presenca(%L)', evp)) is null);
    perform pg_temp.registra('Teste terminando aparece na lista do gestor',
      pg_temp.valor('authenticated', g, format($q$select (select x ->> 'teste_terminando' from jsonb_array_elements(public.listar_acessos()) x where x -> 'membro' ->> 'id' = %L)$q$, bas::text)) = 'true');
    update public.acessos set teste_completo_ate = now() - interval '1 second' where membro_id = bas;
    perform pg_temp.registra('Depois do fim do teste o plano efetivo volta a ser o contratado (Básico)', interno.plano_efetivo(bas) = 'basico');
    txt := pg_temp.valor('authenticated', g, 'select public.aplicar_fim_de_teste()::text');
    perform pg_temp.registra('Fim do teste: presença futura em presencial é cancelada (sem desativar ninguém)',
      (select status from public.presencas where evento_id = evp and membro_id = bas) = 'cancelado'
      and (select status from public.presencas where evento_id = evo and membro_id = bas) = 'confirmado'
      and (select status from public.acessos where membro_id = bas) = 'ativo', coalesce(txt, ''));

    -- downgrade do Completo para Básico cancela presença futura em presencial e anda a fila
    perform pg_temp.registra('Completo (a) tem presença confirmada no presencial', (select status from public.presencas where evento_id = evp and membro_id = a) = 'confirmado');
    perform pg_temp.deve_falhar('Rebaixar exige gestor', pg_temp.tenta('authenticated', a, format($q$select public.definir_acesso(%L, '{"plano":"basico"}')$q$, a)));
    j2 := pg_temp.valor('authenticated', g, format($q$select public.definir_acesso(%L, '{"plano":"basico"}')::text$q$, a))::jsonb;
    perform pg_temp.registra('Gestor rebaixa (a) para Básico: presença futura no presencial cancelada',
      (select status from public.presencas where evento_id = evp and membro_id = a) = 'cancelado' and (j2 ->> 'presencas_canceladas')::integer >= 1, j2::text);
    perform pg_temp.registra('Mudança de plano ficou na auditoria (antes/depois)',
      exists (select 1 from public.auditoria_gestao where acao = 'definir_acesso' and alvo_id = a::text and detalhes -> 'antes' ->> 'plano' = 'completo' and detalhes -> 'depois' ->> 'plano' = 'basico'));
    perform pg_temp.registra('Gestor devolve o plano Completo a (a)', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"plano":"completo"}')$q$, a)) is null);

    perform pg_temp.tenta('authenticated', ind, format('select public.confirmar_presenca(%L)', evp));
    perform pg_temp.registra('Completo (ind) tem presença futura no presencial antes de ser desativado', (select status from public.presencas where evento_id = evp and membro_id = ind) = 'confirmado');
    txt := pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"status":"inativo","motivo":"Pedido da pessoa"}')$q$, ind));
    perform pg_temp.registra('Desativar (ind) cancela a presença futura e anda a fila',
      txt is null
      and (select status from public.presencas where evento_id = evp and membro_id = ind) = 'cancelado');
    select count(*) into n_antes from public.lancamentos where membro_id = bas;
    perform pg_temp.deve_falhar('Desativar exige motivo', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"status":"inativo"}')$q$, bas)));
    perform pg_temp.registra('Gestor desativa o acesso com motivo', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"status":"inativo","motivo":"Mensalidade em atraso"}')$q$, bas)) is null);
    perform pg_temp.deve_falhar('Desativado não acessa mais a área', pg_temp.tenta('authenticated', bas, 'select public.get_eventos()'));
    perform pg_temp.registra('Desativação manteve o histórico (check-in e pontos continuam registrados)',
      (select checkin_em is not null from public.presencas where evento_id = evo and membro_id = bas)
      and (select count(*) from public.lancamentos where membro_id = bas) = n_antes and n_antes >= 1);
    perform pg_temp.registra('Inativo NÃO aparece no ranking (get_ranking dos outros e retrato da temporada)',
      not exists (select 1 from interno.ranking_linhas(null, null, true) where membro_id = bas)
      and pg_temp.valor('authenticated', a, 'select public.get_ranking(''geral'')::text') not like '%' || bas::text || '%');
    perform pg_temp.deve_falhar('Pontos novos não entram para inativo (lançamento manual)', pg_temp.tenta('authenticated', g, format($q$select public.lancar_pontos(jsonb_build_object('membro_id', %L, 'tipo', 'debate', 'pontos', 5))$q$, bas)));
    begin
      insert into public.lancamentos (membro_id, pontos, tipo, origem, descricao) values (bas, 5, 'outro', 'manual', 'direto');
      perform pg_temp.registra('TRAVA NO BANCO: lançamento positivo direto para inativo é barrado', false, 'o insert funcionou');
    exception when others then
      perform pg_temp.registra('TRAVA NO BANCO: lançamento positivo direto para inativo é barrado', sqlerrm like '%inativo%', sqlerrm);
    end;
    perform pg_temp.registra('Estorno continua possível mesmo com acesso inativo (desfazer check-in)',
      pg_temp.tenta('authenticated', g, format('select public.desfazer_checkin(%L, %L)', evo, bas)) is null);
    perform pg_temp.registra('Gestor reativa o acesso', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"status":"ativo","teste_completo_ate":null}')$q$, bas)) is null);
    perform pg_temp.registra('Reativado volta ao ranking e acessa a área',
      exists (select 1 from interno.ranking_linhas(null, null, false) where membro_id = bas)
      and pg_temp.tenta('authenticated', bas, 'select public.get_eventos()') is null);
    perform pg_temp.deve_falhar('Valores inválidos de acesso são recusados', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"plano":"vip"}')$q$, bas)));
    perform pg_temp.deve_falhar('Campo não permitido no acesso é recusado', pg_temp.tenta('authenticated', g, format($q$select public.definir_acesso(%L, '{"origem":"gestor"}')$q$, bas)));

    -- ---------------------------------------------------------------- preços e descontos (tudo configurável)
    txt := pg_temp.tenta('authenticated', g, $q$select public.salvar_plano('completo', '{"desconto_eventos_pct":10,"desconto_loja_pct":15,"preco_centavos":9900}')$q$);
    perform pg_temp.registra('Gestor configura descontos do plano Completo (eventos 10%, loja 15%) e o preço do plano em centavos',
      txt is null
      and (select preco_centavos = 9900 and desconto_eventos_pct = 10 and desconto_loja_pct = 15 from public.planos where slug = 'completo'));
    perform pg_temp.deve_falhar('Desconto acima de 100% é recusado', pg_temp.tenta('authenticated', g, $q$select public.salvar_plano('completo', '{"desconto_loja_pct":101}')$q$));
    perform pg_temp.deve_falhar('Preço negativo é recusado', pg_temp.tenta('authenticated', g, $q$select public.salvar_plano('completo', '{"preco_centavos":-5}')$q$));
    perform pg_temp.registra('Gestor define o preço de um evento', pg_temp.tenta('authenticated', g, format('select public.definir_preco_evento(%L, 10000)', evp)) is null);
    perform pg_temp.registra('Completo comum: desconto do plano (10%) no evento pago (preço final 9000)',
      pg_temp.valor('authenticated', a, format($q$select (public.get_evento(%L)) ->> 'preco_final_centavos'$q$, evp)) = '9000');
    perform pg_temp.registra('meu_desconto do Completo comum: eventos 10, loja 15, mensalidade 0, sem promotor',
      pg_temp.valor('authenticated', a, 'select public.meu_desconto()::text') like '%"loja_pct": 15%' and pg_temp.valor('authenticated', a, 'select public.meu_desconto()::text') like '%"mensalidade_pct": 0%'
      and pg_temp.valor('authenticated', a, 'select public.meu_desconto()::text') like '%"promotor": false%');
    perform pg_temp.registra('Promotor: 40% na mensalidade e vale o MAIOR (não soma) em loja e eventos',
      pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"eventos_pct": 40%' and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"loja_pct": 40%'
      and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"mensalidade_pct": 40%'
      and pg_temp.valor('authenticated', d2, format($q$select (public.get_evento(%L)) ->> 'preco_final_centavos'$q$, evp)) = '6000');
    perform pg_temp.registra('Se o desconto do plano passa o de promotor, vale o do plano (maior, sem somar)',
      pg_temp.tenta('authenticated', g, $q$select public.salvar_plano('completo', '{"desconto_loja_pct":60}')$q$) is null
      and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"loja_pct": 60%');
    perform pg_temp.tenta('authenticated', g, $q$select public.salvar_plano('completo', '{"desconto_loja_pct":15}')$q$);
    perform pg_temp.registra('Básico não tem desconto de plano na loja nem em eventos', pg_temp.valor('authenticated', bas, 'select public.meu_desconto()::text') like '%"loja_pct": 0%' and pg_temp.valor('authenticated', bas, 'select public.meu_desconto()::text') like '%"eventos_pct": 0%');
    perform pg_temp.registra('Gestor muda o desconto de promotor por configuração (sem tocar no código)',
      pg_temp.tenta('authenticated', g, $q$select public.salvar_config_acesso('{"desconto_promotor_pct":50}')$q$) is null
      and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"mensalidade_pct": 50%');
    perform pg_temp.tenta('authenticated', g, $q$select public.salvar_config_acesso('{"desconto_promotor_pct":40}')$q$);
    perform pg_temp.deve_falhar('Configuração com valor inválido é recusada', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_acesso('{"desconto_promotor_pct":150}')$q$));
    perform pg_temp.deve_falhar('Configuração com campo desconhecido é recusada', pg_temp.tenta('authenticated', g, $q$select public.salvar_config_acesso('{"x":1}')$q$));
    perform pg_temp.registra('Quem perde o título de promotor perde o desconto',
      pg_temp.tenta('authenticated', g, format($q$select public.liberar_vaga_promotor(%L, 'Não cumpriu o mínimo')$q$, d2)) is null
      and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"mensalidade_pct": 0%'
      and pg_temp.valor('authenticated', d2, 'select public.meu_desconto()::text') like '%"promotor": false%');
  end;

  -- ##### INICIO ESTRATEGIA (0311) #####################################################################
  -- Bloco AUTOSSUFICIENTE (cria os próprios membros, gestor, convite e eventos): vale em banco novo e no fim do teste completo.
  -- Cobre: embaixadores internos (0311). Os blocos de 0321 e 0331 vêm logo depois.
  declare
    eg uuid := gen_random_uuid(); ea uuid := gen_random_uuid(); eb uuid := gen_random_uuid(); ec uuid := gen_random_uuid();
    n1 uuid := gen_random_uuid(); n2 uuid := gen_random_uuid(); pp uuid := gen_random_uuid(); gg uuid := gen_random_uuid();
    evx uuid; evy uuid; evz uuid; tx text; jx jsonb;
  begin
    insert into public.convites (codigo, limite_usos) values ('TESTE-ESTR-0001', 200);
    perform pg_temp.cadastra(eg, 'estr_g@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform interno.promover_a_gestor('estr_g@t.com');
    perform pg_temp.cadastra(ea, 'estr_a@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(eb, 'estr_b@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(ec, 'estr_c@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(n1, 'estr_n1@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(n2, 'estr_n2@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(pp, 'estr_p@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.cadastra(gg, 'estr_gg@t.com', pg_temp.meta('TESTE-ESTR-0001', adulto));
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_plano('completo', '{"desconto_eventos_pct":10,"desconto_loja_pct":20}')$q$);

    -- ---------------------------------------------------------------- quem pode (e quem NÃO pode) mexer em embaixadores
    perform pg_temp.deve_falhar('E · membro não se torna embaixador (insert direto)', pg_temp.tenta('authenticated', n1, format($q$insert into public.embaixadores (membro_id) values (%L)$q$, n1)));
    perform pg_temp.deve_falhar('E · membro não se designa embaixador pela função', pg_temp.tenta('authenticated', n1, format($q$select public.designar_embaixador(%L)$q$, n1)));
    perform pg_temp.deve_falhar('E · membro não designa outro membro', pg_temp.tenta('authenticated', n1, format($q$select public.designar_embaixador(%L)$q$, n2)));
    perform pg_temp.deve_falhar('E · membro não encerra título de embaixador', pg_temp.tenta('authenticated', n1, format($q$select public.encerrar_embaixador(%L, 'teste')$q$, n2)));
    perform pg_temp.deve_falhar('E · membro não altera a configuração de embaixadores', pg_temp.tenta('authenticated', n1, $q$select public.salvar_config_embaixadores('{"teto":999}')$q$));
    perform pg_temp.deve_falhar('E · membro não altera a configuração por update direto', pg_temp.tenta('authenticated', n1, 'update public.config_embaixadores set teto = 999'));
    perform pg_temp.deve_falhar('E · membro não lista embaixadores pela função', pg_temp.tenta('authenticated', n1, 'select public.listar_embaixadores()'));
    perform pg_temp.deve_falhar('E · visitante não designa embaixador', pg_temp.tenta('anon', null, format($q$select public.designar_embaixador(%L)$q$, n1)));
    perform pg_temp.deve_falhar('E · visitante não lê a tabela de embaixadores', pg_temp.tenta('anon', null, 'select * from public.embaixadores'));
    perform pg_temp.deve_falhar('E · visitante não lê a configuração de embaixadores', pg_temp.tenta('anon', null, 'select * from public.config_embaixadores'));
    perform pg_temp.deve_falhar('E · visitante não consulta selos', pg_temp.tenta('anon', null, 'select public.meus_selos()'));
    perform pg_temp.deve_falhar('E · comando admin_designar_embaixador não é do navegador', pg_temp.tenta('authenticated', n1, $q$select interno.admin_designar_embaixador('estr_n2@t.com')$q$));

    -- ---------------------------------------------------------------- designar: auditoria, elegibilidade e teto
    perform pg_temp.deve_falhar('E · gestor não vira embaixador nem por inserção direta (trava no banco)', pg_temp.tenta('postgres', null, format($q$insert into public.embaixadores (membro_id) values (%L)$q$, eg)));
    tx := pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L, 'convidada da fundação')$q$, ea));
    perform pg_temp.registra('E · gestor designa embaixador (ea)', tx is null and interno.estado_embaixador(ea) = 'ativo', coalesce(tx, ''));
    perform pg_temp.registra('E · designação ficou na auditoria', exists (select 1 from public.auditoria_gestao where acao = 'designar_embaixador' and alvo_id = ea::text));
    perform pg_temp.deve_falhar('E · não designa a mesma pessoa duas vezes', pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, ea)));
    perform pg_temp.deve_falhar('E · gestor não pode ser embaixador', pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, eg)));
    perform pg_temp.deve_falhar('E · pessoa inexistente não vira embaixadora', pg_temp.tenta('authenticated', eg, $q$select public.designar_embaixador(gen_random_uuid())$q$));
    perform pg_temp.registra('E · teto começa em 10 (configurável)', (select teto from public.config_embaixadores) = 10);
    perform pg_temp.registra('E · gestor define o teto em 2', pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"teto":2}')$q$) is null);
    perform pg_temp.registra('E · gestor designa o 2º embaixador (eb)', pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, eb)) is null);
    perform pg_temp.deve_falhar('E · TETO: o 3º embaixador é recusado', pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, ec)));
    perform pg_temp.deve_falhar('E · TETO vale também para inserção direta (trava no banco)', pg_temp.tenta('postgres', null, format($q$insert into public.embaixadores (membro_id) values (%L)$q$, ec)));
    perform pg_temp.deve_falhar('E · não reduz o teto abaixo dos embaixadores ativos', pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"teto":1}')$q$));
    perform pg_temp.deve_falhar('E · configuração: teto zero recusado', pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"teto":0}')$q$));
    perform pg_temp.deve_falhar('E · configuração: desconto acima de 100 recusado', pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"desconto_loja_eventos_pct":150}')$q$));
    perform pg_temp.deve_falhar('E · configuração: campo desconhecido recusado', pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"x":1}')$q$));
    perform pg_temp.registra('E · parâmetros dormentes aceitam valor e null (sem efeito ainda)',
      pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"comissao_pct":10,"comissao_mensalidades":3,"ingresso_gratis_a_cada":20,"indique_ganhe_promotor_pct":5}')$q$) is null
      and pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"comissao_pct":null,"comissao_mensalidades":null,"ingresso_gratis_a_cada":null,"indique_ganhe_promotor_pct":null}')$q$) is null);
    perform pg_temp.deve_falhar('E · encerrar exige motivo', pg_temp.tenta('authenticated', eg, format($q$select public.encerrar_embaixador(%L, '')$q$, eb)));
    tx := pg_temp.tenta('authenticated', eg, format($q$select public.encerrar_embaixador(%L, 'saiu do projeto')$q$, eb));
    perform pg_temp.registra('E · gestor encerra o título de eb (motivo na auditoria) e a vaga do teto volta',
      tx is null
      and interno.estado_embaixador(eb) is null
      and exists (select 1 from public.auditoria_gestao where acao = 'encerrar_embaixador' and alvo_id = eb::text and detalhes ->> 'motivo' = 'saiu do projeto'));
    perform pg_temp.registra('E · com a vaga do teto livre, ec é designado', pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, ec)) is null);
    perform pg_temp.deve_falhar('E · quem já foi encerrado não é "encerrado" de novo', pg_temp.tenta('authenticated', eg, format($q$select public.encerrar_embaixador(%L, 'de novo')$q$, eb)));

    perform pg_temp.registra('E · visitante só executa as 4 funções públicas de sempre (nenhuma função de embaixador)',
      (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'interno') and has_function_privilege('anon', p.oid, 'execute') and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype))
      = 'contador_promotores,lp_status,pre_cadastrar,validar_cadastro');

    -- ---------------------------------------------------------------- ninguém descobre quem é embaixador
    perform pg_temp.registra('E · membro comum NÃO enxerga ninguém na tabela embaixadores (RLS)', pg_temp.valor('authenticated', n1, 'select count(*)::text from public.embaixadores') = '0');
    perform pg_temp.registra('E · embaixador enxerga só a PRÓPRIA linha', pg_temp.valor('authenticated', ea, 'select count(*)::text from public.embaixadores') = '1');
    perform pg_temp.registra('E · membro comum não lê a configuração de embaixadores (0 linhas)', pg_temp.valor('authenticated', n1, 'select count(*)::text from public.config_embaixadores') = '0');
    perform pg_temp.registra('E · ranking e lista de eventos não revelam embaixadores',
      pg_temp.valor('authenticated', n1, 'select public.get_ranking(''geral'')::text') not ilike '%embaixador%'
      and pg_temp.valor('authenticated', n1, 'select public.get_eventos()::text') not ilike '%embaixador%');
    perform pg_temp.registra('E · gestor lista os embaixadores ativos (ea e ec)',
      (select count(*) from jsonb_array_elements(pg_temp.valor('authenticated', eg, 'select public.listar_embaixadores()::text')::jsonb) x where x -> 'membro' ->> 'id' in (ea::text, ec::text)) = 2);

    -- ---------------------------------------------------------------- descontos
    perform pg_temp.registra('E · embaixador: mensalidade 100% e loja/eventos = plano Completo (20 e 10), sem somar',
      pg_temp.valor('authenticated', ea, 'select (public.meu_desconto() ->> ''mensalidade_pct'') || ''/'' || (public.meu_desconto() ->> ''loja_pct'') || ''/'' || (public.meu_desconto() ->> ''eventos_pct'')') = '100/20/10');
    perform pg_temp.registra('E · membro Completo comum: mensalidade 0', pg_temp.valor('authenticated', n1, 'select public.meu_desconto() ->> ''mensalidade_pct''') = '0');
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"desconto_loja_eventos_pct":30}')$q$);
    perform pg_temp.registra('E · desconto próprio de embaixador em loja/eventos (30) vale o MAIOR, sem somar com o do plano',
      pg_temp.valor('authenticated', ea, 'select (public.meu_desconto() ->> ''loja_pct'') || ''/'' || (public.meu_desconto() ->> ''eventos_pct'')') = '30/30'
      and pg_temp.valor('authenticated', n1, 'select (public.meu_desconto() ->> ''loja_pct'') || ''/'' || (public.meu_desconto() ->> ''eventos_pct'')') = '20/10');
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"desconto_loja_eventos_pct":0}')$q$);

    -- ---------------------------------------------------------------- pausa por inatividade (calculada na hora)
    perform pg_temp.registra('E · recém-designado conta a partir da designação: ativo, mesmo sem check-in', interno.estado_embaixador(ea) = 'ativo');
    update public.embaixadores set designado_em = now() - interval '59 days' where membro_id = ea and encerrado_em is null;
    perform pg_temp.registra('E · com 59 dias sem check-in ainda está ativo', interno.estado_embaixador(ea) = 'ativo');
    update public.embaixadores set designado_em = now() - interval '61 days' where membro_id = ea and encerrado_em is null;
    perform pg_temp.registra('E · com 61 dias sem check-in fica PAUSADO', interno.estado_embaixador(ea) = 'pausado');
    perform pg_temp.registra('E · pausado perde a gratuidade (mensalidade 0) mas mantém o título e os selos',
      pg_temp.valor('authenticated', ea, 'select (public.meu_desconto() ->> ''mensalidade_pct'') || ''/'' || (public.meu_desconto() ->> ''embaixador'') || ''/'' || (public.meu_desconto() ->> ''embaixador_pausado'')') = '0/true/true'
      and pg_temp.valor('authenticated', ea, 'select public.meus_selos()::text') like '%embaixador%');
    tx := pg_temp.valor('authenticated', eg, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','E · evento de check-in','tipo','debate','inicio',now()+interval '2 days','fim',now()+interval '2 days 2 hours','pontos',10)::text));
    evx := case when tx ~ '^[0-9a-f-]{36}$' then tx::uuid end;
    perform pg_temp.tenta('authenticated', ea, format('select public.confirmar_presenca(%L)', evx));
    tx := pg_temp.tenta('authenticated', eg, format('select public.fazer_checkin(%L, %L)', evx, ea));
    perform pg_temp.registra('E · o check-in seguinte reativa sozinho (volta a ativo e a gratuidade volta)',
      tx is null
      and interno.estado_embaixador(ea) = 'ativo'
      and pg_temp.valor('authenticated', ea, 'select public.meu_desconto() ->> ''mensalidade_pct''') = '100');
    update public.embaixadores set designado_em = now() - interval '40 days' where membro_id = ec and encerrado_em is null;
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"pausa_dias":30}')$q$);
    perform pg_temp.registra('E · o prazo de pausa é configurável (30 dias: 40 sem check-in = pausado)', interno.estado_embaixador(ec) = 'pausado');
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"pausa_dias":60}')$q$);
    perform pg_temp.registra('E · voltando para 60 dias, ec (40 dias) volta a ativo', interno.estado_embaixador(ec) = 'ativo');

    -- ---------------------------------------------------------------- lista de espera: embaixador passa na frente de TODOS
    tx := pg_temp.valor('authenticated', eg, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$, jsonb_build_object('titulo','E · evento com 1 vaga','tipo','debate','inicio',now()+interval '3 days','fim',now()+interval '3 days 2 hours','pontos',10,'vagas',1)::text));
    evy := case when tx ~ '^[0-9a-f-]{36}$' then tx::uuid end;
    perform pg_temp.tenta('authenticated', n1, format('select public.confirmar_presenca(%L)', evy));                -- ocupa a única vaga
    perform pg_temp.tenta('authenticated', n2, format('select public.confirmar_presenca(%L)', evy));                -- 1º na espera (comum)
    perform pg_temp.tenta('authenticated', ec, format('select public.confirmar_presenca(%L)', evy));                -- embaixador chegou depois
    perform pg_temp.tenta('authenticated', ea, format('select public.confirmar_presenca(%L)', evy));                -- outro embaixador, depois dele
    -- tudo roda numa transação só (now() igual): fixa a ordem de chegada de forma explícita
    update public.presencas set entrou_fila_em = now() - interval '4 minutes' where evento_id = evy and membro_id = n2;
    update public.presencas set entrou_fila_em = now() - interval '3 minutes' where evento_id = evy and membro_id = ec;
    update public.presencas set entrou_fila_em = now() - interval '2 minutes' where evento_id = evy and membro_id = ea;
    perform pg_temp.registra('E · posições na espera: ec 1º, ea 2º (ordem de chegada entre embaixadores) e n2 (que esperava antes) em 3º',
      pg_temp.valor('authenticated', ec, format($q$select (public.get_evento(%L) -> 'minha_presenca' ->> 'posicao_espera')$q$, evy)) = '1'
      and pg_temp.valor('authenticated', ea, format($q$select (public.get_evento(%L) -> 'minha_presenca' ->> 'posicao_espera')$q$, evy)) = '2'
      and pg_temp.valor('authenticated', n2, format($q$select (public.get_evento(%L) -> 'minha_presenca' ->> 'posicao_espera')$q$, evy)) = '3');
    perform pg_temp.tenta('authenticated', n1, format('select public.cancelar_presenca(%L)', evy));
    perform pg_temp.registra('E · abriu vaga: o 1º embaixador (ec) é promovido, passando n2 que já esperava',
      (select status from public.presencas where evento_id = evy and membro_id = ec) = 'confirmado'
      and (select status from public.presencas where evento_id = evy and membro_id = n2) = 'espera'
      and (select status from public.presencas where evento_id = evy and membro_id = ea) = 'espera');
    perform pg_temp.tenta('authenticated', ec, format('select public.cancelar_presenca(%L)', evy));
    perform pg_temp.registra('E · próxima vaga: o outro embaixador (ea) antes do comum (n2)',
      (select status from public.presencas where evento_id = evy and membro_id = ea) = 'confirmado'
      and (select status from public.presencas where evento_id = evy and membro_id = n2) = 'espera');
    perform pg_temp.tenta('authenticated', ea, format('select public.cancelar_presenca(%L)', evy));
    perform pg_temp.registra('E · sem embaixadores na fila, volta a ordem de chegada (n2 promovido)',
      (select status from public.presencas where evento_id = evy and membro_id = n2) = 'confirmado');

    -- ---------------------------------------------------------------- promotor que vira embaixador + selos
    insert into public.promotores (membro_id, numero_vaga) values (pp, 901);
    perform pg_temp.registra('E · promotor tem só o selo "promotor_geracao_1"', pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') like '%promotor_geracao_1%'
      and pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') not like '%"embaixador"%');
    perform pg_temp.tenta('authenticated', eg, $q$select public.salvar_config_embaixadores('{"teto":5}')$q$);
    tx := pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L, 'indicou muita gente')$q$, pp));
    perform pg_temp.registra('E · promover o promotor a embaixador libera a vaga de promotor com o motivo "Promovido a embaixador"',
      tx is null
      and exists (select 1 from public.promotores where membro_id = pp and liberada_em is not null and motivo_liberacao = 'Promovido a embaixador')
      and not exists (select 1 from public.promotores where membro_id = pp and liberada_em is null));
    perform pg_temp.registra('E · agora tem OS DOIS selos (promotor fica como histórico)',
      pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') like '%promotor_geracao_1%' and pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') like '%"embaixador"%');
    perform pg_temp.registra('E · não recebe desconto de promotor por cima do de embaixador (vaga liberada): mensalidade 100',
      pg_temp.valor('authenticated', pp, 'select public.meu_desconto() ->> ''mensalidade_pct''') = '100');
    perform pg_temp.tenta('authenticated', eg, format($q$select public.encerrar_embaixador(%L, 'teste de selo')$q$, pp));
    perform pg_temp.registra('E · encerrado o título: perde o selo de embaixador mas mantém o de promotor (histórico)',
      pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') like '%promotor_geracao_1%' and pg_temp.valor('authenticated', pp, 'select public.meus_selos()::text') not like '%"embaixador"%');

    -- ---------------------------------------------------------------- promover a gestor encerra o título
    perform pg_temp.tenta('authenticated', eg, format($q$select public.designar_embaixador(%L)$q$, gg));
    perform interno.promover_a_gestor('estr_gg@t.com');
    perform pg_temp.registra('E · quem vira gestor deixa de ser embaixador', interno.estado_embaixador(gg) is null);
  end;
  -- ##### FIM ESTRATEGIA (0311) ###########################################################################

  -- ##### INICIO ESTRATEGIA (0321) #####################################################################
  -- Bloco AUTOSSUFICIENTE: rastreio de indicações e "pagante" (0321).
  declare
    ig uuid := gen_random_uuid(); ia uuid := gen_random_uuid(); ib uuid := gen_random_uuid(); ic uuid := gen_random_uuid();
    iz uuid := gen_random_uuid(); ie uuid := gen_random_uuid(); iw uuid := gen_random_uuid();
    cod text; codid uuid; tx text; jx jsonb; cmanual uuid; cmanual_cod text;
  begin
    insert into public.convites (codigo, limite_usos) values ('TESTE-INDI-0001', 200);
    perform pg_temp.cadastra(ig, 'indi_g@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform interno.promover_a_gestor('indi_g@t.com');
    perform pg_temp.cadastra(ia, 'indi_a@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform pg_temp.cadastra(ib, 'indi_b@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform pg_temp.cadastra(ic, 'indi_c@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform pg_temp.cadastra(iz, 'indi_z@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform pg_temp.cadastra(ie, 'indi_e@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    select id, codigo into codid, cod from public.codigos_indicacao where membro_id = ia and ativo;

    -- ---------------------------------------------------------------- códigos: quem vê e quem mexe
    perform pg_temp.registra('I · todo membro novo já nasce com um código de indicação', codid is not null and cod is not null);
    perform pg_temp.registra('I · o membro vê o PRÓPRIO código para montar o link', pg_temp.valor('authenticated', ia, 'select public.meu_link_indicacao() ->> ''codigo''') = cod);
    perform pg_temp.registra('I · membro comum não enxerga códigos na tabela (RLS)', pg_temp.valor('authenticated', ib, 'select count(*)::text from public.codigos_indicacao') = '0');
    perform pg_temp.deve_falhar('I · visitante não lê a tabela de códigos', pg_temp.tenta('anon', null, 'select * from public.codigos_indicacao'));
    perform pg_temp.deve_falhar('I · visitante não consulta o link de indicação', pg_temp.tenta('anon', null, 'select public.meu_link_indicacao()'));
    perform pg_temp.deve_falhar('I · membro não cria código', pg_temp.tenta('authenticated', ib, $q$select public.criar_codigo_indicacao('{"codigo":"MEUCODIGO"}')$q$));
    perform pg_temp.deve_falhar('I · membro não insere código direto', pg_temp.tenta('authenticated', ib, format($q$insert into public.codigos_indicacao (codigo, membro_id) values ('FALSO-001', %L)$q$, ib)));
    perform pg_temp.deve_falhar('I · membro não lista códigos', pg_temp.tenta('authenticated', ib, 'select public.listar_codigos_indicacao()'));
    perform pg_temp.deve_falhar('I · membro não vincula código', pg_temp.tenta('authenticated', ib, format($q$select public.vincular_codigo_indicacao(%L, %L)$q$, codid, ib)));
    perform pg_temp.deve_falhar('I · membro não desativa código', pg_temp.tenta('authenticated', ib, format($q$select public.definir_codigo_indicacao_ativo(%L, false)$q$, codid)));
    perform pg_temp.deve_falhar('I · membro não troca "quem convidou"', pg_temp.tenta('authenticated', ib, format($q$select public.definir_convidado_por(%L, %L)$q$, ib, ia)));
    perform pg_temp.deve_falhar('I · membro não altera pagante_desde nem assinatura por update direto', pg_temp.tenta('authenticated', ib, format($q$update public.acessos set pagante_desde = now() where membro_id = %L$q$, ib)));

    -- ---------------------------------------------------------------- pré-cadastro com ?ref=
    tx := pg_temp.pre(pg_temp.dados_pre('indi_p1@t.com', adulto, jsonb_build_object('ref_codigo', cod)));
    perform pg_temp.registra('I · pré-cadastro com código válido grava o indicador',
      tx is null and (select indicado_por_codigo from public.pre_cadastros where email = 'indi_p1@t.com') = codid);
    tx := pg_temp.pre(pg_temp.dados_pre('indi_p2@t.com', adulto, jsonb_build_object('ref_codigo', '  ' || lower(cod) || ' ')));
    perform pg_temp.registra('I · o código vale em minúsculas e com espaços',
      tx is null and (select indicado_por_codigo from public.pre_cadastros where email = 'indi_p2@t.com') = codid);
    tx := pg_temp.pre(pg_temp.dados_pre('indi_p3@t.com', adulto, jsonb_build_object('ref_codigo', 'NAOEXISTE99')));
    perform pg_temp.registra('I · código inexistente é IGNORADO em silêncio (pré-cadastro segue, sem indicador)',
      tx is null and exists (select 1 from public.pre_cadastros where email = 'indi_p3@t.com' and indicado_por_codigo is null));
    tx := pg_temp.pre(pg_temp.dados_pre('indi_p4@t.com', adulto, jsonb_build_object('ref_codigo', $q$'; drop table x; --$q$)));
    perform pg_temp.registra('I · código com lixo/injeção é ignorado sem erro',
      tx is null and exists (select 1 from public.pre_cadastros where email = 'indi_p4@t.com' and indicado_por_codigo is null));
    perform pg_temp.registra('I · não dá para se auto-indicar (e-mail do próprio indicador): ignorado',
      pg_temp.pre(pg_temp.dados_pre('indi_a@t.com', adulto, jsonb_build_object('ref_codigo', cod))) is null
      and not exists (select 1 from public.pre_cadastros where email = 'indi_a@t.com' and indicado_por_codigo is not null));
    perform pg_temp.registra('I · campo desconhecido continua recusado', pg_temp.pre(pg_temp.dados_pre('indi_p5@t.com', adulto, '{"indicado_por_codigo":"x"}')) is not null);
    perform pg_temp.registra('I · o visitante não consegue escolher o indicador direto (só ref_codigo)',
      pg_temp.pre(pg_temp.dados_pre('indi_p6@t.com', adulto, jsonb_build_object('indicado_por', ia))) is not null);

    -- ---------------------------------------------------------------- herança: pré-cadastro vira membro
    update public.pre_cadastros set membro_id = ib, status = 'concluido' where email = 'indi_p1@t.com';
    perform pg_temp.registra('I · ao virar membro, ele herda o indicador (código e "convidado por")',
      (select indicado_por_codigo from public.membros_privado where membro_id = ib) = codid
      and (select convidado_por from public.membros_privado where membro_id = ib) = ia);
    update public.pre_cadastros set membro_id = ia, status = 'concluido' where email = 'indi_p2@t.com';
    perform pg_temp.registra('I · pré-cadastro que vira o PRÓPRIO indicador não herda a si mesmo',
      (select indicado_por_codigo from public.membros_privado where membro_id = ia) is null);
    perform pg_temp.deve_falhar('I · ninguém é indicado pelo próprio código (trava no banco)',
      pg_temp.tenta('postgres', null, format($q$update public.membros_privado set indicado_por_codigo = %L where membro_id = %L$q$, codid, ia)));

    -- ---------------------------------------------------------------- códigos manuais (gestor) e vínculo por e-mail
    tx := pg_temp.valor('authenticated', ig, $q$select public.criar_codigo_indicacao('{"codigo":"EMBX-FORA-01","rotulo":"Parceira de fora","email":"indi_w@t.com"}')::text$q$);
    jx := case when tx like '{%' then tx::jsonb end;
    cmanual := (jx ->> 'id')::uuid; cmanual_cod := jx ->> 'codigo';
    perform pg_temp.registra('I · gestor cria código para quem ainda não tem conta', cmanual is not null and cmanual_cod = 'EMBX-FORA-01', coalesce(tx, ''));
    perform pg_temp.registra('I · criação de código ficou na auditoria', exists (select 1 from public.auditoria_gestao where acao = 'criar_codigo_indicacao' and alvo_id = cmanual::text));
    perform pg_temp.deve_falhar('I · código repetido recusado', pg_temp.tenta('authenticated', ig, $q$select public.criar_codigo_indicacao('{"codigo":"EMBX-FORA-01"}')$q$));
    perform pg_temp.deve_falhar('I · código com formato inválido recusado', pg_temp.tenta('authenticated', ig, $q$select public.criar_codigo_indicacao('{"codigo":"a b"}')$q$));
    perform pg_temp.deve_falhar('I · campo desconhecido recusado ao criar código', pg_temp.tenta('authenticated', ig, $q$select public.criar_codigo_indicacao('{"x":1}')$q$));
    perform pg_temp.registra('I · sem informar o código, o sistema gera um', (select (pg_temp.valor('authenticated', ig, $q$select public.criar_codigo_indicacao('{"rotulo":"gerado"}')::text$q$)::jsonb ->> 'codigo')) is not null);
    perform pg_temp.tenta('postgres', null, format($q$update public.pre_cadastros set indicado_por_codigo = %L where email = 'indi_p3@t.com'$q$, cmanual));
    perform pg_temp.registra('I · pré-cadastro indicado por código manual (sem membro ainda) é guardado', exists (select 1 from public.pre_cadastros where email = 'indi_p3@t.com' and indicado_por_codigo = cmanual));
    tx := pg_temp.pre(pg_temp.dados_pre('indi_w@t.com', adulto, '{"ref_codigo":"EMBX-FORA-01"}'));
    perform pg_temp.registra('I · código manual ligado só ao e-mail: a própria pessoa não se auto-indica pelo pré-cadastro',
      tx is null and exists (select 1 from public.pre_cadastros where email = 'indi_w@t.com' and indicado_por_codigo is null));
    iw := gen_random_uuid();
    perform pg_temp.cadastra(iw, 'indi_w@t.com', pg_temp.meta('TESTE-INDI-0001', adulto));
    perform pg_temp.registra('I · quando a pessoa cria a conta, o código manual (mesmo e-mail) passa a ser dela', (select membro_id from public.codigos_indicacao where id = cmanual) = iw);
    perform pg_temp.tenta('authenticated', ig, format($q$select public.definir_convidado_por(%L, %L)$q$, iz, ia));
    perform pg_temp.registra('I · gestor define quem convidou: grava o convidador e o código dele',
      (select convidado_por from public.membros_privado where membro_id = iz) = ia and (select indicado_por_codigo from public.membros_privado where membro_id = iz) = codid);
    perform pg_temp.deve_falhar('I · não vincula código ao próprio indicado', pg_temp.tenta('authenticated', ig, format($q$select public.vincular_codigo_indicacao(%L, %L)$q$, codid, iz)));
    tx := pg_temp.tenta('authenticated', ig, format($q$select public.vincular_codigo_indicacao(%L, %L)$q$, cmanual, ie));
    perform pg_temp.registra('I · gestor vincula código manual a um membro', tx is null and (select membro_id from public.codigos_indicacao where id = cmanual) = ie, coalesce(tx, ''));

    -- ---------------------------------------------------------------- pagante
    perform pg_temp.registra('I · sem assinatura ativa não é pagante (ib)', not interno.eh_pagante(ib));
    tx := pg_temp.valor('authenticated', ig, format($q$select public.definir_acesso(%L, '{"assinatura_status":"ativa","motivo":"teste pagante"}')::text$q$, ib));
    perform pg_temp.registra('I · gestor marca assinatura ativa: ib vira pagante, com pagante_desde', interno.eh_pagante(ib) and (select pagante_desde from public.acessos where membro_id = ib) is not null, coalesce(tx, ''));
    perform pg_temp.registra('I · teste grátis não é pagante', (select not interno.eh_pagante(ic)));
    perform pg_temp.tenta('authenticated', ig, format($q$select public.definir_acesso(%L, '{"status":"inativo","motivo":"teste"}')$q$, ib));
    perform pg_temp.registra('I · acesso inativo deixa de ser pagante', not interno.eh_pagante(ib));
    perform pg_temp.tenta('authenticated', ig, format($q$select public.definir_acesso(%L, '{"status":"ativo","motivo":"teste"}')$q$, ib));
    perform pg_temp.tenta('authenticated', ig, format($q$select public.definir_acesso(%L, '{"assinatura_status":"ativa","motivo":"embaixador pagando?"}')$q$, ie));
    perform pg_temp.tenta('authenticated', ig, format($q$select public.designar_embaixador(%L, 'teste pagante')$q$, ie));
    perform pg_temp.registra('I · embaixador com gratuidade ativa NÃO conta como pagante', not interno.eh_pagante(ie));

    -- ---------------------------------------------------------------- painel de códigos
    jx := pg_temp.valor('authenticated', ig, 'select public.listar_codigos_indicacao()::text')::jsonb;
    perform pg_temp.registra('I · painel: ia trouxe 1 cadastrado e 1 pagante',
      exists (select 1 from jsonb_array_elements(jx) x where x ->> 'id' = codid::text and (x ->> 'cadastrados')::int = 2 and (x ->> 'pagantes')::int = 1), left(jx::text, 300));
    perform pg_temp.tenta('authenticated', ig, format($q$select public.definir_codigo_indicacao_ativo(%L, false)$q$, codid));
    tx := pg_temp.pre(pg_temp.dados_pre('indi_p7@t.com', adulto, jsonb_build_object('ref_codigo', cod)));
    perform pg_temp.registra('I · código desativado: o membro deixa de ver link e o pré-cadastro com ele é ignorado',
      pg_temp.valor('authenticated', ia, 'select coalesce(public.meu_link_indicacao() ->> ''codigo'', ''nenhum'')') = 'nenhum'
      and tx is null
      and exists (select 1 from public.pre_cadastros where email = 'indi_p7@t.com' and indicado_por_codigo is null));
    perform pg_temp.registra('I · visitante continua executando só as 4 funções públicas',
      (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'interno') and has_function_privilege('anon', p.oid, 'execute') and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype))
      = 'contador_promotores,lp_status,pre_cadastrar,validar_cadastro');
  end;
  -- ##### FIM ESTRATEGIA (0321) ###########################################################################


  -- ##### INICIO ESTRATEGIA (0341) #####################################################################
  -- Bloco AUTOSSUFICIENTE: check-in retroativo cai na temporada da data do evento (0341).
  declare
    rg uuid := gen_random_uuid(); rm uuid := gen_random_uuid(); r1 timestamptz := timestamptz '2020-01-01 00:00:00+00';
    t1 text; t2 text; ev text; tx text; evf timestamptz := timestamptz '2020-02-10 21:00:00+00'; ck text; occ timestamptz; pts integer;
  begin
    insert into public.convites (codigo, limite_usos) values ('TESTE-RETRO-0001', 50);
    perform pg_temp.cadastra(rg, 'retro_g@t.com', pg_temp.meta('TESTE-RETRO-0001', adulto));
    perform interno.promover_a_gestor('retro_g@t.com');
    perform pg_temp.cadastra(rm, 'retro_m@t.com', pg_temp.meta('TESTE-RETRO-0001', adulto));   -- conta criada DEPOIS do evento
    t1 := pg_temp.valor('authenticated', rg, $q$select public.criar_temporada('{"nome":"Retro T1","inicio":"2020-01-01T00:00:00Z","fim":"2020-03-31T23:59:59Z"}'::jsonb) ->> 'id'$q$);
    t2 := pg_temp.valor('authenticated', rg, $q$select public.criar_temporada('{"nome":"Retro T2","inicio":"2020-04-01T00:00:00Z","fim":"2020-06-30T23:59:59Z"}'::jsonb) ->> 'id'$q$);
    perform pg_temp.registra('R · gestor cria temporadas em datas passadas', t1 not like 'ERRO%' and t2 not like 'ERRO%', coalesce(t1, '') || ' / ' || coalesce(t2, ''));
    ev := pg_temp.valor('authenticated', rg, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$,
      jsonb_build_object('titulo','Pelada retroativa','tipo','esporte','inicio',evf - interval '2 hours','fim',evf,'pontos',20)::text));
    perform pg_temp.registra('R · gestor cria evento que já aconteceu', ev not like 'ERRO%', ev);
    ck := pg_temp.valor('authenticated', rg, format($q$select public.fazer_checkin(%L, %L) ->> 'pontos'$q$, ev, rm));
    perform pg_temp.registra('R · gestor lança presença retroativa de quem criou a conta depois do evento', ck = '20', ck);
    select ocorrido_em, pontos into occ, pts from public.lancamentos where membro_id = rm and tipo = 'presenca';
    perform pg_temp.registra('R · o ponto ocorreu na data do evento (fim), não hoje', occ = evf, occ::text);
    perform pg_temp.registra('R · conta como pontos da Temporada certa (a que cobre a data do evento)',
      (select pontos from interno.ranking_linhas(r1, timestamptz '2020-03-31 23:59:59+00') where membro_id = rm) = 20);
    perform pg_temp.registra('R · NÃO conta na temporada seguinte nem na de hoje',
      (select pontos from interno.ranking_linhas(timestamptz '2020-04-01+00', timestamptz '2020-06-30 23:59:59+00') where membro_id = rm) = 0
      and (select pontos from interno.ranking_linhas(now() - interval '30 days', now()) where membro_id = rm) = 0);
    perform pg_temp.registra('R · continua no ranking geral', (select pontos from interno.ranking_linhas(null, null) where membro_id = rm) = 20);
    tx := pg_temp.valor('authenticated', rg, format($q$select (public.desfazer_checkin(%L, %L) ->> 'estorno_id')$q$, ev, rm));
    perform pg_temp.registra('R · desfazer o check-in retroativo estorna na MESMA temporada',
      tx is not null and tx not like 'ERRO%'
      and (select pontos from interno.ranking_linhas(r1, timestamptz '2020-03-31 23:59:59+00') where membro_id = rm) = 0
      and (select ocorrido_em from public.lancamentos where id = tx::uuid) = evf,
      coalesce(tx, 'nulo'));
    perform pg_temp.deve_falhar('R · membro não faz check-in retroativo', pg_temp.tenta('authenticated', rm, format($q$select public.fazer_checkin(%L, %L)$q$, ev, rm)));
    -- evento FUTURO: o ponto não pode ser datado no futuro
    ev := pg_temp.valor('authenticated', rg, format($q$select public.salvar_evento(%L::jsonb) ->> 'id'$q$,
      jsonb_build_object('titulo','Evento de amanhã','tipo','debate','inicio',now() + interval '1 day','fim',now() + interval '1 day 2 hours','pontos',10)::text));
    perform pg_temp.valor('authenticated', rg, format($q$select public.fazer_checkin(%L, %L) ->> 'pontos'$q$, ev, rm));
    perform pg_temp.registra('R · check-in de evento futuro nunca fica datado no futuro',
      (select max(ocorrido_em) from public.lancamentos where membro_id = rm and evento_id = ev::uuid and tipo = 'presenca') <= now());
  end;
  -- ##### FIM ESTRATEGIA (0341) ###########################################################################

  -- ================================================================ RELATÓRIO
  select count(*), count(*) filter (where ok), count(*) filter (where not ok) into total, passou, falhou from pg_temp.resultado_testes;
  select string_agg(case when ok then '  ✔ ' || descricao else '  ✘ ' || descricao || '  →  ' || coalesce(detalhe, '') end, E'\n' order by ordem) into relatorio from pg_temp.resultado_testes;
  raise exception E'\n===== RESULTADO: % testes · % OK · % FALHARAM =====\n(este "erro" é proposital: ele desfaz tudo o que o teste criou)\n\n%', total, passou, falhou, relatorio;
end
$teste$;
