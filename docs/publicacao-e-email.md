# Publicação no domínio e e-mail da ZWAY

Domínio: **zway.com.br** (Registro.br) · Hospedagem: **HostGator** compartilhada com cPanel.
Regra geral: **nenhuma senha, chave ou token vai para o repositório.** Tudo que é segredo fica no cPanel, no GitHub (Secrets) ou no painel do Supabase.

> Antes de publicar: o botão **"Sou participante"** já mostra **"em breve"** (`participantAreaEnabled: false` em `config.js`) e a pasta `area/` (protótipo com dados fictícios) **não é enviada** ao servidor. O endereço do site fica em **um só lugar**: `config.js` (`siteUrl`). O `.htaccess` também cita o domínio, porque o servidor precisa dele.

---

## 1. DNS: onde manter

**Recomendação: manter o DNS no Registro.br** e apontar os registros para a HostGator.

| | Manter no Registro.br (recomendado) | Trocar para os servidores DNS da HostGator |
|---|---|---|
| Portabilidade | Se um dia trocar de hospedagem, só muda o IP; o e-mail e a verificação do Resend continuam | O DNS fica preso à conta da HostGator |
| E-mail da HostGator | MX, SPF e DKIM do cPanel precisam ser **copiados à mão** para o Registro.br | O cPanel cria tudo sozinho |
| Resend e Supabase | Você cola os registros do Resend no Registro.br (um lugar só, visível) | Cola no cPanel (Zone Editor); funciona igual |
| Risco | Esquecer de copiar algum registro do cPanel | Falha na HostGator derruba site e e-mail ao mesmo tempo |
| Custo | Grátis | Grátis |

Para a ZWAY compensa o Registro.br: são poucos registros, e o Resend exige registros próprios de qualquer jeito. O **Supabase não exige nenhum registro de DNS** (só pediria se você usasse um domínio próprio para o login, o que não é o caso).

### Registros a criar no Registro.br (painel → Meus domínios → zway.com.br → DNS → Editar zona)

| Tipo | Nome | Valor | Para quê |
|---|---|---|---|
| A | `zway.com.br` (raiz) | IP da hospedagem (cPanel → coluna da direita, "Endereço IP compartilhado") | site |
| CNAME | `www` | `zway.com.br.` | www (que redireciona para o endereço principal) |
| A | `mail` | o mesmo IP | servidor de e-mail da HostGator |
| MX | raiz | `mail.zway.com.br.` prioridade `0` | receber e-mail em contato@ |
| TXT | raiz | SPF **copiado do cPanel** (E-mail → *Email Deliverability* → zway.com.br → "Manage"). Costuma ser `v=spf1 +a +mx +ip4:... include:websitewelcome.com ~all` | autoriza o envio pela HostGator |
| TXT | `default._domainkey` | DKIM **copiado do cPanel** (mesma tela) | assina os e-mails da HostGator |
| TXT | `_dmarc` | `v=DMARC1; p=none; rua=mailto:contato@zway.com.br; fo=1` | política DMARC (veja a seção 3) |
| (Resend) | — | **os valores exatos que o painel do Resend mostrar** (veja a seção 3) | envio da plataforma |

Os valores marcados "copiado do cPanel" e "do Resend" variam por conta; **copie e cole sem alterar**. Não invente valores.

---

## 2. Publicação: GitHub → HostGator, automático

**Recomendação: GitHub Actions enviando por FTPS** (arquivo `.github/workflows/deploy.yml`, já no repositório, **desligado** até você ativar).

| Opção | Automático a cada atualização da `main`? | Observação |
|---|---|---|
| **GitHub Actions + FTPS** (recomendada) | **Sim** | Funciona em qualquer hospedagem compartilhada; a senha do FTP fica nos *Secrets* do GitHub |
| cPanel → *Git Version Control* | **Não** (precisa clicar em "Update from Remote" e "Deploy HEAD" no cPanel; confira se o seu plano tem o recurso) | Boa como plano B |
| Enviar arquivos pelo Gerenciador de Arquivos | Não | Manual a cada mudança; evitar |

O que o deploy **não** envia (lista no workflow): `area/` (protótipo), `supabase/`, `docs/`, `README.md`, `.github/`, `.git*`.
O que muda no repositório: `.htaccess` (HTTPS + redirecionamento do www + cabeçalhos de segurança), `.github/workflows/deploy.yml`, `config.js` (`siteUrl`).

