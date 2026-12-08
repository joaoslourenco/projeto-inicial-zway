# Abertura da área dos participantes (antes de 01/01) — plano e checklist

**Nada disto está ligado.** Está tudo pronto na branch `abertura-area` (criada a partir da `supabase-completo`). Ligar = um passo (seção 3).

## 1. O que a branch `abertura-area` muda (1 commit, só config)
- `config.js`: `areaPublica: true` (a área passa a ser **sempre real**; `?modo=demo` e a memória da aba são ignorados), `participantAreaEnabled: true`, `participantUrl: 'area/index.html'` ("Sou participante" abre o login real).
- `.github/workflows/deploy.yml`: `area/` entra no deploy, **sem** a demonstração: `area/data/**` (dados fictícios), `area/services/api-demo.js` e as telas demo (`login.js`, `inicio.js`, `config.js`) não são enviados. Mesmo que alguém forçasse o modo demo, os arquivos não existem no servidor.
- `area/index.html`: título sem "(demonstração)".
- Testado no zway-teste simulando o servidor (demo bloqueada com 404 e `?modo=demo` na URL): E2E 19/19.

## 2. Checklist antes de ligar (você, nos painéis)
**Supabase real (`ldjobmqbfwctgnqarsjt`) e zway-teste (mesmos ajustes nos dois, para o teste valer):**
1. Authentication → URL Configuration: **Site URL** = `https://zway.com.br`; **Redirect URLs**: `https://zway.com.br/area/index.html` (e `https://zway.com.br/area/**`). No zway-teste acrescente também o endereço local de teste.
2. Authentication → SMTP: **Resend** (host `smtp.resend.com`, porta 465, usuário `resend`, senha = API key do Resend; remetente de um domínio verificado: SPF/DKIM/DMARC no DNS). Depois, Authentication → Rate Limits: suba o limite de e-mails por hora (o padrão é muito baixo).
3. Authentication → Providers → Email: **Confirm email** ligado. Colar os modelos de `supabase/emails/`.
4. Proteção contra senhas vazadas ligada (se o plano permitir).
5. **Aplicar no banco real a migration `0341_checkin_retroativo.sql`** (única pendente; as 0301/0311/0321 já estão lá). Passo a passo em
   `supabase/docs/aplicar-migration-no-real.md`: abra o SQL Editor do projeto real, cole o arquivo inteiro, Run. É só a função
   `fazer_checkin` recriada (não mexe em dados). Depois me avise: eu confiro em modo leitura (a função deve conter `least(now(), e.fim)`),
   ou você mesmo roda: `select pg_get_functiondef('public.fazer_checkin(uuid, uuid)'::regprocedure) like '%least(now(), e.fim)%';` → `true`.
6. Criar temporada e eventos: **não são criados antes**; os gestores fazem pelo painel (veja `guia-gestor.md`).
7. GitHub → Variables: `DEPLOY_ENABLED` ainda desligada até o go; secrets do FTP já conferidos.

**Teste ponta a ponta com SMTP real no zway-teste (antes de ligar no real)** — peça-me quando o SMTP do teste estiver configurado; eu rodo: cadastro por convite → e-mail chega → confirmar → login; recuperação de senha → link volta para a área → nova senha; e-mail de pré-cadastro. (Até agora só o login, o perfil e a gestão foram testados; o cadastro esbarrou no limite de e-mails do envio padrão.)

## 3. Ligar (um passo, só quando você pedir)
1. `git merge abertura-area` na `main` (traz o corte 1 junto) e push.
2. GitHub → Variables → `DEPLOY_ENABLED = true` (ou rodar o workflow manualmente).
3. Conferir `https://zway.com.br/area/` e o botão "Sou participante" no site. Para desfazer: reverter o merge (ou voltar `areaPublica` para `false`) e `DEPLOY_ENABLED` para vazio.

## 4. Abertura em etapas — o que o sistema já garante
- **Quem não foi ativado não entra.** Convite geral cria a conta **inativa**: o banco bloqueia (RLS) tudo, e a tela mostra só "acesso em análise". Coberto por testes do `seguranca.sql` (467/467) e pelo E2E.
- **Convite individual (pré-cadastro "Ativar")** cria a conta já **ativa**. Portanto, quem controla a etapa é **quando você clica em Ativar** (ou entrega um convite geral).
- Gestores entram sempre (não dependem de ativação).

| Etapa | Como conduzir pelo painel |
|---|---|
| 1. Fundadores (3 gestores) | Hoje exige o **SQL Editor** (fica fora do painel de propósito, por segurança): gerar o convite dos fundadores (`seed.sql`, passo 1), os 3 criam conta e confirmam o e-mail, e você roda `select interno.promover_a_gestor('email')` para cada um. Pelo painel não dá. |
| 2. Embaixadores | Painel → **Acessos** → "Novo convite geral" (conta nasce inativa) → a pessoa cria conta → **Acessos** → Ativar → **Indicações** → Designar (por e-mail). Ou, se já forem pré-cadastrados, **Pré-cadastros** → Ativar (a vaga interna sai sozinha, pela ordem). |
| 3. Promotores e demais | **Pré-cadastros** → Ativar (gera o convite individual; copie e envie por e-mail/WhatsApp). O link de indicação deles aparece no **Início** assim que entram. |

**O que ainda falta para conduzir isso só pelo painel (decisões suas):**
1. Promover gestor continua só por SQL (por segurança). Só a etapa 1 precisa.
2. O convite é enviado por você manualmente (o painel mostra o código para copiar). Não há envio automático de e-mail pelo "Ativar". Posso criar isso depois (precisa de e-mail transacional via Resend / função de borda).
3. Não há lista de convites gerais já criados nem desativação pela tela (a função `definir_convite_ativo` existe no banco; falta a tela). Posso incluir no corte 2.
4. As ações do painel usam caixas de diálogo simples (funcionais, não bonitas).
