# Banco de dados da ZWAY (Supabase)

Especificação: [`docs/contexto-banco.md`](../docs/contexto-banco.md), `area/data/mock.js` e `area/services/api.js`.
Branch de trabalho: `supabase-completo`.

> **Repositório público.** Nunca coloque aqui: chave secreta (`service_role`), senha do banco, senha de app do Gmail,
> tokens de acesso, códigos de convite reais ou e-mails reais. Se precisar de algum segredo localmente, use um arquivo
> `.env` (já ignorado pelo Git). A URL do projeto e a chave **pública** (`anon`) podem aparecer no front-end: o que
> protege os dados são as políticas de segurança (RLS) e as funções do banco, não o sigilo dessa chave.

## Estrutura

```
supabase/
  migrations/     arquivos numerados por fase (0101, 0102 = fase 1; 02xx = fase 2; ...)
  verificacao/    consulta de conferência de cada fase (só lê; todas as linhas devem dar ok = true)
  tests/          seguranca.sql: simula visitante, membro e gestor tentando burlar o sistema
  emails/         modelos de e-mail em português para colar no painel do Supabase
  docs/           passo a passo de configuração manual (SMTP do Gmail etc.)
  seed.sql        dados iniciais e comandos (convite dos fundadores, promover gestores)
```

## Como aplicar (SQL Editor do painel)

1. Abra o editor: <https://supabase.com/dashboard/project/ldjobmqbfwctgnqarsjt/sql/new>
2. Cole o conteúdo de **um arquivo por vez**, na ordem abaixo, e clique em **Run**.
3. O Supabase pode perguntar se você confirma uma "operação destrutiva": isso acontece porque as migrations usam
   `drop trigger/policy if exists` (para poderem ser reaplicadas). Pode confirmar.
4. Cada migration roda inteira dentro de uma transação: se der erro, **nada** fica pela metade. Corrija e rode de novo.
5. As migrations são reaplicáveis: rodar de novo o mesmo arquivo não estraga nada.

### Fase 1 · base (membros, convites, embaixadores, auditoria)

| Ordem | Arquivo | O que faz | Resultado esperado |
|---|---|---|---|
| 1 | `migrations/0101_base_estrutura.sql` | tabelas, RLS e permissões | `Success. No rows returned` |
| 2 | `migrations/0102_base_funcoes.sql` | funções, triggers (cadastro por convite) e permissões de execução | `Success. No rows returned` |
| 3 | `migrations/0103_ajustes_fase1.sql` | ajustes apontados pelo consultor de segurança do Supabase (só funções) | `Success. No rows returned` |
| 4 | `verificacao/fase1.sql` | confere o que foi criado | tabela com **todas** as linhas `ok = true` |
| 5 | `tests/seguranca.sql` | tenta burlar o sistema como visitante, membro e gestor | mensagem `RESULTADO: N testes · N OK · 0 FALHARAM` |

**Sobre o passo 5:** o teste termina com um "erro" de propósito. A mensagem do erro é o relatório, e o erro desfaz tudo
o que o teste criou (usuários de teste, convites, etc.). Se aparecer `0 FALHARAM`, está tudo certo. Se aparecer algum
`✘`, **não siga para a próxima fase** e me mande o relatório inteiro.

### Fase 2 · eventos, presenças, check-in, pontos, temporadas e ranking

| Ordem | Arquivo | O que faz | Resultado esperado |
|---|---|---|---|
| 1 | `migrations/0201_eventos_pontos_estrutura.sql` | tabelas, RLS, histórico imutável, estorno único, temporadas sem sobreposição | `Success. No rows returned` |
| 2 | `migrations/0202_eventos_pontos_funcoes.sql` | funções: eventos, presença com fila de espera, check-in, lançamentos, estorno, ranking, temporadas | `Success. No rows returned` |
| 3 | `verificacao/fase2.sql` | confere o que foi criado (inclui os itens da fase 1) | **todas** as linhas `ok = true` |
| 4 | `tests/seguranca.sql` | testes das fases 1 e 2 (228 testes) | `RESULTADO: 228 testes · 228 OK · 0 FALHARAM` |