### Passo a passo (em ordem)

| # | Quem | O que fazer | Como conferir |
|---|---|---|---|
| 1 | **Você (HostGator/cPanel)** | **Domínios → Domínios**: confirme que `zway.com.br` é o domínio principal (raiz do documento `public_html`). Anote o IP em "Endereço IP compartilhado" | Aparece o IP na barra lateral |
| 2 | **Você (Registro.br)** | Crie os registros **A raiz**, **CNAME www**, **A mail** e **MX** da seção 1 | `nslookup zway.com.br` mostra o IP da HostGator (pode levar de minutos a algumas horas) |
| 3 | **Você (HostGator)** | **Segurança → SSL/TLS Status** → *Run AutoSSL*. É grátis e inclui `zway.com.br` e `www.zway.com.br` | Os dois nomes ficam com o cadeado verde na lista |
| 4 | **Você (HostGator)** | **Arquivos → Contas FTP**: crie `deploy@zway.com.br` com diretório `public_html` (restrito só a essa pasta) e **senha forte e exclusiva** | A conta aparece na lista; **não** use a senha do cPanel |
| 5 | **Você (GitHub)** | No repositório: *Settings → Secrets and variables → Actions*. **Secrets:** `FTP_SERVER` (ex.: `ftp.zway.com.br`), `FTP_USERNAME`, `FTP_PASSWORD`. **Variables:** `DEPLOY_ENABLED` = `true` **só quando quiser que o site vá ao ar** | Os três secrets aparecem (o valor fica oculto) |
| 6 | **Você** | Peça-me para fazer o **merge na `main`** (eu não faço sem você pedir). A partir daí, cada atualização da `main` publica sozinha | Aba **Actions** do GitHub fica verde; `https://zway.com.br` abre a landing |
| 7 | **Você** | Teste: `http://zway.com.br`, `https://www.zway.com.br` e `http://www.zway.com.br` | Todos terminam em `https://zway.com.br/` com cadeado |
| 8 | **Você** | O HSTS já está ligado com 1 dia (`max-age=86400`). Para aumentar depois, siga "HSTS" no README | `https://zway.com.br` continua abrindo |

O que **eu** faço pelo repositório (já feito): `.htaccess`, workflow, `config.js`, páginas, documentos. O que eu **não** consigo fazer: nada nos painéis do Registro.br, da HostGator, do GitHub (Secrets) e do Supabase.

---

## 3. E-mail

### 3.1 Contas da HostGator × Resend

| | Contas de e-mail da HostGator | **Resend** (recomendado para a plataforma) |
|---|---|---|
| Uso ideal | Caixa de entrada humana: **contato@zway.com.br** | E-mails automáticos: confirmação de cadastro, recuperação de senha, convites |
| Entrega | IP compartilhado com outros sites; reputação fora do seu controle | Infraestrutura própria para e-mail transacional, reputação gerenciada |
| Limite de envio | **Não divulgado** (dinâmico, pela reputação do domínio) e há limite de checagens POP3/IMAP por hora | **Grátis:** 100 e-mails por dia e 3.000 por mês. **Pro (US$ 20/mês):** 50.000 por mês, sem limite diário |
| Custo | Já incluso na hospedagem | Grátis para começar; Pro só se passar do limite |
| Configuração | Já existe no cPanel | Verificar o domínio (DNS) e gerar uma chave de API |
| Risco | Muitos envios podem fazer a HostGator limitar ou suspender o envio de **todo** o domínio (inclusive contato@) | Isola o envio da plataforma do e-mail de atendimento |

**Recomendação:** HostGator **só para `contato@zway.com.br`** e **Resend para `nao-responda@zway.com.br`** (Supabase). Assim um pico de cadastros nunca atrapalha o atendimento, e a entrega dos e-mails de confirmação é melhor.
Atenção ao limite grátis do Resend (**100 e-mails por dia**): bom para o início; na semana em que muita gente se cadastrar, avalie o plano Pro (US$ 20/mês) ou me avise para reduzir os e-mails. O Supabase também tem um limite próprio de e-mails por hora, configurável em *Authentication → Rate Limits*.

### 3.2 Passo a passo do e-mail (em ordem)

