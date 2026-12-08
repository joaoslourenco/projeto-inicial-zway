# Guia do gestor (para os 3 fundadores)

Tudo abaixo se faz em **Área dos participantes → Gestão** (menu "Gestão", só aparece para gestores). Tudo que você faz fica
registrado na auditoria. Dúvida ou erro estranho: não repita a ação várias vezes, anote o que apareceu e avise a equipe técnica.

> Dica: caixas de pergunta (pop-up) aparecem em algumas ações (motivo, plano). Cancelar a caixa cancela a ação.

## 1. Criar a temporada  (Gestão → **Pontos** → "Temporada")
O ranking só funciona com uma temporada ativa. Preencha **Nome**, **Início**, **Fim** e (opcional) **Prêmios**, um por linha
no formato `posições | prêmio`, por exemplo `1º lugar | Camiseta ZWAY`. Clique em **Criar temporada**.
- Datas e horários são os do seu relógio (Brasília). Use início 00:00 do primeiro dia e fim 23:59 do último.
- **Temporadas não podem se sobrepor.** Uma pode começar logo depois da outra.
- Os pontos entram na temporada pela **data em que ocorreram** (para presença: a data de término do evento).

### Opcional: "pré-temporada" de dezembro (decidam na hora)
Serve para quem entrar antes de janeiro já pontuar nos encontros de dezembro. Crie **duas** temporadas:
1. `Pré-temporada` — 01/12/2026 00:00 até 31/12/2026 23:59 (sem prêmios, ou um prêmio simbólico).
2. `Temporada 1` — 01/01/2027 00:00 até 31/03/2027 23:59 (com os prêmios).
Efeito: em janeiro todos começam a Temporada 1 do zero; os pontos de dezembro continuam no **total** e no **nível**.
Se **não** criar a pré-temporada, os pontos de dezembro entram só no total/nível (ranking geral) e o ranking da temporada
fica vazio até janeiro ("a temporada ainda não começou"). Dá para criar a pré-temporada depois, inclusive com datas passadas:
os pontos já lançados em dezembro passam a contar nela automaticamente.

## 2. Criar e editar evento  (Gestão → **Eventos e presenças**)
- **Novo evento**: título, tipo, início, fim, local, descrição, **pontos de presença** e **limite de vagas** (vazio = sem
  limite; com limite entra lista de espera). Salve.
- **Editar**: botão "Editar" no cartão do evento. Aumentar as vagas promove a lista de espera.
- Evento que já aconteceu também pode ser criado (para lançar presença retroativa, seção 4). Ele aparece em "Passados".
- **Cancelar evento**: botão "Cancelar evento" no cartão (pede confirmação e um motivo opcional). O evento não é apagado: continua aparecendo como **CANCELADO** para quem confirmou, sem botão de presença. Não tem volta pelo painel. Se já houver check-in, o sistema recusa: desfaça os check-ins antes.

## 3. Fazer check-in  (Gestão → Eventos e presenças → **Presenças e check-in**)
Lista quem confirmou e a lista de espera. Botão **Check-in** ao lado de cada nome gera os pontos do evento para a pessoa.
**Desfazer** mantém o lançamento original e registra um estorno (o histórico nunca é apagado).
Quem apareceu sem ter confirmado: use, no fim da janela, o campo **"Chegou sem confirmar? Registrar presença de"** (lista só de membros ativos) e clique em **Fazer check-in**.

## 4. Lançar presença retroativa
Para um encontro que já aconteceu (ex.: pelada do dia 12), inclusive para quem **criou a conta depois**:
1. Gestão → Eventos e presenças → crie o evento com as datas **reais** (início e fim no passado).
2. Abra "Presenças e check-in" desse evento, escolha a pessoa em **"Chegou sem confirmar? Registrar presença de"** (ela precisa ter **acesso ativo**) e clique em **Fazer check-in**.
3. Os pontos ficam datados no **fim do evento**, então caem na temporada daquela data, não na de hoje. Se não existir
   temporada cobrindo a data, os pontos ficam guardados no total e passam a contar se a temporada for criada depois.
Pontos soltos (sem evento): Gestão → **Pontos** → "Lançar pontos" (debate, outra contribuição, amigo). Esses ficam datados
**hoje**. Para corrigir: **Estornar** no extrato do membro.

## 5. Ativar pré-cadastros  (Gestão → **Pré-cadastros**)
Fila por ordem de chegada (abas Novos, Convidados, Concluídos, Descartados).
- **Ativar** → escolha o plano → aparece o **código de convite individual**: copie e envie à pessoa (e-mail/WhatsApp).
  A conta dela já nasce **ativa** no plano escolhido. O convite expira; a pessoa cria a conta com ele em `…/area/`.
- **Descartar** (com motivo) libera a posição.
- Abertura em etapas: a etapa é controlada por **quando você clica em Ativar**. Não ative quem ainda não deve entrar.

## 6. Acessos, convites gerais e embaixadores  (Gestão → **Acessos** / **Indicações**)
- **Acessos**: lista de todos. **Ativar/Inativar** (inativar pede motivo), **Plano**, **Marcar pagante**.
  Quem entra por convite geral nasce **inativo**: não vê nada até você ativar.
- **Novo convite geral** (em Acessos): defina quantas pessoas podem usar e uma descrição; copie o código.
- **Designar embaixador** (Indicações → "Embaixadores (interno)" → Designar): informe o **e-mail** de um membro com acesso
  ativo. É um cargo interno: não aparece em nenhuma página pública. **Encerrar** pede motivo.
- Promover alguém a **gestor** não é feito pelo painel (de propósito, por segurança): peça à equipe técnica (SQL).

## 7. Gerar links de indicação  (Gestão → **Indicações**)
- Todo membro já tem o próprio código. Cada pessoa vê o **link dela** na tela **Início** (copiar / WhatsApp).
- Para quem ainda **não tem conta** (parceiro de fora): **Novo código** (e-mail e rótulo opcionais). O link é
  `https://zway.com.br/lancamento.html?ref=CODIGO`. Quando a pessoa criar a conta, o código é ligado a ela.
- A tabela mostra por código: pré-cadastros, cadastrados e **pagantes**. Código desativado deixa de valer (sem bloquear
  o pré-cadastro de quem o usar). Só indicação **direta** conta.