Regras garantidas pelo próprio banco nesta fase:

- `lancamentos` e `resultados_temporada` só crescem (trigger bloqueia UPDATE/DELETE/TRUNCATE, até para o dono do banco).
- Pontos positivos são ganhos; **negativo só existe como estorno**, e cada lançamento só pode ser estornado **uma vez**.
- O estorno herda a data (`ocorrido_em`) do lançamento original, para descontar na temporada certa.
- Lançamento manual aceita só `debate`, `outro` e `amigo`; os demais tipos vêm dos próprios fluxos.
- Reconfirmar presença reaproveita a mesma linha e volta ao **fim** da fila; quem cancela libera vaga e o 1º da fila é promovido.
- `encerrar_temporada` grava o retrato final do ranking (irreversível). Antes do fim da temporada, só com encerramento antecipado.
- Pontos de **presença** dependem do check-in feito por um gestor; os automáticos (perfil, feedback, comentário, amigo) entram na fase 3.

### Planos, controle de acesso e pré-cadastro (entre as fases 2 e 3)

| Ordem | Arquivo | O que faz |
|---|---|---|
| 1 | `migrations/0251_planos_acesso_estrutura.sql` | `planos`, `config_acesso`, `acessos`, preço opcional em eventos, colunas de convite individual |
| 2 | `migrations/0252_planos_acesso_funcoes.sql` | acesso ativo/inativo, plano efetivo, travas por trigger (presença por plano, pontos só com acesso ativo), descontos, funções de gestão |
| 3 | `migrations/0261_pre_cadastro_estrutura.sql` | `pre_cadastros` e tentativas (visitante nunca lê) |
| 4 | `migrations/0262_pre_cadastro_funcoes.sql` | `pre_cadastrar`, `lp_status`, contador, convite individual, ordem das vagas, descarte, LGPD |
| 5 | `migrations/0271_politicas_acesso.sql` | políticas de leitura que exigem acesso ativo; `eventos` só por funções |
| 6 | `verificacao/acesso.sql` | substitui `fase1.sql`/`fase2.sql` (as contagens mudaram): todas as linhas `ok = true` |
| 7 | `tests/seguranca.sql` | 367 testes (fases 1, 2, acesso e pré-cadastro) |

Regras: Básico só confirma evento **online** (presencial chega trancado); inativo não acessa nada, mas dados e histórico ficam;
convite geral cria membro **inativo**; convite individual (pré-cadastro) é preso ao e-mail e já nasce ativo no plano escolhido;
vagas de Embaixador seguem a **ordem do pré-cadastro** (não se pula ninguém sem descartar, com motivo); embaixador tem 40% na
mensalidade e vale o **maior** desconto (não soma) em loja e eventos; preços e percentuais ficam só em `planos` e `config_acesso`.
O fim do pré-cadastro é `config_embaixadores.cadastro_fim` (31/12/2026).

Enquanto o login de gestor não existe no app, use no SQL Editor (não são acessíveis pelo navegador):
`select interno.admin_listar_pre_cadastros('novo');` · `select interno.admin_ativar_pre_cadastro('<id>', 'completo', true);` ·
`select interno.admin_definir_acesso('email@x.com', '{"plano":"completo","status":"ativo"}');` · `select interno.admin_listar_acessos();`

Convenção: todo `UPDATE` em migration tem `WHERE` explícito (em tabelas de uma linha, `where id = true`).

Depois das fases 1 a 5, configure o que depende do painel: [`docs/configuracao-painel.md`](docs/configuracao-painel.md)
(autenticação, e-mail pelo Gmail e modelos de e-mail).

## Ambientes: teste e real