| # | Quem | O que fazer | Como conferir |
|---|---|---|---|
| 1 | **Você (HostGator)** | **E-mail → Contas de e-mail**: crie `contato@zway.com.br` (senha forte; use o webmail ou configure no celular) | Consegue entrar no webmail |
| 2 | **Você (HostGator)** | **E-mail → Email Deliverability**: copie o **SPF** e o **DKIM** e crie-os no Registro.br (seção 1) | A tela mostra "Valid" para SPF e DKIM (pode levar um tempo) |
| 3 | **Você (Resend)** | Crie a conta com o e-mail da ZWAY em resend.com → **Domains → Add Domain** → `zway.com.br` (região mais próxima, ex.: São Paulo, se disponível) | O painel mostra a lista de registros a criar |
| 4 | **Você (Registro.br)** | Crie **exatamente** os registros que o Resend listou (normalmente: 1 TXT de DKIM em `resend._domainkey`, 1 MX e 1 TXT de SPF em `send`). **Não** altere o SPF da raiz para o Resend: o dele fica no subdomínio `send` | No Resend, clique em **Verify**: Domain = *Verified* |
| 5 | **Você (Resend)** | **API Keys → Create API Key** com permissão **somente de envio** (*Sending access*), restrita ao domínio `zway.com.br`. **Copie a chave na hora** (ela só aparece uma vez). Não cole em chat nem em arquivo | Chave guardada num gerenciador de senhas |
| 6 | **Você (Supabase)** | *Authentication → Emails → SMTP Settings → Enable Custom SMTP*: **Host** `smtp.resend.com` · **Port** `465` · **Username** `resend` · **Password** = a chave do passo 5 · **Sender email** `nao-responda@zway.com.br` · **Sender name** `ZWAY Community` | Salvou sem erro |
| 7 | **Você (Supabase)** | *Authentication → Emails → Templates*: cole os modelos em `supabase/emails/` (como em `supabase/docs/configuracao-painel.md`) | Os assuntos estão em português |
| 8 | **Você** | Teste: peça "Esqueci minha senha" (ou convide a si mesmo) | O e-mail chega **na caixa de entrada**, de "ZWAY Community <nao-responda@zway.com.br>", em português |
| 9 | **Você** | No Gmail: abra o e-mail → ⋮ → *Mostrar original*: confira **SPF: PASS**, **DKIM: PASS**, **DMARC: PASS** | Os três em PASS |

### 3.3 SPF, DKIM e DMARC (resumo)

- **SPF** (quem pode enviar por `zway.com.br`): a HostGator na raiz; o Resend no subdomínio `send` (registros fornecidos por ele).
- **DKIM** (assinatura de cada e-mail): um da HostGator (`default._domainkey`) e um do Resend (`resend._domainkey`). Cada provedor assina o que envia.
- **DMARC** (o que fazer com e-mail que falha): comece em `p=none` (só monitora, com relatórios para contato@). Depois de 2 a 4 semanas sem falhas legítimas, passe para `p=quarantine` e, mais tarde, `p=reject`:
  `v=DMARC1; p=quarantine; rua=mailto:contato@zway.com.br; fo=1`

---

## 4. Supabase Auth: endereços

Em **Authentication → URL Configuration** (painel do Supabase; só você consegue alterar):

| Campo | Valor |
|---|---|
| **Site URL** | `https://zway.com.br` |
| **Redirect URLs** | `https://zway.com.br/**` · `http://localhost:8000/**` · `http://localhost:4173/**` |

Conferir: peça uma recuperação de senha e veja se o link do e-mail abre em `https://zway.com.br/...`. Os links de desenvolvimento (localhost) continuam funcionando porque estão na lista.
**Só altere o Site URL depois que `https://zway.com.br` estiver no ar** (passo 7 da seção 2); antes disso, os links dos e-mails levariam a uma página inexistente.

---

## 5. Linha do tempo sugerida (prazo de 31/12)

1. **Já:** DNS (passos 1 e 2), AutoSSL, conta FTP, Secrets, e peça o merge → LP no ar.
2. **Em seguida:** e-mail da HostGator (contato@) e Resend, SMTP no Supabase, Site URL.
3. **Antes de 01/01/2027:** login e cadastro reais (próxima etapa de código).

## Pendência: CNPJ

Os textos legais (privacidade.html e regulamento.html) usam "ZWAY (projeto em formalização)" e contato@zway.com.br, sem CPF. Quando a empresa for aberta, procure por `CNPJ:` nesses dois arquivos (comentário HTML + trecho `cnpj-pendente`) e preencha razão social e CNPJ.
