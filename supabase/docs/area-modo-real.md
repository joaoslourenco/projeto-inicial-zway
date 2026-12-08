# Área dos participantes em modo real (corte 1)

A área continua sendo um protótipo FORA do ar (`area/` não vai no deploy). O **modo real** liga a área ao Supabase para testar
o que já existe de verdade. Sem o parâmetro, tudo segue como demonstração (dados fictícios no navegador).

## Como abrir
- Demonstração (padrão): `area/index.html`
- Real: `area/index.html?modo=real` (fica lembrado na aba; `?modo=demo` volta)
- Qual projeto: o `AMBIENTE` do `config.js`. Para testar sem tocar nos dados reais, rode localmente com `AMBIENTE = 'teste'`
  (nunca commite isso na `main`). No ambiente de teste aparece a faixa "AMBIENTE DE TESTE".

## O que funciona no corte 1 (dados reais)
- Entrar, sair, sessão com renovação automática. Mensagens sem revelar se um e-mail tem conta.
- Criar conta com código de convite (idade e responsável validados pelo banco) e código de indicação opcional.
- Recuperar senha (link por e-mail) e criar nova senha.
- Conta inativa/aguardando: só uma tela de aviso (o banco também bloqueia o resto).
- Início: situação do acesso, descontos, selos e o **link pessoal de indicação** (copiar / WhatsApp).
- Configurações: perfil básico e exclusão da conta (LGPD).
- Gestão: **Acessos** (ativar/inativar, plano, marcar pagante), **Pré-cadastros** (ativar gera o convite; descartar) e
  **Indicações** (códigos, quem trouxe quem, pagantes; embaixadores, cargo interno). Tudo vai para a auditoria do banco.

## Corte 2 (dados reais): eventos, presença, check-in, pontos e ranking
- **Calendário**: ver eventos, confirmar/cancelar presença, lista de espera (vagas). **Ranking** da temporada e geral. **Pontos**: total, posição e extrato.
- **Gestão → Eventos e presenças**: criar/editar evento, ver confirmados, fazer/desfazer check-in (gera pontos; desfazer registra estorno).
- **Gestão → Pontos**: criar a **temporada** (o ranking só funciona com uma temporada ativa), lançar pontos manuais (debate, outra contribuição, amigo) e estornar.
- Testado no zway-teste: 10/10 passos de ponta a ponta (cria evento → confirma → lista de espera → check-in → pontos → ranking).
- Ainda NÃO existem no banco (ficam fora do modo real): regras de pontos editáveis e níveis, conquistas, desafios do mês, cultura/livros, feed, membros (diretório) e feedback.

## O que ainda NÃO funciona no modo real
Cultura, conhecimento, membros e feedback: não aparecem no menu. O modo real nunca
mostra dado fictício no lugar de dado real.

## Antes de usar de verdade (Supabase > Authentication)
1. **URL Configuration**: `Site URL` = endereço oficial do site; em `Redirect URLs`, a página da área (`.../area/index.html`),
   senão o link de recuperação de senha não volta para a área.
2. **E-mail**: o envio padrão do Supabase tem limite baixíssimo (poucos e-mails por hora; vimos "email rate limit exceeded" no
   projeto de teste). Para o lançamento, configure **SMTP próprio** (veja `docs/publicacao-e-email.md`).
3. **Confirmação de e-mail** ligada (recomendado) e **proteção contra senhas vazadas** ligada (plano Pro).
4. Os modelos de e-mail em `supabase/emails/` já estão em português.

## Limites conhecidos
- O banco não deixa quem está inativo ler a lista de membros; a tela de aviso usa o nome do cadastro.
- As ações do painel (ativar, plano, motivo) usam caixas de diálogo simples. Telas próprias ficam para o corte 2.