Há dois projetos Supabase: **zway-teste** (pode ser bagunçado e recriado) e o **real** (`ldjobmqbfwctgnqarsjt`).

**Regra de trabalho:** toda migration nova é aplicada e testada primeiro no zway-teste (migrations + `verificacao/acesso.sql` +
`tests/seguranca.sql` completo). No projeto real só entra depois de passar, e sempre com aviso prévio ao responsável.

**Apontar o site local para um ou outro:** edite só `config.js` (`const AMBIENTE = 'producao'` ou `'teste'`). As URLs e as chaves
**públicas** (`sb_publishable_...`) de cada ambiente ficam no objeto `AMBIENTES`. A chave secreta não entra em nenhum arquivo.
O que vai para a `main` deve ficar sempre em `'producao'`.

**Conectores do Claude Code (um por projeto, cada um preso a um único projeto):**

```sh
claude mcp add --transport http supabase-zway "https://mcp.supabase.com/mcp?project_ref=<REF_DO_PROJETO_REAL>"
claude mcp add --transport http supabase-zway-teste "https://mcp.supabase.com/mcp?project_ref=<REF_DO_ZWAY_TESTE>"
```

O `project_ref` está no painel do projeto em Project Settings > General > Project ID. Depois, dentro do Claude Code, rode `/mcp`
e autentique cada conector no navegador.

## Restringir o conector do projeto REAL para somente leitura (fazer antes do primeiro convite real)

Objetivo: depois que houver dados reais, o assistente só consegue *ler* o projeto real; qualquer mudança passa pelo teste e é
aplicada por você (SQL Editor ou CLI) ou com o conector liberado de propósito, por pouco tempo.

1. Remova o conector atual e recrie com o modo leitura (o parâmetro `read_only=true` faz o servidor MCP bloquear as ferramentas
   de escrita e executar as consultas com um papel de banco só de leitura):

   ```sh
   claude mcp remove supabase-zway
   claude mcp add --transport http supabase-zway "https://mcp.supabase.com/mcp?project_ref=<REF_DO_PROJETO_REAL>&read_only=true"
   ```

2. Rode `/mcp`, autentique de novo e **confirme**: peça ao assistente para tentar `insert` ou `apply_migration` no real; deve ser recusado.
3. Opcional, reforço: acrescente `&features=database,docs,debugging` para expor só os grupos de ferramentas de que precisa (sem `account`,
   `branching`, `functions`, `storage`). Confira os nomes dos grupos na documentação atual do MCP do Supabase, que muda com o tempo.
4. Para aplicar uma migration aprovada no real: pelo SQL Editor do painel (colando o arquivo) ou removendo o `read_only` por um período
   curto e voltando em seguida. Registre a mudança em `supabase_migrations` (o conector faz isso sozinho com `apply_migration`).
5. A chave secreta (`service_role`) nunca deve estar em lugar nenhum acessível ao assistente.

## Regra de ouro das migrations (valerá assim que houver membros reais)

Hoje o banco está vazio e as migrations podem ser reaplicadas à vontade. **Depois que existirem membros reais, vale:**

1. **Nenhuma migration apaga dados.** Isto já é verdade nas fases entregues: os únicos `drop` existentes são
   `drop policy if exists` e `drop trigger if exists` (o Postgres não tem "create or replace" para eles, então
   removemos e recriamos a regra dentro da mesma transação). **Nenhuma** migration derruba tabela, coluna, tipo ou
   schema, e nenhuma contém `delete`/`truncate` fora de funções que só rodam quando um usuário autorizado as chama.
2. **Migrations novas só acrescentam ou alteram** (`create table`, `add column`, `create or replace function`,
   novas políticas). Mudou o formato de algo? Crie a coluna nova, migre os dados em passos e só depois, com
   autorização explícita, remova a antiga numa migration própria.
