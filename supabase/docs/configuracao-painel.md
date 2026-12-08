# Configuração manual no painel do Supabase (fase 1)

Projeto: <https://supabase.com/dashboard/project/ldjobmqbfwctgnqarsjt>

> O painel do Supabase muda os menus de lugar de vez em quando. Os nomes abaixo são os mais comuns; se algo não estiver
> onde está escrito, use a busca do painel (Ctrl+K) pelo nome da opção.
> **Segredos (senha de app do Gmail, chave secreta, senha do banco) nunca vão para o repositório nem para o chat.**

## 1. Autenticação

Menu **Authentication**.

| Onde | O que fazer |
|---|---|
| **Sign In / Providers → Email** | Deixe **ligado**. **Confirm email: LIGADO** (decisão do projeto). Tamanho mínimo da senha: **8** ou mais. |
| **Sign In / Providers → Allow new users to sign up** | Deixe **ligado**. A trava é o código de convite, validado dentro do banco (`0102`). |
| **Sign In / Providers → Allow anonymous sign-ins** | **Desligado**. |
| **URL Configuration → Site URL** | `https://zway.com.br` (**só depois** que o site estiver no ar; antes disso use `http://localhost:8000`). Veja `docs/publicacao-e-email.md`. |
| **URL Configuration → Redirect URLs** | `https://zway.com.br/**`, `http://localhost:8000/**` e `http://localhost:4173/**` (desenvolvimento). |
| **Rate Limits** | Confira os limites padrão de e-mails e tentativas. Não aumente sem necessidade. |

## 2. E-mail pelo Gmail da ZWAY (SMTP provisório; a recomendação final é o Resend, veja `docs/publicacao-e-email.md`)

Enquanto não existe domínio próprio (para usar Resend ou similar), os e-mails de confirmação e de recuperação de senha
saem pelo Gmail da ZWAY. O e-mail embutido do Supabase tem limite muito baixo e não serve para a turma toda.

### 2.1. Criar a senha de app no Google

1. Entre na conta Google **da ZWAY** (use uma conta só para isso, não uma pessoal).
2. Abra <https://myaccount.google.com/security> e ative a **Verificação em duas etapas** (obrigatória para gerar senha de app).
3. Abra <https://myaccount.google.com/apppasswords>, dê o nome `Supabase ZWAY` e clique em **Criar**.
4. O Google mostra **uma senha de 16 letras, uma única vez**. Copie (sem espaços). Se perder, apague e gere outra.
   - Se a opção "Senhas de app" não aparecer: a verificação em duas etapas não está ativa, a conta usa apenas chaves de
     segurança, ou é uma conta Workspace em que o administrador bloqueou o recurso.

### 2.2. Configurar no Supabase

Menu **Authentication → Emails → SMTP Settings** (em alguns painéis: **Project Settings → Authentication → SMTP**).
Ative **Enable custom SMTP** e preencha:

| Campo | Valor |
|---|---|
| Sender email | o endereço Gmail da ZWAY |
| Sender name | `ZWAY Community` |
| Host | `smtp.gmail.com` |
| Port | `465` (SSL). Se não funcionar, tente `587` |
| Username | o endereço Gmail completo |
| Password | a senha de app de 16 letras |
| Minimum interval between emails | pode deixar o padrão |

Clique em **Save**.

### 2.3. Limites e cuidados

- O Gmail limita o envio diário (cerca de 500 mensagens/dia em conta pessoal; mais em Workspace). Para a primeira turma basta.
- Os e-mails podem cair no **spam** nas primeiras vezes. Peça aos primeiros membros para marcarem como "não é spam".
- Se a senha de app vazar (chat, print, repositório), **revogue** em <https://myaccount.google.com/apppasswords> e gere outra.
- Quando houver domínio: troque para um provedor transacional (Resend, etc.) alterando só estes campos.

## 3. Modelos de e-mail em português

Menu **Authentication → Emails → Templates** (ou **Email Templates**). Para cada modelo: troque o **Subject** e cole o
conteúdo do arquivo correspondente de [`supabase/emails/`](../emails/) no campo de mensagem (HTML).

| Modelo no painel | Assunto sugerido | Arquivo |
|---|---|---|
| Confirm sign up | `Confirme seu e-mail para entrar na ZWAY` | `confirmar-cadastro.html` |
| Reset password | `Redefinir sua senha da ZWAY` | `redefinir-senha.html` |
| Change email address | `Confirme seu novo e-mail na ZWAY` | `mudar-email.html` |
| Reauthentication | `Seu código de confirmação da ZWAY` | `reautenticacao.html` |
| Magic link *(não usado)* | `Seu link de acesso à ZWAY` | `link-magico.html` |
| Invite user *(não usado)* | `Você foi convidado para a ZWAY` | `convite.html` |

Os modelos usam as variáveis do Supabase (`{{ .ConfirmationURL }}`, `{{ .NewEmail }}`, `{{ .Token }}`): não as altere.

## 4. Teste de ponta a ponta do cadastro (opcional agora, obrigatório antes da fase 6)

Só é possível depois de aplicar as migrations `0101` e `0102`. Use a **chave pública** (`anon`/publishable) em
**Project Settings → API**. **Nunca** use a `service_role`/secret aqui. Rode no PowerShell, substituindo os valores
entre `<...>`:

```powershell
$url  = "https://ldjobmqbfwctgnqarsjt.supabase.co"
$h    = @{ apikey = "<CHAVE_PUBLICA>"; Authorization = "Bearer <CHAVE_PUBLICA>"; "Content-Type" = "application/json" }

# 1) Antes, crie um convite de teste no SQL Editor:
#      insert into public.convites (codigo, limite_usos) values ('TESTE-0000-0001', 2);

# 2) Pré-validação (mostra a mensagem em português se algo estiver errado)
$corpo = @{ p_codigo_convite = "TESTE-0000-0001"; p_data_nascimento = "2000-01-01" } | ConvertTo-Json
Invoke-RestMethod -Method Post -Uri "$url/rest/v1/rpc/validar_cadastro" -Headers $h -Body $corpo

# 3) Cadastro de verdade (chega um e-mail de confirmação no endereço informado)
$cad = @{ email = "SEU_EMAIL_DE_TESTE"; password = "<SENHA_DE_TESTE>"
          data = @{ nome = "Teste ZWAY"; codigo_convite = "TESTE-0000-0001"; data_nascimento = "2000-01-01" } } | ConvertTo-Json -Depth 4
Invoke-RestMethod -Method Post -Uri "$url/auth/v1/signup" -Headers $h -Body $cad
```

- Se o passo 3 devolver *"Database error saving new user"*, o banco recusou o cadastro (código inválido, esgotado, idade...).
  Rode o passo 2 com os mesmos dados para ver a mensagem exata. Essa é a razão de existir a pré-validação.
- Confirme que o e-mail chegou **em português** e que o link abre o endereço configurado em Site URL.
- Depois, no SQL Editor, apague a conta de teste ou rode `select public.liberar_cadastros_pendentes(...)` com um gestor.

## 5. Checklist final da fase 1

- [ ] `0101` e `0102` aplicados sem erro
- [ ] `verificacao/fase1.sql`: todas as linhas `ok = true`
- [ ] `tests/seguranca.sql`: `0 FALHARAM`
- [ ] Autenticação configurada (seção 1)
- [ ] SMTP do Gmail configurado e modelos em português colados (seções 2 e 3)
- [ ] (Opcional) teste de ponta a ponta do cadastro (seção 4)