3. **Reaplicar um arquivo antigo é seguro** (idempotente), mas a prática é aplicar só os arquivos novos, em ordem.
4. **Antes de qualquer migration em produção:** faça o backup manual (seção abaixo).
5. **Comandos destrutivos** (`drop table`, `delete`, `truncate`) nunca entram em migration sem decisão registrada
   no commit e aprovação do responsável pelo projeto.
6. Recriar uma função com `create or replace` **não** muda dados. Se a assinatura mudar, crie a nova e mantenha a antiga
   até o front parar de usá-la.

## Como o banco é protegido (resumo)

- **RLS ligado em todas as tabelas.** O navegador só consegue *ler*, e só o que as políticas permitem. Visitante (`anon`)
  não lê nenhuma tabela.
- **Toda escrita é por função** (`criar_convite`, `atualizar_meu_perfil`...). Cada função confere quem chamou
  (logado, ativo, gestor) antes de agir. Nenhuma regra de pontos, papel ou aprovação depende do navegador.
- **Dados privados** (e-mail, data de nascimento, responsável) ficam em `membros_privado`: só o próprio membro e os
  gestores leem. O perfil público (`membros`) não tem esses campos.
- **Histórico só cresce:** `auditoria_gestao` (e, na fase 2, `lancamentos`) bloqueiam alteração e exclusão por trigger,
  até para o dono do banco.
- **Cadastro só com convite válido**, validado dentro do banco (trigger em `auth.users`). Não existe conta sem convite.
- Avisos do *Security Advisor* do Supabase que são **intencionais**: `validar_cadastro` e `contador_embaixadores` aparecem
  como "SECURITY DEFINER executável por anon" (pré-validação do cadastro e contador da landing; devolvem só o mínimo), e as
  funções de gestão/perfil aparecem como "executável por usuário logado" (cada uma confere internamente quem chamou:
  logado, ativo, gestor). Qualquer aviso **novo** além desses deve ser investigado.

## Mensagens de erro

As funções devolvem mensagens em português e um código no `SQLSTATE`:
`ZW001` dado inválido · `ZW403` sem permissão · `ZW404` não encontrado · `ZW409` conflito.

## Backup manual semanal

O plano gratuito **não** tem backup automático. Toda semana (e antes de aplicar uma migration nova):

1. No painel: **Project Settings → Database → Connection string** e copie a *connection string* (modo *Session pooler*).
   Ela inclui a senha do banco: guarde só em um arquivo `.env` **fora do Git**, nunca em arquivo versionado.
2. Com o PostgreSQL instalado (ferramenta `pg_dump`), gere o backup em uma pasta que **não** esteja no repositório
   (o `.gitignore` já ignora `backups/`, `*.dump` e `*.backup`, mas o ideal é guardar fora do projeto):
   ```powershell
   pg_dump "SUA_CONNECTION_STRING" --schema=public --no-owner --format=custom --file="$HOME\zway-backups\banco-$(Get-Date -Format yyyy-MM-dd).dump"
   ```
3. Arquivos do Storage (fotos e conteúdo, a partir da fase 5) **não** entram no `pg_dump`: baixe a pasta pelo painel
   (Storage) ou me peça um script na fase 5.
4. O backup contém dados pessoais (incluindo menores de idade). Guarde em local protegido e apague cópias antigas.
5. Teste restaurar de vez em quando em um projeto vazio: backup que nunca foi restaurado não é garantia.

## Atenção: projeto gratuito

Pelo que sei do plano gratuito (confira no painel): projetos **pausam após cerca de 1 semana sem uso**, o Storage tem
1 GB e não há backup automático. Para uma comunidade em operação, considere o plano Pro quando abrir ao público.

## Migrations no projeto real (depois dos dados reais)
O conector do projeto real fica somente leitura. Veja `docs/aplicar-migration-no-real.md`: Claude entrega o arquivo testado, você aplica pelo SQL Editor e Claude confere em modo leitura.
